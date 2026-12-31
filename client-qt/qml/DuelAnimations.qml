import QtQuick
import "Theme.js" as Theme
import QtQuick.Controls
import "CardGeometry.js" as Geometry
import "AttackEffects.js" as AttackEffects

// 场面消息由 DuelSession 按原版顺序调度；这一层只呈现当前事件，不接收点击。
Item {
    id: animationSurface
    enabled: false
    property var locate: function(location) { return null }
    property DeckReveal deckReveal
    property real entryProgress: 1
    property bool compactPiles: false
    property FrameWorkQueue workQueue
    // mapToItem 不跟踪祖先的镜头变换。进场抽牌在每一帧按当前牌堆和手牌栏重新投影。
    function entryPoint(location, initial) {
        return Qt.binding(() => {
            if (animationSurface.entryProgress === 0) return initial
            const current = animationSurface.locate(location)
            return current ? Geometry.normalized(current) : initial
        })
    }
    // 延迟出发、飞行途中收放 Tab 和连续进墓时，按实例重新定位，不锁死在首帧堆顶。
    function motionPoint(spot,card,initial,kind) {
        const pile=[16,32,64].includes(spot.location) && !collecting
        const location=pile ? Object.assign({},spot,{spreadCard:card}) : spot
        const w=width,h=height
        return Qt.binding(()=>{
            // 保留批次共享的首帧投影。只有窗口尺寸改变或展开牌堆时重新定位。
            const cw=animationSurface.width,ch=animationSurface.height
            const resized=cw!==w || ch!==h
            if (!resized && (!pile || (animationSurface.compactPiles && !initial.spread)))return initial
            const current=animationSurface.locate(location,kind)
            return current && (resized || current.spread || initial.spread) ? Geometry.normalized(current) : initial
        })
    }
    property Item noticeHost
    readonly property real chainOpacity: noticeHost && !centerOccupied ? banner.chainOpacity : 1
    readonly property var gestureResult: flights.find(f=>f.motion==="rps")?.event ?? null
    readonly property real noticeWidth: banner.visible ? Math.ceil(banner.width)
        : !centerOccupied && gestureResult ? 324 : 0
    property point presentationCenter: Qt.point(width/2, height/2)
    readonly property real showCardHeight:Math.min(300,height*0.36)
    readonly property real handDisplayHeight:Math.min(320,height*0.36)
    // 按屏幕方向取朝下的边，兼容对方倒置卡、横置守备和有厚度的墓地牌堆。
    function activationEdge(from,card) {
        const spot=card.defensePosition ? Object.assign({},from,{position:4}) : from
        const corners=locate(Object.assign({},spot,{spreadCard:card}))?.corners
        if(!corners)return null
        const [a,b]=corners.slice().sort((p,q)=>q.y-p.y)
        // 墓地起点沿下沿稍微偏向场外，仍与卡面相接。
        const x=(a.x+b.x)/2, y=(a.y+b.y)/2
        const offset=from.location===16 ? Math.abs(a.x-b.x)*0.25*(from.player ? -1 : 1) : 0
        return Qt.point(x+offset,y)
    }
    property var flights: []
    property bool exitingPractice:false
    property bool collectingSide:false
    readonly property bool collecting:exitingPractice || collectingSide
    property var heldInstances:[]
    property var collectionStart:[0,0]
    property var collectionTarget:[0,0]
    property real collectionProgress:0
    readonly property var collectionCounts:collecting?collectionTarget.map((target,i)=>({player:i>>1,location:i%2?64:1,
        count:Math.round(collectionStart[i]+(target-collectionStart[i])*collectionProgress)})):[]
    signal practiceCollected()
    signal sideCollected()
    property bool centerOccupied: false
    property var inputRequest: null
    readonly property bool answering: inputRequest?.serial !== undefined
    onInputRequestChanged: if(inputRequest?.serial !== undefined) prepareInput(inputRequest.options || [])
    // 询问到来时，把结果留在问题上方，牌桌中央交给输入。读完前不再跳回中央。
    readonly property real resultY: height*0.095
    function prepareInput(options) {
        dismissPhase()
        if (!flights.length) return
        const ids=new Set(options.map(o=>o.instance).filter(id=>id>0))
        const ready=new Set()
        for (const f of flights.slice()) {
            if (f.motion==="showCard") {
                const link=inputRequest?.responseLink
                if(f.handActivation && (!f.opponentHand || (link?.shownCode && f.card.instance===link.instance)))ready.add(f)
                else f.raised=true
            }
            else if (f.motion==="dice") f.raised=true
            // 展示卡通常不是可响应卡。计时抢先到达时也必须交还中央，连锁询问接续卡名。
            else if (f.activationReveal) {
                ready.add(f)
                // 非连锁选卡没有卡名行，改为在原手牌上提示，不阻塞点选。
                if(!inputRequest?.responseLink?.shownCode && !ids.has(f.instance))
                    pulseHand(f.instance,620)
            }
            // 只把本次可选的实例交还给牌桌。目标提示、原地光效和其他飞牌继续。
            else if (ids.has(f.instance) && ["move","position","shuffleHand","shuffleSet","appear","peek","reveal"].includes(f.motion))
                ready.add(f)
        }
        // 同一询问交还一组实例时，仅通知牌堆、手牌和场格一次。
        if (!ready.size)return
        flights=flights.filter(f=>!ready.has(f))
        for(const f of ready)retire(f)
    }
    property real phaseUnit: 1
    readonly property bool phaseVisible: banner.phase && banner.visible
    function dismissPhase() { if (banner.phase) banner.clear() }
    property double hintedZones: 0
    Timer {id: zoneHintTimer;interval: 667;onTriggered: animationSurface.hintedZones=0}
    readonly property int activeCount: flights.length
    property bool lifeBusy: false

    // 仅显式诊断时观察窗口交帧，不新建轮询计时器。空闲和最小化的间隔不算动画慢帧。
    property int slowFrameMs: 0
    Connections {
        id: frameTrace
        target: animationSurface.slowFrameMs>0 ? animationSurface.Window.window : null
        property double last: 0
        property string motion: ""
        property int count: 0
        function onVisibilityChanged() { last=0 }
        function onFrameSwapped() {
            const now=Date.now()
            if(last && now-last>=animationSurface.slowFrameMs)
                console.info("DuelFrame gapMs="+(now-last)+" motion="+motion+" flights="+count)
            last=animationSurface.presentationBusy || animationSurface.activeCount ? now : 0
            if(!last)return
            motion=animationSurface.flights[0]?.motion || (animationSurface.lifeBusy ? "life"
                : animationSurface.deckReveal?.moving ? "deckReveal" : "banner")
            count=animationSurface.activeCount
        }
    }
    // 原地光效可以和新指令并行，不能压住操作提示或禁用练习按钮。
    readonly property bool presentationBusy: lifeBusy || !!deckReveal?.moving || flights.some(f=>f.motion!=="localCue") || banner.blocking
    // 等待后续消息才能落位的超量素材不是正在播放的动画，不能阻塞录像推进。
    readonly property bool transitionBusy: lifeBusy || !!deckReveal?.moving || flights.some(f=>f.motion!=="overlayHold" && f.motion!=="localCue" && !f.releasingHand) || banner.blocking
    // filter 每次都创建新数组。只有成员或顺序变化时才通知牌桌和手牌。
    component FlightList: QtObject {
        required property var items
        property var current: []
        onItemsChanged: {
            if (items.length !== current.length || items.some((item,i)=>item !== current[i]))
                current = items
        }
    }
    // 取对象与效果提示只是原地高亮，不能从侧栏列表或场上牌堆移除实体卡。
    readonly property var movingInstances: movingCards.current
    FlightList {
        id: movingCards
        items: heldInstances.concat(deckReveal?.instances || [],flights
            .filter(f => f.motion!=="target" && f.motion!=="highlight" && f.motion!=="localCue"
                && !(f.motion==="reveal" && f.waitingInPile))
            .map(f => f.instance).filter(id => id > 0))
    }
    // 关系数据可能先于分批提示到达，等待中的对象也要收到进度，避免先露出完整边框。
    readonly property var fieldHints: hints.current
    FlightList { id: hints; items: flights.filter(f => f.fieldHint && (f.motion==="target" || f.departed)) }
    readonly property var attackMotion: flights.find(f=>f.motion==="attack") || null
    property var attackDeclaration: null
    readonly property var activationCues: activations.current
    FlightList { id: activations; items: flights.filter(f=>f.motion==="localCue" && f.style==="activate") }
    readonly property var handCues: handShows.current
    FlightList { id: handShows; items: flights.filter(f=>f.motion==="localCue" && f.style==="handShow") }
    // 对方公开卡仍可在上方读牌，手牌行的抬牌效果跟随最新发动。
    readonly property var handActivation: flights.reduce((last,f)=>f.handActivation ? f : last,null)
    readonly property var targetHints: fieldHints.filter(f => f.motion==="target")
    // 多个牌堆对象共用牌桌上沿，和中央的连锁询问分开。不改变牌堆顺序和点击区域。
    Grid {
        id: pileTargets
        objectName: "pileTargetRow"
        readonly property var hints: animationSurface.targetHints.filter(h=>h.pileGroup)
        readonly property var firstSpot: pileTargets.hints[0]?.sourceLocation
        readonly property bool common: !!firstSpot && pileTargets.hints.every(h=>
            h.sourceLocation.location===firstSpot.location && h.sourceLocation.player===firstSpot.player)
        function label(spot) { return (spot.player?"对方":"我方")+(spot.location===32?"除外":"墓地") }
        readonly property real room: Math.min(animationSurface.width*0.64,animationSurface.height)
        readonly property real unit: Math.min(animationSurface.height/(800*Math.max(1,Math.ceil(pileTargets.hints.length/columns))),
                                             room/(columns*72+(common?66:0)))
        columns: Math.max(1,Math.min(11,pileTargets.hints.length))
        spacing: 9*unit
        x: animationSurface.presentationCenter.x-width/2+(common?33*unit:0)
        y: 5*unit
        visible: pileTargets.hints.length>0 && (!animationSurface.centerOccupied || animationSurface.answering)
        Repeater {
            model: pileTargets.hints
            delegate: Column {
                required property var modelData
                readonly property var spot: modelData.sourceLocation
                readonly property bool banished: spot.location===32
                readonly property string key: (spot.player?"opponent":"own")+(banished?"Banished":"Grave")
                readonly property var card: client.scene[key]?.find(c=>c.instance===modelData.instance)
                spacing: 2*pileTargets.unit
                CardTile {
                    objectName: "pileTarget-"+modelData.instance
                    width: (pileTargets.common?60:51)*pileTargets.unit; height: width*254/177
                    compact: true; traceable: false; effectActive: false; showName: false
                    targetHint: modelData
                    cardData: card?.code && card.known && !card.faceDown && !card.viewLocked && !card.inferred
                        ? card : ({kind:"hidden",known:false,relativePlayer:spot.player,location:spot.location})
                }
                Text {
                    visible: !pileTargets.common
                    anchors.horizontalCenter: parent.horizontalCenter
                    font.pixelSize: Math.max(1,Math.round(12*pileTargets.unit))
                    color: spot.player ? Theme.opponent : Theme.own
                    text: pileTargets.label(spot)
                }
            }
        }
    }
    Text {
        visible: pileTargets.visible && pileTargets.common
        anchors.right: pileTargets.left
        anchors.rightMargin: 10*pileTargets.unit
        anchors.verticalCenter: pileTargets.verticalCenter
        font.pixelSize: Math.max(1,Math.round(14*pileTargets.unit))
        color: pileTargets.firstSpot?.player ? Theme.opponent : Theme.own
        text: visible ? pileTargets.label(pileTargets.firstSpot) : ""
    }
    readonly property var pileShuffles: shuffles.current
    FlightList { id: shuffles; items: flights.filter(f=>f.motion==="shufflePile") }
    readonly property var pileMoves: transfers.current
    FlightList {
        id: transfers
        items: collecting ? [] : flights.filter(f=>f.motion==="move"
            && ([1,16,32,64].includes(f.sourceLocation.location) || [1,16,32,64].includes(f.destinationLocation.location)))
    }
    function returningLocation(card){return Theme.extraDeckType(card)?64:1}
    function collectPractice(scene,preparedDeck){
        if(collecting || presentationBusy)return
        const start=[(scene.ownDeck || []).length,(scene.ownExtra || []).length]
        collect(scene,start,preparedDeck?[preparedDeck.main.length,preparedDeck.extra.length]:start)
    }
    function collectSide(scene,openingScene){
        const stacks=["ownDeck","ownExtra","opponentDeck","opponentExtra"]
        collect(scene,stacks.map(key=>(scene[key] || []).length),stacks.map(key=>(openingScene[key] || []).length))
    }
    function collect(scene,start,target){
        collectionProgress=0
        collectionStart=start
        collectionTarget=target
        collectingSide=target.length===4
        exitingPractice=!collectingSide
        const entries=[],held=[]
        function add(card,player,location,sequence,count){
            if(!card || card.empty || !card.instance)return
            entries.push({card:card,from:{player:player,location:location,sequence:sequence,count:count,position:card.defensePosition?4:card.faceDown?2:1}})
            held.push(card.instance)
            for(const material of card.overlayCards || [])held.push(material.instance)
        }
        for(let player=0;player<2;++player){
            const prefix=player===0?"own":"opponent"
            for(const section of [["Hand",2],["Monsters",4],["Spells",8],["SpecialSpells",8],["Grave",16],["Banished",32],["Deck",1],["Extra",64]]){
                const cards=scene[prefix+section[0]] || [],pile=[1,16,32,64].indexOf(section[1])>=0
                if((player===0 || collectingSide) && [1,64].includes(section[1]))continue
                cards.forEach((card,i)=>{
                    // 换备时每叠只飞出一张代表牌，其余实体同时收起。
                    if(!pile || (!collectingSide && player===0) || i===cards.length-1)
                        add(card,player,section[1],section[0]==="SpecialSpells"?i+5:i,cards.length)
                    else if(card.instance)held.push(card.instance)
                })
            }
        }
        ;(scene.extraMonsters || []).forEach((card,i)=>add(card,card.relativePlayer || 0,4,card.relativePlayer?6-i:5+i,0))
        const collectingFlights=[], clock=moveClockComponent.createObject(animationSurface)
        for(const entry of entries){
            const card=entry.card,from=entry.from
            if((exitingPractice && from.player===1) || (Number(card.type)&0x4000)){
                const pose=locate(from)
                if(pose){
                    const piece=dissolveComponent.createObject(animationSurface,{
                        from:Geometry.normalized(pose),card:displayCard(card),instance:card.instance,
                        backIndex:Theme.backIndex(from.player,from.location,card),
                        opponentHand:from.player===1 && from.location===2,delay:(entries.indexOf(entry)%7)*18
                    })
                    if(piece)collectingFlights.push(piece)
                }
            }else{
                for(const piece of [card,...(card.overlayCards || [])]){
                    const location=returningLocation(piece)
                    playOne({kind:"move",from:from,to:{player:from.player,location:location,sequence:0,position:8},fromCard:piece,
                        card:{instance:piece.instance,code:0,known:false,kind:"hidden",faceDown:true,location:location},
                        duration:380},collectingFlights,clock)
                }
            }
        }
        heldInstances=held
        publishMoves(collectingFlights,clock)
        collectTimer.restart()
    }
    Timer {id:collectTimer;interval:400;onTriggered:{
        // 与对局共用同一个整叠洗牌实例，数量变化也在相同的 500 ms 内完成。
        animationSurface.play({kind:"shuffle",from:{player:0,location:1},duration:500})
        if(animationSurface.collectingSide)animationSurface.play({kind:"shuffle",from:{player:1,location:1},duration:500})
        collectionShuffle.start()
    }}
    NumberAnimation {
        id:collectionShuffle;target:animationSurface;property:"collectionProgress";from:0;to:1;duration:500
        onFinished:{
            if(animationSurface.collectingSide)animationSurface.sideCollected()
            else animationSurface.practiceCollected()
            animationSurface.clear()
        }
    }
    function displayCard(raw) {
        if(!raw || !raw.code || raw.known === false || (raw.location===1 || raw.location===64) && raw.faceDown) return {code: 0, kind: "hidden", known: false, empty: false}
        return Object.assign({}, client.cardArt(raw.code), raw)
    }
    // 看得到卡号不等于这面朝上，例如已知的对方手牌和里侧除外卡。
    function backFacing(card, zone) {
        if(!card?.code || card.known===false)return true
        if(zone.location===2)return Theme.showsKnownBack(card,zone.player===1,client.session.replayMode)
        return !!card.faceDown
    }
    function smooth(value) {
        const t=Math.max(0,Math.min(1,value))
        return t*t*(3-2*t)
    }
    // 飞牌数据属于一次移动。只复用开销较大的卡面，回收时断开对旧实例和卡图的引用。
    Item { id: parking; visible: false; width: 177; height: 254 }
    // 骰子的十二张滚动图集异步解码，首次掷骰不在界面线程连续解压多张 WebP。
    Repeater {
        model: animationSurface.workQueue && animationSurface.atTable && !animationSurface.Window.window?.videoRendering ? 12 : 0
        Image {
            required property int index
            visible: false; asynchronous: true
            source: "art/dice/" + (index<6 ? "blue-" : "red-") + (1+index%6) + ".webp"
        }
    }
    property var spareFaces: []
    // 飞牌的时钟与绑定不跨实例复用。只在空闲帧准备尚未装入数据的对象，起飞后仍正常销毁。
    property var spareFlights: []
    property bool atTable: Window.window?.preparingPractice===false
    readonly property int warmTarget: atTable ? 32 : 12
    readonly property int flightTarget: atTable ? 40 : 0
    function needsPreparation() {
        return spareFaces.length<warmTarget || spareFlights.length<flightTarget
    }
    function prepareFlight() {
        if (!workQueue || activeCount) return
        if (spareFlights.length<flightTarget)
            spareFlights.push(cardComponent.createObject(animationSurface,{parked:true,initialCard:{},destination:{}}))
        if (spareFaces.length<warmTarget) spareFaces.push(faceComponent.createObject(parking))
        if (needsPreparation()) workQueue.enqueue(animationSurface,prepareFlight)
    }
    onWorkQueueChanged: if (workQueue) workQueue.enqueue(animationSurface,prepareFlight)
    onAtTableChanged: if (workQueue) workQueue.enqueue(animationSurface,prepareFlight)
    onActiveCountChanged: if (!activeCount && workQueue && needsPreparation())
        workQueue.enqueue(animationSurface,prepareFlight)
    function createFlight(data) {
        if (!spareFlights.length) return cardComponent.createObject(animationSurface,data)
        const flight=spareFlights.pop()
        for (const key in data) flight[key]=data[key]
        flight.parked=false
        flight.startTravel()
        return flight
    }
    function acquireFace(flight) {
        const face=spareFaces.pop() || faceComponent.createObject(parking)
        face.flight=flight
        face.parent=flight
        return face
    }
    function retire(flight) {
        const face=flight.presentedCard
        if (face) {
            flight.presentedCard=null
            face.parent=parking
            face.flight=null
            if (spareFaces.length<32) spareFaces.push(face)
            else face.destroy()
        }
        flight.destroy()
    }
    function finish(flight) {
        flights = flights.filter(f => f !== flight)
        retire(flight)
    }
    function clearOverlayHolds(instance) {
        for(const flight of flights.slice())
            if(flight.motion==="overlayHold" && (!instance || flight.instance===instance))finish(flight)
    }
    function clear() {
        frameTrace.last=0
        deckReveal?.clear()
        if(residue)residue.destroy()
        collectTimer.stop();collectionShuffle.stop();exitingPractice=false;collectingSide=false;heldInstances=[];collectionProgress=0
        const previous = flights
        pendingMoves=[]
        flights = []
        for(const flight of previous) {
            flight.moveClock?.stop()
            retire(flight)
        }
        banner.clear()
        hintedZones=0;zoneHintTimer.stop()
    }
    // 同一条消息内的移动在最后一张到达时同步创建并一次发布，不跨帧或等待计时器。
    property var pendingMoves: []
    function publishMoves(batch,clock) {
        if (!batch.length) { clock.destroy(); return }
        const combined=flights.concat(batch)
        for(const old of combined.splice(0,Math.max(0,combined.length-256)))retire(old)
        flights=combined
        if(slowFrameMs>0)frameTrace.count=combined.length
        // 抽卡、堆墓、除外、手牌让位和收牌都按同一时钟起落。收牌的消散特效另有时间轴。
        const timed=batch.filter(f=>f.moveClock===clock)
        if(!timed.length) { clock.destroy(); return }
        clock.duration=Math.max(...timed.map(f=>f.delay+f.duration))
        clock.start()
    }
    function play(event) {
        if(slowFrameMs>0 && !frameTrace.last) {
            frameTrace.last=Date.now()
            frameTrace.motion=event.kind
            frameTrace.count=0
        }
        if(event.moreMoves) {
            pendingMoves.push(event)
            return
        }
        if(!pendingMoves.length) { playOne(event,null); return }
        const moves=pendingMoves, batch=[]
        pendingMoves=[]
        moves.push(event)
        const clock=moveClockComponent.createObject(animationSurface)
        const shown=deckReveal?.active ? deckReveal.takeBatch(new Set(moves
            .filter(move=>move.from?.location===1 && move.kind==="move")
            .map(move=>move.fromCard?.instance))) : null
        for(const move of moves)playOne(move,batch,clock,shown)
        publishMoves(batch,clock)
    }
    Component {
        id: moveClockComponent
        NumberAnimation {
            id: clock
            property var piles: new Map()
            property var seen: new Set()
            property var sharedPose: ({})
            property real elapsed: 0
            target: clock; property: "elapsed"
            from: 0; to: duration
            onElapsedChanged: {
                // 清场、重放或同一实例再次移动后，旧时钟不能触碰新飞牌。
                let done=null
                for(const f of animationSurface.flights) {
                    if(f.moveClock!==clock || elapsed<f.delay)continue
                    const time=elapsed-f.delay
                    if(time>=f.duration) {
                        // 素材先叠好，宿主随后才从额外出发。场上刷新可能更晚到，等宿主落下再一起交还牌桌。
                        if(f.destinationLocation.location===132 && elapsed<clock.duration) {
                            f.progress=1
                            continue
                        }
                        if(!done)done=new Set()
                        done.add(f)
                    } else {
                        if(!f.departed)f.departed=true
                        f.progress=time/f.duration
                    }
                }
                if(!done)return
                animationSurface.flights=animationSurface.flights.filter(f=>!done.has(f))
                for(const f of done)animationSurface.retire(f)
            }
            onStopped: destroy()
        }
    }
    function endpoint(zone,kind,clock) {
        // 收拢的牌堆同一批次共用一次投影。手牌、场格、展开时的不同序号仍逐张定位。
        if(!clock || !compactPiles || ![1,16,32,64].includes(zone?.location))
            return locate(zone,kind)
        const key=zone.player+"/"+zone.location+"/"+zone.count
        if(!clock.piles.has(key))clock.piles.set(key,locate(zone,kind))
        return clock.piles.get(key)
    }
    function playOne(event,batch,clock=null,revealed=null) {
        if(event.kind!=="banner")banner.adjacent=false
        // 事件时长已经缩放。循环次数按原时长计算，局部动画也跟随录像倍速。
        const rate = event.playbackRate || 1
        if(event.kind==="overlayClear") { clearOverlayHolds(event.instance); return }
        if(event.kind==="deckReveal") { deckReveal?.open(event); return }
        if(event.kind==="deckReturn") { deckReveal?.collect(event.duration); return }
        if(event.kind==="deckClear") { deckReveal?.clear(); return }
        if(event.kind==="shuffle" && event.from && [1,64].indexOf(event.from.location)>=0){
            // 协议逐张通知洗牌，显示层合并成整叠运动；卡牌仍留在原区域维持厚度。
            if(pileShuffles.some(f=>f.player===event.from.player && f.location===event.from.location))return
            const motion=pileShuffleComponent.createObject(animationSurface,{player:event.from.player,location:event.from.location,
                duration:event.duration || 500,delay:event.delay || 0})
            if(motion)flights=flights.concat([motion])
            return
        }
        if(event.kind==="localCue"){
            const spot=event.from
            if(event.style==="handShow" && spot?.location===2 && spot.player===0 && event.card?.instance) {
                pulseHand(event.card.instance,event.duration)
                return
            }
            // 墓地、除外区由对应实例的 CardActivity 提示，不能把堆顶的其他卡当成来源。
            if(!spot || ![4,8].includes(spot.location) || !event.card?.instance || event.card.faceDown || !event.card.code)return
            const here=locate(spot)
            if(!here)return
            for(const old of flights.slice())
                if(old.motion==="localCue" && old.instance===event.card.instance)finish(old)
            const cue=cueComponent.createObject(animationSurface,{instance:event.card.instance,
                pose:Geometry.normalized(here),card:displayCard(event.card),style:event.style,duration:event.duration})
            if(cue)flights=flights.concat([cue])
            return
        }
        if(event.kind === "banner") {
            if(event.resetOverlays)clearOverlayHolds()
            banner.play(event)
            return
        }
        if(event.kind === "chainSolve") return
        if(event.kind === "zones") {hintedZones=event.mask;zoneHintTimer.interval=event.duration || 200;zoneHintTimer.restart();return}
        if(banner.phase && ["showCard","rps","dice","reveal","attack"].includes(event.kind))banner.clear()
        if((event.kind==="showCard" || event.style==="activationReveal" || event.kind==="dice")
                && !client.session.observer && !client.session.replayMode && !client.session.practiceMode) {
            for(const old of flights.slice()) {
                if(old.motion==="showCard")old.yieldCenter()
                else if(old.activationReveal)finish(old)
                else if(old.motion==="dice" && event.kind!=="dice")old.raised=true
            }
        }
        if(event.kind === "showCard") {
            if(!event.card || !event.card.code) return
            const show=showCardComponent.createObject(animationSurface,{card:displayCard(event.card),style:event.style || "activate",
                handActivation:!!event.handActivation,opponentHand:event.from?.player===1,
                number:event.number || 0,duration:event.duration || 500})
            if(show)flights=flights.concat([show])
            return
        }
        if(event.kind === "dice") {
            // 实战的连续掷骰各自落定。回放跳步和观战仍以最新一组为准。
            for(const old of diceFlights.slice())if(!event.settle || !old.event.settle)finish(old)
            const roll=diceComponent.createObject(animationSurface,{event})
            if(roll)flights=flights.concat([roll])
            return
        }
        if(event.kind === "rps") {
            for(const old of flights.slice())if(old.motion==="rps")finish(old)
            const result=rpsComponent.createObject(animationSurface,{event})
            if(result)flights=flights.concat([result])
            return
        }
        // 只接管仍在展示的同一实例。加手、送墓等去向继续使用正式飞牌逻辑。
        const shown=event.from?.location===1 && ["move","disappear"].includes(event.kind)
            ? (revealed ? revealed.get(event.fromCard?.instance) : deckReveal?.take(event.fromCard?.instance)) : null
        if(shown)event=Object.assign({},event,{fromCard:shown.card})
        const start = shown?.pose || endpoint(event.from,undefined,clock), end = endpoint(event.to,event.kind,clock)
        const from = start ? Geometry.normalized(start) : null, to = end ? Geometry.normalized(end) : null
        // 素材刷新后落点可能已换实例。即使当前视角无法投影，也不能把旧卡留在原格。
        if(event.kind==="move" && event.fromCard?.instance && (!from || !to || event.card?.instance!==event.fromCard.instance))
            clearOverlayHolds(event.fromCard.instance)
        if(!from || !to) return
        if(event.kind === "attack") {
            if(attackMotion)finish(attackMotion)
            const arrow = attackComponent.createObject(animationSurface, {
                from:motionPoint(event.from,null,from,"attack"),to:motionPoint(event.to,null,to,"attack"),
                duration:event.duration || 200,
                attacker:event.attacker || 0,defender:event.defender || 0,collision:!!event.collision})
            if(arrow) flights = flights.concat([arrow])
            return
        }
        const instance = event.card ? event.card.instance || 0 : 0
        for(const flight of flights.slice()) if(instance && flight.instance === instance && (flight.motion!=="localCue" || event.kind==="move" || event.kind==="disappear")) finish(flight)
        // 批量刷新只保留有限的短动画，避免观战快进产生积压。
        while(flights.length >= 256) finish(flights[0])
        // 取对象只传时间进度，直接点亮实体卡，避免飞行副本覆盖攻守或牌堆。
        if (event.kind==="target" || (event.kind==="highlight" && ([4,8].includes(event.from.location) || from.spread) && instance)) {
            const hint=fieldHintComponent.createObject(animationSurface,{
                instance:instance,sourceLocation:event.from,motion:event.kind,duration:event.duration || 167,
                simultaneous:!!event.simultaneous,pileGroup:!!event.pileGroup,travel:event.travel || 0,
                delay:event.delay || 0,rate:rate})
            flights=flights.concat([hint])
            return
        }
        const fieldReveal=event.style==="fieldReveal"
        const knownSet=!fieldReveal && event.style!=="deckSet" && !!event.card.code && event.card.known!==false
            && !!event.card.faceDown && [4,8].indexOf(event.to.location)>=0
        const turnToSet=knownSet && (event.kind==="move" || event.kind==="position")
            && !([4,8].indexOf(event.from.location)>=0 && !!event.fromCard.faceDown)
        const move=event.kind==="move"
        const fromBack=backFacing(event.fromCard,event.from), toBack=backFacing(event.card,event.to)
        const flip=event.flip===true || turnToSet || (move && fromBack!==toBack)
            || (event.kind==="position" && !!event.fromCard.faceDown!==!!event.card.faceDown)
        const handTransfer=move && (event.from.location===2)!==(event.to.location===2)
        const tableMove=move && !collecting && !!from.slot && !!to.slot
        const entryDraw = entryProgress < 1 && move && event.from.location===1 && event.to.location===2
        const flight = createFlight({
            from: entryDraw ? entryPoint(event.from, from) : motionPoint(event.from,event.fromCard,from),
            to: entryDraw ? entryPoint(event.to, to) : motionPoint(event.to,event.card,to,event.kind), instance: instance,
            sourceLocation:event.from, destinationLocation:event.to, moveClock:clock, fromReveal:!!shown,
            initialCard: displayCard(event.fromCard), destination: event.card,
            duration: event.duration || 167, delay: event.delay || 0, motion: event.kind,
            opponentSource: event.from.player===1 && event.from.location===2,
            opponentTarget: event.to.player===1 && event.to.location===2,
            handReveal: event.kind==="reveal" && event.from.location===2,
            activationReveal:event.style==="activationReveal",
            revealTravel:event.travel ? event.travel/event.duration : event.style==="activationReveal" && !event.brief ? 0.22 : 0.3,
            revealBack: fromBack,
            handLanding: flip && move && !client.session.replayMode && event.from.player===1 && event.from.location===2 && [4,8].includes(event.to.location),
            handTransfer: handTransfer && !collecting,
            knownSet: knownSet,
            tableMove: tableMove, departure:event.departure || "",
            turningDown: flip && (event.kind==="position" ? !!event.card.faceDown : toBack),
            tableFlip: fieldReveal || (event.kind==="position" && flip && [4,8].includes(event.from.location)
                && (!!from.table || !!event.fromCard.faceDown)),
            flip: flip
        })
        if(!flight)return
        if(!batch) { flights=flights.concat([flight]); return }
        // 同一实例的后续移动仍替换前一段，不能留下两个飞行副本。
        const duplicate=instance && clock.seen.has(instance) ? batch.findIndex(f=>f.instance===instance) : -1
        if(duplicate>=0)retire(batch.splice(duplicate,1)[0])
        if(instance)clock.seen.add(instance)
        batch.push(flight)
    }
    function pulseHand(instance,duration) {
        for(const old of handCues.slice())if(old.instance===instance)finish(old)
        const pulse=handPulse.createObject(animationSurface,{instance,duration})
        if(pulse)flights=flights.concat([pulse])
    }
    Component {
        id:handPulse
        Item {
            id:pulse
            readonly property string motion:"localCue"
            readonly property string style:"handShow"
            required property int instance
            required property int duration
            property real progress:0
            NumberAnimation on progress {
                objectName:"handPulseTimeline"
                from:0;to:1;duration:pulse.duration
                onFinished:animationSurface.finish(pulse)
            }
        }
    }
    Component {
        id:cueComponent
        Item {
            id:cue
            objectName:"tableCue"
            readonly property string motion:"localCue"
            required property int instance
            required property var card
            required property var pose
            required property string style
            required property int duration
            property real progress:0
            readonly property bool negated:style==="negate"
            // 按卡面类型选择落点光纹。同一怪兽被苏生时不假造素材路径。
            readonly property int family:style==="special" ? Number(card.type) : 0
            readonly property color accent:negated?"#ff687d":style==="activate"?Theme.active
                :family&0x4000000?"#70baff":family&0x800000?"#ffd797":family&0x2000?"#adffde"
                :family&0x40?"#d4a4ff":family&0x80?"#8dbfff":family&0x1000000?"#abefe8":"#dcf6ff"
            width:177;height:254
            transform: Matrix4x4 {matrix:Geometry.matrix(cue.pose.corners)}
            Item {
                anchors.fill:parent
                scale:1+0.12*cue.progress
                opacity:Math.sin(cue.progress*Math.PI)
                Rectangle {anchors.fill:parent;color:"transparent";radius:6;border.color:cue.accent;border.width:12;opacity:0.16}
                Rectangle {anchors.fill:parent;color:"transparent";radius:5;border.color:cue.accent;border.width:3}
                Repeater {
                    model:cue.style==="special"?4:0
                    delegate:Item {
                        required property int index
                        x:index%2?parent.width:0;y:index>1?parent.height:0
                        rotation:cue.family&0x4000000?45:0
                        Rectangle {anchors.centerIn:parent;width:4;height:32;radius:2;color:cue.accent}
                        Rectangle {anchors.centerIn:parent;width:22;height:4;radius:2;color:cue.accent}
                    }
                }
                Canvas {
                    anchors.fill:parent
                    visible:cue.style==="special"
                    onPaint:{
                        const c=getContext("2d")
                        c.reset();c.strokeStyle=cue.accent;c.lineWidth=2
                        c.beginPath()
                        if(cue.family&0x2000){
                            for(const [x,y] of [[0,85],[17,55],[6,14],[67,0],[110,13],[147,6],[177,53]]){
                                c.lineTo(x,y);c.strokeRect(x-2,y-2,4,4)
                            }
                        }else if(cue.family&0x800000)c.rect(7,7,163,240)
                        else if(cue.family&0x4000000){
                            for(const x of [0,177]){c.moveTo(x,105);c.lineTo(x===0?15:162,127);c.lineTo(x,149)}
                        }else if(cue.family&0x80)c.ellipse(28,183,121,64)
                        else if(cue.family&0x40){
                            c.moveTo(2,210);c.bezierCurveTo(50,120,-32,45,90,1)
                            c.moveTo(175,44);c.bezierCurveTo(127,134,209,209,87,253)
                        }else if(cue.family&0x1000000){
                            c.moveTo(6,54);c.lineTo(6,200);c.moveTo(171,54);c.lineTo(171,200)
                        }
                        c.stroke()
                    }
                }
            }
            NumberAnimation on progress {from:0;to:1;duration:cue.duration;onFinished:animationSurface.finish(cue)}
        }
    }
    Component {
        id:fieldHintComponent
        Item {
            id:hint
            readonly property bool fieldHint:true
            required property int instance
            required property var sourceLocation
            required property string motion
            required property int duration
            required property int delay
            property bool simultaneous:false
            property bool pileGroup:false
            property int travel:0
            property bool departed:false
            property real progress:0
            required property real rate
            readonly property real pulse:simultaneous ? 0.75+0.25*Math.abs(Math.cos(progress*Math.PI*2))
                : 0.15+0.85*Math.abs(Math.cos(progress*Math.PI*(duration*rate<250?1:3)))
            SequentialAnimation {
                running:true
                PauseAnimation {duration:hint.delay}
                ScriptAction {script:hint.departed=true}
                NumberAnimation {target:hint;property:"progress";from:0;to:1;duration:hint.duration}
                onFinished:animationSurface.finish(hint)
            }
        }
    }
    Component {
        id:pileShuffleComponent
        Item {
            id:shuffle
            property int delay:0
            property string motion:"shufflePile"
            property int instance:0
            property int player:0
            property int location:1
            property int duration:500
            property real progress:0
            // 两叠先分离、在最大间距交换上下，再推齐。
            readonly property real cut:Math.pow(Math.sin(progress*Math.PI),1.6)
            readonly property real offset:(player===0?1:-1)*(location===1?1:-1)*cut*12
            SequentialAnimation {
                running:true
                PauseAnimation {duration:shuffle.delay}
                NumberAnimation {target:shuffle;property:"progress";from:0;to:1;duration:shuffle.duration}
                onFinished:animationSurface.finish(shuffle)
            }
        }
    }
    Component {
        id:dissolveComponent
        Item {
            id:dissolve
            property int backIndex: 0
            readonly property string backPath: Window.window?.appearance?.cardBacks?.sourceFor(backIndex) || ""
            property bool opponentHand: false
            readonly property bool knownSet: Theme.showsKnownBack(card, opponentHand)
            readonly property bool concealed: Theme.opaqueBack(card, knownSet, Window.window)
            property string motion:"dissolve"
            property int instance:0
            property var from
            property var card
            property int delay:0
            property real progress:0
            width:177;height:254
            transform:Matrix4x4 {matrix:Geometry.matrix(dissolve.from.corners)}
            // 同一张卡的 24 个碎片只解析一次卡面、监听一次高清图更新。
            readonly property string maskSource: dissolve.knownSet && !dissolve.concealed ? Theme.backSource(dissolve.backPath, true) : ""
            CardImage {
                id: dissolveFace
                visible: false
                record: dissolve.concealed ? null : dissolve.card
                fallback:dissolve.concealed ? Theme.backSource(dissolve.backPath) : (dissolve.card.image || "")
                fillMode: dissolve.concealed ? Image.Stretch : Image.PreserveAspectFit
                sourceSize:Qt.size(354,508); asynchronous:true; cache:true; mipmap:true
            }
            // 小片按错开的节奏向上收散，保留完整卡图直到各片开始离开。
            Repeater {
                model:24
                delegate:Item {
                    required property int index
                    readonly property real amount:Math.max(0,Math.min(1,(dissolve.progress-(5-Math.floor(index/4))*0.065-(index%4)*0.025)/0.52))
                    x:(index%4)*177/4+(index%4-1.5)*4*amount
                    y:Math.floor(index/4)*254/6-10*amount
                    width:177/4;height:254/6;clip:true;opacity:1-amount
                    Image {
                        id: fragment
                        source: dissolveFace.displayedSource
                        fillMode: dissolveFace.fillMode
                        x:-(parent.index%4)*177/4;y:-Math.floor(parent.index/4)*254/6
                        width:177;height:254
                        sourceSize:Qt.size(354,508);asynchronous:true;cache:true;mipmap:true
                    }
                    Image {
                        anchors.fill: fragment
                        source: dissolve.maskSource
                        sourceSize: fragment.sourceSize; asynchronous:true; mipmap:true
                    }
                }
            }
            SequentialAnimation {
                running:true
                PauseAnimation {duration:dissolve.delay}
                NumberAnimation {target:dissolve;property:"progress";from:0;to:1;duration:460}
                onFinished:animationSurface.finish(dissolve)
            }
        }
    }
    Component {
        id: faceComponent
        CardTile {
            id: flyingCard
            property Item flight: null
            enabled: false
            readonly property var backZone: !flight ? null : (flight.flip ? flight.showingFinal : flight.travelProgress >= 0.5)
                ? flight.destinationLocation : flight.sourceLocation
            backIndex: Theme.backIndex(backZone?.player, backZone?.location, cardData)
            anchors.fill: parent; compact: true
            knownBackAmount: flight?.shownBack ?? 0
            asyncPreview: !Window.window?.videoRendering
            // 沿用翻面前的预读时段和实际卡面缓存，只取即将公开的正面。
            CardImage {
                objectName: "flightPreview"
                visible: false
                asynchronous: true
                sourceSize: Qt.size(354,508)
                mipmap: true
                fillMode: Image.PreserveAspectFit
                record: flight && flight.flip && !flight.turningDown
                    && !flight.finalCard.viewLocked && !flight.finalCard.faceDown
                    && flight.finalCard.known !== false && flight.finalCard.kind !== "hidden"
                    ? flight.finalCard : null
            }
            cardData: !flight ? ({empty:true}) : flight.knownSet ? flight.finalCard
                : flight.motion==="move" && !flight.flip && flight.initialCard.kind==="hidden"
                    && flight.targetBack && flight.progress<1 ? flight.initialCard
                : (flight.motion==="shuffleHand" || flight.motion==="shuffleSet") && flight.progress<0.8 ? flight.initialCard
                : flight.showingFinal || flight.closingReveal ? flight.finalCard : flight.initialCard
            effectActive: flight?.motion==="highlight"
            Loader {
                objectName: "flightGlints"
                anchors.fill: parent
                anchors.margins: 1
                active: !!flight && flyingCard.stardustBack && flyingCard.Window.window?.appearance?.light === true
                    && (flight.flip || flight.motion === "move" || flight.motion === "reveal")
                sourceComponent: StardustGlints {
                    lift: Math.sin(Math.PI * (flight?.progress || 0))
                    angle: !flight ? 0 : flight.opening ? flight.tableTurn * Math.PI
                        : flight.faceAngle ? flight.faceAngle * Math.PI / 180
                        : (flight.travelProgress - 0.5) * 0.9
                }
            }
            Rectangle {
                visible:!!flight?.handReveal
                anchors.fill:parent;anchors.margins:-4;radius:6
                color:"transparent";border.color:"#ffdfa5";border.width:flight?.activationReveal ? 1.5 : 3
                opacity:flight?.displayLift || 0
                Loader {
                    anchors.fill:parent
                    active:!!flight?.activationReveal
                    sourceComponent:Item {
                        Rectangle {
                            anchors.fill:parent;anchors.margins:-3;radius:7
                            color:"transparent";border.color:"#33ffcb77";border.width:5
                        }
                        Repeater {
                            model:2
                            Canvas {
                                required property int index
                                width:24;height:width
                                x:(index ? 1.5 : parent.width-1.5)-width/2
                                y:(index ? parent.height-1.5 : 1.5)-height/2
                                opacity:0.4+(index ? -0.15 : 0.15)*Math.cos((flight?.progress || 0)*9)
                                onPaint:{
                                    const c=getContext("2d")
                                    const r=width/2
                                    c.reset();c.translate(r,r)
                                    const halo=c.createRadialGradient(0,0,0,0,0,r)
                                    halo.addColorStop(0,"#fff9df");halo.addColorStop(0.28,"#66ffcb77")
                                    halo.addColorStop(1,"transparent")
                                    c.fillStyle=halo;c.fillRect(-r,-r,width,height)
                                    c.beginPath();c.moveTo(0,-5)
                                    for(let i=0;i<4;i++){c.quadraticCurveTo(0.5,-0.5,5,0);c.rotate(Math.PI/2)}
                                    c.fillStyle="#fffcec";c.fill()
                                }
                            }
                        }
                    }
                }
            }
            transform: [
                Rotation { origin.x: flyingCard.width / 2; origin.y: flyingCard.height / 2; axis.y: 1; axis.x: 0; axis.z: 0; angle: flight?.faceAngle || 0 },
                Matrix4x4 { matrix: flight?.opening ? Geometry.matrix(flight.opening.corners) : Qt.matrix4x4() }
            ]
        }
    }
    Component {
        id: cardComponent
        Item {
            id: flight
            property var from
            property var to
            property var sourceLocation
            property var destinationLocation
            property NumberAnimation moveClock: null
            property bool departed:false
            // 已经摊开的卡在各自原位等待起飞，不再回到牌堆。
            property bool fromReveal: false
            readonly property bool waitingInPile: !fromReveal && !departed && [1,64].includes(sourceLocation?.location)
            property int instance: 0
            // 批量堆墓时，排队的牌只参与计数与定位。在实际出发的同一帧创建卡面。
            property bool parked: false
            readonly property bool queued: parked || (delay>0 && waitingInPile && motion==="move")
            property Item presentedCard: null
            property var initialCard
            property var destination
            readonly property var finalCard: queued ? destination : animationSurface.displayCard(destination)
            property bool flip: false
            property bool knownSet: false
            property bool tableFlip: false
            property bool tableMove: false
            property bool turningDown: false
            property string departure:""
            readonly property real arc:Math.sin(Math.PI*travelProgress)
            property bool handTransfer: false
            property bool opponentSource: false
            property bool opponentTarget: false
            property bool handLanding: false
            property bool handReveal: false
            property bool activationReveal: false
            property real revealTravel: 0.3
            property bool revealBack: false
            // 明牌已经在手中，只抬起展示。对方未公开手牌仍在转到侧边时换面。
            readonly property real displayLift: handReveal ? animationSurface.smooth(Math.min(progress,1-progress)/revealTravel) : 0
            // 所有状态由同一个进度驱动，避免换面与位移使用两个计时器产生跳帧。
            function travelAt(t) {
                return animationSurface.smooth(handLanding ? (t-0.35)/0.65 : departure==="release" ? t*t : t)
            }
            readonly property real travelProgress: travelAt(progress)
            // 在靠近堆顶的一张牌宽内淡出。短途移动也给起点和终点留出独立的时段。
            function nearPile(endpoint, fraction) {
                const a=endpoint.corners[0], b=endpoint.corners[1]
                const distance=Math.hypot(to.center.x-from.center.x,to.center.y-from.center.y)
                return fraction<0.38 && distance*fraction<Math.hypot(b.x-a.x,b.y-a.y)
            }
            readonly property bool leavingPile: departed && nearPile(from,travelProgress)
            readonly property bool approachingPile: departed && nearPile(to,1-travelProgress)
            readonly property bool enteringHand:handTransfer && destinationLocation?.location===2
            function flipAt(t) {
                return animationSurface.smooth(enteringHand && !turningDown ? (t-0.06)/0.68
                    : tableMove ? (t-0.2)/0.5 : handLanding ? t/0.35 : t)
            }
            readonly property real flipProgress: flipAt(progress)
            readonly property real revealProgress: handReveal && !revealBack ? 1 : activationReveal ? displayLift : progress<0.25 ? animationSurface.smooth(progress/0.25)
                : progress>0.75 ? 1-animationSurface.smooth((progress-0.75)/0.25) : 1
            readonly property real faceTurn: motion==="reveal" ? revealProgress : flip ? flipProgress : 1
            readonly property real tableTurn: turningDown ? 1-faceTurn : faceTurn
            readonly property var opening: queued ? null : tableMove ? pose.opening
                : tableFlip ? Geometry.openingFrame(tableTurn,pose.rotation,
                    pose.camera || from.table?.camera || {x:0,y:0,z:1024},width,height,pose.clearance) : null
            readonly property bool showingFinal: opening ? opening.faceUp!==turningDown : faceTurn>=0.5
            readonly property real faceAngle: opening ? 0 : (handTransfer && !turningDown ? 180 : -180) * (showingFinal ? faceTurn-1 : faceTurn)
            readonly property real sourceBack: Theme.showsKnownBack(initialCard, opponentSource, client.session.replayMode) ? 1 : 0
            readonly property real targetBack: Theme.showsKnownBack(finalCard, opponentTarget, client.session.replayMode) ? 1 : 0
            readonly property bool closingReveal: motion==="reveal" && (opponentSource || tableFlip) && progress>0.75
            readonly property real shownBack: {
                if(motion==="reveal")return showingFinal ? 0 : closingReveal ? targetBack : sourceBack
                // 翻到侧边时同步切换两层。洗牌时跟随当前实际绘制的牌面。
                if(flip)return showingFinal ? targetBack : sourceBack
                if(knownSet || motion==="move")return targetBack
                if(motion==="shuffleHand" || motion==="shuffleSet")return progress<0.8 ? sourceBack : targetBack
                return sourceBack+(targetBack-sourceBack)*travelProgress
            }
            property string motion: "move"
            property int duration: 167
            property int delay: 0
            property real progress: 0
            readonly property var pose: {
                if (queued) return from
                if(activationReveal) {
                    const center=animationSurface.presentationCenter
                    const h=animationSurface.handDisplayHeight,w=h*177/254
                    const display=Geometry.rectangle(center.x-w/2,center.y-h/2,w,h,0)
                    return Geometry.interpolate(progress<0.5 ? from : to,display,displayLift)
                }
                if(tableMove) {
                    // 一帧只按当前进度投影一次。避免位移、翻转两条绑定先后触发重复计算。
                    const position=travelAt(progress)
                    const face=flip ? flipAt(progress) : 1
                    const turn=turningDown ? 1-face : face
                    // 同堆同时起落时共用一次投影。只认相同端点对象，错峰、换位及窗口缩放各自重算。
                    const prior=moveClock?.sharedPose
                    if(prior && prior.from===from && prior.to===to && prior.progress===progress && prior.turn===turn
                        && prior.flip===flip && prior.departure===departure)return prior.placed
                    let placed=from.placement(to,position,progress,turn,flip)
                    if(from.spread || to.spread) {
                        // 铺开的四角已经含卡片厚度和倾角，仅补弧线离桌高度，不能再叠加整垛高度。
                        const projected=Geometry.interpolate(from,to,position)
                        projected.camera=placed.camera
                        const lift=(flip ? 88 : 40)*Math.sin(Math.PI*position)
                        projected.clearance=Math.max(0,lift-177/2*Math.sin(Math.PI*turn))
                        placed=projected
                    }
                    if(departure==="destroy" && progress<0.25){
                        const jolt=Math.sin(progress*8*Math.PI)*3
                        placed.corners=placed.corners.map(c=>({x:c.x+jolt,y:c.y}))
                    }
                    placed.opening=Geometry.openingFrame(turn,placed.rotation,placed.camera,width,height,placed.clearance)
                    if(prior) {
                        prior.from=from
                        prior.to=to
                        prior.progress=progress
                        prior.turn=turn
                        prior.flip=flip
                        prior.departure=departure
                        prior.placed=placed
                    }
                    return placed
                }
                if(tableFlip && from.table) return from.table.project(from.rotation+(to.rotation-from.rotation)*travelProgress)
                const value=Geometry.interpolate(from,to,travelProgress)
                // 手牌在场地投影外，取放时略抬高。手牌内部重排仍沿原行滑动。
                if(handReveal) {
                    const h=Math.hypot(value.corners[3].x-value.corners[0].x,value.corners[3].y-value.corners[0].y)
                    const lift=displayLift*h*(opponentSource ? 0.22 : -0.22)
                    return Geometry.pose(value.corners.map(p=>({
                        x:p.x+(p.x-value.center.x)*0.09*displayLift,
                        y:p.y+(p.y-value.center.y)*0.09*displayLift+lift})),value.rotation)
                }
                if(handTransfer) {
                    const arc=Math.sin(Math.PI*travelProgress)
                    const lift=enteringHand ? 0.19 : 0.16
                    const height=Math.hypot(value.corners[3].x-value.corners[0].x,value.corners[3].y-value.corners[0].y)
                    return Geometry.pose(value.corners.map(p=>({
                        x:p.x+(p.x-value.center.x)*0.06*arc,
                        y:p.y+(p.y-value.center.y)*0.06*arc-height*lift*arc})),value.rotation)
                }
                let dx=0
                if(motion==="position" && !flip){
                    const lift=arc*0.045
                    return Geometry.pose(value.corners.map(p=>({
                        x:p.x+(p.x-value.center.x)*lift,y:p.y+(p.y-value.center.y)*lift-arc*5})),value.rotation)
                }
                if(motion==="peek" || (motion==="reveal" && !tableFlip))dx=Math.sin(progress*Math.PI)*25
                else if(motion==="shuffle")dx=Math.sin(progress*Math.PI*10)*(12+(instance%7))*Math.sin(progress*Math.PI)
                else if(motion==="shuffleHand" || motion==="shuffleSet")dx=(animationSurface.width/2-value.center.x)*Math.sin(progress*Math.PI)
                return Geometry.pose(value.corners.map(p=>({x:p.x+dx,y:p.y})),value.rotation)
            }
            width: 177; height: 254
            // 延迟抽出的卡留在实体牌堆中，不用飞行副本盖住数量标签。
            visible: !parked && (!waitingInPile || (motion!=="move" && motion!=="reveal"))
            z: activationReveal ? 2 : (finalCard.location===128 || destinationLocation?.location===132) ? -1 : 0
            opacity: motion==="appear" ? progress : motion==="disappear" ? 1-progress : 1
            transform: Matrix4x4 { matrix: flight.queued ? Qt.matrix4x4() : Geometry.matrix(flight.pose.corners) }
            Rectangle {
                visible:flight.handTransfer
                anchors.fill:parent;radius:6
                color:"#040814";opacity:0.42-0.23*flight.arc
                scale:1-0.06*flight.arc
                transform:Translate {x:4+6*flight.arc;y:5+26*flight.arc}
            }
            Rectangle {
                anchors.fill:parent;anchors.margins:-5;radius:5
                visible:flight.destinationLocation?.location===32 && flight.motion==="move"
                color:"transparent";border.color:"#cdabff";border.width:4
                opacity:Math.sin(Math.PI*flight.progress)
            }
            Loader {
                // 出发时先等同一帧的投影就绪，避免用上一帧的空姿态创建阴影。
                active: !!flight.opening
                anchors.fill: parent
                sourceComponent: Item {
                    Rectangle {
                        anchors.fill: parent; radius: 3
                        opacity: 1/(1+flight.opening.base/flight.width)
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: "#7010171f" }
                            GradientStop { position: 1; color: "#2910171f" }
                        }
                        transform: Matrix4x4 { matrix: Geometry.matrix(flight.opening.shadow) }
                    }
                    Rectangle {
                        visible: flight.tableFlip
                        x: flight.opening.pivot-width/2; width: 3; height: parent.height
                        color: "#5010171f"
                    }
                    // 视线与牌面平行时保留卡套厚度，避免有一帧整张消失。
                    Rectangle {
                        x: flight.opening.edgeX-width/2; y: flight.opening.edgeTop
                        width: flight.width*(30/40)/65
                        height: flight.opening.edgeBottom-y
                        opacity: Math.max(0,1-flight.opening.edgeWidth/(width*2))
                        color: "#c1b7a0"
                    }
                }
            }
            SequentialAnimation {
                id: travel
                objectName: "cardFlightTravel"
                PauseAnimation {duration: flight.delay}
                ScriptAction {script:flight.departed=true}
                NumberAnimation { target: flight; property: "progress"; from: 0; to: 1; duration: flight.duration; easing.type: Easing.Linear }
                onFinished: animationSurface.finish(flight)
            }
            onDepartedChanged: if (departed && !presentedCard)
                presentedCard=animationSurface.acquireFace(flight)
            Component.onCompleted: if(!parked)startTravel()
            function startTravel() {
                if(!queued && !presentedCard)presentedCard=animationSurface.acquireFace(flight)
                if(moveClock)departed=delay===0
                else if(motion!=="overlayHold")travel.start()
            }
        }
    }
    Component {
        id: showCardComponent
        Item {
            id: show
            objectName: "effectCardDisplay"
            readonly property string motion: "showCard"
            property bool raised: false
            property bool handActivation:false
            property bool opponentHand:false
            readonly property bool releasingHand:handActivation && progress>=0.78
            function yieldCenter() {
                // 我方手牌仍在原位可见，大图直接收起，避免缩到对方手牌上方。
                if(handActivation && !opponentHand)animationSurface.finish(show)
                else raised=true
            }
            property int instance: 0
            property var card
            property string style
            property int number: 0
            property int duration: 500
            property real progress: 0
            readonly property bool summoning:style==="summon" || style==="special"
            readonly property bool negated: style === "negate"
            // 两次短促放电后骤暗，整张卡同时失色。沿用消息时长和统一的退场时序。
            readonly property real discharge: negated ? Theme.negationDischarge(progress) : 0
            readonly property real powerLoss: negated ? Theme.negationPowerLoss(progress) : 0
            readonly property color lightColor:style==="special"?Theme.link:summoning?Theme.own:Theme.gold
            readonly property real entrance:1-Math.pow(1-Math.min(1,progress/0.26),3)
            readonly property real departure:animationSurface.smooth((progress-0.8)/0.2)
            readonly property real lightProgress:Math.max(0,Math.min(1,(progress-0.06)/0.56))
            readonly property real lightStrength:Math.sin(Math.PI*lightProgress)
            readonly property alias presentation:presentation
            width: height*177/254; height: handActivation ? animationSurface.handDisplayHeight : animationSurface.showCardHeight
            x: animationSurface.presentationCenter.x-width/2
            y: (raised ? animationSurface.resultY : animationSurface.presentationCenter.y)-height/2
            scale: raised ? 0.48 : 1
            Item {
                id:presentation
                width:parent.width;height:parent.height
                y:show.handActivation ? (show.opponentHand ? -22 : 22)*(1-show.entrance)-8*show.departure
                                      : 12*(1-show.entrance)-3*show.departure
                scale:show.handActivation ? 0.87+0.13*show.entrance-0.045*show.departure
                                          : 0.94+0.06*show.entrance+0.012*show.departure
                opacity:show.entrance*(1-show.departure)
                // 召唤：柔光从牌边向外散开。薄边叠加低亮度光晕，不照白卡面。
                Item {
                    objectName:"summonPresentationLight";anchors.fill:parent;visible:show.summoning
                    scale:1+0.09*show.lightProgress;opacity:show.lightStrength
                    Repeater {
                        model:3
                        Rectangle {
                            required property int index
                            anchors.fill:parent;anchors.margins:-3-index*2
                            color:"transparent";radius:3
                            border.color:show.lightColor;border.width:[1,4,9][index]
                            opacity:[0.55,0.09,0.025][index]
                        }
                    }
                }
                CardTile {
                    objectName: "presentedCard"
                    asyncPreview: !Window.window?.videoRendering
                    backIndex: Theme.backIndex(show.opponentHand ? 1 : 0, show.card.location, show.card)
                    anchors.fill: parent; cardData: show.card; compact: true
                    effectActive: !show.handActivation && show.card.effectActive===true && client.session.active
                    grayscale: show.negated
                    grayscaleOpacity: show.powerLoss
                    transform: Translate {
                        x: show.discharge*show.width*0.022*Math.sin(show.progress*115)
                        y: show.discharge*show.height*0.008*Math.cos(show.progress*91)
                    }
                    Rectangle {
                        objectName: "powerCutShade"
                        anchors.fill: parent
                        visible: show.negated
                        color: show.powerLoss > 0 ? "#050910" : Theme.negationFlash
                        opacity: show.powerLoss > 0
                            ? show.powerLoss*(0.72-0.6*animationSurface.smooth((show.progress-0.5)/0.19))
                            : 0.32*show.discharge
                    }
                    Loader {
                        anchors.fill: parent
                        active: show.negated
                        opacity: show.discharge
                        sourceComponent: Discharge { phase: Math.floor(show.progress*19) }
                    }
                }
                Loader {
                    anchors.fill:parent
                    active:show.handActivation
                    sourceComponent:CardActivity {effectActive:true;displayProgress:show.progress}
                }
                DuelNumber {
                    objectName: "turnCounterNumber"
                    anchors.centerIn: parent
                    visible: show.style === "turnCounter"
                    turnCounter: true; number: show.number
                    width: show.width*0.76
                    scale: 1.15 - 0.15*show.entrance
                }
            }
            NumberAnimation on progress {objectName:"showCardTimeline";from:0;to:1;duration:show.duration;onFinished:animationSurface.finish(show)}
        }
    }
    readonly property var diceFlights: flights.filter(f=>f.motion==="dice")
    readonly property var lastRoll: diceFlights[diceFlights.length-1]
    readonly property real diceSpan: diceFlights.reduce((sum,f)=>sum+f.width,0)
    Component {
        id: diceComponent
        DiceRoll {
            id: roll
            property bool raised: false
            // 各次投掷独立落定，最后一组读完再一起淡出，避免剩余点数突然移位。
            exitProgress: animationSurface.lastRoll?.progress ?? progress
            readonly property real offset: {
                let left=-animationSurface.diceSpan/2
                for(const f of animationSurface.diceFlights) {
                    if(f===roll)break
                    left+=f.width
                }
                return left+width/2
            }
            x: animationSurface.presentationCenter.x-width/2+offset*scale
            y: (raised ? animationSurface.resultY : animationSurface.presentationCenter.y)-height/2
            scale: Math.min(raised ? 0.76 : 1,animationSurface.width*0.65/Math.max(1,animationSurface.diceSpan))
            visible: !animationSurface.centerOccupied || (raised && animationSurface.answering)
            z: 10
            onFinished: {
                if(roll!==animationSurface.lastRoll)return
                for(const item of animationSurface.diceFlights.slice())animationSurface.finish(item)
            }
        }
    }
    // 事件只负责占用原来的播报时长，手势和碰拳由 OpeningDuel 统一绘制。
    Component {
        id: rpsComponent
        Timer {
            id: result
            readonly property string motion: "rps"
            required property var event
            interval: event.duration ?? 1000
            running: true
            onTriggered: animationSurface.finish(result)
        }
    }
    // 指向关系独立于前探时间。等待响应时持续流动，进入冲刺后使用伤害计算的实际坐标。
    Item {
        id: direction
        objectName: "attackDirection"
        z: -1
        readonly property var motion: animationSurface.attackMotion
        readonly property var rush: motion?.collision ? motion : null
        readonly property var route: animationSurface.attackDeclaration
        function project(spot) {
            if(!spot || !animationSurface.width || !animationSurface.height)return null
            const pose=animationSurface.locate(spot,"attack")
            return pose ? Geometry.normalized(pose) : null
        }
        readonly property var sourcePose: rush ? rush.from : project(route?.from)
        readonly property var targetPose: rush ? rush.to : project(route?.to)
        readonly property real dx: sourcePose && targetPose ? targetPose.center.x-sourcePose.center.x : 0
        readonly property real dy: sourcePose && targetPose ? targetPose.center.y-sourcePose.center.y : 0
        readonly property real span: Math.hypot(dx,dy)
        readonly property real unit: {
            const p=sourcePose?.corners
            return p ? Math.hypot(p[0].x-p[3].x,p[0].y-p[3].y)/116 : 0
        }
        readonly property bool direct: rush ? !rush.defender : route?.to?.location===2
        readonly property real pull: Math.max(0,-(rush?.reach || 0))
        readonly property var arc: visible ? AttackEffects.spatial(sourcePose,targetPose,unit,rotation,direct,pull) : null
        visible: span>0 && unit>0 && (!rush || rush.flow<0.5) && !animationSurface.collecting
        readonly property real opening: motion && !rush ? motion.flow : 1
        readonly property int mergeIndex: span>0 ? Math.min(34,Math.round(96*48*unit/span)) : 0
        readonly property real front: {
            const join=mergeIndex/96
            // 合流前后共用切线速度，避免亮点到达卡片前缘时先停再起。
            const speed=Math.min(1.3,2*join/.20)
            const elapsed=opening-AttackEffects.mergeTime
            if(elapsed<0) {
                const t=Math.max(0,1+elapsed/.20)
                return join*animationSurface.smooth(t)-speed*.20*t*t*(1-t)
            }
            const t=Math.min(1,elapsed/.52)
            return join+(1-join)*animationSurface.smooth(t)+speed*.52*t*(1-t)*(1-t)
        }
        opacity: rush ? 1-animationSurface.smooth((rush.flow-.14)/.35) : animationSurface.smooth(opening/.24)
        x: sourcePose?.center.x || 0
        y: (sourcePose?.center.y || 0)-height/2
        width: span
        height: 280*unit
        transformOrigin: Item.Left
        rotation: Math.atan2(dy,dx)*180/Math.PI
        property real pass: 0
        NumberAnimation on pass {
            objectName: "declarationStream"
            from: 0; to: 1; duration: 2000
            running: direction.visible
            loops: Animation.Infinite
        }
        onPassChanged: if(visible)stream.requestPaint()
        onOpeningChanged: if(visible)stream.requestPaint()
        onArcChanged: if(arc)stream.requestPaint()
        EffectCanvas {
            id: stream
            readonly property real margin: 94*direction.unit
            x: -margin
            width: visible ? Math.ceil(parent.width+2*margin) : 0
            height: visible ? Math.ceil(parent.height) : 0
            onPaint: {
                const c=getContext("2d")
                c.reset()
                if(!direction.arc)return
                c.translate(margin,height/2)
                c.scale(direction.unit,direction.unit)
                AttackEffects.declaration(c,direction.span/direction.unit,direction.direct,
                                          direction.rotation,direction.pass,direction.arc,direction.front)
            }
        }
    }
    Component {
        id: attackComponent
        Item {
            property int duration:200
            id: arrow
            property var from
            property var to
            property int instance: 0
            readonly property string motion:"attack"
            function mergePoint(item) {
                const p=direction.arc?.[direction.mergeIndex]
                return p ? direction.mapToItem(item,p.x*direction.unit,direction.height/2+p.y*direction.unit) : null
            }
            required property int attacker
            required property int defender
            required property bool collision
            property real flow: 0
            readonly property real span: Math.hypot(to.center.x-from.center.x,to.center.y-from.center.y)
            // 卡片在桌面上运动，光迹在屏幕上绘制，两者不能混用透视投影前后的角度。
            readonly property real dx: (to.slot || to.center).x-(from.slot || from.center).x
            readonly property real dy: (to.slot || to.center).y-(from.slot || from.center).y
            readonly property real heading: Math.atan2(dy,dx)
            readonly property real turn: (heading*180/Math.PI+360)%180-90
            readonly property real halfEdge: (from.rotation%180 ? from.slot?.width : from.slot?.height)/2 || 58
            readonly property real distance: Math.max(0,Math.hypot(dx,dy)-halfEdge*1.05)
            // 先向后压，再加速撞上目标。命中时卡片急停，碎光继续飞出，不移动牌桌。
            readonly property real release: Math.min(1,Math.max(0,(flow-0.245)/0.255))
            readonly property real speedIn: Math.pow(release,1.69)
            readonly property real settle: Math.max(0,(flow-0.66)/0.34)
            readonly property real windup: collision ? animationSurface.smooth(flow/0.205)*(1-speedIn) : 0
            readonly property real drive: flow<0.5 ? speedIn : (1-settle)**2*(1+1.55*settle)
            readonly property real lean: animationSurface.smooth(flow/0.225)*(1-animationSurface.smooth(settle))
            readonly property real bank: turn*lean-Math.min(1,Math.abs(turn)/22)*(turn<0?-1:1)*8*windup
            readonly property real impact: collision && flow>0.5 ? (flow-0.5)*2 : 0
            readonly property real push: impact<0.19 ? 1-(1-impact/0.19)**2 : 1-animationSurface.smooth((impact-0.19)/0.72)
            readonly property real punch: push*42
            readonly property real reach: collision ? distance*drive-56*windup
                : 9*Math.sin(flow*Math.PI)
            x:from.center.x; y:from.center.y
            rotation:Math.atan2(to.center.y-from.center.y,to.center.x-from.center.x)*180/Math.PI
            transformOrigin:Item.TopLeft
            NumberAnimation on flow {
                objectName:"strikeTimeline"
                from:0;to:1;duration:arrow.duration
                onFinished:animationSurface.finish(arrow)
            }
            // 按投影后的卡高缩放。直攻没有目标卡，用出发卡的尺寸。
            readonly property real unit: {
                const corners=defender ? to.corners : from.corners
                return Math.hypot(corners[0].x-corners[3].x,corners[0].y-corners[3].y)/116
            }
            property bool burstStarted: false
            onFlowChanged: {
                if(collision && flow>0.5 && !burstStarted){
                    burstStarted=true
                    if(animationSurface.residue)animationSurface.residue.destroy()
                    animationSurface.residue=meteorBurst.createObject(animationSurface,{cx:to.center.x,cy:to.center.y,
                        unit:unit,heading:rotation,direct:!defender,duration:duration*1.2})
                }
            }
        }
    }
    // 命中后光屑自行消散，不延长消息队列的等待时间。
    property Item residue: null
    Component {
        id: meteorBurst
        EffectCanvas {
            id: blastCanvas
            required property real cx
            required property real cy
            required property real unit
            required property real heading
            required property bool direct
            required property int duration
            readonly property real extent: (direct?332:265)*unit
            property real time: 0
            x:cx-extent; y:cy-extent
            width:2*extent; height:width
            onTimeChanged: requestPaint()
            onPaint:{
                const c=getContext("2d")
                c.reset()
                c.translate(extent,extent)
                c.scale(unit,unit)
                c.rotate(heading*Math.PI/180)
                AttackEffects.impact(c,time,heading,direct)
            }
            NumberAnimation on time {
                objectName:"afterglow"
                from:0;to:1;duration:blastCanvas.duration
                onFinished:blastCanvas.destroy()
            }
        }
    }

    DuelRibbon {
        id: banner
        objectName: "duelBanner"
        parent: animationSurface.noticeHost || animationSurface
        docked: !!animationSurface.noticeHost
        readonly property bool raised: animationSurface.answering && !phase && !result && !opening
        center: animationSurface.noticeHost ? Qt.point(parent.width/2,parent.height/2)
            : raised ? Qt.point(animationSurface.presentationCenter.x,animationSurface.resultY) : animationSurface.presentationCenter
        maximumWidth: animationSurface.noticeHost ? parent.parent.width-48 : animationSurface.width-24
        maximumHeight: animationSurface.noticeHost ? parent.height-12 : animationSurface.height
        visible: opacity>0 && !occupied
        occupied: animationSurface.centerOccupied && !raised
        phaseUnit: animationSurface.phaseUnit
    }
}
