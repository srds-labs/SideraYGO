"""Black-box MCP regressions for the Windows package. No player data or Python SDK."""
import json
import os
import queue
import shutil
import socket
import sqlite3
import struct
import subprocess
import tempfile
import threading
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = ROOT / "build/sideraygo-portable"


def packet(op, body=b""):
    return struct.pack("<HB", len(body)+1, op) + body


@unittest.skipUnless((PACKAGE/"current.txt").is_file(), "requires the Windows package")
class McpTest(unittest.TestCase):
    def setUp(self):
        version=(PACKAGE/"current.txt").read_text(encoding="utf-8-sig").strip()
        exe=PACKAGE/"versions"/version/"SideraYGO.exe"
        self.program=exe.parent
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root=Path(tmp.name)
        self.profile=self.root/"profile"
        self.deck=self.profile/"deck"
        self.deck.mkdir(parents=True)
        (self.deck/"test.ydk").write_text("11001\n11002\n11003\n11004\n11005\n",encoding="utf8")
        db=sqlite3.connect(self.root/"cards.cdb")
        try:
            db.executescript("""
                CREATE TABLE datas(id,ot,alias,setcode,type,atk,def,level,race,attribute,category);
                CREATE TABLE texts(id,name,desc);
            """)
            for code in [*range(11001,11006),89631155,23995346]:
                db.execute("INSERT INTO datas VALUES(?,3,0,0,17,1000,1000,4,1,1,0)",(code,))
                db.execute("INSERT INTO texts VALUES(?,?,'')",(code,str(code)))
            db.commit()
        finally:
            db.close()
        (self.root/"script").mkdir()
        for name in ("constant","utility","procedure"):
            (self.root/"script"/(name+".lua")).write_text("\n")
        self.launch([str(exe),"--mcp","--data-root",str(self.root),"--mcp-profile",str(self.profile)])

    def launch(self, command, **env):
        self.proc=subprocess.Popen(command,cwd=self.root,stdin=subprocess.PIPE,stdout=subprocess.PIPE,
                                   creationflags=subprocess.CREATE_NO_WINDOW,env=dict(os.environ,**env))
        self.addCleanup(self.stop)
        self.lines=queue.Queue()
        self.reader=threading.Thread(target=self.read,daemon=True)
        self.reader.start()
        self.serial=0
        self.rpc("initialize",{"protocolVersion":"2025-06-18","capabilities":{}})

    def read(self):
        for line in self.proc.stdout:
            self.lines.put(line)
        self.lines.put(None)

    def stop(self):
        if self.proc is None:return
        try:self.proc.stdin.close()
        except BrokenPipeError:pass
        try:self.proc.wait(5)
        except subprocess.TimeoutExpired:
            self.proc.kill()
            self.proc.wait()
        self.reader.join(3)
        self.proc.stdout.close()
        self.proc=None

    def disconnect(self):
        proc=self.proc
        self.stop()
        self.assertEqual(proc.returncode,0)
        self.assertFalse(self.reader.is_alive())

    def rpc(self,method,params):
        self.serial+=1
        request=dict(jsonrpc="2.0",id=self.serial,method=method,params=params)
        self.proc.stdin.write(json.dumps(request).encode()+b"\n")
        self.proc.stdin.flush()
        line=self.lines.get(timeout=15)
        self.assertTrue(line,"MCP process stopped unexpectedly")
        reply=json.loads(line)
        self.assertEqual(reply["id"],self.serial)
        return reply["result"]

    def tool(self,method,error=None,**args):
        r=self.rpc("tools/call",dict(name="sidera_"+method,arguments=args))
        if error:
            self.assertTrue(r["isError"])
            self.assertIn(error,r["content"][0]["text"])
            return
        self.assertFalse(r["isError"],r)
        return r["structuredContent"]

    def test_deck_rules_and_refresh(self):
        for name,line in [("bad","hello"),("zero","0"),("large","1\n"*91)]:
            (self.deck/(name+".ydk")).write_text(line)
        decks=self.tool("decks")["decks"]
        self.assertEqual([d["name"] for d in decks],["test.ydk"])
        key=decks[0]["deckId"]
        self.assertEqual(self.tool("deck",deckId=key)["main"],list(range(11001,11006)))
        (self.deck/"test.ydk").write_text("11001\n")
        self.tool("deck","UNKNOWN_DECK",deckId=key)

    def lobby(self,mode=0,seat=16):
        server=socket.socket()
        self.addCleanup(server.close)
        server.bind(("127.0.0.1",0))
        server.listen()
        server.settimeout(5)
        self.tool("join",address="127.0.0.1",port=server.getsockname()[1],nickname="A",commandId=f"join-{self.serial}")
        peer,_=server.accept()
        self.addCleanup(peer.close)
        info=bytearray(20)
        info[5]=mode
        peer.sendall(packet(0x12,info)+packet(0x13,bytes([seat]))+
                     packet(0x21,b"\x09")+packet(0x21,b"\x19"))
        return peer,self.room_when(lambda r:r["phase"]=="lobby" and r["players"][1]["ready"])

    def room_when(self,pred):
        for _ in range(50):
            s=self.tool("room")
            if pred(s["room"]):return s
            time.sleep(.03)
        self.fail(str(s))

    def stamp(self,s):
        return dict(commandId=str(self.serial),sessionId=s["sessionId"],expectedSeq=s["seq"])

    def denied(self,s):
        self.assertFalse(s["control"])
        self.tool("control","NOT_A_PLAYER",op="resume",**self.stamp(s))
        self.tool("leave","NOT_A_PLAYER",**self.stamp(s))
        self.assertTrue(self.tool("room")["room"]["joined"])

    def test_observer(self):
        _,s=self.lobby(seat=7)
        self.denied(s)

    def test_tag(self):
        _,s=self.lobby(mode=2)
        self.denied(s)

    def test_player_becomes_observer(self):
        peer,s=self.lobby()
        self.assertTrue(s["control"])
        peer.sendall(packet(0x13,b"\x07"))
        self.denied(self.room_when(lambda r:r["observer"]))

    def test_observer_broadcast_before_seat_confirmation(self):
        peer,s=self.lobby()
        self.assertTrue(s["control"])
        # The server sends PLAYERCHANGE_OBSERVE before TYPE_CHANGE. Split the packets.
        peer.sendall(packet(0x21,b"\x08"))
        s=self.room_when(lambda r:not r["players"][0]["ready"])
        self.denied(s)
        self.assertTrue(s["room"]["observer"])
        self.assertFalse(s["room"]["ready"])
        peer.sendall(packet(0x13,b"\x07"))
        self.denied(self.room_when(lambda r:not r["host"]))
        # A new player seat does not implicitly reauthorize the previous controller.
        peer.sendall(packet(0x13,b"\x01"))
        s=self.room_when(lambda r:not r["observer"])
        self.assertFalse(s["control"])
        self.assertTrue(self.tool("control",op="resume",**self.stamp(s))["control"])

    def test_opponent_becomes_observer(self):
        peer,s=self.lobby()
        self.tool("start_duel",**self.stamp(s))
        peer.sendall(packet(0x21,b"\x18"))
        s=self.room_when(lambda r:not r["players"][1]["ready"])
        self.assertTrue(s["control"])
        self.assertTrue(s["room"]["ready"])
        self.assertFalse(s["room"]["observer"])
        self.assertFalse(s["room"]["startPending"])

    def test_start_race(self):
        peer,s=self.lobby()
        self.assertTrue(self.tool("start_duel",**self.stamp(s))["room"]["startPending"])
        peer.sendall(packet(0x21,b"\x1a")+packet(0x21,b"\x19"))
        s=self.room_when(lambda r:not r["startPending"] and r["players"][1]["ready"])
        self.assertTrue(self.tool("start_duel",**self.stamp(s))["room"]["startPending"])

    def disconnected_result(self, winner=True, attached=False):
        peer,before=self.lobby()
        start=bytes.fromhex("040005401f0000401f000028000f0028000f00")
        win=packet(1,b"\x05\x00\x01") if winner else b""
        peer.sendall(packet(0x15)+packet(1,start)+win+packet(0x16))
        peer.shutdown(socket.SHUT_WR)
        ended=self.room_when(lambda r:r["phase"]=="ended" and not r["joined"])
        self.assertEqual(ended["status"],"ended")
        if winner:self.assertEqual(ended["room"]["winner"],0)
        self.tool("leave","NOT_A_PLAYER" if attached else "STALE_DECISION",**self.stamp(before))
        self.tool("control","NOT_A_PLAYER",op="resume",**self.stamp(ended))
        return ended

    def test_disconnected_result_then_leave_and_join(self):
        ended=self.disconnected_result()
        self.tool("leave",**self.stamp(ended))
        _,again=self.lobby()
        self.assertTrue(again["control"])
        self.assertNotEqual(ended["sessionId"],again["sessionId"])
        self.tool("leave","SESSION_REPLACED",**self.stamp(ended))

    def test_end_only_then_direct_join(self):
        ended=self.disconnected_result(False)
        _,again=self.lobby()
        self.assertTrue(again["control"])
        self.assertNotEqual(ended["sessionId"],again["sessionId"])

    def test_cannot_leave_during_duel_or_siding(self):
        peer,_=self.lobby(mode=1)
        peer.sendall(packet(0x15)+packet(1,bytes.fromhex("040005401f0000401f000028000f0028000f00")))
        for phase in ("waiting","siding"):
            if phase=="siding":peer.sendall(packet(1,b"\x05\x00\x01")+packet(7))
            state=self.room_when(lambda r:r["phase"]==phase)
            self.tool("leave","DUEL_IN_PROGRESS",**self.stamp(state))
            self.tool("join","BUSY",address="127.0.0.1",port=1,nickname="B",commandId=str(self.serial))
            self.assertTrue(self.tool("room")["room"]["joined"])

    def test_documented_launchers_follow_current_package(self):
        self.disconnect()
        home=self.root/"游戏 目录"
        runtime=home/"build/sideraygo-portable"
        pointer=runtime/"current.txt"
        launcher=home/"SideraYGO.exe"
        # Read both real attach examples. Each new version has its own isolated pipe.
        doc=(ROOT/"tools/agent/README.md").read_text(encoding="utf8")
        old,new=[json.loads(block.split("```",1)[0])["mcpServers"]["sidera"]
                 for block in doc.split("```json\n")[1:3]]
        home.mkdir()
        if os.environ.get("SIDERA_TEST_OLD_LAUNCHER"):
            shutil.copyfile(os.environ["SIDERA_TEST_OLD_LAUNCHER"],launcher)
        old_bytes=launcher.read_bytes() if launcher.exists() else None
        env=dict(os.environ,QT_QPA_PLATFORM="offscreen",QT_QUICK_BACKEND="software",
                 SIDERA_HOME=str(home),PATH=os.environ["SystemRoot"]+"\\System32;"+os.environ["SystemRoot"])
        for digit,config in (("a",old),("b",old),("c",new)):
            version=digit*32
            folder=runtime/"versions"/version
            shutil.copytree(self.program,folder)
            pointer.write_bytes((version+"\r\n").encode())
            if config is new:
                self.assertEqual(launcher.read_bytes() if launcher.exists() else None,old_bytes)
                if launcher.exists():launcher.rename(home/"old-launcher.exe")
                shutil.copyfile(ROOT/"SideraYGO.exe",launcher)
            if launcher.exists():
                subprocess.run([str(launcher),"--check"],check=True,timeout=5,env=env)
            network=["--allow-room-mcp"] if digit=="b" else []
            host=subprocess.Popen([str(folder/"SideraYGO.exe"),"--offline","--allow-mcp",*network,
                    "--data-root",str(self.root),"--mcp-profile",str(self.profile)],
                    cwd=folder,env=env,creationflags=subprocess.CREATE_NO_WINDOW)
            try:
                command=config["command"].replace("C:/Games/SideraYGO",str(home))
                for _ in range(20):
                    self.assertIsNone(host.poll())
                    # Refusal before the pipe exists is expected during startup.
                    try:
                        self.launch([command,*config["args"]],**env)
                        break
                    except (AssertionError,BrokenPipeError):
                        self.stop()
                        time.sleep(.1)
                else:self.fail("No local MCP window")
                self.assertEqual(self.tool("status")["networkEnabled"],bool(network))
                if network:
                    end=self.disconnected_result(attached=True)
                    self.tool("leave","NOT_A_PLAYER",**self.stamp(end))
                    self.tool("join","BUSY",address="127.0.0.1",port=1,nickname="A",commandId="no")
                else:
                    self.tool("join","NETWORK_DISABLED",address="127.0.0.1",port=1,nickname="A",commandId="no")
                self.assertEqual(self.tool("decks")["decks"][0]["name"],"test.ydk")
                self.disconnect()
                self.assertIsNone(host.poll())
            finally:
                host.terminate()
                host.wait(timeout=10)
        pointer.write_text("../"+"a"*29)
        for exe in ([old["command"],*old["args"]],[str(launcher),*new["args"]]):
            result=subprocess.run(exe,capture_output=True,timeout=5,env=env,creationflags=subprocess.CREATE_NO_WINDOW)
            self.assertEqual(result.returncode,2)
            self.assertEqual(result.stdout,b"")

    def test_finished_practice(self):
        deck=self.tool("decks")["decks"][0]["deckId"]
        s=self.tool("start",commandId="begin",deckId=deck)
        for _ in range(15):
            if s["status"]=="ended":break
            self.assertFalse(s["error"],s["error"])
            if s["status"]=="resolving":
                s=self.tool("wait",sessionId=s["sessionId"],afterSeq=s["seq"],timeoutMs=1000)
            else:
                q=s["question"]
                end=next(c for c in q["choices"] if c["op"]=="end_phase")
                self.tool("act",questionId=q["id"],answer=dict(type="pick",ids=[end["id"]]),**self.stamp(s))
                s=self.tool("state",sessionId=s["sessionId"])
        self.assertEqual(s["status"],"ended",s)
        self.assertIn("winner",s)
        self.assertTrue(s["canSaveReplay"])
        replay=self.tool("save_replay",name="terminal",**self.stamp(s))
        self.assertEqual(Path(replay["path"]).resolve().parent,(self.profile/"replay").resolve())
        self.assertGreater(replay["size"],0)
        self.assertIsNone(s["question"])
        self.assertNotIn("timedOut",self.tool("wait",sessionId=s["sessionId"],afterSeq=s["seq"],timeoutMs=1))


if __name__=="__main__":
    unittest.main()
