import QtQuick
import QtQuick.Controls
import QtTest
import "../../qml" as App
import "../../qml/Theme.js" as Theme

Item {
    App.Main {id:ui;width:1440;height:940;avatarLookupEnabled:false}
    TestCase {
        name:"PracticeHome";when:windowShown
        function item(name){const result=findChild(ui.contentItem,name) || findChild(ui,name);verify(result!==null,name);return result}
        // 前一用例的 leave 会异步退回书房。各用例从静止画面开始，
        // 中断和抢点在单个用例内主动控制镜头进度。
        function init() { tryCompare(item("homeTransition"),"moving",false) }
        // 随机起手可能包含增殖的 G。只在测试中拒绝抽卡、准备阶段的可选连锁，
        // 仍须等到主要阶段并检查实际发牌与镜头位置。
        function waitForOpeningMainPhase(){
            let answered = -1
            tryVerify(()=>{
                if(client.engine.busy)return false
                const session=client.session, request=session.request
                if(session.info.phase===4)return true
                if((session.info.phase===1 || session.info.phase===2) && request.message===16
                    && request.serial!==answered) {
                    const decline=request.options.find(option=>option.decline)
                    if(decline && session.answer(request.serial,[decline.index]))answered=request.serial
                }
                return false
            },15000)
        }
        function test_openingDrawFollowsTable_data(){
            return [{tag:"random",count:5,width:1440,height:940},{tag:"custom",count:7,width:1100,height:760}]
        }
        function test_openingDrawFollowsTable(data){
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome();testDriver.enablePracticeAnimations()
            ui.width=data.width;ui.height=data.height
            const transition=item("homeTransition"),entry=item("homeEntryTimeline")
            const motion=item("duelAnimations"),hand=item("ownHandRow")
            const draws=()=>motion.flights.filter(f=>f.enteringHand && f.sourceLocation.location===1 && f.destinationLocation.player===0)
            try {
                if(data.tag==="random"){
                    const start=item("practiceRandomStart")
                    tryCompare(start,"enabled",true)
                    waitForRendering(ui.contentItem)
                    mouseClick(start)
                } else {
                    const deck=client.deckEditor.data
                    verify(client.engine.startCustomPractice(deck,deck.main.slice(0,data.count)))
                }
                tryVerify(()=>client.session.practiceMode && entry.running,15000)
                entry.pause()
                transition.entryProgress=0.6
                tryVerify(()=>draws().length===data.count,10000)
                const cards=draws()
                const clock=cards[0].moveClock
                verify(clock && cards.every(f=>f.moveClock===clock))
                clock.pause()
                const first=cards[0].from.center.y
                const initial=cards.map(f=>f.to)
                for(const progress of [0.72,0.85,1]){
                    transition.entryProgress=progress
                    waitForRendering(ui.contentItem)
                    for(const [i,f] of cards.entries()){
                        const deck=motion.locate(f.sourceLocation)
                        const target=hand.pointFor(f.destinationLocation.sequence,motion,data.count)
                        fuzzyCompare(f.from.center.y,deck.center.y,0.1,"错峰抽牌从当前牌堆起飞")
                        for(let k=0;k<4;++k){
                            fuzzyCompare(f.to.corners[k].x,target.corners[k].x,0.1)
                            fuzzyCompare(f.to.corners[k].y,target.corners[k].y,0.1)
                            fuzzyCompare(f.to.corners[k].y,initial[i].corners[k].y,0.1,"起手落下后不再上移")
                        }
                    }
                }
                verify(cards[0].from.center.y<first-5,"测试期间牌桌应实际移动")
                entry.complete()
                clock.resume()
                waitForOpeningMainPhase()
                compare(hand.cards.length,data.count)
            } finally {
                if(entry.running)entry.complete()
                client.engine.stopPractice()
            }
        }
        function test_remainingDeck(){
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            ui.width=1440;ui.height=940
            const hand=[89631139,89631139,89631139,46986414,14558127]
            const rest=[46986414,46986414,14558127,10045474,53129443,83764718,
                32864,549481,1184620,1761063,1784619,2118022,2311603,2468169,2483611,
                2863439,2906250,2964201,3134241,3573512,3797883,4035199,4042268,4179849,
                4920010,5053103,5265750,5388481,5434080,5464695,6297941,7359741,7562372,7892180,8471389]
            const deck={main:hand.concat(rest),extra:[23995346],side:[89631139]}
            verify(client.engine.startCustomPractice(deck,hand))
            try {
                // 阶段播报结束后才收到自由行动请求，换题会自动收起临时浏览。
                tryVerify(()=>!client.engine.busy && client.session.request.message===11,15000)
                const tray=item("pileTray"), pile=item("pile-0-1")
                const serial=client.session.request.serial
                tryVerify(()=>!item("homeTransition").moving)
                tryCompare(pile,"browsable",true)
                verify(!item("pile-1-1").browsable)
                mouseClick(pile)
                tryCompare(tray,"mainDeck",true)
                compare(tray.remaining.size,rest.length)
                compare(tray.remaining.uncertain,false)
                compare(tray.entries.map(c=>c.code),Array.from(client.deckEditor.sortedCodes(Array.from(new Set(rest)))))
                compare(tray.entries.find(c=>c.code===46986414).count,2)
                const tile=item("remainingCard-46986414")
                mouseMove(tile,tile.width/2,tile.height/2)
                tryVerify(()=>client.detail.code===46986414)
                mouseClick(tile)
                compare(client.session.request.serial,serial)
                verify(tray.mainDeck)
                for(const w of [1440,1100]){
                    ui.width=w;ui.height=w===1440?940:720
                    waitForRendering(ui.contentItem)
                    const last=item("remainingCard-"+tray.entries[tray.entries.length-1].code)
                    const edge=last.mapToItem(tray,last.width,last.height)
                    verify(edge.x<=tray.width && edge.y<=tray.height)
                    if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/remaining-"+w+".png")
                }
                mouseClick(tile,4,4,Qt.RightButton)
                verify(tray.opened)
                mouseClick(item("duelStage"),36,50)
                tryCompare(tray,"opened",false)
                compare(client.session.request.serial,serial)
            } finally {
                client.engine.stopPractice()
            }
        }
        function test_tableEntersPractice(){
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            // 书房切换测试使用的牌表不足五张。进场从引擎资源目录选一副可以开局的牌表。
            const playable=client.deckFiles().find(d=>parseInt(d.counts,10)>=5)
            verify(!!playable && client.deckEditor.open(playable.file))
            verify(client.deckEditor.data.main.length>=5)
            ui.width=1440;ui.height=940
            const plane=item("duelPlane"),box=item("practiceChangeDeck"),transition=item("homeTransition")
            function transparency(){
                return (1-item("fieldBase").color.a)*(1-item("fieldGrid").cellOpacity)
            }
            const configured=ui.appearance.fieldTransparency/100
            verify(configured>0)
            compare(transparency(),0)
            function point(x,y){return plane.mapToItem(ui.contentItem,x,y)}
            function capture(name){if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/entry-"+name+".png")}
            tryVerify(()=>!item("homeDeckProjection").loading)
            wait(250)
            const start=point(500,360),corner=point(0,720)
            capture("home")
            const projection=item("homeDeckProjection")
            function checkSource(){
                verify(projection.fromLens)
                const room=item("observatory")
                const point=room.mapToItem(projection.parent,room.width*1546/1920,room.height*328/1080)
                const origin=projection.mapToItem(projection.parent,projection.sourceX,projection.height+projection.beamLength)
                fuzzyCompare(origin.x,point.x,1)
                fuzzyCompare(origin.y,point.y,1,"书房光束应跟随星象仪的出光点")
            }
            checkSource()
            const glass=item("observatory")
            verify(projection.width > glass.width*0.34 && projection.width <= glass.width*0.357+1)
            verify(projection.mapToItem(glass,projection.width,projection.height).y <= glass.height*0.69+1)
            if(captureDirectory)console.log("首页投影",projection.width*ui.uiScale,projection.height*ui.uiScale,"单卡宽",projection.unit*ui.uiScale)
            mouseClick(item("practiceRandomStart"))
            tryVerify(()=>client.session.practiceMode,15000)
            const timeline=item("homeEntryTimeline")
            verify(timeline.running)
            compare(timeline.duration,800)
            timeline.pause()
            transition.entryProgress=0.16
            wait(60)
            verify(item("practicePreparation").opacity<1)
            verify(item("homeDeckProjection").opacity<1)
            const retractingCorner=point(0,720)
            // 两栏先淡出，牌桌随之放大。布局交接时应对齐已经放大的牌桌。
            transition.entryProgress=0.24
            waitForRendering(ui.contentItem)
            const expanded=point(500,360),expandedCorner=point(0,720)
            verify(corner.x>retractingCorner.x && retractingCorner.x>expandedCorner.x)
            verify(corner.y<retractingCorner.y && retractingCorner.y<expandedCorner.y)
            transition.entryProgress=0.275
            wait(100)
            for(const [p,q] of [[point(500,360),expanded],[point(0,720),expandedCorner]]){
                fuzzyCompare(p.x,q.x,1,"布局交接时横向不跳位")
                fuzzyCompare(p.y,q.y,1,"同一张牌桌连续移动")
            }
            verify(!ui.preparingPractice)
            verify(box.visible && box.opacity>0)
            capture("handoff")
            compare(transparency(),0)
            transition.entryProgress=0.64
            wait(60)
            const midwayTransparency=transparency()
            verify(midwayTransparency>0 && midwayTransparency<configured)
            const midway=point(500,360)
            verify(!box.visible)
            verify(item("centerOverlay").opacity>0 && item("centerOverlay").opacity<1)
            capture("middle")
            timeline.complete()
            waitForOpeningMainPhase()
            wait(100)
            const end=point(500,360)
            verify((midway.y-expanded.y)*(midway.y-end.y)<0,"镜头在两个实际端点之间移动")
            for(const center of [start,expanded,midway,end])
                fuzzyCompare(center.x,ui.contentItem.width/2,1,"左右栏等宽，进场时牌桌保持水平居中")
            compare(item("tabletopCameraRig").scale,1)
            compare(item("centerOverlay").opacity,1)
            verify(item("duelStage").clip && item("pileCounterLayer").clip,"进入牌局后恢复中栏裁剪")
            capture("duel")
            const arch = item("duelWindow"), rim = item("duelMatBinding")
            verify(arch.visible && rim.visible && !rim.enabled)
            fuzzyCompare(arch.farEdge, plane.mapToItem(arch,500,10).y, 1)
            fuzzyCompare(arch.nearEdge, plane.mapToItem(arch,500,710).y, 1)
            ui.appearance.stars = false
            verify(!arch.visible && rim.visible)
            ui.appearance.chooseBackground(Qt.resolvedUrl("../../qml/art/astral.jpg"))
            tryCompare(ui.appearance, "customBackground", true)
            verify(!arch.visible && rim.visible)
            ui.appearance.chooseBackground("")
            tryCompare(arch, "visible", true)
            fuzzyCompare(transparency(),configured,0.003)
            const duelCenter=point(500,360)
            mouseClick(item("homeRestart"))
            tryVerify(()=>!client.session.active && transition.departing)
            const returning=item("homeReturnTimeline")
            returning.pause()
            compare(returning.duration,800)
            verify(!item("surrenderButton").visible,"练习退出时不闪现联机投降按钮")
            verify(item("practiceControls").visible && !item("practiceControls").enabled)
            compare((ui.scene.ownHand || []).length,0,"收完的手牌不能在镜头回退时重新出现")
            transition.progress=0.36
            wait(60)
            fuzzyCompare(point(500,360).y,midway.y,1,"进退使用同一条镜头曲线")
            fuzzyCompare(point(500,360).x,ui.contentItem.width/2,1,"退场时牌桌保持水平居中")
            verify((duelCenter.y-point(500,360).y)*(expanded.y-point(500,360).y)<0)
            verify(!box.visible && !ui.preparingPractice)
            capture("return-middle")
            fuzzyCompare(transparency(),midwayTransparency,0.003)
            transition.progress=0.725
            wait(60)
            verify(box.visible && !ui.preparingPractice)
            fuzzyCompare(point(0,720).y,expandedCorner.y,1)
            // 刚切回首页布局时卡盒还在上移，不能把这一帧的光源留到动画结束。
            transition.progress=0.755
            wait(60)
            checkSource()
            transition.progress=0.84
            wait(60)
            verify(ui.preparingPractice && projection.opacity>0 && projection.opacity<1)
            fuzzyCompare(point(0,720).x,retractingCorner.x,1)
            fuzzyCompare(point(0,720).y,retractingCorner.y,1)
            checkSource()
            capture("return-home")
            returning.complete()
            tryCompare(projection,"opacity",1)
            waitForRendering(ui.contentItem)
            capture("returned")
            compare(transparency(),0)
            fuzzyCompare(point(500,360).x,ui.contentItem.width/2,1,"回到首页时牌桌保持水平居中")
            fuzzyCompare(point(500,360).y,start.y,1)
            fuzzyCompare(point(0,720).x,corner.x,1)
            fuzzyCompare(point(0,720).y,corner.y,1)
            checkSource()
        }
        SignalSpy { id: layoutSwitches; signalName: "preparingPracticeChanged" }
        function initTestCase() {
            // 等窗口创建完再监听，避免 SignalSpy 在初次排版时提前求值。
            layoutSwitches.target=ui
            verify(layoutSwitches.valid)
        }
        function test_returnFromReplay(){
            if(testDriver.practiceDataRoot())verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const session=client.session,transition=item("homeTransition"),timeline=item("homeReturnTimeline")
            verify(testDriver.startFastReplayFixture(false,5,true,false,true))
            compare(item("homeEntryTimeline").duration,200,"四倍速录像按相同倍率进场")
            tryCompare(session,"replayPlaying",false)
            verify(session.info.finished)
            compare(session.replayPosition,session.replayLength)
            compare(transition.progress,1)
            session.swapReplayView();session.seekReplay(1)
            session.swapReplayView();session.seekReplay(session.replayLength)
            compare(transition.entryProgress,1)
            verify(!ui.preparingPractice)
            fuzzyCompare(ui.uiScale,Math.max(0.85,Math.min(ui.width/1280,ui.height/940)*0.80),0.0001)
            compare(item("cardEffectText").font.pixelSize,20)
            compare(ui.sizes.hud,103)
            compare(ui.scene.ownHand.length,5)
            waitForRendering(ui.contentItem)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/return-0.png")
            layoutSwitches.clear()
            mouseClick(item("replayExit"))
            verify(!session.active)
            verify(!item("duelResultDialog").visible)
            verify(transition.departing)
            compare(ui.scene.ownHand.length,5)
            compare((client.scene.ownHand || []).length,0)
            verify(!item("practicePreparation").visible)
            if(captureDirectory){
                timeline.pause()
                for(let i=1;i<=14;++i){
                    transition.progress=i/14
                    waitForRendering(ui.contentItem)
                    grabImage(ui.contentItem).save(captureDirectory+"/return-"+i+".png")
                }
                timeline.complete()
            }
            tryCompare(transition,"progress",1)
            verify(ui.preparingPractice)
            compare(layoutSwitches.count,1)
            compare(ui.scene.ownDeck.length,client.deckEditor.data.main.length)
            compare(item("homeDeckProjection").opacity,1)
            compare(item("practicePreparation").opacity,1)
            // 过渡中载入另一份录像，旧画面不能再盖住新场面。
            verify(testDriver.startFastReplayFixture())
            session.leave()
            verify(transition.departing)
            verify(testDriver.startFastReplayFixture())
            compare(transition.progress,1)
            verify(!timeline.running)
            verify(!transition.entering)
            verify(!ui.preparingPractice)
            session.leave()
            tryCompare(transition,"progress",1)
        }
        function test_confirmResultWhileRoomStillConnected_data(){
            return [
                {tag:"draw",match:false,message:"050201",title:"平局"},
                {tag:"match",match:true,message:"050101",title:"比赛败北"},
                {tag:"end",match:false,message:"",title:"对局结束"}
            ]
        }
        function test_confirmResultWhileRoomStillConnected(data){
            if (data.match && testDriver.practiceDataRoot())
                verify(client.loadData("file:///" + testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const session=client.session,transition=item("homeTransition"),result=item("duelResultDialog")
            try {
                testDriver.startSideLobby();tryCompare(session,"joined",true)
                if(data.match)testDriver.roomPacket(0x12,"0000000000010000000000000000000000000000")
                testDriver.showRoomSeats()
                testDriver.sideTransition(true)
                testDriver.sendFixtureMessage("040005401f0000401f000028000f0028000f00")
                tryVerify(()=>session.inDuel && session.info.started && !transition.entering)
                if(data.message)testDriver.sendFixtureMessage(data.message)
                testDriver.roomPacket(0x16,"")
                tryCompare(result,"opened",true)
                tryCompare(session,"inDuel",false)
                compare(result.title,data.title)
                const score=findChild(result.contentItem,"duelResultScore")
                compare(score.visible,data.match)
                if(data.match) {
                    compare(score.text,"0  :  1")
                    verify(session.finalResultPending && !result.roundOnly)
                }
                const reason=findChild(result.contentItem,"duelResultReason")
                if(data.match && testDriver.practiceDataRoot()) {
                    verify(reason.visible)
                    compare(reason.text,client.victoryReason(1))
                }
                if(!data.message)verify(!reason.visible)
                verify(session.active && result.opened && !transition.returning)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/duel-result-"+data.tag+".png")
                const delta=findChild(result.contentItem,"duelResultDelta")
                verify(!delta.visible)
                if(data.match) {
                    result.matchRating={loading:true}
                    tryCompare(delta,"visible",true)
                    compare(delta.text,"…")
                    const confirm=findChild(result.footer,"confirmDuelResult")
                    verify(confirm.enabled)
                    waitForRendering(result.contentItem)
                    const buttonY=confirm.mapToItem(ui.contentItem,0,0).y
                    for(const [value,text,color] of [[-8.75,"-8.75",Theme.opponent],[12.25,"+12.25",Theme.increased],[0,"0.00",Theme.secondary]]) {
                        result.matchRating={delta:value}
                        compare(delta.text,text)
                        compare(delta.color,color)
                        waitForRendering(result.contentItem)
                        compare(confirm.mapToItem(ui.contentItem,0,0).y,buttonY)
                        if(captureDirectory && value<0)grabImage(ui.contentItem).save(captureDirectory+"/duel-rating-loss.png")
                    }
                    result.matchRating={loading:false}
                    compare(delta.text,"—")
                }
                verify(!item("duelBanner").visible,"确认结算时，底栏不再重复宣告结果")
                if(data.message)verify(!item("duelBanner").blocking,"隐藏的胜负横幅不能延迟换备或整场结算")
                mouseClick(findChild(result.footer,"confirmDuelResult"))
                tryVerify(()=>!session.active && !session.resultPending && transition.returning)
                tryCompare(result,"visible",false)
                tryCompare(transition,"progress",1)
                verify(ui.preparingPractice)
            } finally {
                result.matchRating=Qt.binding(()=>client.mycard.matchRating)
                if(session.active || session.resultPending)session.leave()
                tryCompare(transition,"progress",1)
            }
        }
        function test_interruptEntry_data() {
            return [0.10,0.40,0.70].map(t=>({tag:String(t),position:t}))
        }
        function test_interruptEntry(data) {
            client.enableHome()
            const session=client.session, transition=item("homeTransition")
            tryCompare(transition,"progress",1)
            verify(testDriver.startFastReplayFixture())
            const entry=item("homeEntryTimeline")
            tryVerify(()=>entry.running)
            entry.pause()
            transition.entryProgress=data.position
            try {
                session.leave()
                const back=item("homeReturnTimeline")
                verify(back.running)
                back.pause()
                fuzzyCompare(transition.position,data.position,0.001,"退场从当前画面连续反向")
                compare(back.duration,Math.round(800*data.position))
                verify(!item("homeDeckProjection").enabled,"返程中的缩放投影不能抢点")
                back.complete()
                tryVerify(()=>ui.preparingPractice && !transition.moving)
            } finally {
                if (session.active) session.leave()
                if (entry.running) entry.complete()
                item("homeReturnTimeline").complete()
            }
        }
        function test_returnClickGuard() {
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const projection=item("homeDeckProjection"), editor=item("deckEditorDialog")
            const entry=item("homeEntryTimeline"), back=item("homeReturnTimeline")
            const transition=item("homeTransition")
            try {
                tryVerify(()=>projection.enabled && projection.mainCount>0)
                verify(testDriver.startFastReplayFixture())
                tryVerify(()=>entry.running)
                entry.pause()
                transition.entryProgress=0.40
                client.session.leave()
                verify(back.running)
                back.pause()
                transition.progress=0.90
                waitForRendering(ui.contentItem)
                verify(projection.visible && !projection.enabled)
                const point=projection.mapToItem(ui.contentItem,projection.width/2,projection.height/2)
                for(let i=0;i<3;++i)mouseClick(ui.contentItem,point.x,point.y)
                verify(!editor.visible)
                back.complete()
                tryVerify(()=>projection.enabled && !transition.moving)
                mouseClick(item("deckProjectionPointer"))
                verify(editor.visible && editor.fromProjection)
            } finally {
                if (editor.visible) editor.visible=false
                if (client.session.active) client.session.leave()
                if (entry.running) entry.complete()
                if (back.running) back.complete()
            }
        }
        function test_earlyClockAndChain() {
            client.enableHome()
            const session=client.session,transition=item("homeTransition")
            tryCompare(transition,"progress",1)
            const previous=session.chainMode
            const send=hex=>testDriver.roomPacket(1,hex)
            testDriver.startSideLobby()
            try {
                tryCompare(session,"joined",true)
                testDriver.roomPacket(0x12,"00".repeat(18)+"b400")
                tryVerify(()=>session.info.timeLimit===180)
                verify(session.submitDeckData({main:Array(40).fill(89631139),extra:[],side:[]}))
                testDriver.sideTransition(true)
                send("040005401f0000401f000028000f0028000f00")
                send("2800")
                const entry=item("homeEntryTimeline")
                tryVerify(()=>entry.running)
                entry.pause()
                transition.entryProgress=0.35
                verify(item("entryGuard").visible)
                verify(!item("duelInteraction").showSignal)
                session.chainMode=3
                mousePress(ui.contentItem,40,40,Qt.RightButton)
                send("290400")
                send("5a0001a3a95705")
                testDriver.roomPacket(0x18,"00000500")
                send("10000101"+"00".repeat(10)+"a3a957050002000000000000")
                tryVerify(()=>!transition.moving && session.request.serial!==undefined)
                tryVerify(()=>!item("entryGuard").visible && item("chainDecline").enabled)
                compare(item("duelInteraction").opacity,1)
                const serial=session.request.serial
                mouseRelease(ui.contentItem,40,40,Qt.RightButton)
                compare(session.request.serial,serial)
                mouseClick(item("chainDecline"))
                tryVerify(()=>session.request.serial===undefined)
            } finally {
                session.chainMode=previous
                session.leave()
                tryCompare(transition,"progress",1)
            }
        }
        function test_returnFromDuel(){
            client.enableHome()
            const transition=item("homeTransition")
            testDriver.startLiveFixture()
            tryVerify(()=>client.session.inDuel && client.scene.ownGrave.length===6)
            tryVerify(()=>!transition.entering)
            verify(!ui.preparingPractice)
            testDriver.sendFixtureMessage("050001")
            const result=item("duelResultDialog")
            tryCompare(result,"opened",true)
            compare(transition.progress,1)
            testDriver.disconnectFixture()
            tryCompare(client.session,"active",false)
            verify(result.opened && result.modal && client.session.resultPending)
            compare(result.title,"我方胜利")
            mouseClick(ui.contentItem,10,10)
            wait(900)
            verify(result.opened && !ui.preparingPractice && !transition.returning)
            compare(ui.scene.ownGrave.length,6)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/duel-result-disconnected.png")
            layoutSwitches.clear()
            mouseClick(findChild(result.footer,"confirmDuelResult"))
            tryCompare(result,"visible",false)
            verify(!client.session.resultPending)
            verify(transition.departing)
            compare(ui.scene.ownGrave.length,6)
            const timeline=item("homeReturnTimeline")
            timeline.pause()
            transition.progress=0.44
            verify(transition.departing && transition.camera>0 && transition.camera<1)
            verify(item("centerOverlay").opacity<1)
            timeline.resume()
            tryCompare(transition,"progress",1)
            verify(ui.preparingPractice)
            compare(layoutSwitches.count,1)
            compare((ui.scene.ownGrave || []).length,0)
        }
        SignalSpy { id: packets; target: client.session; signalName: "packetSent" }
        SignalSpy { id: networkInputs; target: client.session; signalName: "playerInput" }
        function test_autoRps(){
            client.enableHome()
            const session=client.session,panel=item("openingDuel")
            const commands=()=>packets.signalArguments.map(args=>args[0])
            testDriver.startSideLobby()
            try {
                tryCompare(session,"inLobby",true)
                testDriver.sideTransition(true)
                tryCompare(session,"inDuel",true)
                packets.clear()
                networkInputs.clear()
                client.autoRps=true
                testDriver.roomPacket(3,"")
                tryCompare(packets,"count",1)
                verify(panel.submitted>=1 && panel.submitted<=3 && !panel.picking)
                const hand="0"+panel.submitted
                testDriver.roomPacket(5,hand+hand)
                tryVerify(()=>panel.tie)
                compare(commands(),[3])
                testDriver.roomPacket(3,"")
                tryCompare(packets,"count",2)
                verify(panel.submitted>=1 && panel.submitted<=3)
                testDriver.roomPacket(5,"0103")
                testDriver.roomPacket(4,"")
                tryCompare(panel,"ordering",true)
                compare(commands(),[3,3])
                compare(networkInputs.count,0)
                verify(!session.answerAutomaticRps(session.request.serial, 1))
                mouseClick(findChild(panel,"openingOrder-1"))
                compare(commands(),[3,3,4])
                compare(networkInputs.count,1)
                testDriver.roomPacket(1,"040005401f0000401f000028000f0028000f00")
                testDriver.roomPacket(1,"8400")
                tryCompare(packets,"count",4)
                verify(panel.effectPending && panel.submitted>=1 && panel.submitted<=3)
                testDriver.roomPacket(1,"8505")
                tryVerify(()=>panel.tie)
                compare(commands(),[3,3,4,1])
                testDriver.roomPacket(1,"8400")
                tryCompare(packets,"count",5)
                compare(commands(),[3,3,4,1,1])
                compare(networkInputs.count,1)
                verify(panel.effectPending && !panel.picking)
                client.autoRps=false
                testDriver.roomPacket(1,"8505")
                testDriver.roomPacket(1,"8400")
                tryCompare(panel,"picking",true)
                compare(packets.count,5)
                mouseClick(findChild(panel,"openingChoice-2"))
                compare(panel.submitted,3)
                compare(packets.count,6)
                compare(networkInputs.count,2)
            } finally {
                client.autoRps=false
                session.leave()
                tryCompare(item("homeTransition"),"progress",1)
            }
        }
        function test_roomUsesHomeDeck(){
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const session=client.session,box=item("practiceChangeDeck"),picker=item("practiceDeckPicker")
            const dialog=item("connectionDialog"),bar=item("roomLobbyControls"),ready=item("roomReady")
            const role=item("roomRole"),leave=item("roomLeave"),start=item("roomStart")
            const chat=item("chatPanel"),input=item("chatInput")
            const commands=()=>packets.signalArguments.map(args=>args[0])
            const originalSize=[ui.width,ui.height]
            try {
                tryVerify(()=>item("homeConnect").enabled && item("homeConnect").visible)
                mouseClick(item("homeConnect"));tryCompare(dialog,"opened",true)
                testDriver.startSideLobby();tryCompare(session,"inLobby",true)
                testDriver.showRoomSeats();tryCompare(session,"host",true)
                tryCompare(dialog,"visible",false)
                verify(client.homeMode && ui.preparingPractice && bar.visible)
                verify(!item("practicePreparation").enabled && !item("homeReplay").enabled)
                tryCompare(item("practicePreparation"),"visible",false)
                verify(box.enabled,"房间镜头接管后可开盒")
                verify(item("homeEdit").enabled && item("homeSettings").enabled)
                verify(!item("homeExit").visible)
                mouseClick(item("homeSearch"));tryCompare(item("homeCardSearch"),"opened",true)
                item("homeCardSearch").close();tryCompare(item("homeCardSearch"),"visible",false)
                tryCompare(bar,"opacity",1)
                verify(chat.visible && input.enabled)
                testDriver.roomPacket(0x19,"0100604f7d590000")
                tryVerify(()=>session.chatEntries.some(e=>e.text==="你好" && e.side==="opponent"))
                input.text="我换一下卡组。"
                mouseClick(item("sendChatButton"))
                compare(input.text,"")
                compare(commands().pop(),0x16)
                testDriver.roomPacket(0x19,"000011626263004e0b4e6153c47e02300000")
                tryCompare(item("chatMessages"),"count",2)
                for(const width of [2560,1100]){
                    ui.width=width;ui.height=width===1100?760:1377
                    waitForRendering(ui.contentItem);wait(100)
                    verify(box.mapToItem(bar,box.width,box.height).x<0)
                    const projection=item("homeDeckProjection")
                    verify(projection.mapToItem(bar,projection.width,0).x<0)
                    const profile=item("playerFrame-0"), corner=projection.mapToItem(profile,0,0)
                    verify(corner.x>=profile.width || corner.y>=profile.height)
                    verify(input.mapToItem(bar,input.width,input.height).y<=bar.height)
                    verify(leave.mapToItem(ui.contentItem,leave.width,leave.height).x<ui.width)
                    if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/room-home-"+width+".png")
                }
                packets.clear()
                input.text="换好就开"
                const chatY=chat.mapToItem(ui.contentItem,0,0).y
                mouseClick(box);tryCompare(picker,"opened",true)
                verify(bar.visible && bar.enabled && !ready.enabled && !start.enabled)
                verify(chat.visible && input.enabled && leave.enabled)
                compare(chat.mapToItem(ui.contentItem,0,0).y,chatY)
                verify(box.mapToItem(bar,box.width,box.height).x<0)
                verify(item("deckBoxPickerClose").mapToItem(bar,item("deckBoxPickerClose").width,0).x<0)
                mouseClick(item("chatEmoteButton"))
                const emotes=item("chatEmotePicker")
                tryCompare(emotes,"opened",true)
                mouseClick(findChild(emotes.contentItem,"chatEmote-laugh"))
                tryCompare(emotes,"visible",false)
                compare(commands(),[0x16])
                packets.clear()
                compare(input.text,"换好就开")
                input.clear()
                const choice=findChild(picker.contentItem,"practiceDeckChoice-0")
                verify(!!choice)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/room-box.png")
                mouseClick(choice);tryCompare(picker,"visible",false)
                compare(box.deckName,picker.files[0].name)
                verify(box.isCurrent(picker.files[0].file))
                compare(commands(),[])
                verify(start.visible && !start.enabled)
                const startX=start.mapToItem(bar,0,0).x
                mouseClick(start);compare(commands(),[])
                const before=ready.mapToItem(bar,ready.width/2,ready.height/2)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/room-before.png")
                mouseClick(ready)
                compare(commands(),[2,0x22])
                compare(session.submittedDeck,client.deckEditor.data)
                verify(session.readyPending && !ready.enabled && !box.enabled && !item("homeEdit").enabled)
                testDriver.roomPacket(0x21,"09");tryCompare(session,"ready",true)
                tryVerify(()=>start.visible && start.enabled && ready.enabled)
                fuzzyCompare(start.mapToItem(bar,0,0).x,startX,1)
                compare(ready.text,"取消准备")
                verify(!box.enabled && !item("homeDeckProjection").enabled)
                waitForRendering(ui.contentItem)
                verify(start.mapToItem(bar,0,0).x>=ready.mapToItem(bar,ready.width,0).x)
                verify(leave.mapToItem(bar,leave.width,0).x<=bar.width)
                for (const target of [start,leave]) {
                    const point=target.mapFromItem(bar,before.x,before.y)
                    verify(!target.contains(point),"准备中心不能变为开始或离开")
                }
                if(captureDirectory){wait(140);grabImage(ui.contentItem).save(captureDirectory+"/room-ready.png")}
                testDriver.roomPacket(0x21,"1b");tryCompare(start,"enabled",false)
                verify(start.visible)
                fuzzyCompare(start.mapToItem(bar,0,0).x,startX,1)
                waitForRendering(ui.contentItem)
                fuzzyCompare(ready.mapToItem(bar,ready.width/2,ready.height/2).x,before.x,1)
                mouseClick(ready);verify(!box.enabled)
                testDriver.roomPacket(0x21,"0a");tryCompare(box,"enabled",true)
                verify(client.deckEditor.remove(0,0))
                mouseClick(ready)
                compare(commands(),[2,0x22,0x23,2,0x22])
                compare(session.submittedDeck,client.deckEditor.data)
                compare(client.scene.ownDeck.length,client.deckEditor.data.main.length)
                testDriver.roomPacket(0x02,"0200000001000000")
                tryVerify(()=>box.enabled && item("roomError").visible && ready.enabled)
                verify(client.deckEditor.undo())
                mouseClick(role);compare(commands().pop(),0x21)
                testDriver.roomPacket(0x21,"08");testDriver.roomPacket(0x13,"17")
                tryVerify(()=>session.observer && !ready.visible && role.enabled)
                compare(session.info.watchers,1)
                compare(role.text,"成为决斗者")
                verify(!item("roomError").visible)
                if(captureDirectory){wait(140);grabImage(ui.contentItem).save(captureDirectory+"/room-observer.png")}
                mouseClick(role);compare(commands().pop(),0x20)
                testDriver.showRoomSeats();tryCompare(session,"observer",false)
                input.text="离开前的草稿"
                mouseClick(leave);tryCompare(session,"active",false)
                compare(input.text,"")
                verify(!bar.enabled,"退房首帧就不能继续操作房间")
                tryVerify(()=>!bar.visible && item("practicePreparation").visible && item("observatoryCase").enabled)
                verify(!chat.visible)
                compare(item("homeTransition").progress,1)
            } finally {
                if(session.active)session.leave()
                picker.close();dialog.close()
                ui.width=originalSize[0];ui.height=originalSize[1]
            }
        }
        function test_observerHostStartsWhenBothReady(){
            client.enableHome()
            const session=client.session,start=item("roomStart")
            try {
                testDriver.startSideLobby()
                tryCompare(session,"inLobby",true)
                testDriver.showRoomSeats()
                tryCompare(session,"host",true)
                mouseClick(item("roomRole"))
                testDriver.roomPacket(0x21,"08")
                tryVerify(()=>!session.players[0].name)
                testDriver.roomPacket(0x13,"17")
                tryVerify(()=>session.host && session.observer)
                verify(start.visible && !start.enabled && !item("roomReady").visible)
                testDriver.showRoomSeats()
                testDriver.roomPacket(0x13,"17")
                tryVerify(()=>session.host && session.observer && !!session.players[0].name)
                testDriver.roomPacket(0x21,"09")
                tryVerify(()=>start.visible && start.enabled)
                packets.clear()
                mouseClick(start)
                compare(packets.signalArguments.map(args=>args[0]),[0x25])
                testDriver.roomPacket(0x13,"07")
                tryVerify(()=>!session.host && !start.visible)
            } finally { session.leave() }
        }
        function test_observerPublicCardsAdvance(){
            client.enableHome()
            const session=client.session,ctl=item("duelInteraction")
            try {
                testDriver.startSideLobby()
                tryCompare(session,"inLobby",true)
                testDriver.roomPacket(0x13,"07")
                tryCompare(session,"observer",true)
                testDriver.sideTransition(true)
                testDriver.sendFixtureMessage("041005401f0000401f000028000f0028000f00")
                tryVerify(()=>session.inDuel && session.info.started && !item("homeTransition").entering)
                packets.clear()
                testDriver.sendFixtureMessage("1f000001af23de00000000")
                testDriver.sendFixtureMessage("2800")
                tryVerify(()=>ctl.gallery.visible && ctl.revealRequest)
                verify(!findChild(ctl.gallery,"trayPrimary").visible)
                compare(ctl.gallery.entries[0].code,14558127)
                tryVerify(()=>!ctl.gallery.visible && session.info.turn===1,3000)
                compare(packets.count,0)
            } finally { session.leave() }
        }
        function test_spectatorTimeline(){
            client.enableHome()
            const session=client.session,bar=item("spectatorBar"),seek=item("watchSeek")
            try {
                testDriver.startSideLobby()
                tryCompare(session,"joined",true)
                testDriver.showRoomSeats()
                testDriver.roomPacket(0x13,"07")
                tryCompare(session,"observer",true)
                testDriver.sideTransition(true)
                testDriver.sendFixtureMessage("041005401f0000401f000028000f0028000f00")
                tryVerify(()=>session.inDuel && session.info.started && !item("homeTransition").entering)
                tryCompare(bar,"visible",true)
                verify(session.watchLive)
                wait(200)
                testDriver.sendFixtureMessage("2800")
                tryVerify(()=>session.info.turn===1)
                mouseMove(bar,bar.width/2,20)
                tryCompare(bar,"ready",true)
                compare(session.watchLength,1)
                compare(session.watchPosition,1)
                mouseClick(item("watchPlay"))
                verify(!session.watchPlaying && !session.watchLive)
                compare(item("chatInput").placeholderText,"发送到直播间")
                mouseClick(item("watchPrevious"))
                compare(session.watchPosition,0)
                compare(session.info.turn,0)
                mouseClick(item("watchNext"))
                compare(session.watchPosition,1)
                compare(session.info.turn,1)
                verify(!session.watchPlaying)
                mousePress(seek,seek.width-15,15)
                mouseMove(seek,10,15)
                mouseRelease(seek,10,15)
                compare(session.watchPosition,0)
                compare(session.info.turn,0)
                mouseClick(item("watchPlay"))
                verify(session.watchPlaying)
                tryVerify(()=>session.info.turn===1)
                tryVerify(()=>session.watchLive)
                mouseClick(item("watchPrevious"))
                compare(session.watchPosition,0)
                mouseClick(item("watchReturn"))
                verify(session.watchLive)
                compare(item("chatInput").placeholderText,"输入消息")
                mouseClick(seek,15,15)
                verify(!session.watchLive)
                mouseClick(seek,seek.width-10,15)
                verify(session.watchLive)
                mouseMove(bar,20,-80)
                wait(1900)
                verify(bar.visible && item("watchPlay").visible && item("watchPrevious").visible)
                const exit=item("exitSpectator")
                verify(exit.visible && exit.mapToItem(bar,0,0).x>item("watchReturn").mapToItem(bar,0,0).x)
                verify(exit.mapToItem(bar,0,0).y>=0 && exit.mapToItem(bar,0,exit.height).y<=bar.height)
                mouseClick(exit)
                tryCompare(session,"active",false)
            } finally {
                session.leave()
                tryCompare(bar,"visible",false)
                tryCompare(item("homeTransition"),"progress",1)
            }
        }
        function test_spectatorGameTabs(){
            client.enableHome()
            const session=client.session,bar=item("spectatorBar"),seek=item("watchSeek")
            try {
                testDriver.startSideLobby(true)
                tryCompare(session,"joined",true)
                testDriver.roomPacket(0x13,"07")
                tryCompare(session,"observer",true)
                testDriver.sideTransition(true)
                testDriver.sendFixtureMessage("041005401f0000401f000028000f0028000f00")
                testDriver.sendFixtureMessage("2800")
                tryVerify(()=>bar.ready && session.info.turn===1 && !item("homeTransition").moving)
                testDriver.sendFixtureMessage("050001")
                testDriver.roomPacket(8,"")
                tryCompare(session,"inDuel",false)
                const result=item("duelResultDialog")
                tryCompare(result,"opened",true)
                mouseClick(findChild(result.footer,"confirmDuelResult"))
                tryCompare(result,"visible",false)
                verify(item("watchGameTab1").visible && !item("watchGameTab1").latest)
                testDriver.sendFixtureMessage("041105401f0000401f000028000f0028000f00")
                testDriver.sendFixtureMessage("2800")
                tryVerify(()=>bar.ready && session.watchLiveGame===2 && session.info.turn===1)
                const first=item("watchGameTab1"),second=item("watchGameTab2")
                verify(second.current && second.latest && !findChild(bar,"watchGameTab3"))
                mouseClick(first)
                verify(first.current && !first.latest && !second.current && second.latest)
                mouseClick(seek,seek.width-10,15)
                compare(session.watchGame,1)
                compare(session.watchPosition,session.watchLength)
                verify(!session.watchLive && !session.watchPlaying)
                mouseClick(item("watchReturn"))
                verify(session.watchLive && second.current && second.latest)
                compare(session.info.gameNumber,2)
            } finally {
                session.leave()
                tryCompare(bar,"visible",false)
                tryCompare(item("homeTransition"),"progress",1)
            }
        }
        function test_roomObserverEntersWithBoxOpen(){
            client.enableHome()
            const session=client.session,picker=item("practiceDeckPicker")
            try {
                testDriver.startSideLobby();tryCompare(session,"inLobby",true)
                testDriver.showRoomSeats();tryCompare(session,"host",true)
                testDriver.roomPacket(0x13,"07")
                tryVerify(()=>session.observer && !item("roomRole").enabled)
                compare(item("roomRole").text,"座位已满")
                verify(!item("roomReady").visible && !item("roomStart").visible)
                const chat=item("chatPanel"),input=item("chatInput")
                input.text="观战草稿"
                testDriver.roomPacket(0x19,"0100604f7d590000")
                tryCompare(item("chatMessages"),"count",1)
                mouseClick(item("practiceChangeDeck"));tryCompare(picker,"opened",true)
                testDriver.sideTransition(true)
                tryCompare(session,"inDuel",true)
                verify(chat.visible)
                tryCompare(picker,"visible",false)
                tryVerify(()=>!ui.preparingPractice && !item("roomLobbyControls").visible)
                tryCompare(item("homeTransition"),"entryProgress",1)
                tryVerify(()=>chat.visible && input.enabled)
                compare(item("chatPanel"),chat)
                compare(input.text,"观战草稿")
                compare(item("chatMessages").count,1)
                input.clear()
            } finally {
                session.leave()
                picker.close()
                tryCompare(item("homeTransition"),"progress",1)
            }
        }
        function test_returnFromLobby(){
            client.enableHome()
            testDriver.startSideLobby()
            tryCompare(client.session,"joined",true)
            client.session.leave()
            compare(item("homeTransition").progress,1)
            verify(ui.preparingPractice)
        }
        function test_centralLightPreview(){
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome();ui.width=1440;ui.height=940
            mouseClick(item("practiceRandomStart"));tryVerify(()=>client.session.practiceMode && !client.engine.busy && client.session.info.phase===4,15000)
            const animation=item("duelAnimations");tryCompare(animation,"presentationBusy",false)
            for(const style of ["summon","activate"]){
                animation.play({kind:"showCard",style:style,card:{code:89631139,known:true}})
                const show=animation.flights[0];findChild(show,"showCardTimeline").pause();show.progress=0.32
                waitForRendering(ui.contentItem);wait(120)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/central-"+style+".png")
                animation.clear()
            }
            client.engine.stopPractice()
        }
        function test_editorPreparesCurrentDeckAtHome(){
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const editor=item("deckEditorDialog")
            const groups=client.deckEditor.sections
            const count=groups.reduce((n,group)=>n+group.cards.length,0)
            verify(count>4)
            tryCompare(editor,"warmSlots",count)
            verify(!editor.visible)
            const first=item("editorCard-0-0")
            const twinkle=()=>findChild(ui.appearance,"homeTwinkle-0")
            const star=twinkle()
            verify(!!star)
            mouseClick(item("homeEdit"))
            try {
                verify(editor.opened)
                verify(!editor.fromProjection && editor.enabled)
                compare(editor.reveal,1)
                compare(twinkle(),star)
                verify(!star.visible)
                compare(item("editorCard-0-0"),first)
                for(let i=0;i<groups.length;++i){
                    const cards=groups[i].cards
                    if(cards.length)compare(item("editorCard-"+i+"-"+(cards.length-1)).modelData.code,cards[cards.length-1].code)
                }
            } finally { editor.close() }
            compare(twinkle(),star)
            verify(star.visible)
        }
        function test_watchListVisibleRooms(){
            client.enableHome()
            const list=item("ladderWatchList"), original=list.feed
            const matches=findChild(list.contentItem,"watchMatches"), search=findChild(list.contentItem,"watchSearch")
            const games=Array.from({length:20},(_,i)=>({id:"r"+i,priority:i===16?1:0,
                sides:[{name:"玩家"+i,rank:160+i,score:1400-i},{name:"对手"+i,rank:1001+i,score:1100+i}]}))
            games[0].sides[1]={name:"对手0",score:1000}
            let requested=[]
            try {
                list.feed={games:games,roomStatus:"",refreshRooms:()=>{},setVisibleRooms:ids=>{requested=ids.slice()}}
                mouseClick(item("allGames"))
                tryCompare(list,"opened",true)
                verify(requested.includes("r5") && !requested.includes("r19"))
                const first=matches.itemAtIndex(0)
                const unranked=findChild(first,"watchListScore-0-1")
                verify(unranked.visible)
                compare(unranked.text,"1000")
                compare(findChild(first,"watchListRank-0-1").text,"")
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/watch-unranked.png")
                const sixth=matches.itemAtIndex(5)
                for (const i of [0,1]) {
                    const rank=findChild(sixth,"watchListRank-5-"+i)
                    const name=findChild(sixth,"watchListName-5-"+i)
                    const score=findChild(sixth,"watchListScore-5-"+i)
                    compare(rank.text,i?"#1006":"#165")
                    compare(score.text,i?"1105":"1395")
                    verify(rank.visible && score.visible && rank.color!==score.color)
                    verify(i?rank.x>=name.x+name.width:rank.x+rank.width<=name.x)
                    verify(score.parent.y>=name.y+name.height)
                }
                matches.positionViewAtEnd()
                tryVerify(()=>requested.includes("r19") && !requested.includes("r0"))
                search.text="玩家11"
                tryCompare(matches,"count",1)
                compare(requested,["r11"])
                search.text="对手18"
                compare(requested,["r18"])
                search.clear()
                list.rankedOnly=true
                compare(requested,["r16"])
                list.close()
                tryCompare(list,"visible",false)
                compare(requested,[])
            } finally {
                list.close()
                list.feed=original
            }
        }
        function test_rankReadOnlyGrid(){
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const ladder=item("homeLadder"), original=ladder.feed, ranking=item("rankingDialog")
            const rankItem=name=>findChild(ranking.contentItem,name)
            const reference=item("cardReferenceDialog"), home=client.deckEditor
            const players=[40,60].map((count,i)=>({
                player:"玩家"+i, rank:i+1, score:1690-i, deck:"白龙", art:[89631139],
                main:Array(count-15).fill(89631139).concat(Array(10).fill(55144522),Array(5).fill(44095762)),
                extra:Array.from({length:15},(_,n)=>[23995346,44508094,24696097][n%3]),
                side:Array.from({length:15},(_,n)=>[14558127,55144522,44095762][n%3])
            }))
            const before=JSON.stringify(players)
            verify(home.remove(0,0))
            const draft=JSON.stringify(home.data)
            try{
                ladder.feed={players:players,games:[],rankStatus:"",roomStatus:"",setActive:()=>{},setRankingVisible:()=>{}}
                mouseClick(item("homeRanking"));tryCompare(ranking,"opened",true)
                compare(rankItem("rankTitle").text,"MyCard 天梯排行")
                const grid=rankItem("rankGrid")
                verify(grid.readOnly && !grid.editor && !grid.dragLayer)
                verify(!rankItem("editorZone-0") && !rankItem("editorCardMouse-0-0"))
                for(let size of [[2560,1370],[1100,760]]){
                    ui.width=size[0];ui.height=size[1];waitForRendering(ui.contentItem)
                    const button=rankItem("rankViewDeck"), banner=rankItem("rankBanner")
                    compare(button.height,40)
                    fuzzyCompare(button.y+button.height/2,banner.y+banner.height/2,0.5)
                    for(let i=0;i<2;i++){
                        const row=rankItem("rankEntry"+i), strip=rankItem("rankArt"+i)
                        mouseMove(row,row.width/2,row.height/2)
                        tryCompare(strip,"highlighted",true)
                        verify(strip.mapToItem(row,strip.width,0).x>=row.width-0.5)
                        mouseClick(row);waitForRendering(ui.contentItem)
                        compare(ranking.selected.rank,i+1)
                        verify(strip.parent.clip)
                        for(let y of [0,strip.height/2,strip.height]){
                            const edge=strip.mapToItem(row,strip.width,y).x
                            fuzzyCompare(edge,row.width-12*y/strip.height,0.5)
                        }
                        const picture=strip.children[0]
                        fuzzyCompare(picture.mapToItem(row,0,0).x,picture.mapToItem(row,0,picture.height).x,0.5)
                        const stops=strip.children[1].gradient.stops
                        compare(stops[stops.length-1].position,1)
                        verify(Qt.colorEqual(stops[stops.length-1].color,row.paper))
                        verify(stops[stops.length-2].color.a<0.6)
                        const count=players[i].main.length
                        compare(rankItem("rankZoneCount0").text,String(count))
                        for(let t=0;t<3;t++)
                            compare(rankItem("rankZoneCount0-type-"+t).text,String([count-15,10,5][t]))
                        const main=rankItem("rankZone-0")
                        compare(main.rows,4);compare(main.columns,count/4)
                        compare(main.step<grid.tileWidth,count===60)
                        for(let zone of [1,2]){
                            const cards=rankItem("rankZone-"+zone)
                            compare(rankItem("rankZoneCount"+zone).text,"15")
                            compare(cards.rows,1);compare(cards.columns,15)
                            verify(cards.step<grid.tileWidth)
                            const last=grid.cardAt(zone,14)
                            compare(last.y,0);compare(last.x+last.width,cards.width)
                            const type=rankItem("rankZoneCount0-type-2")
                            verify(type.mapToItem(grid,0,type.height).y<cards.mapToItem(grid,0,0).y)
                            for(let n of [7,14]){
                                const hit=rankItem("rankCard-"+zone+"-"+n)
                                const x=cards.step/2, y=hit.height/2
                                mouseMove(hit,x,y);tryCompare(hit,"containsMouse",true)
                                if(n===7)verify(grid.cardAt(zone,n).z>grid.cardAt(zone,n+1).z)
                                mouseClick(hit,x,y)
                                tryCompare(reference,"opened",true)
                                compare(reference.targetCode,(zone===1?players[i].extra:players[i].side)[n])
                                reference.close();tryCompare(reference,"visible",false)
                            }
                        }
                    }
                }
                const target=rankItem("rankCard-0-0")
                mouseClick(target,5,5,Qt.RightButton)
                mouseClick(target,5,5,Qt.MiddleButton)
                mouseDrag(target,5,5,0,grid.tileHeight+grid.rowGap)
                verify(!reference.visible && ranking.opened)
                compare(JSON.stringify(players),before)
                compare(JSON.stringify(home.data),draft);verify(home.dirty)
                compare(grid.cardAt(0,0).modelData.code,89631139)
            }finally{
                ladder.closeRanking();tryCompare(ranking,"visible",false)
                ladder.feed=original
                home.undo()
                ui.width=1440;ui.height=940
            }
        }
        function test_rankDeckCopyAndWatchList(){
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const ladder=item("homeLadder"), editor=item("deckEditorDialog")
            const original=ladder.feed, list=item("ladderWatchList")
            const players=Array.from({length:100},(_,i)=>({player:"对战玩家"+i,rank:i+1,score:1650-i,art:[89631139],
                main:[89631139,89631139],extra:[23995346],side:[14558127],
                filename:"白龙 - 玩家"+i,deck:"白龙",link:"https://deck.ourygo.top/?ygotype=deck&v=0&main=89631139*2&extra=23995346&side=14558127"}))
            const games=Array.from({length:6},(_,i)=>({id:"r"+i,priority:i,sides:[
                {name:"北极星"+i,score:1650-i,rank:125+i,wr:i===0?0:67.4},{name:"银河"+i}
            ]}))
            games[0].sides[1].score=1000
            players[1].player="银河旅人和他的星际旅伴"
            players[1].deck="60魔女术耀圣混沌伟贤刻魔奥义光道FTK"
            players[1].art=[46986414]
            players[99].art=[]
            players[99].main=[]
            players[99].link=""
            let requested=false, retries=0
            const fixture={players:players,games:games,rankStatus:"",roomStatus:"",setActive:()=>{},retry:()=>++retries,
                setRankingVisible:value=>requested=value,
                refreshRooms:()=>{},setVisibleRooms:()=>{}}
            testDriver.useTemporaryReplayLibrary(true)
            try{
                ladder.feed=fixture
                list.feed=fixture
                for(let size of [[1100,760],[1440,940],[2560,1440],[2560,1370]]){
                    ui.width=size[0];ui.height=size[1];waitForRendering(ui.contentItem)
                    const panel=item("watchPanel"),rank=item("homeRanking"),projection=item("homeDeckProjection")
                    const actions=item("practicePreparation"),logo=item("homeLogo"),profile=item("playerFrame-0")
                    fuzzyCompare(logo.mapToItem(ladder,logo.width/2,0).x,ladder.width/2,1)
                    verify(profile.mapToItem(ladder,0,profile.height).y<panel.y)
                    verify(profile.mapToItem(ladder,profile.width,0).x<rank.mapToItem(ladder,0,0).x)
                    verify(rank.mapToItem(ladder,rank.width,0).x<logo.mapToItem(ladder,0,0).x)
                    verify(logo.mapToItem(ladder,logo.width,0).x<item("homeEdit").mapToItem(ladder,0,0).x)
                    verify(panel.x+panel.width<projection.x-76)
                    const board=item("walnutSlate")
                    verify(board.visible)
                    for (const u of [19,445]) {
                        const scale=1/(1+(1/0.941-1)*u/464)
                        const expectedX=(39+u*scale/0.941)*(ladder.width+24)/1920-12
                        for (const v of [17,96,182,268,354,440,526]) {
                            const pt=panel.mapToItem(ladder,u===19?0:panel.width,(v-17)*panel.height/509)
                            fuzzyCompare(pt.x,expectedX,0.1,"板框两侧保持竖直")
                            fuzzyCompare(pt.y,(395+(183+v-395)*scale)*(ladder.height+24)/1080-12,0.1,
                                         "标题及五场点击区与胡桃木框共用消失点")
                        }
                    }
                    const room=item("observatory"),selector=item("observatoryCase")
                    const foot=selector.mapToItem(room,0,selector.height)
                    // 抽屉热区在后排格线右边，最远行程不接触下方开局牌。
                    verify(foot.x>1400*room.sx && foot.y<825*room.sy,"卡组牌不压住后排格线")
                    verify(actions.y>panel.y+panel.height)
                    verify(!ladder.rankingVisible)
                    verify(item("watchScoreHeading").visible)
                    compare(item("watchScoreHeading").text,"D.P")
                    verify(!findChild(panel,"watchUnit2-0"))
                    compare(item("watchScore0-1").text,"1000")
                    compare(item("watchRank0-1").text,"—")
                    compare(item("watchScore2-1").text,"—")
                    verify(item("watchGame4").visible)
                    verify(!findChild(ladder,"watchGame5"))
                    compare(item("watchRank4-0").text,"129")
                    compare(item("watchHash4-0").text,"#")
                    verify(item("watchHash4-0").visible)
                    verify(!findChild(panel,"watchRate0-0"))
                    if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/ladder-"+size.join("x")+".png")
                }
                // 首页最后一场整行可点，访客先进入登录，仍能返回查看全部房间。
                const login=item("mycardDialog")
                let selected=""
                const pick=game=>{selected=game.id}
                ladder.watchRequested.connect(pick)
                try {
                    verify(!client.mycard.loggedIn)
                    mouseClick(item("watchGame4"))
                    compare(selected,"r4")
                    tryCompare(login,"opened",true)
                } finally {
                    ladder.watchRequested.disconnect(pick)
                    login.close()
                }
                tryCompare(login,"visible",false)
                mouseClick(item("allGames"));tryCompare(list,"opened",true)
                const search=findChild(list.contentItem,"watchSearch"), matches=findChild(list.contentItem,"watchMatches")
                compare(matches.count,6);search.text="银河2";compare(matches.count,1)
                list.close();tryCompare(list,"visible",false)
                mouseClick(item("homeRanking"))
                const ranking=item("rankingDialog")
                const rankItem=name=>findChild(ranking.contentItem,name)
                tryCompare(ranking,"opened",true)
                verify(requested)
                const rows=rankItem("rankList"), filter=rankItem("rankSearch")
                compare(rows.count,100)
                verify(rankItem("rankEntry9").visible)
                verify(rankItem("rankArt9").visible && rankItem("rankUnit9").visible)
                compare(rankItem("rankArt9").record.code,89631139)
                compare(rankItem("rankBannerArt").record.code,89631139)
                const art=rankItem("rankArt9"), first=rankItem("rankArt0")
                verify(first.highlighted)
                mouseMove(art,art.width/2,art.height/2)
                tryCompare(art,"highlighted",true)
                compare(art.record.code,89631139)
                verify(!rankItem("rankArt99"))
                for(let size of [[2560,1370],[1100,760]]){
                    ui.width=size[0];ui.height=size[1];waitForRendering(ui.contentItem)
                    const row=rankItem("rankEntry1"), name=rankItem("rankPlayer1"), deck=rankItem("rankDeck1")
                    verify(name.x+name.width<deck.x)
                    for(const label of [name,deck]){
                        verify(!label.truncated && label.contentHeight<=row.height)
                        verify(label.x+label.width<row.width)
                    }
                    if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/rankings-"+size.join("x")+".png")
                }
                mouseClick(rankItem("rankEntry1"))
                compare(ranking.selected.player,players[1].player)
                compare(rankItem("rankBannerArt").record.code,46986414)
                for(let i=0;i<3;i++)compare(rankItem("rankZoneCount"+i).text,i?"1":"2")
                mouseClick(rankItem("rankCard-2-0"))
                const reference=item("cardReferenceDialog")
                tryCompare(reference,"opened",true)
                compare(reference.targetCode,14558127)
                reference.close();tryCompare(reference,"visible",false)
                filter.text="不存在的玩家";compare(rows.count,0)
                verify(!ranking.selected)
                filter.text="光道ftk";compare(rows.count,1)
                filter.text="银河旅人";compare(rows.count,1)
                filter.text="#100";compare(rows.count,1)
                compare(ranking.selected.rank,100)
                verify(!rankItem("rankBannerArt").record)
                verify(rankItem("rankUnavailable").visible && !rankItem("rankViewDeck").enabled)
                mouseClick(rankItem("rankClose"));tryCompare(ranking,"visible",false)
                verify(!requested)
                ladder.feed=Object.assign({},fixture,{players:[],rankStatus:"加载失败，点击重试"})
                mouseClick(item("homeRanking"));tryCompare(ranking,"opened",true)
                compare(filter.text,"")
                verify(!ranking.selected && rankItem("rankStatus").visible)
                ladder.feed=Object.assign({},fixture,{players:[],rankStatus:""})
                compare(rankItem("rankStatus").text,"暂无排行")
                ladder.feed=Object.assign({},fixture,{players:[],rankStatus:"加载失败，点击重试"})
                mouseClick(rankItem("rankStatus"));compare(retries,1)
                ladder.feed=Object.assign({},fixture,{rankStatus:"更新失败，点击重试"})
                compare(rows.count,100)
                verify(rankItem("rankStatus").visible)
                mouseClick(rankItem("rankStatus"));compare(retries,2)
                ladder.feed=fixture
                filter.text="白龙"
                compare(rows.count,99)
                waitForRendering(ui.contentItem)
                rows.positionViewAtEnd()
                tryVerify(()=>!!rankItem("rankEntry98"))
                compare(rankItem("rankEntry98").entry.rank,100)
                verify(!rankItem("rankArt98").record)
                mouseClick(rankItem("rankEntry98"))
                verify(!rankItem("rankBannerArt").record && !rankItem("rankViewDeck").enabled)
                rows.positionViewAtIndex(9,ListView.Beginning)
                waitForRendering(ui.contentItem)
                rows.contentY-=19
                waitForRendering(ui.contentItem)
                const offset=rows.contentY
                verify(offset>0)
                mouseClick(rankItem("rankEntry9"))
                compare(ranking.selected.rank,11)
                const home=client.deckEditor
                verify(home.remove(0,0))
                const before=JSON.stringify(home.data), file=String(home.file)
                compare(rankItem("rankViewDeck").text,"编辑卡组")
                mouseClick(rankItem("rankViewDeck"));tryCompare(editor,"opened",true)
                tryCompare(ranking,"visible",false)
                verify(editor.unsavedRank);compare(editor.editor.data.main.length,2)
                compare(editor.editor.data.extra.length,1);compare(editor.editor.data.side.length,1)
                verify(!editor.editor.dirty);verify(!String(editor.editor.file))
                verify(editor.editor.add(53129443,2))
                mouseClick(item("deckTransferButton"))
                const transfer=item("deckTransferMenu")
                tryCompare(transfer,"opened",true)
                verify(!findChild(transfer.contentItem,"importDeckLink").visible)
                mouseClick(findChild(transfer.contentItem,"copyDeckLink"))
                const links=findChild(transfer.contentItem,"deckExportLinks")
                tryCompare(links,"visible",true)
                const query=item("deckSearchInput")
                for (const [format,link] of [["OURYGO",editor.editor.deckLink()],["YDKe",editor.editor.ydkeLink()]]) {
                    mouseClick(findChild(links,"copy"+format))
                    query.clear()
                    query.paste()
                    compare(query.text,link)
                    query.clear()
                }
                transfer.close()
                tryCompare(transfer,"visible",false)
                mouseClick(item("saveDeckAsButton"))
                const popup=item("deckLibraryDialog")
                tryCompare(popup,"opened",true)
                compare(findChild(popup.contentItem,"newDeckName").text,"白龙 - 玩家10")
                mouseClick(findChild(popup.contentItem,"confirmDeckAction"))
                tryCompare(popup,"visible",false)
                verify(!editor.editor.dirty)
                compare(editor.editor.data.side.length,2)
                verify(client.deckFiles().some(d=>d.name==="白龙 - 玩家10"))
                mouseClick(item("returnToReplayLibrary"))
                tryCompare(editor,"visible",false)
                tryCompare(ranking,"opened",true)
                compare(filter.text,"白龙");compare(ranking.selected.rank,11)
                fuzzyCompare(rows.contentY,offset,1)
                compare(String(home.file),file);compare(JSON.stringify(home.data),before)
                verify(home.dirty);verify(home.undo())
            }finally{
                ladder.closeRanking()
                tryCompare(item("rankingDialog"),"visible",false)
                list.feed=original
                ladder.feed=original
                testDriver.useTemporaryReplayLibrary(false)
                ui.width=1440;ui.height=940
            }
        }
        function test_homeExit(){
            client.enableHome()
            const power=item("homeExit"), hint=item("homeExitHint"), dialog=item("exitDialog")
            tryVerify(()=>power.visible && power.enabled)
            compare(power.text,"退出游戏")
            waitForRendering(ui.contentItem)
            mouseMove(power,power.width/2,power.height/2)
            tryCompare(hint,"visible",true)
            verify(power.lit)
            mouseClick(power)
            tryCompare(dialog,"opened",true)
            verify(ui.visible && dialog.confirmation && !hint.visible)
            compare(dialog.width,320)
            mouseClick(findChild(dialog.contentItem,"exitCancelButton"))
            tryCompare(dialog,"visible",false)
            verify(ui.visible && !ui.exitApproved)

            const deck=client.deckEditor
            verify(deck.add(89631139))
            try {
                const before=JSON.stringify(deck.data)
                mouseClick(power)
                tryCompare(dialog,"opened",true)
                verify(!dialog.confirmation)
                verify(findChild(dialog.contentItem,"exitSaveDeck").visible)
                mouseClick(findChild(dialog.contentItem,"exitCancelButton"))
                tryCompare(dialog,"visible",false)
                compare(JSON.stringify(deck.data),before)
                verify(deck.hasUnsavedDraft && ui.visible)
            } finally {
                dialog.close()
                deck.undo()
            }
        }
        function test_homeShortcutsAndSettings(){
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            tryVerify(()=>item("homeHeader").visible)
            compare(findChild(item("homeHeader"),"homeAppearance"),null)
            compare(findChild(item("homeHeader"),"homeMenu"),null)
            const entries=["homeEdit","homeSearch","homeReplay","homeSettings"].map(item)
            compare(entries.map(button=>button.text),["卡组编辑","卡片查询","录像库","设置"])
            for(const size of [[960,540],[1100,760],[1440,940],[2560,1440],[2560,1377]]){
                ui.width=size[0];ui.height=size[1]
                waitForRendering(ui.contentItem);wait(100)
                const power=item("homeExit"), settings=item("homeSettings"), logo=item("homeLogo")
                verify(power.visible && power.enabled)
                verify(power.mapToItem(settings,0,0).x>settings.width)
                verify(power.mapToItem(ui.contentItem,power.width,0).x<=ui.width)
                verify(logo.mapToItem(entries[0],logo.width,0).x<0)
                for(let i=0;i<entries.length;++i) {
                    verify(entries[i].visible && entries[i].enabled)
                    if(i)verify(entries[i].x>=entries[i-1].x+entries[i-1].width)
                }
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/shortcuts-"+size[0]+".png")
            }
            ui.width=1100;ui.height=760;waitForRendering(ui.contentItem)
            mouseClick(item("homeEdit"))
            const editor=item("deckEditorDialog")
            tryCompare(editor,"opened",true);editor.close();tryCompare(editor,"visible",false)
            mouseClick(item("homeSearch"))
            const lookup=item("homeCardSearch")
            tryCompare(lookup,"opened",true)
            const input=findChild(lookup.contentItem,"homeSearchInput"), results=findChild(lookup.contentItem,"homeSearchResults")
            input.text="89631139"
            tryVerify(()=>findChild(lookup.contentItem,"homeSearchPreview")?.card.code===89631139)
            input.text=client.cardInfo(89631139).name
            verify(results.count>0)
            tryVerify(()=>results.itemAtIndex(0)?.modelData.name===input.text)
            const preview=findChild(lookup.contentItem,"homeSearchPreview")
            tryVerify(()=>preview.card.name===input.text)
            if(captureDirectory){wait(200);grabImage(ui.contentItem).save(captureDirectory+"/home-search.png")}
            input.text="__no_such_card__";compare(results.count,0)
            lookup.close();tryCompare(lookup,"visible",false)
            mouseClick(item("homeReplay"))
            const library=item("replayLibrary")
            tryCompare(library,"opened",true)
            compare(library.title,"录像库")
            verify(!findChild(library.contentItem,"savePendingReplays").visible)
            library.close();tryCompare(library,"visible",false)
            mouseClick(item("homeSettings"))
            const settings=item("appearanceDialog")
            tryCompare(settings,"opened",true)
            compare(settings.title,"设置")
            verify(settings.y>=0 && settings.y+settings.height<=settings.parent.height)
            for(const i of [1,2,3,0]){
                mouseClick(findChild(settings.contentItem,"themeChoice-"+i))
                compare(ui.appearance.variant,i)
            }
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/appearance.png")
            const theme=findChild(settings.contentItem,"themeChoice-3")
            const reset=findChild(settings.contentItem,"appearanceReset")
            const memory=findChild(settings.contentItem,"handMemory")
            const assistance=findChild(settings.contentItem,"assistanceTitle")
            const counts=findChild(settings.contentItem,"showPileCounts")
            const knownArt=findChild(settings.contentItem,"showKnownArt")
            const impermanence=findChild(settings.contentItem,"showImpermanenceColumns")
            verify(!impermanence.visible)
            const assistReset=findChild(settings.contentItem,"assistanceReset")
            const pause=findChild(settings.contentItem,"pauseOnEmptySummon")
            verify(!pause.visible)
            verify(!assistance.visible && !memory.visible && !counts.visible && !knownArt.visible)
            const tabs=[0,4,3,1,2].map(i=>findChild(settings.contentItem,"settingsTab-"+i))
            compare(tabs.map(tab=>tab.text),["外观","辅助功能","卡片显示","数据与资源","关于"])
            for(let i=1;i<tabs.length;++i) {
                compare(tabs[i].x,tabs[0].x)
                verify(tabs[i-1].y+tabs[i-1].height<=tabs[i].y)
            }
            verify(tabs[0].mapToItem(theme, tabs[0].width, 0).x <= 0)
            verify(tabs[4].mapToItem(reset, 0, tabs[4].height).y < 0)
            mouseClick(tabs[1])
            waitForRendering(ui.contentItem)
            verify(assistReset.visible && !reset.visible && !findChild(settings.contentItem,"cardName-local").visible)
            compare(assistance.text,"辅助功能")
            compare(counts.text,"始终显示牌堆张数")
            const tabKey=findChild(counts,"pileCountTabKey")
            verify(tabKey.visible && tabKey.text==="Tab")
            verify(assistance.visible && counts.y>=assistance.y+assistance.height)
            verify(counts.visible && counts.checked && knownArt.visible && knownArt.checked && !assistReset.enabled)
            verify(impermanence.visible && impermanence.checked && ui.appearance.showImpermanenceColumns)
            verify(impermanence.y>=knownArt.y+knownArt.height)
            verify(pause.y>=impermanence.y+impermanence.height)
            mouseClick(impermanence)
            verify(!ui.appearance.showImpermanenceColumns && assistReset.enabled)
            mouseClick(assistReset)
            verify(impermanence.checked && ui.appearance.showImpermanenceColumns && !assistReset.enabled)
            verify(counts.y+counts.height<=memory.y && memory.y+memory.height<=knownArt.y)
            compare(memory.text,"明牌记录")
            const autoRps=findChild(settings.contentItem,"autoRps")
            verify(autoRps.visible && !autoRps.checked && !client.autoRps)
            mouseClick(autoRps)
            verify(autoRps.checked && client.autoRps && assistReset.enabled)
            if(captureDirectory){wait(150);grabImage(ui.contentItem).save(captureDirectory+"/auto-rps.png")}
            mouseClick(assistReset)
            verify(!autoRps.checked && !client.autoRps && !assistReset.enabled)
            verify(memory.visible && !memory.checked && !client.session.handMemory)
            if(captureDirectory){wait(150);grabImage(ui.contentItem).save(captureDirectory+"/card-assistance.png")}
            verify(pause.visible && !pause.checked && !client.session.pauseOnEmptySummon)
            const mode=client.session.chainMode
            mouseClick(pause)
            verify(pause.checked && client.session.pauseOnEmptySummon && assistReset.enabled)
            compare(client.session.chainMode,mode)
            mouseClick(assistReset)
            verify(!pause.checked && !client.session.pauseOnEmptySummon && !assistReset.enabled)
            mouseClick(pause)
            mouseMove(memory,memory.width/2,memory.height/2)
            tryVerify(()=>memory.ToolTip.visible)
            verify(memory.ToolTip.text.includes("位置为推测"))
            if(captureDirectory){wait(150);grabImage(ui.contentItem).save(captureDirectory+"/hand-memory.png")}
            mouseClick(memory)
            verify(memory.checked && client.session.handMemory && assistReset.enabled)
            mouseClick(memory)
            verify(!memory.checked && !client.session.handMemory)
            mouseClick(memory)
            mouseClick(counts)
            verify(!ui.appearance.showPileCounts && ui.appearance.showKnownArt)
            verify(tabKey.visible && !counts.checked)
            mouseClick(knownArt)
            verify(!ui.appearance.showKnownArt && client.session.handMemory)
            mouseClick(findChild(settings.contentItem,"settingsTab-0"))
            mouseClick(reset)
            verify(!counts.checked && !knownArt.checked && memory.checked && pause.checked)
            mouseClick(tabs[1])
            mouseClick(assistReset)
            verify(counts.checked && knownArt.checked && !pause.checked && !assistReset.enabled)
            verify(!memory.checked && !client.session.handMemory)
            mouseClick(findChild(settings.contentItem,"settingsTab-0"))
            mouseClick(theme)
            verify(theme.checked && !findChild(settings.contentItem,"themeChoice-0").checked)
            verify(reset.enabled)
            if(captureDirectory){wait(180);grabImage(ui.contentItem).save(captureDirectory+"/theme-gold.png")}
            mouseClick(reset)
            compare(ui.appearance.variant,0)
            verify(!reset.enabled)
            const bounds=[settings.x,settings.y,settings.width,settings.height]
            for(const i of [5,6,4,3,1,2,0]) {
                mouseClick(findChild(settings.contentItem,"settingsTab-"+i))
                waitForRendering(ui.contentItem)
                compare(memory.visible,i===4)
                compare(assistReset.visible,i===4)
                compare(findChild(settings.contentItem,"cardName-local").visible,i===3)
                compare(findChild(settings.contentItem,"settingsData").visible,i===1)
                compare(findChild(settings.contentItem,"settingsAbout").visible,i===2)
                compare(findChild(settings.contentItem,"windowSettings").visible,i===5)
                compare(findChild(settings.contentItem,"soundVolume").visible,i===6)
                compare(findChild(settings.contentItem,"settingsTab-"+i).checked,true)
                if(i===2){
                    const version=findChild(settings.contentItem,"runningVersion")
                    verify(version && version.visible)
                    verify(version.text.endsWith("开发版"))
                    try {
                        ui.runningBuild=7
                        verify(version.text.endsWith("Build 7"))
                    } finally { ui.runningBuild=0 }
                }
                compare(bounds,[settings.x,settings.y,settings.width,settings.height])
                if(i===3){
                    const name = key => findChild(settings.contentItem,"cardName-"+key)
                    const art = key => findChild(settings.contentItem,"cardArt-"+key)
                    const cat = findChild(settings.contentItem,"previewName-31425736")
                    const sun = findChild(settings.contentItem,"previewName-11587414")
                    const reading = findChild(settings.contentItem,"previewRuby-11587414")
                    const effect = findChild(settings.contentItem,"previewText-31425736")
                    verify(name("local").checked && art("local").checked)
                    for(const key of ["md_name","nwbbs_n","cnocg_n"]) compare(name(key),null)
                    const titles = ["local","sc_name","jp_name","en_name"].map(name)
                    compare(titles.map(button=>button.text),["YGOPro","简中官方","日文","英文"])
                    for(let j=1;j<titles.length;++j) {
                        compare(titles[j].y,titles[0].y)
                        verify(titles[j].x>titles[j-1].x)
                    }
                    const position=key=>art(key).mapToItem(settings.contentItem,0,0).x
                    verify(position("ygopro")<position("sc") && position("sc")<position("jp") && position("jp")<position("en"))
                    compare(art("local").text,"YGOPro 标清")
                    compare(art("ygopro").text,"YGOPro 高清")
                    verify(!art("local").contentItem.truncated && !art("ygopro").contentItem.truncated)
                    compare(cat.text,"奶油蛋糕杯猫☆味美喵")
                    compare(sun.text,"真正的太阳神")
                    verify(!cat.truncated && !sun.truncated && !reading.visible)
                    const localEffect = effect.text
                    mouseClick(name("jp_name"))
                    const liveDisplay = client.cardDisplay.busy
                    verify(name("jp_name").checked && art("local").checked)
                    for (const source of ["ygopro","sc","jp","en"]) verify(!art(source).enabled)
                    if(liveDisplay) {
                        tryCompare(client.cardDisplay,"busy",false,120000)
                        compare(client.cardDisplay.status,"")
                        compare(cat.text,"カプシー☆ヤミー")
                        compare(sun.text,"真なる太陽神")
                        verify(reading.visible)
                        compare(reading.text,"しんなるたいようしん")
                        verify(effect.text.startsWith("このカード名"))
                        wait(350)
                        if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/settings-jp.png")
                        mouseClick(name("en_name"))
                        compare(cat.text,"Cupsy☆Yummy")
                        compare(sun.text,"The True Sun God")
                        verify(!reading.visible && effect.text.startsWith("If you control"))
                        mouseClick(name("sc_name"))
                        compare(cat.text,"杯糕喵☆黯蜜")
                        compare(sun.text,"真之太阳神")
                        verify(!cat.truncated && !sun.truncated)
                        verify(effect.text.includes("等级2的同步怪兽"))
                        const links = client.cardDetails(11587414).textCards
                        compare(links["拉之翼神龙"],10000010)
                        if(captureDirectory) {
                            wait(350)
                            grabImage(ui.contentItem).save(captureDirectory+"/settings-sc.png")
                        }
                    }
                    mouseClick(name("local"))
                    compare(effect.text,localEffect)
                    // 真联网译名测试也只向本机夹具请求模拟整包。
                    testDriver.preparePictureSettings()
                    const transfer=key=>findChild(settings.contentItem,"cardTransfer-"+key)
                    const stage=key=>client.cardDisplay.picturePack.states[key].phase
                    if(captureDirectory) {
                        wait(200)
                        grabImage(ui.contentItem).save(captureDirectory+"/settings-idle.png")
                    }
                    testDriver.holdPictureTransfer(true)
                    mouseClick(transfer("ygopro"))
                    tryVerify(()=>stage("ygopro")==="downloading")
                    tryVerify(()=>client.cardDisplay.picturePack.states.ygopro.done===4)
                    verify(!art("ygopro").enabled && art("local").checked)
                    verify(transfer("ygopro").text.includes("暂停"))
                    if(captureDirectory) {
                        wait(150)
                        grabImage(ui.contentItem).save(captureDirectory+"/settings-download.png")
                    }
                    for (const [width,height] of [[960,540],[2560,1377],[1100,760]]) {
                        ui.width=width
                        ui.height=height
                        waitForRendering(ui.contentItem)
                        wait(100)
                        for (const source of ["local","ygopro","sc","jp","en"]) {
                            verify(!art(source).contentItem.truncated)
                            verify(!transfer(source).contentItem.truncated)
                        }
                        if(captureDirectory)
                            grabImage(ui.contentItem).save(captureDirectory+"/settings-download-"+width+".png")
                    }
                    settings.close()
                    tryCompare(settings,"visible",false)
                    compare(stage("ygopro"),"downloading")
                    mouseClick(item("homeSettings"))
                    tryCompare(settings,"opened",true)
                    mouseClick(findChild(settings.contentItem,"settingsTab-3"))
                    mouseClick(transfer("ygopro"))
                    tryVerify(()=>stage("ygopro")==="paused")
                    compare(transfer("ygopro").text,"继续下载")
                    if(captureDirectory) {
                        wait(120)
                        grabImage(ui.contentItem).save(captureDirectory+"/settings-paused.png")
                    }
                    testDriver.holdPictureTransfer(false)
                    for (const source of ["ygopro","sc","jp","en"]) {
                        const previous=client.cardDisplay.pictures
                        mouseClick(transfer(source))
                        tryVerify(()=>stage(source)==="ready")
                        verify(art(source).enabled && art(previous).checked)
                        compare(transfer(source).text,"启用")
                        if (source==="ygopro" && captureDirectory) {
                            wait(150)
                            grabImage(ui.contentItem).save(captureDirectory+"/settings-ready.png")
                        }
                        mouseClick(source==="ygopro" ? transfer(source) : art(source))
                        verify(art(source).checked)
                        compare(transfer(source).text,"已启用")
                        verify(!!client.cardDisplay.picture(31425736) && !!client.cardDisplay.picture(11587414))
                        if(source==="ygopro" && captureDirectory) {
                            wait(200)
                            grabImage(ui.contentItem).save(captureDirectory+"/settings-enabled.png")
                        }
                    }
                    compare(transfer("local").text,"启用")
                    mouseClick(transfer("local"))
                    verify(art("local").checked && !client.cardDisplay.picture(31425736))
                    if(captureDirectory)wait(200)
                }
                if(i===1){
                    const toggle=findChild(settings.contentItem,"autoSaveReplays")
                    verify(toggle.visible && !toggle.checked)
                    mouseClick(toggle)
                    verify(toggle.checked && client.autoSaveReplays)
                }
                if(captureDirectory){wait(150);grabImage(ui.contentItem).save(captureDirectory+"/settings-"+i+".png")}
            }
            mouseClick(findChild(settings.contentItem,"settingsTab-1"))
            const toggle=findChild(settings.contentItem,"autoSaveReplays")
            verify(toggle.checked)
            mouseClick(toggle)
            verify(!client.autoSaveReplays)
            settings.close();tryCompare(settings,"visible",false)
            ui.width=1440;ui.height=940
            const sound=item("soundSettings")
            // 暂无玩家入口，直接打开对话框，继续验证试听和关闭行为。
            sound.open()
            tryCompare(sound,"opened",true)
            // 音效是互斥选项，当前值用底线标识，不能显示成实心操作。
            const original=findChild(sound.contentItem,"soundMode-original")
            verify(original.checked && original.background.selected)
            verify(!original.primary && !original.background.filled)
            verify(!findChild(sound.contentItem,"soundMode-voice").checked)
            verify(!findChild(sound.contentItem,"soundMode-voice").enabled)
            mouseClick(findChild(sound.contentItem,"preview-summon"))
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/sound-settings.png")
            mouseClick(findChild(sound.header,"soundDone"))
            tryCompare(sound,"visible",false)
        }
        function test_zzzHomeReplayLibraryPendingSave(){
            client.enableHome()
            testDriver.startSideLobby()
            tryCompare(client.session,"joined",true)
            testDriver.showRoomSeats()
            testDriver.receiveUnsavedReplay()
            tryCompare(client.session,"unsavedReplayCount",1)
            client.session.leave()
            tryVerify(()=>item("homeReplay").enabled && item("homeReplay").visible)
            tryCompare(item("homeExit"),"enabled",true)
            mouseClick(item("homeExit"))
            const warning=item("exitDialog")
            tryCompare(warning,"opened",true)
            verify(!warning.confirmation && findChild(warning.contentItem,"exitSaveReplay").visible)
            mouseClick(findChild(warning.contentItem,"exitCancelButton"))
            tryCompare(warning,"visible",false)
            compare(client.session.unsavedReplayCount,1)
            mouseClick(item("homeReplay"))
            const library=item("replayLibrary"),save=item("saveReplayDialog")
            tryCompare(library,"opened",true)
            const pending=findChild(library.contentItem,"savePendingReplays")
            verify(pending.visible)
            mouseClick(pending)
            tryCompare(save,"opened",true)
            const note=findChild(save.contentItem,"replaySaveName")
            const choices=findChild(save.contentItem,"replaySaveChoices")
            const confirm=findChild(save.contentItem,"confirmReplaySave")
            verify(!choices.visible)
            note.text="决赛第三局"
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/save-single.png")
            mouseClick(findChild(save.contentItem,"cancelReplaySave"));tryCompare(save,"visible",false)
            verify(library.opened)
            compare(client.session.unsavedReplayCount,1)
            library.close();tryCompare(library,"visible",false)

            testDriver.useTemporaryReplayLibrary(true)
            const exit=item("exitDialog")
            try {
                testDriver.startSideLobby()
                tryCompare(client.session,"joined",true)
                testDriver.showRoomSeats()
                testDriver.receiveUnsavedReplay()
                tryCompare(client.session,"unsavedReplayCount",2)
                ui.requestActivate();tryCompare(ui,"active",true)
                exit.open();tryCompare(exit,"opened",true)
                mouseClick(findChild(exit.contentItem,"exitSaveReplay"))
                tryCompare(save,"opened",true)
                tryCompare(note,"activeFocus",true)
                verify(choices.visible)
                compare(save.selectedId,client.session.replays[0].id)
                note.text="第一局"
                mouseClick(choices.itemAtIndex(1))
                compare(save.selectedId,client.session.replays[1].id)
                compare(note.text,"")
                note.text="../bad";mouseClick(confirm)
                verify(!!save.problem && save.opened)
                compare(note.text,"../bad");compare(client.session.unsavedReplayCount,2)
                note.text="第二局"
                testDriver.receiveUnsavedReplay()
                tryCompare(choices,"count",3)
                client.session.leave()
                compare(save.games[2].id,client.session.replays[2].id)
                compare(save.selectedId,client.session.replays[1].id)
                compare(note.text,"第二局")
                mouseClick(choices.itemAtIndex(0));compare(note.text,"第一局")
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/save-multiple.png")
                mouseClick(confirm)
                tryCompare(client.session,"unsavedReplayCount",2)
                verify(save.opened && client.session.replays[0].saved)
                compare(save.selectedId,client.session.replays[1].id)
                compare(note.text,"第二局")
                mouseClick(confirm)
                tryCompare(client.session,"unsavedReplayCount",1)
                verify(save.opened && client.session.replays[1].saved)
                compare(save.selectedId,client.session.replays[2].id)
                compare(note.text,"")
                note.text="第三局"
                tryCompare(note,"activeFocus",true)
                testDriver.pressReturn(note)
                tryCompare(save,"visible",false)
                compare(client.session.unsavedReplayCount,0)
                verify(exit.opened)
                const names=client.replayFiles().map(game=>game.name)
                verify(names.includes("第一局") && names.includes("第二局") && names.includes("第三局"))
            } finally {
                save.close();exit.close();testDriver.useTemporaryReplayLibrary(false)
            }
        }
        function test_studyDeckSelection(){
            // 固定使用两份独立卡组，避免前一个测试切换到只有一份卡组的外部目录。
            verify(client.loadData(testDriver.fixtureDataRoot()))
            client.enableHome()
            verify(client.deckEditor.open(client.deckFiles()[0].file))
            const panel=item("observatoryDeckPicker"), projection=item("homeDeckProjection")
            const original=String(client.deckEditor.file)
            ui.requestActivate()
            tryCompare(ui,"active",true)
            tryVerify(()=>!projection.loading)
            const start=projection.mapToItem(ui.contentItem,0,0)
            const drawer=item("libraryDrawer"), knob=item("observatoryCase")
            compare(item("observatoryDeckName").text,client.deckEditor.title)
            mouseMove(knob,knob.width/2,knob.height/2)
            tryCompare(drawer,"amount",1)
            mouseMove(knob,knob.width/2,knob.height-3)
            wait(120)
            compare(drawer.amount,1)
            mouseMove(projection,2,2)
            tryCompare(drawer,"amount",0)
            mouseClick(item("observatorySphere"))
            tryCompare(panel,"opened",true)
            const list=item("studyDeckList"),search=item("studyDeckSearch")
            verify(!item("practiceDeckPicker").visible)
            verify(item("practicePreparation").visible)
            compare(projection.mapToItem(ui.contentItem,0,0),start)
            const files=client.deckFiles()
            compare(list.count,files.length)
            verify(files.length>0)
            search.text="__no_such_deck_2384__"
            tryCompare(list,"count",0)
            tryCompare(search,"activeFocus",true)
            keyClick(Qt.Key_Escape)
            tryCompare(panel,"visible",false)
            compare(String(client.deckEditor.file),original)
            mouseClick(item("observatoryCase"))
            tryCompare(panel,"opened",true)
            compare(search.text,"")
            const target=files.find(d=>String(d.file)!==original)
            verify(!!target && !!original)
            search.text=target.name.toUpperCase()
            tryVerify(()=>list.count>0 && !!list.itemAtIndex(0))
            const choice=list.itemAtIndex(0)
            const file=String(choice.modelData.file)
            verify(!!choice.modelData.counts)
            mouseClick(choice)
            tryCompare(panel,"visible",false)
            tryVerify(()=>!projection.loading && String(client.deckEditor.file)===file)
            compare(projection.mainCount,client.deckEditor.data.main.length)
            verify(original!==file)
            verify(client.deckEditor.remove(0,0))
            mouseClick(item("observatoryCase"))
            tryCompare(panel,"opened",true)
            const index=panel.files.findIndex(d=>String(d.file)===original)
            verify(index>=0)
            list.positionViewAtIndex(index,ListView.Center)
            tryVerify(()=>!!list.itemAtIndex(index))
            mouseClick(list.itemAtIndex(index))
            const confirm=item("discardDeckChanges")
            tryCompare(confirm,"opened",true)
            confirm.close()
            tryCompare(confirm,"visible",false)
            compare(String(client.deckEditor.file),file)
            verify(client.deckEditor.dirty)
            verify(client.deckEditor.undo())
            verify(client.deckEditor.open(original))
        }
        function test_homeActionsFadeWithoutDisabledStyle(){
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const picker=item("practiceDeckPicker"),actions=item("practicePreparation")
            const buttons=["practiceRandomStart","practiceCustomStart","homeConnect","homeMatch"].map(item)
            function check(){
                for(const button of buttons){compare(button.background.opacity,1,"父容器禁止点击不能额外降低按钮透明度");compare(button.contentItem.children[0].opacity,1)}
                compare(actions.opacity,1-picker.zoom)
            }
            check();picker.open();check()
            for(let i=0;i<12;++i){wait(40);check();verify(!buttons[0].enabled)}
            tryCompare(picker,"opened",true);picker.close();check()
            for(let i=0;i<12;++i){wait(40);check()}
            tryCompare(picker,"visible",false);check();verify(buttons[0].enabled)
        }
        function checkProjectionTransfer(editor) {
            const first=item("projectedDeckCard-0-0")
            const source=first.mapToItem(editor.parent,0,0,first.width,first.height)
            mouseClick(item("deckProjectionPointer"))
            const expand=item("openProjectionMotion")
            verify(editor.opened && editor.fromProjection && expand.running)
            compare(expand.duration,200)
            expand.pause()
            editor.reveal=0
            const card=item("editorCard-0-0"),face=item("deckLimit-0-0").parent
            verify(!first.visible && !editor.enabled)
            function checkPosition(p) {
                const dest=card.mapToItem(editor.parent,0,0)
                const pos=face.mapToItem(editor.parent,0,0,face.width,face.height)
                fuzzyCompare(pos.x,source.x*(1-p)+dest.x*p,0.1)
                fuzzyCompare(pos.y,source.y*(1-p)+dest.y*p,0.1)
                fuzzyCompare(pos.width,source.width*(1-p)+card.width*p,0.1)
                fuzzyCompare(pos.height,source.height*(1-p)+card.height*p,0.1)
            }
            checkPosition(0)
            editor.reveal=0.63
            checkPosition(0.5)
            expand.resume()
            tryCompare(editor,"reveal",1)
            verify(editor.enabled && face.parent===card)
            checkPosition(1)
        }
        function test_closedProjectionEditsCurrentDeck(){
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const editor=item("deckEditorDialog"),projection=item("homeDeckProjection")
            tryVerify(()=>!projection.loading && projection.mainCount>0)
            const count=projection.mainCount
            for(let i=0;i<2;++i) {
                checkProjectionTransfer(editor)
                verify(!item("practiceDeckPicker").visible)
                if(i===1) verify(client.deckEditor.remove(0,0))
                editor.close()
                compare(projection.transferring,i===0)
                tryCompare(editor,"visible",false)
                tryCompare(projection,"mainCount",count-i)
                verify(!projection.transferring && item("projectedDeckCard-0-0").visible)
            }
            verify(client.deckEditor.undo())
            tryCompare(projection,"mainCount",count)
        }
        function test_resizeAndReverseProjection(){
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const editor=item("deckEditorDialog"),projection=item("homeDeckProjection")
            const original=[ui.width,ui.height]
            try {
                ui.width=1440;ui.height=940
                tryVerify(()=>!projection.loading && projection.mainCount>0)
                mouseClick(item("deckProjectionPointer"))
                const expand=item("openProjectionMotion")
                verify(editor.fromProjection && expand.running)
                expand.pause()
                editor.reveal=0.4
                const first=editor.origins[0][0]
                ui.width=1800;ui.height=960
                tryVerify(()=>Math.abs(editor.origins[0][0].x-first.x)>1)
                const tile=item("projectedDeckCard-0-0")
                const origin=tile.mapToItem(editor.parent,0,0,tile.width,tile.height)
                fuzzyCompare(editor.origins[0][0].x,origin.x,0.1)
                fuzzyCompare(editor.origins[0][0].width,origin.width,0.1)
                editor.close()
                compare(item("closeProjectionMotion").duration,64)
                tryVerify(()=>!editor.visible && !projection.transferring && tile.visible)
            } finally {
                if (editor.visible) editor.visible=false
                ui.width=original[0];ui.height=original[1]
            }
        }
        function test_openProjectionEditsPreviewedDeck(){
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const picker=item("practiceDeckPicker"),projection=item("homeDeckProjection"),editor=item("deckEditorDialog")
            picker.open();tryCompare(picker,"opened",true)
            verify(picker.files.length>0)
            tryCompare(item("deckWheelHint"),"visible",picker.files.length>5)
            compare(item("deckPreviewDelay").interval,16)
            const file=Qt.url(picker.files[picker.files.length-1].file).toString()
            picker.preview(file);tryCompare(picker,"loadedPreviewFile",file)
            tryVerify(()=>!projection.loading)
            verify(projection.enabled)
            checkProjectionTransfer(editor)
            fuzzyCompare(editor.mapToItem(ui.contentItem,1,0).x-editor.mapToItem(ui.contentItem,0,0).x,
                         Math.min(ui.width/1280,ui.height/940),0.0001)
            compare(decodeURI(String(client.deckEditor.file)),decodeURI(file));tryCompare(picker,"visible",false)
            editor.close();tryCompare(editor,"visible",false)
        }
        function test_projectionRetractsAndReopens_data(){
            return [{tag:"40-small",count:40,w:1100,h:760},{tag:"60-small",count:60,w:1100,h:760},
                    {tag:"40-large",count:40,w:1920,h:1080},{tag:"60-large",count:60,w:1920,h:1080}]
        }
        function test_projectionRetractsAndReopens(data){
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const projection=item("homeDeckProjection"),picker=item("practiceDeckPicker")
            ui.width=data.w;ui.height=data.h
            const saved=client.deckEditor.sections
            projection.sections=[data.count,15,15].map((count,index)=>({cards:Array.from({length:count},(_,i)=>{
                const cards=saved[index].cards.length?saved[index].cards:saved[0].cards
                return cards[i%cards.length]
            })}))
            tryVerify(()=>!projection.loading && projection.mainCount===data.count,10000)
            wait(100)
            const face=item("projectionFace"),motion=item("deckBoxMotion"),box=item("practiceChangeDeck")
            const lidCanvas=item("deckLidCanvas")
            function checkBoxBounds(){
                function inside(canvas,p) {
                    verify(p.x>=canvas.x+1 && p.x<=canvas.x+canvas.width-1 &&
                           p.y>=canvas.y+1 && p.y<=canvas.y+canvas.height-1,
                           "盒体轮廓超出画布 "+JSON.stringify(p))
                }
                for (const p of box.cornersAt(box.bodyHeight)) inside(box.background,p)
                for (const x of [-3,box.width+3]) for (const edge of box.lidProfile()) {
                    const v=box.lidVertex(x,edge)
                    inside(lidCanvas,box.pointAt(v.x,v.y,v.z))
                }
            }
            function frame(){
                checkBoxBounds()
                const stage=projection.parent
                const a=face.mapToItem(stage,0,0),b=face.mapToItem(stage,face.width,0)
                const c=face.mapToItem(stage,0,face.height),d=face.mapToItem(stage,face.width,face.height)
                fuzzyCompare(b.y,a.y,0.1)
                fuzzyCompare(b.x-a.x,d.x-c.x,0.1,"整张投影始终正对玩家")
                fuzzyCompare((b.x-a.x)/face.width,(c.y-a.y)/face.height,0.001,"等比收放")
                verify(a.y>8,"满卡组也要留出上边距")
                return {p:picker.zoom,x:projection.x,y:projection.y,width:projection.width,height:projection.height,
                        extent:b.x-a.x,opacity:projection.opacity}
            }
            function settled(){
                const f=frame()
                fuzzyCompare(f.extent,f.width,0.1)
                compare(f.opacity,1)
                return f
            }
            function checkFullBleed(){
                verify(!item("duelStage").clip,"首页牌桌应铺到窗口边缘")
                verify(!item("pileCounterLayer").clip,"首页牌堆数字不能在布局留白处被截断")
            }
            checkFullBleed()
            const closed=settled(),samples=[]
            const compactWidth=lidCanvas.width
            verify(compactWidth<=box.width+100)
            // 小窗口还要给顶部栏和盒盖留空。按四加一加一行等比排满，不能套用大窗口的宽度。
            const maxCardWidth=(projection.closedMaximum-8-2*7)/6*177/254
            const fittedWidth=Math.min(projection.closedWidth,8+maxCardWidth*(10+9*0.08))
            fuzzyCompare(closed.width,fittedWidth,1,"合盖投影宽度")
            verify(closed.y>=item("homeHeader").y+item("homeHeader").height+10)
            const room=item("observatory")
            const center=projection.mapToItem(room,closed.width/2,closed.height/2)
            fuzzyCompare(center.y,room.height*0.418,1,"牌表在玻璃板内垂直居中")
            verify(closed.height<=room.height*0.492+1 && center.x+closed.width/2<room.width*0.70)
            function checkMotion(opening){
                motion.pause()
                compare(motion.duration,320)
                for(const t of [0.14,0.5,0.86]){
                    picker.travel=opening?t:1-t
                    wait(40)
                    const f=frame()
                    samples.push(f)
                    verify(!projection.enabled)
                    if(t===0.5){
                        compare(f.opacity,0)
                        verify(!projection.visible && box.opening>0 && box.opening<1)
                    }else{
                        verify(f.extent>0 && f.extent<f.width*0.8 && f.opacity>0 && f.opacity<1)
                        const v=box.projectionSource
                        compare(projection.fromLens,picker.travel<0.5)
                        const source=projection.fromLens ? item("observatory").lens : box.mapToItem(projection.parent,v.x,v.y)
                        const origin=projection.mapToItem(projection.parent,projection.sourceX,projection.height+projection.beamLength)
                        fuzzyCompare(origin.x,source.x,1)
                        fuzzyCompare(origin.y,source.y,1,"收束中心贴合当前镜头")
                    }
                }
                motion.complete()
            }
            picker.open()
            checkMotion(true)
            tryCompare(picker,"opened",true)
            const opened=settled()
            verify(lidCanvas.width>compactWidth)
            checkFullBleed()
            // 俯视时前沿高出桌面，透视后的下角比盒底更靠近窗口边缘。
            const front=box.cornersAt(box.bodyHeight).slice(2)
            const clearance=ui.height-Math.max(...front.map(p=>box.mapToItem(ui.contentItem,p.x,p.y).y))
            picker.close()
            checkMotion(false)
            tryCompare(picker,"visible",false)
            settled()
            compare(lidCanvas.width,compactWidth)
            verify(clearance>=10*ui.uiScale,"开盒后前沿应完整露出，底部留出桌面，当前余量 "+clearance)
            picker.open()
            motion.pause()
            picker.travel=0.23
            const partial=frame()
            picker.close()
            fuzzyCompare(frame().extent,partial.extent,0.1,"中途反向不能跳帧")
            tryCompare(picker,"visible",false)
            settled()
            projection.sections=Qt.binding(()=>picker.targetOpen?picker.previewSections:client.deckEditor.sections)
            for(const sample of samples)for(const key of ["x","y","width","height"]){
                const expected=closed[key]+(opened[key]-closed[key])*sample.p
                verify(Math.abs(sample[key]-expected)<0.75,
                       "开合盖应沿两端点直达，不在中途改变轨迹 "+JSON.stringify({key:key,progress:sample.p,actual:sample[key],expected:expected}))
            }
        }
        function test_customOpeningUsesExchangedExtra(){
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const dialog=item("practiceOpeningDialog"),original=client.deckEditor.data
            const result=client.deckSearch("23995346",{})[0]
            verify(result && result.code===23995346)
            try {
                dialog.open();tryCompare(dialog,"opened",true)
                dialog.extraCards=[]
                dialog.sideCards=[Object.assign({},result,{practiceId:"side-fusion"})]
                waitForRendering(ui.contentItem)
                mouseClick(findChild(dialog.contentItem,"practiceOpeningSideCard-0"),5,5,Qt.LeftButton,Qt.ShiftModifier)
                tryCompare(dialog,"movingId","")
                compare(dialog.practiceDeck().extra,[23995346]);compare(dialog.selected.length,0)
                mouseClick(findChild(dialog.contentItem,"practiceOpeningCard-0"))
                if(captureDirectory){wait(150);grabImage(ui.contentItem).save(captureDirectory+"/custom-exchanged.png")}
                mouseClick(findChild(dialog.contentItem,"practiceOpeningConfirm"))
                tryVerify(()=>client.session.practiceMode && !client.engine.busy && client.session.info.phase===4,15000)
                compare(client.scene.ownExtra.map(card=>card.code),[23995346])
                compare(client.scene.ownHand.map(card=>card.code),[original.main[0]])
                const edit=item("practiceAddHand"),retry=item("practiceRetry")
                tryVerify(()=>edit.enabled && edit.visible && retry.enabled && !item("homeTransition").moving)
                const serial=client.session.request.serial
                dialog.open();tryCompare(dialog,"opened",true)
                compare(dialog.practiceDeck().extra,[23995346]);compare(dialog.selected.length,1)
                dialog.toggle(0,1);dialog.close();tryCompare(dialog,"visible",false)
                compare(client.session.request.serial,serial)
                compare(client.engine.openingCodes,[original.main[0]])
                mouseClick(retry)
                tryVerify(()=>!client.engine.busy && client.session.info.phase===4 && client.session.request.serial!==serial)
                compare(client.scene.ownHand.map(card=>card.code),[original.main[0]])
                tryCompare(edit,"enabled",true)
                dialog.open();tryCompare(dialog,"opened",true)
                compare(dialog.selected.length,1)
                dialog.toggle(0,1)
                mouseClick(findChild(dialog.contentItem,"practiceOpeningConfirm"))
                tryVerify(()=>!dialog.visible && !client.engine.busy && client.scene.ownHand.length===2)
                compare(client.engine.openingCodes,original.main.slice(0,2))
                tryCompare(edit,"enabled",true)
                dialog.open();tryCompare(dialog,"opened",true)
                compare(dialog.selected.length,2)
                mouseClick(findChild(dialog.contentItem,"practiceOpeningRandom"))
                // 起手动画中手牌已到五张时，额外卡组可能还没收到卡号。
                tryVerify(()=>!dialog.visible && !client.engine.busy && client.scene.ownHand.length===5
                          && client.session.info.phase===4,15000)
                verify(!client.engine.fixedOpening)
                compare(client.scene.ownExtra.map(card=>card.code),[23995346])
                tryCompare(edit,"enabled",true)
                dialog.open();tryCompare(dialog,"opened",true)
                compare(dialog.selected.length,5)
                dialog.selected=[]
                for(let i=0;i<20;++i)dialog.toggle(0,i)
                mouseClick(findChild(dialog.contentItem,"practiceOpeningConfirm"))
                tryVerify(()=>!dialog.visible && !client.engine.busy && client.engine.openingCodes.length===20)
                const panel=item("practiceControls")
                tryCompare(retry,"enabled",true)
                tryVerify(()=>item("ownHandRow").cards.length===20)
                waitForRendering(ui.contentItem)
                for(const index of [0,1,9,10,19]){
                    mouseMove(ui.contentItem,4,4)
                    const hand=item("ownHandRow")
                    const slot=findChild(hand,"card-"+client.scene.ownHand[index].instance)
                    verify(!!slot)
                    mouseMove(slot,Math.min(slot.width,hand.stepFor(20))/2,slot.height/2)
                    tryCompare(slot,"hovered",true,2000,"手牌 "+index)
                }
                compare(panel.hand.length,0)
                verify(item("practiceHandPlus").mapToItem(retry,0,item("practiceHandPlus").height).y<0)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/practice-20.png")
                compare(client.deckEditor.data,original)
            } finally {
                dialog.close()
                client.engine.stopPractice()
            }
        }
        function test_opponentHandChain(){
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome();testDriver.enablePracticeAnimations()
            const engine=client.engine, session=client.session, oldMode=session.chainMode
            const deck={main:[32807846,91152256].concat(Array(38).fill(89631139)),extra:[],side:[]}
            try {
                session.chainMode=1
                verify(engine.startCustomPractice(deck,[32807846]))
                tryVerify(()=>session.request.message===11 && !engine.busy && !item("homeTransition").moving,15000)
                verify(engine.addOpponentHand(14558127))
                tryVerify(()=>!engine.busy && client.scene.opponentHand.length===1)
                const spell=session.request.options.find(o=>o.action==="发动效果" && o.code===32807846)
                verify(!!spell && session.answer(session.request.serial,[spell.index]))
                tryVerify(()=>session.request.message===18)
                verify(session.answer(session.request.serial,[2]))
                tryVerify(()=>session.request.message===16 && session.request.actingPlayer===1
                              && !engine.busy && !item("duelAnimations").presentationBusy,15000)
                const control=item("duelInteraction")
                tryCompare(item("chainQuestionText"),"text","对手是否连锁？")
                tryVerify(()=>item("opponentPreview-0").activatable)
                waitForRendering(ui.contentItem)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/practice-chain.png")
                mouseClick(item("opponentPreview-0"))
                tryCompare(control.menu,"opened",true)
                const action=findChild(control.menu.contentItem,"cardAction-0")
                compare(action.actionText,"发动效果")
                mouseClick(action)
                tryVerify(()=>!engine.busy && session.request.message===11 && client.scene.opponentGrave.length===1,15000)
                compare(client.scene.opponentGrave[0].code,14558127)
                compare(client.scene.opponentHand.length,0)
                compare(client.scene.ownHand.length,0)
            } finally {engine.stopPractice();session.chainMode=oldMode}
        }
        function test_opponentHandPicker(){
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome();testDriver.enablePracticeAnimations()
            ui.width=1440;ui.height=940
            const engine=client.engine, session=client.session
            const picker=item("practiceHandPicker")
            try {
                verify(engine.startPractice({main:Array(40).fill(89631139),extra:[],side:[]}))
                const plus=item("practiceHandPlus")
                tryVerify(()=>!engine.busy && plus.enabled && !item("homeTransition").moving,15000)
                const initial=client.scene.ownHand.map(c=>c.code)
                compare(initial.length,5);compare(client.scene.opponentHand.length,0)
                mouseClick(plus)
                tryCompare(picker,"opened",true)
                const preset=findChild(picker.contentItem,"handPreset-14558127")
                verify(!!preset)
                waitForRendering(ui.contentItem)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/practice-presets.png")
                mouseClick(preset)
                tryVerify(()=>!engine.busy && client.scene.opponentHand.length===1)
                compare(client.scene.opponentHand[0].code,14558127)
                tryCompare(preset,"enabled",true)
                mouseClick(findChild(picker.contentItem,"handPreset-10045474"))
                tryVerify(()=>!engine.busy && client.scene.opponentHand.length===2)
                waitForRendering(ui.contentItem)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/practice-add.png")
                const search=findChild(picker.contentItem,"practiceHandSearch")
                const results=findChild(picker.contentItem,"practiceHandResults")
                compare(search.placeholderText,"输入卡名")
                search.text="饭"
                tryVerify(()=>results.count>0 && !!results.itemAtIndex(0))
                verify(picker.rows.every(c=>c.name.includes("饭")))
                const codes=picker.rows.map(c=>c.code)
                compare(codes,Array.from(client.deckEditor.sortedCodes(codes)))
                if(captureDirectory){
                    wait(350) // 等属性图标和卡图绘制完毕。
                    waitForRendering(ui.contentItem)
                    grabImage(ui.contentItem).save(captureDirectory+"/practice-rice.png")
                }
                search.text="灵王的波动"
                tryVerify(()=>results.count>0 && !!results.itemAtIndex(0) && results.itemAtIndex(0).enabled)
                waitForRendering(ui.contentItem)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/practice-search.png")
                mouseClick(results.itemAtIndex(0))
                tryVerify(()=>!engine.busy && client.scene.opponentHand.length===3)
                compare(client.cardInfo(client.scene.opponentHand[2].code).name,"灵王的波动")
                compare(client.scene.ownHand.map(c=>c.code),initial)
                mouseClick(picker.contentItem,4,4,Qt.RightButton)
                verify(picker.opened)
                mouseClick(ui.contentItem,8,8,Qt.RightButton)
                verify(picker.opened)
                mouseClick(ui.contentItem,8,8)
                tryCompare(picker,"visible",false)
                const upper=item("card-"+client.scene.opponentHand[0].instance)
                compare(upper.knownBackAmount,0)
                compare(item("opponentPreview-0").cardData.code,14558127)
                tryCompare(item("homeUndo"),"enabled",true)
                mouseClick(item("homeUndo"))
                tryVerify(()=>!engine.busy && client.scene.opponentHand.length===2)
                compare(client.scene.opponentHand.map(c=>c.code),[14558127,10045474])
                const retry=item("practiceRetry")
                tryCompare(retry,"enabled",true)
                compare(retry.text,"恢复起手")
                mouseClick(retry)
                tryVerify(()=>!engine.busy && session.request.message===11 && !client.scene.opponentHand.length,15000)
                compare(client.scene.ownHand.map(c=>c.code),initial)
                verify(!engine.canUndo)
                ui.width=1100;ui.height=760
                tryCompare(plus,"enabled",true)
                mouseClick(plus)
                tryCompare(picker,"opened",true)
                const expected=[14558127,84192580,42141493,23434538,10045474,97268402,27204311,59438930,73642296,34267821,40366667,47605577]
                compare(picker.presets,[expected.slice(0,4),expected.slice(4,8),expected.slice(8)])
                waitForRendering(ui.contentItem)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/practice-presets-small.png")
                const hasSquiz=!!client.cardInfo(47605577).type
                compare(!!findChild(picker.contentItem,"handPreset-47605577"),hasSquiz)
                if(!hasSquiz)expected.pop()
                for(let i=0;i<expected.length;++i){
                    const tile=findChild(picker.contentItem,"handPreset-"+expected[i])
                    tryCompare(tile,"enabled",true)
                    mouseClick(tile)
                    tryVerify(()=>!engine.busy && client.scene.opponentHand.length===i+1)
                    compare(client.scene.opponentHand[i].code,expected[i])
                }
                compare(client.scene.ownHand.map(c=>c.code),initial)
            } finally {picker.close();engine.stopPractice()}
        }
        function test_preparationAndCustomOpening(){
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome();testDriver.enablePracticeAnimations()
            verify(!client.session.active);verify(!client.engine.busy)
            compare((client.scene.ownHand || []).length,0)
            compare(client.scene.ownDeck.length,client.deckEditor.data.main.length)
            compare(client.scene.ownExtra.length,client.deckEditor.data.extra.length)
            const prep=item("practicePreparation"),random=item("practiceRandomStart"),custom=item("practiceCustomStart")
            verify(prep.visible);compare(random.text,"随机起手练习");compare(custom.text,"自定义起手练习")
            verify(random.mapToItem(prep,0,0).x<custom.mapToItem(prep,0,0).x)
            const connect=item("homeConnect"),match=item("homeMatch"),box=item("practiceChangeDeck")
            compare(connect.text,"自定义联机");compare(match.text,"MyCard竞技匹配")
            compare(box.deckName,client.deckEditor.title)
            const readyProjection=item("homeDeckProjection")
            tryVerify(()=>!readyProjection.loading && readyProjection.mainCount===client.deckEditor.data.main.length,10000)
            const profileSizes=[[1100,760],[2560,1377],[1920,1080]]
            const duelSizes=[]
            function playerGeometry(){
                const frame=item("playerFrame-0"),avatar=item("playerAvatar-0"),life=item("playerLife-0"),score=item("playerScore-0")
                return {width:frame.width,height:frame.height,avatar:avatar.width,font:life.font.pixelSize,score:score.width}
            }
            for(const size of profileSizes) {
                ui.width=size[0];ui.height=size[1];wait(100)
                const guest=playerGeometry()
                // 登录前后共用顶栏的同一块位置，不能挤动投影和排行榜。
                const rail=item("homeLadder").rail
                fuzzyCompare(guest.width,rail,0.01);fuzzyCompare(guest.height,48,0.01)
                const hud=item("fieldStatusPanel")
                hud.accountLoggedIn=true
                hud.accountUsername="星海旅人"
                wait(20)
                const rating=item("playerRating-0")
                rating.points=1540;rating.rank=328;rating.winRate=62
                const loggedIn=playerGeometry()
                fuzzyCompare(loggedIn.width,rail,0.01);fuzzyCompare(loggedIn.height,guest.height,0.01)
                fuzzyCompare(loggedIn.avatar,42,0.01)
                verify(item("homePoints").visible)
                if(captureDirectory){wait(60);grabImage(ui.contentItem).save(captureDirectory+"/home-profile-"+size[0]+".png")}
                hud.accountUsername=Qt.binding(()=>client.mycard.username)
                hud.accountLoggedIn=Qt.binding(()=>client.mycard.loggedIn)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/home-"+size[0]+".png")
                const stage=item("duelStage"),point=prep.mapToItem(stage,0,0)
                const end=prep.mapToItem(stage,prep.width,prep.height)
                const room=item("observatory")
                const topRight=prep.mapToItem(stage,prep.width,0)
                const bottomLeft=prep.mapToItem(stage,0,prep.height)
                fuzzyCompare(bottomLeft.x,point.x,0.1)
                fuzzyCompare(topRight.x,end.x,0.1)
                fuzzyCompare(end.x,stage.width-bottomLeft.x,1)
                fuzzyCompare(end.y-point.y,room.height*0.152*129/166,1)
                fuzzyCompare(ui.uiScale,Math.min(size[0]/1100,size[1]/760,Math.min(size[0]/1280,size[1]/940)*1.2),0.0001)
                fuzzyCompare(hud.height,guest.height,0.01,"退出登录后恢复访客卡片高度")
                verify(point.x>=0 && end.x<=stage.width)
                verify(end.y<=stage.height+12 && point.y>stage.height*0.65)
                fuzzyCompare(stage.height-end.y,room.height*(0.084+0.152*37/166)-12,1)
                compare(box.y,500)
                const buttons=[random,custom,connect,match]
                for(let i=0;i<buttons.length;++i) {
                    const p=buttons[i].mapToItem(prep,0,0)
                    const lidButton=item("observatoryCase")
                    compare(lidButton.text,client.deckEditor.title)
                    verify(buttons[i].mapToItem(stage,0,0).y>=lidButton.mapToItem(stage,0,lidButton.height).y)
                    verify(p.x>=-0.01 && p.x+buttons[i].width<=prep.width+1, "按钮边界 " + [p.x,buttons[i].width,prep.width])
                    if(i)fuzzyCompare(p.x-buttons[i-1].mapToItem(prep,buttons[i-1].width,0).x,14*prep.sx,1)
                    compare(item("actionCard"+i).rotation,0)
                    verify(Math.abs(buttons[i].width-buttons[0].width)<=1,"四个入口等宽 "+JSON.stringify(buttons.map(b=>b.width)))
                    verify(!buttons[i].primary,"四个首页入口采用同一种按钮样式")
                }
                const deckName=item("practiceDeckName"),switchLabel=item("deckBoxSwitchLabel")
                compare(deckName.text,box.deckName)
                fuzzyCompare(deckName.x+deckName.width/2,box.width/2,0.1)
                verify(deckName.y+deckName.height<=switchLabel.y && switchLabel.y+switchLabel.height<box.height,"卡组名和换组提示都在主盖内，前折边留空")
                // 用独立的三维相机投影校验实际盒盖四角；能抓住先画假侧面再整体压平的错误。
                const lid=item("deckBoxLid"),plane=item("duelPlane")
                const angle=box.tiltDegrees*Math.PI/180,s=Math.sin(angle),c=Math.cos(angle),d=box.cameraDistance
                const k=d-360*s,offset=360*c*k/(d+360*s),z=box.lidHeight
                const corners=[[0,0,-3,-3],[lid.width,0,box.width+3,-3],
                    [lid.width,lid.height,box.width+3,box.height+3],[0,lid.height,-3,box.height+3]]
                const profile=box.lidProfile(),left=profile.map(p=>box.lidVertex(-3,p)),right=profile.map(p=>box.lidVertex(box.width+3,p)).reverse()
                verify(box.surfaceNormal(left).x<0 && box.surfaceNormal(right).x>0,"凹形前盖的两端法线方向相反，不能错画右侧背面")
                verify(Math.max(...profile.map(p=>p[1]))-Math.min(...profile.map(p=>p[1]))>box.bodyHeight*0.45,"闭合前盖要垂下约半个盒身")
                for(const p of corners) {
                    const x=box.x+p[2],y=box.y+p[3],depth=d+(360-y)*s-z*c
                    const expected=plane.parent.mapToItem(stage,500+k*(x-500)/depth,offset+k*((y-360)*c-z*s)/depth)
                    const actual=lid.mapToItem(stage,p[0],p[1])
                    verify(Math.abs(actual.x-expected.x)<0.05 && Math.abs(actual.y-expected.y)<0.05,
                        "卡盒顶面必须与场地相机一致 "+JSON.stringify({actual:actual,expected:expected}))
                }
            }
            const projection=item("homeDeckProjection"),savedSections=client.deckEditor.sections
            const fullSections=[60,15,15].map((count,index)=>({cards:Array.from({length:count},(_,i)=>{
                const cards=savedSections[index].cards.length?savedSections[index].cards:savedSections[0].cards
                return cards[i%cards.length]
            })}))
            projection.sections=fullSections
            tryVerify(()=>!projection.loading && findChild(projection,"projectedDeckCard-0-59")!==null,10000)
            for(const size of [[1100,760],[1920,1080]]) {
                ui.width=size[0];ui.height=size[1];wait(100)
                verify(projection.y>=20);verify(projection.height<=projection.maximumHeight+1)
                for(const [index,name] of ["主卡组\n60","额外\n15","Side\n15"].entries()){
                    const label=item("projectedSection-"+index)
                    compare(label.text,name);verify(label.visible && !label.truncated)
                    const tile=item("projectedDeckCard-"+index+"-0")
                    fuzzyCompare(tile.width,projection.unit,0.01,"同一副牌的三个区大小一致")
                    if(index) {
                        const last=item("projectedDeckCard-"+index+"-14")
                        verify(last.mapToItem(projection, last.width, last.height).y<=projection.height+0.1)
                        verify(last.x<14*tile.width,"满十五张时右卡覆盖左卡")
                        fuzzyCompare(last.x+last.width,projection.width-8,0.01,"末张完整显示")
                    }
                    verify(label.mapToItem(projection.parent,0,0).x>=0)
                }
                const finalCard=item("projectedDeckCard-0-59"),p=finalCard.mapToItem(projection,0,0)
                verify(p.y+finalCard.height<=projection.height)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/home-60-"+size[0]+".png")
            }
            projection.sections=Qt.binding(()=>item("practiceDeckPicker").targetOpen?item("practiceDeckPicker").previewSections:client.deckEditor.sections)
            mouseClick(custom);const dialog=item("practiceOpeningDialog");tryCompare(dialog,"opened",true)
            if(captureDirectory){wait(150);grabImage(ui.contentItem).save(captureDirectory+"/custom-real.png")}
            const confirm=findChild(dialog.contentItem,"practiceOpeningConfirm");verify(!confirm.enabled)
            for(let i=0;i<7;++i)mouseClick(findChild(dialog.contentItem,"practiceOpeningCard-"+i))
            compare(dialog.selected.length,7);verify(confirm.enabled)
            mouseClick(findChild(dialog.contentItem,"practiceOpeningCard-0"));compare(dialog.selected.length,6)
            mouseClick(findChild(dialog.contentItem,"practiceOpeningCard-0"));compare(dialog.selected.length,7)
            client.session.chainMode=1
            mouseClick(confirm)
            tryVerify(()=>client.session.practiceMode && !client.engine.busy && client.session.info.phase===4,15000)
            compare(client.scene.ownHand.length,7);compare(client.scene.ownDeck.length,client.deckEditor.data.main.length-7)
            compare(client.scene.opponentHand.length,0);compare(client.scene.opponentDeck.length,40)
            verify(item("opponentHandRow").visible);verify(item("playerFrame-1").visible)
            compare(item("playerLife-1").text,"8000");compare(client.session.info.opponentName,"机器人")
            verify(!item("fieldStatusPanel").homeProfile)
            tryCompare(item("homeTransition"),"moving",false)
            for(const [index,size] of profileSizes.entries()) {
                ui.width=size[0];ui.height=size[1]
                tryCompare(ui.contentItem,"width",size[0])
                tryCompare(ui.contentItem,"height",size[1])
                tryCompare(item("fieldStatusPanel"),"width",ui.sidePanelWidth)
                waitForRendering(ui.contentItem)
                const actual=playerGeometry()
                duelSizes.push(actual)
                const expected=duelSizes[0]
                verify(!item("fieldClock").visible && !item("playerWins-0").visible)
                // 首页使用独立账号卡，对局玩家面板在不同窗口保持内部比例。
                const ratio=actual.height/expected.height
                verify(!item("playerRatingLabel-0").visible && !item("playerRatingLabel-1").visible)
                fuzzyCompare(actual.height,item("fieldStatusPanel").width*162/280,0.01)
                // 字号是整数。直接从设计字号换算，避免把小窗的取整误差再乘进大窗。
                compare(actual.font,Math.round(34*item("fieldStatusPanel").hudScale),"玩家面板 LP 字号按右栏宽度取整")
                for(const key of ["width","height","avatar","score"])
                    fuzzyCompare(actual[key],expected[key]*ratio,0.01,"玩家面板保持内部比例 "+key)
                // 截图会驱动下一帧布局，先完成同一帧的全部几何核对。
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/duel-"+size[0]+".png")
            }
            verify(!prep.visible);const undo=item("homeUndo"),timing=item("handTimingControls"),stage=item("duelStage")
            compare(undo.text,"撤销上一步");verify(undo.visible)
            const restart=item("homeRestart"),opponent=item("playerFrame-1")
            verify(restart.mapToItem(stage,0,0).y>opponent.mapToItem(stage,0,opponent.height).y)
            waitForRendering(ui.contentItem);wait(100)
            const up=undo.mapToItem(stage,0,0),tp=timing.mapToItem(stage,0,0)
            verify(up.x>tp.x+timing.width,JSON.stringify({up:up,undoH:undo.height,tp:tp}))
            const ignore=item("timingMode-1").mapToItem(stage,0,0)
            const again=item("practiceRestart")
            verify(!item("chatPanel").visible && again.visible)
            const panel=item("practiceControls"),preview=item("practiceHandPlus")
            verify(preview.visible && preview.mapToItem(panel,preview.width,0).x <= panel.width)
            compare(client.engine.openingCodes,client.scene.ownHand.map(card=>card.code))
            verify(panel.mapToItem(item("duelHistory"),0,0).y>item("duelHistory").height)
            verify(up.x>stage.width*.70 && again.mapToItem(stage,0,0).x>=up.x+undo.width)
            fuzzyCompare(again.mapToItem(stage,0,0).y,up.y,1)
            verify(!findChild(ui.contentItem,"spreadToggle"))
            mouseClick(item("pile-0-16"))
            tryCompare(item("pileTray"),"opened",true)
            compare(item("pileTray").title,"我方墓地")
            compare(item("pileTray").cards.length,0)
            verify(item("historyEntries").visible)
            verify(panel.visible && panel.enabled)
            mouseClick(findChild(item("pileTray"),"trayPrimary"))
            compare(item("pileTray").opened,false)
            verify(item("shuffleHandButton").visible && item("shuffleHandButton").mapToItem(stage,0,0).x<ignore.x)
            const save=item("practiceSaveReplay"),sp=save.mapToItem(stage,0,0)
            verify(save.visible);tryCompare(save,"enabled",true);compare(save.text,"保存录像")
            verify(sp.x>up.x);verify(Math.abs(sp.y-up.y)<1)
            const saveDialog=item("saveReplayDialog")
            testDriver.useTemporaryReplayLibrary(true)
            try {
                mouseClick(save);tryCompare(saveDialog,"opened",true)
                verify(saveDialog.practice)
                const note=findChild(saveDialog.contentItem,"replaySaveName")
                note.text="练习起手"
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/save-practice.png")
                mouseClick(findChild(saveDialog.contentItem,"confirmReplaySave"))
                tryCompare(saveDialog,"visible",false)
                verify(client.replayFiles().some(game=>game.name==="练习起手"))
                verify(client.session.practiceMode)
            } finally {
                saveDialog.close();testDriver.useTemporaryReplayLibrary(false)
            }
            const ep=restart.mapToItem(stage,0,0);compare(restart.text,"退出练习");verify(ep.x>=sp.x+save.width)
            fuzzyCompare(ep.y,again.mapToItem(stage,0,0).y,1)
            verify(ep.x>tp.x+timing.width && ep.x>=stage.width && restart.mapToItem(panel,restart.width,0).x<=panel.width)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/practice-panel.png")
            mouseClick(item("homeRestart"))
            verify(client.session.active);verify(item("duelAnimations").exitingPractice)
            if(captureDirectory){wait(160);grabImage(ui.contentItem).save(captureDirectory+"/practice-collecting.png")}
            tryVerify(()=>!client.session.active && prep.visible)
            verify(item("homeTransition").collected)
            compare(item("tabletopCameraRig").scale,1,"收牌回到首页时不再额外缩小桌面")
            compare((client.scene.ownHand || []).length,0)
            tryCompare(random,"enabled",true)
            mouseClick(random);tryVerify(()=>client.session.practiceMode && !client.engine.busy && client.session.info.phase===4,15000)
            compare(client.scene.ownHand.length,5)
            client.engine.stopPractice()
            // 两侧面板收起后先等全宽牌桌完成布局，再按投影的实际坐标移动鼠标。
            tryVerify(()=>projection.enabled && projection.visible && stage.width===Math.round(item("workspace").width)-24)
            waitForRendering(ui.contentItem)
            const currentDetail=JSON.stringify(client.detail),pointer=item("deckProjectionPointer")
            mouseMove(pointer,10,10);tryCompare(projection,"hoverLift",3);compare(JSON.stringify(client.detail),currentDetail)
            mouseMove(pointer,pointer.width-10,pointer.height-10);compare(JSON.stringify(client.detail),currentDetail)
            verify(!item("projectedDeckCard-0-0").hovered)
            mouseClick(pointer);const editor=item("deckEditorDialog");tryCompare(editor,"opened",true);tryCompare(editor,"reveal",1);editor.close();tryCompare(editor,"visible",false)
            verify(!client.session.active);verify(prep.visible)
            tryCompare(item("homeDeckProjection"),"opacity",1)
            // 自定义壁纸和房间准备仍使用原卡盒，单独检查开盖与翻页。
            const picker=item("practiceDeckPicker")
            picker.open()
            const openingGrid=findChild(picker.contentItem,"practiceDeckGrid")
            verify(!openingGrid.enabled,"视角与盒盖到位前禁止内部卡盒交互")
            const unopenedChoice=findChild(picker.contentItem,"practiceDeckChoice-0")
            if(unopenedChoice)mouseMove(unopenedChoice,unopenedChoice.width/2,unopenedChoice.height/2)
            wait(100);compare(picker.previewFile,"");verify(!openingGrid.enabled)
            const movingProjection=item("homeDeckProjection")
            const startWidth=movingProjection.width
            tryVerify(()=>movingProjection.opacity===0 && !movingProjection.enabled)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/deck-opening.png")
            tryCompare(picker,"opened",true);tryCompare(openingGrid,"enabled",true)
            compare(movingProjection.opacity,1)
            verify(movingProjection.width>startWidth,"投影重新展开到开盖尺寸")
            const settledY=movingProjection.y,settledWidth=movingProjection.width
            wait(100)
            compare(movingProjection.y,settledY,"盖板到位后不再顶动投影")
            compare(movingProjection.width,settledWidth)
            tryCompare(item("fieldStatusPanel"),"opacity",0)
            verify(picker.files.length>0);tryCompare(box,"opening",1)
            tryCompare(prep,"visible",false)
            wait(80)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/deck-box-real.png")
            const grid=findChild(picker.contentItem,"practiceDeckGrid"),actualFiles=picker.files
            const originalFile=String(client.deckEditor.file),originalData=JSON.stringify(client.deckEditor.data)
            const hoveredChoice=findChild(picker.contentItem,"practiceDeckChoice-0")
            mouseMove(hoveredChoice,hoveredChoice.width/2,hoveredChoice.height/2);wait(120)
            mouseClick(hoveredChoice,hoveredChoice.width/2,hoveredChoice.height/2,Qt.RightButton)
            verify(picker.opened)
            mouseClick(item("deckBoxPickerClose"))
            if(captureDirectory){wait(150);grabImage(ui.contentItem).save(captureDirectory+"/deck-closing.png")}
            tryCompare(picker,"visible",false);compare(String(client.deckEditor.file),originalFile)
            compare(JSON.stringify(client.deckEditor.data),originalData);verify(prep.visible)
            picker.open();tryCompare(picker,"opened",true)
            const wheelHint=item("deckWheelHint")
            const selected=actualFiles.find(d=>box.isCurrent(d.file))
            verify(!!selected)
            // 分页夹具只有虚构路径。先移出卡盒，避免悬停计时器读取不存在的牌表。
            mouseMove(stage,2,2)
            const shelf=Array.from({length:30},(_,i)=>Object.assign({},selected,{file:"file:///demo-"+i+".ydk"}))
            shelf[27]=selected
            picker.files=shelf.slice()
            tryCompare(wheelHint,"page",6)
            tryVerify(()=>!!grid.itemAtIndex(27))
            const light=findChild(grid.itemAtIndex(27),"deckActiveLight-27")
            verify(light.visible)
            tryCompare(light,"status",Image.Ready)
            verify(light.width>grid.cellWidth && light.height>grid.cellHeight && !grid.clip,"底光应透出分格四周")
            verify(!findChild(grid.itemAtIndex(26),"deckActiveLight-26").visible)
            // 前面少了三副，文件仍应能在第五页找到。
            picker.files=shelf.slice(3)
            tryCompare(wheelHint,"page",5)
            // 翻页后鼠标可能停在任意一盒上。用 URL 片段区分盒子，预览仍能读取同一副测试卡组。
            picker.files=Array.from({length:30},(_,i)=>({name:["黑猫卡牌","GENESYS 肃声","青眼白龙构筑","王之仆人黑魔术师","终极","超量卡组","效果怪兽卡组","魔法卡组","陷阱卡组","通常怪兽卡组"][i%10],boxKind:["synchro","ritual","fusion","pendulum","link","xyz","effect","spell","trap","normal"][i%10],modified:"2026-12-10 12:34",file:i===0?selected.file:String(selected.file)+"#"+i}))
            for(const size of [[1100,760],[1920,1080]]) {
                ui.width=size[0];ui.height=size[1];wait(500)
                verify(wheelHint.visible)
                compare(wheelHint.pages,6)
                verify(wheelHint.width<=52 && wheelHint.height<=64)
                compare(Math.round(grid.width/grid.cellWidth),5)
                verify(grid.height>=grid.cellHeight-1,"完整显示一排竖式卡盒")
                verify(item("tabletopCameraRig").scale>1,"整张桌子一起推进")
                compare(item("duelField").tiltDegrees,0)
                const projected=item("homeDeckProjection"),source=box.projectionSource,sourceOnStage=box.mapToItem(stage,source.x,source.y)
                verify(Math.abs(projected.y+projected.height+projected.beamLength-sourceOnStage.y)<2,"光束始终连接盒身背面的镜头")
                grid.positionViewAtBeginning();wait(50)
                const title=findChild(picker.contentItem,"practiceDeckTitle-1")
                verify(!title.truncated,"名称直接排在盒面")
                compare(title.color,findChild(picker.contentItem,"deckDateText-1").color,"两张贴纸采用统一字色")
                const firstBox=findChild(picker.contentItem,"practiceDeckChoice-0")
                compare(firstBox.width,grid.cellWidth,"卡盒之间不留额外空隙")
                const outline=box.lidSurface.projectedOutline(stage)
                const lidTop=Math.min(...outline.map(p=>p.y)),lidBottom=Math.max(...outline.map(p=>p.y))
                const caseHeight=Math.abs(firstBox.mapToItem(stage,0,firstBox.height).y-firstBox.mapToItem(stage,0,0).y)
                verify(lidBottom-lidTop<caseHeight*0.45,"竖起的盒盖只露出窄幅内侧，不能大幅后仰")
                verify(projected.y+projected.height<lidTop,"投影卡表应在完整盒盖（含前折边）上方 "+JSON.stringify({size:size,bottom:projected.y+projected.height,lidTop:lidTop,targetLid:picker.finalLidTop,targetSource:picker.finalLightSource,source:sourceOnStage,zoom:picker.zoom}))
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/deck-choices-"+size[0]+".png")
                const originalPreview=picker.previewSections,unitBefore=projected.unit
                mouseMove(stage,2,2);wait(250)
                picker.previewSections=fullSections
                tryVerify(()=>!projected.loading && projected.mainCount===60,10000)
                compare(projected.unit,unitBefore,"40 与 60 张卡组保持同样的单卡大小")
                verify(projected.y>=16 && projected.y<=30,"60 张投影接近顶部，仍保留小段边距："+projected.y)
                const expected=Math.min((projected.openWidth-8)/10.72,(picker.projectionSpace-14)/6*177/254)
                fuzzyCompare(projected.unit,expected,0.01,"开盖按卡盒上方可用空间排满六行")
                fuzzyCompare(projected.secondaryUnit,projected.unit,0.01,"开盖后各区恢复同尺寸")
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/deck-choices-60-"+size[0]+".png")
                picker.previewSections=originalPreview
                tryVerify(()=>!projected.loading && projected.mainCount===originalPreview[0].cards.length,10000)
                const first=findChild(picker.contentItem,"practiceDeckChoice-0")
                const before=JSON.stringify(client.deckEditor.data)
                const face=findChild(first,"deckCaseFace-0")
                const center=()=>face.mapToItem(stage,face.width/2,face.height/2)
                const resting=center()
                mouseMove(first,first.width/2,first.height/2);wait(250)
                compare(first.lift,1,"悬停卡盒抬起")
                verify(face.scale>1.05 && face.scale<1.07,"俯视提半盒")
                compare(first.contentItem.scale,face.scale)
                compare(first.scale,1,"命中范围不变")
                fuzzyCompare(center().x,resting.x,0.1)
                fuzzyCompare(center().y,resting.y,0.1)
                verify(findChild(first,"deckActiveLight-0").visible)
                verify(!findChild(picker.contentItem,"deckActiveLight-1").visible)
                verify(!findChild(first,"deckUseMark-0"))
                verify(!findChild(first,"deckImprint-0"),"小卡盒只保留卡组名和日期贴纸")
                compare(findChild(picker.contentItem,"practiceDeckChoice-1").lift,0)
                compare(wheelHint.page,1)
                verify(wheelHint.x+wheelHint.width<=stage.width && wheelHint.y+wheelHint.height<=stage.height)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/deck-hover-"+size[0]+".png")
                verify(picker.previewFile.length>0);compare(JSON.stringify(item("homeDeckProjection").sections),JSON.stringify(client.previewDeck(picker.previewFile)))
                const tip=findChild(first,"deckCaseTooltip-0")
                tryCompare(tip,"visible",true)
                const top=first.mapToItem(ui.contentItem,first.width/2,0)
                const bottom=tip.background.mapToItem(ui.contentItem,0,tip.background.height)
                verify(Math.abs(bottom.y+6*ui.uiScale-top.y)<2,"提示框贴紧实际屏幕上的卡盒")
                compare(JSON.stringify(client.deckEditor.data),before,"悬停只预览，不替换当前卡组")
                const previousY=grid.contentY
                mouseWheel(first,first.width/2,first.height/2,0,-120)
                verify(grid.changingPage,"换组需要短暂过渡，不能直接跳页")
                verify(grid.contentY>previousY,"新组就位，由上一组托住叠化背景")
                const oldPage=findChild(picker.contentItem,"previousDeckPage")
                verify(oldPage.visible);compare(oldPage.opacity,1);compare(oldPage.cards.length,5)
                verify(!first.enabled,"换组时不能误选正在消失的卡盒")
                tryVerify(()=>grid.opacity<0.95)
                tryVerify(()=>!grid.changingPage && grid.contentY>previousY)
                compare(wheelHint.page,2)
                compare(grid.opacity,1)
                if(captureDirectory){wait(150);grabImage(ui.contentItem).save(captureDirectory+"/deck-colors-second-row-"+size[0]+".png")}
                mouseWheel(grid,grid.width/2,grid.height/2,0,120)
                tryVerify(()=>!grid.changingPage && grid.contentY<=grid.originY)
                // 边界不闪烁；连续滚轮合并到最后一组。
                mouseWheel(grid,grid.width/2,grid.height/2,0,120);verify(!grid.changingPage)
                mouseWheel(grid,grid.width/2,grid.height/2,0,-120)
                mouseWheel(grid,grid.width/2,grid.height/2,0,-120)
                tryVerify(()=>!grid.changingPage && Math.abs(grid.contentY-grid.originY-2*grid.cellHeight)<1)
                compare(grid.opacity,1)
                grid.positionViewAtBeginning()
            }
            picker.files=actualFiles;grid.positionViewAtBeginning();wait(50)
            const choice=findChild(picker.contentItem,"practiceDeckChoice-0"),chosen=picker.files[0].name
            verify(choice!==null);mouseClick(choice);tryCompare(picker,"visible",false)
            tryCompare(client.deckEditor,"title",chosen);tryCompare(box,"opening",0)
            compare(item("tabletopCameraRig").scale,1);compare(item("duelField").tiltDegrees,20);verify(prep.visible)
            compare(item("fieldStatusPanel").opacity,1)
            mouseClick(item("homeAccountLogin"));tryCompare(item("mycardDialog"),"opened",true)
            item("mycardDialog").close();tryCompare(item("mycardDialog"),"visible",false)
            mouseClick(match);tryCompare(item("mycardDialog"),"opened",true)
            item("mycardDialog").close();tryCompare(item("mycardDialog"),"visible",false)
            client.engine.stopPractice()
        }
        function test_undoRestoresChainAfterTimingChange() {
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const session=client.session,engine=client.engine,mode=session.chainMode
            try {
                session.chainMode=3
                // 召唤喷气同调士后，可以从手牌发动月之书。
                const cards=[9742784,14087893]
                verify(engine.startCustomPractice({main:cards.concat(Array(38).fill(89631139)),extra:[],side:[]},cards))
                tryVerify(()=>!engine.busy && session.request.message===11,10000)
                verify(session.answer(session.request.serial,[session.request.options.find(o=>o.action==="通常召唤").index]))
                compare(session.request.message,18)
                verify(session.answer(session.request.serial,[0]))
                tryVerify(()=>!engine.busy && session.request.serial!==undefined,8000)
                compare(session.request.message,16)
                const question=session.request
                const ctl=item("duelInteraction"), cue=item("chainQuestion")
                tryVerify(()=>cue.visible && !item("homeTransition").entering)
                const book=findChild(item("ownHandRow"),"card-"+client.scene.ownHand[0].instance)
                verify(book.activatable)
                mouseClick(book)
                tryCompare(ctl.menu,"opened",true)
                compare(session.request.serial,question.serial)
                verify(!cue.visible)
                mouseClick(item("duelStage"),36,50)
                tryCompare(ctl.menu,"visible",false)
                verify(!cue.visible)
                ctl.cancelOrFinish()
                tryCompare(cue,"visible",true)
                session.chainMode=1
                verify(session.answer(question.serial,[question.options.find(o=>o.decline).index]))
                tryVerify(()=>!engine.busy && session.request.message===11,8000)
                verify(engine.undoPractice())
                tryVerify(()=>!engine.busy && session.request.serial!==undefined,8000)
                compare(session.request.message,16,"撤销时不能按当前时点设置自动跳过原询问")
                compare(session.request.title,question.title)
                verify(engine.undoPractice())
                tryVerify(()=>!engine.busy && session.request.message===11,8000)
                compare(ui.scene.ownHand.length,2)
                verify(!engine.canUndo)
            } finally {engine.stopPractice();session.chainMode=mode}
        }
        function test_exitPracticeClosesOverlays_data() {
            return [{tag:"grave",code:46130346,message:11,pile:16},
                    {tag:"question",code:49238328,message:14},
                    {tag:"coveredQuestion",code:49238328,message:14,pile:64},
                    {tag:"selection",code:81439173,message:15},
                    {tag:"effects",code:98555327,message:11}]
        }
        function test_exitPracticeClosesOverlays(data) {
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const session=client.session, control=item("duelInteraction"), motion=item("duelAnimations")
            const response=item("responseDialog"),exit=item("homeRestart")
            const deck={main:[data.code,93717133].concat(Array(38).fill(89631139)),extra:Array(6).fill(23995346),side:[]}
            verify(client.engine.startCustomPractice(deck,[data.code]))
            try {
                tryVerify(()=>!client.engine.busy && session.request.message===11,10000)
                const action=data.tag==="effects" ? "通常召唤" : "发动效果"
                const command=session.request.options.find(o=>o.code===data.code && o.action===action)
                verify(!!command)
                verify(session.answer(session.request.serial,[command.index]))
                tryVerify(()=>session.request.message===18)
                verify(session.answer(session.request.serial,[session.request.options[0].index]))
                tryVerify(()=>!client.engine.busy && session.request.message===data.message && exit.enabled,10000)
                if(data.message===14)tryCompare(response,"opened",true)
                if(data.message===15)tryCompare(control.gallery,"visible",true)
                if(data.tag==="effects"){
                    const effect=session.request.options.find(o=>o.code===data.code && o.action==="发动效果")
                    mouseClick(item("card-"+effect.instance))
                    tryCompare(control.menu,"opened",true)
                    mouseClick(findChild(control.menu.contentItem,"cardAction-"+effect.index))
                    tryCompare(control.effectDialog,"opened",true)
                }
                if(data.pile){
                    if(data.pile===16)compare(ui.scene.ownGrave[0].code,data.code)
                    mouseClick(item("pile-0-"+data.pile))
                    tryCompare(control.pileView,"visible",true)
                    tryCompare(response,"visible",false)
                }
                const serial=session.request.serial
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/exit-"+data.tag+".png")
                layoutSwitches.clear()
                mouseClick(exit)
                tryCompare(motion,"exitingPractice",true)
                for(const delay of [0,160]){
                    if(delay)wait(delay)
                    verify(!control.promptOpen && !control.trayOpen && !response.visible)
                    verify(!item("turnSignal").visible && !item("duelBanner").visible)
                    compare(session.request.serial,serial,"退出不替玩家回答询问")
                }
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/collect-"+data.tag+".png")
                tryVerify(()=>!session.active && ui.preparingPractice && !item("homeTransition").moving)
                compare(layoutSwitches.count,1)
            } finally {client.engine.stopPractice()}
        }
        function test_undoRestoresPositionInChosenZone() {
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const session=client.session,engine=client.engine
            const cards=[65367484]
            verify(engine.startCustomPractice({main:cards.concat(Array(39).fill(89631139)),extra:[],side:[]},cards))
            try {
                tryVerify(()=>!engine.busy && session.request.message===11,10000)
                const summon=session.request.options.find(o=>o.code===cards[0] && o.action==="特殊召唤")
                verify(!!summon)
                verify(session.answer(session.request.serial,[summon.index]))
                tryVerify(()=>session.request.message===18,8000)
                tryCompare(item("duelAnimations"),"presentationBusy",false)
                tryVerify(()=>!!findChild(ui.contentItem,"fieldSlot-0-4-3"))
                waitForRendering(ui.contentItem)
                const cell=item("fieldSlot-0-4-3")
                mouseClick(cell)
                tryVerify(()=>session.request.message===19,8000)
                const log=session.messages.slice()
                waitForRendering(ui.contentItem)
                verify(item("positionChoices").visible && !findChild(cell,"diagonalChoice"))
                mouseClick(item("positionChoice-1"))
                tryVerify(()=>!engine.busy && session.request.message===11,8000)
                compare(ui.scene.ownMonsters[3].code,cards[0])
                verify(engine.undoPractice())
                tryVerify(()=>!engine.busy && session.request.message===19,10000)
                tryVerify(()=>!!findChild(ui.contentItem,"fieldSlot-0-4-3"))
                waitForRendering(ui.contentItem)
                const restored=item("positionChoice-4")
                verify(item("positionChoices").visible && restored.visible)
                verify(!findChild(item("fieldSlot-0-4-3"),"diagonalChoice"))
                compare(session.messages,log)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/undo-position.png")
                mouseClick(restored)
                tryVerify(()=>!engine.busy && session.request.message===11,8000)
                compare(ui.scene.ownMonsters[3].code,cards[0])
                verify(ui.scene.ownMonsters[3].defensePosition)
            } finally {engine.stopPractice()}
        }
        function beginExtraMaterialChoice(target) {
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const session=client.session
            // 二重召唤后，两张同名调整都可以与光子斩击者同调。
            const cards=[65367484,43422537,9742784,9742784]
            const actions=["特殊召唤","发动效果","通常召唤","通常召唤","特殊召唤"]
            const commands=cards.concat(target)
            verify(client.engine.startCustomPractice({main:cards.concat(Array(36).fill(89631139)),extra:[target],side:[]},cards))
            let cmd=0
            for(let step=0;step<24;++step) {
                tryVerify(()=>!client.engine.busy && session.request.serial!==undefined,10000)
                const r=session.request
                if(cmd===commands.length)return r
                let option=r.options[0]
                if(r.message===11) {
                    option=r.options.find(o=>o.code===commands[cmd] && o.action===actions[cmd])
                    ++cmd
                } else if(r.message===16) option=r.options.find(o=>o.decline)
                verify(!!option,JSON.stringify(r))
                verify(session.answer(r.serial,[option.index]))
            }
            fail("未进入额外召唤选材")
        }
        function test_undoRestoresLinkMaterialOrder() {
            const session=client.session
            try {
                const r=beginExtraMaterialChoice(22862454) // 代理龙
                compare(r.message,26)
                const first=r.options[1].instance
                const control=item("duelInteraction")
                control.toggle(r.options[1].index)
                tryVerify(()=>session.request.message===26 && session.request.serial!==r.serial)
                const second=session.request
                control.toggle(second.options.find(o=>!o.alreadySelected).index)
                tryVerify(()=>session.request.message===18)
                verify(client.engine.undoPractice())
                tryVerify(()=>!client.engine.busy && session.request.message===26)
                compare(session.request.extraSummonName,second.extraSummonName)
                tryVerify(()=>control.undoPick?.instance===first)
                mouseClick(ui.contentItem,180,520,Qt.RightButton)
                tryVerify(()=>session.request.message===26 && !session.request.options.some(o=>o.alreadySelected))
            } finally {client.engine.stopPractice()}
        }
        function test_parallelTunerChoicesStayLocal_data() {
            return [{tag:"attack",defense:false},{tag:"defense",defense:true}]
        }
        function test_parallelTunerChoicesStayLocal(data) {
            try {checkParallelTunerChoices(data)}
            finally {client.engine.stopPractice()}
        }
        function checkParallelTunerChoices(data) {
            const session=client.session
            const r=beginExtraMaterialChoice(90953320)
            compare(r.message,15)
            verify(r.enginePreview===true,JSON.stringify(r))
            compare(r.synchroPlans.length,2)
            const [a,b]=r.synchroPlans
            verify(a[0]!==b[0] && a[1]===b[1])
            tryCompare(item("duelAnimations"),"presentationBusy",false)
            waitForRendering(ui.contentItem)
            const first=item("card-"+a[0]),second=item("card-"+b[0])
            mouseClick(first)
            verify(first.chosen && !second.chosen)
            mouseClick(second)
            verify(!first.chosen && second.chosen)
            verify(!findChild(ui.contentItem,"lockTuner"))
            compare(session.request.serial,r.serial)
            compare(ui.scene.ownExtra.length,1)
            compare(ui.scene.ownGrave.length,1)
            mouseClick(item("card-"+b[1]))
            tryVerify(()=>session.request.message===18,8000)
            verify(client.engine.undoPractice())
            tryVerify(()=>!client.engine.busy && session.request.serial!==undefined,10000)
            compare(session.request.message,15)
            compare(session.request.extraSummonName,r.extraSummonName)
            compare(session.request.enginePreview,true)
            compare(session.request.synchroPlans,r.synchroPlans)
            waitForRendering(ui.contentItem)
            verify(item("card-"+b[1]).selectable,"撤销选材后非调整仍可先选")
            mouseClick(item("card-"+b[1]))
            verify(item("card-"+b[1]).chosen)
            if(captureDirectory) {
                waitForRendering(ui.contentItem)
                grabImage(ui.contentItem).save(captureDirectory+"/undo-non-tuner.png")
            }
            mouseClick(item("card-"+b[0]))
            tryVerify(()=>session.request.message===18,8000)
            const zone=session.request.options[0]
            const cell=item(zone.sequence<5 ? "fieldSlot-0-4-"+zone.sequence : "fieldSlot-extra-"+(zone.sequence-5))
            waitForRendering(ui.contentItem)
            mouseClick(cell)
            tryVerify(()=>session.request.message===19,8000)
            waitForRendering(ui.contentItem)
            const menu=item("positionChoices"), attack=item("positionChoice-1"), defend=item("positionChoice-4")
            verify(menu.visible && !findChild(cell,"diagonalChoice") && !item("responseDialog").visible)
            const preview=item("positionArt-1")
            compare(preview.cardData.code,90953320)
            compare(item("positionArt-4").cardData.code,90953320)
            const chosen=data.defense?defend:attack
            mouseMove(defend,defend.width/2,defend.height/2)
            tryCompare(defend,"hovered",true)
            compare(session.request.message,19)
            if(captureDirectory) {
                if(preview.cardData.image)tryCompare(preview,"artworkReady",true)
                tryCompare(item("duelAnimations"),"presentationBusy",false)
                mouseMove(ui.contentItem,20,20)
                tryCompare(defend,"hovered",false)
                wait(120)
                waitForRendering(ui.contentItem)
                grabImage(ui.contentItem).save(captureDirectory+"/summon-position.png")
                mouseMove(chosen,chosen.width/2,chosen.height/2)
                tryCompare(chosen,"hovered",true)
                wait(120)
                grabImage(ui.contentItem).save(captureDirectory+"/summon-"+data.tag+".png")
            }
            mouseClick(chosen)
            tryVerify(()=>ui.scene.ownExtra.length===0 && ui.scene.ownGrave.length===3,10000)
            verify(ui.scene.ownMonsters.some(c=>c.instance===a[0]))
            verify(ui.scene.ownMonsters.concat(ui.scene.extraMonsters).some(c=>c.code===90953320 && !!c.defensePosition===data.defense))
            verify(ui.scene.ownGrave.some(c=>c.instance===b[0]))
        }
        function test_realBatchMoves_data() {
            return [
                // 练习对手以空手开局，卡组差为 (60-5)-40。20 张以上的批次另测模拟对局。
                {tag:"grass",code:11110587,from:1,to:16,count:15,hand:4},
                {tag:"desires",code:35261759,from:1,to:32,count:10,hand:6},
                {tag:"destruction",code:72892473,from:2,to:16,count:4,hand:4}
            ]
        }
        function test_realBatchMoves(data) {
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome();testDriver.enablePracticeAnimations()
            const session=client.session, moves=[]
            const observe=e=>{
                if(e.kind==="move" && e.from.player===0 && e.from.location===data.from && e.to.location===data.to)
                    moves.push(e)
            }
            session.animationRequested.connect(observe)
            try {
                const cards=[data.code,89631139,89631139,89631139,89631139]
                verify(client.engine.startCustomPractice({main:cards.concat(Array(55).fill(89631139)),extra:[],side:[]},cards))
                tryVerify(()=>!client.engine.busy && session.request.message===11,10000)
                compare(client.scene.ownDeck.length,55)
                compare(client.scene.opponentDeck.length,40)
                if(data.from===2) {
                    // 手札抹杀仍须覆盖双方同时弃牌。通过练习入口给空手对手补足五张。
                    for(let n=1;n<=5;++n) {
                        verify(client.engine.addOpponentHand(89631139))
                        tryVerify(()=>!client.engine.busy && client.scene.opponentHand.length===n)
                    }
                }
                let used=false
                for(let i=0;i<12;++i) {
                    tryVerify(()=>!client.engine.busy && session.request.serial!==undefined,10000)
                    const r=session.request
                    let option=r.options[0]
                    if(r.message===11) {
                        if(used)break
                        option=r.options.find(o=>o.code===data.code && o.action==="发动效果")
                        used=true
                    } else if(r.message===16)option=r.options.find(o=>o.decline)
                    verify(!!option,JSON.stringify(r))
                    verify(session.answer(r.serial,[option.index]))
                }
                compare(session.request.message,11)
                compare(moves.length,data.count)
                verify(moves[moves.length-1].delay>0)
                verify(moves.every(e=>e.delay+e.duration<=467))
                compare(client.scene.ownHand.length,data.hand)
                compare(client.scene.ownGrave.length,1+(data.to===16?data.count:0))
                if(data.to===32)compare(client.scene.ownBanished.length,data.count)
                if(data.from===2)compare(client.scene.opponentGrave.length,5)
            } finally {
                session.animationRequested.disconnect(observe)
                client.engine.stopPractice()
            }
        }
        function test_zBatchMillFrames_data() {
            return [{tag:"normal",count:20},{tag:"stress",count:40}]
        }
        function test_zBatchMillFrames(data) {
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome();testDriver.enablePracticeAnimations()
            const session=client.session,layer=item("duelAnimations"),count=data.count
            const hexByte=n=>("0"+(n&255).toString(16)).slice(-2)
            const le=code=>[0,8,16,24].map(n=>hexByte(code>>>n)).join("")
            const send=hex=>testDriver.sendFixtureMessage(hex)
            // 模拟房间直接发送连续移动，固定不同卡号，避免同一张图反复命中缓存。
            const codes=[10000000,10000010,10000020,10000030,10000040,10000080,10000090,10002346,
                10004783,10012614,10019086,10024317,10026986,10028593,1003028,10032958,
                10035717,1003840,10040267,10045474,1005587,10060427,1006081,10065487,
                10069180,10071151,10080320,10097168,10110717,10113611,10117149,10118318,
                10125011,10131855,10132124,10136446,10140443,10158145,10163855,10178757]
            const oldSize=[ui.width,ui.height]
            ui.width=2560;ui.height=1377
            let start=0,last=0,first=-1,longest=0,changes=0,started=false,landed=false
            const changed=()=>{
                if(!started)started=layer.pileMoves.length===count
                else if(!landed) {
                    ++changes
                    landed=layer.pileMoves.length===0
                }
            }
            const frame=()=>{
                if(!started || last<0)return
                const now=Date.now()
                if(last)longest=Math.max(longest,now-last)
                else first=now-start
                last=landed ? -1 : now
            }
            testDriver.startSideLobby()
            try {
                tryCompare(session,"joined",true)
                testDriver.sideTransition(true)
                send("040005"+le(8000)+le(8000)+"3c000f0028000f00")
                send("2800");send("290400")
                send("5a0005"+le(11110587)+le(89631139).repeat(4))
                tryVerify(()=>client.scene.ownHand.length===5 && !layer.presentationBusy)
                send("32"+le(11110587)+"000200000008020101000000")
                send("46"+le(11110587)+"00080201000802"+le(11110587*16)+"01")
                send("4701");send("4801")
                // 本组单测等发动光效结束，只计飞牌，避免把余光消失当成一张牌落地。
                const markers=item("chainMarkers")
                tryVerify(()=>markers.links[0]?.resolving && !layer.presentationBusy && !layer.activeCount)
                waitForRendering(ui.contentItem)
                layer.pileMovesChanged.connect(changed)
                ui.frameSwapped.connect(frame)
                start=Date.now()
                for(let i=0;i<count;++i)send("32"+le(codes[i])+"0001"+hexByte(54-i)+"080010"+hexByte(i)+"0140000000")
                send("4901");send("4a")
                send("32"+le(11110587)+"000802010010"+hexByte(count)+"0100000000")
                tryVerify(()=>landed && client.scene.ownGrave.length===count+1 && !layer.presentationBusy)
                compare(client.scene.ownDeck.length,55-count)
                compare(client.scene.ownGrave.slice(0,count).map(c=>c.code),codes.slice(0,count))
                // 帧间隔只供同机对比，不以 CI 的软件渲染速度判定成败。
                console.info("BatchMill cards="+count+" firstMs="+first+" maxGapMs="+longest+" updates="+changes)
            } finally {
                ui.frameSwapped.disconnect(frame)
                layer.pileMovesChanged.disconnect(changed)
                session.leave()
                ui.width=oldSize[0];ui.height=oldSize[1]
            }
        }
        function test_zHandActivationAndReveal_data() {
            return [{tag:"own",own:true},{tag:"opponent",own:false}]
        }
        function test_zHandActivationAndReveal(data) {
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const session=client.session,layer=item("duelAnimations")
            const le=code=>[0,8,16,24].map(n=>("0"+((code>>>n)&255).toString(16)).slice(-2)).join("")
            const send=hex=>testDriver.sendFixtureMessage(hex)
            testDriver.startSideLobby()
            try {
                tryCompare(session,"joined",true)
                testDriver.sideTransition(true)
                send("040005"+le(8000)+le(8000)+"22000e0023000f00")
                const p=data.own?"00":"01"
                const shown=19535693
                const cards=()=>data.own?client.scene.ownHand:client.scene.opponentHand
                send("2800");send("290400")
                send("5a"+p+"05"+(data.own?le(6609736)+le(shown)+le(46986414).repeat(3):le(0).repeat(5)))
                tryVerify(()=>cards().length===5 && !layer.presentationBusy)
                waitForRendering(ui.contentItem)
                send("46"+le(6609736)+p+"020000"+p+"0200"+le(6609736*16)+"01")
                tryVerify(()=>!!layer.handActivation)
                const marker=item("chainMarker-1"), hand=item(data.own?"ownHandRow":"opponentHandRow")
                compare(layer.handActivation.card.code,6609736)
                compare(layer.handActivation.duration,400)
                if (data.own) verify(marker.visible && marker.y>item("duelStage").height/2)
                else verify(!marker.visible || marker.link.traceInstance===cards()[0].instance)
                if(!data.own)compare(hand.activationPoint(cards()[1].instance,layer,6609736),null)
                tryVerify(()=>layer.handActivation && layer.handActivation.progress>0.3)
                if(captureDirectory && !data.own)grabImage(ui.contentItem).save(captureDirectory+"/hand-activation.png")
                tryVerify(()=>!layer.presentationBusy)
                send("1f000101"+le(shown)+p+"0201")
                tryVerify(()=>layer.flights.some(f=>f.activationReveal))
                const reveal=layer.flights.find(f=>f.activationReveal)
                const travel=findChild(reveal,"cardFlightTravel")
                travel.pause()
                compare(reveal.duration,data.own?540:620)
                compare(reveal.revealBack,!data.own)
                const flightMs=data.own?70:110, dwellMs=400
                fuzzyCompare(reveal.revealTravel*reveal.duration,flightMs,0.1)
                reveal.progress=(flightMs-5)/reveal.duration
                verify(reveal.displayLift<1)
                for(const ms of [flightMs+1,flightMs+dwellMs-1]) {
                    reveal.progress=ms/reveal.duration
                    compare(reveal.displayLift,1)
                    verify(reveal.showingFinal)
                    compare(reveal.shownBack,0)
                }
                reveal.progress=(flightMs+dwellMs+5)/reveal.duration
                verify(reveal.displayLift<1)
                reveal.progress=0.5
                verify(reveal.showingFinal)
                compare(reveal.presentedCard.cardData.code,shown)
                verify(!reveal.presentedCard.effectActive)
                fuzzyCompare(reveal.pose.center.x,layer.presentationCenter.x,1)
                fuzzyCompare(reveal.pose.center.y,layer.presentationCenter.y,1)
                compare(item("chainMarkers").links.length,1)
                compare(marker.link.code,6609736)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+(data.own?"/own-hand-reveal.png":"/hand-reveal.png"))
                travel.resume()
                if(data.own) {
                    send("4701")
                    tryVerify(()=>!layer.presentationBusy)
                    compare(cards()[1].code,shown)
                    return
                }
                session.handMemory=true
                send("210105"+le(0).repeat(5));send("4701")
                tryVerify(()=>client.scene.opponentHand.some(c=>c.inferred && c.code===shown) && !layer.presentationBusy)
                compare(session.info.chainLinks[0].shownCode,shown)
                verify(!session.info.chainLinks[0].shownInstance)
                for(const c of client.scene.opponentHand)
                    compare(hand.activationPoint(c.instance,layer,6609736),null)
            } finally {
                session.handMemory=false
                session.leave()
            }
        }
        function test_zHandActivationFinishesBeforeInput_data() {
            return [{tag:"chain",code:12266229},{tag:"cost",code:88570003},
                    {tag:"next",code:12266229,next:true},{tag:"opponent",code:12266229,opponent:true},
                    {tag:"reply",code:12266229,opponent:true,next:true}]
        }
        function test_zHandActivationFinishesBeforeInput(data) {
            if(testDriver.practiceDataRoot())
                verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const session=client.session,layer=item("duelAnimations"),oldMode=session.chainMode
            const le=code=>[0,8,16,24].map(n=>("0"+((code>>>n)&255).toString(16)).slice(-2)).join("")
            const send=hex=>testDriver.sendFixtureMessage(hex)
            testDriver.startSideLobby()
            try {
                tryCompare(session,"joined",true)
                testDriver.sideTransition(true)
                session.chainMode=3
                send("040005"+le(8000)+le(8000)+"22000e0023000f00")
                send("2800");send("290400")
                send("5a0003"+le(data.code)+le(53129443)+le(14558127))
                send("5a0102"+le(0).repeat(2))
                tryVerify(()=>client.scene.ownHand.length===3 && client.scene.opponentHand.length===2 && !layer.presentationBusy)
                const first=client.scene.ownHand[0].instance,p=data.opponent?"01":"00"
                testDriver.enablePracticeAnimations()
                send("46"+le(data.code)+p+"020000"+p+"0200"+le(data.code*16)+"01")
                tryVerify(()=>!!layer.handActivation)
                const show=layer.handActivation
                // 停在旧版提前放行的位置，检查两侧大图均保持居中。
                const timeline=findChild(show,"showCardTimeline")
                timeline.pause()
                show.progress=180/show.duration
                compare(show.card.code,data.code)
                compare(show.opponentHand,!!data.opponent)
                fuzzyCompare(show.y+show.height/2,layer.presentationCenter.y,1)
                if(data.code===88570003) {
                    // 王之仆人-黑魔术师选择要展示的魔法卡。
                    send("0f0000010101"+le(53129443)+"00020100")
                } else if(data.next) {
                    send("4701")
                    const source=data.opponent?"00020200000202":"01020000010200"
                    send("46"+le(14558127)+source+le(14558127*16)+"02")
                } else {
                    // 混沌之幻想魔术师发动后询问是否连锁。
                    send("4701")
                    send("10000101"+"00".repeat(10)+le(14558127)+"00020200"+le(0))
                }
                wait(show.duration+50)
                verify(!session.request.serial && layer.handActivation===show && !item("chainQuestion").visible)
                fuzzyCompare(show.y+show.height/2,layer.presentationCenter.y,1)
                timeline.resume()
                if(data.code===88570003) {
                    tryVerify(()=>session.request.message===15)
                } else if(data.next) {
                    tryVerify(()=>layer.flights.some(f=>f.handActivation && f.card.code===14558127))
                    compare(layer.handActivation.card.code,14558127)
                    compare(layer.handActivation.opponentHand,!data.opponent)
                } else {
                    tryVerify(()=>session.request.message===16 && item("chainQuestion").visible)
                }
                compare(client.scene.ownHand[0].instance,first)
                compare(client.scene.opponentHand.length,2)
                verify(!client.scene.opponentHand[1].known,"未公开的手牌仍然隐藏")
                verify(!layer.flights.some(f=>f.handActivation && f.card.code===data.code))
            } finally {
                session.leave()
                session.chainMode=oldMode
            }
        }
        function test_zGraveChainTrace() {
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const session=client.session,oldMode=session.chainMode
            const le=code=>[0,8,16,24].map(n=>("0"+((code>>>n)&255).toString(16)).slice(-2)).join("")
            const send=hex=>testDriver.sendFixtureMessage(hex)
            const witch=le(78010363)
            testDriver.startSideLobby()
            try {
                tryCompare(session,"joined",true)
                testDriver.sideTransition(true)
                session.chainMode=3
                send("040005"+le(8000)+le(8000)+"22000e0023000f00")
                send("2800");send("290400")
                send("32"+le(34755994)+"000000000004050100000000")
                for(let i=0;i<2;++i)send("32"+witch+"0000000000100"+i+"0100000000")
                send("5a0001"+le(14558127))
                const layer=item("duelAnimations")
                tryVerify(()=>client.scene.ownGrave.length===2 && client.scene.ownHand.length===1 && !layer.presentationBusy)
                // 单独运行时可能还在从首页进场，等牌桌到位再比较墓地和连锁起点。
                tryCompare(item("homeTransition"),"entering",false)
                waitForRendering(ui.contentItem)
                const first=client.scene.ownGrave[0].instance
                const originalTop=item("cardPile-0-16").topCard.instance
                verify(originalTop!==first)
                const markers=item("chainMarkers")
                // 非堆顶的黑森林的魔女发动，紧接着服务器询问能否连锁。
                const browser=item("pileTray")
                mouseClick(item("pile-0-16"))
                tryCompare(browser,"visible",true)
                send("46"+witch+"00100000001000"+le(78010363*16)+"01")
                send("4701")
                send("10000101"+"00".repeat(10)+le(14558127)+"00020000"+le(0))
                tryVerify(()=>session.request.message===16)
                const entry=item("chainMarker-1")
                tryVerify(()=>entry.visible && entry.scale===1)
                compare(entry.link.instance,first)
                verify(findChild(item("cardPile-0-16"),"card-"+first).effectActive)
                verify(item("cardPile-0-16").visible)
                compare(item("cardPile-0-16").topCard.instance,first)
                compare(client.scene.ownGrave[0].instance,first)
                const center=markers.poseFor({player:0,location:16,sequence:0}).center
                fuzzyCompare(entry.x+entry.width/2,center.x,1)
                fuzzyCompare(entry.y+entry.height/2,center.y,1)
                verify(!layer.presentationBusy && !layer.transitionBusy)
                verify(!layer.movingInstances.includes(first))
                verify(!item("timingQuestion").visible)
                const prompt=item("chainQuestion")
                verify(prompt.visible)
                compare(item("chainQuestionSource").color,Qt.color(Theme.own))
                verify(item("chainQuestionSource").text.startsWith("「"+client.cardInfo(78010363).name+"」"))
                compare(item("chainQuestionText").text,"是否连锁？")
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/witch-marker.png")
                const decline=item("chainDecline")
                mouseClick(item("chainYes"))
                verify(!prompt.visible && session.request.message===16)
                mouseClick(entry,entry.width/2,entry.height/2,Qt.RightButton)
                tryCompare(prompt,"visible",true)
                mouseClick(decline)
                tryVerify(()=>session.request.serial===undefined)
                verify(entry.visible)
                // 灰流丽的手牌效果没有设置描述号，沿用脚本实际发送的 0。
                send("46"+le(14558127)+"00020000000200"+le(0)+"02")
                send("4702")
                tryVerify(()=>!!findChild(markers,"chainMarker-2"))
                const next=item("chainMarker-2")
                compare(next.link.instance,client.scene.ownHand[0].instance)
                const hand=findChild(item("ownHandRow"),"card-"+next.link.instance)
                const handCenter=()=>hand.mapToItem(markers,hand.width/2,hand.height/2)
                verify(item("presentedCard").visible)
                tryVerify(()=>next.scale===1 && next.opacity===1)
                fuzzyCompare(next.x+next.width/2,handCenter().x,1)
                fuzzyCompare(next.y+next.height/2,handCenter().y,1)
                verify(entry.visible)
                send("10000101"+"00".repeat(10)+witch+"00100000"+le(0))
                tryVerify(()=>session.request.message===16)
                const name=item("chainQuestionSource")
                compare(name.color,Qt.color(Theme.own))
                compare(name.plain,"「"+client.cardInfo(14558127).name+"」的效果发动")
                verify(!name.text.includes("①"))
                mouseMove(entry,entry.width/2,entry.height/2)
                tryCompare(markers,"hoveredNumber",1)
                verify(name.text.startsWith("「"+client.cardInfo(14558127).name+"」"))
                mouseMove(name,name.width/2,name.height/2)
                tryCompare(markers,"hoveredNumber",0)
                verify(!name.font.underline)
                tryVerify(()=>client.detail.code===14558127,5000,"离开环号后继续跟随当前环")
                tryVerify(()=>item("cardInformationPanel").highlight?.text.startsWith("①"))
                waitForRendering(ui.contentItem)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/second-chain.png")
                mouseClick(name,name.width/2,name.height/2,Qt.RightButton)
                tryVerify(()=>session.request.serial===undefined)
                // 第二环的灰流丽从手牌送墓后，两个环号都应留在墓地并且互不遮挡。
                send("32"+le(14558127)+"000200010010020100000000")
                tryVerify(()=>next.link.traceZone?.location===16 && !layer.presentationBusy)
                mouseClick(item("pile-0-16"))
                tryVerify(()=>browser.visible && browser.cards.length===3)
                verify(findChild(browser,"pileChainMarker-1") && findChild(browser,"pileChainMarker-2"))
                compare(entry.peers.length,2)
                verify(entry.visible && next.visible && Math.abs(entry.y-next.y)>entry.height)
                fuzzyCompare(next.x,entry.x,1)
                if(captureDirectory){wait(120);grabImage(ui.contentItem).save(captureDirectory+"/grave-two-links.png")}
                send("4802");send("4902")
                tryVerify(()=>!next.visible && entry.visible && entry.peers.length===1)
                send("32"+le(14558127)+"001002010020000100000000")
                tryVerify(()=>client.scene.ownGrave.length===2 && !layer.presentationBusy)
                browser.close()
                send("4801")
                tryVerify(()=>session.info.chainLinks[0]?.resolving)
                compare(item("cardPile-0-16").topCard.instance,first)
                // 处理途中入墓的卡盖住发动卡，移走后仍能看到尚未处理完的发动卡。
                const arrival=le(53129443)
                send("32"+arrival+"000000000010020100000000")
                tryVerify(()=>item("cardPile-0-16").topCard.code===53129443)
                compare(item("pile-0-16").cards.map(c=>c.instance),[originalTop,first,client.scene.ownGrave[2].instance])
                if(captureDirectory) {
                    waitForRendering(ui.contentItem)
                    grabImage(ui.contentItem).save(captureDirectory+"/grave-arrival-live.png")
                }
                send("32"+arrival+"001002010020000100000000")
                tryVerify(()=>item("cardPile-0-16").topCard.instance===first)
                send("4901")
                tryVerify(()=>item("cardPile-0-16").topCard.instance===originalTop)
                send("4a")
            } finally {
                session.chainMode=oldMode
                session.leave()
            }
        }
        function test_zRespondToOpponentFromHand() {
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const session=client.session,oldMode=session.chainMode
            const le=code=>[0,8,16,24].map(n=>("0"+((code>>>n)&255).toString(16)).slice(-2)).join("")
            const send=hex=>testDriver.sendFixtureMessage(hex)
            testDriver.startSideLobby()
            try {
                tryCompare(session,"joined",true)
                testDriver.sideTransition(true)
                session.chainMode=3
                send("040005"+le(8000)+le(8000)+"22000e0023000f00")
                send("2800");send("290400")
                send("5a0101"+le(0));send("5a0001"+le(14558127))
                tryVerify(()=>client.scene.ownHand.length===1 && !item("homeTransition").entering)
                send("46"+le(23434538)+"01020000010200"+le(23434538*16)+"01")
                send("4701")
                send("10000101"+"00".repeat(10)+le(14558127)+"00020000"+le(0))
                tryVerify(()=>session.request.message===16 && !item("duelAnimations").presentationBusy)
                compare(item("chainQuestionSource").color,Qt.color(Theme.opponent))
                compare(item("chainQuestionSource").plain,"「"+client.cardInfo(23434538).name+"」的效果发动")
                verify(!item("timingQuestion").visible)
                compare(item("chainQuestionText").text,"是否连锁？")
                const card=findChild(item("ownHandRow"),"card-"+client.scene.ownHand[0].instance)
                verify(card.activatable)
                verify(item("chainQuestion").visible)
                waitForRendering(ui.contentItem)
                if(captureDirectory) {
                    mouseMove(item("centerOverlay"),12,120)
                    waitForRendering(ui.contentItem)
                    grabImage(ui.contentItem).save(captureDirectory+"/opponent-response.png")
                }
                const control=item("duelInteraction"), serial=session.request.serial
                mouseClick(card)
                tryCompare(control.menu,"opened",true)
                verify(!item("chainQuestion").visible && session.request.serial===serial)
                const shortcut=control.menuOptions[0].index
                mouseClick(item("duelStage"),36,50)
                tryCompare(control.menu,"visible",false)
                verify(!item("chainQuestion").visible)
                control.cancelOrFinish()
                tryCompare(item("chainQuestion"),"visible",true)
                mouseClick(item("chainYes"))
                verify(!item("chainQuestion").visible && session.request.message===16)
                mouseClick(card)
                compare(session.request.serial,serial)
                tryCompare(control.menu,"opened",true)
                compare(control.menuOptions.length,1)
                compare(control.menuOptions[0].index,shortcut)
                const activate=findChild(control.menu.contentItem,"cardAction-0")
                compare(activate.actionText,"发动效果")
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/chain-action-menu.png")
                mouseClick(activate)
                tryVerify(()=>session.request.serial===undefined)
            } finally {
                session.chainMode=oldMode
                session.leave()
            }
        }
        function test_zGalaxyWizardActivation() {
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const session=client.session, control=item("duelInteraction")
            const wizard=98555327, dragon=93717133
            const deck={main:[wizard,dragon].concat(Array(38).fill(89631139)),extra:[],side:[]}
            verify(client.engine.startCustomPractice(deck,[wizard]))
            try {
                let summoned=false
                for(let step=0;step<12;++step) {
                    tryVerify(()=>!client.engine.busy && session.request.serial!==undefined,10000)
                    const r=session.request
                    if(r.message===11 && summoned)break
                    const option=r.message===11 ? r.options.find(o=>o.code===wizard && o.action==="通常召唤")
                        : r.message===16 ? r.options.find(o=>o.decline) : r.options[0]
                    verify(!!option)
                    if(r.message===11)summoned=true
                    verify(session.answer(r.serial,[option.index]))
                }
                tryCompare(item("duelAnimations"),"presentationBusy",false)
                const r=session.request
                compare(r.message,11)
                const effects=r.options.filter(o=>o.code===wizard && o.action==="发动效果")
                compare(effects.length,2)
                waitForRendering(ui.contentItem)
                mouseClick(item("card-"+effects[0].instance))
                tryCompare(control.menu,"opened",true)
                compare(control.menuOptions.filter(o=>o.action==="发动效果").length,1)
                mouseClick(findChild(control.menu.contentItem,"cardAction-"+effects[0].index))
                const dialog=control.effectDialog
                tryCompare(dialog,"opened",true)
                compare(session.request.serial,r.serial)
                // 银河魔导师的第二个效果是检索，简述文字随卡库版本变化。
                const target=effects.find(o=>o.descriptionId===wizard*16+1)
                verify(!!target)
                const search=dialog.request.options.findIndex(o=>o.index===target.index)
                verify(search>=0)
                if(target.description)compare(dialog.request.options[search].label,target.description.trim())
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/galaxy-wizard-options.png")
                mouseClick(ui.contentItem,180,520,Qt.RightButton)
                tryCompare(control.menu,"opened",true)
                compare(session.request.serial,r.serial)
                mouseClick(findChild(control.menu.contentItem,"cardAction-"+effects[0].index))
                tryCompare(dialog,"opened",true)
                mouseClick(findChild(dialog.contentItem,"responseOption-"+search))
                tryVerify(()=>session.request.message===15,10000)
                verify(session.request.options.some(o=>o.code===dragon))
            } finally {client.engine.stopPractice()}
        }
        function test_voidFeastLevelSum() {
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const session=client.session,control=item("duelInteraction"),tray=control.gallery
            // 王家的神殿让盖放的狂宴当回合发动，手里另一张狂宴支付费用。
            const temple=29762407,feast=31548814,hand=[temple,feast,feast]
            const two=26034577,three=52038272,four=89423971,five=25811989,six=96055137,eight=88301393,nine=23440231
            const main=hand.concat([two,three,four,five,six,eight,nine],Array(30).fill(89631139))
            verify(client.engine.startCustomPractice({main,extra:[],side:[]},hand))
            try {
                const commands=[[temple,"发动效果"],[feast,"盖放魔陷"],[feast,"发动效果"]]
                function ready() {
                    tryVerify(()=>!client.engine.busy && session.request.serial!==undefined,10000)
                    return session.request
                }
                for(let step=0;step<16;++step) {
                    const r=ready()
                    if(r.message===23)break
                    let option=r.options[0]
                    if(r.message===11) {
                        verify(commands.length>0,JSON.stringify(r))
                        const [code,action]=commands.shift()
                        option=r.options.find(o=>o.code===code && o.action===action)
                    } else if(r.message===16)option=r.options.find(o=>o.decline)
                    verify(!!option,JSON.stringify(r))
                    verify(session.answer(r.serial,[option.index]))
                }
                const request=ready()
                compare(request.message,23)
                tryCompare(tray,"opened",true)
                tryCompare(item("homeTransition"),"moving",false)
                tryCompare(item("duelAnimations"),"presentationBusy",false)
                const candidates=()=>tray.entries.map(o=>o.code).sort()
                function pick(code) {
                    waitForRendering(ui.contentItem)
                    const id=request.options.find(o=>o.code===code).index
                    const tile=findChild(tray,"galleryCard-"+id)
                    verify(tile && tile.visible && tile.enabled,String(code))
                    mouseClick(tile)
                }
                pick(six)
                compare(control.selected.length,1)
                if(captureDirectory) {
                    mouseMove(ui.contentItem,20,20)
                    waitForRendering(ui.contentItem)
                    const w=ui.width,h=ui.height
                    for(const [width,height] of [[1440,940],[1100,760]]) {
                        ui.width=width;ui.height=height
                        wait(350)
                        waitForRendering(ui.contentItem)
                        grabImage(ui.contentItem).save(captureDirectory+"/void-feast-six-"+width+".png")
                    }
                    ui.width=w;ui.height=h
                }
                compare(candidates(),[six,two].sort(),"已选六星后只剩二星可补足")
                pick(six)
                compare(control.selected,[])
                // 四星没有另一张四星，也没有两张二星，撤选后同样不能凑齐。
                compare(candidates(),[two,three,five,six,eight].sort())
                pick(five)
                compare(candidates(),[five,three].sort())
                pick(three)
                for(let step=0;step<6;++step) {
                    const r=ready()
                    if(r.message===11)break
                    verify(r.message===18 || r.message===19,JSON.stringify(r))
                    verify(session.answer(r.serial,[r.options[0].index]))
                }
                tryVerify(()=>session.request.message===11,10000)
                compare(ui.scene.ownMonsters.filter(c=>c.code).map(c=>c.code).sort(),[five,three].sort())
            } finally {client.engine.stopPractice()}
        }
        function test_zSummonPreviewCanCancel() {
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const session=client.session,control=item("duelInteraction")
            const cards=[58143852,89631139,89631139]
            verify(client.engine.startCustomPractice({main:cards.concat(Array(37).fill(89631139)),extra:[],side:[]},cards))
            try {
                function begin() {
                    tryVerify(()=>!client.engine.busy && session.request.message===11,10000)
                    tryCompare(item("duelAnimations"),"presentationBusy",false)
                    waitForRendering(ui.contentItem)
                    const r=session.request,option=r.options.find(o=>o.handSummon)
                    verify(!!option,JSON.stringify(r))
                    mouseClick(item("card-"+option.instance))
                    tryCompare(control.menu,"opened",true)
                    mouseClick(findChild(control.menu.contentItem,"cardAction-"+option.index))
                    tryVerify(()=>session.request.summonPreview===true,5000)
                    compare(session.request.options.length,2)
                    tryCompare(control.menu,"visible",false)
                    const cancel=item("directCancel")
                    tryCompare(cancel,"visible",true)
                    tryCompare(cancel,"enabled",true)
                    waitForRendering(ui.contentItem)
                }
                begin()
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/summon-preview.png")
                mouseClick(ui.contentItem,180,520,Qt.RightButton)
                tryVerify(()=>session.request.message===11)
                verify(!client.engine.canUndo)
                begin()
                mouseClick(item("directCancel"))
                tryVerify(()=>session.request.message===11)
                verify(!client.engine.canUndo)
                begin()
                mouseClick(item("card-"+session.request.options[1].instance))
                tryVerify(()=>session.request.message===18,10000)
                verify(client.engine.canUndo)
            } finally {client.engine.stopPractice()}
        }
        function test_zMonsterSetCancelBeforePlacement() {
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const session=client.session,control=item("duelInteraction")
            const cards=[9742784,46130346]
            verify(client.engine.startCustomPractice({main:cards.concat(Array(38).fill(89631139)),extra:[],side:[]},cards))
            try {
                function ready(){
                    tryVerify(()=>!client.engine.busy && session.request.serial!==undefined,10000)
                    tryCompare(item("duelAnimations"),"presentationBusy",false)
                    waitForRendering(ui.contentItem)
                }
                function idle(){
                    ready()
                    for(let step=0;step<12 && session.request.message!==11;++step) {
                        const r=session.request
                        verify(r.message!==18,"预选成功后不能重复询问区域")
                        const option=r.message===16?r.options.find(o=>o.decline):r.options[0]
                        verify(session.answer(r.serial,[option.index]))
                        ready()
                    }
                    compare(session.request.message,11)
                }
                function begin(action) {
                    const r=session.request
                    const option=r.options.find(o=>o.action===action)
                    verify(!!option,action)
                    mouseClick(item("card-"+option.instance))
                    tryCompare(control.menu,"opened",true)
                    const choice=findChild(control.menu.contentItem,"cardAction-"+option.index)
                    verify(!!choice)
                    mouseClick(choice)
                    tryCompare(control.menu,"visible",false)
                    ready()
                    verify(control.placeRequest && session.request.cancelable,action)
                }
                idle()
                for(const action of ["发动效果","通常召唤","盖放怪兽","盖放魔陷","盖放怪兽"]) {
                    begin(action)
                    if(captureDirectory && action==="发动效果")grabImage(ui.contentItem).save(captureDirectory+"/spell-activation.png")
                    if(captureDirectory && action==="盖放怪兽")grabImage(ui.contentItem).save(captureDirectory+"/monster-set.png")
                    mouseClick(ui.contentItem,180,520,Qt.RightButton)
                    idle()
                    verify(session.request.options.some(o=>o.action==="通常召唤" && o.code===cards[0]))
                }
                for(const action of ["发动效果","盖放怪兽"]) {
                    begin(action)
                    mouseClick(item("directCancel"))
                    idle()
                }
                begin("发动效果")
                const spell=control.playField.pointFor({player:0,location:8,sequence:2,position:1},ui.contentItem)
                mouseClick(ui.contentItem,(spell.corners[0].x+spell.corners[2].x)/2,(spell.corners[0].y+spell.corners[2].y)/2)
                idle()
                compare(ui.scene.ownGrave[0].code,cards[1])
                verify(client.engine.undoPractice())
                verify(client.engine.busy)
                compare(item("duelStatusText").text,"")
                for (const action of item("duelActionRow").children)
                    verify(action.text !== "取消加载")
                idle()
                verify(session.request.options.some(o=>o.action==="发动效果" && o.code===cards[1]))
                begin("盖放怪兽")
                const pos=control.playField.pointFor({player:0,location:4,sequence:3,position:8},ui.contentItem)
                mouseClick(ui.contentItem,(pos.corners[0].x+pos.corners[2].x)/2,(pos.corners[0].y+pos.corners[2].y)/2)
                idle()
                compare(ui.scene.ownMonsters[3].code,cards[0])
                verify(ui.scene.ownMonsters[3].faceDown)
                verify(client.engine.undoPractice())
                idle()
                verify(session.request.options.some(o=>o.action==="盖放怪兽" && o.code===cards[0]))
            } finally {client.engine.stopPractice()}
        }
        function test_zReselectExtraMonster() {
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const session=client.session,control=item("duelInteraction")
            // 光子斩击者 + 喷气同调士，同时满足馆长和废品增速者的条件。
            const cards=[65367484,9742784],extra=[90953320,77075360]
            verify(client.engine.startCustomPractice({main:cards.concat(Array(38).fill(89631139)),extra,side:[]},cards))
            function ready(){
                tryVerify(()=>!client.engine.busy && session.request.serial!==undefined,10000)
                tryCompare(item("duelAnimations"),"presentationBusy",false)
                waitForRendering(ui.contentItem)
            }
            function chooseExtra(code) {
                tryCompare(control.pileView,"opened",true)
                const index=ui.scene.ownExtra.findIndex(c=>c.code===code)
                const tile=findChild(control.pileView.contentItem,"extraDeckCard-"+index)
                verify(tile && tile.enabled)
                mouseClick(tile)
                tryVerify(()=>session.request.message===15,8000)
                ready()
                verify(control.reselectable && control.previewing,JSON.stringify(session.request))
                compare(session.request.extraSummonName,client.cardInfo(code).name)
            }
            let cmd=0
            for(let step=0;step<16;++step) {
                ready()
                const r=session.request
                if(r.message===11 && cmd===2)break
                let option=r.options[0]
                if(r.message===11) {
                    option=r.options.find(o=>o.code===cards[cmd] && o.action===(cmd===0?"特殊召唤":"通常召唤"))
                    ++cmd
                } else if(r.message===16)option=r.options.find(o=>o.decline)
                verify(!!option,JSON.stringify(r))
                verify(session.answer(r.serial,[option.index]))
            }
            compare(cmd,2)
            control.activateZone(0,64)
            chooseExtra(90953320)
            mouseClick(ui.contentItem,180,520,Qt.RightButton)
            tryVerify(()=>session.request.message===11,8000)
            ready()
            verify(!control.pileView.visible,"右键取消应直接回到场地")
            control.activateZone(0,64)
            chooseExtra(90953320)
            const ids=session.request.synchroPlans[0]
            const tuner=item("card-"+ids[0]),other=item("card-"+ids[1])
            compare(item("timingQuestion").text,"选择同调素材")
            verify(tuner.selectable && other.selectable)
            mouseClick(tuner)
            tryVerify(()=>tuner.chosen && other.selectable)
            const serial=session.request.serial
            mouseClick(tuner)
            tryVerify(()=>!tuner.chosen && other.selectable)
            compare(session.request.serial,serial)
            mouseClick(tuner)
            waitForRendering(ui.contentItem)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/material-draft.png")
            compare(item("directCancel").text,"取消")
            mouseClick(item("directCancel"))
            tryVerify(()=>session.request.message===11,8000)
            ready()
            verify(!control.pileView.visible,"取消召唤应直接回到场地")
            control.activateZone(0,64)
            chooseExtra(77075360)
            compare(control.materialDraft,[])
            const finalIds=session.request.synchroPlans[0]
            mouseClick(item("card-"+finalIds[1]))
            verify(item("card-"+finalIds[1]).chosen && item("card-"+finalIds[0]).selectable)
            compare(item("timingQuestion").text,"选择同调素材")
            waitForRendering(ui.contentItem)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/non-tuner-first.png")
            mouseClick(item("card-"+finalIds[0]))
            for(let step=0;step<5;++step) {
                ready()
                if(ui.scene.ownExtra.length===1)break
                const r=session.request
                verify(r.message===18 || r.message===19,JSON.stringify(r))
                verify(session.answer(r.serial,[r.options[0].index]))
            }
            tryVerify(()=>ui.scene.ownExtra.length===1)
            compare(ui.scene.ownExtra[0].code,90953320)
            compare(ui.scene.ownGrave.length,2)
            verify(ui.scene.ownMonsters.concat(ui.scene.extraMonsters).some(c=>c.code===77075360))
            client.engine.stopPractice()
        }
        function test_zzSynchroNameAcrossMaterialSteps() {
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const session=client.session
            const send=hex=>testDriver.sendFixtureMessage(hex)
            const le=code=>[0,8,16,24].map(n=>("0"+((code>>>n)&255).toString(16)).slice(-2)).join("")
            const field=[93192592,46057733,79606837]
            const card=i=>le(field[i])+"00040"+i+"00"
            const tile=i=>item("card-"+ui.scene.ownMonsters[i].instance)
            const command=id=>"0b000001"+le(id)+"00400000000000000000"
            function start(id) {
                send(command(id))
                tryVerify(()=>session.request.message===11)
                verify(session.answer(session.request.serial,[0]))
            }
            function pick(available,selected,expected,finish=false,hint=512) {
                if(hint)send("020300"+le(hint))
                const group=indices=>"0"+indices.length+indices.map(card).join("")
                send("1a00"+(finish?"0100":"0001")+"0103"+group(available)+group(selected))
                tryVerify(()=>session.request.message===26)
                tryCompare(item("duelAnimations"),"presentationBusy",false)
                waitForRendering(ui.contentItem)
                compare(item("timingContext").text,expected)
                compare(item("timingContext").visible,!!expected)
                compare(item("directCancel").text,finish?"完成":"取消")
            }
            testDriver.startSideLobby()
            try {
                tryCompare(session,"joined",true)
                testDriver.sideTransition(true)
                send("040005"+le(8000)+le(8000)+"0b00010028000f00")
                field.forEach((code,i)=>send("32"+le(code)+"0000000000040"+i+"0100000000"))
                send("2800");send("290400")
                const name=client.cardInfo(4891376).name
                start(4891376)
                pick([0,1],[],name)
                mouseClick(tile(1))
                tryVerify(()=>session.request.serial===undefined)
                pick([2,0],[1],name)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/synchro-name.png")
                mouseClick(ui.contentItem,180,520,Qt.RightButton)
                tryVerify(()=>session.request.serial===undefined)
                pick([0,1],[],name)
                mouseClick(tile(0))
                tryVerify(()=>session.request.serial===undefined)
                pick([1,2],[0],name,true,0)
                mouseClick(item("directCancel"))
                tryVerify(()=>session.request.serial===undefined)
                pick([1,2],[],"")
                mouseClick(item("directCancel"))
                tryVerify(()=>session.request.serial===undefined)
                start(77075360)
                pick([0,1],[],client.cardInfo(77075360).name)
                mouseClick(tile(1))
                tryVerify(()=>session.request.serial===undefined)
                pick([1,2],[0],"")
            } finally {session.leave()}
        }
        function test_zzSearchShowsSharedSummonUse() {
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const session=client.session,ctl=item("duelInteraction"),panel=item("cardInformationPanel")
            testDriver.startSideLobby()
            try {
                tryCompare(session,"joined",true)
                testDriver.sideTransition(true)
                // 曲奇饼猫按①从手卡特殊召唤成功，本回合再检索双方卡组里的同名卡。
                for(const msg of ["040005401f0000401f000028000f0028000f00","2800","290400","5a0001c3f61904",
                    "32c3f619040002000a0004000100080000","3ec3f6190400040001","3f",
                    "0f0001010102c3f6190400010000c3f6190401010000"])testDriver.sendFixtureMessage(msg)
                tryCompare(ctl.gallery,"opened",true,8000)
                tryCompare(item("homeTransition"),"moving",false)
                tryCompare(item("duelAnimations"),"presentationBusy",false)
                waitForRendering(ui.contentItem)
                const hover=i=>{
                    const tile=findChild(ctl.gallery,"galleryCard-"+i)
                    mouseMove(tile,tile.width/3,tile.height/2)
                    tryVerify(()=>client.detail.code===68810435 && client.detail.effectPlayer===i)
                }
                hover(0)
                tryVerify(()=>panel.visibleUsedSpans.length===1)
                verify(panel.visibleUsedSpans[0].text.startsWith("①"))
                const mark="usedEffect-"+panel.plainText.indexOf("①：")
                tryVerify(()=>!!findChild(panel,mark))
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/cookie-search.png")
                hover(1)
                compare(panel.visibleUsedSpans.length,0)
                tryVerify(()=>!findChild(panel,mark))
                hover(0)
                tryVerify(()=>!!findChild(panel,mark))
            } finally {session.leave()}
        }
        function test_zzMaterialCandidateFiltering_data() {
            return [{tag:"at-least",tribute:false},{tag:"tribute",tribute:true}]
        }
        function test_zzMaterialCandidateFiltering(data) {
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const session=client.session,ctl=item("duelInteraction"),tray=ctl.gallery
            const send=hex=>testDriver.sendFixtureMessage(hex)
            const hexByte=n=>("0"+n.toString(16)).slice(-2)
            const le=n=>[0,8,16,24].map(k=>hexByte((n>>>k)&255)).join("")
            const codes=[96055137,26034577,52038272,88301393,23440231]
            testDriver.startSideLobby()
            try {
                tryCompare(session,"joined",true)
                testDriver.sideTransition(true)
                send("040005401f0000401f000028000f0028000f00")
                send("2800");send("290400")
                if(data.tribute) {
                    // 扩展协议样例：解放值为 1、1、3，要求合计 4。两张普通素材不能同时选。
                    for(let i=0;i<3;++i)send("32"+le(codes[i])+"000000000004"+hexByte(i)+"0100000000")
                    send("140001040403"+[1,1,3].map((v,i)=>le(codes[i])+"0004"+hexByte(i)+hexByte(v)).join(""))
                } else {
                    send("1701000800000000000005"+[6,2,3,8,9].map((v,i)=>le(codes[i])+"0001"+hexByte(i)+le(v)).join(""))
                }
                tryVerify(()=>session.request.message===(data.tribute?20:23))
                tryCompare(item("homeTransition"),"moving",false)
                tryCompare(item("duelAnimations"),"presentationBusy",false)
                const tile=i=>data.tribute ? item("card-"+ui.scene.ownMonsters[i].instance) : findChild(tray,"galleryCard-"+i)
                function pick(i) {waitForRendering(ui.contentItem);mouseClick(tile(i))}
                const indices=()=>(data.tribute ? ctl.options : tray.entries).map(o=>o.index)
                const initial=indices()
                pick(0)
                compare(ctl.selected,[0])
                if(captureDirectory) {
                    mouseMove(ui.contentItem,20,20)
                    wait(250)
                    grabImage(ui.contentItem).save(captureDirectory+"/material-"+data.tag+".png")
                }
                compare(indices(),data.tribute?[0,2]:[0,1,2])
                if(data.tribute)verify(!tile(1).selectable && tile(2).selectable)
                else compare(findChild(tray,"galleryCard-3"),null)
                mouseClick(ui.contentItem,60,520,Qt.RightButton)
                compare(ctl.selected,[])
                compare(indices(),initial)
                pick(0)
                pick(2)
                tryVerify(()=>session.request.serial===undefined)
                if(data.tribute) {
                    // 实际双解放既能单独确认，又能按一只继续选。
                    send("140001020203"+[2,1,1].map((v,i)=>le(codes[i])+"0004"+hexByte(i)+hexByte(v)).join(""))
                    tryVerify(()=>session.request.message===20 && tile(0).selectable)
                    pick(0)
                    verify(ctl.canFinishEarly)
                    compare(indices(),[0,1,2])
                    pick(1)
                } else {
                    // 必选卡已经满足下限，不应弹出一个没有可选卡的列表。
                    packets.clear()
                    send("17010008000000000001"+le(codes[3])+"000103"+le(8)+"01"+le(codes[0])+"000100"+le(6))
                    tryCompare(packets,"count",1)
                    compare(packets.signalArguments[0][0],1)
                }
                tryVerify(()=>session.request.serial===undefined)
            } finally {session.leave()}
        }
        function test_zzSynchroWithYummyTuners() {
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const session=client.session,control=item("duelInteraction")
            testDriver.startSideLobby()
            tryCompare(session,"joined",true)
            testDriver.sideTransition(true)
            function le(code) {
                let bytes=""
                for(let i=0;i<4;++i)bytes+=("0"+((code>>>(8*i))&255).toString(16)).slice(-2)
                return bytes
            }
            const send=hex=>testDriver.sendFixtureMessage(hex)
            send("040005"+le(8000)+le(8000)+"0b00010028000f00")
            // 棒棒糖猫和奶油蛋糕杯猫两只二星奖品，以及棉花糖猫、奶油蛋糕杯猫两只一星非调整。
            const field=[93192592,0,31603289,10966439,31425736]
            field.forEach((code,i)=>{
                if(code)send("32"+le(code)+"0000000000040"+i+(i===0?"01":"04")+"00000000")
            })
            send("2800");send("290400")
            const command="0b000001"+le(46057733)+"00400000000000000000"
            send(command)
            tryVerify(()=>session.request.message===11,8000)
            verify(session.answer(session.request.serial,[0]))
            send("020300"+le(512))
            send("0f0001010102"+le(field[0])+"00040000"+le(field[2])+"00040200")
            tryVerify(()=>session.request.message===15,8000)
            tryCompare(item("duelAnimations"),"presentationBusy",false)
            waitForRendering(ui.contentItem)
            const serial=session.request.serial
            const tile=i=>item("card-"+ui.scene.ownMonsters[i].instance)
            mouseClick(tile(2))
            compare(session.request.serial,serial,"点调整不应立即提交给引擎")
            verify(tile(2).chosen && tile(3).selectable && tile(4).selectable)
            verify(session.request.enginePreview===true,"联机模拟应调用独立本地引擎")
            compare(session.request.synchroPlans.length,4)
            compare(item("directCancel").text,"取消")
            verify(!item("directCancel").rightClick,"右键此时只撤回调整")
            verify(findChild(item("directCancel"),"rightClickHint").visible,"撤回调整时保留右键图标")
            waitForRendering(ui.contentItem)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/yummy-tuners.png")
            mouseClick(tile(2))
            verify(!tile(2).chosen && tile(3).selectable)
            mouseClick(tile(2));mouseClick(tile(0))
            verify(tile(0).chosen && !tile(2).chosen)
            compare(session.request.serial,serial)
            mouseClick(ui.contentItem,180,520,Qt.RightButton)
            compare(session.request.serial,serial)
            compare(control.materialDraft,[])
            verify(!tile(0).chosen && tile(2).selectable)
            mouseClick(ui.contentItem,180,520,Qt.RightButton)
            tryVerify(()=>session.request.serial===undefined)
            send(command)
            tryVerify(()=>session.request.message===11)
            waitForRendering(ui.contentItem)
            verify(!control.pileView.visible)
            compare(control.materialDraft,[])
            // 正常点齐素材。服务器改变素材贡献时，应交回选材，不能替玩家换卡。
            verify(session.answer(session.request.serial,[0]))
            send("020300"+le(512))
            send("0f0001010102"+le(field[0])+"00040000"+le(field[2])+"00040200")
            tryVerify(()=>session.request.message===15)
            waitForRendering(ui.contentItem)
            mouseClick(tile(3))
            waitForRendering(ui.contentItem)
            verify(!findChild(ui.contentItem,"lockTuner"))
            compare(control.materialDraft,[ui.scene.ownMonsters[3].instance])
            verify(tile(0).selectable && tile(2).selectable && !tile(4).selectable)
            mouseClick(tile(2))
            tryVerify(()=>session.request.serial===undefined)
            const sum="170000"+le(3)+"010201"+le(field[2])+"000402"+le(2)
                +"02"+le(field[4])+"000404"+le(1)+le(field[3])+"000403"+le(2)
            send("020300"+le(512));send(sum)
            tryVerify(()=>session.request.message===23)
            compare(session.request.title,"选择同调素材")
            compare(item("timingQuestion").text,"选择同调素材")
            compare(item("turnSignal").context,"")
            verify(session.sumSelectionValid(session.request.serial,[0]))
            verify(!session.sumSelectionValid(session.request.serial,[1]))
            verify(!session.sumSelectionValid(session.request.serial,[0,1]))
            waitForRendering(ui.contentItem)
            verify(tile(4).selectable && !tile(3).selectable,"场上只亮起能和必选调整凑齐 3 星的素材")
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/yummy-sum.png")
            send(sum)
            tryVerify(()=>session.request.title.includes("合计等于 3"))
            session.leave()
        }
    }
}
