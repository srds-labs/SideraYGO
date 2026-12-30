"""End-to-end MCP stdio test with the local 2027.01 皮呐 fixture."""
import asyncio, sys, os
from pathlib import Path
from server import ROOT
from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client

async def test(c):
    await c.initialize()
    names=[t.name for t in (await c.list_tools()).tools]
    print('Tools',names,flush=True)
    assert len(names)==(10 if '--legacy' in sys.argv else 18)
    async def call(tool,expect=None,**args):
        result=await c.call_tool('sidera_'+tool,args)
        if expect:
            assert result.isError and expect in result.content[0].text,result
            return
        assert not result.isError,result.content
        return result.structuredContent
    print(await call('status'))
    deck=next(x for x in (await call('decks'))['decks'] if x['name'].endswith('/皮呐.ydk'))
    data=await call('deck',deckId=deck['deckId'])
    assert [len(data[k]) for k in ('main','extra','side')]==[40,15,15]
    card=(await call('cards',codes=[101308015,14558127]))['cards'][0]
    print('Card',str(card)[:175],flush=True)
    assert '呸噜噜' in str(card)
    opening=[101308015,101308056,71599345,14558127,10045474]
    async def ready(s):
        for _ in range(15):
            if s['status']!='resolving':break
            s=await call('wait',sessionId=s['sessionId'],afterSeq=s['seq'],timeoutMs=1000)
        print(s['status'],s['seq'],s['error'],str(s['question'])[:440],flush=True)
        assert s['status']=='decision',s
        return s
    s=await ready(await call('start',commandId='start',deckId=deck['deckId'],opening=opening))
    def hand(st):return sorted(x['code'] for x in st['battle']['self']['hand']['known'])
    assert hand(s)==sorted(opening),hand(s)
    sid=s['sessionId']
    for j in range(18):
        q=s['question']
        if q['message']==11:
            op='activate' if 101308015 not in hand(s) else 'summon'
            opt=next(x for x in q['choices'] if x.get('op')==op and x.get('code')==101308015)
        elif q['kind']=='many':opt=next(x for x in q['choices'] if x.get('code')==101308016)
        elif q['kind']=='zones':opt=q['choices'][0]
        else:opt=next((x for x in q['choices'] if '不发动' in x['label'] or '不连锁' in x['label']),q['choices'][0])
        args=dict(sessionId=sid,expectedSeq=s['seq'],questionId=q['id'],commandId=str(j),answer=dict(type='pick',ids=[opt['id']]))
        if not j:await call('act','INVALID_CHOICE',**dict(args,commandId='invalid',answer=dict(type='pick',ids=['bad'])))
        r=await call('act',**args)
        assert r==await call('act',**args)
        if not j:await call('act','STALE_DECISION',**dict(args,commandId='stale'))
        s=await ready(await call('state',sessionId=sid))
        if 101308016 in hand(s):break
    assert 101308016 in hand(s)
    print('Search OK',hand(s))
    for op in ('undo','retry_same_deal','stop'):
        s=await call('practice',sessionId=s['sessionId'],expectedSeq=s['seq'],commandId=op,op=op)
        if op!='stop':s=await ready(s)
        if op=='retry_same_deal':assert hand(s)==sorted(opening)
    assert s['status']=='ended'
    s=await ready(await call('start',commandId='random',deckId=deck['deckId']))
    assert len(hand(s))==5
    print('Random hand',hand(s))
    s=await call('practice',sessionId=s['sessionId'],expectedSeq=s['seq'],commandId='stop-random',op='stop')
    assert s['status']=='ended'
    print('PASS')

async def main():
    if '--legacy' in sys.argv:
        params=StdioServerParameters(command=sys.executable,args=['-B','-X','utf8',str(ROOT/'tools/agent/server.py')])
    else:
        args=['--mcp']
        if '--fixture' in sys.argv:args+=['--data-root',str(ROOT/'build/dev-data')]
        if '--show' in sys.argv:args.append('--show')
        params=StdioServerParameters(command=os.getenv('SIDERA_MCP_EXE',str(ROOT/'SideraYGO.exe')),args=args)
    async with stdio_client(params) as (r,w):
        async with ClientSession(r,w) as c:await asyncio.wait_for(test(c),60)
if __name__=='__main__':asyncio.run(main())
