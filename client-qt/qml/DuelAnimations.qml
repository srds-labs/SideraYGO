import QtQuick
import "Theme.js" as Theme
import QtQuick.Controls
import "CardGeometry.js" as Geometry

// 场面消息由 DuelSession 按原版顺序调度；这一层只呈现当前事件，不接收点击。
Item {
    id: animationSurface
    readonly property real setOpacity: Window.window?.setCardOpacity ?? Theme.defaultSetOpacityPercent / 100
    readonly property real setBackOpacity: Window.window?.setBackOpacity ?? Theme.defaultSetBackPercent / 100
    enabled: false
    property var locate: function(location) { return null }
    property point presentationCenter: Qt.point(width/2, height/2)
    property var flights: []
    property bool exitingPractice:false
    property var heldInstances:[]
    property var collectionStart:[0,0]
    property var collectionTarget:[0,0]
    property real collectionProgress:0
    readonly property var collectionCounts:exitingPractice?[1,64].map((location,i)=>({player:0,location:location,
        count:Math.round(collectionStart[i]+(collectionTarget[i]-collectionStart[i])*collectionProgress)})):[]
    signal practiceCollected()
    property double hintedZones: 0
    Timer {id: zoneHintTimer;interval: 667;onTriggered: animationSurface.hintedZones=0}
    property var chainLinks: client.session.info.chainLinks || []
    readonly property int activeCount: flights.length
    readonly property bool presentationBusy: activeCount > 0 || bannerAnimation.running
    // 等待后续消息才能落位的超量素材不是正在播放的动画，不能阻塞录像推进。
    readonly property bool transitionBusy: flights.some(f=>f.motion!=="overlayHold") || bannerAnimation.running
    // 取对象与效果提示只是原地高亮，不能从侧栏列表或场上牌堆移除实体卡。
    readonly property var movingInstances: heldInstances.concat(flights
        .filter(f => f.motion!=="target" && f.motion!=="highlight")
        .map(f => f.instance).filter(id => id > 0))
    readonly property var targetInstances: flights.filter(f => f.motion==="target" && f.departed).map(f => f.instance)
    readonly property var fieldHints: flights.filter(f => f.fieldHint && f.departed)
    readonly property var pileShuffles:flights.filter(f=>f.motion==="shufflePile")
    readonly property var pileDepartures:flights.filter(f=>f.sourceLocation && [1,64].indexOf(f.sourceLocation.location)>=0 && f.motion==="move")
    function pendingCount(player,location){return pileDepartures.filter(f=>f.sourceLocation.player===player && f.sourceLocation.location===location && !f.departed).length}
    function returningLocation(card){return (Number(card.type)&(0x40|0x2000|0x800000|0x4000000))?64:1}
    function collectPractice(scene,preparedDeck){
        if(exitingPractice || presentationBusy)return
        collectionProgress=0
        collectionStart=[(scene.ownDeck || []).length,(scene.ownExtra || []).length]
        collectionTarget=preparedDeck?[preparedDeck.main.length,preparedDeck.extra.length]:collectionStart.slice()
        exitingPractice=true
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
                if(player===0 && [1,64].indexOf(section[1])>=0)continue
                cards.forEach((card,i)=>{
                    // 对方牌堆只复制顶牌，下面实体一起隐藏；不生成几十张重合碎片。
                    if(player===0 || !pile || i===cards.length-1)add(card,player,section[1],section[0]==="SpecialSpells"?i+5:i,cards.length)
                    if(player===1 && card.instance)held.push(card.instance)
                })
            }
        }
        ;(scene.extraMonsters || []).forEach((card,i)=>add(card,card.relativePlayer || 0,4,card.relativePlayer?6-i:5+i,0))
        for(const entry of entries){
            const card=entry.card,from=entry.from
            if(from.player===1 || (Number(card.type)&0x4000)){
                const pose=locate(from)
                if(pose){
                    const piece=dissolveComponent.createObject(animationSurface,{
                        from:Geometry.normalized(pose),card:displayCard(card),instance:card.instance,
                        opponentHand:from.player===1 && from.location===2,delay:(entries.indexOf(entry)%7)*18
                    })
                    if(piece)flights=flights.concat([piece])
                }
            }else{
                play({kind:"move",from:from,to:{player:0,location:returningLocation(card),sequence:0,position:8},fromCard:card,
                    card:Object.assign({},card,{code:0,known:false,kind:"hidden",faceDown:true,location:returningLocation(card)}),
                    flip:true,duration:380,delay:0})
                // 超量素材也是实际卡片，收回主卡组。
                for(const material of card.overlayCards || [])play({kind:"move",from:from,to:{player:0,location:returningLocation(material),sequence:0,position:8},fromCard:material,card:Object.assign({},material,{code:0,known:false,kind:"hidden",location:returningLocation(material)}),flip:true,duration:380,delay:0})
            }
        }
        heldInstances=held
        collectTimer.restart()
    }
    Timer {id:collectTimer;interval:400;onTriggered:{
        // 与对局共用同一个整叠洗牌实例，数量变化也在相同的 500 ms 内完成。
        animationSurface.play({kind:"shuffle",from:{player:0,location:1},duration:500})
        collectionShuffle.start()
    }}
    NumberAnimation {
        id:collectionShuffle;target:animationSurface;property:"collectionProgress";from:0;to:1;duration:500
        onFinished:{animationSurface.practiceCollected();animationSurface.clear()}
    }
    function displayCard(raw) {
        if(!raw || !raw.code || raw.known === false || (raw.location===1 || raw.location===64) && raw.faceDown) return {code: 0, kind: "hidden", known: false, empty: false}
        return Object.assign({}, client.cardInfo(raw.code), raw)
    }
    function smooth(value) {
        const t=Math.max(0,Math.min(1,value))
        return t*t*(3-2*t)
    }
    function finish(flight) {
        flights = flights.filter(f => f !== flight)
        flight.destroy()
    }
    function clear() {
        collectTimer.stop();collectionShuffle.stop();exitingPractice=false;heldInstances=[];collectionProgress=0
        const previous = flights
        flights = []
        for(const flight of previous) flight.destroy()
        bannerAnimation.stop(); banner.opacity = 0
        hintedZones=0;zoneHintTimer.stop()
    }
    function play(event) {
        if(event.kind==="shuffle" && event.from && [1,64].indexOf(event.from.location)>=0){
            // 协议逐张通知洗牌，显示层合并成整叠运动；卡牌仍留在原区域维持厚度。
            if(pileShuffles.some(f=>f.player===event.from.player && f.location===event.from.location))return
            const motion=pileShuffleComponent.createObject(animationSurface,{player:event.from.player,location:event.from.location,duration:event.duration || 500})
            if(motion)flights=flights.concat([motion])
            return
        }
        if(event.kind === "banner") {
            if(event.resetOverlays)for(const flight of flights.slice())if(flight.motion==="overlayHold")finish(flight)
            banner.text = event.text
            banner.duration = event.duration || 500
            bannerAnimation.restart()
            return
        }
        if(event.kind === "chainSolve" || event.kind === "lifeSet") return
        if(event.kind === "zones") {hintedZones=event.mask;zoneHintTimer.interval=event.duration || 200;zoneHintTimer.restart();return}
        if(event.kind === "showCard") {
            if(!event.card || !event.card.code) return
            const show=showCardComponent.createObject(animationSurface,{card:displayCard(event.card),style:event.style || "activate",number:event.number || 0,duration:event.duration || 500})
            if(show)flights=flights.concat([show])
            return
        }
        if(event.kind === "rps") {
            const result=rpsComponent.createObject(animationSurface,{own:event.own,opponent:event.opponent,duration:event.duration || 1000})
            if(result)flights=flights.concat([result])
            return
        }
        if(event.kind === "life") {
            const amount=lifeComponent.createObject(animationSurface,{text:event.text,color:event.color,opponent:event.player===1,duration:event.duration || 383})
            if(amount)flights=flights.concat([amount])
            return
        }
        const start = locate(event.from), end = locate(event.to)
        const from = start ? Geometry.normalized(start) : null, to = end ? Geometry.normalized(end) : null
        if(!from || !to) return
        if(event.kind === "attack") {
            const arrow = attackComponent.createObject(animationSurface, {from: from, to: to,duration:event.duration || 200})
            if(arrow) flights = flights.concat([arrow])
            return
        }
        const instance = event.card ? event.card.instance || 0 : 0
        for(const flight of flights.slice()) if(instance && flight.instance === instance) finish(flight)
        // 批量刷新只保留有限的短动画，避免观战快进产生积压。
        while(flights.length >= 256) finish(flights[0])
        // 场上原地提示只传时间进度，直接点亮实体卡，避免飞行副本遮住攻守或露出原色。
        if ((event.kind==="target" || event.kind==="highlight") && [4,8].includes(event.from.location) && instance) {
            const hint=fieldHintComponent.createObject(animationSurface,{
                instance:instance,motion:event.kind,duration:event.duration || 167,delay:event.delay || 0})
            flights=flights.concat([hint])
            return
        }
        const knownSet=!!event.card.code && event.card.known!==false && !!event.card.faceDown && [4,8].indexOf(event.to.location)>=0
        const turnToSet=knownSet && (event.kind==="move" || event.kind==="position")
            && !([4,8].indexOf(event.from.location)>=0 && !!event.fromCard.faceDown)
        const flight = cardComponent.createObject(animationSurface, {
            from: from, to: to, instance: instance,
            sourceLocation:event.from,
            initialCard: displayCard(event.fromCard), finalCard: displayCard(event.card),
            duration: event.duration || 167, delay: event.delay || 0, motion: event.kind,
            opponentSource: event.from.player===1 && event.from.location===2,
            opponentTarget: event.to.player===1 && event.to.location===2,
            handLanding: event.kind==="move" && event.from.player===1 && event.from.location===2 && [4,8].indexOf(event.to.location)>=0,
            knownSet: knownSet,
            flip: event.flip===true || turnToSet || !knownSet
                && (event.kind === "position" && !!event.fromCard.faceDown !== !!event.card.faceDown
                || event.from.location === 1 && event.to.location === 2 && event.card.known !== false && !!event.card.code
                || event.from.player===1 && event.from.location===2 && [4,8].indexOf(event.to.location)>=0 && event.card.known !== false && !!event.card.code)
        })
        if(flight) flights = flights.concat([flight])
    }
    Component {
        id:fieldHintComponent
        Item {
            id:hint
            readonly property bool fieldHint:true
            required property int instance
            required property string motion
            required property int duration
            required property int delay
            property bool departed:false
            property real progress:0
            readonly property real pulse:0.15+0.85*Math.abs(Math.cos(progress*Math.PI*(duration<200?1:3)))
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
            property string motion:"shufflePile"
            property int instance:0
            property int player:0
            property int location:1
            property int duration:500
            property real progress:0
            readonly property int cycles:Math.max(1,Math.min(4,Math.floor(duration/125)))
            readonly property real offset:Math.sin(progress*Math.PI*2*cycles)*7*Math.sin(progress*Math.PI)
            NumberAnimation on progress {
                from:0;to:1;duration:shuffle.duration
                onFinished:animationSurface.finish(shuffle)
            }
        }
    }
    Component {
        id:dissolveComponent
        Item {
            id:dissolve
            property bool opponentHand: false
            readonly property bool knownSet: Theme.showsKnownBack(card, opponentHand)
            property string motion:"dissolve"
            property int instance:0
            property var from
            property var card
            property int delay:0
            property real progress:0
            width:177;height:254
            transform:Matrix4x4 {matrix:Geometry.matrix(dissolve.from.corners)}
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
                        anchors.fill: fragment
                        source: dissolve.knownSet ? client.assets.cover : ""
                        sourceSize: Qt.size(354,508); asynchronous:true; mipmap:true
                        opacity: animationSurface.setBackOpacity
                    }
                    Image {
                        id: fragment
                        x:-(parent.index%4)*177/4;y:-Math.floor(parent.index/4)*254/6
                        width:177;height:254
                        source:dissolve.card.kind==="hidden"?client.assets.cover:(dissolve.card.image || "")
                        sourceSize:Qt.size(354,508);asynchronous:true;cache:true;mipmap:true
                        opacity: dissolve.knownSet ? animationSurface.setOpacity : 1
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
        id: cardComponent
        Item {
            id: flight
            property var from
            property var to
            property var sourceLocation
            property bool departed:false
            property int instance: 0
            readonly property alias presentedCard: flyingCard
            property var initialCard
            property var finalCard
            property bool flip: false
            property bool knownSet: false
            property bool opponentSource: false
            property bool opponentTarget: false
            property bool handLanding: false
            // 所有状态由同一个进度驱动，避免换面与位移使用两个计时器产生跳帧。
            readonly property real travelProgress: animationSurface.smooth(handLanding ? (progress-0.35)/0.65 : progress)
            readonly property real flipProgress: animationSurface.smooth(handLanding ? progress/0.35 : progress)
            readonly property real revealProgress: progress<0.25 ? animationSurface.smooth(progress/0.25)
                : progress>0.75 ? 1-animationSurface.smooth((progress-0.75)/0.25) : 1
            readonly property real faceTurn: motion==="reveal" ? revealProgress : flip ? flipProgress : 1
            readonly property bool showingFinal: motion==="reveal" || flip ? faceTurn>=0.5 : true
            readonly property real faceAngle: motion==="reveal" || flip ? (faceTurn<0.5 ? -180*faceTurn : 180-180*faceTurn) : 0
            readonly property real sourceBack: Theme.showsKnownBack(initialCard, opponentSource) ? 1 : 0
            readonly property real targetBack: Theme.showsKnownBack(finalCard, opponentTarget) ? 1 : 0
            readonly property real shownBack: {
                if(motion==="reveal")return showingFinal ? 0 : opponentSource && progress>0.75 ? targetBack : sourceBack
                // 翻到侧边时同步切换两层。洗牌时跟随当前实际绘制的牌面。
                if(flip)return showingFinal ? targetBack : sourceBack
                if(knownSet)return targetBack
                if(motion==="shuffleHand" || motion==="shuffleSet")return progress<0.8 ? sourceBack : targetBack
                return sourceBack+(targetBack-sourceBack)*travelProgress
            }
            property string motion: "move"
            property int duration: 167
            property int delay: 0
            property real progress: 0
            readonly property var pose: {
                const value=Geometry.interpolate(from,to,travelProgress)
                let dx=0
                if(motion==="peek" || motion==="reveal")dx=Math.sin(progress*Math.PI)*25
                else if(motion==="shuffle")dx=Math.sin(progress*Math.PI*10)*(12+(instance%7))*Math.sin(progress*Math.PI)
                else if(motion==="shuffleHand" || motion==="shuffleSet")dx=(animationSurface.width/2-value.center.x)*Math.sin(progress*Math.PI)
                return Geometry.pose(value.corners.map(p=>({x:p.x+dx,y:p.y})),value.rotation)
            }
            width: 177; height: 254
            // 延迟抽出的卡留在实体牌堆中，不用飞行副本盖住数量标签。
            visible:departed || !sourceLocation || [1,64].indexOf(sourceLocation.location)<0 || motion!=="move"
            z: finalCard.location===128 ? -1 : 0
            opacity: motion==="appear" ? progress : motion==="disappear" ? 1-progress : motion==="target" ? 0.15+0.85*Math.abs(Math.cos(progress*Math.PI*(duration<200?1:3))) : 1
            transform: Matrix4x4 { matrix: Geometry.matrix(flight.pose.corners) }
            CardTile {
                id: flyingCard
                anchors.fill: parent; compact: true
                knownBackAmount: flight.shownBack
                cardData: flight.knownSet ? flight.finalCard
                    : (flight.motion==="shuffleHand" || flight.motion==="shuffleSet") && flight.progress<0.8 ? flight.initialCard
                    : flight.showingFinal || flight.motion==="reveal" && flight.opponentSource && flight.progress>0.75 ? flight.finalCard : flight.initialCard
                targetFlash: flight.motion==="target"
                effectActive: flight.motion==="highlight" || flight.motion==="reveal"
                transform: Rotation { id: faceRotation; origin.x: flyingCard.width / 2; origin.y: flyingCard.height / 2; axis.y: 1; axis.x: 0; axis.z: 0; angle: flight.faceAngle }
            }
            SequentialAnimation {
                id: travel
                objectName: "cardFlightTravel"
                PauseAnimation {duration: flight.delay}
                ScriptAction {script:flight.departed=true}
                NumberAnimation { target: flight; property: "progress"; from: 0; to: 1; duration: flight.duration; easing.type: Easing.Linear }
                onFinished: animationSurface.finish(flight)
            }
            Component.onCompleted: if(motion!=="overlayHold")travel.start()
        }
    }
    Repeater {
        model: animationSurface.chainLinks.length>1 || client.session.info.drawSingleChain ? animationSurface.chainLinks : []
        delegate: DuelNumber {
            id: chain
            required property var modelData
            number: modelData.number
            objectName: "chainNumber-" + number
            readonly property var point: animationSurface.locate(modelData)
            readonly property var pose: point ? Geometry.normalized(point) : null
            readonly property real cardWidth: {
                if (!pose) return 0
                const a = pose.corners[0], b = pose.corners[1]
                return Math.hypot(b.x-a.x, b.y-a.y)
            }
            // 同格连锁按未处理的编号居中排布，避免放大后的数字相互遮挡。
            readonly property var group: animationSurface.chainLinks.filter(c => !c.solved && c.player===modelData.player
                && c.location===modelData.location && c.sequence===modelData.sequence)
            readonly property int columns: Math.max(1, Math.ceil(Math.sqrt(group.length)))
            readonly property int slot: group.findIndex(c => c.number===number)
            readonly property int row: Math.floor(slot/columns)
            readonly property int rowSize: Math.min(columns,group.length-row*columns)
            readonly property real diameter: Math.max(46,Math.min(88,cardWidth*0.86))
            width: columns > 1 ? Math.max(28,diameter*1.22/columns) : diameter
            x: pose ? pose.center.x-width/2 + (slot-row*columns-(rowSize-1)/2)*(width+1) : 0
            y: pose ? pose.center.y-height/2 + (row-(Math.ceil(group.length/columns)-1)/2)*(height+1) : 0
            visible: !!pose && !modelData.solved
            SequentialAnimation on opacity {
                loops: 5;running: chain.modelData.resolving===true
                NumberAnimation {to: 0;duration: 50}
                NumberAnimation {to: 1;duration: 50}
            }
        }
    }
    Component {
        id: showCardComponent
        Item {
            id: show
            objectName: "effectCardDisplay"
            property int instance: 0
            property var card
            property string style
            property int number: 0
            property int duration: 500
            property real progress: 0
            readonly property bool summoning:style==="summon" || style==="special"
            readonly property bool negated: style === "negate"
            // 两次短促放电后骤暗，整张卡同时失色。沿用消息时长和统一的退场时序。
            readonly property real discharge: negated ? Math.max(
                0, 0.78-Math.abs(progress-0.2)*12, 1-Math.abs(progress-0.39)*11) : 0
            readonly property real powerLoss: negated ? animationSurface.smooth((progress-0.43)/0.055) : 0
            readonly property color lightColor:style==="special"?Theme.link:summoning?Theme.own:Theme.gold
            readonly property real entrance:1-Math.pow(1-Math.min(1,progress/0.26),3)
            readonly property real departure:animationSurface.smooth((progress-0.8)/0.2)
            readonly property real lightProgress:Math.max(0,Math.min(1,(progress-0.06)/0.56))
            readonly property real lightStrength:Math.sin(Math.PI*lightProgress)
            readonly property alias presentation:presentation
            width: height*177/254; height: Math.min(300,animationSurface.height*0.36)
            x: animationSurface.presentationCenter.x-width/2
            y: animationSurface.presentationCenter.y-height/2
            Item {
                id:presentation
                width:parent.width;height:parent.height
                y:12*(1-show.entrance)-3*show.departure
                scale:0.94+0.06*show.entrance+0.012*show.departure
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
                    anchors.fill: parent; cardData: show.card; compact: true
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
                        color: show.powerLoss > 0 ? "#050910" : "#b8f4ff"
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
    Component {
        id: rpsComponent
        Item {
            id: result
            anchors.fill: parent
            property int instance: 0
            property int own: 0
            property int opponent: 0
            property int duration: 1000
            property real progress: 0
            readonly property string outcome: own===opponent ? "平局 · 再来一次" : (own-opponent+3)%3===1 ? "猜拳胜利" : "对方猜拳胜利"
            Rectangle {
                width: 380;height: 252;radius: 12;color: Theme.panelRaised;border.color: Theme.border
                x: animationSurface.presentationCenter.x-width/2
                y: animationSurface.presentationCenter.y-height/2
                opacity: Math.min(1,result.progress*10)
                scale: 0.96+0.04*Math.min(1,result.progress*10)
                Text {anchors.horizontalCenter: parent.horizontalCenter;y: 18;text: result.outcome;color: Theme.text;font.pixelSize: 24;font.bold: true}
                Repeater {
                    model: [result.own,result.opponent]
                    delegate: Item {
                        required property int modelData
                        required property int index
                        width: 110;height: 140;x: index===0 ? 40 : 230;y: 58
                        HandGesture {id: hand;anchors.fill: parent;gesture: parent.modelData}
                        Text {visible: hand.status!==Image.Ready;anchors.centerIn: parent;text: ["?","剪刀","石头","布"][parent.modelData] || "?";color: Theme.text;font.pixelSize: 30}
                        Text {anchors.horizontalCenter: parent.horizontalCenter;y: 150;text: index===0 ? "我方" : "对方";color: Theme.muted;font.pixelSize: 15}
                    }
                }
                Text {anchors.centerIn: parent;text: "VS";color: Theme.gold;font.pixelSize: 20}
            }
            NumberAnimation on progress {from: 0;to: 1;duration: result.duration;onFinished: animationSurface.finish(result)}
        }
    }
    Component {
        id: lifeComponent
        Text {
            id: amount
            property int instance: 0
            property bool opponent: false
            property int duration: 383
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height*(opponent?0.28:0.64)
            font.pixelSize: 34;font.bold: true;style: Text.Outline;styleColor: "#142332"
            SequentialAnimation on opacity {
                PauseAnimation {duration: Math.max(0,amount.duration-167)}
                NumberAnimation {to: 0;duration: 167}
                onFinished: animationSurface.finish(amount)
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
            property real flow: 0
            x: from.center.x; y: from.center.y
            width: Math.hypot(to.center.x - x, to.center.y - y); height: 6
            rotation: Math.atan2(to.center.y - y, to.center.x - x) * 180 / Math.PI
            transformOrigin: Item.Left
            Rectangle { anchors.fill: parent; color: Theme.gold; radius: 3 }
            Text { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: "▶"; font.pixelSize: 24; color: Theme.available }
            NumberAnimation on flow {from: 0;to: 1;duration: 300;loops: Animation.Infinite}
            Repeater {
                model: 3
                Text {required property int index;x: ((arrow.flow+index/3)%1)*Math.max(0,arrow.width-18);anchors.verticalCenter: parent.verticalCenter;text: "›";font.pixelSize: 22;color: Theme.number}
            }
            SequentialAnimation on opacity {
                NumberAnimation { from: 0; to: 1; duration: arrow.duration*0.2 }
                PauseAnimation { duration: arrow.duration*0.4 }
                NumberAnimation { to: 0; duration: arrow.duration*0.4 }
                onFinished: animationSurface.finish(arrow)
            }
        }
    }
    Label {
        id: banner
        objectName: "duelBanner"
        property int duration: 500
        property real slide: 0
        x: animationSurface.presentationCenter.x - width / 2 + slide
        y: animationSurface.presentationCenter.y - height / 2
        opacity: 0; padding: 12
        font.pixelSize: 26; color: Theme.text
        background: Rectangle { color: Theme.badge; radius: 6; border.color: Theme.own }
    }
    SequentialAnimation {
        id: bannerAnimation
        ParallelAnimation {
            NumberAnimation { target: banner; property: "opacity"; from: 0;to: 1; duration: Math.min(100,banner.duration/4) }
            NumberAnimation { target: banner; property: "slide";from: 80;to: 0;duration: Math.min(100,banner.duration/4) }
        }
        PauseAnimation { duration: banner.duration-Math.min(100,banner.duration/4)-Math.min(180,banner.duration/4) }
        ParallelAnimation {
            NumberAnimation { target: banner; property: "opacity"; to: 0; duration: Math.min(180,banner.duration/4) }
            NumberAnimation { target: banner; property: "slide";to: -80;duration: Math.min(180,banner.duration/4) }
        }
    }
}
