"""Regression for the hand summon preview, discard and replay export."""
import asyncio, os, sys, uuid
from pathlib import Path
from smoke import ROOT, ClientSession, StdioServerParameters, stdio_client
from server import update

for transient in ({'summonPending':True},{'serial':3},{'mode':'cards','summonPending':True}):
    s=update(dict(question=transient,active=True,busy=False,practice=True,owned=True,canUndo=True),True)
    assert s['status']=='resolving' and s['question'] is None and not s['canSaveReplay']

async def run(c):
    await c.initialize()
    async def call(tool,**params):
        res=await c.call_tool('sidera_'+tool,params)
        assert not res.isError,res.content
        return res.structuredContent
    deck=next(d for d in (await call('decks'))['decks'] if d['name']=='2027.01/皮呐.ydk')
    opening=[58143852,27204311,101308015,101308056,14558127]
    s=await call('start',deckId=deck['deckId'],opening=opening,commandId='start')
    sid=s['sessionId']
    chosen=False
    for i in range(20):
        while s['status']=='resolving':
            assert not s['question']
            s=await call('wait',sessionId=sid,afterSeq=s['seq'],timeoutMs=1500)
        q=s['question']
        assert s['status']=='decision' and q,s['status']
        me=s['battle']['self']
        def codes(zone):return [v.get('code') for v in me[zone]['known']]
        opts=q['choices']
        print(q['title'],[v.get('label') for v in opts][:8],flush=True)
        if 58143852 in codes('monsters') and 27204311 in codes('grave') and q['message']==11:break
        if q['message']==11:
            opt=next(x for x in opts if x.get('op')=='special' and x.get('code')==58143852)
        elif q['kind']=='many':
            opt=next(x for x in opts if x.get('code')==27204311)
            chosen=True
        else:
            opt=next((x for x in opts if x.get('label') in ('不连锁','否','不发动')),opts[0])
        await call('act',sessionId=sid,expectedSeq=s['seq'],questionId=q['id'],commandId=str(i),
                   answer=dict(type='pick',ids=[opt['id']]))
        s=await call('state',sessionId=sid)
    else:raise AssertionError('summon did not finish')
    assert chosen and s['canSaveReplay']
    args=dict(sessionId=sid,expectedSeq=s['seq'],commandId='save',name='见习魔术师-特召-'+uuid.uuid4().hex[:8])
    result=await call('save_replay',**args)
    assert result==await call('save_replay',**args)
    await call('practice',sessionId=sid,expectedSeq=s['seq'],commandId='stop',op='stop')
    return result

async def main():
    if '--legacy' in sys.argv:
        params=StdioServerParameters(command=sys.executable,args=['-B','-X','utf8',str(ROOT/'tools/agent/server.py')])
    else:
        args=['--mcp']
        if '--fixture' in sys.argv:args+=['--data-root',str(ROOT/'build/dev-data')]
        params=StdioServerParameters(command=os.getenv('SIDERA_MCP_EXE',str(ROOT/'SideraYGO.exe')),args=args)
    async with stdio_client(params) as (r,w):
        async with ClientSession(r,w) as c:result=await asyncio.wait_for(run(c),45)
    p=Path(result['path'])
    content=p.read_bytes()
    assert len(content)==result['size'] and content.startswith((b'yrp1',b'yrp2',b'SYPR1\n'))
    print('PASS',result)
if __name__=='__main__':asyncio.run(main())
