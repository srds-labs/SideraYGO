"""Exercise an isolated window."""
import asyncio,os,subprocess
from contextlib import asynccontextmanager
from smoke import ROOT,ClientSession,StdioServerParameters,stdio_client,test

from sandbox import sandbox,window
args=['--mcp','--attach']
@asynccontextmanager
async def connect():
    async with stdio_client(StdioServerParameters(command=exe,args=args)) as (r,w):
        async with ClientSession(r,w) as c:
            await c.initialize()
            async def call(tool,expect=None,**params):
                res=await c.call_tool('sidera_'+tool,params)
                if expect:
                    assert res.isError and expect in res.content[0].text,res
                    return
                assert not res.isError,res.content
                return res.structuredContent
            yield call

async def main():
    async with connect() as call:
        status=await call('status')
        print('Connected',status,flush=True)
        assert not status['active'] and not status['busy']
        if not status.get('networkEnabled'):
            await call('join','NETWORK_DISABLED',address='127.0.0.1',port=1,nickname='test',commandId='disabled')
            print('Network permission guard PASS',flush=True)
        other=subprocess.run([exe,*args],input=b'',capture_output=True,timeout=6)
        assert other.returncode==3 and b'another MCP' in other.stderr,other
        deck=next(x for x in (await call('decks'))['decks'] if x['name']=='2027.01/皮呐.ydk')
        s=await call('start',commandId='start',deckId=deck['deckId'])
        while s['status']=='resolving':
            s=await call('wait',sessionId=s['sessionId'],afterSeq=s['seq'],timeoutMs=1000)
        assert s['status']=='decision',s
        hand=s['battle']['self']['hand']['known']
        assert len(hand)==5
        print('Disconnecting', [x['name'] for x in hand],flush=True)
    await asyncio.sleep(.35)
    async with connect() as call:
        st=await call('status')
        print('Reconnected',st,flush=True)
        assert st['practice'] and not st['control'] and st['sessionId']!=s['sessionId']
        await call('state','SESSION_REPLACED',sessionId=s['sessionId'])
        m=await call('state',sessionId=st['sessionId'])
        assert m['status']=='manual' and m['battle']['self']['hand']['known']==hand
        async def control(state,op,key):
            return await call('practice',sessionId=state['sessionId'],expectedSeq=state['seq'],op=op,commandId=key)
        a=await control(m,'resume','take')
        assert a['question']['choices']==s['question']['choices']
        b=await control(a,'release','give')
        assert b['status']=='manual'
        await call('practice','STALE_DECISION',sessionId=b['sessionId'],expectedSeq=a['seq'],op='stop',commandId='bad')
        a=await control(b,'resume','again')
        assert a['status']=='decision'
        assert (await control(a,'stop','stop'))['status']=='ended'
    print('Reconnect, lockout, resume, release PASS',flush=True)
    await asyncio.sleep(.4)
    async with stdio_client(StdioServerParameters(command=exe,args=args)) as (r,w):
        async with ClientSession(r,w) as c:await test(c)
if __name__=='__main__':
    with sandbox() as profile,window(profile) as exe:
        asyncio.run(asyncio.wait_for(main(),80))
