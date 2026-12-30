"""Local Sidera MCP host. Run with Python 3.14 and the bundled SDK dependencies."""
import asyncio, atexit, hashlib, json, os, site, subprocess, sys, time, uuid
from pathlib import Path
from typing import Literal
ROOT = Path(__file__).resolve().parents[2]
BUILD = ROOT / 'build'
sys.path.insert(0, str(BUILD / 'agent-libs'))
site.addsitedir(str(BUILD / 'agent-libs'))
from mcp.server.fastmcp import FastMCP
from pydantic import BaseModel, ConfigDict, Field
from typing import Annotated, Any

mcp = FastMCP('sidera')
DATA = BUILD / 'dev-data'
proc = None
seq, session, prev = 0, '', None
memo = {}
lock = asyncio.Lock()
def close():
    if proc and proc.poll() is None:
        proc.stdin.close()
        try: proc.wait(3)
        except subprocess.TimeoutExpired: proc.kill()
atexit.register(close)

def exchange(cmd, **params):
    global proc
    if proc is None:
        base = BUILD / 'sideraygo-portable'
        exe = base/'versions'/(base/'current.txt').read_text(encoding='utf-8-sig').strip()/'SideraYGO.exe'
        env = os.environ.copy()
        if '--show' not in sys.argv:
            env.update(QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software')
        proc = subprocess.Popen([str(exe),'--agent-pipe','--offline','--data-root',str(DATA)],
            cwd=exe.parent, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    if proc.poll() is not None: raise RuntimeError('CLIENT_EXITED')
    proc.stdin.write(json.dumps(dict(cmd=cmd,**params),ensure_ascii=False).encode()+b'\n')
    proc.stdin.flush()
    line = proc.stdout.readline()
    if not line: raise RuntimeError('CLIENT_EXITED')
    result=json.loads(line)
    if 'error' in result: raise ValueError(result['error'])
    return result

def decks():
    root=(DATA/'deck').resolve()
    for f in root.rglob('*.ydk'):
        if not f.resolve().is_relative_to(root) or f.stat().st_size>65536: continue
        raw=f.read_bytes()
        name=f.relative_to(root).as_posix()
        key=hashlib.sha256(name.encode()+b'\0'+raw).hexdigest()[:24]
        d=dict(main=[],extra=[],side=[])
        zone=None
        for line in raw.decode('utf-8-sig','replace').splitlines():
            s=line.strip()
            if s in ('#main','#extra','!side'):zone=s[1:]
            elif zone and s.isascii() and s.isdigit() and len(s)<=10:d[zone].append(int(s))
        yield key,name,d

def deck_by_id(key):
    for k,n,d in decks():
        if k==key:return d
    raise ValueError('UNKNOWN_DECK')

def update(raw,reset=False):
    global prev,session,seq
    if reset:session=uuid.uuid4().hex;seq=0;prev=None
    if raw!=prev:seq+=1;prev=raw
    q=raw.get('question')
    pending=bool(raw.get('pending')) or (q is not None and (q.get('summonPending') or not q.get('mode')))
    if pending:q=None
    status='decision' if q else 'resolving' if pending or raw['busy'] or raw['practice'] else 'ended'
    if not raw['owned'] and raw['active']:status='manual'
    state=dict(sessionId=session,seq=seq,status=status,canUndo=raw['canUndo'],question=None,
               battle=raw.get('battle'),error=raw.get('errorText',''),canSaveReplay=bool(raw.get('canSaveReplay')) and not pending)
    if q:
        mode=q['mode']
        kind={'single':'one','rps':'one','turnOrder':'one','position':'one','cards':'many',
              'places':'zones','sort':'order','sum':'sum','mask':'mask','tribute':'tribute',
              'counters':'counters','declareCard':'declare'}.get(mode,'manual')
        if q['message']==26:kind='toggle'
        if kind=='manual':state['status']='manual';return state
        allowed=[{'counters':'allocate','declare':'declare'}.get(kind,'pick')]
        if q.get('cancelable'):allowed.append('finish' if q.get('finishable') else 'cancel')
        choices=[]
        for j,v in enumerate(q['options']):
            opt={k:v[k] for k in ('code','name','label','action','description','descriptionId','phase',
                 'position','location','available','alreadySelected','sumValue','releaseParam','sub') if k in v}
            opt['op']=v.get('op',{8:'battle_phase',256:'main2',512:'end_phase'}.get(v.get('phase'),kind))
            if 'relativePlayer' in v:opt['controller']='opponent' if v['relativePlayer'] else 'self'
            if 'sequence' in v:opt['slot']=v['sequence']
            if v.get('instance'):opt['ref']=str(v['instance'])
            choices.append(dict(opt,id=str(j)))
        question={k:q[k] for k in ('title','message','min','max','counterRequired','counterType','materialHint',
            'sumTarget','sumMode','tributeMin','tributeMax','eventContext','actingPlayer') if k in q}
        if 'requiredCards' in q:question['requiredCards']=[{k:v[k] for k in ('code','label','sumValue') if k in v} for v in q['requiredCards']]
        state['question']=dict(question,kind=kind,id=f"{session}.{seq}.{q['serial']}",allowed=allowed,choices=choices)
    return state

def check(sid):
    if not session or sid!=session:raise ValueError('SESSION_REPLACED')

def once(cid,payload,run):
    if not cid or len(cid)>128:raise ValueError('INVALID_COMMAND_ID')
    if cid in memo:
        old,reply=memo[cid]
        if old!=payload:raise ValueError('ID_CONFLICT')
        return reply
    if len(memo)>=10000:raise ValueError('CACHE_FULL')
    reply=run()
    memo[cid]=(payload,reply)
    return reply

@mcp.tool()
async def sidera_status()->dict[str,Any]:
    """Check isolated local practice client. No access to MyCard or live games."""
    async with lock:
        r=exchange('read')
        return dict(version='0.1',mode='practice',active=r['active'],busy=r['busy'],control=r['owned'],sessionId=session)

@mcp.tool()
async def sidera_decks(category:str='')->dict[str,Any]:
    """List sandbox YDK decks. Use returned deckId to start practice."""
    return {'decks':[dict(deckId=k,name=n,counts={z:len(v) for z,v in d.items()}) for k,n,d in decks() if n.startswith(category)]}

@mcp.tool()
async def sidera_deck(deckId:str)->dict[str,Any]:
    """Read card codes in main, extra and side, including duplicates."""
    return deck_by_id(deckId)

Code=Annotated[int,Field(strict=True,gt=0,le=4294967295)]
@mcp.tool()
async def sidera_cards(codes:list[Code])->dict[str,Any]:
    """Read local card details for 1 to 32 card codes."""
    if not 1<=len(codes)<=32:raise ValueError('BAD_COUNT')
    async with lock:return exchange('cards',codes=codes)

@mcp.tool()
async def sidera_start(deckId:str,commandId:str,opening:list[Code]|None=None)->dict[str,Any]:
    """Start an isolated duel. Optional 1-20 main deck cards as fixed opening. Use a unique commandId."""
    def start():
        p=dict(deck=deck_by_id(deckId))
        if opening is not None:p['opening']=opening
        return update(exchange('start',**p),True)
    async with lock:return once(commandId,('start',deckId,opening),start)

@mcp.tool()
async def sidera_state(sessionId:str)->dict[str,Any]:
    """Read current practice battle and legal choices. Use only this question's IDs."""
    async with lock:
        check(sessionId)
        return update(exchange('read'))

@mcp.tool()
async def sidera_wait(sessionId:str,afterSeq:int,timeoutMs:int=15000)->dict[str,Any]:
    """Wait for a newer snapshot. Call again if still resolving. Timeout never plays a move."""
    until=time.monotonic()+max(0,min(30000,timeoutMs))/1000
    while True:
        s=await sidera_state(sessionId)
        if s['seq']>afterSeq or s['status'] in ('ended','manual'):return s
        if time.monotonic()>=until:return dict(s,timedOut=True)
        await asyncio.sleep(.09)

class Strict(BaseModel):
    model_config=ConfigDict(extra='forbid')
class Pick(Strict):
    type:Literal['pick']
    ids:list[str]=Field(min_length=1,max_length=255)
class Amount(Strict):
    id:str
    count:int=Field(strict=True,ge=0,le=65535)
class Allocate(Strict):
    type:Literal['allocate']
    amounts:list[Amount]=Field(min_length=1,max_length=255)
class Declare(Strict):
    type:Literal['declare']
    code:Code
class End(Strict):
    type:Literal['finish','cancel']

def write(sid,expected,op,questionId=None,answer=None):
    check(sid)
    raw=exchange('read')
    state=update(raw)
    if not raw['owned'] or seq!=expected:raise ValueError('STALE_DECISION')
    req=raw.get('question',{})
    params=dict(generation=raw['generation'],serial=req.get('serial',-1))
    if answer:
        q=state['question']
        if not q or q['id']!=questionId:raise ValueError('STALE_DECISION')
        if op not in q['allowed']:raise ValueError('INVALID_CHOICE')
        options={c['id']:j for j,c in enumerate(q['choices'])}
        if op in ('pick','allocate'):
            keys=answer.ids if op=='pick' else [a.id for a in answer.amounts]
            if len(set(keys))!=len(keys) or not set(keys)<=options.keys():raise ValueError('INVALID_CHOICE')
            if op=='pick':params['values']=[options[i] for i in keys]
            else:
                amounts=[0]*len(options)
                for a in answer.amounts:amounts[options[a.id]]=a.count
                params['values']=amounts
        if op=='declare':params['code']=answer.code
    result=update(exchange(op,**params),op in ('undo','retry_same_deal'))
    return result

@mcp.tool()
async def sidera_act(sessionId:str,expectedSeq:int,questionId:str,commandId:str,answer:Pick|Allocate|Declare|End)->dict[str,Any]:
    """Answer one pending question. Use pick with string ids, allocate, declare, finish or cancel. Reread state afterwards."""
    def go():
        r=write(sessionId,expectedSeq,answer.type,questionId,answer)
        return dict(commandId=commandId,accepted=True,sessionId=sessionId,seq=r['seq'])
    async with lock:return once(commandId,('act',sessionId,expectedSeq,questionId,answer),go)

@mcp.tool()
async def sidera_save_replay(sessionId:str,expectedSeq:int,commandId:str,name:str='')->dict[str,Any]:
    """Save an active practice replay before stopping. Optional name is a filename, not a path."""
    def save():
        check(sessionId)
        raw=exchange('read')
        s=update(raw)
        if not raw['owned'] or seq!=expectedSeq:raise ValueError('STALE_DECISION')
        if not s['canSaveReplay']:raise ValueError('REPLAY_UNAVAILABLE')
        return exchange('save_replay',name=name,generation=raw['generation'],serial=(raw.get('question') or {}).get('serial',-1))
    async with lock:return once(commandId,('save_replay',sessionId,expectedSeq,name),save)

@mcp.tool()
async def sidera_practice(sessionId:str,expectedSeq:int,commandId:str,op:Literal['undo','retry_same_deal','stop'])->dict[str,Any]:
    """Undo, retry the same deal or stop this practice. Use the new sessionId after undo/retry."""
    async with lock:return once(commandId,(op,sessionId,expectedSeq),lambda:write(sessionId,expectedSeq,op))

if __name__=='__main__':
    mcp.run(transport='stdio')
