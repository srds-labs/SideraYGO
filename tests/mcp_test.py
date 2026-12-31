"""Black-box MCP regressions for the Windows package. No player data or Python SDK."""
import json
import queue
import socket
import sqlite3
import struct
import subprocess
import tempfile
import threading
import time
import unittest
from pathlib import Path

PACKAGE = Path(__file__).resolve().parents[1] / "build/sideraygo-portable"


def packet(op, body=b""):
    return struct.pack("<HB", len(body)+1, op) + body


@unittest.skipUnless((PACKAGE/"current.txt").is_file(), "requires the Windows package")
class McpTest(unittest.TestCase):
    def setUp(self):
        version=(PACKAGE/"current.txt").read_text(encoding="utf-8-sig").strip()
        exe=PACKAGE/"versions"/version/"SideraYGO.exe"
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
        self.proc=subprocess.Popen([str(exe),"--mcp","--data-root",str(self.root),
                                    "--mcp-profile",str(self.profile)],cwd=exe.parent,
                                   stdin=subprocess.PIPE,stdout=subprocess.PIPE)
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
        self.proc.stdin.close()
        try:self.proc.wait(5)
        except subprocess.TimeoutExpired:
            self.proc.kill()
            self.proc.wait()
        self.reader.join(3)
        self.proc.stdout.close()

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
        self.tool("join",address="127.0.0.1",port=server.getsockname()[1],nickname="A",commandId="join")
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
