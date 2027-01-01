import QtQuick
import QtTest
import "../../qml" as App

Item {
    App.Main { id: ui; width: 1100; height: 760; avatarLookupEnabled: false }
    QtObject {
        id: room
        property var request: ({})
        property int serial: 0
        property int answerIndex: -1
        property bool observer: false
        property bool inDuel: true
        property bool reconnecting: false
        property var info: ({gameNumber:0})
        signal changed()
        function ask(mode) {
            const labels=mode==="rps" ? ["剪刀","石头","布"] : ["先攻","后攻"]
            request={mode,message:0,serial:++serial,options:labels.map(label=>({label}))}
        }
        function answer(id,choices) {
            if(id!==request.serial)return false
            answerIndex=choices[0]
            request={}
            return true
        }
    }
    TestCase {
        name: "OpeningDuel"
        when: windowShown
        function init() {
            findChild(ui.contentItem,"openingDuel").session=room
            room.info={gameNumber:0}
            room.inDuel=true
            room.ask("rps")
        }
        function cleanup() {
            findChild(ui.contentItem,"duelAnimations").clear()
            room.request={}
            room.observer=false
            room.reconnecting=false
            room.inDuel=false
            room.changed()
        }
        function reveal(own,opponent) {
            client.session.animationRequested({kind:"openingRps",own,opponent})
        }
        function capture(name) {
            if(!captureDirectory)return
            wait(380)
            grabImage(ui.contentItem).save(captureDirectory+"/opening-"+name+".png")
        }
        function verifyHands(panel,own,other) {
            for (const i of [0,1]) {
                const hand=findChild(panel,"openingHand-"+i)
                verify(hand.visible)
                compare(hand.move,i===0 ? own : other)
                tryCompare(hand,"status",Image.Ready)
                compare(hand.opacity,1)
            }
        }
        function test_repeatAndChoose() {
            const panel=findChild(ui.contentItem,"openingDuel")
            const button=i=>findChild(panel,"openingChoice-"+i)
            tryVerify(()=>panel.visible && button(2)?.visible)
            waitForRendering(ui.contentItem)
            capture("first")
            for(const i of [0,1,2])tryCompare(findChild(button(i),"openingFace"),"status",Image.Ready)
            const original=button(0).mapToItem(ui.contentItem,0,0)
            for(let i=0;i<2;++i) {
                mouseClick(button(i))
                compare(panel.submitted,i+1)
                verify(!panel.handlesRequest)
                reveal(i+1,i+1)
                room.ask("rps")
                tryVerify(()=>panel.picking && panel.tie && button(2)?.visible)
                compare(button(0).mapToItem(ui.contentItem,0,0),original)
                verify(!findChild(ui,"responseDialog").visible)
                if(i===0) {
                    mouseMove(button(1))
                    capture("tie")
                    wait(410)
                    verifyHands(panel,1,1)
                }
            }
            mouseClick(button(2))
            reveal(3,2)
            room.ask("turnOrder")
            const order=findChild(panel,"openingOrder-1")
            verify(panel.ordering && panel.won && order.enabled)
            verify(!findChild(ui,"duelAnimations").transitionBusy)
            mouseMove(findChild(panel,"openingOrder-0"))
            capture("win")
            wait(410)
            verifyHands(panel,3,2)
            compare(order.text,"后攻")
            compare(findChild(order,"orderEnglish").text,"GO SECOND")
            compare(findChild(panel,"openingOrder-0").text,"先攻")
            compare(findChild(findChild(panel,"openingOrder-0"),"orderEnglish").text,"GO FIRST")
            mouseClick(order)
            verify(!panel.handlesRequest)
            compare(room.answerIndex,1)
            verify(room.request.serial===undefined)
            tryCompare(panel,"visible",false)
        }
        function test_opponentChooses() {
            const panel=findChild(ui.contentItem,"openingDuel")
            mouseClick(findChild(panel,"openingChoice-0"))
            capture("waiting")
            reveal(1,2)
            tryVerify(()=>panel.result && !panel.won && !panel.tie)
            verify(!panel.handlesRequest)
            capture("loss")
            room.info={gameNumber:1}
            room.changed()
            verify(!panel.visible)
        }
        function test_immediateRematchHitAreas() {
            const panel=findChild(ui.contentItem,"openingDuel")
            const button=i=>findChild(panel,"openingChoice-"+i)
            const centers=[0,1,2].map(i=>button(i).mapToItem(ui.contentItem,button(i).width/2,button(i).height/2))
            // 不等待渲染或截图。按原来的屏幕落点连续出拳，避免误点尚未排开的相邻选项。
            for(const i of [0,1,2,0]) {
                verify(button(i).enabled)
                mouseClick(ui.contentItem,centers[i].x,centers[i].y)
                compare(room.answerIndex,i)
                compare(panel.submitted,i+1)
                verify(!button(i).enabled)
                reveal(i+1,i+1)
                room.ask("rps")
            }
            mouseClick(button(0))
            reveal(1,3)
            room.ask("turnOrder")
            verify(!button(0).enabled)
            mouseClick(findChild(panel,"openingOrder-0"))
            compare(room.answerIndex,0)
            verify(!panel.handlesRequest)
        }
        function test_requestRouting() {
            const panel=findChild(ui.contentItem,"openingDuel")
            const old=room.request.serial
            room.ask("rps")
            panel.choose(old,1)
            compare(room.request.serial,old+1)
            room.request=Object.assign({},room.request,{message:19})
            verify(!panel.handlesRequest)
            room.request=Object.assign({},room.request,{message:132})
            verify(panel.picking && panel.handlesRequest)
            room.ask("turnOrder")
            verify(panel.ordering && panel.handlesRequest && !panel.result)
            mouseClick(findChild(panel,"openingOrder-1"))
            compare(room.answerIndex,1)
        }
        function test_effectRematch() {
            const panel=findChild(ui.contentItem,"openingDuel")
            const motion=findChild(ui.contentItem,"duelAnimations")
            const ask=()=>{room.request={serial:++room.serial,mode:"rps",message:132}}
            room.info={gameNumber:1}
            ask()
            const first=room.serial
            mouseClick(findChild(panel,"openingChoice-1"))
            room.changed()
            verify(panel.visible && panel.effectPending && !panel.handlesRequest)
            compare(panel.submitted,2)
            motion.play({kind:"rps",own:2,opponent:2,duration:1000})
            room.changed()
            verify(panel.tie && !panel.ordering && !panel.showHands && !panel.effectPending)
            verifyHands(panel,2,2)
            ask()
            panel.choose(first,1)
            verify(panel.picking && panel.tie && panel.showHands)
            mouseClick(findChild(panel,"openingChoice-0"))
            compare(room.answerIndex,0)
            verify(panel.effectPending && panel.submitted===1)
            // 第二轮很快结束时，上一轮的平局动画还在播放。
            verify(!!panel.effectResult)
            motion.play({kind:"rps",own:1,opponent:3,duration:350})
            verifyHands(panel,1,3)
            verify(panel.won && !panel.ordering)
            tryVerify(()=>!panel.visible && !motion.transitionBusy)
        }
        function test_effectWaitYieldsToReconnect() {
            const panel=findChild(ui.contentItem,"openingDuel")
            room.info={gameNumber:1}
            room.request={serial:++room.serial,mode:"rps",message:132}
            mouseClick(findChild(panel,"openingChoice-2"))
            room.changed()
            verify(panel.effectPending && panel.visible)
            room.reconnecting=true
            room.changed()
            verify(!panel.effectPending && !panel.visible)
        }
        function test_effectPlayback() {
            const panel=findChild(ui.contentItem,"openingDuel")
            const motion=findChild(ui.contentItem,"duelAnimations")
            room.request={}
            room.observer=true
            room.inDuel=false
            for (const opponent of [1,2,3]) {
                motion.play({kind:"rps",own:1,opponent,duration:500,playbackRate:2})
                room.changed()
                verify(panel.visible && !panel.handlesRequest && !panel.showHands)
                compare(panel.rate,2)
                verifyHands(panel,1,opponent)
                motion.clear()
                verify(!panel.visible && !motion.transitionBusy)
            }
        }
        function test_startRibbonSharesDealOnly() {
            const motion=findChild(ui.contentItem,"duelAnimations")
            const banner=findChild(motion,"duelBanner")
            motion.play({kind:"banner",text:"决斗开始",duration:680,resultKind:4,hold:0,resetOverlays:true})
            verify(!motion.transitionBusy && !motion.presentationBusy)
            tryVerify(()=>banner.opacity>0)
            banner.occupied=true
            tryCompare(banner,"opacity",1)
            compare(banner.readTime,400)
            wait(300)
            compare(banner.opacity,1)
            tryCompare(banner,"playing",false)
            compare(banner.opacity,0)
            banner.occupied=Qt.binding(()=>motion.centerOccupied)
        }
    }
}
