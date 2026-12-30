"""Two actual MCP clients on a temporary IPv4 loopback-only YGOPro server."""
import asyncio, os, socket, sqlite3, subprocess, tempfile, uuid, sys
from contextlib import asynccontextmanager
from pathlib import Path
from smoke import ROOT,ClientSession,StdioServerParameters,stdio_client

runtime=ROOT/'build/sideraygo-portable'
bin_dir=Path(os.getenv('SIDERA_BIN',runtime/'versions'/(runtime/'current.txt').read_text().strip()))
data=ROOT/'build/dev-data'
exe=os.getenv('SIDERA_MCP_EXE',str(ROOT/'SideraYGO.exe'))
match='--match' in sys.argv

@asynccontextmanager
async def client(attach=False):
    args=['--mcp','--attach'] if attach else ['--mcp','--data-root',str(data)]
    params=StdioServerParameters(command=exe,args=args)
    async with stdio_client(params) as (r,w):
        async with ClientSession(r,w) as c:
            await c.initialize()
            async def call(tool,expect=None,**kwargs):
                res=await c.call_tool('sidera_'+tool,kwargs)
                if expect:
                    assert res.isError and expect in res.content[0].text,(tool,res.content)
                    return
                assert not res.isError,(tool,res.content)
                return res.structuredContent
            yield call

def stamp(s):
    return dict(sessionId=s['sessionId'],expectedSeq=s['seq'],commandId=uuid.uuid4().hex)

async def wait_room(call,pred):
    for n in range(100):
        s=await call('room')
        if pred(s['room']):return s
        if s['error']:raise RuntimeError(s['error'])
        await asyncio.sleep(.05)
    raise AssertionError(s)

async def run(port,name):
    async with client('--attach' in sys.argv) as a,client() as b:
        assert not (await a('status'))['active']
        args=dict(address='127.0.0.1',port=port,password='mcp-local')
        await a('create',commandId='create',roomName='MCP',nickname='A',match=match,startLP=1 if match else 8000,**args)
        await wait_room(a,lambda r:r['phase']=='lobby' and r['host'] and not r['observer'])
        async def join():
            await b('join',commandId=uuid.uuid4().hex,nickname='B',**args)
            return await wait_room(b,lambda r:r['phase']=='lobby' and not r['observer'])
        x=await join()
        await b('leave',**stamp(x))
        await wait_room(a,lambda r:not r['players'][1]['name'])
        await join()
        print('Lobby, leave and rejoin PASS',flush=True)
        for call in (a,b):
            deck=next(d for d in (await call('decks'))['decks'] if d['name']==name)
            s=await wait_room(call,lambda r:all(p['name'] for p in r['players']) and (call==a or r['players'][0]['ready']))
            if call==b:await b('start_duel','NOT_STARTABLE',**stamp(s))
            if call==a:
                released=await call('control',**stamp(s),op='release')
                assert released['status']=='manual'
                s=await call('control',**stamp(released),op='resume')
            await call('ready',**stamp(s),deckId=deck['deckId'])
            await wait_room(call,lambda r:r['ready'] and not r['readyPending'])
        s=await wait_room(a,lambda r:all(p['ready'] for p in r['players']))
        await a('practice','WRONG_MODE',op='undo',**stamp(s))
        await a('start_duel',**stamp(s))
        print('Ready, start and practice lockout PASS',flush=True)
        summoned=set()
        for _ in range(200):
            for n,call in enumerate((a,b)):
                s=await call('state',sessionId=(await call('room'))['sessionId'])
                if s['error']:raise RuntimeError(s['error'])
                room=s['room']
                if match and room['phase']=='ended':
                    assert room['gameNumber']==2 and max(room['ownWins'],room['opponentWins'])==2,room
                    print('Match, side submission, score PASS',flush=True)
                    for player in (a,b):
                        end=await wait_room(player,lambda r:r['phase']=='ended')
                        if end['control']:await player('leave',**stamp(end))
                    return
                if match and room['phase']=='siding' and not room['sideSubmitted']:
                    await call('side_submit',**stamp(s),deckId=deck['deckId'])
                    print(n,'side submitted',flush=True)
                    continue
                battle=s['battle']
                if battle:
                    assert not battle['opponent']['hand']['known']
                    assert not battle['opponent']['extra']['known']
                    assert not battle['self']['deck']['known']
                    if len(summoned)==2 and battle['self']['monsters']['count'] and battle['opponent']['monsters']['count']:
                        print('Both summons, turn change, hidden zones PASS',flush=True)
                        return
                q=s['question']
                if not q:continue
                opts=q['choices']
                if '猜拳' in q['title']:opt=opts[1-n]
                elif match and q['message'] in (10,11):
                    op='attack' if q['message']==10 else 'end_phase' if n==0 else (
                        'battle_phase' if battle['self']['monsters']['count'] else 'summon')
                    opt=next(x for x in opts if x.get('op')==op)
                elif q['message']==11:
                    op='end_phase' if n in summoned else 'summon'
                    opt=next(x for x in opts if x.get('op')==op)
                    if op=='summon':summoned.add(n)
                else:opt=next((x for x in opts if x.get('label')=='不连锁'),opts[0])
                print(n,q['title'][:30],opt.get('label'),flush=True)
                if '猜拳' in q['title']:
                    await call('leave','DUEL_IN_PROGRESS',**stamp(s))
                args=dict(**stamp(s),questionId=q['id'],answer=dict(type='pick',ids=[opt['id']]))
                reply=await call('act',**args)
                assert reply==await call('act',**args)
            await asyncio.sleep(.05)
        raise AssertionError(str(s)[:500])

def main():
    with tempfile.TemporaryDirectory() as work,socket.socket() as sock:
        sock.bind(('127.0.0.1',0))
        port=sock.getsockname()[1]
        sock.close()
        db=sqlite3.connect((data/'cards.cdb').as_uri()+'?mode=ro',uri=True)
        codes=[str(c[0]) for c in db.execute('select id from datas where type=17 and alias=0 and (ot&3)=3 and (level&255)<=4 and atk>0 and atk<2000 order by id limit 14') for _ in range(3)][:40]
        db.close()
        with tempfile.NamedTemporaryFile(mode='w',dir=data/'deck',suffix='.ydk',delete=False) as f:
            f.write('#main\n'+'\n'.join(codes)+'\n#extra\n!side\n')
        attached=None
        try:
            if '--attach' in sys.argv:
                dest=runtime/'resources/user/deck'/Path(f.name).name
                with dest.open('xb') as out:
                    attached=dest
                    out.write(Path(f.name).read_bytes())
            with subprocess.Popen([str(bin_dir/'SideraEngine.exe'),'--host',str(port),'--data',str(data),'--work',work,'--loopback'],
                                  cwd=bin_dir,stdin=subprocess.PIPE,stdout=subprocess.PIPE) as p:
                try:
                    assert p.stdout.readline().strip()==b'READY'
                    asyncio.run(asyncio.wait_for(run(port,Path(f.name).name),75))
                finally:
                    p.stdin.close()
                    try:p.wait(5)
                    except subprocess.TimeoutExpired:p.kill()
        finally:
            Path(f.name).unlink()
            if attached:attached.unlink()
if __name__=='__main__':main()
