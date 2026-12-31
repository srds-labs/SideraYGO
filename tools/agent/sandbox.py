"""Each smoke test gets its own player files, settings and optional game process."""
import os, shutil, subprocess, sys, tempfile, time
from contextlib import contextmanager
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DATA = ROOT / 'build/dev-data'

def runtime():
    base=ROOT/'build/sideraygo-portable'
    return base/'versions'/(base/'current.txt').read_text(encoding='utf-8-sig').strip()

@contextmanager
def sandbox(pina=True):
    with tempfile.TemporaryDirectory(prefix='sidera-mcp-') as tmp:
        profile=Path(tmp)
        (profile/'deck').mkdir()
        (profile/'replay').mkdir()
        if pina:
            fixture=Path('deck/2027.01/皮呐.ydk')
            (profile/fixture).parent.mkdir()
            shutil.copyfile(DATA/fixture,profile/fixture)
        yield profile

def params(profile):
    from mcp import StdioServerParameters
    if '--legacy' in sys.argv:
        return StdioServerParameters(command=sys.executable,args=[
            '-B','-X','utf8',str(ROOT/'tools/agent/server.py'),'--mcp-profile',str(profile)])
    args=['--mcp','--data-root',str(DATA),'--mcp-profile',str(profile)]
    if '--show' in sys.argv:args.append('--show')
    return StdioServerParameters(command=str(runtime()/'SideraYGO.exe'),args=args)

@contextmanager
def window(profile,network=False):
    # The pipe is keyed by executable path. Never probe a player's window.
    target=profile/'runtime'
    shutil.copytree(runtime(),target,ignore=shutil.ignore_patterns('resources'))
    exe=str(target/'SideraYGO.exe')
    args=[exe,'--offline','--allow-mcp','--data-root',str(DATA),'--mcp-profile',str(profile)]
    if network:args.append('--allow-room-mcp')
    env=dict(os.environ,QT_QPA_PLATFORM='offscreen',QT_QUICK_BACKEND='software')
    proc=subprocess.Popen(args,cwd=target,env=env)
    try:
        for _ in range(100):
            if proc.poll() is not None:raise RuntimeError('Test host exited')
            with subprocess.Popen([exe,'--mcp','--attach'],stdin=subprocess.PIPE,
                                  stdout=subprocess.PIPE,stderr=subprocess.DEVNULL) as check:
                time.sleep(.1)
                if check.poll() is None:
                    # Let the UI initialize and accept the probe before disconnecting it.
                    import threading
                    watchdog=threading.Timer(15,check.kill)
                    watchdog.start()
                    try:
                        check.stdin.write(b'{"jsonrpc":"2.0","method":"ping","id":1}\n')
                        check.stdin.flush()
                        if check.stdout.readline():
                            check.stdin.close()
                            check.wait(5)
                            time.sleep(.2)
                            break
                    finally:
                        watchdog.cancel()
            time.sleep(.1)
        else:raise TimeoutError('Test host unavailable')
        yield exe
    finally:
        if proc.poll() is None:proc.terminate()
        proc.wait(timeout=10)
