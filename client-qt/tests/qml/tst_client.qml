import QtQuick
import QtQuick.Controls
import QtTest
import "../../qml" as App
import "../../qml/CardGeometry.js" as Geometry
import "../../qml/AttackEffects.js" as AttackEffects
import "../../qml/Theme.js" as Theme
import "../../qml/EffectText.js" as EffectText

Item {
    width: 1
    height: 1
    App.Main { id: ui; width: 1100; height: 760; avatarLookupEnabled: false }
    Component {
        id: cachedCard
        App.DeckThumbnail {
            required property var client
            width: 95
            height: 136
        }
    }
    Component { id: translationPanel; App.CardInformationPanel { width:310; height:690; inSidebar:true; stacked:true; card:({}) } }
    Component { id: playerHudComponent; App.DuelStatusPanel { width: 280; avatarLookupEnabled: false } }
    Component { id: playerHudBackdrop; Rectangle { color: Theme.canvas; z: 300 } }
    Component { id: responseComponent; App.ResponseDialog {} }
    Component { id: pileBadge; App.MetricBadge { onSleeve:true; textObjectName:"total" } }
    Component { id: avatarComponent; App.AccountAvatar { width: 58; height: 58 } }
    Component {
        id: waitingExporter
        QtObject {
            property bool busy: false
            property var pendingPortraits: []
            property var received: ({})
            property int progress: 0
            property string error: ""
            property string folder: ""
            property string savedPath: ""
            function clearError() {}
            function start(first,last,rate,chat,images,observers,waitForPortraits) {
                received={}
                pendingPortraits=waitForPortraits ? ["first","second"] : []
                busy=true
            }
            function cancel() { busy=false;pendingPortraits=[] }
            function providePortrait(slot,name,png) {
                received[name]=png
                const next=pendingPortraits.slice()
                next[slot]=""
                pendingPortraits=next.some(n=>!!n) ? next : []
            }
        }
    }
    Component { id: ratingComponent; App.AccountRating {} }
    QtObject {
        id: ratedAccount
        property bool arenaDuel: true
        property bool loggedIn: true
        property string username: "settling"
        signal matchFinished()
    }
    Component { id: timingComponent; App.TimingControls { session: testSession } }
    Component { id: promptComponent; App.FieldPrompt { maximumWidth: 164; uiScale: 0.85; horizontalAlignment: Text.AlignLeft } }
    Component { id: chatMessageComponent; App.ChatMessage {} }
    Component { id: temporaryBinding; Binding {} }
    Component { id: statusComponent; App.CardStatus { width: 128; height: 128 } }
    Component { id: zoneComponent; App.ZonePanel { width: 290; height: 350 } }
    Component { id: coverTile; App.CardTile { width: 140; height: 201; z: 500 } }
    Component {
        id: relationTileComponent
        App.CardTile {
            width: 120; height: 172; z: 300
            cardData: ({instance: 900, targetSources: [901]})
            contentItem: Rectangle { color: "#162c39" }
        }
    }
    Component { id: animationComponent; App.DuelAnimations { width: 900; height: 600 } }
    Component {
        id: openingFixture
        Rectangle {
            width: 340; height: 340; z: 300; clip: true; color: "#1b242e"
            property alias field: table
            property alias animation: motion
            App.DuelField { id: table; width: 1800; height: 1100 }
            App.DuelAnimations { id: motion; anchors.fill: parent; locate: zone=>table.pointFor(zone,motion) }
        }
    }
    Component { id: chainComponent; App.ChainStrip { width: 608; height: 164 } }
    Component {
        id: renderWindow
        Window {
            property bool videoRendering: false
            visible: false
            property alias motion: layer
            property alias ready: glow
            property alias candidate: outline
            property alias column: affected
            property alias activeCard: activeCard
            property alias ring: ring
            App.ChainAurora {id:ring; phase:0; opponent:false; entrance:1; resolving:0}
            App.CardActivity {id:activeCard; width:80; height:115; effectActive:true}
            App.SelectionOutline {id:outline}
            App.ImpermanenceColumn {id:affected}
            App.AttackGlow {id:glow}
            App.DuelAnimations {
                id:layer
                width:800; height:600
                locate: spot=>({x:200+300*spot.player,y:180,width:80,rotation:0})
            }
        }
    }
    Component { id: activityComponent; App.CardActivity { width: 80; height: 80*254/177; visible: false } }
    Component { id: pileComponent; App.CardPile { width: 80; height: 80*254/177; back: true } }
    Component { id: handComponent; App.FieldRow { width: 460; height: 130 } }
    Component { id: projectionComponent; App.DeckProjection {} }
    Component { id: loadingAnimationProbe; Item {property real progress:0;NumberAnimation on progress {from:0;to:1;duration:1200}} }
    QtObject {
        id:accountFixture
        property bool loggedIn:false
        property bool busy:false
        property bool matching:false
        property string username:"测试玩家"
        property string error:""
        property string status:""
        property bool historyLoading:false
        property string historyError:""
        property var history:[]
        property var monthStats: ({})
        property bool monthLoading: false
        property int monthCalls: 0
        property int monthOffset: 0
        property string monthLabel: monthOffset === 0 ? "2026 年 12 月" : "2026 年 " + (12 + monthOffset) + " 月"
        property bool hasPreviousMonth: monthOffset > -2
        function selectMonth(offset) { ++monthCalls; monthOffset = offset }
        function refreshMonth() { selectMonth(0) }
        property int historyCalls:0
        property int historyMoreCalls:0
        property bool historyHasMore:false
        signal changed()
        signal loginSucceeded()
        function refreshHistory(){++historyCalls}
        function loadMoreHistory(){++historyMoreCalls;historyLoading=true;historyChanged()}
        function cancel(){busy=false;matching=false;error="";changed()}
        function logout(){loggedIn=false;changed()}
        function login(account,password){busy=false;error="密码不正确";changed()}
    }
    Component {
        id: boardFixture
        Item {
            width: 1100; height: 760; z: 200
            property alias control: boardControl
            property alias field: boardField
            App.DuelInteraction {
                id: boardControl; anchors.fill: parent; z: 10; session: testSession
                playField:boardField
                ownExtraCards: boardField.scene.ownExtra || []
                handCardHeight: 72
            }
            App.DuelField {
                id: boardField
                x: 100; y: 60; width: 900; height: 440
                scene: client.scene; interaction: boardControl
                onCardActivated: (instance, anchor) => boardControl.activateCard(instance, anchor)
            }
            App.FieldRow {
                x: 100; y: 560; width: 900; height: 150
                cards: client.scene.ownHand; interaction: boardControl
                onCardActivated: (instance, anchor) => boardControl.activateCard(instance, anchor)
            }
            TapHandler { acceptedButtons: Qt.RightButton; onTapped: boardControl.cancelOrFinish() }
        }
    }
    QtObject {
        id: testSession
        property var request: ({})
        property bool observer: false
        property bool inDuel: true
        property var info: ({gameNumber:0})
        signal changed()
        property int chainMode: 0
        property string error: ""
        property int answeredSerial: -1
        property int answerCount: 0
        property var answeredChoices: []
        function answer(serial, values) { ++answerCount; answeredSerial = serial; answeredChoices = values.slice(); request = ({}); return true }
        function answerSynchro(serial, instances) { return answer(serial,instances) }
        function answerCounters(serial, values) { return answer(serial, values) }
        function cancelRequest(serial) { answeredSerial = serial; answeredChoices = []; request = ({}) }
    }
    TestCase {
        name: "QuickClientInteraction"
        when: windowShown && ui.visible
        function item(name) {
            let found = findChild(ui.contentItem, name)
            if(!found) found = findChild(ui, name)
            if(!found) {
                const dialog = findChild(ui, "homeCardSearch")
                if(dialog) found = findChild(dialog.contentItem, name)
            }
            verify(found !== null, "找不到界面对象：" + name)
            return found
        }
        function init() {
            const editor=item("deckEditorDialog");editor.close()
            testSession.request = ({})
            testSession.answeredSerial = -1
            testSession.answerCount = 0
            testSession.answeredChoices = []
            client.cancelSelection()
            ui.width = 1100
            ui.height = 760
            waitForRendering(ui.contentItem)
        }
        function test_chainMarkersReplaceOnlyTheirPileCount() {
            const markers=item("chainMarkers")
            const grave=item("pileCountBadge-0-16"), floating=item("pileFloatingCount-0-16")
            const banished=item("pileCountBadge-0-32"), other=item("pileCountBadge-1-16")
            tryVerify(()=>grave.visible && floating.visible && banished.visible && other.visible)
            const center=grave.x
            const first={number:1,player:0,traceZone:{player:0,location:16,sequence:0}}
            const second={number:2,player:0,traceZone:{player:0,location:16,sequence:1}}
            const binding=createTemporaryObject(temporaryBinding,ui.contentItem,{
                target:markers,property:"links",value:[first,second]})
            try {
                tryVerify(()=>!grave.visible && !floating.visible)
                verify(banished.visible && other.visible)
                binding.value=[first,Object.assign({},second,{solved:true})]
                verify(!grave.visible && !floating.visible)
                const moved={number:1,player:0,traceZone:{player:0,location:32,sequence:0},resolving:true}
                binding.value=[moved]
                tryVerify(()=>grave.visible && floating.visible && !banished.visible)
                compare(grave.x,center)
                binding.value=[Object.assign({},moved,{negated:true})]
                tryCompare(banished,"visible",true)
            } finally { binding.when=false }
        }
        function test_chainReflowKeepsExistingRings() {
            const markers=item("chainMarkers")
            const zone={player:0,location:16,sequence:0}
            const links=[1,2,3,4,5,6].map(number=>({number,player:0,traceZone:zone}))
            const data=createTemporaryObject(temporaryBinding,ui.contentItem,{
                target:markers,property:"links",value:links.slice(0,1)})
            try {
                const first=item("chainMarker-1")
                tryCompare(first,"entrance",1)
                compare(first.offsetY,0)
                const initialPhase=markers.phase
                data.value=links.slice(0,2)
                const second=item("chainMarker-2")
                tryVerify(()=>first.offsetY<0 && first.offsetY>-first.step/2,500)
                compare(first.entrance,1)
                tryCompare(second,"offsetY",second.step/2)
                tryCompare(first,"offsetY",-first.step/2)
                verify(markers.phase>initialPhase)
                data.value=links.slice(0,3)
                const third=item("chainMarker-3")
                tryCompare(second,"offsetY",0)
                tryCompare(third,"offsetY",third.step)
                tryCompare(first,"offsetY",-first.step)
                verify(first.offsetY<0 && first.offsetX===0 && third.offsetX===0)
                data.value=links.slice(0,4)
                const fourth=item("chainMarker-4")
                tryCompare(fourth,"offsetX",fourth.step/2)
                tryCompare(fourth,"offsetY",fourth.step/2)
                tryCompare(first,"offsetX",-fourth.offsetX)
                tryCompare(first,"offsetY",-fourth.offsetY)
                verify(first.offsetX<0 && first.offsetY<0)
                tryCompare(second,"offsetX",fourth.offsetX)
                tryCompare(third,"offsetY",fourth.offsetY)
                data.value=links.slice(0,5)
                const fifth=item("chainMarker-5")
                tryCompare(fifth,"offsetX",0)
                tryCompare(fifth,"offsetY",fifth.step)
                tryCompare(fourth,"offsetY",0)
                tryCompare(fourth,"offsetX",fourth.step/2)
                data.value=links
                const sixth=item("chainMarker-6")
                tryCompare(sixth,"offsetX",sixth.step/2)
                tryCompare(fifth,"offsetX",-sixth.offsetX)
                tryCompare(sixth,"offsetY",fifth.offsetY)
                compare(third.offsetX,fifth.offsetX)
                compare(fourth.offsetX,sixth.offsetX)
                compare(third.offsetY,0)
                compare(fourth.offsetY,0)
                compare(item("chainMarker-1"),first)
                data.value=links.map(link=>Object.assign({},link,{solved:link.number>1,resolving:link.number===1}))
                tryCompare(first,"resolving",1)
                tryCompare(first,"offsetX",0)
                tryCompare(first,"offsetY",0)
                verify(!second.visible && !third.visible && !fourth.visible)
            } finally { data.when=false }
        }
        function test_newQuestionRightClickGuard() {
            const root=ui.contentItem, control=item("duelInteraction"), dialog=item("responseDialog")
            const bindings=[]
            function bind(target,property,value) {
                bindings.push(createTemporaryObject(temporaryBinding,root,{target,property,value}))
            }
            const area=item("rightClickArea")
            // 在首帧回调中取值，不能因测试线程等待而漏掉额外的时间限制。
            let firstTarget
            function captureTarget() { firstTarget=area.clickTarget() }
            function checkFirstFrame(serial) {
                compare(area.clickTarget(),null,"请求刚到还没有显示")
                tryCompare(area,"shownSerial",serial)
                compare(firstTarget,serial,"首帧显示即可响应")
            }
            function chain(serial) {
                testSession.request={serial,message:16,respondingToChain:true,
                    responseLink:{number:1,player:1,code:14558127,location:2},
                    options:[{index:0,location:2,instance:client.scene.ownHand[0].instance},{index:1,decline:true}]}
                checkFirstFrame(serial)
                verify(item("chainQuestion").visible)
            }
            function effect(serial,message) {
                testSession.request={serial,message,title:"是否发动效果？",min:1,max:1,options:[{label:"是"},{label:"否"}]}
                checkFirstFrame(serial)
                compare(dialog.requestSerial,serial)
                verify(dialog.visible)
            }
            area.shownSerialChanged.connect(captureTarget)
            try {
                bind(control,"session",testSession)
                bind(control,"showSignal",true)
                bind(dialog,"session",testSession)
                mousePress(root,200,500,Qt.RightButton)
                chain(6001)
                mouseRelease(root,200,500,Qt.RightButton)
                compare(testSession.answerCount,0,"弹出前按下不能跳过新问题")
                mousePress(root,200,500,Qt.RightButton)
                chain(6002)
                mouseRelease(root,200,500,Qt.RightButton)
                compare(testSession.answerCount,0,"换了问题不能沿用之前的按下")
                for (const serial of [6002,6003,6004]) {
                    if (serial!==6002) chain(serial)
                    mouseClick(root,200,500,Qt.RightButton)
                    compare(testSession.answeredSerial,serial)
                    compare(testSession.answeredChoices,[1])
                }
                compare(testSession.answerCount,3)
                chain(6005)
                mouseClick(item("chainYes"))
                compare(control.acceptedSerial,6005,"左键立即可用")
                mouseClick(root,200,500,Qt.RightButton)
                verify(control.chainAsking,"仍可立即退回询问")
                effect(6006,12)
                mousePress(dialog.contentItem,12,12,Qt.RightButton)
                effect(6007,13)
                mouseRelease(dialog.contentItem,12,12,Qt.RightButton)
                compare(testSession.answerCount,3,"弹窗换题后松开不能跳过")
                mouseClick(dialog.contentItem,12,12,Qt.RightButton)
                compare(testSession.answeredSerial,6007)
                compare(testSession.answerCount,4)
                compare(testSession.answeredChoices,[1])
                effect(6008,12)
                mouseClick(root,200,500,Qt.RightButton)
                compare(testSession.answeredSerial,6008)
                compare(testSession.answerCount,5)
                compare(testSession.answeredChoices,[1])
                // 上一问仍可处在淡出动画中，不能拦截新连锁的右键。
                chain(6009)
                verify(!area.dialogShown && !dialog.rightClickEnabled)
                mouseClick(root,200,500,Qt.RightButton)
                compare(testSession.answeredSerial,6009)
                compare(testSession.answerCount,6)
            } finally {
                area.shownSerialChanged.disconnect(captureTarget)
                testSession.request=({})
                for(const b of bindings)b.when=false
            }
        }
        function test_readPileDuringQuestions_data() {
            return [{tag:"grave",player:0,location:16},{tag:"banished",player:1,location:32}]
        }
        function test_readPileDuringQuestions(data) {
            const ctl=item("duelInteraction"), tray=ctl.pileView, area=item("rightClickArea")
            const stage=item("duelStage"), dialog=item("responseDialog"), cue=item("chainQuestion")
            const field=item("duelField"), root=ui.contentItem
            const serial = data.player ? 6080 : 6070
            const cards=Array.from({length:24},(_,i)=>Object.assign({},client.cardInfo(89631139),
                {instance:2300+i,known:true,sequence:i,location:data.location}))
            const scene=Object.assign({},field.scene,{ownGrave:cards,opponentBanished:cards})
            const bind=(target,property,value)=>createTemporaryObject(temporaryBinding,root,{target,property,value})
            const bindings=[bind(ctl,"session",testSession),bind(ctl,"showSignal",true),bind(field,"scene",scene),
                bind(dialog,"session",testSession)]
            function ask(serial) {
                testSession.request={serial,message:16,respondingToChain:true,
                    responseLink:{number:1,player:1,code:83764718,location:8},
                    options:[{index:7,action:"发动效果",relativePlayer:data.player,location:data.location,
                        instance:cards[1].instance,code:89631139},{index:9,decline:true}]}
                tryCompare(tray,"requestSerial",serial)
                tryCompare(area,"shownSerial",serial)
                verify(cue.visible && tray.visible && cue.mapToItem(tray,0,0).y>=tray.height)
                verify(cue.mapToItem(stage,0,cue.height).y<=stage.height)
            }
            try {
                ctl.browseZone(data.player,data.location)
                tryCompare(tray,"opened",true)
                waitForRendering(tray)
                const rail=findChild(tray,"galleryGrid")
                verify(!findChild(tray,"card-2300"))
                rail.contentX=rail.contentWidth-rail.width
                tryVerify(()=>!!findChild(tray,"card-2300"))
                rail.contentX=180
                const order=tray.entries.map(e=>e.card.instance)
                const tile=findChild(tray,"card-2319"), x=tile.mapToItem(tray,0,0).x
                mousePress(stage,36,50,Qt.RightButton)
                ask(serial)
                mouseRelease(stage,36,50,Qt.RightButton)
                compare(testSession.answerCount,0)
                compare(area.clickTarget(),"pile-"+serial)
                verify(findChild(tray,"card-2301").activatable)
                compare(tray.entries.map(e=>e.card.instance),order)
                fuzzyCompare(tile.mapToItem(tray,0,0).x,x,0.1)
                mouseClick(tile,tile.width/2,tile.height/2,Qt.RightButton)
                tryCompare(testSession,"answeredSerial",serial)
                compare(testSession.answeredChoices,[9])
                tryCompare(tray,"requestSerial",undefined)
                mouseClick(stage,36,50,Qt.RightButton)
                verify(tray.visible && testSession.answerCount===1)
                ask(serial+1)
                mouseClick(item("chainDecline"))
                tryCompare(testSession,"answeredSerial",serial+1)
                tryCompare(tray,"requestSerial",undefined)
                compare(rail.contentX,180)
                verify(tray.visible)
                ask(serial+2)
                const close=findChild(tray,"trayPrimary")
                verify(close.height>tray.height*0.8)
                mouseClick(close,close.width-8,14)
                tryCompare(tray,"visible",false)
                verifyFieldCenter(cue)
                compare(area.clickTarget(),serial+2)
                compare(testSession.answerCount,2)
                ctl.browseZone(data.player,data.location)
                tryCompare(tray,"visible",true)
                compare(tray.entries[0].card.instance,2301,"重新打开才把可发动卡提前")
                mouseClick(item("chainYes"))
                tryVerify(()=>!tray.visible && !cue.visible)
                compare(ctl.acceptedSerial,serial+2)
                ctl.browseZone(data.player,data.location)
                mouseClick(stage,36,50,Qt.RightButton)
                tryVerify(()=>tray.visible && cue.visible && ctl.chainAsking)
                compare(testSession.answerCount,2)
                testSession.request=({})
                waitForRendering(root)
                ctl.browseZone(data.player,data.location)
                testSession.request={serial:serial+3,message:data.player?13:12,title:"是否发动效果？",min:1,max:1,
                    options:[{label:"是"},{label:"否"}]}
                tryCompare(dialog,"opened",true)
                verify(tray.visible && dialog.background.mapToItem(tray,0,0).y>=tray.height-1)
                tryCompare(area,"shownSerial",serial+3)
                compare(area.clickTarget(),"pile-"+(serial+3))
                mouseClick(stage,36,50,Qt.RightButton)
                tryCompare(testSession,"answeredSerial",serial+3)
                compare(testSession.answeredChoices,[1])
                tryCompare(dialog,"visible",false)
                verify(tray.visible)
            } finally {
                tray.close()
                testSession.request=({})
                for (const b of bindings)b.when=false
            }
        }
        function test_classicBoard() {
            ui.width=1600; ui.height=900
            waitForRendering(ui.contentItem)
            const control=item("duelInteraction"), browser=control.pileView, markers=item("chainMarkers")
            const overrides=[]
            function bind(target,property,value) {
                overrides.push(createTemporaryObject(temporaryBinding,ui.contentItem,{target,property,value}))
            }
            const grave=client.scene.opponentGrave
            const zone={player:1,location:16,sequence:0}
            const links=[1,2,3,4].map(n=>({number:n,code:grave[0].code,instance:grave[0].instance,player:1,traceZone:zone}))
            try {
                bind(control,"session",testSession)
                bind(control,"showSignal",true)
                bind(control,"phaseName","主要阶段 1")
                bind(item("duelField"),"live",true)
                bind(item("duelField"),"phase",4)
                bind(item("duelField"),"turn",4)
                bind(markers,"links",links)
                const chainBinding=overrides[overrides.length-1]
                client.inspectCode(grave[0].code)
                mouseClick(item("pile-1-16"))
                tryCompare(browser,"opened",true)
                wait(300)
                verify(item("historyEntries").visible && item("duelLogButton").visible)
                const rings=links.map(l=>item("chainMarker-"+l.number))
                for(const a of rings) {
                    verify(a.visible)
                    for(const b of rings) if(a!==b) verify(Math.hypot(a.x-b.x,a.y-b.y)>a.width)
                }
                testSession.request={serial:501,message:16,respondingToChain:true,responseLink:links[3],
                    options:[{index:0,location:2,instance:client.scene.ownHand[0].instance},{index:1,decline:true}]}
                tryCompare(item("chainQuestion"),"visible",true)
                verify(item("chainQuestion").mapToItem(browser,0,0).y >= browser.height)
                verify(browser.visible && item("chatPanel").visible && item("historyEntries").visible)
                if(captureDirectory){wait(150);grabImage(ui.contentItem).save(captureDirectory+"/classic-ask.png")}
                const handCard=findChild(item("ownHandRow"),"card-"+client.scene.ownHand[0].instance)
                mouseClick(handCard)
                tryCompare(browser,"visible",false)
                verify(control.chainAsking && !control.menu.visible)
                verifyFieldCenter(item("chainQuestion"))
                compare(testSession.answerCount,0,"收起牌堆不能点穿到可响应手牌")
                mouseClick(item("chainYes"))
                tryCompare(item("chainQuestion"),"visible",false)
                compare(testSession.answerCount,0)
                control.cancelOrFinish()
                tryCompare(item("chainQuestion"),"visible",true)
                mouseClick(item("chainDecline"))
                tryCompare(testSession,"answerCount",1)
                compare(testSession.answeredChoices,[1])
                verify(!browser.visible && item("duelLogButton").visible)
                links[1].solved=true; links[2].solved=true; links[3].solved=true
                chainBinding.value=links.slice(0,1)
                tryCompare(rings[0],"rank",0)
                tryCompare(rings[0],"offsetX",0)
                tryCompare(rings[0],"offsetY",0)
                const center=markers.poseFor(zone).center
                fuzzyCompare(rings[0].x+rings[0].width/2,center.x,1)
                fuzzyCompare(rings[0].y+rings[0].height/2,center.y,1)
                const anim=item("duelAnimations")
                anim.play({kind:"target",from:zone,to:zone,card:grave[0],fromCard:grave[0],duration:600})
                const slide=item("targetSlide-1-16")
                tryVerify(()=>slide.visible && slide.travel>0.8)
                verify(slide.x<0)
                compare(item("cardPile-1-16").targetHint,null,"弹出时不重复标亮原来的堆顶")
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/classic-target.png")
                tryCompare(slide,"visible",false)
                verify(!findChild(item("duelHistory"),"graveTab"))
                for(const [player,location,title] of [[0,16,"我方墓地"],[1,32,"对方除外"],
                                                       [0,32,"我方除外"],[1,16,"对方墓地"]]) {
                    mouseClick(item("pile-"+player+"-"+location))
                    compare([browser.player,browser.location],[player,location])
                    compare(browser.title,title)
                    verify(browser.visible && item("duelLogButton").visible)
                }
                mouseClick(findChild(browser,"trayPrimary"))
                verify(!browser.opened)
                verify(item("duelLogButton").visible && !findChild(ui.contentItem,"historyTab"))
            } finally {
                browser.close()
                testSession.request=({})
                for(const binding of overrides)binding.destroy()
            }
        }
        function test_hdAfterSlotRecycling() {
            const display = testDriver.offlineCardDisplay(96)
            verify(!!display)
            const base = client.cardInfo(89631139)
            const data = i => Object.assign({},base,{code:base.code+i})
            const tile = createTemporaryObject(cachedCard,ui.contentItem,{client:{cardDisplay:display},cardData:data(0)})
            const image = findChild(tile,"cardArtwork")
            // 反复复用唯一卡位，确保没有其他可见卡片碰巧为前一张保着纹理。
            for (let i=0;i<96;++i) {
                tile.cardData = data(i)
                tryVerify(() => image.faceUrl.endsWith((base.code+i)+".webp") && image.status===Image.Ready)
            }
            tile.cardData = {empty:true}
            const limit = ui.cardImageCache.capacity
            compare(limit, Math.min(90, Math.floor(144*1024*1024 / (Math.ceil(354*ui.screen.devicePixelRatio)
                * Math.ceil(508*ui.screen.devicePixelRatio) * 4))))
            for (let i=96-limit;i<96;++i) {
                tile.cardData = data(i)
                compare(image.status,Image.Ready,"回看第 "+i+" 张时不得退到标清")
                verify(image.faceUrl.endsWith((base.code+i)+".webp"))
                if (i<98-limit || i>=94)
                    fuzzyCompare(grabImage(tile).pixel(40,50).r,(i%2?220:20)/255,0.03)
            }
            compare(ui.cardImageCache.entries.size,limit)
            ui.cardImageCache.clear()
            compare(ui.cardImageCache.entries.size,0)
        }
        function test_projectionReplacesWholeDeckAfterImagesLoad() {
            const base=testDriver.avatarFixtureEndpoint()+"art/"
            const card=(name,url)=>({name:name,kind:"normal",image:base+url,code:1})
            const sections=cards=>[{cards:cards},{cards:[]},{cards:[]}]
            const view=createTemporaryObject(projectionComponent,ui.contentItem,{sections:sections([card("原卡组","initial")])})
            verify(view!==null)
            tryVerify(()=>findChild(view,"projectedDeckCard-0-0") && findChild(view,"projectedDeckCard-0-0").artworkReady)
            view.animatePreview=true
            const swaps=[]
            view.frontBufferChanged.connect(()=>swaps.push(view.previewAmount))
            view.sections=sections([card("新卡一","fast"),card("新卡二","slow")])
            const animation=createTemporaryObject(loadingAnimationProbe,ui.contentItem)
            wait(120)
            verify(animation.progress>0.03 && animation.progress<0.6,"慢卡图加载期间正常动画仍持续播放")
            compare(view.previewAmount,1,"新图未齐时不提前收起投影")
            compare(findChild(view,"projectedDeckCard-0-0").cardData.name,"原卡组","新图未齐前保留整套旧投影")
            tryVerify(()=>findChild(view,"projectedDeckCard-0-1") && findChild(view,"projectedDeckCard-0-1").artworkReady)
            compare(findChild(view,"projectedDeckCard-0-0").cardData.name,"新卡一")
            verify(findChild(view,"projectedDeckCard-0-0").artworkReady)
            tryVerify(()=>!view.loading)
            compare(swaps.length,1)
            compare(swaps[0],0,"仅在投影收回出光点时交换卡组")
            compare(view.previewAmount,1)
            view.sections=sections([card("过时卡组","slow-old")]);wait(60)
            view.sections=sections([card("最新卡组","latest")])
            tryVerify(()=>findChild(view,"projectedDeckCard-0-0").cardData.name==="最新卡组")
            wait(550);compare(findChild(view,"projectedDeckCard-0-0").cardData.name,"最新卡组","过时加载不能覆盖新悬停结果")
            compare(swaps.length,2,"过时结果不追加切换动画")
            view.sections=sections(Array.from({length:40},()=>card("四十卡","latest")))
            tryVerify(()=>!view.loading && view.displayedSections[0].cards.length===40)
            const cardWidth=findChild(view,"projectedDeckCard-0-0").width,smallHeight=view.height
            const tile=i=>findChild(view,"projectedDeckCard-0-"+i)
            verify(tile(1).x>cardWidth)
            view.sections=sections(Array.from({length:41},()=>card("四十一卡","latest")))
            tryVerify(()=>!view.loading && view.mainCount===41)
            compare(tile(33).x,0)
            compare(tile(40).x,tile(7).x)
            compare(tile(40).y,tile(33).y)
            compare(view.height,smallHeight)
            view.sections=sections(Array.from({length:60},()=>card("六十卡","latest")))
            tryVerify(()=>!view.loading && view.displayedSections[0].cards.length===60)
            compare(tile(0).width,cardWidth)
            compare(view.height,smallHeight)
            verify(tile(1).x<cardWidth && tile(1).z>tile(0).z)
            compare(tile(59).x,tile(14).x)
        }
        function test_customOpeningCapsSelectionAtTwenty() {
            const dialog=item("practiceOpeningDialog")
            try {
                dialog.open();tryCompare(dialog,"opened",true)
                compare(findChild(dialog.contentItem,"practiceOpeningCount"),null)
                dialog.cards=Array.from({length:40},(_,i)=>({code:89631139,practiceId:"main-"+i}))
                dialog.sideCards=[{code:55144522,practiceId:"side-0"}];dialog.selected=[]
                for(let i=0;i<20;++i)dialog.toggle(0,i)
                compare(dialog.selected.length,20)
                dialog.toggle(0,20);dialog.toggle(2,0)
                compare(dialog.selected.length,20);compare(dialog.cards.length,40);compare(dialog.sideCards.length,1)
                dialog.toggle(0,0);compare(dialog.selected.length,19)
                dialog.toggle(0,20);compare(dialog.selected.length,20)
                dialog.move(0,1,2);tryCompare(dialog,"movingId","")
                compare(dialog.selected.length,19)
                dialog.toggle(2,0);tryCompare(dialog,"movingId","")
                compare(dialog.selected.length,20);compare(dialog.cards.length,40)
            } finally {dialog.close();wait(150)}
        }
        function test_customOpeningShowsEveryCard() {
            const dialog=item("practiceOpeningDialog"),saved=JSON.stringify(client.deckEditor.data)
            function card(index,side){return findChild(dialog.contentItem,(side?"practiceOpeningSideCard-":"practiceOpeningCard-")+index)}
            try {
                dialog.open();tryCompare(dialog,"opened",true)
                for(const size of [[1100,760],[1920,1080],[2560,1377]])for(const count of [40,60]) {
                    ui.width=size[0];ui.height=size[1]
                    dialog.cards=Array.from({length:count},(_,i)=>({code:89631139,name:"青眼白龙",practiceId:"main-"+i,instance:i}))
                    dialog.extraCards=Array.from({length:15},(_,i)=>({code:44508094,type:0x2021,kind:"synchro",name:"星尘龙",practiceId:"extra-"+i}))
                    dialog.sideCards=Array.from({length:15},(_,i)=>({code:55144522,name:"强欲之壶",practiceId:"side-"+i,instance:100+i}))
                    waitForRendering(ui.contentItem);wait(50)
                    const main=findChild(dialog.contentItem,"practiceOpeningMainGrid"),side=findChild(dialog.contentItem,"practiceOpeningSideGrid")
                    const columns=count===40?10:15,extra=findChild(dialog.contentItem,"practiceOpeningExtraGrid")
                    compare(main.columns,columns);compare(side.columns,15);compare(extra.columns,15)
                    const extraLast=findChild(dialog.contentItem,"practiceOpeningExtraCard-14")
                    compare(extraLast.width,card(0,false).width);compare(extraLast.height,card(0,true).height)
                    compare(extraLast.mapToItem(extra,0,0).y,0);verify(extraLast.mapToItem(extra,extraLast.width,0).x<=extra.width+1)
                    verify(side.step<card(0,true).width && extra.step<extraLast.width)
                    verify(count===40 ? main.step>card(0,false).width : main.step<card(0,false).width)
                    verify(card(count-1,false)!==null,"最后一张主卡组无需滚动就已显示")
                    const first=card(0,false).mapToItem(main,0,0),rowEnd=card(columns-1,false).mapToItem(main,0,0),next=card(columns,false).mapToItem(main,0,0)
                    compare(first.y,rowEnd.y);verify(next.y>first.y)
                    const last=card(count-1,false),lastPoint=last.mapToItem(main,0,0)
                    verify(lastPoint.y+last.height<=main.height+1)
                    const sideLast=card(14,true),sidePoint=sideLast.mapToItem(side,0,0)
                    verify(sidePoint.x+sideLast.width<=side.width+1);compare(sidePoint.y,0)
                    verify(dialog.height * ui.uiScale<=ui.height-24,"所有卡片和按钮应在窗口内")
                    const button=findChild(dialog.contentItem,"practiceOpeningConfirm"),point=button.mapToItem(dialog.contentItem,0,0)
                    verify(point.y+button.height<=dialog.contentItem.height+1)
                    dialog.toggle(0,0);dialog.toggle(0,count-1)
                    for(const index of [0,count-1]) {
                        const tile=findChild(dialog.contentItem,"openingTile-0-"+index)
                        const outline=findChild(tile,"cardSelectionOutline")
                        verify(outline.visible)
                        const bounds=main.clip ? main : main.parent
                        const start=outline.mapToItem(bounds,0,0),end=outline.mapToItem(bounds,outline.width,outline.height)
                        verify(start.x>=0 && start.y>=0 && end.x<=bounds.width && end.y<=bounds.height,
                               "主卡组首尾卡片的选中框应完整显示")
                    }
                    waitForRendering(ui.contentItem)
                    if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/custom-"+count+"-"+size[0]+".png")
                    dialog.selected=[]
                    if(count===60){
                        mouseClick(card(0,false),5,5,Qt.RightButton);tryVerify(()=>dialog.cards.length===59);tryCompare(dialog,"movingId","")
                        compare(dialog.sideCards.length,16)
                        waitForRendering(ui.contentItem)
                        compare(main.columns,15);compare(side.columns,16)
                        compare(card(14,false).mapToItem(main,0,0).y,0)
                        compare(card(15,true).mapToItem(side,0,0).y,0,"临时第十六张仍在同一排")
                        verify(side.contentHeight<=side.height)
                        verify(!button.enabled && !!dialog.validationError)
                        if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/custom-59-"+size[0]+".png")
                    }
                }
                dialog.cards=dialog.cards.slice(0,40);dialog.sideCards=dialog.sideCards.slice(0,15);wait(50)
                mouseClick(card(14,true));compare(dialog.selected.length,1);compare(dialog.cards.length,41)
                verify(dialog.movingCard!==null);compare(dialog.actionError,"");compare(dialog.validationError,"")
                tryCompare(dialog,"movingId","");verify(findChild(dialog.contentItem,"practiceOpeningConfirm").enabled);compare(dialog.sideCards.length,14)
                const grid=findChild(dialog.contentItem,"practiceOpeningMainGrid")
                compare(grid.columns,11)
                compare(card(33,false).mapToItem(grid,0,0).x,0)
                compare(card(40,false).mapToItem(grid,0,0).x,card(7,false).mapToItem(grid,0,0).x)
                compare(card(40,false).mapToItem(grid,0,0).y,card(33,false).mapToItem(grid,0,0).y)
                verify(grid.step<card(0,false).width && grid.contentHeight<=grid.height)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/custom-41.png")
                const selectedId=dialog.selected[0];waitForRendering(ui.contentItem);wait(100)
                testDriver.dragCard(card(40,false),findChild(dialog.contentItem,"practiceOpeningSideGrid"));tryVerify(()=>dialog.cards.length===40 && dialog.sideCards.length===15)
                verify(dialog.selected.indexOf(selectedId)<0);verify(!findChild(dialog.contentItem,"practiceOpeningConfirm").enabled)
                tryCompare(dialog,"movingId","");waitForRendering(ui.contentItem);const backIndex=dialog.sideCards.findIndex(c=>c.practiceId===selectedId)
                mouseClick(card(backIndex,true),5,5,Qt.RightButton);tryVerify(()=>dialog.cards.length===41)
                verify(dialog.movingCard!==null);tryCompare(dialog,"movingId","");compare(dialog.selected.length,0)
                mouseClick(card(40,false));verify(findChild(dialog.contentItem,"practiceOpeningConfirm").enabled)
                waitForRendering(ui.contentItem);const moved=dialog.cards[0].practiceId
                testDriver.dragCard(card(0,false),card(6,false));tryVerify(()=>dialog.cards[0].practiceId!==moved)
                tryCompare(dialog,"movingId","")
                compare(dialog.cards.length,41);verify(dialog.cards.some(c=>c.practiceId===moved))
                compare(JSON.stringify(client.deckEditor.data),saved,"临时换备不能修改保存的构筑")
            } finally {dialog.close();wait(150)}
        }
        function test_customOpeningExtraExchange() {
            const dialog=item("practiceOpeningDialog"),editor=client.deckEditor
            editor.clear()
            for(let i=0;i<40;++i)verify(editor.add(89631139,0))
            for(let i=0;i<15;++i)verify(editor.add(44508094,1))
            verify(editor.add(23995346,2));verify(editor.add(14558127,2))
            const original=editor.data
            const card=(zone,i)=>findChild(dialog.contentItem,["practiceOpeningCard-","practiceOpeningExtraCard-","practiceOpeningSideCard-"][zone]+i)
            function shift(zone,index) {
                mouseClick(card(zone,index),5,5,Qt.LeftButton,Qt.ShiftModifier)
                tryCompare(dialog,"movingId","")
            }
            try {
                dialog.open();tryCompare(dialog,"opened",true)
                compare(dialog.practiceDeck(),original)
                const first=card(1,0),next=card(1,1)
                const front=findChild(dialog.contentItem,"openingTile-1-0"),behind=findChild(dialog.contentItem,"openingTile-1-1")
                mouseMove(first,10,10);tryCompare(first,"containsMouse",true);verify(front.z>behind.z)
                mouseMove(first,first.width-3,10);tryCompare(next,"containsMouse",true);verify(front.z<behind.z)
                mouseClick(card(0,0));mouseClick(card(1,0));mouseClick(card(2,0))
                compare(dialog.selected.length,1);compare(dialog.practiceDeck(),original)
                shift(2,0)
                compare(dialog.extraCards.length,16);compare(dialog.practiceDeck().extra[15],23995346)
                verify(!findChild(dialog.contentItem,"practiceOpeningConfirm").enabled)
                shift(1,0)
                compare(dialog.practiceDeck().side,[14558127,44508094])
                compare(dialog.selected.length,1);verify(findChild(dialog.contentItem,"practiceOpeningConfirm").enabled)
                testDriver.dragCard(card(1,0),card(0,3))
                tryCompare(dialog,"actionError","这张卡属于额外卡组")
                compare(dialog.cards.length,40);compare(dialog.extraCards.length,15)
                shift(2,0);compare(dialog.cards.length,41);compare(dialog.selected.length,1)
                shift(0,0);compare(dialog.cards.length,40);compare(dialog.selected.length,0)
                compare(editor.data,original)
                dialog.close();tryCompare(dialog,"visible",false)
                dialog.open();tryCompare(dialog,"opened",true)
                compare(dialog.practiceDeck(),original)
            } finally {dialog.close();wait(150);editor.clear()}
        }
        function test_loginErrorEndsWithAttempt() {
            const dialog=item("mycardDialog")
            dialog.account=accountFixture
            accountFixture.loggedIn=false
            try {
                dialog.openMatch();tryCompare(dialog,"opened",true)
                const name=findChild(dialog,"mycardAccount"), password=findChild(dialog,"mycardPassword")
                const login=findChild(dialog,"mycardLogin")
                const before=login.mapToItem(ui.contentItem,0,0)
                name.text="fixture";password.text="fixture"
                mouseClick(login)
                compare(accountFixture.error,"密码不正确")
                waitForRendering(ui.contentItem)
                compare(findChild(dialog,"mycardFeedback").color,Qt.color(Theme.danger))
                fuzzyCompare(login.mapToItem(ui.contentItem,0,0).y,before.y,1)
                if(captureDirectory){wait(150);grabImage(ui.contentItem).save(captureDirectory+"/login-error.png")}
                dialog.close();tryCompare(dialog,"visible",false)
                dialog.openProfile();tryCompare(dialog,"opened",true)
                compare(password.text,"")
                compare(accountFixture.error,"")
            } finally {
                dialog.close();wait(180);accountFixture.error="";dialog.account=Qt.binding(()=>client.mycard)
            }
        }
        function test_failedLoginKeepsPasswordForRetry() {
            ui.requestActivate()
            tryCompare(ui,"active",true)
            const dialog=item("mycardDialog")
            dialog.account=accountFixture;accountFixture.loggedIn=false
            try {
                dialog.openProfile();tryCompare(dialog,"opened",true)
                const name=findChild(dialog,"mycardAccount"),password=findChild(dialog,"mycardPassword"),login=findChild(dialog,"mycardLogin")
                tryCompare(name,"activeFocus",true)
                name.text="fixture"
                keyClick(Qt.Key_Tab)
                verify(password.activeFocus)
                password.text="fixture-password"
                keyClick(Qt.Key_Tab,Qt.ShiftModifier)
                verify(name.activeFocus)
                keyClick(Qt.Key_Backtab)
                verify(password.activeFocus)
                keyClick(Qt.Key_Tab)
                verify(name.activeFocus)
                compare(name.text,"fixture")
                compare(password.text,"fixture-password")
                mouseClick(login);compare(password.text,"fixture-password")
                verify(dialog.opened);verify(login.enabled)
                accountFixture.loggedIn=true;accountFixture.changed()
                tryCompare(dialog,"visible",false);compare(password.text,"")
            } finally {dialog.close();wait(200);accountFixture.error="";dialog.account=Qt.binding(()=>client.mycard)}
        }
        function test_accountMonthTrend() {
            const dialog = item("mycardDialog")
            dialog.account = accountFixture
            try {
                accountFixture.loggedIn = true
                accountFixture.historyLoading = false
                accountFixture.historyHasMore = true
                accountFixture.monthCalls = 0
                const points = [], rows = []
                let score = 1170, wins = 0
                for (let i = 0; i < 64; ++i) {
                    const won = ((i * i * 7 + i * 41 + 12) % 101) < 54
                    const delta = won ? 11.25 : -8
                    if (won) ++wins
                    score += delta
                    points.push({score, delta, time:"12-10 12:00"})
                    rows.unshift({time:"2026-12-10 12:00", opponent:"对手 " + i,
                                  result:won ? "胜利" : "败北", delta, hasDelta:true})
                }
                accountFixture.history = rows.slice(0, 10)
                accountFixture.monthStats = {month:"2026 年 12 月", opening:1170, points, wins}
                dialog.openProfile()
                tryCompare(dialog, "opened", true)
                compare(accountFixture.monthCalls, 1)
                const plot = findChild(dialog, "monthPlot")
                const detail = findChild(dialog, "monthDetail")
                const list = findChild(dialog, "mycardHistoryList")
                findChild(dialog,"monthRating").rank = 352
                compare(plot.values.length, 65)
                compare(findChild(dialog.contentItem,"monthMetric0").text, "64")
                compare(findChild(dialog.contentItem,"monthMetric2").text, (100 * wins / 64).toFixed(2) + "%")
                compare(findChild(dialog,"monthCurrent").text, score.toFixed(2))
                for (const size of [[1100,760], [2560,1377]]) {
                    ui.width = size[0]; ui.height = size[1]
                    waitForRendering(ui.contentItem)
                    verify(plot.visible && plot.width > 300 && plot.height > 100)
                    verify(list.height >= list.contentHeight && list.count === 10)
                    verify(plot.mapToItem(list, plot.width, 0).x < 0)
                    mouseMove(list, 20, 20)
                    wait(60)
                    if (captureDirectory) grabImage(ui.contentItem).save(captureDirectory + "/mycard-" + size[0] + ".png")
                    mouseMove(plot, plot.width / 2, 40)
                    tryCompare(plot, "active", 32)
                    verify(detail.text.includes(points[31].score.toFixed(2)))
                    ui.requestActivate()
                    mouseClick(plot, plot.width / 2, 40)
                    tryCompare(plot, "activeFocus", true)
                    keyClick(Qt.Key_End)
                    compare(plot.active, 64)
                    keyClick(Qt.Key_Left)
                    compare(plot.active, 63)
                }
                const prev = findChild(dialog,"monthPrevious"), next = findChild(dialog,"monthNext")
                const today = findChild(dialog,"monthToday")
                verify(!next.enabled && !today.visible)
                compare(findChild(dialog.contentItem,"monthMetric3"), null)
                mouseClick(prev)
                compare(accountFixture.monthOffset, -1)
                const previous = points.slice(0, 42).map(p => ({score:p.score + 70, delta:p.delta, time:"11-10 12:00"}))
                accountFixture.monthStats = {opening:1240, points:previous, wins:previous.filter(p => p.delta > 0).length, rank:178}
                compare(plot.values.length, 43)
                compare(findChild(dialog,"monthCurrent").text, previous[41].score.toFixed(2))
                compare(findChild(dialog.contentItem,"monthMetric0").text, "42")
                compare(findChild(dialog,"monthLabel").text, "2026 年 11 月")
                compare(findChild(dialog,"monthRank").text, "#178")
                verify(next.enabled && today.visible)
                mouseMove(list,20,20)
                wait(60)
                if (captureDirectory) grabImage(ui.contentItem).save(captureDirectory + "/mycard-previous.png")
                mouseClick(prev)
                verify(!prev.enabled)
                accountFixture.monthStats = {points:[], wins:0}
                compare(findChild(dialog,"monthCurrent").text, "—")
                compare(findChild(dialog,"monthRank").text, "—")
                compare(findChild(dialog,"monthMessage").text, "该月暂无计分对局")
                mouseClick(next)
                compare(accountFixture.monthOffset, -1)
                accountFixture.monthStats = {points, wins}
                verify(!plot.visible && findChild(dialog,"monthRetry").visible)
                compare(findChild(dialog.contentItem,"monthMetric0").text, "64")
                mouseClick(findChild(dialog,"monthRetry"))
                compare(accountFixture.monthCalls, 5)
                compare(accountFixture.monthOffset, -1)
                mouseClick(today)
                compare(accountFixture.monthOffset, 0)
                verify(!next.enabled && !today.visible)
                compare(list.count, 10)
                accountFixture.monthStats = {points:[], wins:0}
                compare(findChild(dialog,"monthMessage").text, "本月暂无计分对局")
                verify(!findChild(dialog,"monthRetry").visible)
                accountFixture.monthStats = {opening:1200, points:[{score:1192, delta:-8, time:"12-11 11:11"}], wins:0}
                compare(plot.values.length, 2)
                compare(findChild(dialog.contentItem, "monthMetric2").text, "0.00%")
                mouseMove(plot, plot.width - 1, 40)
                tryCompare(plot, "active", 1)
                verify(detail.text.includes("-8.00"))
                accountFixture.monthLoading = true
                accountFixture.monthStats = ({})
                verify(!plot.visible && !findChild(dialog,"monthRetry").visible)
                compare(findChild(dialog,"monthMessage").text, "正在加载本月走势…")
                compare(list.count, 10)
            } finally {
                dialog.close(); wait(200)
                accountFixture.monthLoading = false
                accountFixture.monthStats = ({})
                dialog.account = Qt.binding(() => client.mycard)
            }
        }
        function test_accountLoginReturnsHomeAndProfileShowsHistory() {
            ui.requestActivate()
            tryCompare(ui,"active",true)
            const dialog=item("mycardDialog")
            dialog.account=accountFixture
            try {
                accountFixture.loggedIn=false;accountFixture.historyCalls=0;accountFixture.historyMoreCalls=0;accountFixture.historyLoading=false
                for(const profile of [false,true]) {
                    if(profile)dialog.openProfile();else dialog.openMatch()
                    tryCompare(dialog,"opened",true)
                    accountFixture.loggedIn=true;accountFixture.changed()
                    tryCompare(dialog,"visible",false)
                    compare(accountFixture.historyCalls,0)
                    accountFixture.loggedIn=false
                }
                accountFixture.loggedIn=true
                const records=[]
                for(let i=0;i<10;++i)records.push({time:"2026-12-10 12:00",opponent:"对手 "+i,result:i%2?"败北":"胜利",delta:i%2?-8:12.5,hasDelta:true})
                accountFixture.history=records
                accountFixture.historyHasMore=true
                dialog.openProfile();tryCompare(dialog,"opened",true)
                compare(accountFixture.historyCalls,1)
                const list=findChild(dialog,"mycardHistoryList")
                compare(list.count,10);verify(list.visible);waitForRendering(list)
                verify(list.contentHeight<=list.height+2,"首屏应能看完十条")
                compare(findChild(dialog,"mycardSubtitle").text,"最近战绩")
                compare(findChild(dialog,"mycardProfileName").text,accountFixture.username)
                compare(findChild(dialog,"mycardHistoryRefresh"),null)
                const more=findChild(dialog,"mycardHistoryMore")
                accountFixture.historyError="加载失败"
                try { compare(more.contentItem.color,Qt.color(Theme.error)) }
                finally { accountFixture.historyError="" }
                verify(!Qt.colorEqual(more.contentItem.color,Theme.error))
                verify(findChild(dialog,"mycardHeaderLogout").visible);verify(findChild(dialog,"mycardHeaderClose").visible)
                verify(!findChild(dialog,"mycardStartMatch").visible)
                mouseWheel(list,40,40,0,-120);compare(accountFixture.historyMoreCalls,1)
                const loading=findChild(dialog,"mycardHistoryProgress")
                verify(loading.visible);compare(loading.text,"正在加载更早战绩…")
                verify(loading.mapToItem(dialog.contentItem,0,0).y+loading.height<=dialog.contentItem.height,"加载提示不被列表裁掉")
                mouseWheel(list,40,40,0,-120);compare(accountFixture.historyMoreCalls,1)
                accountFixture.history=records.concat(records);accountFixture.historyLoading=false;accountFixture.historyChanged();wait(30)
                compare(list.count,20);compare(list.contentY,0)
                mouseWheel(list,40,40,0,-120);tryVerify(()=>list.contentY>0,1000,"滚轮应移动已有记录")
                list.positionViewAtEnd();verify(list.contentY>0)
                const before=list.contentY
                mouseWheel(list,40,40,0,-120);compare(accountFixture.historyMoreCalls,2)
                accountFixture.history=records.concat(records,records);accountFixture.historyLoading=false;accountFixture.historyChanged();wait(30)
                verify(Math.abs(list.contentY-before)<1,"追加记录后保留滚动位置")
                mouseClick(findChild(dialog,"mycardHeaderClose"));tryCompare(dialog,"visible",false)
                dialog.openMatch();tryCompare(dialog,"opened",true)
                verify(findChild(dialog,"mycardStartMatch").visible);verify(!list.visible)
                const change=findChild(dialog,"matchSwitchAccount")
                verify(change.visible && change.caption)
                compare(change.text,"切换账号")
                compare(findChild(dialog,"mycardHeaderLogout").text,"退出登录")
                mouseClick(change)
                const name=findChild(dialog,"mycardAccount"),password=findChild(dialog,"mycardPassword")
                tryVerify(()=>name.visible && password.visible)
                waitForRendering(ui.contentItem)
                verify(name.activeFocus)
                keyClick(Qt.Key_Tab)
                verify(password.activeFocus)
                name.text="another";password.text="fixture"
                mouseClick(findChild(dialog,"mycardLogin"))
                compare(accountFixture.error,"密码不正确")
                verify(dialog.opened && dialog.switching && accountFixture.loggedIn)
                mouseClick(findChild(dialog,"cancelAccountSwitch"))
                verify(!dialog.switching && accountFixture.loggedIn)
                compare(password.text,"")
                waitForRendering(ui.contentItem);mouseClick(change)
                tryCompare(dialog,"switching",true)
                accountFixture.error="";accountFixture.loginSucceeded()
                verify(!dialog.switching && dialog.opened && findChild(dialog,"mycardStartMatch").visible)
            } finally {
                accountFixture.error=""
                dialog.close();wait(200);dialog.account=Qt.binding(()=>client.mycard)
            }
        }
        function test_editorDenseLayout() {
            const dialog=item("deckEditorDialog")
            client.deckEditor.clear()
            for(let i=0;i<15;++i)verify(client.deckEditor.add(i===1?14558127:89631139,2))
            for(const count of [40,41,42,43,47,60]) {
                while(client.deckEditor.data.main.length<count)verify(client.deckEditor.add(89631139,0))
                dialog.open()
                for(const [width,height,span,mainRows,sideRows] of [
                    [1100,760,10,4,2],[1440,940,10,4,2],[1440,1080,8,5,2],
                    [1440,1920,6,7,2],[1440,2560,5,8,3],[1920,1080,10,4,1]
                ]) {
                    ui.width=width;ui.height=height
                    waitForRendering(ui.contentItem)
                    verify(!item("chatPanel").visible && !item("centerOverlay").visible)
                    const results=item("deckSearchResults")
                    verify(results.mapToItem(ui.contentItem,results.width,0).x<=ui.width,"检索区不得溢出")
                    for(const [zone,total] of [[0,count],[2,15]]) {
                        const grid=item("editorZone-"+zone)
                        const first=item("editorCardMouse-"+zone+"-0"),last=item("editorCardMouse-"+zone+"-"+(total-1))
                        verify(first.width>=40)
                        compare(first.width,item("editorCardMouse-0-0").width)
                        const rows=zone===0?mainRows:sideRows
                        const columns=Math.max(span,Math.ceil(total/rows))
                        compare(grid.rows,rows)
                        compare(grid.columns,columns)
                        const card=i=>item("editorCard-"+zone+"-"+i)
                        const corner=last.mapToItem(grid,last.width,last.height)
                        verify(corner.x<=grid.width+0.01 && corner.y<=grid.height+0.01 && grid.contentHeight<=grid.height+1,"卡组应完整可见")
                        compare(card(total-1).x,card((total-1)%columns).x,"末排与首排对齐")
                        // 竖屏预留的行可能未用满，检查最后一张所在行的起点。
                        const lastRow=columns*Math.floor((total-1)/columns)
                        compare(card(lastRow).x,0)
                        compare(card(total-1).y,card(lastRow).y)
                        if(columns===span)verify(card(1).x-first.width>=3 && card(1).x-first.width<=5)
                        if(columns>span)verify(card(1).x<first.width)
                        if(columns===15 || (span===8 && columns===12)){
                            verify(card(1).x<first.width && card(1).x>=first.width*0.65)
                            mouseMove(first,first.width-3,first.height/2)
                            tryCompare(item("editorCardMouse-"+zone+"-1"),"containsMouse",true)
                            mouseMove(first,first.width/2,first.height/2)
                            tryCompare(first,"containsMouse",true)
                            verify(card(0).z>card(1).z,"被遮住的卡在原位置顶")
                            compare(card(0).x,0)
                            mouseMove(first,first.width-3,first.height/2)
                            tryCompare(item("editorCardMouse-"+zone+"-1"),"containsMouse",true)
                            verify(card(0).z<card(1).z && card(1).z>card(2).z,"直接扫到下一张卡")
                            mouseMove(grid,grid.width-2,grid.height-2)
                            tryCompare(card(1),"z",1)
                        }
                    }
                }
                if(count===60){
                    // 只在两张卡重叠的部分右键，随后从露出的区域拖动另一张卡。
                    const first=item("editorCardMouse-2-0")
                    mouseClick(first,first.width-3,first.height/2,Qt.RightButton)
                    tryVerify(()=>client.deckEditor.data.side.length===14)
                    verify(!client.deckEditor.data.side.includes(14558127))
                    testDriver.dragCard(item("editorCardMouse-0-0"),item("editorZone-2"))
                    tryVerify(()=>client.deckEditor.data.main.length===59 && client.deckEditor.data.side.length===15)
                }
                dialog.close()
            }
            client.deckEditor.clear()
            verify(item("chatPanel").visible)
        }
        function test_crossCardsToReadDetails() {
            const editor = item("deckEditorDialog")
            client.deckEditor.clear()
            client.deckEditor.add(10045474,-1)
            client.deckEditor.add(14558127,-1)
            editor.open()
            tryCompare(editor,"opened",true)
            editor.matches = [client.cardInfo(23434538),client.cardInfo(53129443)]
            const results = item("deckSearchResults")
            tryCompare(results,"count",2)
            waitForRendering(ui.contentItem)
            const first = item("editorCardMouse-0-0"), second = item("editorCardMouse-0-1")
            const body = findChild(editor,"editorEffectText")
            mouseMove(results,results.cellWidth*1.5,38)
            tryVerify(()=>client.detail.code===53129443)
            mouseMove(results,results.cellWidth/2,38)
            mouseMove(second,second.width-6,20)
            verify(second.containsMouse)
            // 连续横穿同一张卡，总时长超过 50 毫秒，单次移动间隔留出调度余量。
            for (let i=1;i<=4;++i) {
                wait(20)
                mouseMove(second,second.width*(1-i/5),20)
                compare(client.detail.code,53129443)
            }
            mouseMove(first,first.width/2,20)
            verify(first.containsMouse)
            mouseMove(body,10,10)
            wait(200)
            compare(client.detail.code,53129443)
            const pos = body.positionToRectangle(body.getText(0,body.length).indexOf("神艺"))
            mouseClick(body,pos.x+4,pos.y+pos.height/2)
            tryCompare(item("deckSeriesFilter"),"visible",true)
            waitForRendering(item("deckSeriesFilter"))
            mouseClick(item("deckSeriesFilter"))
            tryCompare(item("deckSeriesFilter"),"visible",false)
            mouseMove(second,second.width/2,20)
            tryVerify(()=>client.detail.code===14558127)
            mouseMove(first,first.width/2,20)
            mouseClick(first)
            compare(client.detail.code,10045474)
            editor.close()
            client.deckEditor.clear()
        }
        function test_deckReorderPreservesSlots() {
            const editor=client.deckEditor,dialog=item("deckEditorDialog")
            editor.clear()
            try {
                for (const code of [89631139,14558127,46986414])verify(editor.add(code))
                dialog.open()
                const first=item("editorCard-0-0"),second=item("editorCard-0-1")
                verify(editor.move(0,1,0,3))
                compare(item("editorCard-0-0"),first)
                compare(item("editorCard-0-1"),second)
                compare(second.modelData.code,46986414)
                verify(editor.undo())
                compare(second.modelData.code,14558127)
                verify(editor.remove(0,0))
                compare(item("editorCard-0-0"),first)
                compare(first.modelData.code,14558127)
            } finally {dialog.close();editor.clear()}
        }
        function test_editorClosedSearchKeepsDuelDetail() {
            const editor=client.deckEditor, dialog=item("deckEditorDialog")
            const query=item("deckSearchInput"), panel=item("cardInformationPanel")
            editor.clear()
            try {
                verify(editor.add(89631139))
                dialog.open()
                mouseClick(item("resetDeckFilters"))
                query.text="14558127"
                tryVerify(()=>dialog.matches.length===1 && dialog.matches[0].code===14558127)
                compare(client.detail.code,14558127)
                // 清空触发延迟检索，立刻退出并查看场上另一张卡。
                query.text=""
                dialog.close()
                // 光标停在详情面板，避免触发另一张手牌的悬停预览。
                mouseMove(panel,panel.width/2,panel.height/2)
                client.hoverCard(33)
                compare(dialog.matches.length,1)
                compare(client.detail.code,46986414)
                compare(panel.card.code,46986414)
                tryVerify(()=>dialog.matches.length>1)
                verify(!dialog.visible && dialog.matches[0].code!==46986414)
                compare(client.detail.code,46986414)
                compare(panel.card.code,46986414)
                dialog.open()
                compare(client.detail.code,89631139)
                compare(item("editorCard-0-0").modelData.code,89631139)
            } finally { query.text=""; dialog.close(); editor.clear() }
        }
        function test_editorReopenReusesSlotsAndResults() {
            const editor=client.deckEditor, dialog=item("deckEditorDialog")
            const results=item("deckSearchResults"), query=item("deckSearchInput")
            editor.clear()
            try {
                verify(editor.add(89631139))
                dialog.open()
                mouseClick(item("resetDeckFilters"))
                waitForRendering(ui.contentItem)
                const slot=item("editorCard-0-0"), hit=results.itemAtIndex(0)
                verify(!!hit)
                dialog.close()
                waitForRendering(ui.contentItem)
                dialog.open()
                waitForRendering(ui.contentItem)
                compare(item("editorCard-0-0"),slot)
                compare(results.itemAtIndex(0),hit)
                compare(client.detail.code,89631139)
                // 检索防抖尚未触发就退出，重开仍应立即应用新条件和新牌表。
                query.text="14558127"
                dialog.close()
                editor.clear()
                verify(editor.add(46986414))
                dialog.open()
                compare(item("editorCard-0-0").modelData.code,46986414)
                compare(client.detail.code,46986414)
                compare(dialog.matches[0].code,14558127)
                compare(results.count,1)
            } finally { query.text=""; dialog.close(); editor.clear() }
        }
        function test_editorChangingResultsDuringClick() {
            const editor=client.deckEditor, dialog=item("deckEditorDialog")
            const query=item("deckSearchInput"), results=item("deckSearchResults")
            editor.clear()
            try {
                dialog.open()
                query.text="46986414"; query.accepted()
                tryCompare(results,"count",1)
                waitForRendering(ui.contentItem)
                const slot=results.itemAtIndex(0)
                verify(!!slot)
                mousePress(slot,10,10)
                query.text="14558127"; query.accepted()
                compare(results.itemAtIndex(0),slot)
                compare(slot.card.code,14558127)
                const art=findChild(slot,"cardArtwork")
                compare(art.record.code,46986414)
                mouseRelease(slot,10,10)
                compare(art.record.code,14558127)
                compare(editor.data.main.length,0)
                mouseClick(slot,10,10)
                compare(editor.data.main,[14558127])
            } finally { query.text=""; dialog.close(); editor.clear() }
        }
        function test_deckEditorSearchAndTransfer() {
            client.deckEditor.clear()
            const dialog=item("deckEditorDialog")
            dialog.open();tryCompare(dialog,"opened",true)
            const results=item("deckSearchResults")
            tryVerify(()=>results.count>0)
            waitForRendering(ui.contentItem);wait(50)
            mouseClick(results,80,40)
            tryCompare(client.deckEditor,"dirty",true)
            compare(client.deckEditor.data.main.length,1)
            mouseClick(results,80,40,Qt.RightButton)
            compare(client.deckEditor.data.side.length,1)
            wait(50);waitForRendering(ui.contentItem)
            const main=findChild(dialog.contentItem,"editorZone-0")
            const side=findChild(dialog.contentItem,"editorZone-2")
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/deck-initial.png")
            verify(main.width>200,"主卡组宽度 "+main.width);verify(side.height>20,"副卡组高度 "+side.height)
            testDriver.dragCard(findChild(dialog.contentItem,"editorCardMouse-0-0"),side)
            tryCompare(client.deckEditor,"data",{main:[],extra:[],side:[10045474,10045474]})
            compare(client.deckEditor.data.main.length,0)
            ui.width=1440;ui.height=940;wait(100)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/deck-editor.png")
            dialog.close();tryCompare(dialog,"visible",false);client.deckEditor.clear()
        }
        function test_exitWithUnsavedDeckCanReturnWithoutLosingCards() {
            client.deckEditor.clear();client.deckEditor.add(89631139)
            const before=JSON.stringify(client.deckEditor.data)
            ui.close()
            const dialog=item("exitDialog")
            tryCompare(dialog,"opened",true);verify(ui.visible)
            verify(!dialog.confirmation, "未保存卡组需要保留信息和保存入口")
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/exit-unsaved.png")
            mouseClick(findChild(dialog.contentItem,"exitCancelButton"))
            tryCompare(dialog,"visible",false)
            compare(JSON.stringify(client.deckEditor.data),before);verify(client.deckEditor.hasUnsavedDraft)
            client.deckEditor.clear()
        }
        function test_exitRightClickDoesNotAnswerUnderlyingEffect() {
            client.deckEditor.clear();client.deckEditor.add(89631139)
            const effect=createTemporaryObject(responseComponent,ui.contentItem,{session:testSession})
            testSession.request={serial:9001,message:12,min:1,max:1,title:"发动效果？",options:[{label:"是"},{label:"否"}]}
            tryCompare(effect,"opened",true)
            ui.close();const dialog=item("exitDialog");tryCompare(dialog,"opened",true)
            mouseClick(dialog.contentItem,10,10,Qt.RightButton)
            verify(dialog.opened)
            mouseClick(findChild(dialog.contentItem,"exitCancelButton"))
            tryCompare(dialog,"visible",false)
            compare(testSession.answerCount,0);compare(testSession.request.serial,9001);verify(effect.visible)
            testSession.request=({});tryCompare(effect,"visible",false);client.deckEditor.clear()
        }
        function test_editorAdvancedSearchAndCheckAtMinimumSize() {
            const dialog=item("deckEditorDialog");dialog.open();tryCompare(dialog,"opened",true)
            const input=item("attackMinFilter"),results=item("deckSearchResults")
            const advanced=item("advancedDeckFilters")
            verify(!input.visible)
            const bar=item("editorToolbar")
            const buttons=Array.from(bar.children).filter(c=>c.caption)
            compare(buttons.map(c=>c.text),["撤销","排序","新建","重命名","删除","导入导出","另存为","保存"])
            const transfer=item("deckTransferButton")
            mouseClick(transfer)
            const menu=item("deckTransferMenu")
            tryCompare(menu,"opened",true)
            const entries=["importDeckFile","importDeckLink","exportDeckFile","copyDeckLink"].map(name=>findChild(menu.contentItem,name))
            compare(entries.map(e=>e.text),["从文件导入","从链接导入","导出为文件","导出为链接"])
            for(let i=0;i<entries.length;++i) {
                verify(entries[i].visible && entries[i].x===entries[0].x)
                if(i)verify(entries[i].y>=entries[i-1].y+entries[i-1].height)
            }
            menu.close()
            for(const button of buttons) {
                verify(button.visible && button.width>=button.implicitWidth-1,button.text)
                verify(button.x+button.width<=bar.width,button.text)
            }
            verify(advanced.caption && item("resetDeckFilters").caption)
            compare(advanced.text,"进阶")
            compare(findChild(dialog,"deckSearchEffects"),null)
            const query=item("deckSearchInput")
            query.text="把1张「神艺」卡加入手卡"
            tryCompare(results,"count",1)
            compare(dialog.matches[0].code,53129443)
            query.clear()
            mouseClick(advanced);tryCompare(input,"visible",true)
            const scale=item("scaleFilter")
            verify(!scale.visible)
            mouseClick(item("deckType-1"))
            tryCompare(scale,"visible",true)
            waitForRendering(scale)
            compare(scale.lower,-1)
            const zero=item("deckScale-0")
            mouseClick(zero); compare(scale.lower,0); compare(scale.upper,0)
            mouseClick(zero); compare(scale.lower,-1)
            mouseClick(item("deckSubtype-1-16777216"))
            mouseClick(item("deckScale-13"))
            compare(scale.lower,13)
            mouseClick(item("deckSubtype-1-16777216"))
            verify(scale.visible)
            compare(scale.lower,-1); compare(scale.upper,-1)
            mouseClick(item("deckType-0"))
            verify(!scale.visible)
            input.text="4000";tryCompare(results,"count",0)
            input.text="2500";tryVerify(()=>results.count>0)
            verify(results.height>80,"最小窗口下搜索结果仍须有可见空间")
            compare(findChild(dialog.contentItem,"deckCheckButton"),null)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/deck-editor-embedded.png")
            mouseClick(item("resetDeckFilters"));compare(input.text,"")
            mouseClick(advanced);tryCompare(input,"visible",false)
            dialog.close();tryCompare(dialog,"visible",false)
        }
        function test_editorLimitsAndMarkerFilters() {
            client.deckEditor.clear()
            client.deckEditor.banlistIndex=0
            const dialog=item("deckEditorDialog")
            dialog.open()
            tryCompare(dialog,"opened",true)
            const results=item("deckSearchResults")
            mouseClick(item("resetDeckFilters"))
            const advanced=item("advancedDeckFilters")
            verify(!item("deckLimitFilter-0").visible)
            verify(!item("deckLinkPicker").visible)
            mouseClick(advanced)
            waitForRendering(item("deckLimitFilter-0"))
            mouseClick(item("deckLimitFilter-0"))
            tryCompare(results,"count",1)
            mouseClick(item("deckLimitFilter-1"))
            tryCompare(results,"count",2)
            const free=item("deckLimitFilter-3")
            mouseClick(free)
            verify(free.selected && results.count > 2)
            const combined=results.count
            mouseClick(item("deckLimitFilter-1"))
            mouseClick(item("deckLimitFilter-0"))
            tryCompare(results,"count",combined-2)
            mouseClick(item("deckLimitFilter-0"))
            mouseClick(item("deckLimitFilter-1"))
            mouseClick(free)
            tryCompare(results,"count",2)
            client.deckEditor.banlistIndex=1
            tryCompare(results,"count",0)
            client.deckEditor.banlistIndex=0
            mouseClick(item("resetDeckFilters"))
            mouseClick(advanced)
            mouseClick(item("deckType-1"))
            const picker=item("deckLinkPicker"), scale=item("scaleFilter")
            const link=item("deckSubtype-1-67108864")
            waitForRendering(link)
            verify(!picker.visible && !scale.visible && item("deckLevel-13").visible)
            mouseClick(link)
            verify(!picker.visible && !scale.visible)
            mouseClick(link)
            mouseClick(advanced)
            waitForRendering(picker)
            verify(picker.visible && scale.visible)
            const positions=()=>[picker, scale, item("deckLevel-13"), results].map(
                o=>o.mapToItem(ui.contentItem,0,0))
            const fixed=positions()
            for (const bit of [0x40,0x2000,0x800000,0x1000000,0x4000000]) {
                const frame=item("deckSubtype-1-"+bit)
                for (let i=0; i<2; ++i) {
                    mouseClick(frame)
                    waitForRendering(frame)
                    verify(picker.visible && scale.visible)
                    compare(positions(),fixed)
                }
            }
            const arrow=item("deckLinkMarker-64")
            waitForRendering(arrow)
            verify(item("deckLinkPicker").width <= 85)
            for (const bit of [64,128,256,8,32,1,2,4]) {
                const direction=item("deckLinkMarker-"+bit)
                verify(direction.width >= 24 && direction.height >= 24)
                mouseClick(direction)
                verify(direction.selected)
                mouseClick(direction)
                verify(!direction.selected)
            }
            mouseClick(arrow)
            mouseClick(item("deckLinkMarker-4"))
            verify(arrow.selected && item("deckLinkMarker-4").selected)
            mouseClick(advanced)
            verify(!picker.visible && !scale.visible && advanced.filtered)
            mouseClick(advanced)
            waitForRendering(picker)
            verify(arrow.selected && item("deckLinkMarker-4").selected)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/marker-filters.png")
            mouseClick(item("clearLinkMarkers"))
            verify(!arrow.selected && !item("deckLinkMarker-4").selected && !advanced.filtered)
            mouseClick(link)
            mouseClick(arrow)
            mouseClick(link)
            verify(picker.visible && !arrow.selected)
            mouseClick(arrow)
            mouseClick(item("deckType-2"))
            verify(!picker.visible && !scale.visible && !arrow.selected)
            mouseClick(item("deckType-4"))
            verify(!picker.visible && !scale.visible)
            mouseClick(item("deckType-1"))
            verify(picker.visible && scale.visible)
            mouseClick(item("resetDeckFilters"))
            mouseClick(advanced)
            dialog.close()
            tryCompare(dialog,"visible",false)
        }
        function test_editorLimitBadgesFollowSelectedList() {
            client.deckEditor.clear();client.deckEditor.banlistIndex=0
            const codes=[10045474,89631139,14558127]
            for(const code of codes) client.deckEditor.add(code)
            const dialog=item("deckEditorDialog");dialog.open();tryCompare(dialog,"opened",true)
            const sources=new Set()
            for(let i=0;i<codes.length;++i) {
                const badge=findChild(dialog.contentItem,"deckLimit-0-"+i)
                const searchBadge=item("searchLimit-"+codes[i])
                tryCompare(badge,"limit",i);verify(badge.visible)
                tryCompare(searchBadge,"limit",i)
                tryCompare(badge,"status",Image.Ready)
                tryCompare(searchBadge,"status",Image.Ready)
                for(const marker of [badge,searchBadge]) {
                    compare(marker.width,Math.max(15,Math.round(marker.parent.width*0.37)))
                    compare(marker.height,marker.width)
                }
                compare(badge.source,searchBadge.source)
                sources.add(String(badge.source))
            }
            compare(sources.size,3)
            client.deckEditor.banlistIndex=1
            for(let i=0;i<codes.length;++i) {
                const searchBadge=item("searchLimit-"+codes[i])
                tryCompare(searchBadge,"limit",3);verify(!searchBadge.visible)
                const badge=findChild(dialog.contentItem,"deckLimit-0-"+i)
                tryCompare(badge,"limit",3);verify(!badge.visible)
            }
            client.deckEditor.banlistIndex=0;dialog.close();tryCompare(dialog,"visible",false);client.deckEditor.clear()
        }
        function test_editorDeckSelectionOpensImmediately() {
            const files=client.deckFiles();verify(files.length>=2)
            verify(client.deckEditor.open(files[0].file))
            const dialog=item("deckEditorDialog");dialog.open();waitForRendering(ui.contentItem);wait(50)
            const list=item("editorDeckList")
            mouseClick(list);tryCompare(list.popup,"opened",true)
            tryVerify(()=>findChild(list.popup.contentItem,"deckChoice-1")!==null)
            const choice=findChild(list.popup.contentItem,"deckChoice-1")
            waitForRendering(choice)
            verify(findChild(list.popup.contentItem,"deckChoice-0").current)
            verify(!choice.current)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/deck-chooser.png")
            const first=findChild(list.popup.contentItem,"deckChoice-0")
            const filter=findChild(list.popup.contentItem,"editorDeckFilter")
            mouseMove(filter,40,16)
            for(const entry of [first,choice,first,choice]) {
                mouseMove(entry,58,entry.height/2)
                tryVerify(()=>entry.hovered && entry.highlighted)
                mouseMove(entry,entry.width-48,entry.height/2)
                verify(first.visible && choice.visible && entry.hovered)
            }
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/deck-hover.png")
            mouseClick(choice)
            tryCompare(client.deckEditor,"file",files[1].file)
            verify(!!client.deckEditor.fileTimes.modified)
            dialog.close();client.deckEditor.clear()
        }
        function test_editorFilterByDeckName() {
            ui.requestActivate()
            tryCompare(ui,"active",true)
            const files=client.deckFiles()
            verify(client.deckEditor.open(files[0].file))
            const dialog=item("deckEditorDialog")
            dialog.open();waitForRendering(ui.contentItem)
            const list=item("editorDeckList")
            mouseClick(list);tryCompare(list.popup,"opened",true)
            const filter=findChild(list.popup.contentItem,"editorDeckFilter")
            filter.text="不存在的卡组";tryCompare(list,"count",0)
            const clear=findChild(filter,"clearDeckName")
            verify(!!clear && clear.visible)
            mouseClick(clear)
            tryCompare(list,"count",files.length)
            verify(filter.activeFocus)
            filter.text=files[1].name.toUpperCase();tryCompare(list,"count",1)
            compare(String(client.deckEditor.file),String(files[0].file))
            waitForRendering(list.popup.contentItem)
            mouseClick(findChild(list.popup.contentItem,"deckChoice-0"))
            tryCompare(client.deckEditor,"file",files[1].file)
            tryCompare(list,"count",files.length)
            mouseClick(list);tryCompare(list.popup,"opened",true)
            filter.text="test-"
            tryCompare(list,"count",2)
            keyClick(Qt.Key_Down)
            keyClick(Qt.Key_Down)
            keyClick(Qt.Key_Up)
            if(captureDirectory){wait(100);grabImage(ui.contentItem).save(captureDirectory+"/deck-keyboard.png")}
            compare(String(client.deckEditor.file),String(files[1].file))
            testDriver.pressReturn(filter)
            tryCompare(list.popup,"visible",false)
            tryCompare(client.deckEditor,"file",files[0].file)
            dialog.close();client.deckEditor.clear()
        }
        function test_roomNicknameTracksAccount() {
            const dialog=item("connectionDialog")
            const nickname=findChild(dialog.contentItem,"playerNickname")
            const original=accountFixture.loggedIn
            dialog.account=accountFixture
            function show(){dialog.open();tryCompare(dialog,"opened",true)}
            function hide(){dialog.close();tryCompare(dialog,"visible",false)}
            try {
                accountFixture.loggedIn=false
                show();compare(nickname.text,"Player");hide()
                accountFixture.loggedIn=true
                show();compare(nickname.text,accountFixture.username)
                nickname.text="自定义昵称";hide()
                show();compare(nickname.text,"自定义昵称");hide()
                accountFixture.loggedIn=false
                show();compare(nickname.text,"Player")
            } finally {
                hide();dialog.account=Qt.binding(()=>client.mycard)
                accountFixture.loggedIn=original
            }
        }
        function test_roomDialogFitsBothModes() {
            ui.requestActivate()
            const dialog=item("connectionDialog")
            dialog.open();tryCompare(dialog,"opened",true)
            verify(dialog.height * ui.uiScale<=ui.height-32)
            const button=findChild(dialog.contentItem,"joinRoomButton")
            verify(button.enabled)
            if(!dialog.creating)tryVerify(()=>findChild(dialog.contentItem,"roomParameter").activeFocus)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/join-room.png")
            const tabs=findChild(dialog.contentItem,"roomTabs");tabs.currentIndex=1;waitForRendering(ui.contentItem)
            verify(dialog.height * ui.uiScale<=ui.height-32)
            // 0.85 缩放下映射到底边可能多出一个浮点末位。
            tryVerify(()=>button.mapToItem(dialog.contentItem,0,button.height).y<=dialog.contentItem.height+1e-9)
            wait(120)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/create-room.png")
            compare(findChild(dialog.contentItem,"roomMode").currentIndex,1)
            const advanced = findChild(dialog.contentItem, "roomAdvanced")
            mouseClick(advanced)
            verify(!findChild(dialog.contentItem,"roomLocation"))
            verify(!findChild(dialog.contentItem,"serverAddress").visible)
            wait(120)
            waitForRendering(ui.contentItem)
            verify(button.mapToItem(dialog.contentItem,0,0).y+button.height<=dialog.contentItem.height+1)
            verify(dialog.height * ui.uiScale<=ui.height-32)
            const lp=findChild(dialog.contentItem,"roomLife")
            verify(lp.editable)
            mouseClick(lp.down.indicator); compare(lp.value,7999)
            mouseClick(lp.up.indicator); compare(lp.value,8000)
            const mode=findChild(dialog.contentItem,"roomMode")
            mode.currentIndex=2; compare(lp.value,16000)
            mouseClick(lp.down.indicator); compare(lp.value,15999)
            mode.currentIndex=1; compare(lp.value,8000)
            mode.currentIndex=2; compare(lp.value,15999)
            mouseClick(lp.up.indicator); compare(lp.value,16000)
            mode.currentIndex=1
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/room-advanced.png")
            advanced.checked = false
            tabs.currentIndex=0
            dialog.close();tryCompare(dialog,"visible",false)
        }
        function test_waveAnimationReusesPaintedEdges() {
            const activity=createTemporaryObject(activityComponent,ui.contentItem,{visible:true,x:80,y:80})
            findChild(activity,"waveTimeline").stop()
            let paints=0
            function countPaint() { ++paints }
            function observe(item) {
                if(item instanceof Canvas) item.paint.connect(countPaint)
                for(const child of item.children)observe(child)
            }
            observe(activity)
            tryVerify(()=>paints>0)
            waitForRendering(activity)
            paints=0
            for(const phase of [0.18,0.4,0.72,0.95]) {
                activity.waveProgress=phase
                waitForRendering(activity)
            }
            compare(paints,0,"波纹扩散只变换已绘制的边缘")
            activity.width*=1.5
            activity.height*=1.5
            tryVerify(()=>paints>0,1000,"尺寸改变需要重画")
        }
        function test_activityGeometryScalesWithCard() {
            const activity=createTemporaryObject(activityComponent,ui.contentItem)
            activity.waveProgress=0.5
            const stroke=activity.strokeWidth,spread=activity.waveSpread,padding=activity.wavePadding
            for(const scale of [0.5,1,1.5,2]) {
                activity.width=80*scale;activity.height=80*254/177*scale
                verify(Math.abs(activity.strokeWidth-stroke*scale)<0.001)
                verify(Math.abs(activity.waveSpread-spread*scale)<0.001)
                verify(Math.abs(activity.wavePadding-padding*scale)<0.001)
            }
            activity.visible=true
            const before=activity.waveSpread
            wait(160)
            verify(activity.waveSpread!==before,"可发动光波必须向外扩散，不能仅改变透明度")
        }
        function test_unrankedPlayerRating() {
            testDriver.resetAvatarRequests()
            const backdrop=createTemporaryObject(playerHudBackdrop,ui.contentItem,{width:460,height:360})
            const hud=createTemporaryObject(playerHudComponent,backdrop,{x:20,y:18,width:420,live:true,account:ratedAccount,
                info:{started:true,firstPlayer:0,ownLP:8000,opponentLP:8000,ownName:"known",opponentName:"missing",
                      timeLimit:300,ownTime:300,opponentTime:300}})
            for (const player of [0,1]) {
                const rating=findChild(hud,"playerRating-"+player)
                rating.endpoint=testDriver.ratingFixtureEndpoint()
                rating.lookupEnabled=true
            }
            const unranked=findChild(hud,"playerRating-1")
            tryVerify(()=>testDriver.avatarRequestCount("/rating/missing")===1 && !unranked.pendingRequest)
            tryCompare(findChild(hud,"playerRatingLabel-0"),"text","D.P 1186")
            waitForRendering(hud)
            if(captureDirectory)grabImage(backdrop).save(captureDirectory+"/unranked.png")
            const label=findChild(hud,"playerRatingLabel-1")
            compare(label.text,"D.P 1000")
            verify(label.visible)
            compare(unranked.rank,-1)
            compare(unranked.winRate,-1)
            hud.accountUsername="missing"
            hud.homeProfile=true
            tryCompare(findChild(hud,"playerRating-0"),"points",1000)
            compare(findChild(hud,"homePoints").text,"D.P 1000")
            compare(findChild(hud,"homeAccountMetric-0").text,"排名 —")
            compare(findChild(hud,"homeAccountMetric-1").text,"胜率 —")
        }
        function test_accountRatingHidesInvalidAndIgnoresOldReply() {
            const rating=createTemporaryObject(ratingComponent,ui.contentItem,{endpoint:testDriver.ratingFixtureEndpoint(),accountName:"known"})
            tryCompare(rating,"points",1186)
            verify(rating.available)
            compare(rating.rank,552);compare(rating.winRate,60)
            for(const name of ["missing","noPoints","emptyPoints","initialZero","unrankedScore"]) {
                const generation=rating.generation
                rating.accountName=name
                tryVerify(()=>rating.generation>generation && !rating.pendingRequest)
                compare(rating.points,name==="unrankedScore" ? 1125 : 1000)
                compare(rating.rank,-1);compare(rating.winRate,-1)
            }
            for(const name of ["invalid","broken","offline"]) {
                rating.accountName=name
                tryCompare(rating,"points",-1)
                wait(100);verify(!rating.available)
                compare(rating.rank,-1);compare(rating.winRate,-1)
            }
            rating.accountName="slow";wait(25)
            rating.accountName="zero";tryCompare(rating,"points",0)
            wait(200);compare(rating.points,0);verify(rating.available)
            rating.lookupEnabled=false;tryCompare(rating,"available",false)
        }
        function test_homeRatingAfterMatch() {
            testDriver.resetAvatarRequests()
            const hud=createTemporaryObject(playerHudComponent,ui.contentItem,{
                account:ratedAccount,
                live:true,info:{ownName:"settling",ownLP:8000}})
            const rating=findChild(hud,"playerRating-0")
            rating.endpoint=testDriver.ratingFixtureEndpoint()
            rating.lookupEnabled=true
            tryCompare(rating,"points",1100)
            ratedAccount.matchFinished()
            hud.homeProfile=true
            tryVerify(()=>testDriver.avatarRequestCount("/rating/settling")===2)
            compare(findChild(hud,"homePoints").text,"D.P 1100")
            tryCompare(rating,"points",1186)
            compare(findChild(hud,"homePoints").text,"D.P 1186")
            compare(findChild(hud,"homeAccountMetric-0").text,"排名 552")
            compare(findChild(hud,"homeAccountMetric-1").text,"胜率 60.0%")
            if(captureDirectory)grabImage(hud).save(captureDirectory+"/home-after-match.png")
        }
        function test_ratingRetryStopsOnAccountChange() {
            testDriver.resetAvatarRequests()
            const rating=createTemporaryObject(ratingComponent,ui.contentItem,{
                endpoint:testDriver.ratingFixtureEndpoint(),accountName:"offline"})
            tryVerify(()=>testDriver.avatarRequestCount("/rating/offline")===1 && !rating.pendingRequest)
            rating.points=1100
            rating.refreshAfterMatch()
            tryVerify(()=>testDriver.avatarRequestCount("/rating/offline")===2 && !rating.pendingRequest)
            compare(rating.points,1100)
            rating.accountName="zero"
            tryCompare(rating,"points",0)
            wait(1700)
            compare(testDriver.avatarRequestCount("/rating/zero"),1)
            compare(testDriver.avatarRequestCount("/rating/offline"),2)
        }
        function test_liveAccountRating() {
            if(!testDriver.liveAvatarProbeEnabled()) { skip("仅显式启用时访问 MyCard 分数接口"); return }
            const rating=createTemporaryObject(ratingComponent,ui.contentItem,{accountName:"水橋パルスィ"})
            tryCompare(rating,"available",true,15000)
        }
        function test_accountAvatarUsesAccountLookupAndIgnoresOldReply() {
            const avatar=createTemporaryObject(avatarComponent,ui.contentItem,{endpoint:testDriver.avatarFixtureEndpoint(),accountName:"水橋パルスィ"})
            tryCompare(avatar,"imageSource","https://example.com/own.png")
            avatar.accountName="missing"
            tryCompare(avatar,"imageSource","")
            wait(150)
            compare(avatar.imageSource,"")
            avatar.accountName="水橋パルスィ"
            wait(30)
            avatar.accountName="另一位玩家"
            tryCompare(avatar,"imageSource","https://example.com/other.png")
            wait(180)
            compare(avatar.imageSource,"https://example.com/other.png")
            avatar.lookupEnabled=false
            tryCompare(avatar,"imageSource","")
        }
        function test_liveAccountAvatar() {
            if(!testDriver.liveAvatarProbeEnabled()) { skip("仅显式启用时访问 MyCard 头像接口"); return }
            const avatar=createTemporaryObject(avatarComponent,ui.contentItem,{accountName:"水橋パルスィ"})
            tryCompare(avatar,"status",Image.Ready,20000)
            verify(String(avatar.imageSource).indexOf("/avatars/")>=0)
        }
        function test_duelLogCanOpenAndCloseWithoutChangingPrompt() {
            const requestBefore=JSON.stringify(client.session.request)
            const dialog=item("duelLogDialog")
            mouseClick(item("duelLogButton"))
            tryCompare(dialog,"opened",true)
            compare(findChild(dialog.contentItem,"duelLogList").count,client.session.duelHistory.length)
            mouseClick(findChild(dialog.header,"duelLogCloseButton"))
            tryCompare(dialog,"visible",false)
            compare(JSON.stringify(client.session.request),requestBefore)
        }
        function test_accountAvatarRecoversFromTemporaryFailure() {
            testDriver.resetAvatarRequests()
            const avatar=createTemporaryObject(avatarComponent,ui.contentItem,{endpoint:testDriver.avatarFixtureEndpoint(),accountName:"retry"})
            tryCompare(avatar,"imageSource","https://example.com/other.png",5000)
            verify(testDriver.avatarRequestCount("retry")>=2)
        }
        function test_accountAvatarRetriesStopForMissingOrChangedAccount() {
            testDriver.resetAvatarRequests()
            const avatar=createTemporaryObject(avatarComponent,ui.contentItem,{endpoint:testDriver.avatarFixtureEndpoint(),accountName:"offline"})
            tryVerify(()=>testDriver.avatarRequestCount("offline")>=1)
            avatar.accountName="missing"
            tryVerify(()=>testDriver.avatarRequestCount("missing")>=1)
            wait(1800)
            compare(testDriver.avatarRequestCount("offline"),1)
            compare(testDriver.avatarRequestCount("missing"),1)
            compare(avatar.imageSource,"")
        }
        function test_accountAvatarRetryBudgetIsBounded() {
            testDriver.resetAvatarRequests()
            const avatar=createTemporaryObject(avatarComponent,ui.contentItem,{endpoint:testDriver.avatarFixtureEndpoint(),accountName:"offline",retryDelay:30})
            tryCompare(avatar,"attempts",3)
            wait(250)
            compare(testDriver.avatarRequestCount("offline"),3)
            compare(avatar.imageSource,"")
            avatar.lookupEnabled=false
            wait(100)
            compare(testDriver.avatarRequestCount("offline"),3)
        }
        function test_compactOptionsFitContent() {
            const lists=[["特殊召唤","场地回到手卡"],["宣言2个","宣言3个","宣言4个"],["特殊召唤","从自己的手卡选择一张卡送去墓地，然后从卡组选择一只怪兽加入手卡。"]]
            for(const [i,labels] of lists.entries()) {
                testSession.request={serial:920+i,message:14,title:"选择效果或选项",min:1,max:1,options:labels.map(label=>({label}))}
                const dialog=createTemporaryObject(responseComponent,ui.contentItem,{session:testSession})
                tryCompare(dialog,"opened",true)
                compare(dialog.horizontalChoices,i!==2)
                const first=findChild(dialog.contentItem,"responseOption-0")
                const last=findChild(dialog.contentItem,"responseOption-"+(labels.length-1))
                if(i!==2) {
                    compare(first.y,last.y)
                    compare(first.width,last.width)
                    verify(dialog.height<150 && dialog.width<460)
                } else verify(last.y>=first.height)
                verify(last.y+last.height<=last.ListView.view.height+1)
                mouseClick(last)
                compare(testSession.answeredChoices,[labels.length-1])
                dialog.destroy()
            }
        }
        function test_maskChoicesFitAndSubmitAtRequiredCount() {
            for(const count of [7,26]) {
                testSession.request={serial:950+count,message:count===7?141:140,mode:"mask",title:"宣言",min:4,max:4,
                    options:Array.from({length:count},(_,i)=>({label:count===7?"地水炎风光暗神"[i]:"选项"+i,attributeIndex:i}))}
                const dialog=createTemporaryObject(responseComponent,ui.contentItem,{session:testSession})
                tryCompare(dialog,"opened",true)
                const last=findChild(dialog.contentItem,"maskChoice-"+(count-1))
                if(count===7)compare(last.y,findChild(dialog.contentItem,"maskChoice-0").y)
                const point=last.mapToItem(dialog.contentItem,0,0)
                verify(point.y>=0 && point.y+last.height<=dialog.contentItem.height+1,"所有种族／属性无需滚动即可看到")
                mouseClick(findChild(dialog.contentItem,"maskChoice-0"))
                mouseClick(findChild(dialog.contentItem,"maskChoice-0"))
                compare(dialog.selected.length,0)
                for(let i=0;i<3;++i) mouseClick(findChild(dialog.contentItem,"maskChoice-"+i))
                mouseClick(last,10,10,Qt.RightButton)
                compare(dialog.selected,[0,1])
                mouseClick(findChild(dialog.contentItem,"maskChoice-2"))
                compare(findChild(dialog.contentItem,"maskProgress").text,"3 / 4")
                if(count===7) {
                    for(let i=0;i<count;++i) {
                        const flag=findChild(dialog.contentItem,"maskChoice-"+i)
                        const check=findChild(flag,"attributeCheck")
                        verify(!!check)
                        compare(check.visible,i<3)
                    }
                    if(captureDirectory) {
                        waitForRendering(ui.contentItem)
                        grabImage(ui.contentItem).save(captureDirectory+"/duel-attributes.png")
                    }
                }
                compare(testSession.request.serial,950+count)
                mouseClick(last)
                compare(testSession.answeredChoices,[0,1,2,count-1])
                dialog.destroy()
            }
        }
        function test_counterSelectionSubmitsTotalWithoutConfirmation() {
            testSession.request={serial:980,mode:"counters",title:"移除指示物",min:0,max:0,counterRequired:3,options:[{label:"甲",code:89631139,available:2},{label:"乙",code:89631139,available:4}]}
            const dialog=createTemporaryObject(responseComponent,ui.contentItem,{session:testSession})
            tryCompare(dialog,"opened",true)
            const rows=findChild(dialog.contentItem,"counterList")
            verify(rows.contentHeight<=rows.height+1,"两个候选时应完整显示末行卡图和按钮")
            compare(rows.orientation,ListView.Horizontal)
            compare(rows.contentWidth,rows.width)
            verify(dialog.background.openSides && !dialog.background.framed)
            const card=findChild(rows,"counterCard-0"), plus=findChild(rows,"counterPlus-0")
            const undo=findChild(dialog.contentItem,"counterUndo"), reset=findChild(dialog.contentItem,"counterReset")
            verify(card.height>=130 && card.mapToItem(rows,0,card.height).y<=plus.mapToItem(rows,0,0).y)
            verify(!undo.enabled && !reset.enabled)
            mouseClick(plus)
            mouseClick(plus)
            verify(!plus.enabled)
            compare(findChild(rows,"counterAmount-0").text,"2/2")
            compare(findChild(dialog.contentItem,"counterProgress").text,"2 / 3")
            mouseClick(undo)
            compare(dialog.counterAmounts,[1,0])
            mouseClick(reset)
            compare(dialog.counterAmounts,[0,0])
            mouseClick(findChild(dialog.contentItem,"counterPlus-0"))
            mouseClick(findChild(rows,"counterMinus-0"))
            compare(dialog.counterTotal,0)
            mouseClick(findChild(dialog.contentItem,"counterPlus-0"))
            mouseClick(findChild(dialog.contentItem,"counterPlus-1"))
            verify(!findChild(dialog.contentItem,"viewFieldButton"))
            dialog.covered=true
            tryCompare(dialog,"visible",false)
            dialog.covered=false
            tryCompare(dialog,"opened",true)
            compare(dialog.counterAmounts,[1,1])
            mouseClick(rows,10,10,Qt.RightButton)
            compare(dialog.counterAmounts,[1,0])
            mouseClick(findChild(dialog.contentItem,"counterPlus-1"))
            compare(testSession.answerCount,0)
            mouseClick(findChild(dialog.contentItem,"counterPlus-1"))
            compare(testSession.answeredChoices,[1,2])
            compare(testSession.answerCount,1)
        }
        function test_cardScrollDrag_data() {
            return ["grave","banished","extra","overlay","selection","counters"].map(tag=>({tag}))
        }
        function test_cardScrollDrag(data) {
            const cards=Array.from({length:42},(_,i)=>Object.assign({},client.cardInfo(89631139),{
                code:89631139,index:i,instance:9000+i,sequence:i,known:true,faceDown:false,
                relativePlayer:0,location:i%2 ? 16 : 32,available:2}))
            const vertical=["extra","overlay","selection"].includes(data.tag)
            let view, dialog, tray
            if(data.tag==="counters") {
                testSession.request={serial:989,message:22,mode:"counters",title:"移除指示物",options:cards,counterRequired:2}
                dialog=createTemporaryObject(responseComponent,ui.contentItem,{session:testSession,counterAreaWidth:720})
                tryCompare(dialog,"opened",true)
                view=findChild(dialog.contentItem,"counterList")
            } else {
                const board=createTemporaryObject(boardFixture,ui.contentItem)
                const control=board.control
                tray=control.pileView
                if(data.tag==="selection") {
                    testSession.request={serial:989,message:15,mode:"cards",min:1,max:1,options:cards}
                    tray=control.gallery
                } else if(data.tag==="overlay") {
                    board.field.scene={ownMonsters:[{instance:701,code:89631139,known:true,overlayCards:cards}]}
                    control.browseMaterials(701,0)
                } else {
                    const location=vertical ? 64 : data.tag==="grave" ? 16 : 32
                    board.field.scene={ownExtra:cards,ownGrave:cards,ownBanished:cards}
                    control.browseZone(0,location)
                }
                tryCompare(tray,"opened",true)
                view=findChild(tray,"galleryGrid")
            }
            const bar=vertical ? view.ScrollBar.vertical : view.ScrollBar.horizontal
            tryVerify(()=>bar.visible && bar.size>0 && bar.size<1)
            waitForRendering(view)
            compare(vertical ? bar.width : bar.height,24)
            verify(bar.contentItem.opacity>0.5)
            if(dialog) {
                const plus=findChild(view,"counterPlus-0")
                verify(plus.mapToItem(bar,0,plus.height).y<=0)
            } else if(vertical) {
                const prefix=data.tag==="extra" ? "extraDeckCard-" : data.tag==="selection" ? "galleryCard-" : "overlayCard-"
                for(let i=0;i<cards.length;++i) {
                    const tile=findChild(view,prefix+(data.tag==="overlay" ? 9000+i : i))
                    verify(tile.mapToItem(bar,tile.width,0).x<=0.01)
                }
            } else {
                // 墓地、除外区从最新一张起排，长列表只实例化视口附近的卡片。
                const newest=findChild(view,"card-9041")
                verify(!!newest)
                verify(newest.mapToItem(bar,0,newest.height).y<=0)
            }
            // 从可见滑块两侧的透明留白分别按下，拖到另一端再拖回来。
            for(const forward of [true,false]) {
                const cross=forward ? 2 : 22
                const span=vertical ? bar.height : bar.width
                const start=span*(bar.visualPosition+bar.visualSize/2)
                const end=forward ? span-1 : 1
                mousePress(bar,vertical ? cross : start,vertical ? start : cross)
                verify(bar.pressed)
                mouseMove(bar,vertical ? cross : end,vertical ? end : cross,30)
                mouseRelease(bar,vertical ? cross : end,vertical ? end : cross)
                tryVerify(()=>forward ? (vertical ? view.atYEnd : view.atXEnd)
                                      : (vertical ? view.atYBeginning : view.atXBeginning))
                if(!vertical && !dialog) {
                    const edge=findChild(view,forward ? "card-9000" : "card-9041")
                    verify(!!edge)
                    verify(edge.mapToItem(bar,0,edge.height).y<=0)
                }
                compare(testSession.answerCount,0)
                if(dialog)compare(dialog.counterTotal,0)
                else verify(tray.opened)
            }
        }
        function test_effectScrollVisibility() {
            const panel=createTemporaryObject(translationPanel,ui.contentItem)
            const view=findChild(panel,"detailEffectScroll")
            const bar=view.ScrollBar.vertical
            panel.card={code:89631139,name:"青眼白龙",text:"短卡文"}
            tryCompare(bar,"visible",false)
            panel.card={code:89631139,name:"青眼白龙",text:"这是一段需要向下滚动的卡文。\n".repeat(40)}
            tryCompare(bar,"visible",true)
            fuzzyCompare(bar.height,view.height,1)
            fuzzyCompare(bar.x+bar.width,view.width,1)
            verify(bar.contentItem.opacity>0.5)
            panel.card={code:89631139,name:"青眼白龙",text:"短卡文"}
            tryCompare(bar,"visible",false)
        }
        function test_counterScrollKeepsAmountsAndOriginalOrder() {
            const options=Array.from({length:12},(_,i)=>({code:89631139,available:i+1}))
            testSession.request={serial:981,message:22,mode:"counters",title:"移除 3 个魔力指示物",counterRequired:3,options}
            const dialog=createTemporaryObject(responseComponent,ui.contentItem,{session:testSession,counterAreaWidth:720})
            tryCompare(dialog,"opened",true)
            const rows=findChild(dialog.contentItem,"counterList")
            verify(rows.width<rows.contentWidth && rows.width>=272)
            mouseClick(findChild(rows,"counterPlus-0"))
            rows.positionViewAtEnd()
            tryVerify(()=>rows.atXEnd && !!findChild(rows,"counterPlus-11"))
            mouseClick(findChild(rows,"counterPlus-11"))
            dialog.covered=true
            tryCompare(dialog,"visible",false)
            dialog.covered=false
            tryCompare(dialog,"opened",true)
            verify(rows.atXEnd)
            compare(dialog.counterTotal,2)
            mouseClick(findChild(rows,"counterPlus-11"))
            compare(testSession.answeredChoices,[1,0,0,0,0,0,0,0,0,0,0,2])
            compare(testSession.answeredSerial,981)
            compare(testSession.answerCount,1)
        }
        function test_tagLifeBars() {
            const hud=createTemporaryObject(playerHudComponent,ui.contentItem,{live:true,width:316})
            for(const startLP of [undefined,16000,12000,8000]) {
                hud.info={started:true,tag:true,startLP:startLP,ownLP:8000,opponentLP:20000}
                const own=findChild(hud,"playerLifeBar-0"),other=findChild(hud,"playerLifeBar-1")
                fuzzyCompare(own.width/own.parent.width,8000/(startLP || 16000),0.001)
                compare(other.width,other.parent.width)
            }
        }
        function test_playerHudHighLifeAndLiveMetrics() {
            const hud=createTemporaryObject(playerHudComponent,ui.contentItem,{live:true})
            verify(hud!==null)
            for(const width of [232,280,416]) for(const lp of [0,4000,8000,12500,100000,2147483647]) {
                hud.width=width
                hud.info={started:true,turn:3,turnPlayer:1,firstPlayer:0,
                    ownName:"长昵称玩家abcdefghijk",opponentName:"对方玩家",ownLP:lp,opponentLP:8000,
                    timeLimit:300,ownTime:19,opponentTime:206,timePlayer:0}
                wait(1)
                const value=findChild(hud,"playerLife-0")
                compare(value.text,String(lp))
                verify(value.contentWidth<=value.width+1,"高 LP 必须完整容纳："+lp)
                const bar=findChild(hud,"playerLifeBar-0")
                fuzzyCompare(bar.width/bar.parent.width,Math.min(lp/8000,1),0.001)
                for(const player of [0,1]) {
                    const portrait=findChild(hud,"playerPortrait-"+player),score=findChild(hud,"playerScore-"+player)
                    const lifeTrack=findChild(hud,"playerLifeBar-"+player).parent
                    verify(lifeTrack.width<=score.width-10*hud.hudScale+0.01,"血条右端要避开面板圆角")
                    const timeBar=findChild(hud,"playerTimeBar-"+player)
                    verify(timeBar.visible)
                    compare(timeBar.parent.width,lifeTrack.width)
                    fuzzyCompare(timeBar.parent.y+timeBar.parent.height,score.height-12*hud.hudScale,0.01)
                    fuzzyCompare(timeBar.width/timeBar.parent.width,(player===0?19:206)/300,0.001)
                    compare(lifeTrack.x,timeBar.parent.x)
                    const name=findChild(hud,"playerName-"+player)
                    verify(portrait.y+portrait.height<=name.y)
                    fuzzyCompare(portrait.x+portrait.width/2,name.x+name.width/2,0.01,"头像和昵称居中对齐")
                    const area=findChild(hud,"playerLifeArea-"+player),label=findChild(hud,"playerLife-"+player)
                    const clock=findChild(hud,"playerTime-"+player)
                    for(const metric of [area,lifeTrack,clock,timeBar.parent])
                        fuzzyCompare(metric.x+metric.width/2,portrait.x+portrait.width/2,0.01,"同一玩家各项读数共用中线")
                    verify(label.y>=0 && label.y+label.height<=area.height+1,"数字上下保留空间")
                    compare(String(findChild(hud,"playerAvatar-"+player).imageSource),"")
                }
            }
            for(const player of [0,1])
                verify(!findChild(hud,"playerHandCount-"+player),"记分牌不重复显示手牌数")
            compare(findChild(hud,"playerTime-0").value,"19s")
            compare(findChild(hud,"playerTime-1").value,"206s")
            compare(findChild(hud,"firstBadge-0").text,"先")
            verify(findChild(hud,"firstBadge-0").visible && !findChild(hud,"firstBadge-1").visible)
            const left=findChild(hud,"playerName-0"),right=findChild(hud,"playerName-1")
            fuzzyCompare(left.x+left.width+right.x,hud.width/2,0.01,"双方昵称左右对称")
            verify(!findChild(hud,"turnMarker-0").visible && findChild(hud,"turnMarker-1").visible)
            verify(!findChild(hud,"playerFrame-0").current)
            verify(findChild(hud,"playerFrame-1").current)
            hud.info={started:true,firstPlayer:1,timeLimit:0,ownLP:8000,opponentLP:8000}
            verify(findChild(hud,"firstBadge-1").visible && !findChild(hud,"firstBadge-0").visible)
            compare(findChild(hud,"playerTime-0").value,"—","无计时房间不能显示虚构的秒数")
            verify(!findChild(hud,"playerTimeBar-0").parent.visible)
        }
        function test_continuousLifeRoll() {
            const hud=createTemporaryObject(playerHudComponent,ui.contentItem,{width:232,live:true,info:{ownLP:8000}})
            const value=findChild(hud,"playerLife-0"),delta=findChild(hud,"playerLifeDelta-0")
            function hit(before,amount,msg) {
                hud.playLife({player:0,previousLP:before,nextLP:before+amount,delta:amount,duration:240,lifeMessage:msg})
                hud.info={ownLP:before+amount}
            }
            hit(8000,-500,91)
            tryVerify(()=>Number(value.text)<8000 && Number(value.text)>7500)
            const midway=value.text
            hit(7500,-500,91)
            compare(value.text,midway)
            hit(7000,-500,91)
            compare(delta.text,"−1500")
            tryCompare(hud,"lifeBusy",false)
            compare(value.text,"6500")
            hit(6500,-100,100)
            compare(delta.text,"−100")
            hit(6400,500,92)
            compare(delta.text,"+500")
            wait(420)
            hit(6900,200,92)
            compare(delta.text,"+200")
            hud.endLifeSeries()
            hit(7100,100,92)
            compare(delta.text,"+100")
            hud.resetLife()
            hit(7200,100,92)
            compare(delta.text,"+100")
        }
        function test_playerLifeRollAndReset() {
            const hud=createTemporaryObject(playerHudComponent,ui.contentItem,{width:232,live:true,info:{ownLP:8000}})
            const value=findChild(hud,"playerLife-0"),delta=findChild(hud,"playerLifeDelta-0")
            const bar=findChild(hud,"playerLifeBar-0")
            hud.playLife({player:0,previousLP:8000,nextLP:7000,delta:-1000,duration:1000})
            hud.info={ownLP:7000}
            compare(value.text,"8000");compare(delta.text,"−1000");verify(delta.visible)
            verify(!findChild(hud,"playerLifeDelta-1").visible)
            tryVerify(()=>Number(value.text)<8000 && Number(value.text)>7000)
            fuzzyCompare(bar.width/bar.parent.width,Number(value.text)/8000,0.001)
            tryCompare(hud,"lifeBusy",false)
            compare(value.text,"7000")
            verify(delta.visible && delta.text==="−1000","血条到位后仍能看清本次扣血")
            wait(800)
            verify(!hud.lifeBusy && delta.visible)
            hud.playLife({player:0,previousLP:7000,nextLP:7500,delta:500,duration:200,playbackRate:4})
            hud.info={ownLP:7500}
            compare(delta.text,"+500")
            tryCompare(hud,"lifeBusy",false)
            compare(value.text,"7500")
            verify(delta.visible)
            tryCompare(delta,"visible",false,1000)
            verify(!hud.lifeBusy)
            hud.playLife({player:0,previousLP:2147483647,nextLP:0,delta:-2147483647,duration:1000})
            hud.info={ownLP:0}
            waitForRendering(hud)
            verify(value.contentWidth<=value.width+1 && delta.contentWidth<=delta.width+1)
            verify(delta.x>=value.x+value.contentWidth && delta.x+delta.contentWidth<=delta.parent.width+1)
            hud.resetLife()
            verify(!hud.lifeBusy && !delta.visible);compare(value.text,"0");compare(bar.width,0)
        }
        function test_ratingOnlyInArena() {
            const hud=createTemporaryObject(playerHudComponent,ui.contentItem,{live:true,account: ratedAccount,
                info:{match:true,gameNumber:2,ownWins:1,ownLP:8000,opponentLP:6200,timeLimit:300}})
            waitForRendering(hud)
            const height=hud.height
            const life=findChild(hud,"playerLifeArea-0"),clock=findChild(hud,"playerTime-0")
            const lifeY=life.y,clockY=clock.y
            for(const player of [0,1]) {
                findChild(hud,"playerRating-"+player).points=1500
                verify(findChild(hud,"playerRatingLabel-"+player).visible)
            }
            hud.account=null
            hud.accountLoggedIn=true
            hud.avatarLookupEnabled=true
            for(const player of [0,1]) {
                verify(!findChild(hud,"playerRatingLabel-"+player).visible)
                verify(!findChild(hud,"playerRating-"+player).lookupEnabled)
                verify(findChild(hud,"playerAvatar-"+player).lookupEnabled)
            }
            hud.avatarLookupEnabled=false
            compare(hud.height,height-21)
            compare(life.y,lifeY-21)
            compare(clock.y,clockY-21)
            verify(clock.visible && findChild(hud,"playerWins-0").visible)
            compare(findChild(hud,"playerWins-0").text,"1")
            hud.account=ratedAccount
            compare(hud.height,height)
            hud.practiceMode=true
            compare(hud.height,height-21)
            verify(!findChild(hud,"playerRatingLabel-0").visible)
        }
        function test_ratingCenteredUnderName() {
            const hud=createTemporaryObject(playerHudComponent,ui.contentItem,{live:true,account:ratedAccount,
                info:{started:true,firstPlayer:1,ownLP:8000,opponentLP:8000,timeLimit:999,ownTime:999,opponentTime:999}})
            wait(1)
            for(const width of [232,280,416]) for(const points of [1186,12000]) {
                hud.width=width
                for(const player of [0,1]) {
                    const rating=findChild(hud,"playerRating-"+player),label=findChild(hud,"playerRatingLabel-"+player)
                    rating.points=points
                    waitForRendering(hud)
                    const name=findChild(hud,"playerName-"+player)
                    const portrait=findChild(hud,"playerPortrait-"+player),avatar=findChild(hud,"playerAvatar-"+player)
                    const score=findChild(hud,"playerScore-"+player),badge=findChild(hud,"firstBadge-"+player)
                    const p=label.mapToItem(score,0,0),b=badge.mapToItem(score,0,0)
                    verify(label.visible);compare(label.text,"D.P "+points)
                    verify(p.y>=portrait.y+avatar.height,"积分在头像下面")
                    verify(p.x>=0 && p.x+label.width<=score.width && p.y>=name.y+name.height-0.01)
                    fuzzyCompare(p.x+label.width/2,name.x+name.width/2,0.01,"积分在昵称下方居中")
                    compare(label.horizontalAlignment,Text.AlignHCenter)
                    verify(p.y+label.height<=findChild(hud,"playerLifeArea-"+player).y)
                    verify(b.x>=0 && b.x+badge.width<=score.width && b.y+badge.height<=findChild(hud,"playerName-"+player).y)
                    verify(b.y>portrait.y && b.y<portrait.y+portrait.height,"先攻标志贴头像下角")
                    verify(label.contentWidth<=label.width+1,"MC 分数完整显示")
                    rating.points=-1;verify(!label.visible);compare(label.text,"")
                }
            }
        }
        function test_scoreboardGlassCorners() {
            // grabImage 按像素裁切，给高 DPI 截图留出完整的面板区域。
            const scale=ui.screen.devicePixelRatio
            const backdrop=createTemporaryObject(playerHudBackdrop,ui.contentItem,{width:460*scale,height:400*scale})
            const hud=createTemporaryObject(playerHudComponent,backdrop,{x:16,y:18,width:420,
                live:true,account:ratedAccount,
                info:{started:true,firstPlayer:0,turn:1,turnPlayer:0,ownLP:8000,opponentLP:6000,
                      ownName:"Player 1",opponentName:"Player 2",timeLimit:300,ownTime:210,opponentTime:30,timePlayer:0}})
            const board=findChild(hud,"matchBoard")
            waitForRendering(hud)
            findChild(hud,"playerRating-0").points=1186
            findChild(hud,"playerRating-1").points=12000
            waitForRendering(hud)
            verify(findChild(hud,"playerRatingLabel-0").visible)
            const frame=grabImage(backdrop)
            if(captureDirectory)frame.save(captureDirectory+"/player-rating.png")
            const p=board.mapToItem(backdrop,0,board.height)
            function bottomPixel(x) { return frame.pixel(Math.round((p.x+x)*scale),Math.round((p.y-2)*scale)) }
            for(const x of [2,board.width-2])compare(bottomPixel(x),backdrop.color,"玻璃外框两侧圆角留空")
            for(const x of [36,board.width-36])verify(!Qt.colorEqual(bottomPixel(x),backdrop.color),"面板底边不能断开")
        }
        function test_playerAvatarFollowsFrameCorner_data() {
            return [{tag:"home",home:true},{tag:"duel",home:false}]
        }
        function test_playerAvatarFollowsFrameCorner(data) {
            const scale=ui.screen.devicePixelRatio
            const backdrop=createTemporaryObject(playerHudBackdrop,ui.contentItem,{width:600*scale,height:196*scale})
            const hud=createTemporaryObject(playerHudComponent,backdrop,{x:20,y:18,width:560,homeScale:2,live:!data.home,
                homeProfile:data.home,accountLoggedIn:true,accountUsername:"测试玩家",
                info:{started:true,firstPlayer:0,ownName:"测试玩家",ownLP:8000,timeLimit:300,ownTime:210,timePlayer:0}})
            const avatar=findChild(hud,"playerAvatar-0"),rating=findChild(hud,"playerRating-0")
            waitForRendering(hud)
            rating.points=1186;rating.rank=718;rating.winRate=68.5
            avatar.imageSource=Qt.resolvedUrl("../../qml/art/default-avatar.jpg")
            tryCompare(avatar,"status",Image.Ready)
            let frame
            const p=avatar.mapToItem(backdrop,0,0)
            function pixel(x,y) { return frame.pixel(Math.round((p.x+x)*scale),Math.round((p.y+y)*scale)) }
            tryVerify(()=>{
                frame=grabImage(backdrop)
                return pixel(24,2).r>0.8 && pixel(2,24).r>0.8
            },1500,"圆角之外的头像保持完整")
            if(captureDirectory)frame.save(captureDirectory+"/avatar-"+data.tag+".png")
            verify(pixel(avatar.width+4,20).r<0.4,"高 DPI 头像不得越过右边界")
            if(data.home){
                verify(pixel(2,2).r>0.8,"首页头像内缩后完整保留左上角")
                compare(avatar.cornerRadius,0)
                fuzzyCompare(p.y-hud.y,(findChild(hud,"playerFrame-0").height-avatar.height)/2,0.01,"首页头像垂直居中")
                verify(!findChild(hud,"matchBoard").visible)
            }else{
                verify(pixel(2,2).r<0.4,"对局方形头像的左上角须沿外框留白")
                verify(p.y>hud.y,"头像在对阵面板内保留顶边距")
                verify(pixel(avatar.width-2,2).r<0.4 && pixel(avatar.width-2,avatar.height-2).r<0.4,"对局头像右侧圆角")
            }
            avatar.imageSource=testDriver.avatarFixtureEndpoint()+"art/avatar"
            tryCompare(avatar,"status",Image.Ready)
            tryVerify(()=>{
                frame=grabImage(backdrop)
                return pixel(60,60).r>0.95 && pixel(60,60).g<0.05 && pixel(2,60).r<0.4
            },1500,"换成竖版头像后应按原比例居中")
        }
        function test_matchClockAndScore() {
            const hud=item("fieldStatusPanel"), stage=item("duelStage"), field=item("duelField")
            const control=item("duelInteraction"), clock=item("fieldClock"), phase=item("currentPhaseIndicator")
            const own=item("playerTime-0"), other=item("playerTime-1")
            const overrides=[]
            function bind(target,property,value) {
                const b=createTemporaryObject(temporaryBinding,ui.contentItem,{target,property,value})
                overrides.push(b)
                return b
            }
            const info={started:true,turn:3,turnPlayer:1,firstPlayer:1,match:true,gameNumber:2,ownWins:1,opponentWins:0,
                        ownLP:7500,opponentLP:6200,ownName:"星海旅人",opponentName:"月下观星者",
                        timeLimit:300,timePlayer:0,ownTime:137,opponentTime:204}
            try {
                const state=bind(hud,"info",info)
                const playing=bind(clock,"playing",true)
                bind(hud,"live",true)
                bind(hud,"account",ratedAccount)
                bind(field,"live",true)
                bind(field,"turn",3)
                bind(control,"phaseName","主要阶段 1")
                wait(50)
                bind(item("playerRating-0"),"points",1650)
                bind(item("playerRating-1"),"points",1432)
                for(const size of test_layout_data()) {
                    ui.width=size.w;ui.height=size.h
                    waitForRendering(stage)
                    verify(!clock.visible && phase.visible && clock.running && !other.running)
                    const flag=item("surrenderButton"), center=flag.mapToItem(hud,flag.width/2,flag.height/2)
                    verify(flag.visible)
                    fuzzyCompare(center.x,hud.width/2,0.1)
                    for(const side of [0,1]) {
                        const bar=item("playerTimeBar-"+side).parent
                        fuzzyCompare(bar.mapToItem(flag,0,bar.height).y,-12*hud.hudScale,0.1,"投降行和倒计时条之间留白")
                    }
                    fuzzyCompare(center.y+flag.height/2,hud.height,0.1)
                    verify(item("duelHistory").mapToItem(flag,0,0).y>flag.height,"投降行不遮挡对局记录")
                    verify(item("activityGlass").visible && hud.embedded)
                    fuzzyCompare(phase.y+phase.height/2,360,0.01,"阶段始终在格子正中")
                    compare(clock.parent,item("duelPlane"))
                    verify(clock.width>900 && clock.height>=700 && !clock.enabled)
                    verify(!stage.children.some(c=>c instanceof App.DuelClock),"牌桌不再放第二个小计时器")
                    for(const side of [0,1]) {
                        const wins=item("playerWins-"+side),time=item("playerTime-"+side)
                        const avatar=item("playerPortrait-"+side)
                        verify(wins.visible && time.visible && wins.y+wins.height<time.y)
                        verify(side ? wins.x+wins.width<=avatar.x : wins.x>=avatar.x+avatar.width,"小局分在头像之间")
                        compare(wins.text,side ? "0" : "1")
                        compare(item("gameIndex").text,"G2")
                    }
                    if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/match-"+size.tag+".png")
                }
                const digits=item("fieldCountdownNumber"),layout=boundsOf(clock,stage)
                function tick(seconds,player=0,turn=3) {
                    state.value=Object.assign({},info,{ownTime:seconds,timePlayer:player,turn})
                }
                tick(16)
                verify(!clock.visible)
                tick(15)
                verify(clock.visible && digits.text==="15")
                tick(15,-1)
                wait(60)
                verify(clock.visible && digits.text==="15","连续操作时保留秒数")
                tick(16)
                verify(clock.visible && digits.text==="16","操作补时允许读数增加")
                tick(20)
                verify(clock.visible && digits.text==="20")
                tick(21)
                verify(!clock.visible)
                tick(15)
                tick(17,0,4)
                verify(!clock.visible,"新回合不能沿用上一回合的读秒状态")
                tick(9)
                control.browseZone(0,64)
                tryCompare(control.pileView,"visible",true)
                waitForRendering(stage)
                compare(clock.parent,item("duelPlane"))
                verify(clock.visible && digits.text==="9" && !findChild(control.pileView,"clockSeconds"))
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/match-tray.png")
                control.pileView.close()
                playing.value=false
                verify(!clock.visible)
                playing.value=true
                verify(clock.visible)
                tick(9,-1)
                tryCompare(clock,"visible",false,1000)
                for(const seconds of [31,30,16,15,10,6,5,1,0,65535]) {
                    tick(seconds)
                    waitForRendering(stage)
                    compare(clock.visible,seconds<=15)
                    compare(digits.text,seconds<=15 ? String(seconds) : "")
                    compare(own.value,seconds+"s")
                    if(seconds<=30) {
                        compare(clock.ink,own.ink)
                        compare(clock.ink,Qt.color(seconds<=5 ? "#ff737c" : "#ffbd61"))
                    }
                    compare(own.filled,seconds<=30)
                    compare(item("clockWarning").visible,seconds<=30)
                    compare(boundsOf(clock,stage),layout)
                    const label=findChild(own,"clockSeconds")
                    verify(label.contentWidth<=label.width+1 && label.contentHeight<=label.height+1)
                    if(seconds===5)verify(clock.ink.g<0.55)
                    if(seconds===30 || seconds===6)verify(clock.ink.g>0.6 && clock.ink.b<0.5)
                    if(captureDirectory && [15,5].includes(seconds))grabImage(ui.contentItem).save(captureDirectory+"/countdown-"+seconds+".png")
                }
                tick(9)
                tick(9,1)
                verify(!clock.visible && !clock.running && other.running)
                verify(!item("clockWarning").visible)
                compare(own.value,"9s","对方扣时时记分牌保留我方读数")
                state.value=Object.assign({},info,{timePlayer:-1,match:false})
                verify(!clock.running && !other.running && !item("playerWins-0").visible)
                tick(5)
                state.value=Object.assign({},info,{ownTime:5,finished:true})
                verify(!clock.visible)
                state.value=Object.assign({},info,{timeLimit:0})
                verify(!clock.visible && !own.visible && !other.visible)
            } finally {
                control.pileView.close()
                for(const binding of overrides)binding.destroy()
            }
        }
        function test_playerTimeBarFollowsClock() {
            const hud=createTemporaryObject(playerHudComponent,ui.contentItem,{live:true})
            const bar=findChild(hud,"playerTimeBar-0"),timer=findChild(hud,"playerTime-0")
            for(const seconds of [320,300,150,31,30,1,0]) {
                hud.info={timeLimit:300,ownTime:seconds,timePlayer:0}
                compare(timer.value,seconds+"s")
                fuzzyCompare(bar.width/bar.parent.width,Math.min(seconds/300,1),0.001)
                compare(bar.color,timer.ink)
            }
            hud.live=false
            verify(!bar.parent.visible)
        }
        function test_homeAccountUsesProfileMetrics() {
            const hud=createTemporaryObject(playerHudComponent,ui.contentItem,{width:1000,homeProfile:true})
            verify(!findChild(hud,"playerLife-0").visible)
            compare(findChild(hud,"playerFrame-0").playerName,"点击登录 MyCard")
            const avatar=findChild(hud,"playerAvatar-0")
            compare(String(avatar.sharedSource),"art/mycard-icon.png")
            tryCompare(avatar,"status",Image.Ready)
            verify(!findChild(avatar,"avatarFallback").visible)
            verify(!findChild(hud,"matchBoard").visible)
            verify(!findChild(hud,"playerTimeBar-0").parent.visible)
            compare(findChild(hud,"playerRatingLabel-0").text,"")
            verify(!findChild(hud,"playerFrame-1").visible)
            verify(!findChild(hud,"playerHandCount-0"))
            verify(!findChild(hud,"playerTime-0").visible)
            hud.accountLoggedIn=true;hud.accountUsername="测试玩家"
            compare(String(avatar.sharedSource),"")
            compare(findChild(hud,"playerFrame-0").playerName,"测试玩家")
            const rating=findChild(hud,"playerRating-0")
            wait(10)
            rating.points=1186;rating.rank=552;rating.winRate=68.5
            compare(findChild(hud,"homeAccountMetric-0").text,"排名 552")
            compare(findChild(hud,"homeAccountMetric-1").text,"胜率 68.5%")
            compare(findChild(hud,"playerRatingLabel-0").text,"D.P 1186")
            verify(!findChild(hud,"firstBadge-0").visible)
            compare(findChild(hud,"homeAccountMetric-2"),null)
            compare(findChild(hud,"homePoints").text,"D.P 1186")
            verify(findChild(hud,"homePoints").visible)
            hud.accountLoggedIn=false
            compare(String(avatar.sharedSource),"art/mycard-icon.png")
            tryCompare(avatar,"status",Image.Ready)
        }
        function test_playerHudKeepsProportionAcrossWindowSizes() {
            const hud=createTemporaryObject(playerHudComponent,ui.contentItem,{live:true,info:{ownLP:8000,opponentLP:8000}})
            let previous=null
            for(const width of [232,280,360,416]) {
                hud.width=width;waitForRendering(hud)
                const player=findChild(hud,"playerFrame-0"),avatar=findChild(hud,"playerAvatar-0"),life=findChild(hud,"playerLife-0")
                verify(Math.abs(player.width/width-0.5)<0.001,"玩家信息栏不能在大窗口触发固定宽度上限")
                if(previous) {
                    const factor=width/previous.width
                    verify(Math.abs(player.height/previous.height-factor)<0.001)
                    verify(Math.abs(avatar.width/previous.avatar-factor)<0.001)
                    verify(Math.abs(life.font.pixelSize-previous.font*factor)<=1,"LP 字号随整个信息栏缩放")
                }
                previous={width:width,height:player.height,avatar:avatar.width,font:life.font.pixelSize}
            }
        }
        // 使用主窗口实际的请求分派，防止测试再次连接到已经淘汰的独立弹窗。
        function bindDuelRequest() {
            for(const target of [item("duelInteraction"),item("openingDuel"),item("responseDialog")])
                createTemporaryObject(temporaryBinding,ui.contentItem,{target,property:"session",value:testSession})
        }
        function test_turnOrderChoiceIsImmediate() {
            bindDuelRequest()
            testSession.request={serial:931,message:0,mode:"turnOrder",title:"选择先后攻",min:1,max:1,options:[{label:"先攻"},{label:"后攻"}]}
            const panel=item("openingDuel")
            tryVerify(()=>panel.ordering && panel.visible)
            verify(!item("responseDialog").visible)
            verifyFieldCenter(panel)
            const first=findChild(panel,"openingOrder-0"),last=findChild(panel,"openingOrder-1")
            verify(first.x>=0 && last.x+last.width<=panel.width && last.y+last.height<=panel.height)
            verify(findChild(panel,"gestureResult").y+findChild(panel,"gestureResult").height<=first.y)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/dock-0.png")
            mouseClick(last)
            compare(testSession.answeredSerial,931);compare(testSession.answeredChoices,[1])
            tryCompare(panel,"visible",false)
        }
        function test_startupLogo() {
            verify(!ui.startupAnimation)
            const workspace = item("workspace")
            try {
                ui.startupAnimation = true
                const movie = item("startupLogo")
                verify(movie.width <= ui.width * 0.4 && movie.height < ui.height * 0.2)
                verify(!workspace.enabled)
                tryCompare(movie, "status", Image.Ready)
                verify(movie.frameCount > 1)
                if (captureDirectory) grabImage(ui.contentItem).save(captureDirectory+"/startup-icon.png")
                tryVerify(() => movie.currentFrame > movie.frameCount / 2)
                if (captureDirectory) grabImage(ui.contentItem).save(captureDirectory+"/startup-expand.png")
                tryCompare(movie, "currentFrame", movie.frameCount - 1)
                if (captureDirectory) grabImage(ui.contentItem).save(captureDirectory+"/startup-wordmark.png")
                const moving = item("startupWordmark")
                tryVerify(() => moving.visible && moving.parent.travel > 0.1)
                const goal = item("homeLogo").mapToItem(moving.parent, 0, 0)
                verify(moving.x < goal.x && moving.x > movie.x + 100 * moving.unit)
                fuzzyCompare(moving.x + moving.width / 2, movie.x + movie.width / 2, 3)
                verify(moving.y > goal.y && moving.y < movie.y + 16 * moving.unit)
                verify(moving.width < 1520 * moving.unit)
                verify(!workspace.enabled)
                tryCompare(ui, "startupAnimation", false, 1200)
                verify(workspace.enabled)
                ui.startupAnimation = true
                mouseClick(item("startupLogo"),10,10,Qt.RightButton)
                verify(ui.startupAnimation)
                mouseClick(item("startupLogo"))
                tryCompare(ui, "startupAnimation", false)
                ui.startupAnimation = true
                waitForRendering(ui.contentItem)
                testDriver.pressEscape(ui.contentItem)
                tryCompare(ui, "startupAnimation", false, 500)
                verify(workspace.enabled)
            } finally {
                ui.startupAnimation = false
            }
        }
        function test_loadedAvatarReplacesFallback() {
            const hud=createTemporaryObject(playerHudComponent,ui.contentItem,{live:true,info:{started:false,finished:false}})
            const remote=findChild(hud,"playerAvatar-0")
            const fallback=findChild(remote,"avatarFallback")
            waitForRendering(hud)
            tryCompare(fallback,"status",Image.Ready)
            compare(String(fallback.source), "art/sidera.ico")
            verify(fallback.sourceSize.width >= 128, "高分屏默认头像须使用大尺寸图标")
            compare(String(item("homeLogo").source), "art/sidera-wordmark.png")
            verify(fallback.visible)
            // 带透明区域的头像也不能透出底下的默认头像。
            remote.imageSource=Qt.resolvedUrl("../../qml/art/rps-paper.svg")
            tryCompare(remote,"status",Image.Ready)
            verify(!fallback.visible)
            remote.imageSource=""
            tryCompare(fallback,"visible",true)
        }
        function test_sleeveExtraCount() {
            const badge=createTemporaryObject(pileBadge,ui.contentItem,{faceUpCount:3,text:"15 (3)"})
            const total=findChild(badge,"total")
            verify(badge.stacked)
            compare(total.text,"15")
            verify(total.anchors.verticalCenterOffset<0)
            badge.faceUpCount=0
            badge.text="15"
            verify(!badge.stacked)
            compare(total.anchors.verticalCenterOffset,0)
            compare(total.text,"15")
        }
        function test_cardBackChoices() {
            tryCompare(item("homeLogo"),"status",Image.Ready)
            const backs=ui.appearance.cardBacks
            const initial=backs.choices
            const dialog=item("appearanceDialog")
            const hand=createTemporaryObject(handComponent,ui.contentItem,{visible:false,opponentHand:true,cards:[
                {instance:901,kind:"hidden",known:false,location:2},
                Object.assign({},client.cardInfo(46986414),{instance:902,known:true,location:2})]})
            const hidden=findChild(hand,"card-901"),known=findChild(hand,"card-902")
            const overlay=findChild(known,"setCardBack")
            const slots=[]
            try {
                ui.appearance.configure()
                tryCompare(dialog,"opened",true)
                for(const i of [0,1,2,3]) {
                    const slot=findChild(dialog.contentItem,"backSlot-"+i)
                    slots.push(slot)
                    tryCompare(slot,"ready",true)
                    verify(slot.path.endsWith(i < 2 ? "/art/stardust.png" : "/art/stardust-violet.png"))
                    const pile=item("cardPile-"+(i>>1)+"-"+(i%2?64:1))
                    compare(pile.pileBackIndex,i)
                    const top=findChild(pile,pile.back?"card-0":"card-"+pile.topCard.instance)
                    compare(top.backIndex,i)
                    if(pile.back) {
                        tryCompare(top,"artworkReady",true)
                        compare(top.backPath,slot.path)
                        verify(top.stardustBack)
                        verify(item("pileCountBadge-"+(i>>1)+"-"+(i%2?64:1)).onSleeve)
                    } else {
                        compare(top.backPath,"","表侧额外卡保持正面")
                    }
                }
                verify(dialog.height<ui.height)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/card-back-settings.png")
                compare(hidden.backIndex,2);compare(known.backIndex,2)
                tryCompare(overlay,"status",Image.Ready)
                compare(overlay.source.toString(),Theme.backSource(slots[2].path,true))
                compare(backs.selected,"stardust")
                verify(findChild(hidden,"cardArtwork").antialiasing)
                verify(overlay.antialiasing)
                compare(Theme.fieldSide,"#657482")
                mouseClick(findChild(dialog.contentItem,"backChoice-classic-opponent"))
                compare(backs.choices,["stardust","stardust","classic","classic"])
                verify(findChild(dialog.contentItem,"appearanceReset").enabled)
                mouseClick(findChild(dialog.contentItem,"backTogether"))
                compare(backs.choices,["stardust","stardust","classic","classic"])
                mouseClick(findChild(dialog.contentItem,"backChoice-classic"))
                tryCompare(hidden,"backPath",client.assets.cover)
                compare(known.backPath,hidden.backPath)
                verify(!hidden.stardustBack)
                for (let i=0;i<4;i++) tryVerify(()=>backs.sourceFor(i)===client.assets.cover)
                mouseClick(findChild(dialog.contentItem,"backChoice-stardust"))
                tryCompare(hidden,"backPath",backs.opponentStardust)
                const local=client.assets.cover.replace("textures/cover.jpg",encodeURIComponent("卡背 #1.png"))
                backs.choose(local)
                tryCompare(hidden,"backPath",local)
                tryCompare(overlay,"status",Image.Ready)
                tryCompare(hidden,"artworkReady",true)
                dialog.close()
                tryCompare(dialog,"visible",false)
                hand.x=10;hand.y=50;hand.z=500;hand.visible=true
                verify(waitForRendering(hand))
                const preview=grabImage(hidden)
                compare(preview.pixel(Math.round(preview.width*0.2),Math.round(preview.height/2)),"#00ff00")
                compare(preview.pixel(Math.round(preview.width*0.8),Math.round(preview.height/2)),"#070e22")
                hand.visible=false
                ui.appearance.configure()
                tryCompare(dialog,"opened",true)
                compare(overlay.source.toString(),Theme.backSource(local,true))
                compare(backs.choices,[local,local,local,local])
                backs.choose("invalid")
                for (let i=0;i<4;i++) tryCompare(slots[i],"failed",true)
                for (let i=0;i<4;i++) compare(backs.sourceFor(i),i < 2 ? backs.stardust : backs.opponentStardust)
                tryCompare(hidden,"backPath",backs.opponentStardust)
                mouseClick(findChild(dialog.contentItem,"appearanceReset"))
                compare(backs.choices,initial)
                compare(Theme.backIndex(1,32,{kind:"hidden",known:false,type:0x40}),2)
                compare(Theme.backIndex(1,32,{known:true,type:0x40}),3)
            } finally {
                backs.choices=initial
                dialog.close()
                tryCompare(dialog,"visible",false)
            }
            if(captureDirectory) {
                waitForRendering(ui.contentItem)
                grabImage(ui.contentItem).save(captureDirectory+"/card-back-table.png")
            }
        }
        function test_knownHandKeepsCoverRimAndReadableArt() {
            const backs=ui.appearance.cardBacks
            const saved=backs.choices
            try {
                // 选择测试夹具的纯色原版卡背，保留逐像素的混合比例验证。
                backs.choices=["stardust","stardust","classic","stardust"]
                tryVerify(()=>backs.sourceFor(2)===client.assets.cover)
                checkKnownHandCover()
            } finally {
                backs.choices=saved
            }
        }
        function checkKnownHandCover() {
            const card=client.cardInfo(46986414)
            const hand=createTemporaryObject(handComponent,ui.contentItem,{x:20,y:90,z:500,width:500,height:130,visible:false,opponentHand:true,cards:[
                {instance:901,kind:"hidden",known:false,location:2},
                Object.assign({},card,{instance:902,known:true,location:2}),
                Object.assign({},card,{instance:903,known:true,location:2,publicHand:true}),
                Object.assign({},card,{instance:904,known:true,location:2,kind:"spell",type:2}),
                Object.assign({},card,{instance:905,known:true,location:2,kind:"trap",type:4})]})
            const hidden=findChild(hand,"card-901"),known=findChild(hand,"card-902"),shown=findChild(hand,"card-903")
            const spell=findChild(hand,"card-904"),trap=findChild(hand,"card-905")
            tryVerify(()=>[hidden,known,shown,spell,trap].every(tile=>tile.artworkReady))
            for(const tile of [known,spell,trap]) tryCompare(findChild(tile,"setCardBack"),"status",Image.Ready)
            hand.visible=true
            verify(waitForRendering(hand))
            const frame=grabImage(ui.contentItem)
            // 测试卡面和卡背为两种纯色，用同排的未知牌、公开牌作参照。
            function pixel(tile,x,y) {
                const p=tile.mapToItem(ui.contentItem,tile.width*x,tile.height*y)
                const scale=ui.screen.devicePixelRatio
                return frame.pixel(Math.round(p.x*scale),Math.round(p.y*scale))
            }
            const back=pixel(hidden,0.5,0.4),face=pixel(shown,0.5,0.4)
            verify(face.r-back.r>0.3)
            for(const tile of [known,spell,trap]) {
                // 两端以卡背为主，插画中心保留原来的清晰度。
                for(const [y,amount] of [[0.12,0.90],[0.40,0.08],[0.82,0.96]]) {
                    const color=pixel(tile,0.5,y)
                    for(const channel of ["r","g","b"])
                        fuzzyCompare(color[channel],face[channel]*(1-amount)+back[channel]*amount,2/255,"各区域的卡背占比")
                }
                for(const p of [[0.23,0.26],[0.77,0.26],[0.23,0.60],[0.77,0.60]])
                    verify(pixel(tile,p[0],p[1]).r>face.r*0.85+back.r*0.15,"插画四角保持清晰")
                for(const p of [[0.03,0.5],[0.97,0.5],[0.5,0.02],[0.5,0.98]])
                    compare(pixel(tile,p[0],p[1]),back,"四边保留原卡背 "+tile.objectName+" "+p)
                // 同一张纯色测试图切换卡种后只应混合原图和卡背，不引入其他框色。
                const outer=pixel(tile,0.105,0.44),inner=pixel(tile,0.165,0.44),center=pixel(tile,0.5,0.44)
                for(const channel of ["r","g","b"])
                    verify(back[channel]<outer[channel] && outer[channel]<inner[channel] && inner[channel]<center[channel],
                        "卡背与原卡面逐渐过渡 "+tile.objectName+" "+channel)
            }
        }
        function test_opponentHandFacesViewerWithoutExposingUnknownCards() {
            const hand=createTemporaryObject(handComponent,ui.contentItem,{opponentHand:true,cards:[
                Object.assign({},client.cardInfo(89631139),{instance:901,known:true,location:2,faceDown:false}),
                Object.assign({},client.cardInfo(89631139),{instance:903,known:true,location:2,publicHand:true}),
                {instance:902,kind:"hidden",known:false,location:2}]})
            const known=findChild(hand,"card-901"),hidden=findChild(hand,"card-902")
            compare(known.rotation,0);compare(hidden.rotation,0)
            compare(known.contentItem.opacity,1);compare(hidden.contentItem.opacity,1);verify(hidden.concealed)
            compare(known.backOpacity,1);compare(hidden.backOpacity,0)
            compare(findChild(hand,"card-903").contentItem.opacity,1)
            compare(findChild(hand,"card-903").backOpacity,0)
            try {
                ui.appearance.showKnownArt=false
                verify(known.concealed && hidden.concealed)
                verify(!findChild(hand,"card-903").concealed)
            } finally { ui.appearance.showKnownArt=true }
            compare(hand.pointFor(0,hand).rotation,0)
            hand.opponentHand=false;compare(known.contentItem.opacity,1);compare(known.backOpacity,0)
        }
        function test_knownSetsShareCoverAcrossZones() {
            const backs=ui.appearance.cardBacks, saved=backs.choices
            try {
                backs.choices=["classic","classic","classic","classic"]
                const card=Object.assign({},client.cardInfo(46986414),{kind:"xyz",type:0x800021,
                    location:4,known:true,faceDown:true,defensePosition:true,relativePlayer:1})
                const tile=createTemporaryObject(coverTile,ui.contentItem,{x:100,y:100,rotation:90,visible:false,cardData:card})
                const cover=findChild(tile,"setCardBack")
                tryCompare(tile,"artworkReady",true)
                tryCompare(cover,"status",Image.Ready)
                tile.visible=true
                verify(waitForRendering(tile))
                const frame=grabImage(ui.contentItem)
                // 纯色夹具的红通道从卡背的 73 到正面的 173。
                function red(x,y) {
                    const p=tile.mapToItem(ui.contentItem,x*tile.width,y*tile.height)
                    return frame.pixel(Math.round(p.x*ui.screen.devicePixelRatio),Math.round(p.y*ui.screen.devicePixelRatio)).r*255
                }
                verify(red(0.5,0.12)<100 && red(0.5,0.82)<100,"横放后两端以卡背为主")
                verify(red(0.5,0.43)>158 && red(0.24,0.43)>150,"插画主体保持明亮")
                verify(red(0.07,0.43)<85 && red(0.15,0.43)>100,"卡背从两侧渐变到插画")
                const fieldCover=cover.source.toString()
                for(const [kind,type,location] of [["xyz",0x800021,32],["synchro",0x2021,4],
                        ["monster",0x21,4],["spell",2,8],["trap",4,8]]) {
                    tile.cardData=Object.assign({},card,{kind,type,location,defensePosition:location===4})
                    compare(cover.source.toString(),fieldCover,"已知里侧卡共用同一遮罩 "+kind)
                    compare(tile.backOpacity,1)
                }
                tile.cardData=Object.assign({},card,{faceDown:false})
                compare(tile.backOpacity,0)
            } finally {
                backs.choices=saved
            }
        }
        function test_knownBackOnOpponentMonsterAndBanished() {
            const monster=Object.assign({},client.cardInfo(89631139),{instance:904,known:true,location:4,faceDown:true,defensePosition:true})
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            board.field.scene={opponentMonsters:[monster]}
            const panel=createTemporaryObject(zoneComponent,ui.contentItem,{cards:[
                Object.assign({},monster,{instance:905,location:32}),
                Object.assign({},monster,{instance:906,location:32,faceDown:false}),
                {instance:907,location:32,kind:"hidden",faceDown:true,known:false}
            ]})
            tryVerify(()=>!!findChild(board.field,"card-904"),2000,"对方里侧守备怪兽")
            tryVerify(()=>[905,906,907].every(id=>!!findChild(panel,"card-"+id)),2000,"里侧与表侧除外卡")
            for(const tile of [findChild(board.field,"card-904"),findChild(panel,"card-905")]){
                compare(tile.contentItem.opacity,1)
                compare(findChild(tile,"setCardBack").opacity,1)
            }
            for(const id of [906,907]){
                const tile=findChild(panel,"card-"+id)
                compare(tile.contentItem.opacity,1);compare(tile.backOpacity,0)
            }
            verify(findChild(panel,"card-907").concealed)
            try {
                ui.appearance.showKnownArt=false
                for(const tile of [findChild(board.field,"card-904"),findChild(panel,"card-905")]){
                    verify(tile.concealed && tile.backOpacity===0)
                    compare(findChild(tile,"cardArtwork").record,null)
                    compare(tile.cardData.code,89631139)
                }
                verify(!findChild(panel,"card-906").concealed)
                verify(findChild(panel,"card-907").concealed)
            } finally { ui.appearance.showKnownArt=true }
            compare(findChild(board.field,"card-904").backOpacity,1)
        }
        function test_opponentTurnsBeforeLandingAndKeepsKnownSets() {
            const from=Geometry.rectangle(350,30,90,130,0),to=Geometry.rectangle(480,300,90,130,180)
            const animation=createTemporaryObject(animationComponent,ui.contentItem,{locate:l=>l.location===2?from:to})
            for(const knownSet of [false,true]) {
                animation.play({kind:"move",duration:420,from:{player:1,location:2},to:{player:1,location:4},
                    fromCard:{code:89631139,known:true,location:2},
                    card:{code:89631139,known:true,faceDown:knownSet,location:4,instance:909}})
                const flight=animation.flights[0],card=flight.presentedCard
                findChild(flight,"cardFlightTravel").pause()
                verify(flight.handLanding);verify(flight.flip)
                flight.progress=0
                compare(card.contentItem.opacity,1)
                compare(card.backOpacity,1)
                flight.progress=0.175
                compare(flight.pose.center.x,from.center.x);compare(flight.pose.center.y,from.center.y)
                verify(Math.abs(Math.abs(flight.faceAngle)-90)<0.01)
                flight.progress=0.35;compare(flight.pose.center.x,from.center.x)
                flight.progress=0.7;verify(flight.pose.center.y>from.center.y && flight.pose.center.y<to.center.y)
                flight.progress=1
                compare(card.contentItem.opacity,1)
                compare(card.backOpacity,knownSet?1:0)
                for(let i=0;i<4;++i)verify(Math.hypot(flight.pose.corners[i].x-to.corners[i].x,flight.pose.corners[i].y-to.corners[i].y)<0.01)
                verify(!card.concealed)
                animation.clear()
            }
        }
        function test_handPulseDoesNotHideOrBlock() {
            const a=createTemporaryObject(animationComponent,ui.contentItem)
            const row=createTemporaryObject(handComponent,ui.contentItem,{z:500,
                cards:client.scene.ownHand, handCues:Qt.binding(()=>a.handCues)})
            const card=findChild(row,"card-11"),neighbor=findChild(row,"card-12")
            a.play({kind:"localCue",style:"handShow",from:{player:0,location:2},card:{instance:11},duration:150})
            compare(a.handCues.length,1)
            const pulse=a.handCues[0], timeline=findChild(pulse,"handPulseTimeline")
            timeline.pause()
            pulse.progress=0.5
            verify(!a.presentationBusy && !a.transitionBusy)
            verify(!a.movingInstances.includes(11))
            verify(card.visible && card.scale>1 && card.enabled && !card.concealed)
            compare(neighbor.scale,1)
            timeline.resume()
            tryCompare(a,"activeCount",0)
        }
        function test_attackArcStaysOverTargetLine() {
            // 正交俯视下所有落点都在两端的连线上，最高点只改变离桌高度。
            for(const own of [true,false])for(let i=0;i<5;i++)for(let j=0;j<=5;j++) {
                const direct=j===5
                const from={x:244+i*128,y:own ? 488 : 232}
                const to=direct ? {x:500,y:own ? 6 : 694} : {x:244+j*128,y:own ? 232 : 488}
                const dx=to.x-from.x,dy=to.y-from.y
                const table={elevated:(x,y,z)=>({x,y})}
                const path=AttackEffects.spatial({slot:from,center:from,table},
                    {slot:to,center:to},1,Math.atan2(dy,dx)*180/Math.PI,direct)
                compare(path[0].lift,0)
                compare(path[path.length-1].lift,0)
                fuzzyCompare(path[Math.floor(path.length/2)].lift,1,0.001)
                verify(path.every((p,k)=>Math.abs(p.y)<0.001 && (!k || p.x>path[k-1].x)))
            }
        }
        function test_candidateAndColumnCanvasScheduling() {
            for(const exporting of [false,true]) {
                const window=createTemporaryObject(renderWindow,null,{videoRendering:exporting})
                const strategy=exporting ? Canvas.Immediate : Canvas.Threaded
                compare(window.candidate.renderStrategy,strategy)
                compare(window.ring.renderStrategy,strategy)
                compare(findChild(window.activeCard,"effectTrail").renderStrategy,strategy)
                for(const side of [0,1])
                    compare(findChild(window.column,"impermanenceArc-"+side).renderStrategy,strategy)
            }
        }
        function test_effectCanvasFirstFrame() {
            for(const exporting of [false,true]) {
                const window=createTemporaryObject(renderWindow,null,{videoRendering:exporting})
                const beam=findChild(window.contentItem,"attackDirection")
                // 尚未提交第一帧。电弧在放电峰值也不能提前露出空画布。
                window.column.elapsed=0.195
                const layers=[window.candidate,window.ring,findChild(window.activeCard,"effectTrail"),
                    findChild(window.column,"impermanenceArc-0"),findChild(window.column,"impermanenceArc-1"),
                    beam.children.find(c=>c instanceof Canvas),window.ready.children.find(c=>c instanceof Canvas)]
                for(const layer of layers)
                    compare(layer.opacity,exporting ? 1 : 0,"实时特效等首帧画好再显示，导出同步显示")
            }
        }
        function test_attackCanvasScheduling() {
            // 导出进程在创建场景时就已指定 videoRendering，必须在取帧前完成绘制。
            for(const exporting of [false,true]) {
                const window=createTemporaryObject(renderWindow, null, {videoRendering:exporting})
                const beam=findChild(window.contentItem,"attackDirection")
                const canvas=beam.children.find(c=>c instanceof Canvas)
                const strategy=exporting ? Canvas.Immediate : Canvas.Threaded
                compare(canvas.renderStrategy,strategy)
                compare(window.ready.children.find(c=>c instanceof Canvas).renderStrategy,strategy)
                const layer=window.motion
                layer.play({kind:"attack",duration:360,collision:true,attacker:1,defender:2,
                    from:{player:0,location:4,sequence:0},to:{player:1,location:4,sequence:0}})
                layer.attackMotion.flow=0.6
                compare(layer.residue.renderStrategy,strategy)
                compare(layer.residue.opacity,exporting ? 1 : 0,"实时命中画布首帧画好前应透明，视频导出同步显示")
            }
        }
        function test_attackGlowSurvivesTargetSelection() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const control=board.control
            const cards=[901,902].map(instance=>({instance,code:89631139,location:4,type:1,known:true}))
            board.field.scene={ownMonsters:cards}
            const options=cards.map((c,index)=>({instance:c.instance,index,location:4,action:"攻击"}))
            const glow=findChild(board.field,"attackAvailable-901")
            const other=findChild(board.field,"attackAvailable-902")
            const target={serial:22,message:15,min:1,max:1,cancelable:true,
                options:[{index:0,instance:903,location:4,relativePlayer:1}]}
            testSession.request={serial:20,message:10,options}
            tryCompare(glow,"opacity",1)
            const original=glow.item
            verify(control.send(0,20))
            compare(glow.item,original)
            verify(!control.attackable(901),"延续光丝不能延续攻击权限")
            testSession.request={serial:21,message:13,options:[]}
            tryCompare(other,"item",null)
            compare(glow.item,original)
            testSession.request=target
            compare(glow.item,original)
            control.cancelOrFinish()
            tryCompare(glow,"item",null)
            testSession.request={serial:23,message:10,options}
            tryCompare(glow,"opacity",1)
            const ready=glow.item
            verify(control.send(0,23))
            testSession.request=target
            control.toggle(0)
            compare(glow.item,ready)
            const phase=ready.progress
            board.field.attackMotion={attacker:901,defender:903,collision:false,flow:.1,heading:-Math.PI/2,
                reach:2,turn:0,impact:0,mergePoint:()=>Qt.point(44,0)}
            compare(control.pendingAttacker,0)
            compare(glow.item,ready)
            compare(glow.opacity,1)
            wait(40)
            compare(ready.progress,phase,"从原来的光点位置出发")
            board.field.attackMotion=null
            tryCompare(glow,"item",null)
        }
        function test_strikeFollowsCurveToTarget() {
            const a=item("duelAnimations")
            const source=client.scene.ownMonsters.findIndex(c=>c.instance && !c.empty)
            const target=client.scene.opponentMonsters.findIndex(c=>c.instance && !c.empty)
            verify(source>=0 && target>=0)
            const attacker=client.scene.ownMonsters[source].instance
            const defender=client.scene.opponentMonsters[target].instance
            const direction=item("attackDirection")
            const event={kind:"attack",duration:240,attacker,defender,
                from:{player:0,location:4,sequence:source,position:1},
                to:{player:1,location:4,sequence:target,position:1}}
            const declaration=createTemporaryObject(temporaryBinding,ui.contentItem,
                {target:a,property:"attackDeclaration",value:event})
            a.play(event)
            const strike=a.attackMotion
            findChild(strike,"strikeTimeline").pause()
            compare(strike.duration,240)
            strike.flow=0.18
            compare(direction.front,0)
            strike.flow=AttackEffects.mergeTime
            fuzzyCompare(direction.front,direction.mergeIndex/96,.001)
            strike.flow=0.45
            verify(direction.front>0 && direction.front<0.4)
            verify(item("card-"+attacker).advance<0)
            verify(!item("card-"+attacker).charging && strike.impact===0)
            verify(item("card-"+attacker).advanceX*(strike.to.center.x-strike.from.center.x)>0)
            verify(direction.visible && direction.opacity===1 && !direction.direct)
            const glow=item("attackAvailable-"+attacker)
            verify(glow.declaring && glow.opacity>0 && glow.opacity<1)
            verify(!item("attackAvailable-"+defender).active)
            const origin=direction.mapToItem(a,0,direction.height/2)
            verify(Math.hypot(origin.x-strike.from.center.x,origin.y-strike.from.center.y)<0.01)
            if(captureDirectory) {
                wait(50)
                grabImage(ui.contentItem).save(captureDirectory+"/attack-arc.png")
            }
            strike.flow=0.68
            verify(direction.front>0.5 && direction.front<1)
            const point=direction.mapToItem(a,direction.span,direction.height/2)
            verify(Math.hypot(point.x-strike.to.center.x,point.y-strike.to.center.y)<0.01)
            const victim=item("card-"+defender)
            const center=victim.mapToItem(a,victim.width/2,victim.height/2)
            verify(Math.hypot(point.x-center.x,point.y-center.y)<1,"宣言方向应对准实际受击卡中心")
            strike.flow=0.81
            compare(victim.impact,0)
            verify(Math.abs(strike.reach)<=9)
            findChild(strike,"strikeTimeline").resume()
            tryCompare(a,"activeCount",0)
            compare(direction.front,1)
            verify(direction.visible && direction.opacity===1 && !a.transitionBusy,"前探结束后保持指向，不阻塞操作")
            const stream=findChild(direction,"declarationStream")
            const phase=direction.pass
            tryVerify(()=>stream.running && direction.pass!==phase)
            verify(!glow.declaring)
            const held=direction.mapToItem(a,direction.span,direction.height/2)
            verify(Math.hypot(held.x-point.x,held.y-point.y)<0.01)
            declaration.value=null
            verify(!direction.visible,"攻击无效后立即收起指向")
            verify(!stream.running)
            a.play({kind:"attack",collision:true,duration:360,attacker,defender,
                from:{player:0,location:4,sequence:source,position:1},
                to:{player:1,location:4,sequence:target,position:1}})
            const hitMotion=a.attackMotion, card=item("card-"+attacker)
            findChild(hitMotion,"strikeTimeline").pause()
            const table=item("duelField").tableSurface
            const fixed=table.mapToItem(ui.contentItem,500,360)
            hitMotion.flow=0.16
            verify(hitMotion.reach<0,"冲刺前向后蓄力")
            verify(direction.pull>0 && direction.arc[0].x<0)
            hitMotion.flow=0.46
            verify(card.charging && card.scale>1 && hitMotion.reach>60)
            if(captureDirectory) {
                wait(50)
                grabImage(ui.contentItem).save(captureDirectory+"/attack-rush.png")
            }
            hitMotion.flow=0.55
            verify(!direction.visible && a.residue && !a.residue.direct)
            verify(victim.impact>8)
            compare(table.mapToItem(ui.contentItem,500,360),fixed)
            verifyStrikeContact(card,hitMotion)
            if(captureDirectory) {
                wait(50)
                grabImage(ui.contentItem).save(captureDirectory+"/attack-landing.png")
            }
            hitMotion.flow=0.66
            verifyStrikeContact(card,hitMotion)
            compare(table.mapToItem(ui.contentItem,500,360),fixed)
            findChild(hitMotion,"strikeTimeline").resume()
            tryCompare(a,"activeCount",0)
            compare(card.advance,0);compare(card.advanceX,0);compare(card.scale,1)
            // 反向攻击的落点不在中线，不能把所有攻击都画成直击。
            a.play({kind:"attack",collision:true,duration:360,attacker:defender,defender:attacker,
                from:{player:1,location:4,sequence:target,position:victim.cardData.defensePosition ? 4 : 1},
                to:{player:0,location:4,sequence:source,position:1}})
            const reverse=a.attackMotion
            findChild(reverse,"strikeTimeline").pause()
            reverse.flow=0.5
            verifyStrikeContact(victim,reverse)
            reverse.flow=0.68
            const hit=reverse.mapToItem(a,reverse.span,0)
            const other=item("card-"+attacker)
            const aim=other.parent.mapToItem(a,other.parent.width/2,other.parent.height/2)
            verify(Math.abs(aim.x-center.x)>10 && Math.hypot(hit.x-aim.x,hit.y-aim.y)<1)
            verify(victim.advance>0)
            findChild(reverse,"strikeTimeline").resume()
            tryCompare(a,"activeCount",0)
        }
        function verifyStrikeContact(card,strike) {
            const table=item("duelField").tableSurface
            const c=card.mapToItem(table,card.width/2,card.height/2)
            const p=strike.to.slot
            const edge=card.cardData.defensePosition ? card.width/2 : card.height/2
            fuzzyCompare(Math.hypot(c.x-p.x,c.y-p.y),edge*card.scale,1)
            const local=card.mapFromItem(table,p.x,p.y)
            verify(Math.abs(local.x-card.width/2)<1 || Math.abs(local.y-card.height/2)<1)
        }
        function test_attackBehindResponsePrompt() {
            const ctl=item("duelInteraction"), a=item("duelAnimations")
            const cue=item("chainQuestion"), direction=item("attackDirection")
            createTemporaryObject(temporaryBinding,ui.contentItem,{target:ctl,property:"session",value:testSession})
            createTemporaryObject(temporaryBinding,ui.contentItem,{target:ctl,property:"showSignal",value:true})
            const declaration=createTemporaryObject(temporaryBinding,ui.contentItem,
                {target:a,property:"attackDeclaration",value:null})
            testSession.request={serial:978,message:16,eventContext:"「曲奇饼猫☆味美喵」直接攻击",
                options:[{index:0,instance:901,location:4},{index:1,decline:true}]}
            tryCompare(cue,"visible",true)
            for(const [w,h,sequence] of [[1100,760,2],[1920,1080,0],[1920,1080,4]]) {
                ui.width=w;ui.height=h
                waitForRendering(cue)
                verifyCenterCue(cue)
                const before=grabImage(ui.contentItem)
                declaration.value={from:{player:0,location:4,sequence,position:1},
                    to:{player:1,location:2,sequence:0,position:0}}
                tryVerify(()=>direction.visible && direction.direct && direction.arc)
                // 每条路径都等画布重新绘制并交帧。复用画布时，首帧标志可能来自上一条路径。
                const canvas=direction.children.find(c=>c instanceof Canvas)
                const deadline=Date.now()+5000
                let painted=false
                const done=()=>{painted=true}
                canvas.painted.connect(done)
                try {
                    tryVerify(()=>painted && canvas.firstFrameReady,5000)
                    const remaining=deadline-Date.now()
                    verify(remaining>0 && waitForRendering(canvas,remaining))
                } finally {
                    canvas.painted.disconnect(done)
                }
                const after=grabImage(ui.contentItem)
                if(captureDirectory)after.save(captureDirectory+"/attack-prompt-"+sequence+".png")
                const ratio=after.width/ui.contentItem.width
                let inside=0,outside=0
                // 沿实际弧线取样。玻璃允许少量透光，面板外应仍能看清光束。
                for(const p of direction.arc) {
                    const u=direction.mapToItem(cue,p.x*direction.unit,direction.height/2+p.y*direction.unit)
                    const v=cue.mapToItem(ui.contentItem,u.x,u.y)
                    const x=Math.round(v.x*ratio),y=Math.round(v.y*ratio)
                    const delta=after.red(x,y)-before.red(x,y)
                    if(u.x>4 && u.x<cue.width-4 && u.y>4 && u.y<cue.height-4) {
                        ++inside
                        verify(delta<32,"宣言光束遮住询问，红色通道增加 "+delta)
                    } else if(delta>80)++outside
                }
                verify(inside>=3 && outside>=3,"光束应从询问背后穿过，面板外仍可见")
                declaration.value=null
                waitForRendering(cue)
            }
            mouseClick(item("chainDecline"))
            compare(testSession.answeredChoices,[1])
        }
        function test_directAttackHitsPlayerCenter() {
            const a=item("duelAnimations"), table=item("duelField").tableSurface
            for(const player of [0,1]) {
                const monsters=player ? client.scene.opponentMonsters : client.scene.ownMonsters
                const source=monsters.findIndex(c=>c.instance && !c.empty)
                const attacker=monsters[source].instance, card=item("card-"+attacker)
                const origin=card.parent.parent
                a.play({kind:"attack",collision:true,duration:360,attacker,defender:0,
                    from:{player,location:4,sequence:source,position:card.cardData.defensePosition ? 4 : 1},
                    to:{player:1-player,location:2,sequence:0,position:0}})
                const strike=a.attackMotion
                findChild(strike,"strikeTimeline").pause()
                strike.flow=0.5
                // 在受击方手牌层强制制造遮挡，命中光效出现前检查卡面像素。
                const hand=item(player ? "ownHandRow" : "opponentHandRow")
                const pos=card.mapToItem(hand,card.width/2,card.height/2)
                const mask=createTemporaryObject(playerHudBackdrop,hand,
                    {x:pos.x-12,y:pos.y-12,width:24,height:24,color:"#ff00ff"})
                wait(35)
                const frame=grabImage(ui.contentItem)
                const p=mask.mapToItem(ui.contentItem,12,12), ratio=frame.width/ui.contentItem.width
                verify(!Qt.colorEqual(frame.pixel(Math.round(p.x*ratio),Math.round(p.y*ratio)),"#ff00ff"),
                    "直攻卡应在双方手牌上方")
                mask.destroy()
                strike.flow=0.55
                verify(a.residue && a.residue.direct)
                compare(a.residue.opacity,0,"直攻不能先显示尚未绘制的方形画布")
                tryCompare(a.residue,"opacity",1)
                verifyStrikeContact(card,strike)
                verify(player ? card.advance>0 : card.advance<0)
                strike.flow=0.68
                const point=strike.mapToItem(a,strike.span,0)
                const expected=table.mapToItem(a,table.width/2,player ? table.height-26 : 6)
                const contact=hand.mapFromItem(a,point.x,point.y)
                const overlap=player ? contact.y : hand.height-contact.y
                verify(overlap>=0 && overlap<hand.height*0.10,"只掠过手牌前缘，不能撞在手牌中央")
                if(captureDirectory) {
                    wait(50)
                    grabImage(ui.contentItem).save(captureDirectory+"/direct-"+player+".png")
                }
                findChild(strike,"strikeTimeline").resume()
                tryCompare(a,"activeCount",0)
                compare(card.parent.parent,origin)
                fuzzyCompare(point.x,expected.x,1,"直接攻击应落在被攻击方中线")
                fuzzyCompare(point.y,expected.y,1,"直接攻击应越过怪兽区到达牌桌边缘")
            }
        }
        function test_sixDeckReveals_data() {
            return [{tag:"own",player:0},{tag:"opponent",player:1}]
        }
        function test_sixDeckReveals(data) {
            const view=createTemporaryObject(openingFixture,ui.contentItem), a=view.animation
            const codes=[89631139,10045474,53129443,14558127,46986414,83764718]
            const deck=codes.map((code,i)=>({instance:90+i,code:0,known:false,location:1,faceDown:true})).reverse()
            view.field.scene=data.player ? {opponentDeck:deck} : {ownDeck:deck}
            view.field.movingInstances=Qt.binding(()=>a.movingInstances)
            const pile=findChild(view.field,"cardPile-"+data.player+"-1")
            const center=a.locate({player:data.player,location:1}).center
            view.field.x=view.width/2-center.x
            view.field.y=view.height/2-center.y
            for(let i=0;i<codes.length;i++) {
                const zone={player:data.player,location:1,sequence:deck.length-1-i}
                a.play({kind:"reveal",duration:367,delay:i*367,from:zone,to:zone,
                    fromCard:deck[zone.sequence],
                    card:{code:codes[i],known:true,location:1,faceDown:false,instance:90+i}})
                findChild(a.flights[i],"cardFlightTravel").pause()
            }
            for(let i=0;i<codes.length;i++) {
                const active=a.flights[0]
                if(i)active.departed=true
                active.progress=0.5
                if(!i && captureDirectory){wait(80);grabImage(view).save(captureDirectory+"/deck-reveal-"+data.tag+".png")}
                compare(a.flights.filter(f=>f.visible).length,1)
                verify(active.visible && !active.presentedCard.concealed)
                compare(active.presentedCard.cardData.code,codes[i])
                compare(pile.count,deck.length-1)
                active.progress=1
                verify(active.presentedCard.concealed)
                a.finish(active)
            }
            compare(pile.count,deck.length)
        }
        function test_revealFlipsAtEdgeAndReturnsToKnownHand() {
            const animation=createTemporaryObject(animationComponent,ui.contentItem,{locate:l=>Geometry.rectangle(200,80,90,130,0)})
            animation.play({kind:"reveal",duration:917,from:{player:1,location:2},to:{player:1,location:2},
                fromCard:{code:0,known:false},card:{code:89631139,known:true,location:2,instance:909}})
            const flight=animation.flights[0],card=flight.presentedCard
            findChild(flight,"cardFlightTravel").pause()
            flight.progress=0;verify(card.concealed)
            flight.progress=0.125;verify(Math.abs(Math.abs(flight.faceAngle)-90)<0.01)
            flight.progress=0.5;verify(!card.concealed);compare(card.contentItem.opacity,1);compare(flight.faceAngle,0)
            compare(card.backOpacity,0)
            flight.progress=1;verify(!card.concealed);compare(card.contentItem.opacity,1);compare(flight.pose.rotation,0)
            compare(card.backOpacity,1)
            try {
                ui.appearance.showKnownArt=false
                verify(card.concealed)
                flight.progress=0.5
                verify(!card.concealed)
            } finally { ui.appearance.showKnownArt=true }
            animation.clear()
        }
        function test_effectSetRevealsInPlace() {
            const animation=createTemporaryObject(animationComponent,ui.contentItem,{
                locate:l=>Geometry.rectangle(l.location===1?350:150,80,90,130,0)})
            const zone={player:0,location:8},card={code:41350417,known:true,location:8,instance:91,faceDown:true}
            animation.play({kind:"move",style:"deckSet",from:{player:0,location:1},to:zone,
                fromCard:{code:41350417,known:true,faceDown:true,location:1},card:card})
            const move=animation.flights[0]
            findChild(move,"cardFlightTravel").pause()
            verify(!move.flip)
            for(const p of [0,0.5,0.95]){move.progress=p;verify(move.presentedCard.concealed)}
            move.progress=1
            compare(move.presentedCard.backOpacity,1)
            animation.clear()
            for(const known of [false,true]) {
                animation.play({kind:"reveal",style:"fieldReveal",from:zone,to:zone,
                    fromCard:known?card:{code:0,known:false,faceDown:true,location:8},card:card})
                const flight=animation.flights[0]
                findChild(flight,"cardFlightTravel").pause()
                verify(flight.tableFlip)
                flight.progress=0
                compare(flight.presentedCard.concealed,!known)
                flight.progress=0.5
                compare(flight.pose.center.x,195)
                verify(flight.opening.faceUp)
                compare(flight.presentedCard.cardData.code,card.code)
                compare(flight.presentedCard.backOpacity,0)
                flight.progress=1
                verify(!flight.opening.faceUp)
                compare(flight.presentedCard.backOpacity,1)
                animation.clear()
            }
        }
        function test_facedownOpensRight_data() {
            return [{tag:"monster",location:4,known:true},{tag:"spellTrap",location:8,known:false}]
        }
        function test_facedownOpensRight(data) {
            const animation=createTemporaryObject(animationComponent,ui.contentItem,{
                width:220,height:300,z:300,locate:()=>Geometry.rectangle(21,23,177,254,0)})
            const zone={player:0,location:data.location}
            animation.play({kind:"position",duration:260,from:zone,to:zone,
                fromCard:{code:data.known?89631139:0,known:data.known,location:data.location,faceDown:true},
                card:{code:89631139,known:true,location:data.location,faceDown:false,instance:909}})
            const flight=animation.flights[0],card=flight.presentedCard
            findChild(flight,"cardFlightTravel").pause()
            const edgeHeight=x=>card.mapToItem(flight,x,card.height).y-card.mapToItem(flight,x,0).y
            flight.progress=0
            if(data.known)compare(card.backOpacity,1)
            else verify(card.concealed)
            flight.progress=0.35
            if(captureDirectory)grabImage(animation).save(captureDirectory+"/open-"+data.tag+"-back.png")
            verify(edgeHeight(0)>edgeHeight(card.width),"向右翻开时，卡背左边先抬起")
            flight.progress=0.65
            if(captureDirectory)grabImage(animation).save(captureDirectory+"/open-"+data.tag+"-face.png")
            verify(edgeHeight(0)<edgeHeight(card.width),"换面后，卡面右边最后落下")
            flight.progress=1;compare(card.backOpacity,0);verify(!card.concealed)
            animation.clear()
        }
        function test_openingAboveTable_data() {
            return [{tag:"spell",player:0,location:8,sequence:3,position:1},
                    {tag:"summon",player:0,location:4,sequence:2,position:1},
                    {tag:"defense",player:1,location:4,sequence:1,position:4}]
        }
        function test_openingAboveTable(data) {
            const view=createTemporaryObject(openingFixture,ui.contentItem), animation=view.animation
            const from={player:data.player,location:data.location,sequence:data.sequence,position:data.location===4?8:2}
            const to=Object.assign({},from,{position:data.position})
            const center=animation.locate(from).center
            view.field.x=view.width/2-center.x
            view.field.y=view.height/2-center.y
            animation.play({kind:"position",duration:260,from:from,to:to,
                fromCard:{known:false,faceDown:true},card:{code:89631139,known:true,location:data.location,instance:909}})
            const flight=animation.flights[0], card=flight.presentedCard
            findChild(flight,"cardFlightTravel").pause()
            const w=card.width, h=card.height
            verify(!!flight.from.table)
            let switches=0, last=false
            for(let i=0;i<=32;i++) {
                flight.progress=i/32
                const frame=flight.opening
                verify(frame.z>=0 && Math.abs(Math.hypot(frame.free-frame.pivot,frame.z)-w)<0.001,"整张卡在桌面以上且宽度不变")
                if(i===16) {
                    verify(Math.abs(frame.z-w)<0.001,"直立时抬起一整张卡的宽度")
                    compare(flight.showingFinal,data.tag!=="defense","从不同角度观察时按投影换面")
                }
                const contact=card.mapToItem(flight,flight.showingFinal?0:w,0)
                verify(Math.hypot(contact.x-frame.pivot,contact.y)<0.01,"下边缘贴住桌面")
                if(last!==flight.showingFinal)++switches
                last=flight.showingFinal
                if(i===0 || i===32) {
                    const target=animation.locate(i===0?from:to)
                    ;[[0,0],[w,0],[w,h],[0,h]].forEach((xy,k)=>{
                        const p=card.mapToItem(animation,xy[0],xy[1]), q=target.corners[k]
                        verify(Math.hypot(p.x-q.x,p.y-q.y)<0.5,"起落均与场地重合")
                    })
                }
                if(captureDirectory)grabImage(view).save(captureDirectory+"/lift-"+data.tag+"-"+i+".png")
            }
            compare(switches,1)
            animation.clear()
        }
        function test_deckPlacement_data() {
            return [{tag:"near",player:0,sequence:4},{tag:"field",player:0,sequence:5},
                    {tag:"opponent",player:1,sequence:0}]
        }
        function test_deckPlacement(data) {
            const view=createTemporaryObject(openingFixture,ui.contentItem,{width:1000,height:340})
            const field=view.field, animation=view.animation
            field.width=1000;field.height=610;field.y=data.player===0?-270:0
            const deck=Array.from({length:39},(_,i)=>({instance:800+i,faceDown:true,known:false}))
            field.scene=data.player===0?{ownDeck:deck}:{opponentDeck:deck}
            const from={player:data.player,location:1,sequence:17,position:8,count:40}
            const to={player:data.player,location:8,sequence:data.sequence,position:1}
            animation.play({kind:"move",duration:167,deckPlacement:true,from:from,to:to,
                fromCard:{location:1,faceDown:true,code:83764718,known:true},
                card:{code:83764718,known:true,location:8,faceDown:false,instance:909}})
            const flight=animation.flights[0], card=flight.presentedCard
            findChild(flight,"cardFlightTravel").pause()
            let seenFace=false
            for(let i=0;i<=40;++i) {
                flight.progress=i/40
                const frame=flight.opening
                verify(frame.base>=-0.001 && frame.z>=frame.base-0.001,"空中翻牌不穿桌")
                if(i<=8)verify(card.concealed,"取牌时只显示卡背")
                if(i===18)verify(frame.base>0 && Math.abs(frame.z-frame.base-card.width)<0.001,"翻至直立时整张牌离桌")
                if(i>=28 || seenFace)verify(!card.concealed,"落下前已翻正，不能再露出卡背")
                seenFace=!card.concealed
                if(i===0 || i===40) {
                    const target=animation.locate(i===0?from:to)
                    ;[[0,0],[177,0],[177,254],[0,254]].forEach((xy,k)=>{
                        const p=card.mapToItem(animation,xy[0],xy[1]), q=target.corners[k]
                        verify(Math.hypot(p.x-q.x,p.y-q.y)<0.5,"对齐取牌前的堆顶和表侧卡位")
                    })
                }
                if(captureDirectory)grabImage(view).save(captureDirectory+"/place-"+data.tag+"-"+i+".png")
            }
            animation.clear()
        }
        function test_tableTransfers_data() {
            return [
                {tag:"summon",source:1,target:4,start:8,end:1},
                {tag:"extra",source:64,target:4,start:8,end:4},
                {tag:"mill",source:1,target:16,start:8,end:1},
                {tag:"discardSet",source:8,target:16,start:2,end:1},
                {tag:"return",source:4,target:1,start:4,end:8},
                {tag:"banish",source:16,target:32,start:1,end:1},
                {tag:"hidden",source:1,target:32,start:8,end:8},
                {tag:"revive",source:32,target:4,start:8,end:1},
                {tag:"close",source:4,target:4,start:1,end:8}
            ]
        }
        function test_tableTransfers(data) {
            const view=createTemporaryObject(openingFixture,ui.contentItem,{width:1000,height:360})
            const field=view.field, animation=view.animation
            field.width=1000;field.height=610;field.y=-250
            const pile=(n,faceDown)=>Array.from({length:n},(_,i)=>({instance:800+i,faceDown:faceDown,known:false}))
            field.scene={ownDeck:pile(39,true),ownExtra:pile(14,true),ownGrave:pile(5,false),ownBanished:pile(4,false)}
            function zone(l,pos) {return {player:0,location:l,sequence:l===4||l===8?2:0,position:pos}}
            function cardAt(l,pos) {
                const down=!!(pos&10), known=!down || data.tag==="close"
                return {location:l,code:known?89631139:0,known:known,faceDown:down,instance:909}
            }
            const from=zone(data.source,data.start),to=zone(data.target,data.end)
            from.count=data.source===1?40:data.source===64?15:5
            animation.play({kind:data.tag==="close"?"position":"move",duration:167,from:from,to:to,
                fromCard:cardAt(data.source,data.start),card:cardAt(data.target,data.end)})
            const flight=animation.flights[0], card=flight.presentedCard
            findChild(flight,"cardFlightTravel").pause()
            let side=!!(data.start&10), switches=0
            for(let i=0;i<=24;++i) {
                flight.progress=i/24
                const back=card.concealed || card.backOpacity===1
                if(i===0)compare(back,side,"起飞时仍显示出发区域的朝向")
                if(back!==side)++switches
                side=back
                verify(flight.opening.base>=0 && flight.opening.z>=flight.opening.base)
                if(i===12 && data.tag!=="close")verify(flight.opening.base>0,"移动中脱离桌面")
                if(i===0 || i===24) {
                    const target=animation.locate(i===0?from:to)
                    ;[[0,0],[177,0],[177,254],[0,254]].forEach((xy,k)=>{
                        const p=card.mapToItem(animation,xy[0],xy[1]), q=target.corners[k]
                        verify(Math.hypot(p.x-q.x,p.y-q.y)<0.5,"起落四角与各自区域对齐")
                    })
                }
                if(captureDirectory && ["summon","return","mill","extra"].includes(data.tag))
                    grabImage(view).save(captureDirectory+"/transfer-"+data.tag+"-"+i+".png")
            }
            compare(side,!!(data.end&10))
            compare(switches,!!(data.start&10)===!!(data.end&10)?0:1)
            animation.clear()
        }
        function test_defenseCornerClearsAdjacentGrave() {
            const view=createTemporaryObject(openingFixture,ui.contentItem), animation=view.animation
            for(const count of [20,60])for(const returning of [true,false]) {
                const grave={player:0,location:16,sequence:count-1,position:1,count:count}
                const monster={player:0,location:4,sequence:4,position:4}
                const card={code:89631139,known:true,instance:909}
                animation.play({kind:"move",duration:167,from:returning?grave:monster,to:returning?monster:grave,
                    fromCard:card,card:card})
                const flight=animation.flights[0]
                findChild(flight,"cardFlightTravel").pause()
                const pile=animation.locate(grave).slot
                for(let i=0;i<=100;++i) {
                    flight.progress=i/100
                    const height=flight.from.slot.height+(flight.to.slot.height-flight.from.slot.height)*flight.travelProgress
                    for(const point of flight.pose.corners) {
                        const p=animation.mapToItem(view.field.tableSurface,point.x,point.y)
                        if(Math.abs(p.x-pile.x)<pile.width/2 && Math.abs(p.y-pile.y)<pile.height/2)
                            verify(flight.opening.base*height/254+0.01>=pile.depth,"横放卡转过墓地边缘时不能穿过堆顶")
                    }
                }
                animation.clear()
            }
        }
        function test_handTravelKeepsPrivateDrawsCovered() {
            const animation=createTemporaryObject(animationComponent,ui.contentItem,{
                locate:l=>Geometry.rectangle(l.location===1?500:100,100,90,130,0)})
            for(const player of [0,1]) {
                animation.play({kind:"move",duration:120,from:{player:player,location:1},to:{player:player,location:2},
                    fromCard:{code:0,known:false},card:{code:89631139,known:true,instance:99,location:2}})
                const flight=animation.flights[0],card=flight.presentedCard
                findChild(flight,"cardFlightTravel").pause()
                flight.progress=0;verify(card.concealed)
                compare(card.backIndex,player*2)
                const glints=findChild(card,"flightGlints")
                verify(glints.active)
                flight.progress=0.18
                verify(glints.item.lift>0)
                flight.progress=0.5;verify(flight.pose.center.y<flight.from.center.y)
                flight.progress=0.8;compare(card.concealed,player===1)
                compare(glints.active,card.concealed)
                flight.progress=1;compare(card.backOpacity,player)
                verify(!glints.active)
                animation.clear()
            }
        }
        function test_knownSetFlipsDirectlyToCover() {
            const animation=createTemporaryObject(animationComponent,ui.contentItem,{locate:location=>({x:200,y:180,width:80,rotation:0})})
            animation.play({kind:"position",duration:1000,from:{location:4},to:{location:4},
                fromCard:{code:89631139,known:true,faceDown:false},card:{code:89631139,known:true,faceDown:true,location:4,instance:99}})
            const flight=animation.flights[0]
            findChild(flight,"cardFlightTravel").pause()
            verify(flight.knownSet);verify(flight.flip)
            flight.progress=0;compare(flight.presentedCard.backOpacity,0)
            flight.progress=0.49;compare(flight.presentedCard.backOpacity,0);verify(flight.faceAngle<0,"右手持牌向左翻转")
            flight.progress=0.5;verify(Math.abs(Math.abs(flight.faceAngle)-90)<0.01)
            compare(flight.presentedCard.backOpacity,1);verify(!flight.presentedCard.concealed)
            flight.progress=1;compare(flight.faceAngle,0);compare(flight.presentedCard.backOpacity,1)
            compare(flight.finalCard.code,89631139)
            animation.clear()
        }
        function test_fixedKnownBackOpacity() {
            for(const name of ["setOpacityControls","setOpacitySlider","setBackSlider"])
                compare(findChild(ui.contentItem,name),null)
            const known=item("card-53"), unknown=item("card-22")
            compare(known.contentItem.opacity,1)
            compare(findChild(known,"setCardBack").opacity,1)
            verify(unknown.concealed);compare(unknown.contentItem.opacity,1);compare(unknown.backOpacity,0)
            const hand=createTemporaryObject(handComponent,ui.contentItem,{opponentHand:true,
                cards:[{instance:998,code:89631139,known:true,location:2}]})
            const remembered=findChild(hand,"card-998")
            compare(remembered.contentItem.opacity,known.contentItem.opacity)
            compare(remembered.backOpacity,known.backOpacity)
            const animation=createTemporaryObject(animationComponent,ui.contentItem,{locate:()=>({x:200,y:180,width:80,rotation:0})})
            animation.play({kind:"move",duration:1000,from:{location:2},to:{location:4},
                fromCard:{code:89631139,known:true,location:2},
                card:{code:89631139,known:true,faceDown:true,location:4,instance:99}})
            const flight=animation.flights[0]
            findChild(flight,"cardFlightTravel").pause()
            flight.progress=0.1;compare(flight.presentedCard.backOpacity,0)
            flight.progress=0.8
            compare(flight.presentedCard.contentItem.opacity,known.contentItem.opacity)
            compare(flight.presentedCard.backOpacity,known.backOpacity)
            animation.clear()
        }
        function test_knownSetFromEverySource_data() {
            const rows=[]
            for(const source of [1,2,16,32,64])for(const target of [4,8])rows.push({tag:source+"-"+target,source:source,target:target})
            return rows
        }
        function test_knownSetFromEverySource(data) {
            const animation=createTemporaryObject(animationComponent,ui.contentItem,{locate:location=>({x:200,y:180,width:80,rotation:0})})
            animation.play({kind:"move",duration:1000,from:{location:data.source},to:{location:data.target},
                fromCard:{code:data.source===1?0:89631139,known:data.source!==1,faceDown:data.source===1 || data.source===64,location:data.source},
                card:{code:89631139,known:true,faceDown:true,location:data.target,instance:99}})
            const flight=animation.flights[0],card=findChild(flight,"card-99")
            findChild(flight,"cardFlightTravel").pause()
            verify(flight.knownSet);verify(flight.flip)
            for(const progress of [0,0.25,0.49,0.5,0.51,0.75,1]) {
                flight.progress=progress
                compare(card.cardData.code,89631139)
                verify(!card.concealed,"盖放飞行全程不能切到卡背")
                compare(card.contentItem.opacity,1)
                compare(card.backOpacity,progress<0.5?0:1,"翻过侧边后立即叠加透视卡背")
                if(progress===0.5)verify(Math.abs(Math.abs(flight.faceAngle)-90)<0.01,"盖放过程必须有翻转")
            }
            compare(card.backOpacity,1)
            animation.clear()
        }
        function test_existingSetsMoveWithoutTurningAndUnknownStayHidden() {
            const animation=createTemporaryObject(animationComponent,ui.contentItem,{locate:location=>({x:200,y:180,width:80,rotation:0})})
            for(const kind of ["move","shuffleSet"]) {
                animation.play({kind:kind,duration:1000,from:{location:8},to:{location:8},
                    fromCard:{code:89631139,known:true,faceDown:true,location:8},
                    card:{code:89631139,known:true,faceDown:true,location:8,instance:99}})
                const flight=animation.flights[0];findChild(flight,"cardFlightTravel").pause()
                verify(!flight.flip)
                for(const progress of [0,0.5,1]){flight.progress=progress;compare(flight.faceAngle,0);compare(flight.presentedCard.backOpacity,1);verify(!flight.presentedCard.concealed)}
                animation.clear()
            }
            animation.play({kind:"move",duration:1000,from:{player:1,location:2},to:{player:1,location:8},
                fromCard:{code:0,known:false,location:2},card:{code:0,known:false,faceDown:true,location:8,instance:99}})
            const hidden=animation.flights[0];findChild(hidden,"cardFlightTravel").pause()
            for(const progress of [0,0.25,0.5,0.75,1]){hidden.progress=progress;verify(hidden.presentedCard.concealed)}
            animation.clear()
        }
        function test_overlayHoldWaitsForTargetWithoutTravelling() {
            const animation=createTemporaryObject(animationComponent,ui.contentItem,{locate:location=>({x:200,y:180,width:80,rotation:0})})
            const card={code:89631139,known:true,instance:901}
            animation.play({kind:"overlayHold",duration:0,from:{location:4},to:{location:4},fromCard:card,card:card})
            const hold=animation.flights[0];wait(200)
            compare(hold.progress,0);compare(animation.activeCount,1)
            compare(animation.transitionBusy,false,"等待落位的素材不能卡住录像消息")
            animation.play({kind:"move",duration:80,from:{location:4},to:{location:132},fromCard:card,card:card})
            compare(animation.activeCount,1);tryCompare(animation,"activeCount",0)
        }
        function test_overlayStackStaysUnderArrivingHost() {
            const motion=createTemporaryObject(animationComponent,ui.contentItem,{locate:()=>({x:200,y:180,width:80,rotation:0})})
            const material={code:89631139,known:true,instance:901}
            const host={code:87327776,known:true,instance:902}
            const zone={location:4,player:0,sequence:2}
            motion.play({kind:"overlayHold",from:zone,to:zone,fromCard:material,card:material})
            motion.play({kind:"move",from:{location:64},to:zone,fromCard:host,card:host,delay:80,duration:110,moreMoves:true})
            motion.play({kind:"move",from:zone,to:{location:132,player:0,sequence:2,sub:0},
                fromCard:material,card:material,duration:80})
            compare(motion.activeCount,2)
            const [arrival,stack]=motion.flights
            const clock=arrival.moveClock
            clock.pause()
            clock.elapsed=arrival.delay+1
            compare(motion.activeCount,2)
            compare(stack.progress,1)
            verify(arrival.progress>0 && arrival.progress<1)
            verify(stack.z<arrival.z)
            clock.elapsed=clock.duration
            compare(motion.activeCount,0)
            clock.stop()
            motion.play({kind:"overlayHold",from:zone,to:zone,fromCard:material,card:material})
            motion.play({kind:"overlayClear",instance:902})
            compare(motion.activeCount,1)
            motion.play({kind:"overlayClear",instance:901})
            compare(motion.activeCount,0)
        }
        function test_actionMenuFollowsContentAndKeepsCardClear() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const control=board.control,menu=control.menu
            const card=findChild(board,"card-11")
            const action={index:0,instance:11,action:"发动效果",description:"发动"}
            testSession.request={serial:959,message:11,options:[action]}
            waitForRendering(board)
            mouseMove(card,card.width/2,card.height/2)
            tryCompare(card.hoverTip,"visible",true)
            mouseClick(card)
            tryCompare(menu,"opened",true)
            tryCompare(card.hoverTip,"visible",false)
            const shortWidth=menu.width
            verify(shortWidth<156)
            compare(control.menuOptions[0].description,"")
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/action-compact.png")
            menu.close()
            tryCompare(menu,"visible",false)
            const detail="对方特殊召唤时抽卡"
            testSession.request={serial:960,message:11,options:[Object.assign({},action,{description:detail})]}
            waitForRendering(board)
            mouseClick(card)
            tryCompare(menu,"opened",true)
            compare(menu.width,shortWidth)
            compare(control.menuOptions[0].description,"")
            verify(!control.effectDialog.visible)
            mouseClick(findChild(menu.contentItem,"cardAction-0"))
            compare(testSession.answeredChoices,[0])
        }
        function test_missingMenuDescriptionsAreReadable() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const option={index:0,instance:11,action:"发动效果",description:"",descriptionId:196259664}
            testSession.request={serial:978,message:11,min:1,max:1,options:[option]}
            waitForRendering(board)
            board.control.activateCard(11,findChild(board,"card-11"))
            tryCompare(board.control.menu,"opened",true)
            compare(board.control.menuOptions[0].description,"")
            board.control.menu.close();tryCompare(board.control.menu,"visible",false)
            testSession.request={serial:979,message:11,min:1,max:1,options:[option,Object.assign({},option,{index:1})]}
            waitForRendering(board)
            board.control.activateCard(11,findChild(board,"card-11"))
            tryCompare(board.control.menu,"opened",true)
            compare(board.control.menuOptions.length,1)
            mouseClick(findChild(board.control.menu.contentItem,"cardAction-0"))
            const dialog=board.control.effectDialog
            tryCompare(dialog,"opened",true)
            compare(testSession.answerCount,0)
            compare(dialog.request.options.map(o=>o.label),["选项 1（描述未收录）","选项 2（描述未收录）"])
            mouseClick(findChild(dialog.contentItem,"responseOption-1"));compare(testSession.answeredChoices,[1])
        }
        function test_multipleEffectsKeepOriginalIndicesAndCanGoBack() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const control=board.control, dialog=control.effectDialog, menu=control.menu
            const choices=[{index:13,action:"发动效果",description:"回到持有者卡组"},
                {index:2,action:"攻击"},{index:7,action:"发动效果",description:"变成里侧守备表示"}]
                .map(o=>Object.assign({instance:11,location:2},o))
            testSession.request={serial:980,message:10,options:choices}
            waitForRendering(board)
            mouseClick(findChild(board,"card-11"))
            tryCompare(menu,"opened",true)
            compare(control.menuOptions.map(o=>o.action),["发动效果","攻击"])
            compare(control.menuOptions[0].description,"")
            function openEffects() {
                mouseClick(findChild(menu.contentItem,"cardAction-7"))
                tryCompare(dialog,"opened",true)
                compare(testSession.answerCount,0)
                compare(dialog.request.options.map(o=>o.label),["变成里侧守备表示","回到持有者卡组"])
                verify(!menu.visible)
            }
            openEffects()
            verify(!findChild(dialog.contentItem,"viewFieldButton") && !dialog.horizontalChoices)
            verify(findChild(dialog.contentItem,"centerChoiceTitle").visible)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/activation-options.png")
            mouseClick(control,20,20,Qt.RightButton)
            tryCompare(menu,"opened",true)
            tryCompare(dialog,"visible",false)
            compare(testSession.answerCount,0)
            openEffects()
            mouseClick(dialog.contentItem,10,10,Qt.RightButton)
            tryCompare(menu,"opened",true)
            tryCompare(dialog,"visible",false)
            openEffects()
            mouseClick(findChild(dialog.contentItem,"responseOption-1"))
            compare(testSession.answeredChoices,[13])
            compare(testSession.answerCount,1)
            tryCompare(dialog,"visible",false)
        }
        function test_pendingEffectsExpireWithRequest() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const control=board.control, dialog=control.effectDialog
            const options=[4,9].map(index=>({index,instance:81,location:16,relativePlayer:0,
                action:"发动效果",description:"抽卡"}))
            testSession.request={serial:981,message:16,options}
            waitForRendering(board)
            control.showChoices()
            compare(control.galleryOptions.length,1)
            mouseClick(findChild(control.gallery,"galleryCard-4"))
            tryCompare(control.menu,"opened",true)
            mouseClick(findChild(control.menu.contentItem,"cardAction-4"))
            tryCompare(dialog,"opened",true)
            compare(dialog.request.options.map(o=>o.label),["选项 1 · 抽卡","选项 2 · 抽卡"])
            testSession.request={serial:982,message:11,options:[]}
            tryCompare(dialog,"visible",false)
            verify(!control.menu.visible)
            compare(testSession.answerCount,0)
        }
        function test_onlyFieldBanishedPilesAreHorizontal() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            for(const player of [0,1]) {
                const pile=findChild(board.field,"cardPile-"+player+"-32")
                compare(pile.cardRotation,player===0?-90:90)
                const pose=board.field.pointFor({player:player,location:32,sequence:0,position:1},board)
                compare(pose.rotation,pile.cardRotation)
                compare(findChild(board.field,"cardPile-"+player+"-16").horizontal,false)
            }
        }
        function test_overlayPoseUsesStackIndexWithoutDefenseRotation() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const a=board.field.pointFor({player:0,location:132,sequence:2,sub:0,position:1},board)
            const b=board.field.pointFor({player:0,location:132,sequence:2,sub:4,position:8},board)
            compare(a.rotation,0);compare(b.rotation,0)
            verify(b.center.x<a.center.x);fuzzyCompare(b.center.y,a.center.y,0.01)
        }
        function test_overlayStackMatchesFieldPose() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const layers=Array.from({length:10},(_,i)=>({code:10045474,instance:960+i,location:128}))
            for (const opponent of [false,true]) for (const defense of [false,true]) {
                const player=opponent ? 1 : 0
                const host={code:84013237,instance:950,known:true,defensePosition:defense,
                            type:0x800021,overlayCount:layers.length,overlayCards:layers}
                const row=[{empty:true},host,{empty:true},{empty:true},{empty:true}]
                board.field.scene=opponent ? {opponentMonsters:row} : {ownMonsters:row}
                const card=findChild(board.field,"card-950")
                const slot=findChild(board.field,"fieldSlot-"+player+"-4-1")
                const center=item=>item.mapToItem(slot,item.width/2,item.height/2)
                const origin=center(card)
                fuzzyCompare(origin.x,defense ? 64 : 59.5,0.01)
                let previous=59.5
                for(let i=layers.length-1;i>=0;--i) {
                    const tile=findChild(board.field,"card-"+layers[i].instance)
                    compare(tile.rotation,opponent ? 180 : 0)
                    const current=center(tile)
                    verify(current.x>previous && current.x<=68.51)
                    fuzzyCompare(current.x,68.5-0.9*i,0.01)
                    fuzzyCompare(current.y,origin.y,0.01)
                    const pose=board.field.pointFor({player:player,location:132,sequence:1,sub:i},slot)
                    fuzzyCompare(pose.center.x,current.x,0.01)
                    fuzzyCompare(pose.center.y,current.y,0.01)
                    previous=current.x
                }
                const pose=board.field.pointFor({player:player,location:4,sequence:1,position:defense?4:1},slot)
                fuzzyCompare(pose.center.x,origin.x,0.01)
                fuzzyCompare(pose.center.y,origin.y,0.01)
            }
        }
        function test_legacyPresentationsReleaseTheirItems() {
            const animation=createTemporaryObject(animationComponent,ui.contentItem,
                {locate: location=>({x:200,y:180,width:80,rotation:0})})
            for(const style of ["summon","special","activate","negate","turnCounter"]) {
                animation.play({kind:"showCard",style:style,card:{code:89631139,known:true},number:3,duration:80})
                compare(animation.activeCount,1)
                tryCompare(animation,"activeCount",0)
            }
            for(const kind of ["appear","disappear","peek","shuffle","shuffleHand","shuffleSet","target","highlight","reveal"]) {
                animation.play({kind:kind,duration:80,from:{location:4},to:{location:4},
                    fromCard:{code:0,known:false},card:{code:89631139,known:true,instance:99}})
                compare(animation.activeCount,1);tryCompare(animation,"activeCount",0)
            }
            animation.play({kind:"zones",mask:1,duration:667});compare(animation.hintedZones,1)
            animation.clear();compare(animation.hintedZones,0);compare(animation.activeCount,0)
            animation.play({kind:"rps",own:1,opponent:3,duration:80})
            compare(animation.activeCount,1);tryCompare(animation,"activeCount",0)
        }
        function test_centralCardMotionAndDistinctLights(){
            const animation=createTemporaryObject(animationComponent,ui.contentItem)
            for(const style of ["summon","special","activate","negate","turnCounter"]){
                animation.play({kind:"showCard",style:style,card:{code:89631139,known:true}})
                const show=animation.flights[0],body=show.presentation
                findChild(show,"showCardTimeline").pause()
                compare(show.duration,500)
                show.progress=0;compare(body.opacity,0);compare(body.scale,0.94);verify(body.y>0)
                show.progress=0.13;verify(body.opacity>0 && body.opacity<1);verify(body.scale>0.94 && body.scale<1)
                show.progress=0.4;compare(body.opacity,1);compare(body.scale,1);compare(body.y,0);compare(body.rotation,0)
                compare(findChild(show,"summonPresentationLight").visible,style==="summon" || style==="special")
                compare(findChild(show,"activatePresentationLight"),null)
                const card=findChild(show,"presentedCard"),counter=findChild(show,"turnCounterNumber")
                compare(card.grayscale,style==="negate")
                compare(counter.visible,style==="turnCounter")
                if(show.negated) {
                    const shade=findChild(show,"powerCutShade")
                    verify(show.discharge>0.8 && shade.opacity>0 && card.grayscaleOpacity===0)
                    show.progress=0.5
                    compare(card.grayscaleOpacity,1);compare(show.discharge,0)
                    verify(shade.opacity>0.65,"断电时整张卡骤暗")
                    show.progress=0.75
                    compare(card.grayscaleOpacity,1);verify(shade.opacity<0.15,"暗闪结束后仍保持灰阶")
                }
                if(counter.visible) {
                    show.number=12
                    compare(findChild(counter,"duelNumberText").text,"12")
                    verify(counter.turnCounter && counter.width>show.width*0.7)
                }
                const light=findChild(show,"summonPresentationLight")
                if(show.summoning){const before=light.scale;show.progress=0.5;verify(light.scale>before,"召唤柔光向外扩散")}
                show.progress=0.9;verify(body.opacity>0 && body.opacity<1)
                show.progress=1;compare(body.opacity,0)
                animation.clear();compare(animation.activeCount,0)
            }
        }
        function boundsOf(target, root) {
            const p = target.mapToItem(root, 0, 0)
            return [p.x, p.y, target.width, target.height]
        }
        function test_galleryRestoresChoicesAndKeepsOriginalIndex(){
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const control=board.control
            verify(!findChild(control,"expandGallery"))
            const choices=[4,6,7].map((index,i)=>({instance:i<2?71:75,code:89631139,location:16,relativePlayer:0,
                action:i===1?"特殊召唤":"发动效果",label:"测试",index}))
            testSession.request={serial:410,message:11,options:choices}
            waitForRendering(board)
            control.activateZone(0,16)
            tryCompare(control.gallery,"opened",true)
            compare(control.galleryOptions.length,2)
            mouseClick(findChild(control.gallery.contentItem,"galleryCard-4"))
            tryCompare(control.menu,"opened",true)
            compare(testSession.answeredSerial,-1)
            mouseClick(findChild(control.menu.contentItem,"cardAction-6"))
            compare(testSession.answeredChoices,[6])
            tryCompare(control.gallery,"visible",false)
            testSession.request={serial:411,message:11,options:choices}
            waitForRendering(board)
            control.activateZone(0,16)
            tryCompare(control.gallery,"opened",true)
            mouseClick(findChild(control.gallery.contentItem,"galleryCard-7"))
            tryCompare(control.menu,"opened",true)
            compare(testSession.answerCount,1)
            mouseClick(findChild(control.menu.contentItem,"cardAction-7"))
            compare(testSession.answeredChoices,[7]);compare(testSession.answerCount,2)
            tryCompare(control.gallery,"visible",false)
            testSession.request={serial:412,message:15,min:2,max:2,title:"选择两张卡",options:choices.slice(1)}
            tryCompare(control.gallery,"opened",true)
            const gallery=control.gallery.contentItem
            const grid=findChild(gallery,"galleryGrid")
            const before=boundsOf(grid,gallery)
            try {
                testSession.error="请重新选择。".repeat(20)
                waitForRendering(ui.contentItem)
                compare(boundsOf(grid,gallery),before)
            } finally { testSession.error="" }
            mouseClick(findChild(control.gallery.contentItem,"galleryCard-6"))
            compare(control.selected,[6])
            verify(!findChild(control.gallery.contentItem,"collapseGallery"))
            tryCompare(control.menu,"visible",false)
            control.chainExpanded=true
            tryCompare(control.gallery,"visible",false)
            compare(control.selected,[6])
            control.cancelOrFinish()
            verify(control.chainExpanded)
            control.chainExpanded=false
            tryCompare(control.gallery,"visible",true)
            verify(findChild(control.gallery.contentItem,"galleryCard-6").chosen)
            mouseClick(findChild(control.gallery.contentItem,"galleryCard-7"))
            compare(testSession.answerCount,3)
            compare(testSession.answeredChoices,[6,7]);compare(testSession.answeredSerial,412)
            tryCompare(control.gallery,"visible",false)
        }
        function test_graveScrollFollowsOnlyCardChanges_data(){
            return ["我方墓地","对方墓地","我方除外","对方除外","对方额外（表侧）"].map((tag,i)=>({tag,location:[16,16,32,32,64][i]}))
        }
        function test_graveScrollFollowsOnlyCardChanges(data){
            const cards=Array.from({length:31},(_,i)=>({instance:100+i,location:data.location,code:89631139,known:true}))
            const panel=createTemporaryObject(zoneComponent,ui.contentItem,{title:data.tag,width:264,visibleRows:3,compact:true,cardHeight:66})
            panel.height=panel.implicitHeight
            const grid=findChild(panel,"zoneCardsView")
            panel.cards=cards.slice(0,30)
            tryVerify(()=>grid.atYEnd && grid.contentY>0)
            compare(grid.itemAtIndex(29).cardData.instance,129)
            grid.positionViewAtBeginning()
            panel.cards=panel.cards.map(c=>Object.assign({},c,{selected:true}))
            waitForRendering(panel);verify(grid.atYBeginning)
            panel.cards=cards
            tryVerify(()=>grid.atYEnd && grid.itemAtIndex(30)!==null)
            grid.positionViewAtBeginning()
            panel.cards=cards.slice(1)
            tryVerify(()=>grid.atYEnd && grid.contentY>0)
            grid.positionViewAtBeginning()
            panel.cards=cards.slice(0,30)
            tryVerify(()=>grid.atYEnd && grid.itemAtIndex(29).cardData.instance===129)
        }
        function test_impermanenceColumns(){
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const field=board.field
            function column(i){return findChild(field,"impermanenceColumn-"+i)}
            verify(!column(1))
            field.impermanenceColumns=2
            tryVerify(()=>!!column(1))
            const first=column(1)
            verify(!first.enabled)
            const top=findChild(field,"fieldSlot-1-8-3"), bottom=findChild(field,"fieldSlot-0-8-1")
            compare(first.mapToItem(top,0,0),Qt.point(0,0))
            compare(first.mapToItem(bottom,first.width,first.height),Qt.point(bottom.width,bottom.height))
            tryVerify(()=>first.travel>0)
            const arcs=[0,1].map(i=>findChild(first,"impermanenceArc-"+i))
            const phases=arcs.map(arc=>arc.phase)
            verify(phases[0]!==phases[1])
            tryVerify(()=>arcs.every((arc,i)=>arc.phase!==phases[i]))
            first.playbackRate=0
            first.elapsed=0.10
            fuzzyCompare(first.discharge,0.78,0.001)
            compare(first.powerLoss,0)
            first.elapsed=0.195
            fuzzyCompare(first.discharge,1,0.001)
            tryVerify(()=>arcs.every(arc=>arc.opacity===1))
            first.elapsed=0.25
            compare(first.discharge,0)
            for(const arc of arcs)fuzzyCompare(arc.opacity,0.61,0.001)
            compare(first.powerLoss,1)
            for(const [i,slot] of [top,bottom].entries()){
                const edge=findChild(first,"impermanenceSpell-"+i)
                compare(edge.border.color.toString(),Theme.negationEdge)
                compare(edge.height,slot.height-6)
                compare(edge.mapToItem(slot,edge.width/2,edge.height/2),Qt.point(slot.width/2,slot.height/2))
            }
            first.playbackRate=1
            if(captureDirectory){
                wait(600)
                grabImage(field).save(captureDirectory+"/impermanence.png")
                wait(140)
                grabImage(field).save(captureDirectory+"/impermanence-next.png")
            }
            field.impermanenceColumns=18
            tryVerify(()=>!!column(4))
            compare(column(1),first)
            verify(findChild(column(4),"impermanenceArc-0").phase!==arcs[0].phase)
            verify(!column(0) && !column(2) && !column(3))
            try {
                ui.appearance.showImpermanenceColumns=false
                tryVerify(()=>!column(1) && !column(4))
                compare(field.impermanenceColumns,18)
            } finally { ui.appearance.showImpermanenceColumns=true }
            tryVerify(()=>!!column(1) && !!column(4))
            field.live=true
            field.phase=4
            field.impermanenceColumns=31
            testSession.request={serial:184,message:11,options:[
                {index:0,phase:8,label:"进入战斗阶段"},{index:1,phase:512,label:"结束回合"}]}
            tryVerify(()=>column(0)?.phaseTextVisible && column(2)?.phaseTextVisible && column(4)?.phaseTextVisible)
            verify(!column(1).phaseTextVisible && !column(3).phaseTextVisible)
            testSession.request={}
            tryVerify(()=>!column(2).phaseTextVisible && !column(4).phaseTextVisible)
            field.impermanenceColumns=0
            tryVerify(()=>!column(1) && !column(4))
        }
        function test_fieldCornersTrackOccupiedExtraZone(){
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const grid=findChild(board.field,"fieldGrid")
            const mine=grid.cornerColor(4,2),theirs=grid.cornerColor(0,2)
            verify(mine!==theirs)
            compare(grid.cornerColor(2,0),theirs);compare(grid.cornerColor(2,6),mine)
            board.field.scene={extraMonsters:[{empty:true},{instance:7,relativePlayer:1}]}
            verify(![mine,theirs].includes(grid.cornerColor(2,2)))
            compare(grid.cornerColor(2,4),theirs)
            board.field.scene={extraMonsters:[{instance:8,relativePlayer:1},{instance:7,relativePlayer:0}]}
            compare(grid.cornerColor(2,2),theirs);compare(grid.cornerColor(2,4),mine)
        }
        function test_handTraceRequiresVisibleInstance() {
            const cards=[{instance:41,code:89631139},{instance:42,code:89631139,publicHand:true}]
            const row=createTemporaryObject(handComponent,ui.contentItem,{cards:cards,opponentHand:true})
            waitForRendering(row)
            compare(row.activationPoint(41,ui.contentItem),null)
            const tile=findChild(row,"card-42")
            compare(row.activationPoint(42,ui.contentItem),tile.mapToItem(ui.contentItem,tile.width/2,tile.height))
            row.opponentHand=false
            verify(row.activationPoint(41,ui.contentItem).x<row.activationPoint(42,ui.contentItem).x)
            row.movingInstances=[41]
            compare(row.activationPoint(41,ui.contentItem),null)
        }
        function test_activationTrailStartsAtLowerEdge() {
            const view=createTemporaryObject(openingFixture,ui.contentItem)
            const layer=view.animation
            for(const player of [0,1])for(const defense of [false,true]){
                // 发动消息里的第 4 字节是素材序号，横置状态由场面提供。
                const from={player:player,location:4,sequence:1,position:0}
                const origin=layer.activationEdge(from,{defensePosition:defense})
                const pose=layer.locate(Object.assign({},from,{position:defense?4:1}))
                fuzzyCompare(origin.y,Math.max(...pose.corners.map(c=>c.y)),0.1)
                verify(origin.y>pose.center.y)
            }
            const panel=createTemporaryObject(zoneComponent,ui.contentItem,
                {title:"我方除外",cards:[{instance:21,code:89631139},{instance:22,code:89631139}]})
            waitForRendering(panel)
            const tile=findChild(panel,"card-22")
            compare(panel.activationPoint(22,layer),tile.mapToItem(layer,tile.width/2,tile.height))
        }
        function test_activationTrailTracksItsLinkAndResets() {
            const layer=createTemporaryObject(animationComponent,ui.contentItem,{width:800,height:560})
            const strip=createTemporaryObject(chainComponent,ui.contentItem,{links:[],effectSurface:layer,y:380,
                originFor:event=>Qt.point(410,110)})
            const links=[{number:1,instance:702,code:89631139},{number:2,instance:703,code:89631139}]
            const activation={kind:"localCue",style:"activate",duration:320,number:1,playbackRate:0.5,
                card:{instance:702,code:89631139},from:{location:4,sequence:2}}
            strip.pulse(activation)
            strip.links=links.slice(0,1)
            const first=findChild(strip,"chainEntry-1")
            tryVerify(()=>first.receiving)
            const guide=findChild(first,"chainGuide")
            guide.pause()
            compare(guide.duration,920)
            first.travel=0.69
            compare(first.opacity,0)
            verify(!first.enabled)
            const trail=findChild(layer,"chainTrail-1")
            compare(trail.origin,Qt.point(410,110))
            const x=trail.destination.x
            strip.links=links
            first.travel=0.71
            waitForRendering(strip)
            verify(trail.destination.x<x-40,"第二环入列后第一环的落点应一起移动")
            const art=findChild(first,"card-0")
            fuzzyCompare(trail.head.x,art.mapToItem(layer,art.width/2,0).x,1)
            verify(first.opacity>0 && first.enabled)
            verify(!layer.presentationBusy && !layer.transitionBusy)
            strip.resetPulse()
            verify(!first.receiving)
            strip.pulse(activation)
            strip.resetPulse()
            waitForRendering(strip)
            verify(!first.receiving,"跳转前排队的动画不能在重置后启动")
            strip.pulse(Object.assign({},activation,{number:2,playbackRate:4,duration:40,card:{instance:703}}))
            const second=findChild(strip,"chainEntry-2")
            tryCompare(findChild(second,"chainGuide"),"duration",115)
            tryVerify(()=>!second.receiving)
        }
        function test_chainTrailBendsOutwardAndSurvivesFastResolution() {
            const layer=createTemporaryObject(animationComponent,ui.contentItem,{width:800,height:560})
            const strip=createTemporaryObject(chainComponent,ui.contentItem,{links:[],effectSurface:layer,x:96,y:380,
                originFor:event=>Qt.point(event.x,110)})
            for(const x of [220,580,400]){
                strip.pulse({kind:"localCue",style:"activate",duration:160,number:1,card:{instance:9},x:x})
                strip.links=[{number:1,instance:9,code:89631139}]
                const entry=findChild(strip,"chainEntry-1")
                const guide=findChild(entry,"chainGuide")
                verify(entry.receiving && !entry.enabled && !entry.opacity)
                guide.pause()
                strip.links=[Object.assign({},strip.links[0],{resolving:true})]
                strip.links=[Object.assign({},strip.links[0],{solved:true,resolving:false})]
                strip.links=[]
                verify(entry.receiving && strip.visible && !strip.enabled && !strip.previewLink)
                const trail=findChild(layer,"chainTrail-1")
                const mid=trail.pointAt(0.38)
                if(x===400)verify(Math.abs(mid.x-x)<15)
                else {
                    verify(x<400 ? mid.x<x : mid.x>x)
                    verify(mid.y>110+(trail.destination.y-110)*0.7)
                }
                entry.travel=0.85
                verify(entry.opacity>0 && entry.link.solved)
                compare(trail.head,trail.destination)
                guide.resume()
                tryCompare(strip,"visible",false)
                verify(!findChild(layer,"chainTrail-1"))
            }
        }
        function test_chainNumbersScaleAndSeparate() {
            const links=Array.from({length:12},(_,i)=>({number:i+1,player:0,location:64,sequence:0,code:89631139}))
            const strip=createTemporaryObject(chainComponent,ui.contentItem,{links:[]})
            verify(!strip.visible)
            strip.links=links.slice(0,1)
            verify(strip.visible && findChild(strip,"chainNumber-1").visible)
            strip.links=links.slice(0,4)
            const entry=n=>findChild(strip,"chainEntry-"+n)
            const badge=n=>findChild(strip,"chainNumber-"+n)
            const left=n=>entry(n).mapToItem(strip,0,0).x
            verify(left(1)>=0 && left(4)+entry(4).width<=strip.width)
            for(let i=1;i<4;++i) verify(left(i)+entry(i).width<=left(i+1),"同一堆的连锁要分开显示")
            strip.pulse({kind:"chainSolve",number:4,duration:125})
            verify(strip.resolvingPulse && entry(4).pulsing && !entry(3).pulsing)
            tryVerify(()=>!entry(4).pulsing)
            const size=badge(1).width
            strip.links=links
            tryVerify(()=>left(12)+entry(12).width<=strip.width)
            verify(badge(12).width>=64 && badge(12).width<=80)
            const text=findChild(badge(12),"duelNumberText")
            compare(text.text,"12");verify(text.font.pixelSize>40 && !text.truncated)
            strip.contentX=0
            strip.links=links.map(link=>Object.assign({},link,{resolving:link.number===12}))
            tryVerify(()=>left(12)+entry(12).width<=strip.width)
            for(let n=11;n>=1;--n) {
                strip.links=links.map(link=>Object.assign({},link,{solved:link.number>n,resolving:link.number===n}))
                tryVerify(()=>left(n)>=0 && left(n)+entry(n).width<=strip.width)
                tryVerify(()=>left(Math.max(1,n-3))>=0,1000,"逆序处理时保留接下来的三环")
                verify(entry(n).resolving && badge(n).visible && badge(n+1).visible)
                verify(badge(n+1).opacity < badge(n).opacity)
                compare(badge(n).width,size)
            }
            strip.links=links.map(link=>Object.assign({},link,{solved:true}))
            verify(!strip.visible)
        }
        function test_chainChoiceHover() {
            const strip=createTemporaryObject(chainComponent,ui.contentItem,{links:[],showing:true,z:300})
            const full="对方场上1只怪兽的控制权直到结束阶段得到"
            const links=["自己抽2张",full,"",full].map((choiceText,i)=>({
                number:i+1,instance:701+i,player:i%2,code:89631139,choiceText,
                resolving:i===0,solved:i>0,lostTarget:i===3
            }))
            const fixture=createTemporaryObject(temporaryBinding,ui.contentItem,{target:strip,property:"links",value:links})
            try {
                tryCompare(strip,"visible",true)
                const cards=links.map(link=>item("chainEntry-"+link.number))
                tryVerify(()=>cards.every(card=>card.arrival===1))
                const brief=item("chainOption-1"),extended=item("chainOption-2"),lost=item("chainOption-4")
                compare(brief.text,"自己抽2张")
                verify(!brief.truncated)
                verify(!item("chainOption-3").visible)
                verify(extended.truncated && lost.truncated)
                compare(extended.lineCount,1)
                compare(extended.y,brief.y)
                verify(lost.y<extended.y)
                const tip=findChild(cards[1],"chainOptionTip-2")
                const hover=card=>mouseMove(card,card.width/2,card.height/2)
                hover(cards[1])
                tryCompare(tip,"visible",true)
                compare(tip.contentItem.text,full)
                verify(!tip.contentItem.truncated)
                compare(strip.previewLink.number,2)
                if(captureDirectory) {
                    wait(160)
                    grabImage(ui.contentItem).save(captureDirectory+"/chain-choice-hover.png")
                }
                const multiple=[full,full,full].join("、")
                fixture.value=links.map(link=>link.number===2 ? Object.assign({},link,{choiceText:multiple}) : link)
                tryCompare(tip.contentItem,"text",multiple)
                tryVerify(()=>tip.contentItem.lineCount>1 && !tip.contentItem.truncated)
                compare(extended.lineCount,1)
                compare(extended.y,brief.y)
                hover(cards[0])
                tryCompare(tip,"visible",false)
                verify(!findChild(cards[0],"chainOptionTip-1").visible)
                compare(strip.previewLink.number,1)
            } finally {
                mouseMove(ui.contentItem,1,1)
                fixture.destroy()
            }
        }
        function test_chainResultsKeepNegationAndNumbers() {
            const bg=createTemporaryObject(playerHudBackdrop,ui.contentItem,{width:880,height:164,color:"#14213d"})
            const links=[46986414,89631139,53129443,14558127,10045474].map((code,i)=>({
                number:i+1,player:i===3?0:1,code,instance:i+1,confirmed:true,
                solved:i>0 && i!==3,negated:i===3,resolving:i===0 || i===3
            }))
            const strip=createTemporaryObject(chainComponent,bg,{width:bg.width,links})
            const part=(name,n)=>findChild(strip,"chain"+name+"-"+n)
            compare(strip.current,0)
            compare(part("Status",1).text,"处理中")
            compare(part("StatusIcon",1).kind,"play")
            for(let n=1;n<=5;++n) {
                verify(part("Number",n).visible)
                compare(part("Entry",n).resolving,n===1)
                if(n===1)continue
                compare(part("Status",n).text,n===4?"已无效":"已处理")
                compare(part("StatusIcon",n).kind,n===4?"close":"confirm")
                verify(part("Number",n).opacity<1 && part("Status",n).opacity===1)
            }
            tryCompare(part("Entry",5),"opacity",1)
            waitForRendering(bg)
            if(captureDirectory) {
                wait(120)
                grabImage(bg).save(captureDirectory+"/chain-results.png")
            }
            strip.links=links.map(link=>Object.assign({},link,{solved:link.number>1,resolving:link.number===1}))
            compare(part("Status",4).text,"已无效")
            compare(part("StatusIcon",4).kind,"close")
            strip.links=links.map(link=>Object.assign({},link,{solved:link.number>3,resolving:link.number===3}))
            compare(part("Status",1).text,"待处理")
            verify(!part("StatusIcon",1).visible)
            compare(part("Status",3).text,"处理中")
        }
        function test_stationaryHintsKeepGraveSlots_data(){
            return [{tag:"target-middle",kind:"target",index:1},{tag:"target-top",kind:"target",index:2},
                {tag:"highlight",kind:"highlight",index:1}]
        }
        function test_zzzReplayEffectParagraph(){
            const session=client.session, panel=item("cardInformationPanel")
            const check=n=>tryVerify(()=>panel.highlight && panel.highlight.text.startsWith(n),1500,
                "录像步骤 "+session.replayPosition+" 期望 "+n+"，当前详情 "+panel.card.code
                +"，连锁 "+JSON.stringify(panel.effectLink)+"，悬停实例 "+client.hoveredInstance)
            try {
                verify(testDriver.startFastReplayFixture(false,0,false,true))
                waitForRendering(panel)
                mouseMove(item("centerOverlay"),4,4)
                session.seekReplay(3)
                check("②")
                session.seekReplay(5)
                check("①")
                const first=item("chainMarker-1")
                mouseMove(first,first.width/2,first.height/2)
                check("②")
                mouseMove(item("centerOverlay"),4,4)
                check("①")
                session.seekReplay(7)
                check("②")
                const current=item("chainMarker-1"), second=item("chainMarker-2")
                compare(current.link.instance,second.link.instance)
                verify(second.link.solved && current.link.resolving)
                if(captureDirectory) {
                    waitForRendering(panel)
                    grabImage(panel).save(captureDirectory+"/chain-current-effect.png")
                }
                verify(!second.visible && current.visible)
                check("②")
                const strip=item("chainMarkers")
                const override=createTemporaryObject(temporaryBinding,ui.contentItem,{
                    target:strip,property:"links",value:[current.link,Object.assign({},second.link,{negated:true})]
                })
                try {
                    tryVerify(()=>second.link.negated && !second.visible)
                    verify(current.visible)
                    mouseMove(current,current.width/2,current.height/2)
                    tryCompare(strip,"hoveredNumber",1)
                    mouseMove(item("centerOverlay"),4,4)
                    check("②")
                } finally { override.when=false }
                session.seekReplay(8)
                tryCompare(panel,"highlight",null)
            } finally {session.leave()}
        }
        function test_zzzReplayOpponentExtra(){
            const session=client.session, field=item("duelField"), tray=item("pileTray")
            verify(testDriver.startReplayDeckFixture())
            try {
                session.seekReplay(1)
                tryVerify(()=>!item("homeTransition").moving)
                const cards=Array.from({length:15},(_,i)=>Object.assign({},client.cardInfo(i<13?89631139:46986414),
                    {instance:9400+i,location:64,known:true,faceDown:i<13,sequence:i}))
                const binding=createTemporaryObject(temporaryBinding,ui.contentItem,{target:field,property:"scene",
                    value:Object.assign({},field.scene,{opponentExtra:cards})})
                waitForRendering(ui.contentItem)
                mouseClick(item("pile-1-64"))
                tryVerify(()=>tray.visible)
                compare(tray.title,"对方额外卡组")
                compare(tray.entries.length,15)
                compare(tray.entries.slice(0,3).map(e=>e.sequence),[13,14,0])
                verifyExtraGrid(tray)
                const down=item("extraDeckCard-0")
                compare(down.knownBackAmount,0)
                mouseMove(down,down.width/2,down.height/2)
                tryVerify(()=>client.detail.code===89631139)
                const shuffled=cards.slice()
                shuffled[0]=Object.assign({},cards[0],{code:14558127,instance:9500})
                binding.value=Object.assign({},field.scene,{opponentExtra:shuffled})
                tryVerify(()=>client.detail.code===14558127)
                verify(!session.replayPlaying)
                binding.when=false
                session.swapReplayView()
                tryCompare(tray,"opened",false)
                mouseClick(item("pile-1-64"))
                tryVerify(()=>tray.visible && tray.extra)
                compare(tray.cards.length,client.scene.opponentExtra.length)
            } finally {session.leave()}
        }
        function test_zzzReplayDeckOrder(){
            const session=client.session
            try {
                verify(testDriver.startReplayDeckFixture())
                session.seekReplay(1)
                const tray=item("pileTray")
                tryVerify(()=>!item("homeTransition").moving)
                function openDeck(player,top,next,size) {
                    waitForRendering(ui.contentItem)
                    mouseClick(item("pile-"+player+"-1"))
                    tryCompare(tray,"mainDeck",true)
                    compare(tray.title,player?"对方主卡组":"我方主卡组")
                    compare(tray.remaining.size,size)
                    compare(tray.entries.length,size)
                    compare(tray.entries[0].code,top)
                    compare(tray.entries[1].code,next)
                    compare(tray.entries[size-1].code,14558127)
                    compare(item("replayDeckCard-0").cardData.code,top)
                    const last=item("replayDeckCard-"+(size-1))
                    const edge=last.mapToItem(tray,last.width,last.height)
                    verify(edge.x<=tray.width && edge.y<=tray.height)
                    verify(!session.replayPlaying)
                }
                openDeck(0,89631139,89631139,40)
                const first=item("replayDeckCard-0")
                mouseMove(first,first.width/2,first.height/2)
                tryCompare(first,"artworkReady",true)
                tryVerify(()=>client.detail.code===89631139)
                mouseClick(first)
                compare(session.replayPosition,1)
                verify(tray.mainDeck)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/replay-deck.png")
                session.stepReplay()
                compare(tray.entries.length,39)
                compare(client.scene.ownHand[0].code,89631139)
                tryCompare(item("duelAnimations"),"activeCount",0)
                const top=item("replayDeckCard-0")
                mouseMove(top,top.width/2,top.height/2)
                tryCompare(top,"hovered",true)
                session.stepReplay()
                compare(tray.entries[0].code,14558127)
                tryCompare(item("duelAnimations"),"activeCount",0)
                tryVerify(()=>client.detail.code===14558127,500)
                mouseClick(item("replayDeckCard-0"),4,4,Qt.RightButton)
                verify(tray.opened)
                mouseClick(item("duelStage"),36,50)
                tryCompare(tray,"opened",false)
                openDeck(1,53129443,46986414,40)
                session.swapReplayView()
                tryCompare(tray,"opened",false)
                openDeck(1,14558127,83764718,39)
                session.stepReplay()
                compare(client.scene.opponentHand[1].code,14558127)
                compare(tray.entries[0].code,83764718)
                session.seekReplay(1)
                tryCompare(tray,"opened",false)
                openDeck(0,53129443,46986414,40)
                mouseClick(findChild(tray,"trayPrimary"))
                tryCompare(tray,"opened",false)
                session.replaySpeed=1
                session.playReplay(true)
                mouseClick(item("pile-0-1"))
                verify(session.replayPlaying && tray.mainDeck)
                let refreshes=0
                item("replayDeckCard-0").cardDataChanged.connect(()=>++refreshes)
                tryCompare(session,"replayPosition",session.replayLength)
                verify(tray.mainDeck)
                compare(tray.entries[0].code,53129443)
                compare(refreshes,0,"另一方抽牌和洗牌不应刷新正在查看的卡图")
            } finally { session.leave() }
        }
        function test_zzzReplayHandsStayVisible(){
            const session=client.session
            try {
                verify(testDriver.startReplayHandsFixture())
                session.seekReplay(2)
                session.stepReplay()
                const motion=item("duelAnimations")
                const draw=motion.flights.find(f=>f.motion==="move" && f.destinationLocation.location===2)
                verify(draw && draw.flip && !draw.turningDown)
                compare(draw.targetBack,0)
                session.seekReplay(3)
                session.stepReplay()
                compare(motion.flights.length,2)
                for(const slide of motion.flights) {
                    compare(slide.motion,"move")
                    verify(!slide.flip && !slide.presentedCard.concealed)
                    compare(slide.presentedCard.backOpacity,0)
                }
                session.seekReplay(4)
                session.stepReplay()
                const set=motion.flights.find(f=>f.destinationLocation.location===8)
                verify(set.turningDown && !set.handLanding)
                compare(set.sourceBack,0)
                compare(set.targetBack,1)
                tryCompare(motion,"activeCount",0)
                for(let view=0;view<2;++view) {
                    waitForRendering(ui.contentItem)
                    for(const side of ["ownHand","opponentHand"]) {
                        const card=client.scene[side][0]
                        const tile=findChild(item(side+"Row"),"card-"+card.instance)
                        verify(!tile.concealed && !card.publicHand)
                        compare(tile.backOpacity,0,side)
                    }
                    const spell=client.scene[view?"ownSpells":"opponentSpells"][2]
                    const cover=findChild(item("duelField"),"card-"+spell.instance)
                    verify(spell.faceDown && !cover.concealed)
                    compare(cover.backOpacity,1)
                    mouseMove(cover,cover.width/2,cover.height/2)
                    tryVerify(()=>client.detail.code===53129443)
                    if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/replay-hands-"+view+".png")
                    session.swapReplayView()
                }
            } finally {session.leave()}
        }
        function test_zzzReplayAvatars(){
            const s=client.session,hud=item("fieldStatusPanel")
            const a=item("playerAvatar-0"),b=item("playerAvatar-1")
            const endpoint=a.endpoint
            try {
                ui.width=1100;ui.height=760
                verify(testDriver.startChatReplayFixture())
                s.seekReplay(3)
                tryCompare(hud,"visible",true)
                a.endpoint=b.endpoint=testDriver.avatarFixtureEndpoint()
                testDriver.resetAvatarRequests()
                waitForRendering(hud)
                const paper=Qt.resolvedUrl("../../qml/art/rps-paper.svg"),rock=Qt.resolvedUrl("../../qml/art/rps-rock.svg")
                a.imageSource=paper
                b.imageSource=rock
                tryVerify(()=>hud.replayCache.size===2)
                ui.avatarLookupEnabled=true
                tryCompare(a,"accountName","first")
                tryCompare(b,"accountName","second")
                verify(a.lookupEnabled && b.lookupEnabled)
                mouseClick(item("replaySwap"))
                tryCompare(a,"accountName","second")
                tryCompare(b,"accountName","first")
                tryCompare(hud,"ownAvatar",rock)
                tryCompare(hud,"opponentAvatar",paper)
                compare(testDriver.avatarRequestCount("first"),0)
                compare(testDriver.avatarRequestCount("second"),0)
            } finally {
                ui.avatarLookupEnabled=false
                a.endpoint=b.endpoint=endpoint
                s.leave()
            }
        }
        function test_zzzExportPortraitWait(){
            const s=client.session,panel=item("replayPanel"),hud=item("fieldStatusPanel")
            const a=item("playerAvatar-0"),b=item("playerAvatar-1"),old=panel.exporter,previous=ui.videoExport
            const recorder=createTemporaryObject(waitingExporter,ui.contentItem)
            try {
                ui.width=1920;ui.height=1080
                verify(testDriver.startChatReplayFixture())
                s.seekReplay(1)
                tryCompare(panel,"visible",true)
                ui.videoExport=recorder
                panel.exporter=recorder
                waitForRendering(hud)
                a.pendingRequest={abort:function(){}}
                b.pendingRequest={abort:function(){}}
                mouseClick(item("exportVideo"))
                wait(180)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/clicked.png")
                compare(recorder.pendingPortraits.length,2)
                compare(item("exportProgress").text,"正在加载头像")
                mouseClick(item("cancelVideoExport"))
                compare(recorder.busy,false)
                mouseClick(item("exportVideo"))
                a.imageSource=Qt.resolvedUrl("../../qml/art/rps-paper.svg")
                a.pendingRequest=null
                tryVerify(()=>!!recorder.received[a.accountName]?.startsWith("data:image/png;base64,"))
                compare(item("exportProgress").text,"正在加载头像")
                verify(!(b.accountName in recorder.received))
                b.imageSource=Qt.resolvedUrl("../../qml/art/rps-rock.svg")
                b.pendingRequest=null
                tryCompare(item("exportProgress"),"text","正在导出  0%")
                verify(recorder.received[b.accountName].startsWith("data:image/png;base64,"))
                verify(recorder.received.first!==recorder.received.second)
                // 署名观战者尚未发言时也能等待其预载头像，缺图立即使用默认图标。
                recorder.cancel()
                s.leave()
                verify(testDriver.startWatcherReplayFixture())
                s.seekReplay(1)
                waitForRendering(hud)
                const observer=item("replayObserver-1")
                compare(observer.accountName,"小月")
                observer.pendingRequest={abort:function(){}}
                recorder.pendingPortraits=["小月","没有头像"]
                recorder.busy=true
                tryVerify(()=>recorder.received["没有头像"]==="")
                verify(!("小月" in recorder.received))
                observer.imageSource=Qt.resolvedUrl("../../qml/art/rps-scissors.svg")
                observer.pendingRequest=null
                tryVerify(()=>!!recorder.received["小月"]?.startsWith("data:image/png;base64,"))
                recorder.cancel()
                s.leave()
                verify(testDriver.startTagReplayFixture())
                s.playReplay(false)
                waitForRendering(hud)
                const partner=item("tagAvatar-1")
                partner.pendingRequest={abort:function(){}}
                recorder.pendingPortraits=["B"]
                recorder.busy=true
                s.swapReplayView()
                wait(150)
                compare(recorder.pendingPortraits.length,1)
                partner.imageSource=Qt.resolvedUrl("../../qml/art/limited.svg")
                partner.pendingRequest=null
                tryVerify(()=>!!recorder.received.B?.startsWith("data:image/png;base64,"))
                compare(recorder.pendingPortraits.length,0)
            } finally {
                a.pendingRequest=b.pendingRequest=null
                ui.videoExport=previous
                panel.exporter=old
                s.leave()
            }
        }
        function test_zzzTagVideoPortraits(){
            const s=client.session,hud=item("fieldStatusPanel"),panel=item("replayPanel")
            const old=panel.exporter
            const recorder={busy:false,folder:"",error:"",progress:0,clearError:function(){},
                start:function(first,last,speed,chat,images){this.images=images}}
            const icons=["rps-paper.svg","rps-rock.svg","rps-scissors.svg","limited.svg"]
            function checkChats(sources) {
                const list=item("chatMessages")
                tryCompare(list,"count",4)
                for(let seat=0;seat<4;++seat) {
                    list.positionViewAtIndex(seat,ListView.Contain)
                    tryVerify(()=>!!list.itemAtIndex(seat))
                    const face=findChild(list.itemAtIndex(seat),"chatAvatar")
                    verify(!face.lookupEnabled)
                    tryCompare(face,"readySource",sources[seat])
                }
            }
            try {
                ui.width=1920;ui.height=1080
                verify(testDriver.startTagReplayFixture())
                s.playReplay(false)
                s.seekReplayTurn(1)
                tryCompare(panel,"visible",true)
                panel.exporter=recorder
                waitForRendering(hud)
                for(let i=0;i<4;i++){
                    const face=findChild(hud,"tagAvatar-"+i)
                    compare(face.accountName,["A","B","C","D"][i])
                    face.imageSource=Qt.resolvedUrl("../../qml/art/"+icons[i])
                }
                tryVerify(()=>hud.portraits().every(p=>p.startsWith("data:image/png;base64,")))
                tryCompare(hud,"ownAvatar",Qt.resolvedUrl("../../qml/art/"+icons[0]))
                tryCompare(hud,"opponentAvatar",Qt.resolvedUrl("../../qml/art/"+icons[3]))
                const urls=icons.map(icon=>Qt.resolvedUrl("../../qml/art/"+icon))
                checkChats(urls)
                s.seekReplayTurn(3)
                checkChats(urls)
                s.swapReplayView()
                s.seekReplayTurn(1)
                checkChats(urls)
                mouseClick(item("exportVideo"))
                const photos=recorder.images
                compare(photos.length,4)
                compare(new Set(photos).size,4)
                ui.videoPortraits=photos
                ui.videoRendering=true
                for(const [turn,left,right] of [[1,3,0],[2,2,0],[3,2,1],[4,3,1],[2,2,0]]){
                    s.seekReplayTurn(turn)
                    tryCompare(hud,"ownAvatar",photos[left])
                    tryCompare(hud,"opponentAvatar",photos[right])
                    checkChats(photos)
                }
                ui.videoPortraits=[photos[0],photos[1],"",photos[3]]
                tryCompare(hud,"ownAvatar","")
                checkChats(ui.videoPortraits)
                compare(String(hud.opponentAvatar),photos[0])
                s.seekReplayTurn(4)
                tryCompare(hud,"ownAvatar",photos[3])
            } finally {
                ui.videoPortraits=[]
                ui.videoRendering=false
                panel.exporter=old
                s.leave()
            }
        }
        function test_zzzVideoPortraits(){
            const s=client.session,panel=item("replayPanel"),hud=item("fieldStatusPanel")
            const a=item("playerAvatar-0"),b=item("playerAvatar-1"),old=panel.exporter
            const recorder={busy:false,folder:"",error:"",progress:0,clearError:function(){},
                start:function(first,last,speed,chat,images){this.images=images}}
            try {
                ui.width=1920;ui.height=1080
                verify(testDriver.startChatReplayFixture())
                s.seekReplay(3)
                tryCompare(panel,"visible",true)
                panel.exporter=recorder
                waitForRendering(hud)
                a.imageSource=Qt.resolvedUrl("../../qml/art/rps-paper.svg")
                b.imageSource=Qt.resolvedUrl("../../qml/art/rps-rock.svg")
                tryCompare(a,"status",Image.Ready)
                tryCompare(b,"status",Image.Ready)
                waitForRendering(hud)
                mouseClick(item("exportVideo"))
                a.imageSource=b.imageSource=""
                ui.videoRendering=true
                if(recorder.images) ui.videoPortraits=recorder.images
                waitForRendering(hud)
                if(captureDirectory){
                    wait(200)
                    grabImage(ui.contentItem).save(captureDirectory+"/video-portraits.png")
                    ui.videoPortraits=[]
                    wait(200)
                    grabImage(ui.contentItem).save(captureDirectory+"/video-default.png")
                    ui.videoPortraits=recorder.images
                }
                verify(!!recorder.images)
                verify(recorder.images[0].startsWith("data:image/png;base64,"))
                verify(recorder.images[1].startsWith("data:image/png;base64,"))
                verify(recorder.images[0]!==recorder.images[1])
                tryCompare(a,"status",Image.Ready)
                tryCompare(b,"status",Image.Ready)
                compare(String(hud.ownAvatar),recorder.images[0])
                compare(String(hud.opponentAvatar),recorder.images[1])
            } finally {
                if(recorder.images) ui.videoPortraits=[]
                ui.videoRendering=false
                panel.exporter=old
                s.leave()
            }
        }
        function test_zzzReplayVideoTable(){
            const s=client.session, field=item("duelField")
            ui.width=1920;ui.height=1080
            try {
                verify(testDriver.startFastReplayFixture(false,12))
                s.playReplay(false)
                s.seekReplay(13)
                waitForRendering(field)
                const normal=field.width
                ui.videoRendering=true
                const animations=item("duelAnimations")
                animations.play({kind:"dice",player:0,values:[2],duration:550})
                const faces=findChild(animations.flights.find(f=>f.motion==="dice"),"dieFaces")
                verify(!faces.asynchronous)
                compare(faces.status,Image.Ready)
                animations.clear()
                verify(item("cardPile-0-16").visible && item("cardPile-1-16").visible)
                waitForRendering(field)
                verify(item("fieldStatusPanel").visible && item("duelHistory").visible)
                const rail=item("activityPanel")
                fuzzyCompare(rail.mapToItem(ui.contentItem,0,0).x,ui.width*0.75,2)
                verify(!item("chatPanel").visible)
                for(const name of ["cardInformationPanel","replayPanel","centerOverlay","chainMarkers","duelDivider"])
                    verify(!item(name).visible,name)
                verify(field.width>normal)
                fuzzyCompare(field.mapToItem(ui.contentItem,field.width/2,0).x,ui.width*3/8,2)
                verify(field.fitScale*1000*ui.uiScale>ui.width*0.75*0.9)
                for(const name of ["ownHandRow","opponentHandRow"]){
                    const hand=item(name)
                    verify(hand.visible && hand.leftInset===0 && hand.rightInset===0,name)
                    verify(hand.mapToItem(ui.contentItem,0,0).y>=0)
                    verify(hand.mapToItem(ui.contentItem,0,hand.height).y<=ui.height)
                }
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/video-table.png")
                ui.videoRendering=false
                verify(item("cardPile-0-16").visible)
                verify(item("cardInformationPanel").visible && item("duelHistory").visible && item("replayPanel").visible)
                verify(item("fieldStatusPanel").visible && item("centerOverlay").visible && item("duelDivider").visible)
            } finally {ui.videoRendering=false;s.leave()}
        }
        function test_zzzWatcherVideoPortraits(){
            const s=client.session,panel=item("replayPanel"),chat=item("chatPanel"),list=item("chatMessages")
            const old=panel.exporter
            const recorder={busy:false,progress:0,folder:"",error:"",clearError:function(){},
                start:function(first,last,rate,enabled,seats,images){this.enabled=enabled;this.images=images}}
            try {
                ui.width=1920; ui.height=1080
                panel.exporter=recorder
                verify(testDriver.startWatcherReplayFixture())
                s.seekReplay(1)
                tryCompare(panel,"visible",true)
                tryCompare(list,"count",1)
                waitForRendering(panel)
                for(let i=0;i<2;++i) {
                    const avatar=findChild(chat,"replayObserver-"+i)
                    compare(avatar.accountName,["小星","小月"][i])
                    avatar.imageSource=Qt.resolvedUrl("../../qml/art/"+["rps-paper.svg","rps-rock.svg"][i])
                }
                tryVerify(()=>chat.thumbnails.size===2)
                const box=item("videoWithChat")
                if(box.checked)mouseClick(box)
                mouseClick(item("exportVideo"))
                verify(!recorder.enabled)
                compare(Object.keys(recorder.images).length,0)
                mouseClick(box)
                mouseClick(item("exportVideo"))
                verify(recorder.enabled)
                const images=recorder.images
                compare(Object.keys(images).length,2)
                verify(images["小星"]!==images["小月"])
                function check() {
                    tryCompare(list,"count",3)
                    for(let i=0;i<3;++i) {
                        list.positionViewAtIndex(i,ListView.Contain)
                        tryVerify(()=>!!list.itemAtIndex(i))
                        const face=findChild(list.itemAtIndex(i),"chatAvatar")
                        verify(!face.lookupEnabled)
                        tryCompare(face,"readySource",["",images["小星"],images["小月"]][i])
                        compare(s.chatEntries[i].side,"observer")
                    }
                }
                s.seekReplay(3)
                check()
                s.swapReplayView()
                check()
                s.seekReplay(1)
                tryCompare(list,"count",1)
                ui.videoObservers=images
                ui.videoRendering=true
                s.seekReplay(3)
                check()
            } finally {
                ui.videoRendering=false;ui.videoObservers={}
                panel.exporter=old
                s.leave()
            }
        }
        function test_zzzVideoWithChat(){
            const s=client.session,panel=item("replayPanel")
            const recorder={busy:false,progress:0,folder:"",error:"",chat:null,
                start:function(first,last,rate,chat){this.chat=chat;this.range=[first,last,rate]},clearError:function(){}}
            try {
                ui.width=1100;ui.height=760
                panel.exporter=recorder
                verify(testDriver.startChatReplayFixture())
                s.seekReplay(3)
                tryCompare(panel,"visible",true)
                const box=item("videoWithChat")
                waitForRendering(panel)
                verify(box.visible && !box.checked)
                compare(box.text,"附带聊天")
                verify(!findChild(panel,"clipReset"))
                verify(!findChild(panel,"saveCleanReplay"))
                mouseClick(item("exportVideo"))
                compare(recorder.chat,false)
                mouseClick(box)
                mouseClick(item("exportVideo"))
                compare(recorder.chat,true)
                const chat=item("replayChat"), history=item("duelHistory")
                verify(chat.visible && history.visible && panel.visible)
                verify(!findChild(chat,"chatInput").visible)
                verify(!findChild(panel,"toggleReplayChat"))
                const messages=item("chatMessages")
                tryCompare(messages,"count",2)
                const originalSide=s.chatEntries[0].self
                mouseClick(item("replaySwap"))
                compare(s.chatEntries[0].self,!originalSide)
                mouseClick(item("replaySwap"))
                s.seekReplay(1)
                tryCompare(messages,"count",1)
                s.seekReplay(3)
                tryCompare(messages,"count",2)
                for(const size of test_layout_data()) {
                    ui.width=size.w; ui.height=size.h
                    waitForRendering(panel)
                    verify(history.height>100 && chat.height>100,size.tag)
                    verify(history.mapToItem(chat,0,history.height).y<=0,size.tag)
                    verify(chat.mapToItem(panel,0,chat.height).y<=0,size.tag)
                    for(const name of ["clipStart","clipEnd","videoWithChat","exportVideo","replayTakeover","replaySwap","replayExit"]) {
                        const [x,y,w,h]=boundsOf(item(name),panel)
                        verify(x>=0 && y>=0 && w>0 && h>0 && x+w<=panel.width && y+h<=panel.height,size.tag+" "+name)
                    }
                    const [x,y,w,h]=boundsOf(item("exportVideo"),panel)
                    const [cx,cy,cw,ch]=boundsOf(box,panel)
                    fuzzyCompare(y+h/2,cy+ch/2,1)
                    fuzzyCompare(w,cw,1,size.tag+" 导出和聊天开关等宽")
                    fuzzyCompare(cx-x-w,panel.dividerHeight,1,size.tag+" 两个点击区域由竖线分隔")
                    fuzzyCompare((x+cx+cw)/2,panel.width/2,1,size.tag+" 导出和聊天开关整体居中")
                    const speed=boundsOf(item("replaySpeed"),panel)
                    verify(cy-speed[1]-speed[3]>=6,size.tag+" 导出行与倍速分开")
                    verify(boundsOf(item("replaySwap"),panel)[1]>=cy+ch+3,size.tag+" 底部操作与导出分开")
                    // 在缩放后的实际画面取样，防止分界线虽有高度却被取整掉。
                    const frame=grabImage(ui.contentItem)
                    const factor=frame.width/ui.width
                    const top=panel.mapToItem(ui.contentItem,0,0)
                    let hits=0
                    for(let i=1;i<=9;++i) {
                        const px=Math.round((top.x+i*panel.width*ui.uiScale/10)*factor)
                        const py=Math.round(top.y*factor)
                        const base=frame.green(px,py-3)
                        if(Math.max(frame.green(px,py-1),frame.green(px,py),frame.green(px,py+1))>base+12)++hits
                    }
                    verify(hits>=7,size.tag+" 聊天与回放之间应画出连续的分界线")
                    if(captureDirectory)frame.save(captureDirectory+"/chat-replay-"+size.tag+".png")
                }
                ui.width=1100;ui.height=760
                waitForRendering(panel)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/chat-controls.png")
                s.seekReplay(2)
                const exportButton=item("exportVideo")
                mouseMove(exportButton,exportButton.width/2,exportButton.height/2)
                tryVerify(()=>item("exportHint").visible)
                mouseClick(item("clipStart"))
                compare(panel.firstStep,2,"导出提示不会拦截设置片段起点")
                mouseClick(item("replayRate-0.5"))
                mouseClick(item("exportVideo"))
                compare(recorder.range,[2,3,0.5])
                compare(recorder.chat,true)
                const area=boundsOf(item("videoExportArea"),panel)
                const playback=boundsOf(item("replayPlay"),panel)
                const result=Object.assign({},recorder,{folder:"file:///Videos/Sidera%20YGO/",
                    savedPath:"C:/Videos/Sidera YGO/回放 (2-3).mp4",reveals:0,
                    revealVideo:function(){++this.reveals;return true}})
                panel.exporter=result
                tryCompare(item("videoSaved"),"visible",true)
                compare(boundsOf(item("videoSaved"),panel),area)
                compare(boundsOf(item("replayPlay"),panel),playback)
                verify(!exportButton.visible && !box.visible && !item("clipStart").visible && !item("clipEnd").visible)
                mouseClick(item("videoSaved"),20,20,Qt.RightButton)
                mouseClick(item("revealVideo"))
                compare(result.reveals,1)
                verify(item("videoSaved").visible)
                mouseClick(item("dismissVideoSaved"))
                waitForRendering(panel)
                verify(!item("videoSaved").visible && exportButton.visible && box.checked)
                compare(boundsOf(item("videoExportArea"),panel),area)
                verify(item("openVideoFolder").visible)
                result.range=[]
                mouseClick(exportButton)
                compare(result.range,[2,3,0.5])
                compare(result.chat,true)
                mouseClick(box)
                mouseClick(item("exportVideo"))
                compare(panel.exporter.chat,false)
                compare(panel.exporter.range,[2,3,0.5])
                mouseClick(box)
                panel.exporter=Object.assign({},result,{busy:true,folder:"",savedPath:""})
                verify(!item("videoSaved").visible)
                panel.exporter=Object.assign({},result,{savedPath:"C:/Videos/Sidera YGO/回放 (2-3) (2).mp4"})
                tryCompare(item("videoSaved"),"visible",true)
                mouseClick(item("dismissVideoSaved"))
                waitForRendering(panel)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/chat-folder.png")
                ui.width=1920;ui.height=1080;ui.videoRendering=true
                waitForRendering(panel.parent)
                verify(item("chatPanel").visible && item("duelHistory").visible)
                verify(!findChild(item("chatPanel"),"chatInput").visible)
                s.leave()
                verify(!box.checked)
            } finally {ui.videoRendering=false;panel.exporter=null;s.leave()}
        }
        function test_zzzReplayVideoRange(){
            const s=client.session, panel=item("replayPanel")
            const recorder={busy:false,progress:0,folder:"",error:"",range:[],
                start:function(first,last,rate){ this.range=[first,last,rate] },clearError:function(){}}
            try {
                panel.exporter=recorder
                verify(testDriver.startFastReplayFixture(false,40))
                s.playReplay(false)
                tryCompare(panel,"visible",true)
                waitForRendering(panel)
                const button=item("exportVideo")
                compare(button.text,"导出为视频")
                compare(button.hint,"可在上方选择导出片段")
                compare(item("clipStart").text,"设起点")
                compare(item("clipEnd").text,"设终点")
                verify(!findChild(panel,"videoRate"))
                const chatToggle=item("videoWithChat")
                verify(chatToggle.visible && !chatToggle.enabled && !chatToggle.checked)
                mouseClick(chatToggle)
                verify(!chatToggle.checked && !item("openVideoFolder").visible)
                mouseMove(button,button.width/2,button.height/2)
                const hint=item("exportHint")
                tryVerify(()=>hint.visible)
                compare(hint.text,button.hint)
                verify(hint.mapToItem(item("clipStart"),0,hint.height).y<=0)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/replay-export-hint.png")
                for(const rate of [0.5,1,1.5,2,4]) {
                    mouseClick(item("replayRate-"+rate))
                    mouseClick(button)
                    compare(recorder.range,[1,41,rate])
                }
                s.seekReplay(10)
                mouseClick(item("clipStart"))
                s.seekReplay(28)
                mouseClick(item("clipEnd"))
                s.swapReplayView()
                s.seekReplay(14)
                compare(button.text,"导出为视频")
                compare(item("clipStart").step,10)
                compare(item("clipEnd").step,28)
                compare(item("clipStart").text,"起点 10")
                compare(item("clipEnd").text,"终点 28")
                mouseClick(button)
                compare(recorder.range,[10,28,4])
                compare(s.replayPosition,14)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/replay-clip.png")
                mouseClick(item("replayRate-2"))
                mouseClick(button)
                compare(recorder.range,[10,28,2])
                panel.exporter=Object.assign({},recorder,{folder:"file:///example/"})
                waitForRendering(panel)
                verify(item("exportVideo").width>=item("exportVideo").implicitWidth)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/replay-folder.png")
                verify(item("openVideoFolder").visible)
                mouseClick(item("replayPlay"),15,15,Qt.RightButton)
                verify(panel.clipped)
                mouseClick(item("clipStart"),20,20,Qt.RightButton)
                verify(!panel.clipped)
                compare(item("clipStart").text,"设起点")
                compare(item("clipEnd").text,"设终点")
                compare(s.replayPosition,14)
                mouseClick(item("clipEnd"))
                verify(panel.clipped)
                mouseClick(item("clipEnd"),20,20,Qt.RightButton)
                verify(!panel.clipped)
                mouseClick(button)
                compare(panel.exporter.range,[1,41,2])
                mouseClick(item("clipEnd"))
                s.seekReplay(16)
                mouseClick(item("clipStart"))
                compare(panel.endStep,41)
                panel.exporter=Object.assign({},recorder,{busy:true,progress:99,savedPath:""})
                verify(!item("videoSaved").visible)
                panel.exporter=Object.assign({},recorder,{error:"导出失败",savedPath:""})
                verify(!item("videoSaved").visible && button.visible)
                panel.exporter=Object.assign({},recorder,{busy:true,savedPath:""})
                s.leave()
                compare(panel.firstStep,1)
                tryCompare(panel,"visible",false)
                panel.exporter=Object.assign({},recorder,{folder:"file:///example/",savedPath:"C:/example/previous.mp4"})
                verify(testDriver.startFastReplayFixture(false,40))
                tryCompare(panel,"visible",true)
                verify(!item("videoSaved").visible && button.visible && item("openVideoFolder").visible)
            } finally {panel.exporter=null;s.leave()}
        }
        function test_zzzReplayChatIgnoresUnrelatedChanges() {
            const session=client.session, panel=item("chatPanel"), list=item("chatMessages")
            const previous=session.replaySpeed
            let refreshes=0
            function refresh() { ++refreshes }
            try {
                verify(testDriver.startChatReplayFixture())
                session.seekReplay(3)
                tryCompare(list,"count",2)
                waitForRendering(list)
                const first=list.itemAtIndex(0)
                verify(!!first)
                panel.entriesChanged.connect(refresh)
                for(const rate of [0.5,1,2,4,1])session.replaySpeed=rate
                waitForRendering(list)
                compare(refreshes,0,"回放速度变化不应重发聊天列表")
                compare(list.itemAtIndex(0),first)
                session.seekReplay(1)
                tryVerify(()=>list.count<2)
                session.seekReplay(3)
                tryCompare(list,"count",2)
            } finally {
                panel.entriesChanged.disconnect(refresh)
                session.replaySpeed=previous
                session.leave()
            }
        }
        function test_zzzReplayChatKeepsControlsFixed(){
            const s=client.session, panel=item("replayPanel"), history=item("duelHistory")
            const names=["replayPanel","replaySlider","replayPlay","replaySpeed","clipStart","clipEnd",
                         "exportVideo","videoWithChat","replayTakeover","replaySwap","replayExit"]
            const geometry=()=>names.map(name=>boundsOf(item(name),ui.contentItem))
            try {
                for(const size of test_layout_data()) {
                    ui.width=size.w; ui.height=size.h
                    verify(testDriver.startChatReplayFixture())
                    s.seekReplay(3)
                    tryCompare(item("replayChat"),"visible",true)
                    waitForRendering(panel)
                    const withChat=geometry(), logHeight=history.height, chatHeight=item("replayChat").height
                    verify(item("videoWithChat").enabled)
                    s.leave()
                    verify(testDriver.startFastReplayFixture(false,3))
                    s.seekReplay(3)
                    tryCompare(item("replayChat"),"visible",false)
                    waitForRendering(panel)
                    verify(item("videoWithChat").visible && !item("videoWithChat").enabled)
                    compare(geometry(),withChat,size.tag+" 有无聊天时控件位置和尺寸一致")
                    verify(history.height>=logHeight+chatHeight-1,size.tag+" 记录占满空出的聊天区")
                    s.leave()
                }
            } finally {s.leave()}
        }
        function test_zzzReplayPanelLayout(){
            const session=client.session, panel=item("replayPanel"), history=item("duelHistory")
            const controls=["replaySlider","replayPrevious","replayPlay","replayNext","replayPreviousTurn",
                            "replayNextTurn","replaySpeed","replaySwap","replayExit"]
            const positions=()=>controls.map(name=>boundsOf(item(name),panel))
            try {
                verify(testDriver.startFastReplayFixture(false,40))
                session.playReplay(false)
                tryCompare(panel,"visible",true)
                verify(!item("surrenderButton").visible && item("fieldStatusPanel").surrenderHeight===0)
                const swap=item("replaySwap")
                compare(swap.text,"视角")
                compare(swap.symbol,"swap")
                compare(swap.Accessible.name,"切换视角")
                compare(swap.ToolTip.text,"切换视角")
                compare(item("replayExit").text,"退出")
                compare(item("replayTakeover").text,"接管")
                verify(!item("chatPanel").visible && !item("chatInput").visible)
                for(const size of test_layout_data()) {
                    ui.width=size.w; ui.height=size.h
                    waitForRendering(panel)
                    fuzzyCompare(panel.mapToItem(history,0,0).y,history.height+10,1)
                    fuzzyCompare(panel.mapToItem(history,0,0).x,0,1)
                    fuzzyCompare(panel.width,history.width,1)
                    compare(panel.width,item("cardInformationPanel").width,"录像左右边栏等宽")
                    fuzzyCompare(panel.y+panel.height,panel.parent.height,1)
                    const before=positions()
                    const row=["replayPreviousTurn","replayPrevious","replayPlay","replayNext","replayNextTurn"]
                    const [px,py,pw,ph]=before[2]
                    fuzzyCompare(px+pw/2,panel.width/2,1)
                    verify(pw>=46 && ph>=46,size.tag+" 播放键点击范围覆盖整个圆形")
                    const start=boundsOf(item("clipStart"),panel),end=boundsOf(item("clipEnd"),panel)
                    fuzzyCompare(start[1],end[1],1)
                    fuzzyCompare(start[0]+end[0]+end[2],panel.width,1)
                    verify(start[0]+start[2]+16<=end[0],size.tag+" 两端点之间留出剪刀图标")
                    verify(start[1]>=before[6][1]+before[6][3] && start[1]+start[3]<=boundsOf(item("exportVideo"),panel)[1])
                    for(const name of ["replayTakeover","replayExit"]) {
                        const action=item(name)
                        fuzzyCompare(action.width,swap.width,1)
                        fuzzyCompare(action.y,swap.y,1)
                    }
                    let edge=0
                    for(const name of row) {
                        const [x,y,w,h]=boundsOf(item(name),panel)
                        verify(x>=edge-1 && x+w<=panel.width,size.tag+" "+name)
                        fuzzyCompare(y+h/2,before[2][1]+before[2][3]/2,1)
                        edge=x+w
                    }
                    for(const [x,y,w,h] of before)
                        verify(x>=0 && y>=0 && w>0 && h>0 && x+w<=panel.width && y+h<=panel.height,size.tag)
                    for(const [i,j] of [[0,2],[2,6],[6,7]])
                        verify(before[i][1]+before[i][3]<=before[j][1],"回放操作分行且不重叠")
                    for(const rate of [0.5,1,1.5,2,4]) {
                        mouseClick(item("replayRate-"+rate))
                        compare(session.replaySpeed,rate)
                    }
                    const hand=item("ownHandRow")
                    for (const n of [5,12,20,40]) {
                        session.seekReplay(n+1)
                        compare(hand.cards.length,n)
                        const first=hand.pointFor(0,hand,n).corners[0]
                        const last=hand.pointFor(n-1,panel,n).corners[1]
                        verify(first.x>=0 && last.x<=0,size.tag+" "+n+" 张手牌避开记录和回放控制")
                        fuzzyCompare(first.x,hand.width-hand.pointFor(n-1,hand,n).corners[1].x,1)
                        if (n===5) verify(hand.stepFor(n)>=hand.heightFor(n)*177/254)
                    }
                    session.seekReplay(10)
                    mouseClick(item("replayPlay"))
                    verify(session.replayPlaying)
                    waitForRendering(panel)
                    compare(positions(),before)
                    if(captureDirectory) grabImage(ui.contentItem).save(captureDirectory+"/replay-panel-"+size.tag+".png")
                    session.playReplay(false)
                }
            } finally { session.leave() }
            tryCompare(panel,"visible",false)
            tryCompare(item("chatPanel"),"visible",true)
        }
        function test_zzzReplayTurnButtons(){
            const session=client.session
            try {
                verify(testDriver.startFastReplayFixture(false,3,true))
                session.playReplay(false)
                const prev=item("replayPreviousTurn"),next=item("replayNextTurn")
                compare(prev.text,"上一回合");compare(next.text,"下一回合")
                compare(prev.symbol,"turn-prev");compare(next.symbol,"turn-next")
                compare(item("replayPrevious").symbol,"previous")
                compare(item("replayNext").symbol,"next")
                waitForRendering(ui.contentItem)
                verify(!prev.enabled && next.enabled)
                for(const button of [prev,next]) {
                    const caption=findChild(button,"turnCaption")
                    verify(caption.visible && !caption.truncated && caption.implicitWidth<=button.width)
                }
                mouseClick(next)
                compare(session.info.turn,1);compare(session.replayPosition,2)
                verify(!prev.enabled && next.enabled && !session.replayPlaying)
                mouseClick(next)
                compare(session.info.turn,2);compare(session.replayPosition,4)
                verify(prev.enabled && next.enabled)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/replay-turns.png")
                mouseClick(next)
                compare(session.info.turn,3);verify(!next.enabled)
                mouseClick(prev)
                compare(session.info.turn,2);verify(!session.replayPlaying)
                mouseClick(item("replayPlay"))
                mouseClick(prev)
                compare(session.info.turn,1);verify(session.replayPlaying)
                tryVerify(()=>session.replayPosition>2)
            } finally {session.leave()}
        }
        function test_zzzReplaySwap(){
            const session=client.session
            try {
                verify(testDriver.startFastReplayFixture(false,40))
                compare(item("replaySpeed").currentText,"4×")
                const banner=item("duelBanner")
                compare(banner.duration,125)
                compare(banner.enterTime,25)
                tryVerify(()=>session.replayPosition>1)
                const swap=item("replaySwap"),before=session.replayPosition
                mouseClick(swap)
                compare(session.info.ownName,"second")
                verify(session.replayPlaying,"切换视角后继续播放")
                tryVerify(()=>session.replayPosition>before)
                mouseClick(item("replayPlay"))
                mouseClick(swap)
                compare(session.info.ownName,"first")
                verify(!session.replayPlaying)
                const speed=item("replaySpeed")
                speed.decrementCurrentIndex()
                compare(session.replaySpeed,2)
                session.replaySpeed=0.5
                compare(speed.currentText,"0.5×")
            } finally {session.leave()}
        }
        function test_zzzReplayJournalSharesCards(){
            const session=client.session,dialog=item("duelLogDialog")
            const check=(list,side)=>{
                tryCompare(list,"count",5)
                const codes=[46986414,53129443,53129443,14558127]
                for(let i=0;i<codes.length;++i) {
                    tryVerify(()=>!!list.itemAtIndex(i+1))
                    const row=list.itemAtIndex(i+1)
                    compare(row.event.side,side)
                    verify(findChild(row,"historyCard-"+codes[i]).visible)
                }
            }
            try {
                ui.width=1920;ui.height=1080
                verify(testDriver.startReplayJournalFixture())
                session.seekReplay(session.replayLength)
                const list=item("historyEntries")
                check(list,1)
                // 窗口刚从 1100 调到 1920，等右栏按新宽度排好再悬停。
                waitForRendering(ui.contentItem)
                const target=findChild(list.itemAtIndex(3),"historyCard-53129443")
                mouseMove(target,8,8)
                tryCompare(target,"hovered",true)
                tryVerify(()=>client.detail.code===53129443)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/replay-journal.png")
                dialog.open()
                tryCompare(dialog,"opened",true)
                const full=findChild(dialog.contentItem,"duelLogList")
                check(full,1)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/replay-journal-full.png")
                dialog.close()
                tryCompare(dialog,"visible",false)
                session.swapReplayView()
                check(list,0)
            } finally {dialog.close();session.leave()}
        }
        function test_zzzReplayHistoryAfterSeek(){
            const session=client.session
            const dialog=item("duelLogDialog")
            try {
                verify(testDriver.startFastReplayFixture(false,50,true))
                session.seekReplay(session.replayLength)
                compare(session.replayTurnStarts.length,50)
                dialog.open()
                tryCompare(dialog,"opened",true)
                const picker=findChild(dialog.contentItem,"logTurnPicker")
                const view=findChild(dialog.contentItem,"duelLogList")
                tryCompare(picker,"count",50)
                tryCompare(picker,"page",4)
                mouseClick(findChild(picker,"previousTurnPage"))
                compare(picker.page,3)
                mouseClick(findChild(picker,"nextTurnPage"))
                compare(picker.page,4)
                picker.activated(0)
                tryVerify(()=>view.atYBeginning)
                picker.activated(49)
                tryVerify(()=>view.atYEnd)
                session.seekReplayTurn(3)
                tryCompare(picker,"count",3)
                tryCompare(picker,"page",0)
                verify(!findChild(picker,"nextTurnPage").visible)
                const turnOne=findChild(picker,"logTurn-1")
                waitForRendering(picker)
                verify(turnOne && turnOne.visible && turnOne.width>0)
                mouseClick(turnOne)
                tryVerify(()=>view.atYBeginning)
                compare(picker.selected,0)
                verify(turnOne.checked && !findChild(picker,"logTurn-3").checked)
            } finally {dialog.close();tryCompare(dialog,"visible",false);session.leave()}
        }
        function test_zzzReplayTurnTrack(){
            const s=client.session, slider=item("replaySlider"), track=item("replayTrack")
            try {
                verify(testDriver.startFastReplayFixture(false,0))
                s.playReplay(false)
                waitForRendering(slider)
                compare(s.replayLength,1)
                compare(track.edges.length,2)
                compare(track.cursor,0)
                compare(slider.offset(1),0)
                verify(testDriver.startFastReplayFixture(false,50,true))
                s.seekReplay(51)
                waitForRendering(slider)
                compare(s.replayTurnCount,50)
                verify(track.edges.length>2 && track.edges.length<52)
                for(let i=1;i<track.edges.length;++i)
                    verify(track.edges[i]-track.edges[i-1]>=7)
                fuzzyCompare(track.cursor,track.width/2,0.5)
                s.seekReplayTurn(26)
                compare(s.replayPosition,52)
                fuzzyCompare(track.cursor,slider.offset(52),0.5)
                s.seekReplay(s.replayLength)
                fuzzyCompare(track.cursor,track.width,0.5)
            } finally {s.leave()}
        }
        function test_zzzReplayScrub(){
            ui.requestActivate()
            const session=client.session
            let resets=0
            const observe=()=>++resets
            try {
                verify(testDriver.startFastReplayFixture(false,40))
                const slider=item("replaySlider")
                waitForRendering(ui.contentItem)
                session.replayReset.connect(observe)
                const y=slider.height/2
                mousePress(slider,slider.width*0.1,y)
                for(let i=2;i<=18;++i)mouseMove(slider,slider.width*i/20,y,1)
                const held=resets,preview=slider.value
                mouseRelease(slider,slider.width/2,y)
                verify(preview>30)
                compare(held,0,"快速拖动中跳过中间场面重建")
                compare(resets,1)
                compare(session.replayPosition,21)
                verify(!session.replayPlaying)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/replay-slider.png")
                mouseClick(slider,slider.width*0.25,y)
                verify(session.replayPosition>1 && session.replayPosition<21)
                compare(resets,2)
                compare(session.replayPosition,Math.round(slider.value))
                const pos=session.replayPosition
                item("replayFieldKeys").forceActiveFocus()
                tryCompare(item("replayFieldKeys"),"activeFocus",true)
                keyClick(Qt.Key_Left)
                compare(session.replayPosition,pos-1)
                keyClick(Qt.Key_Right)
                tryCompare(session,"replayPosition",pos)
                keyClick(Qt.Key_Space)
                verify(session.replayPlaying)
                keyClick(Qt.Key_Space)
                verify(!session.replayPlaying)
                mouseClick(item("replayNext"))
                tryCompare(slider,"value",session.replayPosition)
                session.seekReplay(session.replayLength)
                const play=item("replayPlay")
                compare(play.text,"重新播放")
                if(captureDirectory){waitForRendering(ui.contentItem);grabImage(ui.contentItem).save(captureDirectory+"/replay-end.png")}
                mouseClick(play)
                verify(session.replayPlaying && session.replayPosition<session.replayLength)
                compare(play.text,"暂停")
            } finally {session.replayReset.disconnect(observe);session.leave()}
        }
        function test_zzzReplayQueuedStep() {
            const animation=item("duelAnimations"),session=client.session
            try {
                verify(testDriver.startFastReplayFixture(false,5))
                session.playReplay(false)
                session.replaySpeed=0.5
                tryCompare(animation,"transitionBusy",false)
                session.stepReplay()
                compare(session.replayPosition,2)
                verify(animation.transitionBusy)
                const next=item("replayNext")
                verify(next.enabled && next.visible)
                mouseClick(next)
                mouseClick(next) // 同一未落地动作只预订一次，不连跳。
                compare(session.replayPosition,2)
                tryCompare(session,"replayPosition",3,2500)
                tryCompare(animation,"transitionBusy",false)
                verify(!session.replayPlaying)
                compare(session.replayPosition,3)
                const id=client.scene.ownHand[0].instance
                const hand=findChild(ui.contentItem,"card-"+id)
                verify(!!hand && hand.asyncPreview)
                session.stepReplay()
                verify(animation.transitionBusy)
                mouseClick(next)
                session.seekReplay(1)
                wait(50)
                compare(session.replayPosition,1)
            } finally {session.leave()}
        }
        function test_zzzFastReplayWaitsForVisibleAnimation(){
            const animation=item("duelAnimations"),session=client.session
            let overlaps=0
            const observe=()=>{if(animation.presentationBusy)++overlaps}
            session.stateChanged.connect(observe)
            try {
                verify(testDriver.startFastReplayFixture())
                verify(session.replayPlaying,"录像载入后自动播放")
                tryCompare(session,"replayPlaying",false,5000)
                compare(session.replayPosition,4)
                compare(overlaps,0,"录像不能在上一段实际动画结束前替换场面")
            } finally {session.stateChanged.disconnect(observe);session.leave()}
        }
        function test_zzzReplayKeepsMutedTarget() {
            const animation=item("duelAnimations"),session=client.session
            let hints=0
            const observe=()=>{
                for(const hint of animation.fieldHints) {
                    const card=findChild(item("duelField"),"card-"+hint.instance)
                    verify(card && card.muted && card.showingTarget && card.visible)
                    compare(findChild(item("duelField"),"fieldAttack-"+hint.instance).text,"2100")
                    ++hints
                }
            }
            animation.fieldHintsChanged.connect(observe)
            try {
                verify(testDriver.startFastReplayFixture(true))
                tryCompare(session,"replayPlaying",false,5000)
                tryCompare(animation,"activeCount",0)
                compare(hints,2)
            } finally {animation.fieldHintsChanged.disconnect(observe);session.leave()}
        }
        function test_stationaryHintsKeepGraveSlots(data){
            const cards=[901,902,903].map(id=>({instance:id,code:89631139,known:true,location:16}))
            const panel=createTemporaryObject(zoneComponent,ui.contentItem,{cards:cards})
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            board.field.scene={opponentGrave:cards}
            const animation=createTemporaryObject(animationComponent,ui.contentItem,{locate:location=>({x:200,y:180,width:80,rotation:0})})
            panel.movingInstances=Qt.binding(()=>animation.movingInstances)
            panel.targetHints=Qt.binding(()=>animation.targetHints)
            board.field.movingInstances=Qt.binding(()=>animation.movingInstances)
            board.field.fieldHints=Qt.binding(()=>animation.fieldHints)
            const grid=findChild(panel,"zoneCardsView"),pile=findChild(board.field,"cardPile-1-16")
            tryCompare(grid,"count",3)
            tryVerify(()=>grid.itemAtIndex(2)!==null)
            const first=grid.itemAtIndex(0),last=grid.itemAtIndex(2),lastX=last.x,lastY=last.y
            animation.play({kind:data.kind,from:{player:1,location:16,sequence:data.index},to:{player:1,location:16,sequence:data.index},card:cards[data.index],fromCard:cards[data.index],duration:200})
            compare(animation.activeCount,1,"原地提示仍然播放")
            if(data.kind==="target") {
                const hint=findChild(board.field,"targetSlide-1-16")
                verify(hint.visible && hint.showingTarget && !hint.effectActive,"弹出卡的取对象提示独立于发动流光")
                compare(hint.cardData.instance,cards[data.index].instance)
                const top=findChild(pile,"card-903")
                verify(!top.showingTarget,"原堆顶不重复闪烁")
                compare(top.cardData.instance,903)
                verify(!findChild(animation,"card-"+cards[data.index].instance),"取对象不能复制或替换牌堆顶卡")
                compare(findChild(panel,"card-"+cards[data.index].instance).targetHint,animation.flights[0])
            }
            compare(panel.restingCards.length,3,"取对象提示不能把墓地卡片当作移动中的卡移出列表")
            waitForRendering(panel)
            compare(grid.count,3);compare(grid.itemAtIndex(0),first);compare(grid.itemAtIndex(2),last)
            compare(last.x,lastX);compare(last.y,lastY);compare(pile.count,3);compare(pile.topCard.instance,903)
            tryCompare(animation,"activeCount",0)
            compare(grid.count,3);compare(pile.count,3)
        }
        function test_relationOutlineStaysAboveFaceWhenContracted() {
            const card=createTemporaryObject(relationTileComponent,ui.contentItem)
            const mark=findChild(card,"cardRelationOutline")
            try {
                client.hoveredInstance=900
                mark.scale=0.90
                tryVerify(()=>mark.item && mark.item.available)
                waitForRendering(card)
                const frame=grabImage(ui.contentItem),scale=ui.screen.devicePixelRatio
                // 收紧后左上角横线位于卡面内部，避免卡面把关联框遮住。
                let lit=0,magenta=0
                for(let y=Math.round(9*scale);y<16*scale;++y)
                    for(let x=Math.round(18*scale);x<32*scale;++x) {
                        const r=frame.red(x,y),g=frame.green(x,y),b=frame.blue(x,y)
                        if(r>200 && g>120) ++lit
                        if(r>200 && b>145 && b-g>55) ++magenta
                    }
                verify(lit>20*scale*scale,"收放过程中角光仍应在卡面之上")
                verify(magenta>12*scale*scale,"白色细线两侧应有亮洋红描边")
            } finally {client.hoveredInstance=0}
        }
        function test_relationKeepsCardEdge() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const card=Object.assign({},client.cardInfo(89631139),{instance:990,known:true,location:4,
                type:1,defensePosition:true,targetSources:[991]})
            board.field.scene={ownMonsters:[card]}
            const tile=findChild(board.field,"card-990"),mark=findChild(tile,"cardRelationOutline")
            const inset=mark.item.inset
            compare(tile.rotation,-90)
            for (const state of ["effectActive","chosen","activatable"]) {
                tile[state]=true
                compare(mark.item.inset,inset,state+" 不能让取对象框突然内收")
                tile[state]=false
                compare(mark.item.inset,inset)
            }
            board.field.scene={ownMonsters:[Object.assign({},card,{status:1})]}
            verify(tile.muted && mark.visible)
            compare(mark.item.inset,inset)
        }
        function test_pileTargetTravel_data() {
            return [{tag:"top",player:0,location:16,index:1},{tag:"below",player:1,location:16,index:0},
                    {tag:"banished",player:0,location:32,index:0},{tag:"single",player:1,location:32,index:0,single:true}]
        }
        function test_pileTargetTravel(data) {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const cards=[{instance:901,known:true,code:89631139},{instance:902,known:true,code:14558127}]
            if(data.single)cards.pop()
            const key=(data.player?"opponent":"own")+(data.location===16?"Grave":"Banished")
            const pos={player:data.player,location:data.location,sequence:data.index}
            board.field.scene=({[key]:cards})
            const pile=findChild(board.field,"cardPile-"+data.player+"-"+data.location)
            const slide=findChild(board.field,"targetSlide-"+data.player+"-"+data.location)
            const top=findChild(pile,"card-"+cards[cards.length-1].instance)
            const onTop=data.index===cards.length-1
            const hint={motion:"target",instance:cards[data.index].instance,departed:true,sourceLocation:pos,pulse:1}
            const rest=pile.x+pile.topLift.x
            const path=[]
            for(let i=0;i<=12;i++){
                board.field.fieldHints=[Object.assign({},hint,{progress:i/12})]
                verify(slide.visible)
                path.push((slide.x-rest)*(data.player?-1:1)/slide.width)
            }
            fuzzyCompare(path[0],0,0.001)
            verify(path[6]>0.75)
            for(let i=1;i<=6;i++){
                verify(path[i]>=path[i-1] && path[i]-path[i-1]<0.28,"相邻帧位移过大 "+path)
                fuzzyCompare(path[i],path[12-i],0.001)
            }
            compare(top.visible,!onTop,"同一张顶牌不能同时出现在原地和外侧")
            if(!onTop)verify(slide.z<pile.z,"堆内目标从顶牌下方滑出")
            if(onTop && cards.length>1)verify(findChild(pile,"card-901").visible)
            compare(pile.count,cards.length)
            board.field.fieldHints=[]
            verify(!slide.visible && top.visible)
            compare(pile.topCard.instance,cards[cards.length-1].instance)
        }
        function test_targetFlashByLocation_data() {
            return [{tag:"monster",location:4,duration:500},{tag:"setSpell",location:8,duration:500},
                    {tag:"grave",location:16,duration:200},{tag:"banished",location:32,duration:200},
                    {tag:"hand",location:2,duration:150}]
        }
        function test_targetFlashByLocation(data) {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const animation=createTemporaryObject(animationComponent,board,{locate:()=>Geometry.rectangle(200,80,90,130,0)})
            board.field.fieldHints=Qt.binding(()=>animation.fieldHints)
            const card={instance:990,code:89631139,known:true,location:data.location,targetSources:[991]}
            const pos={player:0,location:data.location,sequence:0,position:1}
            const onField=data.location===4 || data.location===8
            if(data.location===8)card.faceDown=true
            const slide=data.location===16 || data.location===32
            board.field.scene=data.location===4?{ownMonsters:[card]}:data.location===8?{ownSpells:[card]}
                :data.location===32?{ownBanished:[card]}:{ownGrave:[card]}
            const hand=createTemporaryObject(handComponent,board,{cards:[card]})
            hand.targetHints=Qt.binding(()=>animation.targetHints)
            animation.play({kind:"target",from:pos,to:pos,card:card,fromCard:card,duration:data.duration})
            const hint=animation.flights[0]
            const resting=findChild(data.location===2?hand:board.field,"card-990")
            const tile=slide?findChild(board.field,"targetSlide-0-"+data.location):resting
            const mark=findChild(tile,"cardRelationOutline")
            tryVerify(()=>hint.departed && mark.item)
            const cycles=onField?3:1
            const inset=mark.item.inset
            const focus=findChild(tile,"targetFocus")
            compare(focus.active,onField)
            const corners=onField?[0,1,2,3].map(i=>findChild(focus,"targetCorner-"+i)):[]
            let initial
            for(let step=0;step<=cycles*2;step++) {
                hint.progress=step/(cycles*2)
                fuzzyCompare(mark.opacity,!onField && step%2?0.15:1,0.001)
                compare(mark.scale,1)
                compare(mark.item.inset,inset)
                compare(tile.opacity,1)
                compare(tile.contentItem.opacity,1)
                compare(tile.background.opacity,1)
                if(onField) {
                    if(step===0)initial=corners.map(c=>Qt.point(c.x,c.y))
                    for(let i=0;i<4;i++) {
                        const c=corners[i]
                        if(step===3) {
                            verify(i%2?c.x<initial[i].x:c.x>initial[i].x)
                            verify(i>=2?c.y<initial[i].y:c.y>initial[i].y)
                        }
                        if(step<=3)compare(c.opacity,1)
                        if(step===6)compare(c.opacity,0)
                    }
                }
            }
            animation.clear()
            verify(!focus.active)
            if(slide)verify(!tile.visible)
            compare(resting.contentItem.opacity,1)
            const settled=findChild(resting,"cardRelationOutline")
            verify(settled.visible)
            compare(settled.opacity,1)
        }
        function test_delayedTargetsFlashInOrder() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const animation=createTemporaryObject(animationComponent,board,{locate:()=>Geometry.rectangle(200,80,90,130,0)})
            board.field.fieldHints=Qt.binding(()=>animation.fieldHints)
            const cards=[990,991].map(id=>({instance:id,known:true,code:89631139,location:4,targetSources:[992]}))
            board.field.scene={ownMonsters:cards}
            cards.forEach((card,i)=>{
                const pos={player:0,location:4,sequence:i,position:1}
                animation.play({kind:"target",from:pos,to:pos,card,fromCard:card,duration:200,delay:i*200})
            })
            const first=findChild(findChild(board.field,"card-990"),"cardRelationOutline")
            const second=findChild(findChild(board.field,"card-991"),"cardRelationOutline")
            compare(second.opacity,0)
            verify(first.opacity>0)
            tryVerify(()=>second.opacity>0)
            tryCompare(first,"opacity",1)
            tryCompare(animation,"activeCount",0)
            compare(second.opacity,1)
        }
        function test_stationaryFieldHint_data() {
            return [{tag:"target",kind:"target",opponent:false},{tag:"highlight",kind:"highlight",opponent:true}]
        }
        function test_stationaryFieldHint(data) {
            const scale=ui.screen.devicePixelRatio
            ui.width=Math.ceil(1100*scale);ui.height=Math.ceil(760*scale)
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const field=board.field
            field.width=1000;field.height=650;field.tiltDegrees=0
            const animation=createTemporaryObject(animationComponent,board,{z:5})
            animation.locate=l=>field.pointFor(l,animation)
            field.movingInstances=Qt.binding(()=>animation.movingInstances)
            field.fieldHints=Qt.binding(()=>animation.fieldHints)
            const card=Object.assign({},client.cardInfo(89631139),{instance:990,location:4,known:true,status:1,type:1,attack:2100,defense:1600})
            field.scene=data.opponent?{opponentMonsters:[card]}:{ownMonsters:[card]}
            const tile=findChild(field,"card-990")
            tryVerify(()=>tile.artworkReady)
            const tone=findChild(tile,"negationFilter").item
            tryCompare(tone,"status",Image.Ready)
            waitForRendering(tile,100)
            const before=grabImage(ui.contentItem)
            const originalBounds=boundsOf(tile,ui.contentItem)
            const pos={location:4,player:data.opponent?1:0,sequence:0,position:1}
            animation.play({kind:data.kind,from:pos,to:pos,card:card,fromCard:card,duration:1000})
            tryVerify(()=>animation.flights[0].departed)
            const flash=findChild(tile,"cardFlash")
            if(data.kind==="target")tryVerify(()=>!!findChild(tile,"targetCorner-3"))
            else tryVerify(()=>flash.item?.opacity>0 && !!findChild(flash.item,"cardFlashOuterRim"))
            waitForRendering(animation,100)
            compare(boundsOf(tile,ui.contentItem),originalBounds)
            verify(!animation.movingInstances.includes(card.instance))
            compare(findChild(tile,"negationFilter").item,tone)
            const during=grabImage(ui.contentItem)
            for (const id of ["fieldAttack-990","fieldDefense-990","card-990"]) {
                const part=findChild(field,id),p=part.mapToItem(ui.contentItem,part.width/2,part.height/2)
                const cx=Math.round(p.x*scale),cy=Math.round(p.y*scale)
                verify(cx>=9 && cy>=5 && cx+9<=before.width && cy+5<=before.height)
                let changed=false
                for(let y=cy-5;y<cy+5;y++) for(let x=cx-9;x<cx+9;x++)
                    if(before.pixel(x,y)!==during.pixel(x,y))changed=true
                verify(!changed,id+" 取对象和效果提示期间卡面与攻守保持不变")
            }
            // 原地提示只亮双描边，环绕流光留给连锁来源卡。
            compare(tile.showingTarget,data.kind==="target")
            compare(flash.active,data.kind==="highlight")
            verify(!tile.effectActive)
            animation.clear()
            verify(!tile.showingTarget && !flash.active && !tile.effectActive)
            compare(boundsOf(tile,ui.contentItem),originalBounds)
        }
        function test_fieldRefreshKeepsArtwork() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const card=Object.assign({},client.cardInfo(89631139),{instance:990,location:4,known:true,status:1,type:1})
            board.field.scene={ownMonsters:[card]}
            const tile=findChild(board.field,"card-990")
            const tone=findChild(tile,"negationFilter").item
            tryCompare(tone,"status",Image.Ready)
            tryVerify(()=>tile.artworkReady)
            for (let i=1;i<=12;i++) {
                board.field.scene={ownMonsters:[Object.assign({},card,{attack:2000+i})]}
                compare(findChild(board.field,"card-990"),tile,"只刷新数值时应复用卡面")
                compare(findChild(tile,"negationFilter").item,tone,"刷新数值不重建无效卡面")
                compare(findChild(board.field,"fieldAttack-990").text,String(2000+i))
                verify(tile.artworkReady)
            }
        }
        function test_negatedMonsterAndAttackGlow() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const monster={instance:990,code:89631139,type:1,known:true,location:4,status:1,
                image:client.cardInfo(89631139).image}
            board.field.scene={ownMonsters:[monster]}
            const tile=findChild(board.field,"card-990")
            verify(tile.muted)
            tryVerify(()=>tile.artworkReady)
            const filter=findChild(tile,"negationFilter")
            verify(filter.item && filter.visible && !filter.enabled)
            tryCompare(filter.item,"status",Image.Ready)
            compare(filter.item.Accessible.name,"已无效")
            compare(findChild(tile,"negationIcon"),null)
            compare(findChild(tile,"negationLabel"),null)
            // 夹具原色为 #ad956c。银灰中心和红边应同时出现，边缘以卡宽归一化。
            function sample(xRatio) {
                const frame=grabImage(ui.contentItem),scale=ui.screen.devicePixelRatio
                const p=tile.mapToItem(ui.contentItem,tile.width*xRatio,tile.height/2)
                const x=Math.round(p.x*scale),y=Math.round(p.y*scale)
                return [frame.red(x,y),frame.green(x,y),frame.blue(x,y)]
            }
            tryVerify(()=>{
                const [r,g,b]=sample(0.5)
                return Math.abs(r-133)<=2 && Math.abs(g-139)<=2 && Math.abs(b-148)<=2
            },3000,"卡面中心应呈银灰色")
            for (const edge of [0.055,0.945]) {
                const [r,g,b]=sample(edge)
                verify(r>g+45 && r>b+30,"无效卡左右应有窄红边")
            }
            testSession.request={serial:980,message:10,options:[{instance:990,location:4,index:0,action:"攻击"}]}
            const hint=findChild(board.field,"attackAvailable-990")
            tryVerify(()=>hint.item && hint.item.progress>0)
            compare(hint.x,tile.x-4)
            compare(hint.width,tile.width+8)
            compare(hint.height,tile.height)
            testSession.request={}
            tryCompare(hint,"item",null)
            for(const change of [{status:0},{faceDown:true},{known:false},{status:0x4000000}]) {
                board.field.scene={ownMonsters:[Object.assign({},monster,change)]}
                const expected=change.status===0x4000000
                const current=findChild(board.field,"card-990")
                compare(current.muted,expected)
                compare(!!findChild(current,"negationFilter").item,expected)
                if(change.status===0) tryVerify(()=>{
                    const [r,g,b]=sample(0.5)
                    return Math.abs(r-173)<=1 && Math.abs(g-149)<=1 && Math.abs(b-108)<=1
                },3000,"无效解除后恢复原图")
            }
        }
        function test_negationFilterFollowsArtwork() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const card={instance:990,code:89631139,known:true,status:1,type:1,location:4,targetSources:[999],
                image:client.cardInfo(89631139).image}
            for (const opponent of [false,true]) for (const defensePosition of [false,true]) {
                const cards=[Object.assign({},card,{defensePosition})]
                board.field.scene=opponent ? {opponentMonsters:cards}:{ownMonsters:cards}
                const tile=findChild(board.field,"card-990"),filter=findChild(tile,"negationFilter")
                verify(filter.item && !filter.enabled && findChild(tile,"cardRelationOutline").visible)
                tryCompare(filter.item,"status",Image.Ready)
                compare(filter.width,tile.width-2)
                compare(filter.height,tile.height-2)
                compare(filter.mapToItem(tile,0,0),Qt.point(1,1))
                compare(filter.mapToItem(tile,filter.width,filter.height),Qt.point(tile.width-1,tile.height-1))
            }
        }
        function test_unchangedFieldRowsKeepTheirCards() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const monster={instance:992,code:89631139,location:4,type:1,known:true,attack:3000}
            board.field.scene={ownMonsters:[monster],opponentMonsters:[{empty:true}]}
            const own=findChild(board.field,"fieldSlot-0-4-0")
            const other=findChild(board.field,"fieldSlot-1-4-0")
            let updates=0
            own.modelDataChanged.connect(()=>++updates)
            other.modelDataChanged.connect(()=>++updates)
            board.field.scene={ownMonsters:[Object.assign({},monster)],opponentMonsters:[{empty:true}],ownDeck:[{}]}
            compare(updates,0)
            board.field.scene={ownMonsters:[Object.assign({},monster,{attack:2900})],opponentMonsters:[{empty:true}]}
            compare(own.modelData.attack,2900)
            compare(updates,1)
            board.field.scene={ownMonsters:[monster],opponentMonsters:[{empty:true,zoneDisabled:true}]}
            verify(other.modelData.zoneDisabled)
            compare(updates,3)
        }
        function test_fieldSpellSlotsSurviveSceneUpdates() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const slot=player=>findChild(board.field,"fieldSlot-"+player+"-8-5")
            const own=slot(0), other=slot(1)
            verify(!!own && !!other)
            const spell={instance:993,code:83764718,type:2,known:true,location:8}
            board.field.scene={ownSpecialSpells:[spell]}
            compare(slot(0),own)
            compare(slot(1),other)
            compare(own.slotCard.instance,993)
            board.field.scene={opponentSpecialSpells:[spell]}
            compare(slot(0),own)
            compare(slot(1),other)
            verify(own.slotCard.empty)
            compare(other.slotCard.instance,993)
        }
        function test_negatedSpellTrapAndFieldSpell() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const spell={instance:991,code:83764718,type:2,known:true,location:8,status:1,
                image:client.cardInfo(83764718).image}
            const trap=Object.assign({},spell,{instance:992,type:4,code:10045474,status:0x4000000})
            const fieldSpell=Object.assign({},spell,{instance:993,type:0x80002})
            board.field.scene={ownSpells:[spell],opponentSpells:[trap],ownSpecialSpells:[fieldSpell]}
            const tile=id=>findChild(board.field,"card-"+id)
            for(const id of [991,992,993]) {
                verify(tile(id).muted)
                tryCompare(findChild(tile(id),"negationFilter").item,"status",Image.Ready)
                tryVerify(()=>tile(id).artworkReady)
            }
            board.field.scene={ownSpells:[Object.assign({},spell,{status:0})],
                opponentSpells:[Object.assign({},trap,{faceDown:true})],
                ownSpecialSpells:[Object.assign({},fieldSpell,{known:false})]}
            for(const id of [991,992,993]) verify(!tile(id).muted)
            board.field.chainLinks=[{instance:991,negated:true},{instance:992,negated:true}]
            verify(tile(991).muted && !tile(992).muted)
            board.field.chainLinks=[{instance:991,negated:true,solved:true}]
            verify(!tile(991).muted)
        }
        function test_onlyCurrentChainSourceHasBlueRim() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const field=board.field
            const monster={instance:991,code:89631139,known:true,location:4}
            const spell={instance:993,code:83764718,known:true,location:8}
            field.scene={ownMonsters:[monster,Object.assign({},monster,{instance:992})],
                opponentSpells:[spell],ownSpecialSpells:[Object.assign({},spell,{instance:994})]}
            const tile=id=>findChild(field,"card-"+id)
            const current=id=>findChild(tile(id),"cardActivityLoader")
            const links=[991,993,994].map(id=>({instance:id,traceInstance:id}))
            field.chainLinks=links
            field.fieldHints=[{instance:994,motion:"highlight",progress:0.3}]
            const flash=findChild(tile(994),"cardFlash")
            tryVerify(()=>flash.item?.opacity===1)
            const outer=findChild(flash.item,"cardFlashOuterRim")
            verify(outer && outer.width>flash.item.width && outer.height>flash.item.height)
            compare(flash.item.color.a,0)
            compare(outer.color.a,0)
            compare(flash.item.border.color,Qt.color("#a7efff"))
            compare(outer.border.color,Qt.color(Theme.own))
            verify(!current(994).active)
            field.fieldHints=[{instance:994,motion:"highlight",progress:0.9}]
            verify(flash.item.opacity>0 && flash.item.opacity<0.2)
            for (const id of [991,992,993]) {
                verify(!current(id).active)
                verify(!findChild(tile(id),"pendingEffectRim"),"等待处理的环不再绘制独立的淡蓝流光")
            }
            tile(991).activatable=true
            tryVerify(()=>current(991).item && !current(991).item.effectActive,1000,"可响应仍显示黄色波纹")
            if(captureDirectory) {
                wait(400)
                grabImage(board).save(captureDirectory+"/current-chain-rim.png")
            }
            field.fieldHints=[]
            verify(!flash.active)
            field.fieldHints=[{instance:991,motion:"highlight",progress:0.3}]
            field.chainLinks=[Object.assign({},links[0],{resolving:true}),
                Object.assign({},links[1],{solved:true}),Object.assign({},links[2],{negated:true})]
            tryVerify(()=>findChild(tile(991),"cardFlash").active && !current(993).active && !current(994).active)
            verify(!current(991).item?.effectActive)
            tile(991).activatable=false
            field.fieldHints=[]
            field.chainLinks=[]
            verify(!current(991).active)
        }
        function test_overlayButtonFollowsCardHover() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const host={code:84013237,instance:990,known:true,type:0x800021,attack:2500,defense:2000,
                overlayCount:2,overlayCards:[{code:10045474,instance:993},{code:46986414,instance:994}]}
            board.field.scene={ownMonsters:[{empty:true},{empty:true},host,{empty:true},{empty:true}]}
            const card=findChild(board.field,"card-990")
            const badge=findChild(board.field,"viewMaterials-990")
            const stats=findChild(board.field,"fieldStats-990")
            waitForRendering(badge)
            mouseMove(board,50,80)
            // tryCompare 对浮点数允许微小误差，宽度断言需要等动画精确到达端点。
            tryVerify(()=>badge.expansion===0)
            const right=()=>badge.mapToItem(stats.parent,badge.width,0).x
            const edge=right(), compact=badge.width
            verify(compact<stats.width/2)
            verify(badge.mapToItem(stats.parent,0,badge.height).y<stats.y)
            mouseMove(card,card.width/2,card.height/3)
            tryVerify(()=>badge.expansion===1)
            verify(!badge.containsMouse && badge.width>=stats.width*stats.scale)
            fuzzyCompare(right(),edge,0.01)
            mouseClick(card,card.width/2,card.height/3)
            verify(!board.control.pileView.opened)
            mouseMove(badge,6,badge.height/2)
            tryCompare(badge,"highlight",1)
            compare(badge.expansion,1)
            mouseClick(badge,6,badge.height/2)
            tryCompare(board.control.pileView,"opened",true)
            compare(board.control.pileView.entries.length,2)
            mouseMove(board,50,80)
            tryVerify(()=>badge.expansion===0)
            compare(badge.width,compact)
            fuzzyCompare(right(),edge,0.01)
        }
        function test_viewOverlayFromCount() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const scene=Object.assign({},client.scene)
            scene.ownMonsters=[{code:89631139,instance:990,known:true,overlayCount:1,
                overlayCards:[{code:10045474,instance:993,known:true,location:128}]},
                {empty:true},{empty:true},{empty:true},{empty:true}]
            board.field.scene=scene
            testSession.request={serial:9890,message:15,min:1,max:2,mode:"cards",options:[
                {index:0,instance:993,code:10045474,relativePlayer:0,location:128,label:"候选一"},
                {index:1,instance:701,code:46986414,relativePlayer:0,location:16,label:"候选二"}]}
            tryCompare(board.control.gallery,"opened",true)
            mouseClick(findChild(board.control.gallery.contentItem,"galleryCard-1"))
            compare(board.control.selected,[1])
            const badge=findChild(board.field,"viewMaterials-990")
            verify(badge.visible)
            waitForRendering(badge)
            const answers=testSession.answerCount
            mouseClick(badge)
            const tray=board.control.pileView
            tryCompare(tray,"visible",true)
            compare(tray.entries.length,1)
            compare(tray.entries[0].card.code,10045474)
            const tile=findChild(tray,"overlayCard-993")
            waitForRendering(tile)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/overlay-view.png")
            mouseClick(tile)
            compare(testSession.answerCount,answers)
            verify(tray.opened)
            board.control.cancelOrFinish()
            verify(tray.opened)
            mouseClick(board,50,80)
            tryCompare(tray,"opened",false)
            verify(board.control.gallery.visible)
            compare(board.control.selected,[1])
            mouseClick(badge)
            tryCompare(tray,"opened",true)
            board.field.scene=Object.assign({},scene,{ownMonsters:[]})
            tryCompare(tray,"opened",false)
            const hidden={instance:991,faceDown:true,known:false,overlayCount:1,
                overlayCards:[{code:10045474,instance:994,known:true,location:128}]}
            board.field.scene=Object.assign({},scene,{ownMonsters:[],opponentMonsters:[hidden,{empty:true},{empty:true},{empty:true},{empty:true}]})
            const other=findChild(board.field,"viewMaterials-991")
            waitForRendering(other)
            mouseClick(other)
            tryCompare(tray,"opened",true)
            compare(tray.player,1)
            compare(tray.entries[0].card.instance,994)
            mouseClick(other)
            tryCompare(tray,"opened",false)
            compare(testSession.answerCount,answers)
        }
        function test_playerEffectHover() {
            const hud=item("fieldStatusPanel"), frame=item("playerPortrait-1"), tip=item("playerHints-1")
            const rows=[
                {source:"盈彩月夜之朔 斯奎兹",duration:"至本局结束",text:"除抽卡外，不能从卡组加手"},
                {source:"盈彩月夜之朔 斯奎兹",duration:"至下回合结束",text:"从额外卡组只能特召 7 阶超量"},
                {source:"调和之天救龙",duration:"至对方下个回合结束",text:"从额外卡组特召的非同调怪兽\n不能在场上发动效果"}]
            const info={started:true,turn:4,turnPlayer:1,firstPlayer:0,match:true,gameNumber:2,
                        ownWins:1,opponentWins:0,ownLP:7500,opponentLP:6200,ownName:"星海旅人",opponentName:"观星者",
                        timeLimit:300,timePlayer:1,ownTime:137,opponentTime:204,opponentEffects:rows}
            const state=createTemporaryObject(temporaryBinding,ui.contentItem,{target:hud,property:"info",value:info})
            const live=createTemporaryObject(temporaryBinding,ui.contentItem,{target:hud,property:"live",value:true})
            try {
                for(const size of test_layout_data()) {
                    ui.width=size.w; ui.height=size.h
                    waitForRendering(hud)
                    mouseMove(frame,frame.width/2,frame.height/2)
                    tryCompare(tip,"visible",true)
                    tryVerify(()=>!!findChild(tip,"effectBody-2"))
                    waitForRendering(tip)
                    compare(tip.text,rows.map(row=>row.text).join("\n"))
                    for(let i=0;i<rows.length;i++) {
                        const source=findChild(tip,"effectSource-"+i),duration=findChild(tip,"effectDuration-"+i)
                        const body=findChild(tip,"effectBody-"+i)
                        compare(source.text,rows[i].source)
                        compare(duration.text,rows[i].duration)
                        compare(body.text,rows[i].text)
                        verify(source.x+source.width<duration.x)
                        verify(body.mapToItem(source,0,0).y>=source.height)
                    }
                    verify(!tip.overflow)
                    verify(tip.mapToItem(hud,0,0).y>=hud.height)
                    verify(tip.mapToItem(ui.contentItem,tip.width,tip.height).x<=ui.width)
                    if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/player-effects-"+size.tag+".png")
                    const expanded=rows.concat([
                        {source:"烙印融合",duration:"至本回合结束",text:"从额外卡组只能特召融合怪兽",inferred:true},
                        {source:"相剑师-莫邪",duration:"衍生物在场期间",text:"从额外卡组只能特召同调怪兽",inferred:true}])
                    state.value=Object.assign({},info,{opponentEffects:expanded})
                    tryVerify(()=>findChild(tip,"effectBody-4")?.text==="从额外卡组只能特召同调怪兽")
                    waitForRendering(tip)
                    const carrier=findChild(tip,"effectSource-4"),expiry=findChild(tip,"effectDuration-4")
                    compare(carrier.text,"相剑师-莫邪 · 推断")
                    verify(carrier.x+carrier.width<expiry.x)
                    compare(findChild(tip,"effectBody-4").lineCount,1)
                    verify(tip.mapToItem(ui.contentItem,tip.width,tip.height).y<=ui.height)
                    if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/auto-effects-"+size.tag+".png")
                    // 同一组公开信息。旧版只显示已有提示，扩展后还包含宣言、次数和复合限制。
                    const dynamic=[rows[0],
                        {source:"禁发令",duration:"至本局结束",text:"不能发动原本卡名为「青眼白龙」的卡的效果"},
                        {source:"源数直系",duration:"至本回合结束",text:"召唤、特殊召唤合计还可进行 1 次"},
                        {source:"卫星闪灵启辉器",duration:"至本回合结束",text:"只能特召2星、2阶或连接2的怪兽"}]
                    for(const n of [1,4]) {
                        state.value=Object.assign({},info,{opponentEffects:dynamic.slice(0,n)})
                        tryVerify(()=>!findChild(tip,"effectBody-"+n) && !!findChild(tip,"effectBody-"+(n-1)))
                        waitForRendering(tip)
                        verify(!tip.overflow)
                        for(let j=0;j<n;++j) {
                            const name=findChild(tip,"effectSource-"+j),duration=findChild(tip,"effectDuration-"+j)
                            verify(name.x+name.width<duration.x)
                            compare(findChild(tip,"effectBody-"+j).text,dynamic[j].text)
                        }
                        if(n===4)compare(findChild(tip,"effectBody-3").lineCount,1)
                        if(captureDirectory) {
                            let saved=false
                            const path=captureDirectory+"/tip-"+n+"-"+size.tag+".png"
                            verify(tip.grabToImage(result=>{saved=result.saveToFile(path)},
                                                   Qt.size(Math.ceil(tip.width*tip.unit),Math.ceil(tip.height*tip.unit))))
                            tryVerify(()=>saved)
                            if(size.tag==="minimum")grabImage(ui.contentItem).save(captureDirectory+"/restrictions-"+n+"-"+size.tag+".png")
                        }
                    }
                    const observed=[rows[0],
                        {source:"命运之抽卡",duration:"至本回合结束",text:"不能盖放魔法、陷阱卡",inferred:true},
                        {source:"命运之抽卡",duration:"至本回合结束",text:"本回合还可发动 1 次卡的效果",inferred:true},
                        {source:"恩底弥翁的盗贼",duration:"至本回合结束",text:"不能发动本效果盖放的卡及同名卡的效果",inferred:true}]
                    state.value=Object.assign({},info,{opponentEffects:observed})
                    tryVerify(()=>findChild(tip,"effectBody-3")?.text===observed[3].text)
                    waitForRendering(tip)
                    verify(!tip.overflow)
                    for(let i=1;i<observed.length;++i) {
                        const source=findChild(tip,"effectSource-"+i),duration=findChild(tip,"effectDuration-"+i)
                        compare(source.text,observed[i].source+" · 推断")
                        verify(source.x+source.width<duration.x)
                        compare(duration.text,observed[i].duration)
                    }
                    if(captureDirectory) {
                        let saved=false
                        const path=captureDirectory+"/observed-"+size.tag+".png"
                        verify(tip.grabToImage(result=>{saved=result.saveToFile(path)},
                                               Qt.size(Math.ceil(tip.width*tip.unit),Math.ceil(tip.height*tip.unit))))
                        tryVerify(()=>saved)
                        if(size.tag==="minimum")grabImage(ui.contentItem).save(captureDirectory+"/observed-scene.png")
                    }
                    const common={source:"增殖的G",duration:"至本回合结束",text:"对方每次特殊召唤，自己抽 1 张卡"}
                    const extendedEffects=[common,
                        {source:"三眼怪",duration:"至本回合结束",text:"不能发动「灰流丽」的效果",inferred:true},
                        {source:"教导的惩罚",duration:"至对方下个回合结束",text:"不能从额外卡组特召",inferred:true},
                        {source:"神碑的锋芒",duration:"至下次战斗阶段",text:"跳过下次战斗阶段",inferred:true}]
                    for(const [tag,current] of [["before",[common]],["after",extendedEffects]]) {
                        state.value=Object.assign({},info,{opponentEffects:current})
                        tryVerify(()=>findChild(tip,"effectBody-"+(current.length-1))?.text===current[current.length-1].text)
                        waitForRendering(tip)
                        verify(!tip.overflow)
                        for(let i=0;i<current.length;i++) {
                            const source=findChild(tip,"effectSource-"+i),duration=findChild(tip,"effectDuration-"+i)
                            compare(duration.text,current[i].duration)
                            verify(source.x+source.width<duration.x)
                        }
                        if(captureDirectory) {
                            let saved=false
                            const path=captureDirectory+"/extended-"+tag+"-"+size.tag+".png"
                            verify(tip.grabToImage(result=>{saved=result.saveToFile(path)},
                                                   Qt.size(Math.ceil(tip.width*tip.unit),Math.ceil(tip.height*tip.unit))))
                            tryVerify(()=>saved)
                        }
                    }
                    const limit={source:"交错之魂",duration:"至下回合结束",inferred:true}
                    const targets=[
                        {source:"双头百搭",duration:"至本回合结束",text:"只能特召龙族怪兽",inferred:true},
                        {source:"V-LAN多头蛇",duration:"至本回合结束",text:"不能特召连接 2 的怪兽",inferred:true}]
                    for(const [tag,text] of [["before","除幻神兽族怪兽的效果外，每回合最多发动 1 次效果"],
                                             ["remaining","除幻神兽族怪兽效果外，本回合还可发动 1 次效果"],
                                             ["after","本回合只能发动幻神兽族怪兽效果"]]) {
                        const current=[Object.assign({},limit,{text:text})]
                        if(tag!=="before")current.push(...targets)
                        state.value=Object.assign({},info,{opponentEffects:current})
                        tryVerify(()=>findChild(tip,"effectBody-0")?.text===text)
                        waitForRendering(tip)
                        verify(!tip.overflow)
                        for(let i=0;i<current.length;i++) {
                            const source=findChild(tip,"effectSource-"+i),duration=findChild(tip,"effectDuration-"+i)
                            const body=findChild(tip,"effectBody-"+i)
                            compare(source.text,current[i].source+" · 推断")
                            compare(duration.text,current[i].duration)
                            verify(source.x+source.width<duration.x)
                            compare(body.text,current[i].text)
                            verify(body.mapToItem(source,0,0).y>=source.height)
                        }
                        if(captureDirectory) {
                            let saved=false
                            const path=captureDirectory+"/"+tag+"-"+size.tag+".png"
                            verify(tip.grabToImage(result=>{saved=result.saveToFile(path)},
                                      Qt.size(Math.ceil(tip.width*tip.unit),Math.ceil(tip.height*tip.unit))))
                            tryVerify(()=>saved)
                            if(size.tag==="minimum")grabImage(ui.contentItem).save(captureDirectory+"/"+tag+"-scene.png")
                        }
                    }
                    state.value=info
                    tryVerify(()=>!findChild(tip,"effectBody-4"))
                    mouseMove(item("playerPortrait-0"))
                    tryCompare(tip,"visible",false)
                    verify(!item("playerHints-0").visible)
                }
                mouseMove(frame)
                tryCompare(tip,"visible",true)
                state.value=Object.assign({},info,{opponentEffects:[Object.assign({},rows[1],{duration:"至本回合结束"})]})
                tryVerify(()=>findChild(tip,"effectDuration-0")?.text==="至本回合结束")
                state.value=Object.assign({},info,{opponentEffects:Array(32).fill(rows[0])})
                tryCompare(tip,"overflow",true)
                const first=findChild(tip,"effectBody-0")
                const before=first.mapToItem(tip,0,0).y
                mouseWheel(frame,10,10,0,-120)
                tryVerify(()=>first.mapToItem(tip,0,0).y<before)
                state.value=Object.assign({},info,{opponentEffects:rows.slice(0,1)})
                tryCompare(tip,"overflow",false)
                tryVerify(()=>findChild(tip,"effectSource-0").mapToItem(tip,0,0).y>=0)
                state.value={}
                tryCompare(tip,"visible",false)
            } finally { state.when=false;live.when=false }
        }
        function test_openingCountsAndHints() {
            const hud=createTemporaryObject(playerHudComponent,ui.contentItem,{live:true,info:{
                ownName:"我方",opponentName:"对方",opponentHints:"持续效果",
                openingDeckCounts:[{main:42,extra:14,side:15},{main:60,extra:15,side:8}]}})
            const own=findChild(hud,"openingDeckCounts-0")
            const other=findChild(hud,"openingDeckCounts-1")
            verify(own.visible && other.visible)
            if(captureDirectory){ waitForRendering(hud);grabImage(hud).save(captureDirectory+"/opening-counts.png") }
            compare(own.children[0].text,"主卡 42")
            verify(other.children[1].text.includes("副卡 8"))
            verify(findChild(hud,"playerHints-1").text.includes("持续效果"))
            hud.info={started:true,ownLP:8000,opponentLP:8000}
            verify(!own.visible && !other.visible)
            verify(!findChild(hud,"playerHints-1").text.includes("持续效果"))
        }
        function test_disabledZoneAndHoverRelations() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const scene=Object.assign({},client.scene)
            scene.ownMonsters=[{code:89631139,instance:990,known:true,zoneDisabled:true,targetSources:[991],overlayCount:1,
                overlayCards:[{code:10045474,instance:993,known:true,location:128}]},
                {code:46986414,instance:991,known:true}, {empty:true},{empty:true},{empty:true}]
            board.field.scene=scene
            verify(findChild(board.field,"disabledZone-0-4-0").visible)
            verify(findChild(board.field,"card-993").visible)
            const tile=findChild(board.field,"card-990")
            verify(findChild(tile,"cardRelationOutline").visible)
            client.hoveredInstance=991
            verify(!tile.relationFocused)
            client.hoveredInstance=990
            verify(tile.relationFocused)
            client.hoveredInstance=0
            verify(findChild(tile,"cardRelationOutline").visible && !tile.relationFocused)
        }
        function test_projectedCardsAreNotSquashed() {
            for(const id of [33, 42]) {
                const card = item("card-" + id)
                const a = card.mapToItem(ui.contentItem, 0, 0), b = card.mapToItem(ui.contentItem, card.width, 0)
                const c = card.mapToItem(ui.contentItem, 0, card.height)
                const ratio = Math.hypot(b.x-a.x,b.y-a.y) / Math.hypot(c.x-a.x,c.y-a.y)
                // 30° 下卡面保持近似 0.8 的投影宽高比，并随场上深度变化。
                verify(ratio > 0.68 && ratio < 0.95, "30° 下的卡面比例应符合透视：" + ratio)
            }
        }
        function test_handRimFollowsState() {
            const hand=createTemporaryObject(handComponent,ui.contentItem,{x:12,y:30,z:300,width:300,height:146,
                cards:[Object.assign({},client.cardInfo(89631139),{instance:901})]})
            const card=findChild(hand,"card-901")
            const rim=findChild(card,"cardRimLoader"), activity=findChild(card,"cardActivityLoader")
            mouseMove(card,card.width/2,card.height/2)
            tryVerify(()=>card.hovered && rim.item && !rim.item.inset)
            card.selectable=true
            verify(card.operable && rim.item.inset && !activity.active,"悬停白光收进普通操作金边")
            card.activatable=true
            verify(!card.operable && rim.item.inset && activity.active,"可响应时仅显示一套黄色提示")
            const inside=rim.item.inset
            card.cardData=Object.assign({},card.cardData,{targetSources:[902]})
            verify(findChild(card,"cardRelationOutline").active && activity.active && card.hoverRim)
            compare(rim.item.inset,inside)
            card.cardData=Object.assign({},card.cardData,{targetSources:[]})
            compare(rim.item.inset,inside)
            mouseMove(hand,5,5)
            tryVerify(()=>!rim.active && activity.active)
            card.activatable=false
            verify(rim.active && !activity.active)
            card.selectable=false
            verify(!rim.active)
        }
        function test_handWaveOverNeighbor() {
            const hand=createTemporaryObject(handComponent,ui.contentItem,{x:12,y:30,z:300,width:300,height:146,
                cards:[901,902].map(instance=>Object.assign({},client.cardInfo(89631139),{instance}))})
            const left=findChild(hand,"card-901"), right=findChild(hand,"card-902")
            tryVerify(()=>left.artworkReady && right.artworkReady)
            const before=grabImage(ui.contentItem)
            right.activatable=true
            const wave=findChild(right,"cardActivityLoader").item
            findChild(wave,"waveTimeline").pause()
            wave.waveProgress=0.72
            waitForRendering(ui.contentItem)
            waitForRendering(wave.waveSurface)
            const after=grabImage(ui.contentItem)
            const scale=ui.screen.devicePixelRatio
            let covered=false
            for(const inset of [1,2,3,4,12]) {
                const p=left.mapToItem(ui.contentItem,left.width-inset,left.height/2)
                const x=Math.round(p.x*scale), y=Math.round(p.y*scale)
                if(inset===12)compare(after.pixel(x,y),before.pixel(x,y),"邻卡内部应保留原卡图")
                else if(!Qt.colorEqual(after.pixel(x,y),before.pixel(x,y)))covered=true
            }
            verify(covered,"右边手牌的黄光应覆盖左邻卡边缘")
            mouseMove(right,right.width/2,right.height/2)
            tryVerify(()=>right.hovered && right.waveSurface.y<right.y)
            fuzzyCompare(right.waveSurface.mapToItem(right,0,0).y,0,0.01)
            hand.width=160
            verify(hand.stepFor(2)<right.width && right.waveSurface.z>right.z && wave.visible,"手牌叠放时波纹仍在卡面上方")
            verify(!right.waveSurface.enabled,"波纹不能抢占邻卡点击")
        }
        function test_handChainHover_data() {
            return [{tag:"center",center:true},{tag:"upperEdge",center:false}]
        }
        function test_handChainHover(data) {
            const root=ui.contentItem, hand=item("ownHandRow"), markers=item("chainMarkers")
            const c=hand.cards[0], card=findChild(hand,"card-"+c.instance)
            const link={number:1,player:0,code:c.code,instance:c.instance,traceInstance:c.instance,
                traceZone:{player:0,location:2,sequence:0}}
            mouseMove(root,4,4)
            const binding=createTemporaryObject(temporaryBinding,root,{target:markers,property:"links",value:[link]})
            try {
                const ring=item("chainMarker-1")
                tryCompare(ring,"entrance",1)
                const top=()=>card.mapToItem(hand,0,0).y
                const rest=top(), raised=rest-card.hoverDistance
                // 上沿外的点先命中卡面，抬起时环号会经过同一位置。
                const p=ring.mapToItem(root,ring.width/2,data.center ? ring.height/2 : -3)
                mouseMove(root,p.x,p.y)
                tryVerify(()=>Math.abs(top()-raised)<0.1,600,"停在环号附近应能完整抬牌")
                wait(200)
                fuzzyCompare(top(),raised,0.1)
                verify(card.hoverRim)
                mouseMove(ring,ring.width/2,ring.height/2)
                tryCompare(markers,"hoveredNumber",1)
                compare(client.hoveredInstance,c.instance)
                fuzzyCompare(top(),raised,0.1)
                let clicked=0
                function activate(instance) { clicked=instance }
                hand.cardActivated.connect(activate)
                try { mouseClick(ring,ring.width/2,ring.height/2) }
                finally { hand.cardActivated.disconnect(activate) }
                compare(clicked,c.instance)
                mouseMove(card,card.width/2,card.height*0.85)
                tryCompare(markers,"hoveredNumber",0)
                verify(card.hoverRim)
                mouseMove(root,4,4)
                tryVerify(()=>Math.abs(top()-rest)<0.1)
                compare(markers.hoveredNumber,0)
                verify(!card.hoverRim && client.hoveredInstance!==c.instance)
            } finally { binding.when=false }
        }
        function test_handLiftKeepsLowerEdgeClickable() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const card=findChild(board,"card-11"), menu=board.control.menu
            testSession.request={serial:958,message:11,options:[{index:0,instance:11,action:"发动效果"}]}
            waitForRendering(board)
            const top=card.mapToItem(board,card.width/2,0)
            const bottom=top.y+card.height-2
            mouseMove(board,top.x,bottom)
            tryVerify(()=>card.hovered && top.y-card.mapToItem(board,card.width/2,0).y>=card.height*0.15)
            mouseMove(board,top.x+1,bottom)
            verify(card.hovered)
            mouseClick(board,top.x,bottom)
            tryCompare(menu,"opened",true)
            verify(menu.contentItem.mapToItem(card,0,menu.contentItem.height).y<=0)
            menu.close()
            mouseMove(board,top.x,bottom+8)
            tryVerify(()=>!card.hovered && Math.abs(card.mapToItem(board,0,0).y-top.y)<0.1)
        }
        function test_handReusesInstancesWhenCardsMove() {
            const hand=createTemporaryObject(handComponent,ui.contentItem)
            const card=i=>Object.assign({},client.cardInfo(89631139),{instance:i,known:true})
            hand.cards=[card(911),card(912)]
            const first=findChild(hand,"card-911"),second=findChild(hand,"card-912")
            verify(first && second)
            hand.cards=[card(913),card(912),card(911)]
            compare(findChild(hand,"card-911"),first)
            compare(findChild(hand,"card-912"),second)
            compare(first.index,2)
            hand.cards=[{instance:912,kind:"hidden",known:false}]
            compare(findChild(hand,"card-912"),second)
            compare(second.index,0)
            verify(second.concealed && !second.cardData.code)
        }
        function test_handOverlapKeepsCardSize() {
            const hand=createTemporaryObject(handComponent,ui.contentItem)
            const cards=[]
            for(let i=0;i<16;++i) cards.push({instance:900+i,kind:"hidden"})
            hand.cards=cards
            waitForRendering(ui.contentItem)
            compare(hand.heightFor(16),130)
            const first=findChild(hand,"card-900"), last=findChild(hand,"card-915")
            compare(first.height,last.height)
            verify(last.x+last.width<=hand.width+0.1)
            verify(hand.stepFor(16)<first.width)
        }
        function test_cardReadingAndTranslatedEffects() {
            const rule = "①：效果一。\n②：效果二。"
            const translated = "条件。\n①：最初。\n②：次。"
            const number = EffectText.segments(rule)[1]
            compare(EffectText.translatedSpan(number,rule,translated).text, "②：次。")
            compare(EffectText.translatedSpan(number,rule,"Unnumbered text."),null)
            const sc = "①：效果一。\n②：将“拉之翼神龙”加入手牌。"
            const part = EffectText.translatedSpan(number,rule,sc)
            compare(part.text,"②：将“拉之翼神龙”加入手牌。")
            verify(EffectText.layout(sc,part,[],16,[],{"拉之翼神龙":10000010}).html.includes("card:10000010"))
            const panel = translationPanel.createObject(ui.contentItem)
            try {
                panel.z=9999
                panel.card={name:"青眼の白龍",ruby:"ブルーアイズ・ホワイト・ドラゴン",text:translated,type:17,level:8,race:"龙",attack:3000,defense:2500}
                waitForRendering(panel)
                const reading=findChild(panel,"cardReading")
                const title=findChild(panel,"detailName")
                verify(reading.visible && !reading.truncated)
                verify(reading.mapToItem(panel,0,reading.height).y <= title.mapToItem(panel,0,0).y+1)
                if(captureDirectory)grabImage(panel).save(captureDirectory+"/card-jp.png")
                panel.card={name:"Blue-Eyes White Dragon",text:"Monster text."}
                verify(!reading.visible)
            } finally {panel.destroy()}
        }
        function test_effectTextAmbiguity() {
            const context = client.effectContext(46986414, 46986414*16)
            const text = "①：自己主要阶段才能发动。破坏。\n②：自己主要阶段才能发动。破坏。"
            compare(EffectText.locate(text, context, 46986414*16), null)
            compare(EffectText.locate(text, context, 0), null)
            compare(EffectText.locate(text, context, 46986415*16), null)
            compare(EffectText.locate(text, {}, 46986414*16), null)
        }
        function test_effectTextBranchesAndSharedDescriptions() {
            const script="local e=Effect.CreateEffect(c)\ne:SetType(EFFECT_TYPE_IGNITION)\n"
            const draw="e:SetCategory(CATEGORY_DRAW)\nc:RegisterEffect(e)\n"
            const destroy="e:SetCategory(CATEGORY_DESTROY)\nc:RegisterEffect(e)\n"
            const slot="e:SetDescription(aux.Stringid(id,0))\n"
            const context={code:1234,source:script+slot+draw}
            const text="前置说明\n①：这张卡得到以下效果。\n●自己主要阶段才能发动。破坏。\n●自己主要阶段才能发动。抽1张。"
            const match=EffectText.locate(text,context,1234*16)
            compare(text.slice(match.start,match.end),"●自己主要阶段才能发动。抽1张。")
            context.source+=script+slot+destroy
            compare(EffectText.locate(text,context,1234*16),null)
            context.source=script+draw
            compare(EffectText.locate(text,context,0),null)
            const conditions="①：满足以下条件时才能发动。抽1张。\n●有怪兽\n●有魔法"
            compare(EffectText.locate(conditions,context,0).text,conditions)
            const pendulum="←1 【灵摆】 1→\n①：自己主要阶段才能发动。抽1张。\n【怪兽效果】\n①：自己主要阶段才能发动。抽1张。"
            context.source=script+slot+"e:SetRange(LOCATION_MZONE)\n"+draw
            compare(EffectText.locate(pendulum,context,1234*16).start,pendulum.lastIndexOf("①"))
        }
        function test_setCardAndReadOnlyDetails() {
            compare(item("card-53").contentItem.opacity,1)
            compare(item("card-53").backOpacity,1)
            const detail=item("cardEffectText")
            mouseClick(item("card-53"))
            mouseClick(detail,20,20)
            verify(detail.readOnly)
            verify(!detail.activeFocusOnPress)
            verify(!detail.cursorVisible)
            compare(item("spectateCheckBox").checked,false)
        }
        function test_landingCornersMatchActualCard() {
            const field = item("duelField"), card = item("card-42")
            const pose = field.pointFor({player: 0, location: 4, sequence: 1, position: 1}, ui.contentItem)
            verify(pose.corners && pose.corners.length === 4, "落场动画需要真实卡面的四个透视角点")
            const coordinates = [[0,0],[card.width,0],[card.width,card.height],[0,card.height]]
            for(let i=0;i<4;++i) {
                const actual = card.mapToItem(ui.contentItem, coordinates[i][0], coordinates[i][1])
                verify(Math.hypot(actual.x-pose.corners[i].x,actual.y-pose.corners[i].y) < 0.5)
            }
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            let scene=Object.assign({},client.scene)
            scene.ownMonsters=scene.ownMonsters.map(c => Object.assign({},c,{defensePosition:true}))
            board.field.scene=scene
            waitForRendering(board)
            const defense=findChild(board.field,"card-42")
            const defensePose=board.field.pointFor({player:0,location:4,sequence:1,position:4},board)
            for(let i=0;i<4;++i) {
                const xy=[[0,0],[defense.width,0],[defense.width,defense.height],[0,defense.height]][i]
                const actual=defense.mapToItem(board,xy[0],xy[1])
                verify(Math.hypot(actual.x-defensePose.corners[i].x,actual.y-defensePose.corners[i].y)<0.5,"守备表示也必须对齐落场终点")
            }
            const pile=findChild(board.field,"pile-0-16"), top=findChild(pile,"card-109")
            const pilePose=board.field.pointFor({player:0,location:16,sequence:2,position:1},board)
            const topLeft=top.mapToItem(board,0,0)
            verify(Math.hypot(topLeft.x-pilePose.corners[0].x,topLeft.y-pilePose.corners[0].y)<0.5,"卡堆厚度必须计入动画终点")
        }
        function test_animationUsesPerspectiveAtEnd() {
            const animation = createTemporaryObject(animationComponent, ui.contentItem)
            const field = item("duelField")
            const target = field.pointFor({player: 0, location: 4, sequence: 1, position: 1}, animation)
            const source = Geometry.rectangle(50,500,70,70*254/177,0)
            animation.locate = location => location.location===2 ? source : target
            animation.play({kind: "move", from: {location: 2}, to: {location: 4},
                fromCard: {code:89631139,known:true},card:{code:89631139,known:true,instance:901}})
            const flight = animation.flights[0]
            findChild(flight,"cardFlightTravel").stop()
            flight.progress = 1
            waitForRendering(animation)
            for(let i=0;i<4;++i) {
                const xy=[[0,0],[177,0],[177,254],[0,254]][i]
                const actual=flight.mapToItem(animation,xy[0],xy[1])
                verify(Math.hypot(actual.x-target.corners[i].x,actual.y-target.corners[i].y)<0.5,"动画最后一帧需与场地透视重合")
            }
            const rotated=Geometry.interpolate(Geometry.rectangle(0,0,70,100,0),Geometry.rectangle(100,200,70,100,180),0.5)
            verify(Math.hypot(rotated.corners[1].x-rotated.corners[0].x,rotated.corners[1].y-rotated.corners[0].y)>60,"180° 转向不能收缩成一点")
            animation.clear()
        }
        function test_pileThicknessTracksCount() {
            const pile = createTemporaryObject(pileComponent,ui.contentItem,{count:0})
            compare(pile.stackDepth,0);compare(pile.layerCount,0)
            pile.count=1;compare(pile.stackDepth,0)
            pile.count=6;const six=pile.stackDepth;verify(six>0)
            pile.count=15;const fifteen=pile.stackDepth;compare(pile.layerCount,14)
            pile.count=40;verify(pile.stackDepth>six);compare(pile.layerCount,39)
            verify(Math.abs(pile.stackDepth/fifteen-40/15)<0.001,"40 张与 15 张使用相同单张厚度")
            verify(Math.abs(pile.stackDepth/pile.height-30/93)<0.0001,"40 张总厚 30 mm，卡套长 93 mm")
            pile.height=186
            compare(pile.stackDepth,60,"卡面与实体厚度必须同比缩放")
            pile.count=15;compare(pile.stackDepth,22.5)
            compare(Geometry.sleeveAspectRatio(),65/93)
            pile.count=0;compare(pile.stackDepth,0)
        }
        function test_cardBackDoesNotOpenEmptyTooltip() {
            const pile=createTemporaryObject(pileComponent,ui.contentItem,{x:400,y:200,count:40})
            const top=findChild(pile,"card-0")
            mouseMove(top,top.width/2,top.height/2)
            tryCompare(top,"hovered",true)
            wait(550)
            compare(top.ToolTip.text,"")
            verify(!top.hoverTip.visible,"卡组卡背没有提示内容时不能弹出空框")
            pile.back=false;pile.topCard={name:"测试公开卡",known:true,empty:false}
            tryCompare(top.hoverTip,"visible",true)
            compare(top.ToolTip.text,"测试公开卡")
            pile.topCard={name:"测试公开卡",known:true,empty:false,faceDown:true,location:8}
            compare(top.ToolTip.text,"测试公开卡","已知盖卡的悬停提示不追加盖放字样")
            pile.topCard={empty:true}
            tryCompare(top.hoverTip,"visible",false)
        }
        function test_measuredStackUsesFieldCamera() {
            const distance=90*Math.sqrt(8*8+7.8*7.8)
            for(const degrees of [20,30,40])for(const count of [15,40,60])
                for(const x of [116,884])for(const y of [104,232,360,488,616]) {
                    const angle=degrees*Math.PI/180,s=Math.sin(angle),c=Math.cos(angle)
                    const depth=count*(30/40)*113/93
                    const lift=Geometry.stackLift(depth,x,y,degrees,distance)
                    // 独立用相机坐标投影真实的三维顶面，再与二维牌堆结果比较。
                    const cameraDepth=distance+(360-y)*s-depth*c
                    const expectedX=(x-500)/cameraDepth
                    const expectedY=((y-360)*c-depth*s)/cameraDepth
                    const flatDepth=distance+(360-y-lift.y)*s
                    verify(Math.abs((x+lift.x-500)/flatDepth-expectedX)<0.0000001)
                    verify(Math.abs((y+lift.y-360)*c/flatDepth-expectedY)<0.0000001)
                }
        }
        function test_pilePerspectiveAndLanding() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const scene=Object.assign({},client.scene)
            for(const side of ["own","opponent"]) for(const zone of ["Deck","Extra","Grave","Banished"])
                scene[side+zone]=Array.from({length:40},(_,i)=>({instance:900+i,code:89631139,known:true}))
            board.field.scene=scene
            board.field.live=true;board.field.phase=4
            waitForRendering(board)
            for(const player of [0,1]) for(const location of [1,64,16,32]) {
                const pile=findChild(board.field,"cardPile-"+player+"-"+location)
                const top=findChild(pile,"card-"+([1,64].indexOf(location)>=0?0:939))
                verify(top!==null)
                const base=pile.mapToItem(board,pile.width/2,pile.height/2)
                const elevated=top.mapToItem(board,top.width/2,top.height/2)
                verify(elevated.y<base.y,"卡堆顶部必须高于底部")
                verify((elevated.x-base.x)*(pile.fieldCenterX-500)>0,"左右卡堆升高时应向各自外侧投影")
                const pose=board.field.pointFor({player:player,location:location,sequence:39,position:1},board)
                for(let i=0;i<4;++i) {
                    const xy=[[0,0],[top.width,0],[top.width,top.height],[0,top.height]][i]
                    const actual=top.mapToItem(board,xy[0],xy[1])
                    verify(Math.hypot(actual.x-pose.corners[i].x,actual.y-pose.corners[i].y)<0.5,
                        "卡堆全部四角须与动画落点吻合："+player+"/"+location+"/"+i+" delta="+(actual.x-pose.corners[i].x)+","+(actual.y-pose.corners[i].y))
                }
            }
            if(captureDirectory) grabImage(board.field).save(captureDirectory+"/pile-perspective.png")
        }
        function test_singleChoiceSubmitsImmediately_data() {
            return [{tag: "notice", message: 2, title: "确认信息"},
                    {tag: "effect-option", message: 14, title: "选择效果"},
                    {tag: "attribute", message: 141, mode: "mask", title: "宣言属性"},
                    {tag: "one-card", message: 15, mode: "cards", title: "选择一张卡"}]
        }
        function test_singleChoiceSubmitsImmediately(data) {
            const dialog = createTemporaryObject(responseComponent, ui.contentItem, {session: testSession})
            testSession.request = {serial: 101, message: data.message, title: data.title, min: 1, max: 1,
                mode: data.mode || "single", options: [{label: "选项一"}, {label: "选项二"}]}
            tryCompare(dialog, "opened", true)
            mouseClick(findChild(dialog.contentItem, data.mode === "mask" ? "maskChoice-1" : "responseOption-1"))
            compare(testSession.answeredSerial, 101)
            compare(testSession.answeredChoices, [1])
        }
        function test_imageChoices_data() {
            return [{tag:"lobby-rps",mode:"rps",message:0,count:3},
                    {tag:"duel-rps",mode:"rps",message:132,count:3},
                    {tag:"position",mode:"position",message:19,count:4}]
        }
        function test_imageChoices(data) {
            const rps=data.mode==="rps"
            bindDuelRequest()
            const dialog=item("responseDialog"),panel=item("openingDuel")
            const poses=findChild(item("responseDock"),"positionChoices")
            const choice=i=>rps ? findChild(panel,"openingChoice-"+i) : findChild(poses,"positionChoice-"+(1<<i))
            for(let selected=0;selected<data.count;++selected) {
                testSession.request={serial:120+selected,message:data.message,title:"选择",min:1,max:1,mode:data.mode,
                    options:Array.from({length:data.count},(_,i)=>({index:i,label:"选项"+i,code:89631139,position:1<<i}))}
                const surface=rps ? panel : poses
                tryVerify(()=>surface.visible && (rps ? panel.picking : poses.width>0))
                if(!rps)poses.forceLayout()
                verify(!dialog.visible)
                verifyFieldCenter(surface)
                const last=choice(data.count-1)
                verify(choice(0).x>=0 && last.x+last.width<=surface.width && last.y+last.height<=surface.height)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/dock-"+data.message+".png")
                let lastX=-1, rowY=-1
                for(let i=0;i<data.count;++i) {
                    const button=choice(i)
                    verify(button.visible && button.enabled)
                    verify(button.x>lastX);lastX=button.x
                    if(i)compare(button.y,rowY)
                    rowY=button.y
                    if(rps)tryCompare(findChild(button,"openingFace"),"status",Image.Ready)
                    if(data.mode==="position") {
                        const card=findChild(button,"positionArt-"+(1<<i))
                        compare(card.rotation,i>=2?-90:0)
                        compare(card.concealed,i===1||i===3)
                        tryCompare(card,"artworkReady",true)
                    }
                }
                mouseClick(choice(selected))
                compare(testSession.answeredSerial,120+selected)
                compare(testSession.answeredChoices,[selected])
                if(rps) {
                    compare(panel.submitted,selected+1)
                    verify(!panel.handlesRequest)
                    panel.reset()
                }
                tryCompare(surface,"visible",false)
                verify(!dialog.visible)
            }
        }
        function verifyCenterCue(cue) {
            verify(cue.visible && cue.enabled && cue.opacity===1)
            verifyFieldCenter(cue)
            const stage=item("duelStage")
            const p=cue.mapToItem(stage,0,0),end=cue.mapToItem(stage,cue.width,cue.height)
            verify(p.x>=0 && p.y>=0 && end.x<=stage.width && end.y<=stage.height)
        }
        function verifyFieldCenter(surface) {
            const center = item("duelPlane").mapToItem(ui.contentItem, 500, 360)
            const actual = surface.mapToItem(ui.contentItem, surface.width / 2, surface.height / 2)
            if (surface.objectName==="chainQuestion" && item("chainQuestionText").contextual)
                verify(!item("timingClock").visible,"中央已经显示时点，手牌旁不重复显示")
            verify(Math.abs(actual.x - center.x) < 1, "水平对齐中央格")
            verify(Math.abs(actual.y - center.y) < 1, "垂直对齐中央格")
        }
        function test_phaseRibbonYieldsAndFollowsReplaySpeed() {
            const surface=createTemporaryObject(animationComponent,ui.contentItem)
            const ribbon=findChild(surface,"duelBanner")
            function phase(p,previous,rate=1) {
                surface.play({kind:"banner",style:"phase",phase:p,previousPhase:previous,
                    text:"阶段",playbackRate:rate,duration:Math.round(400/rate)})
            }
            phase(1,0)
            compare(ribbon.duration,400)
            phase(4,2)
            compare(ribbon.duration,400)
            compare(ribbon.subtitle,"MAIN PHASE 1")
            phase(8,4,2)
            compare(ribbon.duration,200)
            compare(ribbon.text,"战斗阶段")
            tryCompare(ribbon,"opacity",1)
            verify(!surface.transitionBusy && !surface.presentationBusy && !ribbon.enabled)
            surface.centerOccupied=true
            compare(ribbon.opacity,0)
            surface.centerOccupied=false
            for(const [p,previous] of [[16,8],[32,16],[64,32],[16,64],[128,16]]) {
                phase(p,previous)
                compare(ribbon.subtitle,"")
                compare(ribbon.opacity,0)
            }
            phase(256,128)
            compare(ribbon.subtitle,"MAIN PHASE 2")
            phase(512,256,4)
            compare(ribbon.duration,100)
            tryVerify(()=>ribbon.opacity>0)
            tryCompare(ribbon,"opacity",0)
            phase(4,2)
            surface.clear()
            compare(ribbon.opacity,0)
        }
        function test_diceRoll_data() {
            return [{tag:"own",player:0,values:[3,6,1]},{tag:"opponent",player:1,values:[4]},
                    {tag:"five",player:1,values:[1,2,3,4,5]},
                    {tag:"ownMore",player:0,values:[2,4,5,5]},{tag:"opponentSix",player:1,values:[6]}]
        }
        function test_diceRoll(data) {
            const surface=item("duelAnimations")
            try {
                surface.play({kind:"dice",player:data.player,values:data.values,duration:1050})
                const roll=surface.flights.find(f=>f.motion==="dice")
                const timeline=findChild(roll,"diceTimeline")
                timeline.pause()
                compare(timeline.duration,1050)
                compare(roll.opponent,data.player===1)
                verifyFieldCenter(roll)
                verify(surface.transitionBusy && !item("duelBanner").visible)
                // 第一帧已可见时，预热的图集就绪；视频按导出帧同步选图。
                roll.progress=0.016
                waitForRendering(ui.contentItem)
                for(let i=0;i<data.values.length;++i) {
                    const faces=findChild(findChild(roll,"die-"+i),"dieFaces")
                    compare(faces.status,Image.Ready)
                    verify(faces.asynchronous)
                }
                for(const progress of [0.16,0.72]) {
                    roll.progress=progress
                    waitForRendering(ui.contentItem)
                    for(const [i,value] of data.values.entries()) {
                        const die=findChild(roll,"die-"+i)
                        compare(die.modelData,value)
                        const faces=findChild(die,"dieFaces")
                        compare(faces.status,Image.Ready)
                        verify(faces.source.toString().endsWith("/dice/"+(data.player?"red-":"blue-")+value+".webp"))
                        compare(faces.implicitWidth / faces.implicitHeight,6/5)
                        if(progress<0.5) verify(faces.frame>0 && faces.frame<29)
                        else {
                            compare(faces.frame,29)
                            fuzzyCompare(faces.x+faces.width,faces.parent.width,0.01)
                            fuzzyCompare(faces.y+faces.height,faces.parent.height,0.01)
                        }
                        if(progress<0.5) verify(die.spin>0 && die.lift>0)
                        else {
                            compare(die.spin,0)
                            compare(die.lift,0)
                            verify(die.x>=0 && die.x+die.width<=roll.width)
                        }
                    }
                    if(captureDirectory) {
                        wait(80)
                        grabImage(ui.contentItem).save(captureDirectory+"/dice-"+data.tag+"-"+progress+".png")
                    }
                }
                timeline.complete()
                tryVerify(()=>!surface.transitionBusy)
                surface.play({kind:"dice",player:data.player,values:data.values,duration:263,playbackRate:4})
                compare(findChild(surface.flights.find(f=>f.motion==="dice"),"diceTimeline").duration,263)
                surface.clear()
                verify(!surface.transitionBusy)
            } finally {surface.clear()}
        }
        function test_duelBannerContentFits() {
            const animation=item("duelAnimations"), ribbon=item("duelBanner")
            try {
                for(const [phase,text,tag] of [[1,"抽卡阶段","draw"],[2,"准备阶段","standby"],
                        [4,"主要阶段 1","main1"],[8,"战斗开始","battle"],[256,"主要阶段 2","main2"],
                        [512,"结束阶段","end"],[0,"投掷骰子：3 · 6 · 1","dice"]]) {
                    animation.play({kind:"banner",style:phase ? "phase" : "",phase,text,duration:667})
                    tryCompare(ribbon,"opacity",1)
                    verifyFieldCenter(ribbon)
                    const label=findChild(ribbon,phase ? "phaseTitle" : "duelBannerTitle")
                    verify(label.visible)
                    compare(label.lineCount,1)
                    verify(label.contentWidth<=label.width)
                    if(phase) verify(label.parent.width<ribbon.width && label.parent.height<=ribbon.height)
                    compare(animation.transitionBusy,!phase)
                    if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/notice-"+tag+".png")
                }
            } finally {
                animation.clear()
            }
        }
        function test_dockChoicesAndResultFit() {
            const dialog=item("responseDialog"),animation=item("duelAnimations")
            bindDuelRequest()
            try {
                for(const [message,mode,title,labels,prefix] of [
                    [14,"single","选择效果或选项",["加入手卡","特殊召唤"],"responseOption"],
                    [143,"single","选择一项",["从手卡选择一只怪兽送去墓地，然后从卡组将一张同名卡加入手卡。","从墓地特殊召唤"],"responseOption"],
                    [141,"mask","宣言属性",Array.from("地水炎风光暗神"),"maskChoice"],
                    [140,"mask","宣言种族",Array.from({length:26},(_,i)=>"种族"+i),"maskChoice"]
                ]) {
                    testSession.request={serial:8000+message,message,mode,title,min:1,max:1,
                        options:labels.map((label,i)=>({label,position:1<<i,code:89631139,attributeIndex:i}))}
                    compare(dialog.incomingRequest.serial,8000+message,title)
                    tryCompare(dialog,"opened",true)
                    verify(dialog.visible && !dialog.docked)
                    verifyFieldCenter(dialog.background)
                    const heading=dialog.inlineHeading ? findChild(dialog.contentItem,"centerChoiceTitle") : dialog.header
                    verify(heading.visible && heading.height>0,title)
                    if(dialog.inlineHeading)verify(!heading.truncated && heading.font.pixelSize>=20)
                    const action=findChild(dialog.contentItem,prefix+"-0")
                    const last=findChild(dialog.contentItem,prefix+"-"+(labels.length-1))
                    const end=last.mapToItem(dialog.contentItem,last.width,last.height)
                    verify(end.y<=dialog.contentItem.height+1 && end.x<=dialog.contentItem.width+1,title+" "+end)
                    verify(heading.mapToItem(action,0,heading.height).y<=1,title)
                    const p=action.mapToItem(dialog.contentItem,0,0)
                    verify(p.x>=-1 && p.y>=-1 && p.y+action.height<=dialog.contentItem.height+1,title)
                    if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/dock-"+message+".png")
                    mouseClick(action)
                    compare(testSession.answeredSerial,8000+message)
                    tryCompare(dialog,"visible",false)
                }
                const panel=item("openingDuel")
                testSession.request={serial:8132,message:132,mode:"rps",title:"选择猜拳",min:1,max:1,
                    options:["剪刀","石头","布"].map(label=>({label}))}
                tryVerify(()=>panel.visible && panel.picking)
                verifyFieldCenter(panel)
                verify(!dialog.visible)
                const first=findChild(panel,"openingChoice-0"),last=findChild(panel,"openingChoice-2")
                verify(first.x>=0 && last.x+last.width<=panel.width && last.y+last.height<=panel.height)
                const result=item("gestureResult")
                verify(result.visible && result.y+result.height<=first.y)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/dock-132.png")
                mouseClick(first)
                compare(testSession.answeredSerial,8132)
                animation.play({kind:"rps",own:1,opponent:3,duration:1500})
                tryCompare(result,"opacity",1)
                verify(result.visible && panel.won && !panel.ordering)
                verify(!item("chainQuestion").visible,"猜拳结果只作播报")
                verifyFieldCenter(result)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/dock-result.png")
            } finally {
                animation.clear()
                testSession.request=({})
            }
        }
        function test_selectionBannerKeepsChainStill_data() {
            return [{tag:"two",count:2,w:1100,h:760,text:"已选择：特殊召唤"},
                    {tag:"single",count:1,w:2560,h:1360,text:"已选择：1"},
                    {tag:"scroll",count:12,w:1100,h:760,text:"已选择：从卡组把一张同名卡加入手卡，然后洗切卡组"}]
        }
        function test_selectionBannerKeepsChainStill(data) {
            ui.width=data.w
            ui.height=data.h
            const strip=item("chainMarkers"),animation=item("duelAnimations"),banner=item("duelBanner")
            const dock=item("centerOverlay")
            const links=Array.from({length:data.count},(_,i)=>({number:i+1,instance:702+i,player:i%2,code:89631139,
                traceZone:{location:16,player:i%2,sequence:i}}))
            const fixture=createTemporaryObject(temporaryBinding,ui.contentItem,{target:strip,property:"links",value:links})
            try {
                tryCompare(strip,"visible",true)
                const cards=links.map(link=>item("chainMarker-"+link.number))
                tryVerify(()=>cards.every(card=>card.visible && card.scale===1))
                waitForRendering(dock)
                const positions=()=>cards.map(card=>card.mapToItem(dock,card.width/2,0).x)
                const before=positions()
                verify(before.every(x=>x>=0 && x<dock.width))
                animation.play({kind:"banner",text:data.text,duration:667})
                tryCompare(banner,"opacity",1)
                compare(positions(),before,"提示出现时连锁保持原位")
                verifyFieldCenter(banner)
                fuzzyCompare(banner.mapToItem(dock,banner.width/2,0).x,dock.width/2,1)
                compare(strip.opacity,1)
                verify(cards.every(card=>card.visible))
                verify(!item("duelBannerTitle").truncated)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/chain-choice-"+data.tag+".png")
                tryCompare(banner,"opacity",0)
                tryCompare(strip,"opacity",1)
                verify(strip.enabled)
                compare(positions(),before,"提示消失后连锁保持原位")
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/chain-return-"+data.tag+".png")
            } finally {
                animation.clear()
                fixture.destroy()
            }
        }
        function test_consecutiveBannersKeepMarkersVisible() {
            const strip=item("chainMarkers"),animation=item("duelAnimations"),banner=item("duelBanner")
            const fixture=createTemporaryObject(temporaryBinding,ui.contentItem,{
                target:strip,property:"links",value:[{number:1,instance:702,player:1,code:89631139,traceZone:{player:1,location:16,sequence:0}}]
            })
            let watching=false,flash=false
            const observe=()=>{if(watching && strip.opacity<1)flash=true}
            strip.opacityChanged.connect(observe)
            try {
                tryCompare(strip,"visible",true)
                animation.play({kind:"banner",text:"已选择：特殊召唤",duration:500})
                tryCompare(banner,"opacity",1)
                verify(item("chainMarker-1").visible && strip.opacity===1)
                watching=true
                // 录像须等前一条解除动画占用，下一条消息才能在后续事件循环送到。
                tryCompare(animation,"transitionBusy",false)
                wait(16)
                animation.play({kind:"banner",text:"已选择：加入手卡",duration:334,playbackRate:2})
                tryCompare(banner,"opacity",1)
                compare(banner.text,"已选择：加入手卡")
                compare(strip.opacity,1)
                animation.play({kind:"banner",text:"已选择：1",duration:334,playbackRate:2})
                tryCompare(banner,"opacity",1)
                verify(!flash,"连续提示不应让场上环号闪烁")
                watching=false
                tryCompare(strip,"opacity",1)
                tryCompare(banner,"opacity",0)
                verify(strip.enabled)
            } finally {
                strip.opacityChanged.disconnect(observe)
                animation.clear()
                fixture.destroy()
            }
        }
        function test_duelBannerFollowsDock() {
            const animation = item("duelAnimations"), banner = item("duelBanner")
            try {
                animation.play({kind:"banner",style:"phase",phase:1,previousPhase:0,turn:3,turnPlayer:1,
                                text:"抽卡阶段",playbackRate:0.25})
                tryCompare(banner, "opacity", 1)
                tryCompare(banner, "slide", 0)
                const line=findChild(banner,"phaseCaption")
                verify(line.visible && !findChild(banner,"phaseTurnLine"))
                compare(line.text,"DRAW PHASE")
                compare(banner.text,"抽卡阶段")
                verify(!animation.transitionBusy)
                for(const size of test_layout_data()) {
                    ui.width = size.w
                    ui.height = size.h
                    wait(100)
                    verifyFieldCenter(banner)
                    if(captureDirectory && size.tag === "standard")
                        grabImage(ui.contentItem).save(captureDirectory + "/field-turn.png")
                }
                animation.play({kind:"banner",style:"phase",phase:2,previousPhase:0,turn:4,turnPlayer:0,text:"准备阶段"})
                tryCompare(banner,"opacity",1)
                compare(line.text,"STANDBY PHASE")
                verify(line.visible)
                compare(banner.duration,400)
                const size=[banner.width,banner.height,findChild(banner,"phaseTitle").font.pixelSize]
                animation.play({kind:"banner",style:"phase",phase:4,previousPhase:2,turn:4,turnPlayer:0,text:"主要阶段 1"})
                tryCompare(banner,"opacity",1)
                verify(line.visible)
                compare(line.text,"MAIN PHASE 1")
                compare([banner.width,banner.height,findChild(banner,"phaseTitle").font.pixelSize],size)
                animation.dismissPhase()
                compare(banner.opacity,0)
            } finally {
                animation.clear()
            }
        }
        function test_largeCardCenteredOnField() {
            const animation=item("duelAnimations")
            for(const size of [[1100,760],[1440,940],[2560,1440]]) {
                ui.width=size[0];ui.height=size[1];wait(100)
                for(const style of ["activate","special"]) {
                    animation.play({kind:"showCard",style:style,card:{code:89631139,known:true},duration:1000})
                    const show=animation.flights[0]
                    verifyFieldCenter(show)
                    compare(show.scale,1);compare(show.opacity,1);compare(show.clip,false)
                    animation.clear()
                }
            }
        }
        function test_pileSurfacesSurviveSceneUpdates() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const cards=Array.from({length:35},(_,i)=>({instance:800+i,code:0,kind:"hidden",faceDown:true}))
            board.field.scene={ownDeck:cards,ownExtra:cards.slice(0,15)}
            waitForRendering(board)
            const deck=findChild(board.field,"cardPile-0-1"),extra=findChild(board.field,"cardPile-0-64")
            const edge=findChild(deck,"cardStackSides"),cover=findChild(deck,"card-0")
            for(let i=0;i<4;++i){
                // 选卡、效果处理等只改变其他区域，也会发布新的场面快照。
                board.field.scene={ownDeck:cards.map(c=>Object.assign({},c)),ownExtra:cards.slice(0,15),ownGrave:i%2?[cards[0]]:[]}
                waitForRendering(board)
                compare(findChild(board.field,"cardPile-0-1"),deck,"场面更新不能销毁重建主卡组")
                compare(findChild(board.field,"cardPile-0-64"),extra,"额外卡组也保留同一实体")
                compare(findChild(deck,"cardStackSides"),edge,"边缘画布不重新创建")
                compare(findChild(deck,"card-0"),cover,"顶牌保留已加载的图像")
            }
            board.field.scene={ownDeck:cards.slice(1),ownExtra:[]}
            waitForRendering(board)
            compare(findChild(board.field,"cardPile-0-1"),deck)
            compare(deck.count,34);compare(extra.count,0)
        }
        function test_shuffleKeepsWholePileThickness() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const cards=Array.from({length:35},(_,i)=>({instance:900+i,code:0,kind:"hidden",faceDown:true}))
            board.field.scene={ownDeck:cards}
            const animation=createTemporaryObject(animationComponent,ui.contentItem,
                {locate: location=>({x:200,y:180,width:80,rotation:0})})
            board.field.movingInstances=Qt.binding(()=>animation.movingInstances)
            board.field.pileShuffles=Qt.binding(()=>animation.pileShuffles)
            for(let i=0;i<cards.length;++i)animation.play({kind:"shuffle",duration:700,
                from:{player:0,location:1,sequence:i},to:{player:0,location:1,sequence:i},fromCard:cards[i],card:cards[i]})
            waitForRendering(board)
            const pile=findChild(board.field,"cardPile-0-1")
            compare(pile.count,35,"洗牌不能把所有卡当作飞离牌堆而移除厚度")
            verify(findChild(pile,"cardStackSides").visible)
            compare(animation.activeCount,1,"整叠洗牌共用一段动画")
            compare(animation.movingInstances.length,0)
            tryVerify(()=>Math.abs(findChild(board.field,"pile-0-1").shuffleOffset)>0.5)
            const badge=findChild(board.field,"pileCountBadge-0-1")
            tryCompare(badge,"opacity",0)
            compare(badge.text,"35")
            tryVerify(()=>pile.cut>0.75 && findChild(pile,"cutPacket").active)
            compare(pile.portion,18)
            if(captureDirectory)grabImage(board).save(captureDirectory+"/cut.png")
            animation.clear()
            compare(findChild(board.field,"pile-0-1").shuffleOffset,0)
            tryCompare(badge,"opacity",1)
        }
        function test_videoFrameRetiresLandedCards() {
            const animation=createTemporaryObject(animationComponent,ui.contentItem,
                {locate:location=>({x:200,y:180,width:80,rotation:0})})
            const initial=animation.children.length
            for(let i=0;i<5;++i)animation.play({kind:"move",duration:400,
                from:{player:1,location:1,sequence:0},to:{player:1,location:2,sequence:i},
                fromCard:{code:0,known:false},card:{instance:100+i,code:89631139,known:true,location:2}})
            compare(animation.activeCount,5)
            for(const flight of animation.flights.slice())findChild(flight,"cardFlightTravel").complete()
            compare(animation.activeCount,0)
            // 导出循环不返回 Qt 主事件循环，不能用 wait 或 tryCompare 代替视频帧。
            testDriver.processVideoFrame()
            compare(animation.children.length,initial,"已落地的飞牌副本仍会覆盖后续手牌")
        }
        function test_drawCounterRemainsVisibleAndCountsEachDeparture() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            board.field.scene={ownDeck:Array.from({length:35},(_,i)=>({instance:900+i,kind:"hidden",faceDown:true}))}
            const animation=createTemporaryObject(animationComponent,ui.contentItem,{locate:location=>({x:200,y:180,width:80,rotation:0})})
            board.field.pileMoves=Qt.binding(()=>animation.pileMoves)
            board.field.counterLayer=animation
            for(let i=0;i<5;++i)animation.play({kind:"move",duration:240,delay:100+i*83,
                from:{player:0,location:1,sequence:0},to:{player:0,location:2,sequence:i},
                fromCard:{code:0,known:false},card:{instance:100+i,code:89631139,known:true,location:2}})
            const badge=findChild(board.field,"pileCountBadge-0-1"),pile=findChild(board.field,"cardPile-0-1")
            compare(badge.text,"40");compare(pile.count,40);verify(badge.floating)
            verify(animation.flights.every(f=>!f.visible),"延迟中的飞行副本不能覆盖卡组数量")
            const floating=findChild(animation,"pileFloatingCount-0-1")
            compare(floating.opacity,1)
            let faded=false
            const values=[40]
            while(animation.activeCount){
                wait(10)
                const count=Number(badge.text)
                if(count!==values[values.length-1])values.push(count)
                verify(badge.visible);compare(pile.count,count)
                if(floating.opacity===0)faded=true
                if(faded && count>35)compare(floating.opacity,0,"连续抽牌时数字不能反复闪现")
            }
            compare(values,[40,39,38,37,36,35]);compare(badge.opacity,0)
            verify(faded);tryCompare(floating,"opacity",1)
            verify(floating.visible);compare(floating.text,"35");verify(floating.z>0)
            try {
                ui.appearance.showPileCounts=false
                verify(!badge.visible && !floating.visible && pile.visible)
                compare(pile.count,35)
            } finally { ui.appearance.showPileCounts=true }
            verify(badge.visible && floating.visible)
        }
        function test_pileBatchPublishesOncePerFrame_data() {
            return [{tag:"mill",to:16,hidden:false},{tag:"banish",to:32,hidden:true}]
        }
        function test_pileBatchPublishesOncePerFrame(data) {
            const view=createTemporaryObject(openingFixture,ui.contentItem)
            const field=view.field, layer=view.animation
            field.movingInstances=Qt.binding(()=>layer.movingInstances)
            field.pileMoves=Qt.binding(()=>layer.pileMoves)
            const cards=Array.from({length:20},(_,i)=>({instance:800+i,known:true,faceDown:data.hidden,
                code:89631139,location:data.to}))
            field.scene=data.hidden?{ownBanished:cards}:{ownGrave:cards}
            function start() {
                for(let i=0;i<cards.length;++i)layer.play({
                    kind:"move",moreMoves:i<19,duration:40,delay:i*4,
                    from:{player:0,location:1,sequence:19-i,count:20},to:{player:0,location:data.to,sequence:i},
                    fromCard:{code:0,known:false,faceDown:true},card:cards[i]})
                const clock=layer.flights[0].moveClock
                verify(clock && layer.flights.every(f=>f.moveClock===clock))
                clock.pause()
                return clock
            }
            const deck=findChild(field,"cardPile-0-1"),pile=findChild(field,"cardPile-0-"+data.to)
            const clock=start()
            const first=layer.flights[0]
            const preview=findChild(first,"flightPreview")
            verify(preview.asynchronous && first.presentedCard.asyncPreview)
            compare(!!preview.source.toString(),!data.hidden)
            let changes=0
            layer.flightsChanged.connect(()=>++changes)
            // 精确推进时间轴，模拟高速回放时一帧落十张。只检测工作量，不依赖 CI 的机器帧率。
            let projections=0,departures=0
            first.poseChanged.connect(()=>++projections)
            deck.countChanged.connect(()=>++departures)
            clock.elapsed=16
            compare(departures,1)
            compare(projections,1)
            compare(deck.count,15)
            compare(pile.count,0)
            compare(changes,0)
            clock.elapsed=76
            compare(changes,1)
            compare(deck.count,0)
            compare(pile.count,10)
            compare(pile.topCard.instance,809)
            compare(layer.activeCount,10)
            compare(layer.flights[0].instance,810)
            fuzzyCompare(layer.flights[0].progress,0.9,0.001)
            clock.complete()
            compare(changes,2)
            compare(pile.count,20)
            compare(pile.topCard.instance,819)
            compare(layer.activeCount,0)
            verify(!layer.transitionBusy)
            testDriver.processVideoFrame()
            const interrupted=start()
            layer.clear()
            verify(!interrupted.running)
            compare(layer.activeCount,0)
            compare(layer.movingInstances.length,0)
        }
        function test_batchMillCountsAndLanding() {
            const view=createTemporaryObject(openingFixture,ui.contentItem,{width:1000,height:340})
            const field=view.field, animation=view.animation
            field.width=1000;field.height=610;field.y=-270
            field.movingInstances=Qt.binding(()=>animation.movingInstances)
            field.pileMoves=Qt.binding(()=>animation.pileMoves)
            const grave=Array.from({length:20},(_,i)=>({instance:800+i,known:true,faceDown:false,code:89631139,location:16}))
            field.scene={ownGrave:grave,ownDeck:Array.from({length:20},(_,i)=>({instance:900+i,kind:"hidden",faceDown:true}))}
            compare(findChild(field,"cardPile-0-16").topCard.instance,819)
            let changes=0
            animation.flightsChanged.connect(()=>++changes)
            for(let i=0;i<20;++i)animation.play({kind:"move",moreMoves:i<19,duration:167,delay:Math.floor(300*i/19),
                from:{player:0,location:1,sequence:39-i,count:40},to:{player:0,location:16,sequence:i},
                fromCard:{code:0,known:false,faceDown:true},card:grave[i]})
            const deck=findChild(field,"cardPile-0-1"),pile=findChild(field,"cardPile-0-16")
            compare(animation.activeCount,20)
            compare(changes,1)
            compare(pile.count,0)
            verify(animation.flights[0].presentedCard)
            compare(animation.flights.filter(f=>f.presentedCard).length,1)
            const delayed=animation.flights[19]
            verify(delayed.waitingInPile && !delayed.visible)
            let appeared=false
            delayed.departedChanged.connect(()=>{appeared=!!delayed.presentedCard && delayed.visible})
            if(captureDirectory) {
                wait(120)
                grabImage(view).save(captureDirectory+"/batch-mill.png")
            }
            tryCompare(animation,"activeCount",0)
            verify(appeared,"最后一张牌应在离堆时显示卡面")
            compare(deck.count,20)
            compare(pile.count,20)
            compare(animation.movingInstances.length,0)
        }
        function test_pileCountsWaitForLanding() {
            const view=createTemporaryObject(openingFixture,ui.contentItem,{width:1000,height:340})
            const field=view.field, animation=view.animation
            field.width=1000;field.height=610;field.y=-270
            field.movingInstances=Qt.binding(()=>animation.movingInstances)
            field.pileMoves=Qt.binding(()=>animation.pileMoves)
            const card={instance:801,known:true,faceDown:false,code:89631139,location:64}
            field.scene={ownExtra:[{instance:800,faceDown:true},card],ownGrave:[{instance:802,faceDown:false}]}
            animation.play({kind:"move",duration:800,from:{player:0,location:16,sequence:1,count:2},
                to:{player:0,location:64,sequence:1},fromCard:Object.assign({},card,{location:16}),card:card})
            const flight=animation.flights[0]
            findChild(flight,"cardFlightTravel").pause()
            const source=findChild(field,"pileCountBadge-0-16"), target=findChild(field,"pileCountBadge-0-64")
            flight.progress=0
            tryCompare(source,"opacity",0)
            compare(source.text,"1");compare(target.text,"1");compare(target.opacity,1)
            compare(target.faceUpCount,0);verify(!target.stacked)
            flight.progress=0.5
            tryCompare(source,"opacity",1);compare(target.opacity,1)
            flight.progress=0.95
            tryCompare(target,"opacity",0)
            compare(target.text,"1","飞入的表侧卡尚未计入额外")
            animation.finish(flight)
            compare(target.text,"2 (1)");tryCompare(target,"opacity",1)
        }
        function test_pileCountsFollowStageColumn() {
            const stage=item("duelStage"),column=stage.parent,layer=item("pileCounterLayer")
            // 先改变纵横比再缩回，覆盖场地相机重新居中、牌堆宽高未变的情况。
            ui.width=1920;ui.height=800
            waitForRendering(ui.contentItem)
            ui.width=1100;ui.height=760
            waitForRendering(ui.contentItem)
            const initialX=column.x
            function checkCounts() {
                const shot=grabImage(ui.contentItem)
                if (captureDirectory) shot.save(captureDirectory+"/counts-column-"+column.x+".png")
                for (const key of ["0-1","1-1","0-64"]) {
                    const pile=item("cardPile-"+key)
                    const center=pile.mapToItem(ui.contentItem,pile.width/2+pile.topLift.x,pile.height/2+pile.topLift.y)
                    const count=item("pileFloatingCount-"+key)
                    const actual=count.mapToItem(ui.contentItem,count.width/2,count.height/2)
                    fuzzyCompare(actual.x,center.x,0.1,"计数水平对齐堆顶 "+key)
                    fuzzyCompare(actual.y,center.y,0.1,"计数垂直对齐堆顶 "+key)
                    let bright=0
                    for(let x=Math.round(center.x)-12;x<=Math.round(center.x)+12;x++)
                        for(let y=Math.round(center.y)-12;y<=Math.round(center.y)+12;y++)
                            if(shot.red(x,y)>160 && shot.green(x,y)>170 && shot.blue(x,y)>180)++bright
                    verify(bright>8,"牌堆中心应能看到数量 "+key+"，实际亮像素 "+bright)
                }
                const origin=stage.mapToItem(layer,0,0)
                verify(Math.abs(origin.x)<0.1 && Math.abs(origin.y)<0.1,"计数层裁切范围与牌桌重合")
            }
            try {
                tryCompare(findChild(item("cardPile-0-1"),"card-0"),"artworkReady",true)
                checkCounts()
                // 模拟左右栏调整位置，牌桌自身的宽高和相对位置不变。
                column.x=initialX-60
                waitForRendering(ui.contentItem)
                checkCounts()
            } finally {
                column.x=initialX
            }
        }
        function test_passingCardCoversPileCount() {
            const animation=item("duelAnimations"), layer=item("pileCounterLayer")
            const count=item("pileFloatingCount-0-16")
            try {
                animation.play({kind:"move",duration:1000,from:{player:0,location:1,sequence:0,count:40},
                    to:{player:0,location:32,sequence:0},fromCard:{known:false,faceDown:true},
                    card:{instance:912,code:89631139,known:true,faceDown:true,location:32}})
                const flight=animation.flights[0]
                findChild(flight,"cardFlightTravel").pause()
                compare(layer.parent,flight.parent);verify(layer.z<flight.z)
                flight.progress=0.5
                compare(count.opacity,1,"路过墓地不主动隐藏数字")
                verify(count.visible)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/passing-count.png")
            } finally {animation.clear()}
        }
        function test_deckToBanishedCountSequence() {
            const view=createTemporaryObject(openingFixture,ui.contentItem,{width:320,height:530})
            const field=view.field, animation=view.animation
            field.width=1320;field.height=800;field.x=-985;field.y=-245
            field.movingInstances=Qt.binding(()=>animation.movingInstances)
            field.pileMoves=Qt.binding(()=>animation.pileMoves)
            const deck=Array.from({length:40},(_,i)=>({instance:800+i,kind:"hidden",known:false,faceDown:true}))
            const front=i=>({instance:i,code:89631139,image:client.cardInfo(89631139).image,faceDown:false,known:true})
            const grave=Array.from({length:5},(_,i)=>front(700+i)), removed=[front(650),front(651)]
            field.scene={ownDeck:deck,ownGrave:grave,ownBanished:removed}
            const source=findChild(field,"pileCountBadge-0-1"),target=findChild(field,"pileCountBadge-0-32")
            const middle=findChild(field,"pileCountBadge-0-16")
            compare(source.text,"40");compare(target.text,"2")
            function capture(index) {
                if(!captureDirectory)return
                wait(16)
                grabImage(view).save(captureDirectory+"/counts-"+index+".png")
            }
            const card=deck[39]
            waitForRendering(view)
            capture(0)
            field.scene={ownDeck:deck.slice(0,39),ownGrave:grave,ownBanished:removed.concat([card])}
            animation.play({kind:"move",duration:500,from:{player:0,location:1,sequence:39,count:40},
                to:{player:0,location:32,sequence:2},fromCard:card,card:card})
            const flight=animation.flights[0]
            findChild(flight,"cardFlightTravel").pause()
            for(let i=0;i<=30;++i) {
                flight.progress=i/30
                compare(source.text,"39");compare(target.text,"2")
                compare(middle.text,"5");compare(middle.opacity,1)
                capture(i+1)
                if(i===0)tryCompare(source,"opacity",0)
                if(i===15)tryCompare(source,"opacity",1)
                if(i===30)tryCompare(target,"opacity",0)
            }
            animation.finish(flight)
            compare(target.text,"3")
            for(let i=32;i<=38;++i)capture(i)
            tryCompare(target,"opacity",1)
        }
        function test_collectionShufflesWithFixedDurationAndTopmostCount_data(){
            return [{tag:"five-cards",initial:35,total:40},{tag:"many-cards",initial:5,total:60}]
        }
        function test_collectionShufflesWithFixedDurationAndTopmostCount(data){
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const animation=createTemporaryObject(animationComponent,ui.contentItem,{locate:location=>({x:200,y:180,width:80,rotation:0})})
            const scene={ownDeck:Array.from({length:data.initial},(_,i)=>({instance:900+i,kind:"hidden",faceDown:true})),
                ownHand:Array.from({length:data.total-data.initial},(_,i)=>Object.assign({},client.cardInfo(89631139),{instance:100+i,location:2,type:0x11}))}
            board.field.scene=scene;board.field.counterLayer=animation
            board.field.movingInstances=Qt.binding(()=>animation.movingInstances)
            board.field.collectingPractice=Qt.binding(()=>animation.exitingPractice)
            board.field.collectionCounts=Qt.binding(()=>animation.collectionCounts)
            board.field.pileShuffles=Qt.binding(()=>animation.pileShuffles)
            let finalCount=-1
            animation.practiceCollected.connect(()=>finalCount=animation.collectionCounts[0].count)
            const started=Date.now()
            animation.collectPractice(scene,{main:Array(data.total).fill(89631139),extra:[]})
            const floating=findChild(animation,"pileFloatingCount-0-1"),pile=findChild(board.field,"cardPile-0-1")
            verify(floating.visible);verify(animation.flights.every(f=>f.delay===0))
            compare(Number(floating.text),data.initial)
            wait(200);compare(Number(floating.text),data.initial);verify(floating.z>animation.flights[0].z)
            tryVerify(()=>animation.pileShuffles.length===1)
            compare(animation.pileShuffles[0].duration,500)
            let previous=data.initial;const values=[previous]
            while(animation.exitingPractice){
                const value=Number(floating.text)
                verify(value>=previous && value<=data.total);compare(pile.count,value);verify(floating.visible)
                if(value!==previous)values.push(value)
                previous=value;wait(10)
            }
            compare(finalCount,data.total);verify(Date.now()-started<1250,"回收很多卡也不延长洗牌时间")
            if(data.initial===35)compare(values,[35,36,37,38,39,40])
        }
        function test_practiceCollectionReturnsCardsAndDissolvesOpponent() {
            const animation=createTemporaryObject(animationComponent,ui.contentItem,{locate:location=>({x:200+location.player*200,y:180,width:80,rotation:0})})
            const monster=Object.assign({},client.cardInfo(89631139),{instance:501,location:2,type:0x11}),fusion=Object.assign({},client.cardInfo(89631139),{instance:502,location:4,type:0x41})
            animation.collectPractice({ownHand:[monster],ownMonsters:[fusion],opponentHand:[Object.assign({},monster,{instance:601})],opponentDeck:[{instance:602,kind:"hidden",code:0}]})
            verify(animation.exitingPractice);compare(animation.activeCount,4)
            compare(animation.returningLocation(monster),1);compare(animation.returningLocation(fusion),64)
            compare(animation.flights.filter(f=>f.motion==="dissolve").length,2)
            verify(animation.flights.find(f=>f.instance===601).knownSet)
            verify(!animation.flights.find(f=>f.instance===602).knownSet)
            verify(animation.movingInstances.indexOf(501)>=0)
            wait(570);verify(animation.exitingPractice);verify(animation.movingInstances.indexOf(501)>=0,"已经飞回的牌不能又在原处出现")
            tryCompare(animation,"exitingPractice",false);compare(animation.activeCount,0);compare(animation.movingInstances.length,0)
        }
        function test_graveChainDisplayOrder() {
            const view=createTemporaryObject(openingFixture,ui.contentItem,{width:1100,height:720})
            const field=view.field,layer=view.animation
            field.width=1100;field.height=620
            const cards=Array.from({length:6},(_,i)=>Object.assign({},client.cardInfo(89631139),
                {instance:910+i,known:true,faceDown:false,location:16}))
            const link=(number,instance,player=0)=>({number,instance,traceInstance:instance,player,location:16})
            const other=Object.assign({},cards[0],{instance:916})
            const rival=Object.assign({},cards[1],{instance:917})
            field.scene={ownGrave:cards,opponentGrave:[other,rival]}
            const pile=findChild(field,"cardPile-0-16")
            const c1=link(1,913),c2=link(2,910),c3=link(3,912)
            function check(ids) {
                compare(pile.parent.cards.map(c=>c.instance),ids)
                compare(pile.topCard.instance,ids[ids.length-1])
                compare(pile.count,ids.length)
                verify(pile.visible)
            }
            field.chainLinks=[c1]
            check([910,911,912,914,915,913])
            field.chainLinks=[c1,c2,c3,link(4,916,1),Object.assign(link(5,911),{location:2})]
            check([911,914,915,913,910,912])
            compare(findChild(field,"cardPile-1-16").topCard.instance,916)
            compare(field.scene.ownGrave.map(c=>c.instance).join(),"910,911,912,913,914,915")
            field.chainLinks=[c1,c2,c3,link(4,913)]
            check([911,914,915,910,912,913])
            field.chainLinks=[c1,c2,Object.assign({},c3,{resolving:true})]
            check([911,914,915,913,910,912])
            field.chainLinks=[c1,c2,Object.assign({},c3,{solved:true})]
            check([911,912,914,915,913,910])
            const origin=field.pointFor({player:0,location:16,sequence:0,position:1},layer).corners[0]
            field.scene={ownGrave:cards.slice(1),ownBanished:[cards[0]]}
            check([911,912,914,915,913])
            layer.play({kind:"move",from:{player:0,location:16,sequence:0,count:6,position:1},
                to:{player:0,location:32,sequence:0,position:1},card:cards[0],fromCard:cards[0],duration:3000})
            const flight=layer.flights[0]
            fuzzyCompare(flight.from.corners[0].x,origin.x,0.5)
            fuzzyCompare(flight.from.corners[0].y,origin.y,0.5)
            layer.clear()
            field.chainLinks=[Object.assign({},c1,{graveTop:4}),Object.assign({},c2,{leftGrave:true})]
            field.scene={ownGrave:cards.slice(1).concat(cards[0])}
            check([911,912,914,915,913,910])
            field.chainLinks=[Object.assign({},c1,{negated:true})]
            check([911,912,913,914,915,910])
            field.chainLinks=[]
            check([911,912,913,914,915,910])
        }
        function test_graveArrivalDuringResolution() {
            const view=createTemporaryObject(openingFixture,ui.contentItem,{width:1100,height:720})
            const field=view.field
            field.width=1100;field.height=620
            const cards=[89631139,46986414,53129443,83764718].map((code,i)=>Object.assign({},client.cardInfo(code),
                {instance:910+i,known:true,faceDown:false,location:16}))
            const link={number:1,instance:910,traceInstance:910,player:0,location:16,graveTop:1}
            field.scene={ownGrave:cards.slice(0,2)}
            field.chainLinks=[link]
            const pile=findChild(field,"cardPile-0-16")
            compare(pile.topCard.instance,910)
            field.scene={ownGrave:cards.slice(0,3)}
            compare(pile.topCard.instance,912)
            compare(pile.parent.cards.map(c=>c.instance).join(),"911,910,912")
            const next=Object.assign({},link,{number:2,instance:911,traceInstance:911,graveTop:2,resolving:true})
            field.chainLinks=[link,next]
            compare(pile.parent.cards.map(c=>c.instance).join(),"910,912,911")
            field.movingInstances=[913]
            field.scene={ownGrave:cards}
            compare(pile.topCard.instance,911)
            field.movingInstances=[]
            compare(pile.topCard.instance,913)
            compare(pile.parent.cards.map(c=>c.instance).join(),"910,912,911,913")
            if(captureDirectory)grabImage(view).save(captureDirectory+"/grave-arrival.png")
            field.chainLinks=[Object.assign({},link,{resolving:true}),Object.assign({},next,{solved:true,resolving:false})]
            compare(pile.parent.cards.map(c=>c.instance).join(),"911,910,912,913")
            field.chainLinks=[]
            compare(pile.parent.cards.map(c=>c.instance).join(),"910,911,912,913")
        }
        function test_pileMotionAfterResize() {
            const view=createTemporaryObject(openingFixture,ui.contentItem,{width:1100,height:720})
            const field=view.field,layer=view.animation
            field.width=1100;field.height=620
            field.movingInstances=Qt.binding(()=>layer.movingInstances)
            field.fieldHints=Qt.binding(()=>layer.fieldHints)
            const cards=Array.from({length:19},(_,i)=>Object.assign({},client.cardInfo(89631139),
                {instance:850+i,known:true,faceDown:false,location:16}))
            const zone=(l,i)=>({player:1,location:l,sequence:i,position:1})
            const grave=zone(16,18),card=cards[18]
            field.scene={opponentGrave:cards.slice(0,18)}
            function play(kind,from,to) {
                layer.play({kind,from,to,fromCard:card,card,duration:3000})
                const flight=layer.flights[0]
                if(!flight.fieldHint)findChild(flight,"cardFlightTravel").pause()
                return flight
            }
            function aligned(flight,spot) {
                const corners=field.pointFor(spot,layer).corners
                const art=flight.presentedCard
                const points=[[0,0],[art.width,0],[art.width,art.height],[0,art.height]]
                for (let i=0;i<4;i++) {
                    const actual=art.mapToItem(layer,points[i][0],points[i][1])
                    fuzzyCompare(actual.x,corners[i].x,0.5,"区域 "+spot.location+" 角 "+i)
                    fuzzyCompare(actual.y,corners[i].y,0.5,"区域 "+spot.location+" 角 "+i)
                }
            }
            field.scene={opponentGrave:cards}
            const arrival=play("move",zone(1,0),grave)
            arrival.progress=1
            aligned(arrival,grave)
            field.width=1200
            view.width=1200
            aligned(arrival,grave)
            layer.clear()
            const origin=field.pointFor(grave,layer).corners[0]
            field.scene={opponentGrave:cards.slice(0,18),opponentBanished:cards.slice(0,2).concat(card)}
            const departure=play("move",Object.assign({count:19},grave),zone(32,2))
            departure.progress=0
            fuzzyCompare(departure.from.corners[0].x,origin.x,0.5)
            fuzzyCompare(departure.from.corners[0].y,origin.y,0.5)
            departure.progress=1
            aligned(departure,zone(32,2))
            layer.clear()
            layer.locate=spot=>spot.location===2 ? Geometry.rectangle(250,10,78,112,180) : field.pointFor(spot,layer)
            field.scene={opponentGrave:cards}
            const hand=zone(2,0)
            const back=play("move",grave,hand)
            back.progress=0
            aligned(back,grave)
            back.progress=1
            fuzzyCompare(back.pose.center.x,layer.locate(hand).center.x,0.01)
            layer.clear()
            const discard=play("move",hand,grave)
            discard.progress=1
            aligned(discard,grave)
            layer.clear()
        }
        function test_gravePileKeepsExistingCardsDuringArrival() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const older=Object.assign({},client.cardInfo(89631139),{instance:611,known:true,location:16})
            const incoming=Object.assign({},client.cardInfo(46986414),{instance:612,known:true,location:16})
            board.field.scene={ownGrave:[older,incoming],opponentGrave:[older,incoming]}
            board.field.movingInstances=[612]
            waitForRendering(board)
            for(const player of [0,1]) {
                const pile=findChild(board.field,"cardPile-"+player+"-16")
                compare(pile.topCard.instance,611,"新卡飞入期间必须保留原来的墓地顶牌")
                compare(pile.count,1)
                verify(findChild(pile,"card-611").visible)
            }
            board.field.movingInstances=[]
            waitForRendering(board)
            for(const player of [0,1]) {
                const pile=findChild(board.field,"cardPile-"+player+"-16")
                compare(pile.topCard.instance,612);compare(pile.count,2)
                verify(findChild(pile,"card-612").visible)
            }
            board.field.movingInstances=[611,612]
            waitForRendering(board)
            compare(findChild(board.field,"cardPile-0-16").count,0)
        }
        function test_gravePileShowsTopCardAfterMove() {
            const board = createTemporaryObject(boardFixture, ui.contentItem)
            const top = Object.assign({}, client.cardInfo(89631139), {instance: 611, known: true, location: 16})
            board.field.scene = {ownGrave: [top], opponentGrave: [top]}
            waitForRendering(board)
            for(const player of [0, 1]) {
                const pile = findChild(board.field, "pile-" + player + "-16")
                verify(pile !== null, "场上墓地需要可见的卡堆")
                const card = findChild(pile, "card-611")
                verify(card !== null && card.visible, "墓地有卡时必须显示最上方卡图")
                tryCompare(card, "artworkReady", true)
            }
        }
        function test_sideColumnsGrowWithAvailableWidth() {
            const panel=createTemporaryObject(zoneComponent,ui.contentItem,{width:264,visibleRows:3,cardHeight:66})
            let activated=-1
            panel.cardActivated.connect(function(instance){activated=instance})
            panel.height=panel.implicitHeight
            panel.cards=Array.from({length:20},(_,i)=>Object.assign({},client.cardInfo(89631139),{instance:9119-i,known:true}))
            const grid=findChild(panel,"zoneCardsView")
            waitForRendering(panel)
            grid.positionViewAtBeginning()
            waitForRendering(panel)
            const first=findChild(panel,"card-9119"),fifth=findChild(panel,"card-9115"),sixth=findChild(panel,"card-9114")
            verify(first!==null && fifth!==null && sixth!==null)
            compare(first.y,fifth.y);verify(sixth.y>first.y)
            for(const size of [{width:264,columns:5},{width:289,columns:5},{width:290,columns:6},{width:360,columns:7}]) {
                panel.width=size.width;waitForRendering(panel)
                compare(panel.columns,size.columns,"区域变宽后每行应容纳更多卡片")
                const a=first.mapToItem(grid,0,0)
                verify(Math.abs(a.x)<0.01,"第一张贴齐内容区左边缘")
                const expectedGap=(grid.width-size.columns*first.width)/(size.columns-1)
                verify(expectedGap>=2-0.01,"仅在满足最小间距后才增加列数")
                const onPanel=first.mapToItem(panel,0,0)
                verify(Math.abs(onPanel.x-expectedGap)<0.01,"左边缘留白应与卡间距相同")
                verify(onPanel.y>=49,"第一行与标题底边至少留出 8 像素")
                for(let column=1;column<size.columns;++column) {
                    const left=findChild(panel,"card-"+(9120-column)),right=findChild(panel,"card-"+(9119-column))
                    const leftPoint=left.mapToItem(grid,left.width,0),rightPoint=right.mapToItem(grid,0,0)
                    verify(Math.abs(rightPoint.x-leftPoint.x-expectedGap)<0.01,"剩余空间必须均分到相邻卡片之间")
                }
                compare(first.height,66,"侧栏宽度变化不应单独改变卡图尺寸")
                compare(first.y,fifth.y)
                if(size.columns===5)verify(sixth.y>first.y)
                else compare(sixth.y,first.y,"第六张应该进入第一行")
                const lastInRow=findChild(panel,"card-"+(9120-size.columns))
                const nextRow=findChild(panel,"card-"+(9119-size.columns))
                compare(lastInRow.y,first.y);verify(nextRow.y>first.y)
                verify(Math.abs(lastInRow.mapToItem(grid,lastInRow.width,0).x-grid.width)<0.01,"最后一张贴齐右边缘，不留下整块空白")
                verify(Math.abs(panel.width-lastInRow.mapToItem(panel,lastInRow.width,0).x-expectedGap)<0.01,"右边缘留白应与卡间距相同")
                mouseClick(lastInRow)
                compare(activated,lastInRow.cardData.instance,"均分空隙后，卡面与点击位置必须一致")
            }
            panel.width=264;waitForRendering(panel)
            const lastVisible=findChild(panel,"card-9105")
            verify(lastVisible!==null)
            const point=lastVisible.mapToItem(grid,0,0)
            verify(point.y+lastVisible.height<=grid.height,"第三行卡图必须完整显示")
            grid.positionViewAtIndex(19,GridView.End)
            waitForRendering(panel)
            const last=findChild(panel,"card-9100"),end=last.mapToItem(grid,0,0)
            verify(end.y>=0 && end.y+last.height<=grid.height,"超出行数后仍可滚动查看最后一张")
        }
        function test_compactSideOverlapAndHitTesting() {
            const panel=createTemporaryObject(zoneComponent,ui.contentItem,{width:264,visibleRows:3,cardHeight:66,compact:true,z:250})
            panel.height=panel.implicitHeight
            let activated=-1
            panel.cardActivated.connect(instance=>activated=instance)
            const cards=Array.from({length:30},(_,i)=>Object.assign({},client.cardInfo(89631139),{instance:9229-i,known:true}))
            const grid=findChild(panel,"zoneCardsView")
            for(const count of [7,12,13,18,10,30]) {
                panel.cards=cards.slice(0,count)
                waitForRendering(panel)
                grid.positionViewAtBeginning()
                waitForRendering(panel)
                const step=panel.cardHeight*0.75
                fuzzyCompare(grid.cellHeight,step,0.01,"行距不随卡片数量变化")
                for(let i=6;i<Math.min(count,18);i+=6) {
                    const upper=grid.itemAtIndex(i-6),lower=grid.itemAtIndex(i)
                    fuzzyCompare(lower.y-upper.y,step,0.01,"从第二排开始固定覆盖上排四分之一")
                }
            }
            const first=findChild(panel,"card-9229"),sixth=findChild(panel,"card-9224"),seventh=findChild(panel,"card-9223")
            compare(first.y,sixth.y)
            verify(seventh.y>first.y)
            fuzzyCompare(sixth.mapToItem(grid,sixth.width,0).x,grid.width,0.01,"第六张应完整显示")
            for(let i=1;i<6;++i) {
                const next=findChild(panel,"card-"+(9229-i))
                const x=next.mapToItem(grid,0,0).x
                fuzzyCompare(x/i/first.width,0.75,0.01,"相邻卡片横向重叠四分之一")
                mouseClick(grid,x+4,10);compare(activated,9229-i,"交叠处点中右侧卡片")
            }
            mouseClick(grid,10,10);compare(activated,9229)
            mouseClick(grid,10,grid.cellHeight+5);compare(activated,9223,"重叠部分应点中下面一排")
            grid.positionViewAtEnd()
            waitForRendering(panel)
            const last=findChild(panel,"card-9200")
            const p=last.mapToItem(grid,0,0)
            verify(p.y>=0 && p.y+last.height<=grid.height+1,"最后一行能完整滚入视口 "+[p.y,last.height,grid.height,grid.cellHeight,grid.contentY,grid.contentHeight,grid.bottomMargin])
            mouseClick(last);compare(activated,9200)
        }
        function test_banishedTargetFloatsAboveBothNeighbors() {
            const cards=Array.from({length:12},(_,i)=>({instance:300+i,code:89631139,location:32,
                known:true,targetSources:i===2?[499]:[]}))
            const panel=createTemporaryObject(zoneComponent,ui.contentItem,
                {title:"对方除外",width:264,compact:true,visibleRows:2,cardHeight:66,cards,z:300})
            panel.height=panel.implicitHeight
            waitForRendering(panel)
            const grid=findChild(panel,"zoneCardsView"),target=grid.itemAtIndex(2)
            const right=grid.itemAtIndex(3),lower=grid.itemAtIndex(8)
            const mark=findChild(target,"cardRelationOutline"),restingZ=target.z
            verify(restingZ>lower.z && restingZ>right.z && mark.visible)
            try {
                client.hoveredInstance=499
                compare(target.z,restingZ)
                client.hoveredInstance=target.cardData.instance
                verify(target.z>restingZ && mark.visible)
                compare(mark.width,target.width);compare(mark.height,target.height)
                client.hoveredInstance=0;compare(target.z,restingZ)
                const rightMark=findChild(right,"cardRelationOutline"),rightZ=right.z
                panel.targetHints=[{instance:right.cardData.instance,departed:true,pulse:1}]
                verify(right.z>target.z && rightMark.visible)
                panel.targetHints=[];compare(right.z,rightZ);verify(!rightMark.visible)
            } finally {client.hoveredInstance=0}
        }
        function test_graveArrivalDoesNotReserveEmptySlot() {
            const panel=createTemporaryObject(zoneComponent,ui.contentItem,{width:264,visibleRows:3,cardHeight:66})
            panel.height=panel.implicitHeight
            const cards=[610,611,612].map(id=>Object.assign({},client.cardInfo(89631139),{instance:id,known:true,location:16}))
            panel.cards=cards.slice(0,2)
            const grid=findChild(panel,"zoneCardsView")
            waitForRendering(panel)
            const original=findChild(panel,"card-611").mapToItem(grid,0,0)
            panel.movingInstances=[612]
            panel.cards=cards
            waitForRendering(panel)
            compare(grid.count,2,"飞行中的新卡不能在墓地列表预留空位")
            const during=findChild(panel,"card-611").mapToItem(grid,0,0)
            compare(during.x,original.x);compare(during.y,original.y)
            panel.movingInstances=[]
            waitForRendering(panel)
            compare(grid.count,3)
            const arrived=findChild(panel,"card-612")
            verify(arrived!==null && arrived.opacity===1)
            compare(findChild(panel,"card-611").mapToItem(grid,0,0).x,original.x)
            verify(arrived.mapToItem(grid,0,0).x>original.x,"后入墓地的卡排在后面")
        }
        function test_gravePanelRefreshesFromEmpty() {
            const panel = createTemporaryObject(zoneComponent, ui.contentItem)
            panel.cards = []
            waitForRendering(panel)
            panel.cards = [Object.assign({}, client.cardInfo(89631139), {instance: 612, known: true, location: 16})]
            waitForRendering(panel)
            const card = findChild(panel, "card-612")
            verify(card !== null && card.visible)
            tryCompare(card, "artworkReady", true)
            verify(card.width > 60 && card.height > 90)
        }
        function test_summonAndShuffleDoNotMoveIndividualCards() {
            const animation=createTemporaryObject(animationComponent,ui.contentItem,
                {locate:()=>({x:150,y:140,width:96,rotation:0})})
            let updates=0
            animation.movingInstancesChanged.connect(()=>++updates)
            animation.pileMovesChanged.connect(()=>++updates)
            animation.fieldHintsChanged.connect(()=>++updates)
            animation.play({kind:"localCue",style:"special",duration:200,from:{location:4},
                card:{code:89631139,instance:42,known:true}})
            animation.play({kind:"shuffle",from:{location:1,player:0},duration:320})
            compare(animation.activeCount,2)
            compare(animation.pileShuffles.length,1)
            tryCompare(animation,"activeCount",0)
            compare(updates,0)
        }
        function test_tableCueLeavesCardInteractive() {
            const animation=createTemporaryObject(animationComponent,ui.contentItem,
                {locate:()=>({x:150,y:140,width:96,rotation:0})})
            for(const type of [0x40,0x2000,0x800000,0x4000000,0x80,0x1000000]){
                animation.play({kind:"localCue",style:"special",duration:200,from:{location:4},
                    card:{code:89631139,instance:42,type:type,known:true}})
                compare(animation.activeCount,1)
                compare(animation.flights[0].family,type)
                if(captureDirectory){
                    wait(78)
                    grabImage(ui.contentItem).save(captureDirectory+"/cue-"+type+".png")
                }
                compare(animation.movingInstances.length,0)
                verify(!animation.transitionBusy)
                verify(!animation.presentationBusy)
                animation.clear()
            }
            animation.play({kind:"localCue",style:"special",from:{location:4},card:{instance:42,faceDown:true}})
            compare(animation.activeCount,0)
        }
        function test_movementAnimationFinishesAndReleasesCard() {
            const animation = createTemporaryObject(animationComponent, ui.contentItem,
                {locate: function(location) { return {x: location.location === 1 ? 700 : 120, y: 250, width: 70, rotation: 0} }})
            animation.play({kind: "move", from: {location: 1}, to: {location: 2},
                fromCard: {code: 0, known: false}, card: {code: 89631139, instance: 613, known: true}})
            compare(animation.activeCount, 1)
            compare(animation.movingInstances, [613])
            const flight = animation.flights[0]
            const start = flight.pose.center.x
            wait(90)
            verify(flight.pose.center.x < start && flight.pose.center.x > 155, "卡片应连续移动，不能瞬移")
            tryCompare(animation, "activeCount", 0)
            compare(animation.movingInstances, [])
            animation.play({kind: "attack", from: {location: 1}, to: {location: 2}})
            compare(animation.activeCount, 1)
            compare(animation.flights[0].duration,200)
            tryCompare(animation, "activeCount", 0)
        }
        function test_timingButtonsIgnoreLetterKeys() {
            const old=client.session.chainMode
            try {
                client.session.chainMode=3
                mouseClick(item("timingMode-3"))
                compare(client.session.chainMode,0)
                const controlsRow=item("handTimingControls")
                for(let i=1;i<=3;++i)verify(!item("timingMode-"+i).highlighted)
                for(const [w,h] of [[1100,760],[2560,1377]]) {
                    ui.width=w;ui.height=h
                    waitForRendering(ui.contentItem)
                    verify(controlsRow.mapToItem(item("chatPanel"),controlsRow.width,0).x<0)
                    verify(controlsRow.mapToItem(item("fieldStatusPanel"),0,0).y>item("fieldStatusPanel").height)
                    if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/default-"+w+".png")
                }
                mouseClick(item("timingMode-3"))
                verify(item("timingMode-3").highlighted)
            } finally { client.session.chainMode=old }
            const controls = createTemporaryObject(timingComponent, ui.contentItem, {x: 30, y: 30, z: 300})
            testSession.chainMode = 0
            mouseClick(findChild(controls, "timingMode-2")); compare(testSession.chainMode, 2)
            mouseClick(findChild(controls, "timingMode-1")); compare(testSession.chainMode, 1)
            mouseClick(findChild(controls, "timingMode-1")); compare(testSession.chainMode, 0)
            controls.forceActiveFocus()
            for(const key of [Qt.Key_A, Qt.Key_S, Qt.Key_D]) {
                keyPress(key); compare(testSession.chainMode, 0)
                keyRelease(key); compare(testSession.chainMode, 0)
            }
            mouseClick(findChild(controls, "timingMode-3")); compare(testSession.chainMode, 3)
            controls.forceActiveFocus()
            keyClick(Qt.Key_A); compare(testSession.chainMode, 3)
        }
        function test_chatSenderStylesAndLongMessages() {
            const row=createTemporaryObject(chatMessageComponent,ui.contentItem,{width:210,
                entry:{author:"同名玩家：测试",text:"你好 <b>不是富文本</b>",side:"own",role:"我方",self:true}})
            verify(row)
            const bubble=findChild(row,"chatBubble"),body=findChild(row,"chatMessageText")
            verify(bubble.x>0)
            compare(findChild(row,"chatSenderRole").text,"我方")
            compare(findChild(row,"chatSenderName").text,"同名玩家：测试")
            compare(body.textFormat,Text.PlainText)
            row.entry={author:"同名玩家：测试",text:"好",side:"own",role:"我方",self:true}
            waitForRendering(row)
            verify(bubble.width<row.width/2,"短消息气泡应随文字收短")
            compare(bubble.x+bubble.width,row.width)
            verify(findChild(row,"chatSenderName").width>bubble.width,"短消息不应挤掉昵称")
            const ownColor=bubble.color.toString()
            row.entry={author:"同名玩家：测试",text:"这是一条很长的消息。".repeat(12),side:"opponent",role:"对方",self:false}
            waitForRendering(row)
            compare(bubble.x,0);verify(bubble.color.toString()!==ownColor)
            verify(body.lineCount>1)
            verify(Math.abs(bubble.width-row.width*0.9)<1,"长消息达到宽度上限后换行")
            verify(body.y+body.implicitHeight<=bubble.height)
            compare(findChild(row,"chatSenderRole").text,"对方")
            row.entry={author:"系统",text:"&laugh",side:"opponent",role:"对方"}
            tryVerify(()=>bubble.visible && body.implicitHeight>=44 && bubble.width>=64)
            compare(row.message.label,"[大笑]")
            row.entry={author:"玩家",text:"&rage&sneaky",side:"opponent",role:"对方"}
            compare(row.message.label,"[坏笑][发怒]")
            row.entry={author:"玩家",text:"你好&good&stick_tongue<img src='x'>&unknown",side:"own",role:"我方"}
            compare(row.message.label,"你好[点赞][吐舌]<img src='x'>&unknown")
            verify(body.text.includes("&lt;img") && body.text.includes("&amp;unknown"))
            row.entry={author:"玩家",text:"&unknown",side:"own",role:"我方"}
            compare(body.textFormat,Text.PlainText)
            compare(body.text,"&unknown")
        }
        function test_zzTagLobbyChatSeatChange() {
            const s=client.session,hud=item("fieldStatusPanel"),list=item("chatMessages")
            const first=Qt.resolvedUrl("../../qml/art/rps-paper.svg")
            const next=Qt.resolvedUrl("../../qml/art/rps-rock.svg")
            testDriver.startSideLobby(false,false,true)
            try {
                tryCompare(s,"joined",true)
                testDriver.showTagSeats()
                tryVerify(()=>s.info.tagNames?.[1]==="北辰")
                const face=findChild(hud,"tagAvatar-1")
                waitForRendering(hud)
                face.imageSource=first
                tryVerify(()=>hud.replayCache?.get("北辰")==first)
                testDriver.roomPacket(0x19,"0100a052b96c0000")
                tryCompare(list,"count",1)
                testDriver.roomPacket(0x21,"1b") // 1 号离房
                testDriver.roomPacket(0x21,"21") // 2 号移到 1 号
                tryCompare(face,"accountName","弦月")
                waitForRendering(hud)
                face.imageSource=next
                testDriver.roomPacket(0x19,"0100366530520000")
                tryCompare(list,"count",2)
                tryVerify(()=>!!list.itemAtIndex(0) && !!list.itemAtIndex(1))
                tryCompare(findChild(list.itemAtIndex(0),"chatAvatar"),"readySource",first)
                tryCompare(findChild(list.itemAtIndex(1),"chatAvatar"),"readySource",next)
            } finally { s.leave() }
            tryCompare(hud,"preloadTag",false)
            compare(hud.replayCache,null)
        }
        function test_zzWatcherChatAvatars() {
            const s=client.session,list=item("chatMessages")
            ui.width=1920;ui.height=1080
            testDriver.startSideLobby(false,false,true)
            try {
                tryCompare(s,"joined",true)
                testDriver.showTagSeats()
                testDriver.sideTransition(true)
                testDriver.roomPacket(1,"040005803e0000803e000028000f0028000f00")
                tryVerify(()=>s.info.started && s.info.tag)
                wait(1100)
                testDriver.roomPacket(0x19,"0700a052b96c01ff0000") // 匿名
                testDriver.roomPacket(0x19,"09000f5c1f663a002000026fae4e01ff0000") // 署名
                testDriver.roomPacket(0x19,"09000f5c08673a002000d98fe26c885fbe7c695f0000")
                tryCompare(list,"count",3)
                tryVerify(()=>!!list.itemAtIndex(2))
                const panel=item("chatPanel")
                const urls=["",Qt.resolvedUrl("../../qml/art/rps-paper.svg"),Qt.resolvedUrl("../../qml/art/rps-rock.svg")]
                const names=["","小星","小月"]
                for(let i=1;i<3;++i)panel.observerCache.set(names[i],urls[i])
                createTemporaryObject(temporaryBinding,ui.contentItem,{target:panel,property:"avatarLookupEnabled",value:true})
                for(let i=0;i<3;++i) {
                    const face=findChild(list.itemAtIndex(i),"chatAvatar")
                    compare(face.accountName,names[i])
                    compare(face.lookupEnabled,i>0)
                    tryCompare(face,"readySource",urls[i])
                }
                if(captureDirectory) {
                    wait(350)
                    grabImage(ui.contentItem).save(captureDirectory+"/watchers.png")
                }
                testDriver.roomPacket(1,"a1012800000000000000")
                tryVerify(()=>s.info.opponentName==="弦月")
                for(let i=1;i<3;++i)tryCompare(findChild(list.itemAtIndex(i),"chatAvatar"),"readySource",urls[i])
            } finally { s.leave() }
        }
        function test_zzLiveTagChatAvatars() {
            const s=client.session,hud=item("fieldStatusPanel"),list=item("chatMessages")
            const urls=["rps-paper.svg","rps-rock.svg","rps-scissors.svg","limited.svg"]
                .map(icon=>Qt.resolvedUrl("../../qml/art/"+icon))
            ui.width=1920;ui.height=1080
            testDriver.startSideLobby(false,false,true)
            try {
                tryCompare(s,"joined",true)
                testDriver.showTagSeats()
                tryVerify(()=>s.info.tagNames?.[3]==="流萤")
                // 等待座位改名触发的头像刷新结束，再注入离线测试图片。
                waitForRendering(hud)
                for(let i=0;i<4;++i) {
                    const avatar=findChild(hud,"tagAvatar-"+i)
                    compare(avatar.accountName,s.info.tagNames[i])
                    avatar.imageSource=urls[i]
                    tryCompare(avatar,"readySource",urls[i])
                }
                testDriver.sideTransition(true)
                testDriver.roomPacket(1,"040005803e0000803e000028000f0028000f00")
                tryVerify(()=>s.info.started && s.info.tag && s.info.ownName==="星海旅人")
                wait(1100)
                testDriver.roomPacket(0x19,"00001162485165670000")
                testDriver.roomPacket(0x19,"0100a052b96c0000")
                testDriver.roomPacket(0x19,"0200c65107597d59864e0000")
                testDriver.roomPacket(0x19,"0300366530520000")
                tryCompare(list,"count",4)
                function check(turn,own,other) {
                    tryVerify(()=>s.info.ownName===["星海旅人","北辰"][own])
                    tryVerify(()=>s.info.opponentName===["弦月","流萤"][other-2])
                    tryCompare(hud,"ownAvatar",urls[own])
                    tryCompare(hud,"opponentAvatar",urls[other])
                    for(let i=0;i<4;++i) {
                        list.positionViewAtIndex(i,ListView.Contain)
                        tryVerify(()=>!!list.itemAtIndex(i))
                        const face=findChild(list.itemAtIndex(i),"chatAvatar")
                        verify(!face.lookupEnabled)
                        tryCompare(face,"readySource",urls[i])
                    }
                    if(captureDirectory) {
                        list.positionViewAtEnd()
                        wait(250)
                        grabImage(ui.contentItem).save(captureDirectory+"/live-tag-"+turn+".png")
                    }
                }
                check(0,0,3)
                testDriver.roomPacket(1,"a1012800000000000000")
                testDriver.roomPacket(1,"a1002800000000000000")
                check(1,1,2)
                testDriver.roomPacket(0x19,"0700366530520000")
                tryCompare(list,"count",5)
                list.positionViewAtEnd()
                tryVerify(()=>!!list.itemAtIndex(4))
                compare(String(findChild(list.itemAtIndex(4),"chatAvatar").sharedSource),"")
            } finally { s.leave() }
        }
        function test_groupChatBySeat() {
            const chat=item("chatPanel"),list=item("chatMessages")
            const first={side:"opponent",role:"对方",seat:1,author:"星野",text:"你好"}
            const rows=[first,Object.assign({},first,{text:"第二句"}),Object.assign({},first,{seat:0,self:true,side:"own",role:"我方"})]
            createTemporaryObject(temporaryBinding,ui.contentItem,{target:chat,property:"entries",value:rows})
            tryVerify(()=>list.count===3 && list.itemAtIndex(0) && list.itemAtIndex(2))
            for (let i=0;i<3;++i) {
                const row=list.itemAtIndex(i)
                compare(findChild(row,"chatAvatar").visible,i!==1)
                compare(findChild(row,"chatSenderName").visible,i!==1)
                verify(!findChild(row,"chatAvatar").lookupEnabled)
                verify(findChild(row,"chatBubble").visible)
            }
        }
        function test_chatNoticeAndEmotes() {
            const chat=item("chatPanel"), list=item("chatMessages"), input=item("chatInput")
            const lines=item("chatNoticeLines"), area=item("chatNoticeView"), picker=item("chatEmotePicker")
            client.session.chatNoticeReceived("Tip")
            client.session.chatNoticeReceived("Tip")
            compare(lines.count,2)
            compare(lines.itemAt(0).text,lines.itemAt(1).text)
            verify(lines.itemAt(1).x>lines.itemAt(0).x+lines.itemAt(0).width)
            const rows=Array.from({length:30},(_,i)=>({
                author:"夜航星",role:"对方",side:"opponent",text:i===29?"好呀&good":"消息 "+i
            }))
            const sent=[]
            const session={active:true,joined:true,chatEntries:rows,sendChat:code=>{sent.push(code);return true}}
            createTemporaryObject(temporaryBinding,ui.contentItem,{target:chat,property:"session",value:session})
            tryVerify(()=>list.count===30 && list.contentHeight>list.height && list.atYEnd && lines.count===0)
            waitForRendering(chat)
            verify(list.height>100)
            mouseWheel(list,40,40,0,480)
            tryVerify(()=>!list.atYEnd && !list.moving && item("chatLatest").visible)
            waitForRendering(chat)
            const offset=list.contentY-list.originY
            const top=list.y, height=list.height
            const tip="Tip: 你最近太胡了，所以发牌姬把你的备牌放在了卡组最下方。"
            area.enqueue(tip)
            area.enqueue("下一条\n提示")
            compare(lines.count,2)
            const first=lines.itemAt(0), second=lines.itemAt(1)
            compare(first.x,area.width)
            compare(first.text,tip)
            compare(first.textFormat,Text.PlainText)
            compare(first.lineCount,1)
            verify(area.clip && first.width>area.width && first.font.pixelSize<input.font.pixelSize)
            compare(second.text,"下一条 提示")
            const gap=second.x-first.x-first.width
            verify(gap>=3*first.font.pixelSize)
            tryVerify(()=>first.x<0 && first.x+first.width>area.width)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/chat-notice.png")
            tryVerify(()=>second.x<area.width-10 && first.x+first.width>0,8000)
            fuzzyCompare(second.x-first.x-first.width,gap,0.01)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/chat-notice-tail.png")
            tryCompare(lines,"count",0,8000)
            compare(list.y,top)
            compare(list.height,height)
            fuzzyCompare(list.contentY-list.originY,offset,1)
            verify(!list.unread && list.count===30)
            list.showLatest()
            input.text="保留草稿"
            const codes=["laugh","ridiculous","stick_tongue","reluctant","sweat","confused","surprised","bawl",
                         "angry","rage","sneaky","obedient","good","cool","despise","shy"]
            try {
                waitForRendering(chat)
                const button=item("chatEmoteButton")
                compare(button.x+button.width,item("sendChatButton").x)
                verify(button.x>=input.width-input.rightPadding)
                mouseClick(item("chatEmoteButton"))
                tryCompare(picker,"opened",true)
                const corner=picker.contentItem.mapToItem(chat,0,picker.availableHeight)
                verify(corner.x>=0 && corner.y<input.mapToItem(chat,0,0).y,JSON.stringify(corner))
                mouseClick(item("chatEmoteButton"))
                tryCompare(picker,"visible",false)
                for(const code of codes) {
                    mouseClick(item("chatEmoteButton"))
                    tryCompare(picker,"opened",true)
                    const choice=findChild(picker.contentItem,"chatEmote-"+code)
                    tryCompare(choice.contentItem,"status",Image.Ready)
                    compare(choice.contentItem.source.toString(),"art/emotes/"+code+".png")
                    if(code==="laugh" && captureDirectory) {
                        waitForRendering(picker.contentItem)
                        grabImage(ui.contentItem).save(captureDirectory+"/chat-emotes.png")
                    }
                    mouseClick(choice)
                    tryCompare(picker,"visible",false)
                    compare(input.text,"保留草稿")
                }
                compare(sent,codes.map(code=>"&"+code))
                compare(list.count,30)
            } finally { picker.close(); input.clear() }
        }
        function test_chatReadingPositionAndLatest() {
            const chat=item("chatPanel"), list=item("chatMessages")
            const rows=Array.from({length:32},(_,i)=>({
                side:"opponent",role:"对方",author:"测试玩家",text:"消息 "+(i+1)
            }))
            const entries=createTemporaryObject(temporaryBinding,ui.contentItem,{target:chat,property:"entries",value:rows})
            tryVerify(()=>list.count===32 && list.contentHeight>list.height && list.atYEnd)
            mouseWheel(list,40,40,0,480)
            tryVerify(()=>!list.atYEnd && !list.moving)
            const offset=list.contentY-list.originY
            entries.value=rows.concat([rows[0]])
            tryCompare(list,"count",33)
            waitForRendering(ui.contentItem)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/chat-history.png")
            fuzzyCompare(list.contentY-list.originY,offset,2)
            const latest=item("chatLatest")
            verify(latest.visible)
            mouseClick(latest)
            tryVerify(()=>list.atYEnd && !latest.visible)
            entries.value=rows.concat([rows[0],rows[1]])
            tryVerify(()=>list.count===34 && list.atYEnd)
        }
        function test_historyRecyclesPublicCards() {
            const view=item("historyEntries")
            const rows=Array.from({length:160},(_,i)=>({
                serial:i+1,kind:"move",label:"加入手牌",side:0,
                cards:[i<80 ? 46986414 : 53129443]
            }))
            const data=createTemporaryObject(temporaryBinding,ui.contentItem,{
                target:item("duelHistory"),property:"messages",value:rows
            })
            tryCompare(view,"count",160)
            verify(view.reuseItems)
            function check(index,code) {
                view.positionViewAtIndex(index,ListView.Center)
                // 模拟滚动结束，保存当前位置，避免跟随新记录返回列表底部。
                view.savePosition()
                tryVerify(()=>!!view.itemAtIndex(index))
                const row=view.itemAtIndex(index)
                tryCompare(row,"modelData",index+1)
                const thumb=findChild(row,"historyCard-"+code)
                verify(thumb && thumb.visible)
                tryVerify(()=>thumb.inViewport())
                if(code) {
                    tryCompare(thumb,"imageCode",code)
                    compare(thumb.card.code,code)
                } else {
                    verify(!thumb.card)
                    verify(!thumb.enabled)
                }
            }
            for(const i of [145,12,108,37])check(i,rows[i].cards[0])
            // 回放重算后同一序号可能不再公开，旧卡图和点击入口都应立即移除。
            const hidden=rows.slice()
            hidden[37]=Object.assign({},rows[37],{cards:[0]})
            data.value=hidden
            check(37,0)
            data.value=rows
            check(37,46986414)
        }
        function test_repeatedHistoryPreservesSerial() {
            const view=item("historyEntries"),panel=item("duelHistory")
            createTemporaryObject(temporaryBinding,ui.contentItem,{target:panel,property:"messages",value:Array(500).fill("我方抽卡")})
            const first=createTemporaryObject(temporaryBinding,ui.contentItem,{target:panel,property:"messageOffset",value:10})
            tryVerify(()=>view.count===500 && view.atYEnd)
            view.positionViewAtIndex(40,ListView.Beginning)
            view.savePosition()
            const old=view.readingIndex
            verify(old>10)
            first.value=14
            tryCompare(view,"readingIndex",old-4)
            verify(view.unread)
            view.showLatest()
        }
        function test_historyReadingWhileOldRowsExpire() {
            for (const chat of [true,false]) {
                const view=item(chat?"chatMessages":"historyEntries")
                const rows=Array.from({length:chat?100:500},(_,i)=>chat
                    ? {side:"opponent",role:"对方",author:"测试玩家",text:"消息 "+i+" 练习".repeat(i%9)}
                    : "我方第 "+i+" 次发动效果")
                const data=createTemporaryObject(temporaryBinding,ui.contentItem,{
                    target:item(chat?"chatPanel":"duelHistory"),property:chat?"entries":"messages",value:rows
                })
                tryVerify(()=>view.count===rows.length && view.contentHeight>view.height && view.atYEnd)
                waitForRendering(ui.contentItem)
                mouseWheel(view,40,40,0,480)
                tryVerify(()=>!view.atYEnd && !view.moving,1500,view.objectName)
                const old=Math.max(view.indexAt(1,view.contentY),view.indexAt(1,view.contentY+view.spacing))
                verify(old>0,view.objectName+" "+old+" @ "+view.contentY)
                const offset=view.itemAtIndex(old).y-view.contentY
                data.value=rows.slice(1).concat([rows[0]])
                waitForRendering(ui.contentItem)
                tryVerify(()=>!!view.itemAtIndex(old-1))
                fuzzyCompare(view.itemAtIndex(old-1).y-view.contentY,offset,2)
                const latest=item(chat?"chatLatest":"historyLatest")
                if(captureDirectory){wait(120);grabImage(ui.contentItem).save(captureDirectory+"/history-"+view.objectName+".png")}
                verify(view.unread)
                verify(latest.mapToItem(view,0,latest.height).y<=0)
                mouseClick(latest)
                tryVerify(()=>view.atYEnd && !latest.visible && !view.unread)
            }
        }
        function test_windowSizeProfile() {
            const stage=item("duelStage"),hud=item("fieldStatusPanel"),hand=item("opponentHandRow")
            const input=item("chatInput")
            for(const [w,h,ratio] of [[2560,1377,1377/940*0.80],[1536,864,0.85],[1100,760,0.85],[2560,1377,1377/940*0.80]]) {
                ui.width=w;ui.height=h
                waitForRendering(ui.contentItem)
                fuzzyCompare(ui.uiScale,ratio,0.00001)
                fuzzyCompare(hud.height,(162+34)*hud.hudScale,0.001)
                const buttons=item("handTimingControls")
                verify(buttons.buttonHeight>=34 && buttons.width<=buttons.parent.width+0.01)
                verify(buttons.spacing>=4)
                fuzzyCompare(item("timingCue").scale,1.20,0.001)
                fuzzyCompare(item("timingClock").scale,ui.sizes.clock/100,0.001)
                const a=input.mapToItem(ui.contentItem,0,0),b=input.mapToItem(ui.contentItem,0,input.height)
                fuzzyCompare(b.y-a.y,input.height*ratio*0.90,0.01)
            }
        }
        function test_windowScalesChatPromptsAndPopups() {
            const chat=item("chatPanel"), messages=item("chatMessages"), control=item("duelInteraction")
            const dialog=item("surrenderDialog"), workspace=item("workspace")
            const overrides=[]
            function override(target,property,value) {
                overrides.push(createTemporaryObject(temporaryBinding,ui.contentItem,{target,property,value}))
            }
            function extent(target) {
                const start=target.mapToItem(ui.contentItem,0,0)
                const end=target.mapToItem(ui.contentItem,target.width,target.height)
                return [start.x,start.y,end.x-start.x,end.y-start.y]
            }
            try {
                override(chat,"entries",[
                    {side:"opponent",role:"对方",author:"测试玩家",text:"准备好了吗？"},
                    {side:"own",self:true,role:"我方",author:"Player",text:"你好"}
                ])
                testSession.request={serial:8,message:16,options:[{index:0,location:2},{index:1,decline:true}]}
                override(control,"session",testSession)
                override(control,"showSignal",true)
                override(control,"phaseName","准备阶段")
                tryVerify(()=>messages.itemAtIndex(1)!==null)
                const row=messages.itemAtIndex(1), body=findChild(row,"chatMessageText")
                compare(body.font.pixelSize,16)
                compare(item("chatInput").font.pixelSize,body.font.pixelSize)
                override(item("cardInformationPanel"),"card",client.cardInfo(89631139))
                const targets=[chat,body,findChild(row,"chatBubble"),item("chatInput"),item("sendChatButton"),
                    item("chatNoticeView"),item("chatEmoteButton"),item("chainQuestion"),item("chainYes"),item("chainQuestionText"),item("cardEffectText"),
                    item("detailArtwork"),item("detailLevel"),item("detailType"),item("detailATK"),item("detailDEF"),
                    item("playerFrame-0"),item("centerOverlay")]
                // 低于下限时重排，放大后再缩回也应恢复每个控件的原始位置和尺寸。
                let minimum,baseline
                for (const [w,h] of [[1280,800],[1600,1000],[1920,1200],[2560,1600],[1280,800]]) {
                    ui.width=w;ui.height=h
                    waitForRendering(ui.contentItem)
                    tryVerify(()=>messages.atYEnd && row.mapToItem(messages,0,row.height).y<=messages.height+1)
                    verifyCenterCue(item("chainQuestion"))
                    const bounds=extent(workspace.overlayLayer)
                    fuzzyCompare(bounds[2],w,0.01)
                    fuzzyCompare(bounds[3],h,0.01)
                    const current=targets.map(extent)
                    const factor=Math.max(0.85,h/940*0.8)
                    fuzzyCompare(workspace.scale,factor,0.00001)
                    if(h===800 && !minimum) minimum=current
                    if(h===1000) baseline=current
                    const reference=h===800 ? minimum : baseline
                    const relative=h===800 ? 1 : h/1000
                    for(let i=0;i<targets.length;i++) {
                        verify(targets[i].visible,targets[i].objectName)
                        for(let j=0;j<4;j++)
                            fuzzyCompare(current[i][j],reference[i][j]*relative,1,targets[i].objectName)
                        verify(current[i][0]>=0 && current[i][1]>=0 && current[i][0]+current[i][2]<=w+1
                            && current[i][1]+current[i][3]<=h+1,targets[i].objectName)
                    }
                    if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/scale-"+w+".png")
                    dialog.open();tryCompare(dialog,"opened",true)
                    verifyFieldCenter(dialog.background)
                    fuzzyCompare(extent(dialog.background)[2],dialog.width*factor,1)
                    mouseClick(findChild(dialog.contentItem,"cancelSurrenderButton"))
                    tryCompare(dialog,"visible",false)
                }
            } finally {
                dialog.close()
                for (const binding of overrides) binding.when=false
            }
        }
        function test_waitingPromptCyclesWithoutBlinking() {
            const prompt=createTemporaryObject(promptComponent,ui.contentItem,{waiting:true})
            verify(prompt)
            tryCompare(prompt,"visible",true)
            const startX=prompt.x,startWidth=prompt.width
            compare(prompt.text,"等待对方行动.")
            const observed=[1]
            for(let i=0;i<65;++i) {
                wait(50)
                verify(prompt.visible)
                verify(!prompt.truncated)
                compare(prompt.x,startX);compare(prompt.width,startWidth)
                compare(prompt.Accessible.name,"等待对方行动")
                if(observed[observed.length-1]!==prompt.dotCount) observed.push(prompt.dotCount)
            }
            compare(observed.slice(0,7),[1,2,3,4,5,6,1])
            prompt.waiting=false;prompt.message="请选择要作为同调素材的卡"
            tryCompare(prompt,"visible",true)
            wait(550)
            compare(prompt.dotCount,1)
            compare(prompt.text,"请选择要作为同调素材的卡")
            prompt.waiting=true
            tryCompare(prompt,"visible",true)
            compare(prompt.text,"等待对方行动.")
            prompt.suppressed=true
            verify(!prompt.visible)
            wait(550);compare(prompt.dotCount,1)
        }
        function test_centerPromptYieldsToAnimationsAndDialogs() {
            const prompt=item("fieldActivityPrompt"),animations=item("duelAnimations")
            client.beginSelection()
            tryCompare(prompt,"visible",true)
            compare(prompt.text,"请选择手牌")
            animations.play({kind:"banner",text:"特殊召唤",duration:350})
            verify(animations.presentationBusy);verify(!prompt.visible)
            tryCompare(animations,"presentationBusy",false)
            verify(!prompt.visible,"动画结束后短暂留白，避免连续演出间闪烁")
            tryCompare(prompt,"visible",true)
            animations.play({kind:"move",from:{player:0,location:4,sequence:0,position:1},
                to:{player:0,location:16,sequence:0,position:1},duration:350,
                fromCard:{code:89631139,known:true},card:{instance:613,code:89631139,known:true}})
            verify(animations.presentationBusy);verify(!prompt.visible)
            tryCompare(animations,"presentationBusy",false)
            tryCompare(prompt,"visible",true)
            const search=item("homeCardSearch")
            search.open();tryCompare(search,"visible",true);verify(!prompt.visible)
            search.close();tryCompare(search,"visible",false);tryCompare(prompt,"visible",true)
            client.cancelSelection();verify(!prompt.visible)
        }
        function test_handControlsAndHudKeepClearOfCards() {
            const prompt=item("fieldActivityPrompt"),stage=item("duelStage"),hud=item("fieldStatusPanel")
            client.beginSelection();tryCompare(prompt,"visible",true)
            for(const size of [[1100,760],[1440,940],[2560,1360],[1920,800],[2560,800]]) {
                ui.width=size[0];ui.height=size[1];waitForRendering(ui.contentItem)
                const start=prompt.mapToItem(stage,0,0),end=prompt.mapToItem(stage,prompt.width,prompt.height)
                const opponentHand=item("opponentHandRow")
                verify(hud.mapToItem(stage,0,0).x>stage.width)
                verify(hud.width>=230 && hud.height<stage.height*0.36)
                const hand=item("ownHandRow"),controls=item("handTimingControls")
                const controlStart=controls.mapToItem(stage,0,0),controlEnd=controls.mapToItem(stage,controls.width,controls.height)
                verify(Math.abs(start.x-10)<0.01,"文字固定左边距")
                verify(Math.abs(end.y-(stage.height-8))<0.01,"文字固定底边距")
                verify(controlEnd.x<=stage.width && controlEnd.y<=stage.height)
                verify(controlStart.x>stage.width/2 && end.x<stage.width/2)
                fuzzyCompare(stage.height-controlEnd.y,12,0.5,"浮字操作栏固定在牌桌底部")
                verify(!findChild(controls,"handControlGlass"))
                fuzzyCompare(stage.width-controlEnd.x,Math.min(12,(stage.handControlSpace-controls.width)/2),0.5)
                fuzzyCompare(controls.width,Math.min(stage.handControlSpace-16,176*stage.handControlScale),0.01)
                verify(controlStart.y+controls.height/2>hand.mapToItem(stage,0,hand.height/2).y)
                verify(controlStart.x>=hand.mapToItem(stage,hand.width-hand.rightInset,0).x,"时点按钮在手牌右侧")
                verify(!findChild(ui.contentItem,"spreadToggle"))
                const flag=item("surrenderButton")
                verify(flag.mapToItem(stage,0,0).x>stage.width)
                const anchor=flag.mapToItem(hud,flag.width/2,flag.height/2)
                fuzzyCompare(anchor.x,hud.width/2,0.1)
                verify(item("lifeLabel").visible,"无计时保留 LP 标签")
                for(const side of [0,1]) {
                    const track=item("playerLifeBar-"+side).parent
                    fuzzyCompare(track.mapToItem(flag,0,track.height).y,-12*hud.hudScale,0.1,"无计时在血条下方投降")
                }
                fuzzyCompare(anchor.y+flag.height/2,hud.height,0.1)
                fuzzyCompare(flag.width,106*hud.hudScale,0.01)
                fuzzyCompare(flag.height,34*hud.hudScale,0.01)
                compare(flag.ToolTip.text,"投降")
                const buttons=[findChild(controls,"shuffleHandButton"),...([1,2,3].map(mode=>findChild(controls,"timingMode-"+mode)))]
                for(let i=0;i<buttons.length;++i) {
                    fuzzyCompare(buttons[i].width,(i===0 ? 37 : 139/3)*controls.unit,0.01)
                    compare(buttons[i].height,controls.buttonHeight,"文字收小后保留整行点击高度")
                    compare(buttons[i].y,buttons[0].y,"对局按钮横向排列")
                    if(i>0)fuzzyCompare(buttons[i].x,buttons[i-1].x+buttons[i-1].width,0.01)
                    compare(buttons[i].text,"")
                    if(i>=1) {
                        const caption=findChild(buttons[i],"timingCaption-"+i)
                        verify(caption.visible && caption.implicitWidth<=buttons[i].width)
                        compare(caption.text,["忽略","全部","可用"][i-1])
                    }
                    if(i===0)verify(findChild(buttons[i],"controlIcon-shuffle").visible)
                    else {
                        verify(!findChild(buttons[i],"controlIcon-"+i))
                        const beam=findChild(buttons[i],"timingBeam-"+i)
                        verify(beam && beam.width===buttons[i].width)
                    }
                    compare(buttons[i].ToolTip.text,["整理手牌","忽略时点","全部时点","可用时点"][i])
                }
                compare(prompt.maximumLineCount,1)
                const pile=item("cardPile-1-1"),hudBottom=hud.mapToItem(stage,0,hud.height).y
                const topCard=findChild(pile,"card-0")
                const top=Math.min(...[[0,0],[topCard.width,0],[topCard.width,topCard.height],[0,topCard.height]].map(p=>topCard.mapToItem(stage,p[0],p[1]).y))
                verify(topCard.mapToItem(stage,topCard.width,0).x<hud.mapToItem(stage,0,0).x,"信息栏不能挡住抬高的卡堆")
            }
            client.cancelSelection();verify(!prompt.visible)
        }
        function test_surrenderRowOnlyMovesHistory() {
            const hud=item("fieldStatusPanel"),history=item("duelHistory"),chat=item("chatPanel")
            const bounds=()=>boundsOf(chat,ui.contentItem)
            const chatBefore=bounds(),top=history.mapToItem(hud,0,0).y
            const row=item("surrenderButton").height
            verify(row>0 && item("surrenderButton").visible)
            const hide=createTemporaryObject(temporaryBinding,ui.contentItem,{target:hud,property:"showSurrender",value:false})
            try {
                waitForRendering(hud)
                verify(!item("surrenderButton").visible)
                fuzzyCompare(top-history.mapToItem(hud,0,0).y,row,1,"不显示投降时记录收回整行")
                compare(bounds(),chatBefore)
            } finally { hide.destroy() }
        }
        function test_whiteFlagOpensConfirmation() {
            const flag=item("surrenderButton"),dialog=item("surrenderDialog")
            const savedMode=client.session.chainMode
            verify(!flag.enabled,"离线预览不能直接投降")
            const allow=createTemporaryObject(temporaryBinding,ui.contentItem,{target:flag,property:"enabled",value:true})
            try {
                const caption=item("surrenderCaption")
                verify(caption.visible && caption.text==="投降","不悬停也能直接读到投降")
                compare(caption.color,Qt.color(Theme.danger))
                verify(!Qt.colorEqual(caption.color,item("playerFrame-1").accent),"警示红和对方归属色分开")
                compare(flag.background.opacity,0)
                verify(caption.mapToItem(flag,caption.width,0).x<=flag.width)
                mouseMove(flag,flag.width/2,flag.height/2)
                tryCompare(flag,"hovered",true)
                verify(caption.visible && !flag.ToolTip.visible,"悬停不重复显示投降提示")
                compare(caption.color,Qt.color(Theme.danger))
                tryVerify(()=>flag.background.opacity>0)
                for(const side of [0,1])verify(!item("playerFrame-"+side).ToolTip.visible)
                mouseClick(flag);tryCompare(dialog,"opened",true)
                verifyFieldCenter(dialog.background)
                ui.width = 1920
                ui.height = 800
                wait(100)
                verifyFieldCenter(dialog.background)
                compare(client.session.chainMode,savedMode,"白旗不能修改时点模式")
                mouseClick(findChild(dialog.contentItem,"cancelSurrenderButton"))
                tryCompare(dialog,"visible",false)
                mouseClick(flag);tryCompare(dialog,"opened",true)
                mouseClick(dialog.contentItem,12,12,Qt.RightButton)
                verify(dialog.opened)
                mouseClick(findChild(dialog.contentItem,"cancelSurrenderButton"))
                tryCompare(dialog,"visible",false)
                ui.requestActivate()
                tryCompare(ui,"active",true)
                mouseClick(flag);tryCompare(dialog,"opened",true)
                tryCompare(dialog,"activeFocus",true)
                keyClick(Qt.Key_Escape)
                tryCompare(dialog,"visible",false)
                compare(client.session.chainMode,savedMode)
            } finally {
                dialog.close()
                allow.destroy()
            }
        }
        function test_manyHandsLeaveRoomForControls() {
            const hand=item("ownHandRow"),opponent=item("opponentHandRow"),controls=item("handTimingControls")
            const savedMode=client.session.chainMode
            try {
                for(const size of [[1100,760],[1440,940]])for(const count of [5,10,20]) {
                    ui.width=size[0];ui.height=size[1]
                    hand.cards=Array.from({length:count},(_,i)=>Object.assign({},client.cardInfo(89631139),{instance:12000+i,known:true}))
                    opponent.cards=Array.from({length:count},(_,i)=>({instance:13000+i,known:false,code:0,kind:"hidden",empty:false}))
                    waitForRendering(ui.contentItem)
                    for(const row of [hand,opponent]) {
                        const first=row.firstX(count),last=first+(count-1)*row.stepFor(count)+row.heightFor(count)*177/254
                        verify(first>=row.leftInset-0.01 && last<=row.width-row.rightInset+0.01,"多手牌不能侵入预留区")
                    }
                    mouseMove(hand,hand.firstX(count)+Math.min(hand.stepFor(count)/2,10),hand.height/2)
                    tryCompare(findChild(hand,"card-12000"),"hovered",true)
                    mouseClick(findChild(controls,"timingMode-2"))
                    compare(client.session.chainMode,2)
                    mouseClick(findChild(controls,"timingMode-1"))
                    compare(client.session.chainMode,1)
                }
            } finally {
                hand.cards=Qt.binding(()=>ui.scene.ownHand || [])
                opponent.cards=Qt.binding(()=>ui.scene.opponentHand || [])
                client.session.chainMode=savedMode
            }
        }
        function test_tunerOnlyChangesLevelInk() {
            const status=createTemporaryObject(statusComponent,ui.contentItem,
                {cardData:{code:31603289,instance:91,type:0x2021,level:2}})
            const label=findChild(status,"fieldLevel-91"),width=label.parent.width
            compare(label.text,"L2")
            const normal=label.color
            status.cardData=Object.assign({},status.cardData,{type:0x3021})
            compare(label.text,"L2")
            compare(label.parent.width,width)
            compare(label.color,Theme.tunerLevel)
            status.opponent=true
            compare(label.color,Theme.tunerLevel)
            status.cardData=Object.assign({},status.cardData,{faceDown:true})
            compare(label.color,normal)
            status.cardData=Object.assign({},status.cardData,{faceDown:false,type:0x2021})
            compare(label.color,normal)
            status.cardData=Object.assign({},status.cardData,{type:0x801021,rank:3})
            compare(label.color,Theme.gold)
            compare(label.text,"R3")
        }
        function test_statusValuesAndHiddenCards() {
            const status = createTemporaryObject(statusComponent, ui.contentItem,
                {cardData: {code: 1, instance: 91, type: 0x800001, attack: 3300, defense: 2000, baseAttack: 3000, baseDefense: 2500, rank: 4, counterText: "魔力指示物：3", counterTotal: 3, currentAttribute: 32, baseAttribute: 16, attribute: "暗", changesText: "暗"}})
            compare(findChild(status, "fieldAttack-91").text, "3300")
            compare(findChild(status, "fieldAttack-91").color, Theme.increased)
            compare(findChild(status, "fieldDefense-91").color, Theme.decreased)
            compare(findChild(status, "fieldLevel-91").text, "R4")
            compare(findChild(status, "fieldCounters-91").text, "魔力指示物：3")
            compare(findChild(status, "fieldAttribute-91").label, "暗")
            verify(!findChild(status, "fieldChanges-91").visible)
            status.cardData = Object.assign({}, status.cardData, {faceDown: true, printedAttack: 3000, printedDefense: 2500})
            verify(findChild(status, "fieldAttack-91").visible)
            compare(findChild(status, "fieldAttack-91").text,"3000")
            compare(findChild(status, "fieldDefense-91").text,"2500")
            compare(findChild(status, "fieldAttack-91").color,Theme.number)
            status.opponent = true
            verify(findChild(status, "fieldAttack-91").visible)
            compare(findChild(status, "fieldAttack-91").text,"3000")
            verify(!findChild(status, "fieldCounters-91").visible)
            tryVerify(() => !findChild(status, "fieldAttribute-91") || !findChild(status, "fieldAttribute-91").visible)
            verify(!findChild(status, "fieldChanges-91").visible)
            status.cardData=Object.assign({},status.cardData,{printedAttack:-1,printedDefense:undefined})
            compare(findChild(status,"fieldAttack-91").text,"?")
            compare(findChild(status,"fieldDefense-91").text,"?")
            status.opponent = false
            status.cardData = {code: 1, instance: 91, type: 0x4000001, attack: -1, link: 3}
            compare(findChild(status, "fieldAttack-91").text, "?")
            compare(findChild(status, "fieldDefense-91").text, "Link3")
            status.cardData = {code: 0, instance: 91, known: false, type: 17, attack: 3000}
            verify(!findChild(status, "fieldAttack-91").visible)
        }
        function test_fieldCounterBadges() {
            const board = createTemporaryObject(boardFixture, ui.contentItem).field
            const card = {code: 31425736, instance: 91, type: 0x1021, level: 1,
                          attack: 0, defense: 1600, counterTotal: 1, counterText: "捕食指示物：1"}
            board.scene = {ownMonsters: [card]}
            const chip = findChild(board, "fieldCounters-91")
            const number = findChild(chip, "fieldCounterTotal-91")
            const tile = findChild(board, "card-91")
            const level = findChild(board, "fieldLevel-91").parent
            verify(chip.visible)
            compare(number.text, "1")
            verify(chip.y > level.y + level.height)
            mouseMove(chip, chip.width / 2, chip.height / 2)
            tryCompare(tile, "counterHovered", true)
            tryCompare(tile.hoverTip, "visible", true)
            compare(tile.hoverTip.text, "捕食指示物：1")
            const labels = "指示物（古代的机械城）：12\n魔力指示物：3"
            board.scene = {ownMonsters: [Object.assign({}, card, {counterText: labels, counterTotal: 15})]}
            compare(number.text, "15")
            compare(tile.hoverTip.text, labels)
            mouseMove(ui.contentItem, 5, 5)
            tryCompare(tile, "counterHovered", false)
            tryCompare(tile.hoverTip, "visible", false)
            board.scene = {ownMonsters: [Object.assign({}, card, {counterTotal: 0, counterText: ""})]}
            verify(!chip.visible)
            board.scene = {ownSpecialSpells: [{code: 1, instance: 92, type: 0x80002, counterTotal: 12, counterText: "魔力指示物：12"}],
                           opponentMonsters: [{code: 42741437, instance: 93, type: 0x800021, rank: 4, overlayCount: 2}]}
            verify(findChild(board, "card-93").hoverTip.text.includes("超量素材：2"))
            const spell = findChild(board, "fieldCounterTotal-92")
            verify(spell.visible)
            compare(spell.text, "12")
            verify(findChild(board, "card-92").hoverTip.text.includes("魔力指示物：12"))
            board.movingInstances = [92]
            verify(!spell.visible)
        }
        function test_crowdedFieldStatus() {
            const board = createTemporaryObject(boardFixture, ui.contentItem).field
            const card = {code: 42741437, instance: 94, type: 0x800021, rank: 12, status: 1,
                          attack: 10500, defense: 10000, overlayCount: 2, counterTotal: 4, counterText: "魔力指示物：3\n捕食指示物：1",
                          name: "救祓少女", changedName: "电子龙", race: "魔法师", currentRace: 2, baseRace: 8192,
                          attribute: "暗", currentAttribute: 32, baseAttribute: 16}
            for (const opponent of [false, true]) {
                board.scene = opponent ? {opponentMonsters: [card]} : {ownMonsters: [card]}
                const chip = findChild(board, "fieldCounters-94")
                const status = chip.parent
                const stats = findChild(status, "fieldStats-94")
                const filter = findChild(findChild(board,"card-94"),"negationFilter")
                verify(filter.active && filter.item.status===Image.Null,"缺图时保留无效红边")
                verify(filter.item.children[0].visible)
                const race = findChild(status, "fieldChangesBadge-94")
                const seal = findChild(status, "fieldAttribute-94")
                const name = findChild(status, "fieldChangedName-94")
                const materials = findChild(status, "fieldMaterials-94")
                compare(findChild(status, "fieldChanges-94").text, "魔法师族")
                compare(seal.attribute, 32)
                compare(materials.text, "2")
                compare(findChild(name, "fieldNameText-94").text, "电子龙")
                const tip = findChild(board, "card-94").hoverTip.text
                verify(tip.includes("原名：救祓少女") && tip.includes("现名：电子龙"))
                verify(stats.width * stats.scale <= status.width - 5)
                const center = seal.mapToItem(status, seal.width/2, seal.height/2)
                verify(opponent ? center.x < 45 && center.y > 100 : center.x > 83 && center.y < 28)
                verify(opponent ? race.y > stats.height : race.y + race.height < stats.y)
                const items = [chip, materials, name, race, seal, findChild(status, "fieldLevel-94")]
                for (let i=0; i<items.length; ++i) for (let j=0; j<i; ++j) {
                    const a=items[i], b=items[j]
                    const p=a.mapToItem(status,0,0), q=b.mapToItem(status,0,0)
                    verify(p.x + a.width <= q.x || q.x + b.width <= p.x || p.y + a.height <= q.y || q.y + b.height <= p.y,
                           a.objectName + " 与 " + b.objectName + " 重叠")
                }
                const update = Object.assign({}, card, {changedName: "", overlayCount: 1, currentRace: 8192, currentAttribute: 16})
                board.scene = opponent ? {opponentMonsters: [update]} : {ownMonsters: [update]}
                verify(!name.visible && !race.visible)
                compare(materials.text, "1")
                const hidden = Object.assign({}, card, {faceDown:true, overlayCount:0})
                board.scene = opponent ? {opponentMonsters: [hidden]} : {ownMonsters: [hidden]}
                verify(!name.visible && !chip.visible && !materials.visible)
            }
        }
        function test_pendulumScaleUsesItsZone() {
            const status = createTemporaryObject(statusComponent, ui.contentItem,
                {monsterZone: false, pendulumSide: 0, cardData: {code: 1, instance: 92, type: 0x1000001, lscale: 2, rscale: 8}})
            const scale = findChild(status, "fieldScale-92")
            verify(scale.visible);compare(scale.text, "2")
            compare(scale.color, Theme.link)
            status.pendulumSide = 1
            compare(scale.text, "8")
            compare(scale.color, Theme.opponent)
            status.pendulumSide = -1
            verify(!scale.visible)
            status.pendulumSide = 0
            status.cardData = Object.assign({}, status.cardData, {equipped: true})
            verify(!scale.visible)
        }
        function test_phaseButtonsStayOnField() {
            const board = createTemporaryObject(boardFixture, ui.contentItem)
            testSession.request = {serial: 89, message: 11, min: 1, max: 1, options: [
                {index: 4, phase: 8, label: "进入战斗阶段"}, {index: 5, phase: 512, label: "结束回合"}]}
            waitForRendering(board)
            const button = findChild(board.field, "phaseAction-4")
            verify(button !== null);compare(button.text, "战斗阶段")
            mouseClick(button);compare(testSession.answeredChoices, [4])
        }
        function test_phaseTouchReleaseAndDoubleClick() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            board.control.classic=true
            board.control.phaseName="主要阶段 1"
            board.field.phase=4
            board.field.live=true
            testSession.request={serial:86,message:11,options:[
                {index:9,phase:8,label:"进入战斗阶段"},{index:7,phase:512,label:"结束回合"}]}
            waitForRendering(board)
            const action=findChild(board.field,"phaseAction-9"),end=findChild(board.field,"phaseAction-7")
            compare(action.text,"战斗阶段");compare(end.text,"结束阶段")
            const plane=findChild(board.field,"duelPlane")
            for(const b of [action,end]){
                const center=b.mapToItem(plane,b.width/2,b.height/2)
                fuzzyCompare(center.y,360,0.01)
                fuzzyCompare(center.x,b===end?756:500,0.01)
                const strip=findChild(b,"phaseStrip")
                mouseMove(b,b.width/2,b.height/2)
                tryVerify(()=>strip.width>100)
                const spot=findChild(strip,"phaseHighlight")
                mouseMove(b,30,b.height/2)
                tryVerify(()=>Math.abs(spot.mapToItem(b,spot.width/2,0).x-30)<3)
                wait(230)
                fuzzyCompare(spot.mapToItem(b,spot.width/2,0).x,30,3,"鼠标不动时高光不能自行横扫")
                mouseMove(b,86,b.height/2)
                tryVerify(()=>Math.abs(spot.mapToItem(b,spot.width/2,0).x-86)<3)
                mousePress(b,b.width/2,b.height/2)
                tryVerify(()=>strip.width<80)
                mouseMove(b,-20,b.height/2)
                mouseRelease(b,-20,b.height/2)
                compare(testSession.answerCount,0)
            }
            mouseClick(action,9,10)
            compare(testSession.answeredChoices,[9])
            testSession.request={serial:87,message:10,options:[
                {index:5,phase:256,label:"进入主要阶段 2"},{index:3,phase:512,label:"结束回合"}]}
            const next=findChild(board.field,"phaseAction-5")
            compare(next.text,"主要阶段 2")
            mouseClick(next,9,10)
            compare(testSession.answerCount,1,"双击不能跳过战斗阶段")
            wait(320)
            mouseClick(next)
            compare(testSession.answeredChoices,[5])
            compare(testSession.answeredSerial,87)
        }
        function test_phaseButtonsHaveFixedCells_data() {
            return [
                {tag:"end-only",phases:[512]},
                {tag:"battle-end",phases:[8,512]},
                {tag:"main2-end",phases:[256,512]},
                {tag:"reordered",phases:[512,8]}
            ]
        }
        function test_currentPhaseStaysInLeftCell() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            board.field.live=true
            const indicator=findChild(board.field,"currentPhaseIndicator")
            const turn=findChild(indicator,"currentGameTurn")
            board.field.turn=4
            board.field.phase=4
            verify(!findChild(indicator,"phaseOwner"))
            for(const [player,tint] of [[0,"#96e7ff"],[1,"#ff9fb8"]]) {
                board.field.turnPlayer=player
                compare(turn.text,"第 4 回合")
                compare(String(turn.color),tint)
                compare(turn.horizontalAlignment,Text.AlignHCenter)
                compare(turn.width,indicator.width)
            }
            const plane=findChild(board.field,"duelPlane")
            for(const entry of [[1,"DP"],[2,"SP"],[4,"M1"],[8,"BP"],[16,"BP"],[32,"BP"],[64,"BP"],[128,"BP"],[256,"M2"],[512,"EP"]]) {
                board.field.phase=entry[0]
                compare(indicator.text,entry[1]);verify(indicator.visible)
                const center=indicator.mapToItem(plane,indicator.width/2,indicator.height/2)
                verify(Math.abs(center.x-244)<0.01 && Math.abs(center.y-360)<0.01)
                mouseClick(indicator)
                compare(testSession.answeredSerial,-1,"当前阶段仅展示，点击不提交响应")
            }
            board.field.phase=0;verify(!indicator.visible)
            board.field.phase=4;board.field.live=false;verify(!indicator.visible)
        }
        function test_phaseButtonsHaveFixedCells(data) {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const options=data.phases.map((phase,i)=>({index:7+i,phase:phase,label:"阶段"}))
            testSession.request={serial:90,message:11,min:1,max:1,options:options}
            waitForRendering(board)
            const plane=findChild(board.field,"duelPlane")
            for(const option of options) {
                const button=findChild(board.field,"phaseAction-"+option.index)
                verify(button!==null)
                compare(button.contentItem.lineCount,1)
                verify(button.contentItem.contentWidth<=button.contentItem.width && !button.contentItem.truncated)
                const center=button.mapToItem(plane,button.width/2,button.height/2)
                verify(Math.abs(center.x-(option.phase===512?756:500))<0.01,"EP 固定在右格，BP/M2 固定在中格并水平居中")
                verify(Math.abs(center.y-360)<0.01,"阶段按钮应在格子内垂直居中")
            }
            const end=options.find(o=>o.phase===512)
            mouseClick(findChild(board.field,"phaseAction-"+end.index))
            compare(testSession.answeredChoices,[end.index])
        }
        function test_endPhasePendingEffects() {
            const ctl=item("duelInteraction"), field=item("duelField")
            const bindings=[]
            function bind(target,property,value) {
                bindings.push(createTemporaryObject(temporaryBinding,ui.contentItem,{target,property,value}))
            }
            try {
                bind(ctl,"session",testSession)
                bind(ctl,"showSignal",true)
                bind(ctl,"phaseName","结束阶段")
                bind(field,"phase",512)
                bind(field,"live",true)
                const button=item("operationEffectsButton")
                const effect={index:2,code:89631139,instance:0,location:0,sequence:0,relativePlayer:0,
                    operationEffect:true,mandatoryEffect:true,action:"适用效果",description:"效果一"}
                const trigger={index:5,code:10045474,instance:33,location:16,relativePlayer:0,
                    mandatoryEffect:true,action:"发动效果"}
                const optional={index:7,instance:11,location:2,relativePlayer:0,action:"发动效果"}
                testSession.request={serial:3100,message:16,options:[effect,trigger,optional,
                    Object.assign({},effect,{index:9,description:"效果二"})]}
                tryCompare(button,"visible",true)
                compare(button.count,3)
                verify(!item("timingCue").visible && !item("chainQuestion").visible)
                verifyFieldCenter(button)
                compare(button.sources.map(o=>o.index),[2,5])
                if(captureDirectory){wait(150);grabImage(ui.contentItem).save(captureDirectory+"/ep-stack.png")}
                ui.width=1600;ui.height=900
                bind(ctl,"extraOccupied",false)
                waitForRendering(ui.contentItem)
                verifyFieldCenter(button)
                if(captureDirectory){wait(150);grabImage(ui.contentItem).save(captureDirectory+"/ep-wide.png")}
                mouseClick(button,12,button.height/2)
                tryCompare(ctl.gallery,"visible",true)
                verify(!button.visible)
                compare(ctl.gallery.entries.map(o=>o.index),[2,5])
                if(captureDirectory){wait(150);grabImage(ui.contentItem).save(captureDirectory+"/ep-list.png")}
                mouseClick(findChild(ctl.gallery,"galleryCard-2"),12,20,Qt.RightButton)
                verify(ctl.gallery.visible)
                mouseClick(item("duelStage"),36,50)
                tryCompare(button,"visible",true)
                ctl.cancelOrFinish()
                compare(testSession.answerCount,0)
                mouseClick(button)
                mouseClick(findChild(ctl.gallery,"galleryCard-2"))
                tryCompare(ctl.effectDialog,"opened",true)
                compare(ctl.effectDialog.pending.options.map(o=>o.index),[2,9])
                mouseClick(findChild(ctl.effectDialog.contentItem,"responseOption-1"))
                tryCompare(testSession,"answeredSerial",3100)
                compare(testSession.answeredChoices,[9])
                tryCompare(ctl.gallery,"visible",false)
                verify(!button.visible)
                const material={index:11,code:89631139,instance:42,location:128,action:"发动效果"}
                testSession.request={serial:3101,message:16,options:[trigger,optional,material]}
                tryCompare(button,"visible",true)
                compare(button.count,1)
                mouseClick(button)
                compare(ctl.gallery.entries.map(o=>o.index),[5,11])
                compare(ctl.gallery.sourceLabel(ctl.gallery.entries[1]),"可选")
                mouseClick(findChild(ctl.gallery,"galleryCard-5"))
                compare(testSession.answeredChoices,[5])
                tryCompare(ctl.gallery,"visible",false)
                testSession.request={serial:3102,message:16,options:[
                    Object.assign({},effect,{mandatoryEffect:false}),{index:3,decline:true}]}
                tryCompare(item("chainQuestion"),"visible",true)
                verify(!button.visible)
                mouseClick(item("chainYes"))
                tryCompare(button,"visible",true)
                mouseClick(button)
                tryCompare(ctl.gallery,"visible",true)
                testSession.request={serial:3103,message:11,options:[optional]}
                tryCompare(ctl.gallery,"visible",false)
                verify(!button.visible)
                compare(testSession.answerCount,2)

                // 入口限制展示张数，不能截断列表或改变响应索引。
                const many=[14558127,10045474,53129443,83764718].map((code,i)=>
                    Object.assign({},effect,{code,index:12+i,sequence:i}))
                testSession.request={serial:3104,message:16,options:many}
                tryCompare(button,"visible",true)
                compare(button.sources.length,3)
                for(let i=0;i<3;i++) {
                    const tile=findChild(button,"pendingEffectCard-"+i)
                    compare(tile.cardData.code,many[i].code)
                    verify(findChild(tile,"cardActivityLoader").active)
                    if(i>0) {
                        const prev=findChild(button,"pendingEffectCard-"+(i-1))
                        verify(prev.x<tile.x && prev.x+prev.width>tile.x)
                        compare(prev.y,tile.y)
                    }
                }
                mouseClick(button,button.width-12,button.height/2)
                tryCompare(ctl.gallery,"visible",true)
                compare(ctl.gallery.entries.map(o=>o.index),[12,13,14,15])
                mouseClick(findChild(ctl.gallery,"galleryCard-15"))
                compare(testSession.answeredChoices,[15])
                tryCompare(ctl.gallery,"visible",false)
            } finally {
                testSession.request=({})
                for(const binding of bindings)binding.destroy()
            }
        }
        function test_activationHintsFollowLegacyRequests() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const options=[
                {index:0,instance:11,location:2,relativePlayer:0,action:"发动效果"},
                {index:1,instance:22,location:4,relativePlayer:0,action:"发动效果"},
                {index:2,instance:33,location:16,relativePlayer:0,action:"发动效果"},
                {index:3,instance:44,location:8,relativePlayer:0,action:"适用效果",operationEffect:true},
                {index:4,instance:55,location:64,relativePlayer:0,action:"特殊召唤"},
                {index:5,instance:66,location:32,relativePlayer:1,action:"适用效果",operationEffect:true}
            ]
            for(const message of [10,11,16]) {
                testSession.request={serial:100+message,message:message,min:1,max:1,options:options}
                compare(board.control.activatable(11),message===16,"普通指令不能让手牌效果一直播放动画")
                compare(board.control.activatable(22),message===16)
                verify(!board.control.activatable(33),"墓地提示区域，不给每张卡播放光波")
                verify(!board.control.activatable(44),"适用效果不属于普通连锁候选")
                verify(board.control.selectable(11),"收紧动画不能改变卡片可操作性")
                verify(board.control.zoneActivatable(0,16),"墓地候选不在堆顶也应点亮区域")
                verify(board.control.zoneActivatable(0,64),"额外特殊召唤也提示区域")
                verify(!board.control.zoneActivatable(1,32))
                verify(!board.control.zoneActivatable(1,16),"不能点亮错误玩家的区域")
                verify(!board.control.zoneActivatable(0,2))
            }
            testSession.request={}
            verify(!board.control.activatable(11))
            verify(!board.control.zoneActivatable(0,16))
        }
        function test_timingClockKeepsSingleLinePosition() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const clock=findChild(board,"timingClock"),label=findChild(board,"timingEvent")
            const phase=findChild(board,"timingPhase")
            board.control.clockWidth=224
            function show(name,event,lines) {
                board.control.phaseName=name
                testSession.request={serial:1089,message:16,eventContext:event,options:[]}
                tryCompare(label,"text",event)
                // 字宽、缩放与 Column 重新布局可能分帧完成，等待最终的行数再检查位置。
                tryCompare(label,"maximumLineCount",lines)
                tryCompare(label,"lineCount",lines)
                waitForRendering(board)
                compare(label.lineCount,lines)
                verify(!label.truncated)
            }
            show("结束阶段","结束阶段中",1)
            const y=clock.y,h=label.height
            show("主要阶段 1","即将结束主要阶段",1)
            compare(label.height,h)
            compare(clock.y,y)
            verify(phase.visible)
            compare(label.verticalAlignment,Text.AlignBottom)
            // 离屏回退字体的汉字宽度可能只有标准字体的六成。
            show("主要阶段 1","对方从额外卡组特殊召唤两只以上怪兽成功时",2)
            tryVerify(()=>clock.y+clock.height===clock.parent.height-13)
        }
        function test_emptyTimingWaitsForContinue() {
            const ctl=item("duelInteraction"), cue=item("chainQuestion")
            createTemporaryObject(temporaryBinding,ui.contentItem,{target:ctl,property:"session",value:testSession})
            createTemporaryObject(temporaryBinding,ui.contentItem,{target:ctl,property:"showSignal",value:true})
            const question=item("chainQuestionText"), button=item("chainDecline")
            testSession.request={serial:1084,message:16,eventContext:"结束阶段中",options:[{index:0,decline:true}]}
            tryVerify(()=>cue.visible && button.visible && !item("chainYes").visible)
            compare(item("timingEvent").text,"结束阶段中")
            compare(question.text,"没有可以发动的效果")
            compare(button.text,"继续")
            waitForRendering(cue)
            verify(!question.truncated && question.lineCount===1)
            verifyCenterCue(cue)
            if(captureDirectory){wait(150);grabImage(ui.contentItem).save(captureDirectory+"/empty-timing.png")}
            mouseClick(button)
            tryCompare(testSession,"answeredChoices",[0])
            testSession.request={serial:1085,message:16,respondingToChain:true,options:[{index:0,decline:true}]}
            tryVerify(()=>cue.visible && !item("chainQuestionSource").visible)
            compare(question.text,"没有可以发动的效果")
        }
        function test_longChainKeepsEffectAndHint() {
            const ctl=item("duelInteraction"),cue=item("chainQuestion")
            createTemporaryObject(temporaryBinding,ui.contentItem,{target:ctl,property:"session",value:testSession})
            createTemporaryObject(temporaryBinding,ui.contentItem,{target:ctl,property:"showSignal",value:true})
            testSession.request={serial:1085,message:16,respondingToChain:true,
                options:[{index:0,decline:true}],responseLink:{number:3,player:0,code:46986414,location:4}}
            const source=item("chainQuestionSource"), question=item("chainQuestionText"), button=item("chainDecline")
            createTemporaryObject(temporaryBinding,ui.contentItem,{target:source,property:"text",value:"「"+"W".repeat(30)+"」的效果发动"})
            tryVerify(()=>cue.visible && source.lineCount>1)
            waitForRendering(cue)
            verifyCenterCue(cue)
            verify(!source.truncated && source.contentHeight<=source.height)
            compare(question.text,"没有可以发动的效果")
            const q=question.mapToItem(source,0,0)
            verify(q.x>=source.width || q.y>=source.height)
            verify(button.mapToItem(question,0,0).x>=question.width)
            verify(button.mapToItem(cue,0,button.height).y<cue.height)
        }
        function test_chainQuestionUsesOnlyThePromptSource() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const line=findChild(board,"chainSource"), question=findChild(board,"timingQuestion")
            const source=findChild(board,"chainSourceName"), rank=findChild(board,"chainSourceRank")
            const effect=findChild(board,"chainSourceEffect")
            const response={serial:1086,message:16,respondingToChain:true,
                options:[{index:0,instance:11,location:2,action:"发动效果"},{index:1,decline:true}],
                responseLink:{number:3,player:0,code:46986414,description:46986414*16,location:4}}
            testSession.request=response
            waitForRendering(board)
            verify(line.visible)
            compare(rank.text.trim(),"C3")
            compare(source.color,Qt.color(Theme.own))
            compare(rank.color,source.color)
            compare(effect.color,Qt.color(Theme.gold))
            verify(!line.split && source.lineCount===1 && !source.truncated)
            verify(effect.x>=source.x+source.width-1 && effect.y<source.height)
            compare(source.text,"「"+client.cardInfo(46986414).name+"」")
            compare(effect.text,"的②效果发动")
            verify(!question.visible && !question.text)
            const decline=findChild(board,"chainNo")
            verify(decline.mapToItem(line,0,0).y>=line.height+5)
            compare(decline.text,"不连锁")
            verify(!source.truncated)
            const shadow=findChild(board,"timingShadow")
            verify(!shadow.enabled && shadow.fadeWidth>0)
            verify(source.font.pixelSize>decline.font.pixelSize)
            const before=boundsOf(decline,board)
            tryCompare(shadow.transform[0],"xScale",1)
            compare(boundsOf(decline,board),before,"展开只作用于背景，按钮位置固定")
            verify(shadow.mapToItem(line,shadow.fadeWidth,0).x<=0)
            verify(shadow.mapToItem(line,shadow.width-shadow.fadeWidth,0).x>=line.width)
            testSession.request=Object.assign({},response,{serial:1087,
                responseLink:{number:1,player:1,code:46986414,description:100}})
            compare(rank.text,"")
            compare(source.color,Qt.color(Theme.opponent))
            compare(effect.color,Qt.color(Theme.gold))
            compare(effect.text,"的效果发动","无法定位时不能猜编号")
            // 模拟超过单行预算的卡名，不能把卡名最后一字或后引号挤到效果行。
            const longName=createTemporaryObject(temporaryBinding,ui.contentItem,{
                target:source,property:"text",value:"「"+"W".repeat(20)+"」"
            })
            try {
                tryCompare(line,"split",true)
                compare(effect.color,Qt.color(Theme.gold))
                verify(source.lineCount===1 && !source.truncated)
                verify(effect.y>=source.height && effect.lineCount===1 && !effect.truncated)
                fuzzyCompare(effect.x+effect.width/2,line.width/2,1)
                verify(decline.mapToItem(line,0,0).y>=line.height+5)
            } finally { longName.when=false }
            tryCompare(line,"split",false)
            testSession.request=Object.assign({},response,{serial:10870,responseLink:{number:1,player:1,code:0}})
            compare(source.text,"")
            compare(effect.text,"效果发动")
            compare(effect.color,Qt.color(Theme.opponent),"无卡名时仍需用颜色区分发动方")
            testSession.request=Object.assign({},response,{serial:1088,triggerChoice:true})
            verify(!line.visible)
            compare(question.text,"是否发动诱发效果？")
            compare(decline.text,"不发动")
            waitForRendering(board)
            verify(question.visible && !question.truncated && question.lineCount===1)
            if(captureDirectory) {
                tryCompare(shadow.transform[0],"xScale",1)
                grabImage(ui.contentItem).save(captureDirectory+"/trigger-question.png")
            }
            testSession.request=Object.assign({},response,{serial:1089,respondingToChain:false})
            verify(!line.visible)
            compare(question.text,"自由时点，是否发动效果？")
        }
        function test_chainCueHugsVisibleContent() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const cue=findChild(board,"timingCue"), label=findChild(board,"timingQuestion")
            const skip=findChild(board,"chainNo")
            const options=[{index:0,instance:11,location:2,action:"发动效果"},{index:1,decline:true}]
            testSession.request={serial:1090,message:16,options}
            waitForRendering(board)
            const openingWidth=cue.width
            compare(label.text,"自由时点，是否发动效果？")
            verify(Math.abs(openingWidth-Math.max(124,label.contentWidth+44))<3)
            testSession.request={serial:1091,message:16,respondingToChain:true,options}
            waitForRendering(board)
            compare(label.text,"有卡片效果发动")
            compare(skip.text,"不连锁")
            verify(findChild(skip,"rightClickHint").visible)
            verify(!skip.enabled && !skip.activeFocus)
            const chainWidth=cue.width
            verify(chainWidth<openingWidth && !label.truncated,"无卡名时按较短的事件文字收紧提示")
            verify(Math.abs(cue.width-Math.max(124,label.contentWidth+44))<3)
            verify(skip.mapToItem(cue,0,0).y>=label.mapToItem(cue,0,label.height).y+5)
            verify(skip.height>=30 && skip.width>=96,"右键提示尺寸 "+skip.width+" × "+skip.height)
            verify(cue.width>board.control.cellWidth)
            const openingHeight=cue.height
            board.control.extraOccupied=true
            waitForRendering(board)
            verify(Math.abs(cue.width-chainWidth)<3)
            compare(cue.height,openingHeight)
            verify(!label.truncated && !skip.truncated)
            compare(cue.x+cue.width/2,board.control.cueCenter.x)
            testSession.request={serial:1092,message:16,options:options.slice(0,1)}
            waitForRendering(board)
            verify(!skip.visible && !label.truncated)
            verify(Math.abs(cue.width-label.contentWidth-44)<3 && cue.width<openingWidth)
        }
        function test_chainCuePassesClicksToAdjacentCards() {
            // 测试牌桌中央是空格。禁用下层主牌桌，避免空格透出的另一张卡也弹出悬停提示。
            createTemporaryObject(temporaryBinding,ui.contentItem,{target:item("workspace"),property:"enabled",value:false})
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const field=board.field,control=board.control
            field.x=236;field.y=180;field.width=628;field.height=380
            control.cueCenter=field.presentationCenterFor(board)
            control.cellWidth=128*field.fitScale*field.depthScale(360)
            control.extraOccupied=true
            function monster(instance,sequence) {
                return Object.assign({},client.cardInfo(89631139),{instance,sequence,relativePlayer:0,
                    location:4,defensePosition:true,faceDown:false,empty:false,known:true})
            }
            const extra=[monster(970,5),monster(971,6)]
            const center=Object.assign(monster(972,2),{defensePosition:false})
            field.scene={extraMonsters:extra,ownMonsters:[{empty:true},{empty:true},center]}
            testSession.request={serial:1093,message:16,respondingToChain:true,options:[
                ...extra.concat(center).map((card,index)=>({index,instance:card.instance,location:4,relativePlayer:0,
                    sequence:card.sequence,action:"发动效果"})),{index:3,decline:true}]}
            waitForRendering(board)
            const cue=findChild(board,"timingCue")
            const shadow=findChild(board,"timingShadow")
            function checkDimmed() {
                tryCompare(cue,"opacity",0.48)
                tryVerify(()=>Math.abs(cue.opacity*shadow.opacity-0.16)<0.001)
                verify(cue.visible && !cue.enabled && !skip.enabled,"保留待响应提示并让出点击范围")
                compare(skip.text,"不连锁")
            }
            verify(cue.visible)
            const lower=findChild(field,"card-972")
            const firstPixel=lower.mapToItem(cue,lower.width/2,1)
            const skip=findChild(board,"chainNo")
            verify(skip.mapToItem(cue,0,skip.height).y<firstPixel.y)
            const middle=cue.mapToItem(board,cue.width/2,cue.height/2)
            for(const id of [970,971]) {
                const tile=findChild(field,"card-"+id)
                const pt=tile.mapToItem(board,tile.width/2,tile.height/2)
                mouseMove(board,pt.x,pt.y)
                checkDimmed()
                verify(tile.hovered,"卡片仍须收到悬停")
                compare(client.hoveredInstance,id)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/hover-extra-"+id+".png")
                mouseMove(board,middle.x,middle.y)
                tryCompare(cue,"opacity",1)
                tryCompare(shadow,"opacity",1)
                verify(cue.enabled && !skip.enabled)
            }
            for(const [x,y,instance] of [[8,cue.height/2,970],[cue.width-8,cue.height/2,971],
                                          [firstPixel.x,firstPixel.y,972]]) {
                const point=cue.mapToItem(board,x,y)
                const target=findChild(field,"card-"+instance)
                const local=board.mapToItem(target,Math.round(point.x),Math.round(point.y))
                verify(target.contains(local),"相邻卡片点击点须位于卡面内 "+instance+" / "+local)
                mouseClick(board,point.x,point.y)
                tryCompare(control.menu,"opened",true,5000,"点击实例 "+instance+" / "+point+" / "+local+" / "+client.hoveredInstance)
                compare(control.menuOptions[0].instance,instance)
                compare(testSession.answeredSerial,-1)
                checkDimmed()
                control.menu.close()
                tryCompare(control.menu,"visible",false)
                mouseMove(board,middle.x,middle.y)
                tryCompare(cue,"opacity",1)
            }
            // 将发动卡名正对场上的另一张卡，鼠标应穿过整行文字。
            testSession.request=Object.assign({},testSession.request,{
                responseLink:{number:2,player:1,code:46986414,description:46986414*16,location:4}})
            waitForRendering(board)
            const name=findChild(board,"chainSourceName")
            verify(name.visible && !name.enabled)
            const titleCenter=name.mapToItem(board,name.width/2,name.height/2)
            const cardCenter=lower.mapToItem(board,lower.width/2,lower.height/2)
            control.cueCenter=Qt.point(control.cueCenter.x+cardCenter.x-titleCenter.x,
                                       control.cueCenter.y+cardCenter.y-titleCenter.y)
            waitForRendering(board)
            mouseMove(name,name.width/2,name.height/2)
            tryVerify(()=>lower.hovered && client.hoveredInstance===972)
            checkDimmed()
            mouseClick(name,name.width/2,name.height/2)
            tryCompare(control.menu,"opened",true)
            compare(control.menuOptions[0].instance,972)
            compare(testSession.answeredSerial,-1)
            control.menu.close()
            tryCompare(control.menu,"visible",false)
            mouseMove(board,middle.x,middle.y)
            tryCompare(cue,"opacity",1)
            testSession.request=Object.assign({},testSession.request,{responseLink:null})
            // 缩小场地，让右键提示叠在卡面上，未经悬停直接左击也要点到卡。
            field.width=420;field.x=340
            control.cueCenter=field.presentationCenterFor(board)
            waitForRendering(board)
            const hit=Qt.point(3,3)
            verify(field.overCenterMonster(skip,hit))
            verify(!skip.enabled)
            const edge=skip.mapToItem(board,hit.x,hit.y)
            mouseClick(board,edge.x,edge.y)
            tryCompare(control.menu,"opened",true)
            compare(control.menuOptions[0].instance,970)
            compare(testSession.answeredSerial,-1)
            control.menu.close()
            tryCompare(control.menu,"visible",false)
            mouseMove(board,middle.x,middle.y)
            tryCompare(cue,"opacity",1)
            // 有隐藏候选卡时，只允许左键点击选卡。
            testSession.request={serial:1094,message:16,options:[
                {index:0,location:128,instance:973,action:"发动效果"},{index:1,decline:true}]}
            waitForRendering(board)
            const choices=findChild(board,"hiddenChainChoices")
            verify(choices.visible && skip.visible)
            verify(!choices.contentItem.truncated && !skip.truncated)
            verify(choices.mapToItem(skip,choices.width,0).x<0)
            mouseMove(lower,lower.width/2,lower.height/2)
            tryCompare(cue,"opacity",0.48)
            verify(!skip.enabled && !choices.enabled)
            mouseMove(board,middle.x,middle.y)
            tryCompare(cue,"opacity",1)
            compare(skip.text,"跳过")
            mouseClick(skip)
            compare(testSession.answerCount,0)
            verify(choices.enabled && !skip.enabled)
            mouseClick(skip,skip.width/2,skip.height/2,Qt.RightButton)
            tryCompare(cue,"visible",false)
            compare(testSession.answeredChoices,[1])
            compare(testSession.answerCount,1)
        }
        function test_tableDividerAndEdgeGlow() {
            const control=item("duelInteraction"), stage=item("duelStage"), reserve=item("centerOverlay")
            const right=item("activityPanel")
            const line=item("duelDivider"), rail=item("activeTurnRail"), root=item("workspace")
            const info=item("cardInformationPanel")
            const fixtures=[]
            for(const [property,value] of [["session",testSession],["showSignal",true],["waiting",false]])
                fixtures.push(createTemporaryObject(temporaryBinding,ui.contentItem,{target:control,property,value}))
            const previous=ui.appearance.light
            try {
                ui.appearance.light=true
                for(const [w,h] of [[1100,760],[2560,1377]]) {
                    ui.width=w;ui.height=h
                    waitForRendering(ui.contentItem)
                    verify(line.visible && !rail.visible)
                    const y=line.mapToItem(root,0,line.height/2).y
                    const left=info.mapToItem(root,info.width,0).x
                    fuzzyCompare(y,stage.mapToItem(root,0,stage.height-3).y,1)
                    verify(y>reserve.mapToItem(root,0,reserve.height).y)
                    fuzzyCompare(line.mapToItem(root,0,0).x,left,1)
                    fuzzyCompare(line.mapToItem(root,line.width,0).x,right.mapToItem(root,0,0).x,1)
                    fixtures[2].value=true
                    tryCompare(rail,"visible",true)
                    verify(!item("timingCue").visible && !item("chainQuestion").visible)
                    verify(line.visible && rail.mapToItem(root,0,0).y<10)
                    if(captureDirectory && w===1100)grabImage(ui.contentItem).save(captureDirectory+"/divider-wait.png")
                    fixtures[2].value=false
                    testSession.request={serial:w,message:16,options:[{index:0,location:2,instance:11}]}
                    tryCompare(rail,"visible",true)
                    fuzzyCompare(rail.mapToItem(root,0,rail.height/2).y,y,1)
                    const a=item("responseEdge-0"), b=item("responseEdge-1")
                    fuzzyCompare(a.mapToItem(root,0,0).x,left,1)
                    fuzzyCompare(b.mapToItem(root,0,0).x,right.mapToItem(root,0,0).x,1)
                    fuzzyCompare(a.mapToItem(root,0,0).y,0,1)
                    fuzzyCompare(b.mapToItem(root,0,0).y,y,1)
                    ui.appearance.light=false
                    verify(line.visible && rail.visible)
                    tryCompare(item("timingCue"),"visible",true)
                    ui.appearance.light=true
                    testSession.request=({})
                    tryCompare(item("timingCue"),"visible",false)
                }
            } finally {
                ui.appearance.light=previous
                for(const fixture of fixtures)fixture.destroy()
            }
        }
        function test_decorationLeavesActionSignalsVisible() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            testSession.request={serial:1079,message:16,options:[{index:0,instance:11,location:2,action:"发动效果"}]}
            const signal=findChild(board.control,"turnSignal")
            const sweep=findChild(signal,"turnRailSweep")
            const glow=findChild(findChild(board,"card-11"),"cardActivityLoader")
            const previous=ui.appearance.light
            try {
                ui.appearance.light=true
                tryCompare(sweep,"visible",true)
                ui.appearance.light=false
                verify(!sweep.visible && signal.visible && glow.active)
                ui.appearance.light=true
                verify(sweep.visible)
            } finally { ui.appearance.light=previous }
        }
        function test_chainSignalUsesRequestAndDeclinesOnce() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const original="对方发动了效果，是否进行连锁？"
            testSession.request={serial:1080,message:16,title:original,min:1,max:1,options:[
                {index:0,instance:11,location:2,action:"发动效果"},{index:1,decline:true,label:"不连锁"}]}
            const signalBar=findChild(board.control,"turnSignal")
            tryVerify(()=>signalBar.visible && signalBar.description.includes(original))
            const hint=findChild(board.control,"chainNo")
            const request=testSession.request
            for(const [i,change,text] of [[0,{},"不发动"],[1,{triggerChoice:true},"不发动"],
                    [2,{respondingToChain:true},"不连锁"],[3,{options:[request.options[1]]},"继续"]]) {
                testSession.request=Object.assign({},request,change,{serial:1080+i})
                waitForRendering(board)
                compare(hint.text,text)
                verify(hint.visible && !hint.enabled && findChild(hint,"rightClickHint").visible)
                mouseClick(hint)
                compare(testSession.answerCount,i,"左键不能跳过")
                mouseClick(hint,hint.width/2,hint.height/2,Qt.RightButton)
                compare(testSession.answeredSerial,1080+i)
                compare(testSession.answeredChoices,[1])
                compare(testSession.answerCount,i+1)
            }
            tryCompare(signalBar,"visible",false)
        }
        function test_effectQuestionKeepsLayoutWhileClosing() {
            const dialog=createTemporaryObject(responseComponent,ui.contentItem,{session:testSession})
            testSession.request={serial:1081,message:12,title:"是否发动这张卡的效果？",min:1,max:1,options:[{label:"是"},{label:"否"}]}
            tryCompare(dialog,"opened",true)
            const oldHeight=dialog.height
            compare(oldHeight,78,"短问题和答案共用一行")
            verify(!dialog.background.framed,"矮询问用无框光带")
            const yes=findChild(dialog.contentItem,"effectAnswer-0")
            const prompt=findChild(dialog.contentItem,"effectQuestionText")
            verify(yes.mapToItem(prompt,0,0).x>=prompt.width && prompt.lineCount===1)
            const position=boundsOf(yes,dialog.contentItem)
            try {
                testSession.error="操作未成功，请重试。".repeat(12)
                waitForRendering(ui.contentItem)
                compare(dialog.height,oldHeight)
                compare(boundsOf(yes,dialog.contentItem),position)
            } finally { testSession.error="" }
            testSession.answer(1081,[1])
            compare(dialog.title,"效果确认")
            compare(dialog.height,oldHeight,"关闭时不能突然变成默认窗口尺寸")
            tryCompare(dialog,"visible",false)
            testSession.request={serial:1082,message:12,effectCode:89631139,title:"很长的询问".repeat(180),
                min:1,max:1,options:[{label:"是"},{label:"否"}]}
            tryCompare(dialog,"opened",true)
            const scroll=findChild(dialog.contentItem,"effectQuestionScroll")
            verify(dialog.background.framed,"高询问保留圆角玻璃底板")
            verify(dialog.height>oldHeight && scroll.contentHeight>scroll.height,
                   [dialog.height,oldHeight,scroll.contentHeight,scroll.height].join(","))
            const action=findChild(dialog.contentItem,"effectAnswer-0")
            const before=boundsOf(action,dialog.contentItem)
            scroll.contentY=scroll.contentHeight-scroll.height
            const offset=scroll.contentY
            ui.requestActivate()
            tryCompare(ui,"active",true)
            verify(!findChild(dialog.contentItem,"viewFieldButton"))
            keyPress(Qt.Key_Space)
            verify(dialog.opened && dialog.visible)
            keyRelease(Qt.Key_Space)
            dialog.covered=true
            tryCompare(dialog,"visible",false)
            dialog.covered=false
            tryCompare(dialog,"opened",true)
            compare(scroll.contentY,offset)
            compare(boundsOf(action,dialog.contentItem),before)
            verify(action.mapToItem(scroll,0,0).y>=scroll.height)
            testSession.answer(1082,[1])
            tryCompare(dialog,"visible",false)
        }
        function test_chainShortcutUsesTheSameMenuAndBackSteps() {
            const ctl=item("duelInteraction"), cue=item("chainQuestion"), stage=item("duelStage")
            createTemporaryObject(temporaryBinding,ui.contentItem,{target:ctl,property:"session",value:testSession})
            createTemporaryObject(temporaryBinding,ui.contentItem,{target:ctl,property:"showSignal",value:true})
            const hand=item("ownHandRow"), card=findChild(hand,"card-13")
            const action={instance:13,location:2,relativePlayer:0,sequence:2,action:"发动效果"}
            testSession.request={serial:871,message:16,eventContext:"怪兽特殊召唤成功",options:[
                Object.assign({},action,{index:2}),Object.assign({},action,{index:5}),{index:6,decline:true}]}
            tryCompare(cue,"visible",true)
            mouseClick(findChild(hand,"card-11"))
            verify(cue.visible && !ctl.menu.visible)
            mouseClick(card)
            tryCompare(ctl.menu,"opened",true)
            verify(!cue.visible && !ctl.chainAsking)
            compare(ctl.menuOptions.length,1)
            mouseClick(findChild(ctl.menu.contentItem,"cardAction-2"))
            tryCompare(ctl.effectDialog,"opened",true)
            compare(ctl.effectDialog.pending.options.map(o=>o.index),[2,5])
            ctl.cancelOrFinish()
            tryCompare(ctl.menu,"opened",true)
            mouseClick(ctl.menu.contentItem,10,10,Qt.RightButton)
            verify(ctl.menu.opened)
            mouseClick(stage,40,220)
            tryCompare(ctl.menu,"visible",false)
            verify(!cue.visible && !ctl.chainAsking)
            mouseClick(stage,40,220,Qt.RightButton)
            tryCompare(cue,"visible",true)
            compare(testSession.answerCount,0)
            const fieldCard=item("card-42")
            testSession.request={serial:872,message:16,respondingToChain:true,options:[
                Object.assign({},action,{index:7,instance:42,location:4,sequence:1}),
                Object.assign({},action,{index:8,instance:0,location:128}),{index:9,decline:true}]}
            tryCompare(fieldCard,"activatable",true)
            verify(ctl.hiddenChoices)
            mouseClick(fieldCard)
            tryCompare(ctl.menu,"opened",true)
            verify(!ctl.gallery.visible && !ctl.chainAsking)
            compare(testSession.answerCount,0)
            mouseClick(findChild(ctl.menu.contentItem,"cardAction-7"))
            compare(testSession.answeredChoices,[7])
            compare(testSession.answerCount,1)
        }
        function test_chainQuestionReturnsToBoard() {
            const board = createTemporaryObject(boardFixture, ui.contentItem)
            const fallback = createTemporaryObject(responseComponent, ui.contentItem,
                {session: testSession, autoOpen: Qt.binding(() => !board.control.handlesRequest)})
            testSession.request = {serial: 80, message: 16, min: 1, max: 1, options: [
                {index: 0, instance: 11, location: 2, relativePlayer: 0, sequence: 0, action: "发动效果"},
                {index: 1, instance: 11, location: 2, relativePlayer: 0, sequence: 0, action: "发动效果", description: "第二个效果"},
                {index: 2, label: "不连锁", decline: true}
            ]}
            waitForRendering(board)
            verify(board.control.handlesRequest, "连锁不应进入通用选项列表")
            verify(!fallback.visible)
            const question = findChild(board.control, "chainQuestion")
            verify(!question.visible,"非经典模式保留场上直接响应")
            tryCompare(findChild(board.control,"chainNo"),"visible",true)
            const candidate=findChild(board,"card-11")
            verify(candidate.activatable,"确认是否连锁之前就应显示可发动提示")
            const glow=findChild(candidate,"cardActivityLoader")
            tryVerify(()=>glow.item!==null)
            const spread=glow.item.waveSpread
            wait(120);verify(glow.item.waveSpread!==spread,"可发动光波必须持续扩散")
            mouseClick(candidate)
            tryCompare(board.control.menu, "opened", true)
            compare(testSession.answeredSerial,-1,"点卡只打开动作菜单，选定效果后才可发送")
            compare(board.control.menuOptions.length, 1)
            mouseClick(findChild(board.control.menu.contentItem, "cardAction-0"))
            tryCompare(board.control.effectDialog,"opened",true)
            compare(testSession.answeredSerial,-1)
            mouseClick(findChild(board.control.effectDialog.contentItem,"responseOption-1"))
            compare(testSession.answeredSerial, 80)
            compare(testSession.answeredChoices, [1])
            tryVerify(()=>!candidate.activatable)
        }
        function test_fieldRotationRespectsZone() {
            const board = createTemporaryObject(boardFixture, ui.contentItem)
            let scene = Object.assign({}, client.scene)
            for(const zone of ["ownMonsters", "opponentMonsters", "ownSpells", "opponentSpells"])
                scene[zone] = scene[zone].map(c => Object.assign({}, c, {defensePosition: true}))
            board.field.scene = scene
            waitForRendering(board)
            for(const zone of ["ownMonsters", "opponentMonsters", "ownSpells", "opponentSpells"]) {
                const opponent = zone.indexOf("opponent") === 0
                const expected = (opponent ? 180 : 0) - (zone.indexOf("Monsters") >= 0 ? 90 : 0)
                for(const c of scene[zone]) if(c.instance && !c.empty)
                    compare(findChild(board.field, "card-" + c.instance).rotation, expected, zone)
            }
        }
        function test_opponentTooltipStaysBesideProjectedCard() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const data=board.field.scene.opponentMonsters.filter(c=>c.instance && !c.empty)[0]
            const card=findChild(board.field,"card-"+data.instance)
            mouseMove(card,card.width/2,card.height/2)
            const tip=card.hoverTip || card.ToolTip.toolTip
            tryCompare(tip,"opened",true)
            const corners=[[0,0],[card.width,0],[card.width,card.height],[0,card.height]].map(p=>card.mapToItem(board,p[0],p[1]))
            const rect={left:Math.min(...corners.map(p=>p.x)),right:Math.max(...corners.map(p=>p.x)),top:Math.min(...corners.map(p=>p.y)),bottom:Math.max(...corners.map(p=>p.y))}
            const pos=tip.contentItem.mapToItem(board,0,0)
            const gapX=Math.max(rect.left-pos.x-tip.contentItem.width,pos.x-rect.right,0)
            const gapY=Math.max(rect.top-pos.y-tip.contentItem.height,pos.y-rect.bottom,0)
            verify(Math.hypot(gapX,gapY)<=24,"提示框应紧邻透视后的卡片，距离="+Math.hypot(gapX,gapY))
        }
        function test_chainDeclineForcedAndReplacement() {
            const board = createTemporaryObject(boardFixture, ui.contentItem)
            const card = findChild(board, "card-11")
            const choices = [{index: 0, instance: 11, location: 2, relativePlayer: 0, sequence: 0, action: "发动效果"}]
            testSession.request = {serial: 81, message: 16, min: 1, max: 1,
                options: choices.concat([{index: 1, decline: true, label: "不连锁"}])}
            const decline=findChild(board.control,"chainNo")
            waitForRendering(board)
            tryCompare(decline,"visible",true)
            if(captureDirectory)grabImage(board).save(captureDirectory+"/optional.png")
            mouseClick(card);tryCompare(board.control.menu,"opened",true)
            mouseClick(board,50,520,Qt.RightButton)
            verify(board.control.menu.opened)
            mouseClick(board,50,520)
            tryCompare(board.control.menu,"visible",false)
            compare(testSession.answeredSerial,-1,"右键不关闭菜单，左键点外部收起也不回答询问")
            mouseClick(board,50,520,Qt.RightButton)
            compare(testSession.answeredChoices,[1]);compare(testSession.answerCount,1)
            testSession.request={serial:82,message:16,min:1,max:1,options:choices}
            waitForRendering(board)
            tryCompare(decline,"visible",false)
            compare(findChild(board,"timingQuestion").text,"发动必发效果")
            if(captureDirectory)grabImage(board).save(captureDirectory+"/forced.png")
            verify(board.control.selectable(11))
            mouseClick(board, 50, 520, Qt.RightButton)
            compare(testSession.answeredSerial, 81)
            mouseClick(card)
            tryCompare(board.control.menu, "opened", true)
            testSession.request = {serial: 83, message: 16, min: 1, max: 1,
                options: choices.concat([{index: 1, decline: true}])}
            tryCompare(decline, "visible", true)
            tryCompare(board.control.menu, "visible", false)
            verify(board.control.selectable(11),"新的连锁询问也应提前显示候选卡")
            compare(testSession.answeredSerial, 81)
        }
        function test_clickDoesNotLeaveFalseSelectionFrame() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const card=findChild(board,"card-11")
            mouseClick(card)
            compare(card.chosen,false)
            mouseClick(board,40,40)
            verify(!card.activeFocus)
            compare(card.background.border.color,card.edgeColor)
            compare(card.background.border.width,1)
        }
        function test_synchroDraftWaitsForCompleteGroup() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const control=board.control
            const cards=[970,971,972,973,974].map((instance,sequence)=>
                Object.assign({},client.cardInfo(89631139),{instance,sequence,relativePlayer:0,
                    location:4,faceDown:false,empty:false,known:true}))
            board.field.scene={ownMonsters:cards}
            const options=cards.slice(0,2).map((card,index)=>Object.assign({},card,{index}))
            testSession.request={serial:910,message:15,min:1,max:1,cancelable:true,materialHint:512,
                options,synchroPlans:[[970,972,973],[971,974]]}
            waitForRendering(board)
            const card=id=>findChild(board.field,"card-"+id)
            verify(card(970).selectable && card(972).selectable)
            mouseClick(card(972))
            verify(card(972).chosen && card(970).selectable && card(973).selectable)
            verify(!card(971).selectable && !card(974).selectable)
            mouseClick(card(970))
            verify(card(972).chosen && card(970).chosen)
            mouseClick(board,60,520,Qt.RightButton)
            verify(card(972).chosen && !card(970).chosen)
            mouseClick(card(973))
            mouseClick(card(972))
            verify(!card(972).chosen && card(973).chosen)
            mouseClick(card(973))
            compare(control.materialDraft,[])
            mouseClick(card(970))
            verify(card(970).chosen && card(972).selectable && !card(974).selectable)
            mouseClick(card(970))
            compare(control.materialDraft,[])
            mouseClick(card(970))
            mouseClick(card(972))
            verify(card(972).chosen)
            mouseClick(board,60,520,Qt.RightButton)
            compare(control.materialDraft,[970])
            mouseClick(card(973))
            mouseClick(card(971))
            compare(control.materialDraft,[971])
            verify(!card(970).chosen && card(974).selectable && !card(973).chosen)
            compare(testSession.answerCount,0)
            mouseClick(card(974))
            compare(testSession.answeredChoices,[971,974])
            compare(testSession.answerCount,1)
            // 换调整后，已选的非调整恰好能凑齐新的组合。
            testSession.request={serial:911,message:15,min:1,max:1,cancelable:true,materialHint:512,
                options,synchroPlans:[[970,972,973],[971,972]]}
            waitForRendering(board)
            mouseClick(card(972))
            mouseClick(card(970))
            mouseClick(card(971))
            compare(testSession.answeredChoices,[971,972])
            compare(testSession.answerCount,2)
            testSession.request={serial:912,message:15,min:1,max:1,cancelable:true,materialHint:512,
                options,synchroPlans:[[970,972,973],[971,974]]}
            waitForRendering(board)
            mouseClick(card(973))
            mouseClick(card(972))
            verify(card(973).chosen && card(972).chosen && card(970).selectable)
            compare(testSession.answerCount,2)
            mouseClick(card(970))
            compare(testSession.answeredChoices,[970,973,972])
            compare(testSession.answerCount,3)
        }
        function test_rightClickUndoesIncompleteCardsAndPlaces() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const control=board.control
            testSession.request={serial:909,message:15,min:2,max:2,cancelable:true,options:[
                {index:0,instance:11,location:2},{index:1,instance:12,location:2}]}
            waitForRendering(board)
            mouseClick(findChild(board,"card-11"))
            compare(control.selected,[0])
            mouseClick(board,60,520,Qt.RightButton)
            compare(control.selected,[])
            compare(testSession.answeredSerial,-1)
            mouseClick(board,60,520,Qt.RightButton)
            compare(testSession.answeredSerial,909)
            testSession.request={serial:910,message:24,min:3,max:3,cancelable:false,options:
                [0,1,2].map(i=>({index:i,relativePlayer:0,location:8,sequence:i}))}
            waitForRendering(board)
            control.activatePlace(0,8,2)
            control.activatePlace(0,8,0)
            mouseClick(board,60,520,Qt.RightButton)
            compare(control.selected,[2])
            compare(testSession.answeredSerial,909)
            control.activatePlace(0,8,1)
            control.activatePlace(0,8,0)
            compare(testSession.answeredChoices,[2,1,0])
        }
        function test_materialRightClickUndoesIncompleteSelection() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const control=board.control
            const options=[{index:0,instance:11,location:2},{index:1,instance:12,location:2}]
            testSession.request={serial:911,message:15,min:2,max:2,materialHint:513,cancelable:true,options}
            waitForRendering(board)
            mouseClick(findChild(board,"card-11"))
            mouseClick(board,60,520,Qt.RightButton)
            compare(control.selected,[])
            compare(testSession.answeredSerial,-1)
            const cancel=findChild(control,"directCancel")
            const icon=findChild(cancel,"rightClickHint")
            const question=findChild(control,"timingQuestion")
            for(const hint of [511,512,533]) {
                testSession.request={serial:hint,message:26,min:1,max:1,materialHint:hint,cancelable:true,options}
                waitForRendering(board)
                verify(icon.visible && cancel.rightClick)
                compare(question.text,hint===512?"选择同调素材":"选择素材")
                mouseClick(findChild(board,"card-11"))
                compare(testSession.answeredChoices,[0])
                // 连接的连续选择可能只在第一步给出素材提示。
                testSession.request={serial:hint+1,message:26,min:1,max:1,materialHint:hint===533?0:hint,cancelable:true,
                    title:hint===512?"请选择要作为同调素材的卡\n调整选择，完成后点击结束选择":"",
                    options:[{index:0,instance:12,location:2},{index:1,instance:11,location:2,alreadySelected:true}]}
                waitForRendering(board)
                verify(icon.visible && cancel.rightClickUndo)
                compare(question.text,hint===512?"请选择要作为同调素材的卡":"选择素材")
                verify(!findChild(control,"timingContext").visible)
                mouseClick(board,60,520,Qt.RightButton)
                compare(testSession.answeredSerial,hint+1)
                compare(testSession.answeredChoices,[1])
            }
        }
        function test_iterativeNonMaterialUndoKeepsQuestion() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const options=[{index:0,instance:11,location:2},{index:1,instance:12,location:2}]
            testSession.request={serial:639,message:26,min:1,max:1,options}
            waitForRendering(board)
            mouseClick(findChild(board,"card-11"))
            testSession.request={serial:640,message:26,min:1,max:1,finishable:true,cancelable:true,
                options:[Object.assign({},options[0],{alreadySelected:true}),options[1]]}
            waitForRendering(board)
            compare(findChild(board,"timingQuestion").text,"选择卡片")
            verify(!findChild(board,"directCancel").showMouse)
            mouseClick(board,60,520,Qt.RightButton)
            compare(testSession.answeredSerial,640)
            compare(testSession.answeredChoices,[0])
        }
        function test_mixedMaterialTray() {
            const ctl=item("duelInteraction"), tray=ctl.gallery
            const bind=createTemporaryObject(temporaryBinding,ui.contentItem,{target:ctl,property:"session",value:testSession})
            const options=[4,16,2,16].map((location,i)=>({location,relativePlayer:i===3 ? 1 : 0,
                index:10+i,instance:100+i,code:89631139,sequence:i}))
            try {
                testSession.request={serial:610,message:15,materialHint:511,min:1,max:3,title:"选择融合素材",options}
                tryCompare(tray,"visible",true)
                waitForRendering(tray)
                mouseClick(findChild(tray,"galleryCard-11"))
                compare(ctl.selected,[11])
                for (const width of [1100,1600]) {
                    ui.width=width
                    ui.height=Math.round(width*0.65)
                    waitForRendering(ui.contentItem)
                    const first=findChild(tray,"galleryCard-11")
                    const source=findChild(first.parent,"materialSource")
                    verify(source.visible && source.text==="我方墓地" && !source.truncated)
                    verify(source.mapToItem(tray,0,source.height).y<=tray.height)
                    verify(findChild(tray,"trayDivider").visible)
                    const confirm=findChild(tray,"trayPrimary")
                    verify(confirm.visible && confirm.enabled && !item("nearConfirm").visible)
                    verify(confirm.mapToItem(first,0,0).x>=first.width)
                    if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/mixed-material-"+width+".png")
                }
            } finally {tray.close();bind.when=false}
        }
        function verifyFlatCards(tray) {
            const rail=findChild(tray,"galleryGrid")
            const boxes=[]
            fuzzyCompare(rail.contentWidth,rail.width,0.01)
            for(const entry of tray.entries) {
                const tile=findChild(tray,"galleryCard-"+entry.index)
                const p=tile.mapToItem(rail.contentItem,0,0)
                const label=findChild(tile.parent,"materialSource")
                const bottom=label.visible ? label.mapToItem(rail.contentItem,0,label.height).y : p.y+tile.height
                verify(tile.width>0 && tile.height>0 && p.x>=0 && p.y>=0)
                verify(p.x+tile.width<=rail.width+0.01 && bottom<=rail.contentHeight+0.01)
                verify(!label.visible || (!label.truncated && label.width===tile.width))
                verify(tile.containmentMask.contains(Qt.point(tile.width-1,tile.height/2)))
                for(const b of boxes)
                    verify(b.right<p.x || p.x+tile.width<b.x || b.bottom<p.y || bottom<b.y,
                           "卡图及来源标签之间必须留空")
                boxes.push({x:p.x,y:p.y,right:p.x+tile.width,bottom})
            }
        }
        function test_flatMaterialCandidates() {
            const board=createTemporaryObject(boardFixture,ui.contentItem), ctl=board.control
            const tray=ctl.gallery, rail=findChild(tray,"galleryGrid")
            const options=[2,2,16,16,16,16,16,32,32].map((location,i)=>({
                location,relativePlayer:i===5 || i===6 ? 1 : 0,instance:8400+i,index:10+i,sequence:i,code:89631139}))
            const tile=i=>findChild(tray,"galleryCard-"+(10+i))
            testSession.request={serial:951,message:15,min:1,max:1,options}
            tryCompare(tray,"opened",true)
            waitForRendering(board)
            verifyFlatCards(tray)
            compare(tile(0).parent.y,tile(8).parent.y)
            board.width=900
            waitForRendering(board)
            verifyFlatCards(tray)
            verify(tile(0).parent.y<tile(8).parent.y)
            compare(rail.contentHeight,rail.height)
            mouseClick(tile(8),tile(8).width-3,30)
            compare(testSession.answeredChoices,[18])
            testSession.request={serial:952,message:15,materialHint:511,min:2,max:4,options}
            tryCompare(tray,"requestSerial",952)
            mouseClick(tile(1),10,30)
            const divider=findChild(tray,"trayDivider")
            const title=findChild(tray,"trayTitleDivider")
            verify(divider.visible && tile(1).parent.x+tile(1).width<divider.x)
            compare(divider.width,title.width)
            compare(divider.height,title.height)
            mouseClick(tile(3),10,30)
            compare(ctl.selected,[11,13])
            verifyFlatCards(tray)
            for(let i=0;i<9;++i)
                verify(i===1 || i===3 ? tile(i).parent.x+tile(i).width<divider.x : tile(i).parent.x>divider.x)
            ctl.cancelOrFinish()
            compare(ctl.selected,[11])
            verifyFlatCards(tray)
            ctl.cancelOrFinish()
            verify(!divider.visible)
            board.width=660
            waitForRendering(board)
            verifyFlatCards(tray)
            verify(rail.contentHeight>rail.height)
            rail.contentY=rail.contentHeight-rail.height
            mouseClick(tile(8))
            compare(ctl.selected,[18])
            verifyFlatCards(tray)
            rail.contentY=rail.contentHeight-rail.height
            waitForRendering(board)
            verify(tile(8).mapToItem(rail,0,0).y>=0,"浏览末行时左侧已选素材仍可撤回")
            mouseClick(tile(8))
            compare(ctl.selected,[])
        }
        function test_flatGalleryRequests() {
            const board=createTemporaryObject(boardFixture,ui.contentItem), ctl=board.control
            const tray=ctl.gallery, rail=findChild(tray,"galleryGrid")
            const options=Array.from({length:14},(_,index)=>({index,sequence:index,instance:5800+index,
                code:89631139,location:16,relativePlayer:0}))
            for(const message of [15,25,26,31,16]) {
                testSession.request={serial:960+message,message,min:1,max:14,
                    localOnly:message===31,revealedCards:message===31 ? options : [],
                    options:message===16 ? options.map(o=>Object.assign({},o,{operationEffect:true})) : options}
                if(message===16)ctl.openPendingEffects()
                tryCompare(tray,"visible",true)
                waitForRendering(board)
                compare(tray.entries.length,14)
                verifyFlatCards(tray)
                compare(rail.contentHeight,rail.height)
                verify(findChild(tray,"galleryCard-13").parent.y>findChild(tray,"galleryCard-0").parent.y)
            }
        }
        function test_materialGroupsAndSources() {
            const board=createTemporaryObject(boardFixture,ui.contentItem), ctl=board.control
            const tray=ctl.gallery
            const options=[4,16,2,16].map((location,i)=>({location,relativePlayer:i===3 ? 1 : 0,
                index:10+i,instance:100+i,code:89631139,sequence:i}))
            const tile=i=>findChild(tray,"galleryCard-"+i)
            const label=i=>findChild(tile(i).parent,"materialSource")
            const divider=findChild(tray,"trayDivider")
            const order=()=>[10,11,12,13].sort((a,b)=>tile(a).parent.x-tile(b).parent.x)
            testSession.request={serial:611,message:15,materialHint:511,min:1,max:3,title:"选择融合素材",options}
            tryCompare(tray,"opened",true)
            waitForRendering(board)
            verify(!divider.visible && label(10).visible)
            compare([10,11,12,13].map(i=>label(i).text),["我方场上","我方墓地","我方手牌","对方墓地"])
            mouseClick(tile(13))
            mouseClick(tile(11))
            compare(order(),[13,11,10,12])
            verify(divider.visible && tile(11).parent.x+tile(11).width<divider.x && divider.x<tile(10).parent.x)
            compare(label(13).text,"对方墓地")
            verify(label(13).color!==label(11).color && !label(13).truncated)
            verify(!findChild(board,"nearConfirm").visible && findChild(tray,"trayPrimary").enabled)
            if(captureDirectory){waitForRendering(board);grabImage(tray).save(captureDirectory+"/material-groups.png")}
            ctl.cancelOrFinish()
            compare(order(),[13,10,11,12])
            mouseClick(tile(13))
            compare(order(),[10,11,12,13])
            verify(!divider.visible)
            testSession.request={serial:612,message:26,min:1,max:1,materialHint:511,options}
            tryCompare(tray,"requestSerial",612)
            mouseClick(tile(11))
            compare(testSession.answeredChoices,[11])
            const next=[options[0],options[2],options[3],Object.assign({},options[1],{alreadySelected:true,index:27})]
            testSession.request={serial:613,message:26,min:1,max:1,finishable:true,options:next}
            tryCompare(tray,"requestSerial",613)
            verify(tile(27).chosen && tile(27).parent.x<divider.x && divider.x<tile(10).parent.x)
            compare(label(27).text,"我方墓地")
            compare(ctl.undoPick.index,27)
            verify(!findChild(board,"nearConfirm").visible && findChild(tray,"trayPrimary").enabled)
            mouseClick(tile(27))
            compare(testSession.answeredChoices,[27])
        }
        function test_iterativeMaterialsCanUnselectAndFinishAutomatically() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            testSession.request={serial:101,message:26,min:1,max:1,finishable:true,cancelable:true,options:[
                {index:0,instance:11,location:2,alreadySelected:true},
                {index:1,instance:12,location:2,alreadySelected:false}]}
            waitForRendering(board)
            compare(testSession.answeredSerial,-1)
            const selected=findChild(board,"card-11")
            mouseClick(board,60,520,Qt.RightButton)
            compare(testSession.answeredSerial,-1,"右键不能替玩家结束选择")
            const outline=findChild(selected,"cardSelectionOutline")
            verify(selected.chosen && outline.visible)
            compare(outline.border.width,3.2*selected.markerScale)
            compare(outline.border.color,Theme.selected)
            verify(outline.x+outline.border.width<=0 && outline.width>=selected.width+2*outline.border.width)
            compare(selected.background.border.width,1)
            mouseClick(selected)
            compare(testSession.answeredChoices,[0],"点击已选素材应发回撤选，而非忽略")
            testSession.request={serial:102,message:26,min:1,max:1,finishable:true,cancelable:true,options:[
                {index:0,instance:12,location:2,alreadySelected:true}]}
            tryCompare(testSession,"answeredSerial",102)
            compare(testSession.answeredChoices,[],"服务端允许结束且没有可追加素材时自动结束")
        }
        function test_boardCardMenuAndSameNameInstances() {
            const board = createTemporaryObject(boardFixture, ui.contentItem)
            const fallback = createTemporaryObject(responseComponent, ui.contentItem,
                {session: testSession, autoOpen: Qt.binding(() => !board.control.handlesRequest)})
            testSession.request = {serial: 60, message: 11, min: 1, max: 1, options: [
                {index: 0, instance: 12, location: 2, relativePlayer: 0, sequence: 1, action: "通常召唤", code: 89631139},
                {index: 1, instance: 11, location: 2, relativePlayer: 0, sequence: 0, action: "通常召唤", code: 89631139},
                {index: 2, label: "结束回合"}
            ]}
            waitForRendering(board)
            verify(!fallback.visible, "主要阶段不应自动弹出全部操作列表")
            const card = findChild(board, "card-11")
            verify(card !== null)
            mouseMove(card, card.width / 2, card.height / 2)
            tryVerify(()=>client.detail.code===89631139)
            compare(client.selectedCount, 0)
            mouseClick(card)
            tryCompare(board.control.menu, "opened", true)
            compare(board.control.menuOptions.length, 1)
            compare(board.control.menuOptions[0].index, 1)
            compare(testSession.answeredSerial, -1)
            // 右键不关闭菜单，左键点外部收起。两者都不能选中另一个同名实例。
            mouseClick(board, 50, 520, Qt.RightButton)
            verify(board.control.menu.opened)
            compare(testSession.answeredSerial, -1)
            mouseClick(board, 50, 520, Qt.LeftButton)
            tryCompare(board.control.menu, "visible", false)
            compare(testSession.answeredSerial, -1)
            mouseClick(card)
            tryCompare(board.control.menu, "opened", true)
            const command = findChild(board.control.menu.contentItem, "cardAction-1")
            verify(command !== null)
            verify(command.width > 0 && command.height > 0, "菜单项没有可点击尺寸：" + command.width + "×" + command.height)
            compare(board.control.menuSerial, 60)
            mouseClick(command)
            compare(testSession.answeredSerial, 60)
            compare(testSession.answeredChoices, [1])
        }
        function test_graveSelectionAutomaticallyShowsCandidates() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            testSession.request={serial:901,message:15,title:"请选择要特殊召唤的卡片",min:1,max:1,mode:"cards",
                options:[{index:0,instance:700,code:89631139,relativePlayer:0,location:16,label:"候选一"},
                         {index:1,instance:701,code:46986414,relativePlayer:0,location:16,label:"候选二"}]}
            tryCompare(board.control.gallery,"opened",true,1000)
            compare(board.control.galleryOptions.length,2)
            mouseClick(findChild(board.control.gallery.contentItem,"galleryCard-1"))
            compare(testSession.answeredSerial,901)
            compare(testSession.answeredChoices,[1])
        }
        function test_commandOrderMatchesLegacy() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            testSession.request={serial:910,message:11,min:1,max:1,options:[
                {index:0,instance:11,action:"通常召唤"},{index:1,instance:11,action:"特殊召唤"},
                {index:2,instance:11,action:"改变表示"},{index:3,instance:11,action:"盖放怪兽"},
                {index:4,instance:11,action:"盖放魔陷"},{index:5,instance:11,action:"发动效果"}]}
            wait(50)
            board.control.activateCard(11,findChild(board,"card-11"))
            tryCompare(board.control.menu,"opened",true)
            compare(board.control.menuOptions.map(o=>o.index),[5,0,1,3,4,2])
            mouseClick(findChild(board.control.menu.contentItem,"cardAction-5"))
            compare(testSession.answeredChoices,[5])
        }
        function test_menuPlacementDoesNotDependOnPreviousCard() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            testSession.request={serial:911,message:11,min:1,max:1,options:[
                {index:0,instance:11,action:"通常召唤"},{index:1,instance:12,action:"通常召唤"},
                {index:2,instance:12,action:"盖放怪兽"},{index:3,instance:12,action:"发动效果",description:"较长的效果说明用于检查换行后的菜单高度与定位保持一致"}]}
            wait(50)
            board.control.activateCard(11,findChild(board,"card-11"));tryCompare(board.control.menu,"opened",true)
            board.control.menu.close();tryCompare(board.control.menu,"visible",false)
            board.control.activateCard(12,findChild(board,"card-12"));tryCompare(board.control.menu,"opened",true)
            const first=Qt.point(board.control.menu.x,board.control.menu.y)
            board.control.menu.close();tryCompare(board.control.menu,"visible",false)
            board.control.activateCard(12,findChild(board,"card-12"));tryCompare(board.control.menu,"opened",true)
            compare(board.control.menu.x,first.x);compare(board.control.menu.y,first.y)
        }
        function test_rightClickDeclinesEffectOutsideDialog() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            testSession.request={serial:912,message:12,min:1,max:1,options:[{label:"是"},{label:"否"}]}
            mouseClick(board,40,400,Qt.RightButton)
            compare(testSession.answeredSerial,912);compare(testSession.answeredChoices,[1])
        }
        function test_rightClickEffectEveryDialogArea_data() {
            return [{tag:"title",where:"title"},{tag:"content",where:"content"},{tag:"yes",where:"yes"},{tag:"no",where:"no"}]
        }
        function test_rightClickEffectEveryDialogArea(data) {
            testSession.request={serial:955,message:12,title:"是否发动效果？",min:1,max:1,options:[{label:"是"},{label:"否"}]}
            const dialog=createTemporaryObject(responseComponent,ui.contentItem,{session:testSession})
            tryCompare(dialog,"opened",true)
            if(data.where==="title")mouseClick(dialog.header,20,dialog.header.height/2,Qt.RightButton)
            else if(data.where==="content")mouseClick(dialog.contentItem,15,20,Qt.RightButton)
            else mouseClick(findChild(dialog.contentItem,"effectAnswer-"+(data.where==="yes"?0:1)),15,15,Qt.RightButton)
            compare(testSession.answeredSerial,955);compare(testSession.answeredChoices,[1])
            compare(testSession.answerCount,1)
        }
        function test_selectionGalleryLocations_data() {
            const cases=[]
            for(const message of [15,26]) for(const location of [1,16,32,64,132])
                cases.push({tag:message+"-"+location,message:message,location:location,expected:true})
            for(const location of [2,4,8])cases.push({tag:"field-"+location,message:15,location:location,expected:false})
            cases.push({tag:"sum-grave",message:23,location:16,expected:true})
            cases.push({tag:"idle-grave",message:11,location:16,expected:false})
            return cases
        }
        function test_selectionGalleryLocations(data) {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            testSession.request={serial:902,message:data.message,min:1,max:1,mode:"cards",
                options:[{index:0,instance:700,code:89631139,relativePlayer:0,location:data.location,sequence:0},
                         {index:1,instance:42,code:46986414,relativePlayer:0,location:4,sequence:1}]}
            if(data.expected) {
                tryCompare(board.control.gallery,"opened",true)
                compare(board.control.galleryOptions.length,2,"混合区域时也应列出全部候选")
                verify(findChild(board.control.gallery.contentItem,"galleryCard-0")!==null)
                verify(findChild(board.control.gallery.contentItem,"galleryCard-1")!==null)
            } else {
                wait(50)
                compare(board.control.gallery.visible,false,"普通指令和场上选卡保留原交互")
            }
        }
        function test_fieldTriggerAtSource() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const monster={instance:991,code:89631139,known:true,location:4,defensePosition:true,
                image:client.cardInfo(89631139).image}
            board.field.scene={ownMonsters:[monster,Object.assign({},monster,{instance:992})],
                opponentSpecialSpells:[{instance:993,location:8,known:true,code:83764718}]}
            const tile=id=>findChild(board.field,"card-"+id)
            const ask=(serial,id)=>{testSession.request={serial,message:12,highlightInstance:id,
                effectName:"测试卡",effectDescription:221,options:[{label:"是"},{label:"否"}]}}
            ask(801,991)
            waitForRendering(board)
            mouseClick(tile(992))
            compare(testSession.answerCount,0)
            verify(!findChild(tile(991),"fieldTrigger"))
            verify(!board.control.menu.visible)
            if(captureDirectory) {
                tryCompare(tile(991),"artworkReady",true)
                waitForRendering(board)
                grabImage(board.field).save(captureDirectory+"/trigger-defense.png")
            }
            mousePress(tile(991))
            ask(802,991)
            mouseRelease(tile(991))
            compare(testSession.answerCount,0)
            verify(!board.control.menu.visible)
            mouseClick(tile(991))
            tryCompare(board.control.menu,"opened",true)
            compare(testSession.answerCount,0)
            const activate=findChild(board.control.menu.contentItem,"cardAction-0")
            compare(activate.actionText,"发动效果")
            mouseClick(activate)
            compare(testSession.answeredSerial,802)
            compare(testSession.answeredChoices,[0])
            tryCompare(board.control.menu,"visible",false)
            const changed=Object.assign({},monster,{defensePosition:false,type:1,baseRace:1,currentRace:2,race:"魔法师"})
            board.field.scene=Object.assign({},board.field.scene,{ownMonsters:[changed]})
            ask(806,991)
            waitForRendering(board)
            verify(!findChild(tile(991),"fieldTrigger"))
            verify(findChild(board.field,"fieldChangesBadge-991").visible)
            ask(803,993)
            verify(!findChild(tile(993),"fieldTrigger"))
            mouseClick(tile(993),12,12)
            tryCompare(board.control.menu,"opened",true)
            compare(testSession.answerCount,1)
            mouseClick(findChild(board.control.menu.contentItem,"cardAction-0"))
            tryCompare(board.control.menu,"visible",false)
            compare(testSession.answeredSerial,803)
            compare(testSession.answerCount,2)
            ask(804,991)
            mouseClick(tile(991),20,20,Qt.RightButton)
            compare(testSession.answeredSerial,804)
            compare(testSession.answeredChoices,[1])
            ask(805,991)
            testSession.request=Object.assign({},testSession.request,{effectDescription:1234})
            tryVerify(()=>!findChild(tile(991),"fieldTrigger"))
            mouseClick(tile(991))
            compare(testSession.answerCount,3)
            tryCompare(board.control.menu,"opened",true)
            mouseClick(board,50,80)
        }
        function test_centeredPositionFollowsZone() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const options=[{index:7,position:4,label:"表侧守备",code:89631139},
                           {index:3,position:1,label:"表侧攻击",code:89631139}]
            for(const [p,s] of [[0,0],[1,0],[0,5],[1,5]]) {
                testSession.request={serial:811,message:18,min:1,max:1,options:[{index:0,relativePlayer:p,location:4,sequence:s}]}
                waitForRendering(board)
                const cell=findChild(board,s===5?"fieldSlot-extra-"+p:"fieldSlot-"+p+"-4-"+s)
                mouseClick(cell)
                compare(testSession.answeredSerial,811)
                testSession.request={serial:812,message:19,mode:"position",options:options}
                waitForRendering(board)
                const menu=findChild(board,"positionChoices")
                verify(menu.visible && !findChild(cell,"diagonalChoice"))
                const attack=findChild(board,"positionArt-1"),defense=findChild(board,"positionArt-4")
                tryCompare(attack,"artworkReady",true)
                tryCompare(defense,"artworkReady",true)
                compare(attack.rotation,0)
                compare(defense.rotation,-90)
                compare(attack.cardData.code,89631139)
                compare(defense.cardData.code,89631139)
                for(const [w,h] of [[710,360],[900,440]]) {
                    board.field.width=w;board.field.height=h
                    waitForRendering(board)
                    fuzzyCompare(menu.x+menu.width/2,menu.parent.width/2,1)
                    fuzzyCompare(menu.y+menu.height/2,menu.parent.height/2,1)
                    const left=findChild(menu,"positionChoice-1"),right=findChild(menu,"positionChoice-4")
                    verify(left.width>=140 && left.height===72 && menu.height===86 && left.x+left.width<right.x)
                    mouseMove(left,left.width/2,left.height/2)
                    tryCompare(board.control,"positionPreview",left)
                    mouseMove(right,right.width/2,right.height/2)
                    tryCompare(board.control,"positionPreview",right)
                    mousePress(left,24,28)
                    mouseMove(right,24,28)
                    mouseRelease(right,24,28)
                    compare(testSession.answeredSerial,811)
                    }
                    const choice=findChild(menu,p?"positionChoice-4":"positionChoice-1")
                    mouseClick(choice,choice.width/2,s===5?choice.height-18:choice.height/2)
                compare(testSession.answeredSerial,812)
                compare(testSession.answeredChoices,[p?7:3])
                compare(board.control.lastZone,null)
                tryCompare(menu,"visible",false)
            }
        }
        function test_zoneDoubleClickDoesNotChoosePosition() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const cell=findChild(board,"fieldSlot-0-4-0")
            testSession.request={serial:813,message:18,min:1,max:1,
                options:[{index:0,relativePlayer:0,location:4,sequence:0,label:"我方怪兽区"}]}
            waitForRendering(board)
            // 第一击放开时立即返回表示形式，第二击已经命中新的控件。
            function reply() {
                if(testSession.request.serial===undefined && testSession.answeredSerial===813)
                    testSession.request={serial:814,message:19,mode:"position",options:[
                        {index:0,position:1,label:"表侧攻击",code:89631139},
                        {index:1,position:4,label:"表侧守备",code:89631139}]}
            }
            testSession.requestChanged.connect(reply)
            try {
                mouseDoubleClickSequence(cell,29,39)
            } finally {
                testSession.requestChanged.disconnect(reply)
            }
            compare(testSession.answerCount,1)
            compare(testSession.request.serial,814)
            verify(!findChild(cell,"diagonalChoice"))
            tryCompare(findChild(board,"positionChoices"),"visible",true)
            mouseClick(findChild(board,"positionChoice-4"))
            compare(testSession.answeredSerial,814)
            compare(testSession.answeredChoices,[1])
        }
        function test_positionCoverAndRequestChange() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const options=[{index:0,position:1,label:"表侧攻击",code:89631139},
                           {index:1,position:8,label:"里侧守备",code:89631139}]
            board.control.lastZone={player:0,location:4,sequence:2}
            testSession.request={serial:815,message:19,mode:"position",options:options}
            waitForRendering(board)
            const defend=()=>findChild(board,"positionChoice-8")
            const cover=findChild(board,"positionArt-8")
            verify(cover.concealed && !cover.cardData.image)
            const count=testSession.answerCount
            mousePress(defend(),defend().width/2,defend().height/2)
            verify(defend().pressed)
            testSession.request={serial:816,message:19,mode:"position",options:options}
            mouseRelease(board,14,14)
            compare(testSession.answerCount,count)
            mouseClick(defend(),defend().width/2,defend().height/2)
            compare(testSession.answeredSerial,816)
            compare(testSession.answeredChoices,[1])
            testSession.request={serial:817,message:19,mode:"position",options:options}
            waitForRendering(board)
            verify(!findChild(board,"diagonalChoice"))
            verify(findChild(board,"positionChoices").visible)
            mouseClick(findChild(board,"positionChoice-1"))
            compare(testSession.answeredSerial,817)
        }
        function test_positionChoiceAvailability() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const ctl=board.control
            const attack={index:0,position:1,label:"表侧攻击",code:89631139}
            const defend={index:1,position:4,label:"表侧守备",code:89631139}
            const set={index:2,position:8,label:"里侧守备",code:89631139}
            ctl.lastZone={player:0,location:4,sequence:1}
            testSession.request={serial:820,message:19,mode:"position",options:[attack,defend]}
            waitForRendering(board)
            verify(!findChild(board,"fieldSlot-0-4-1").modelData.empty)
            verify(!findChild(board,"diagonalChoice") && findChild(board,"positionChoices").visible)
            ctl.lastZone={player:0,location:4,sequence:0}
            const menu=findChild(board,"positionChoices")
            tryCompare(menu,"visible",true)
            ctl.browseZone(0,64)
            tryCompare(ctl.pileView,"opened",true)
            tryCompare(menu,"visible",false)
            ctl.pileView.close()
            tryCompare(menu,"visible",true)
            compare(testSession.request.serial,820)
            testSession.request={serial:821,message:19,mode:"position",options:[defend,set]}
            waitForRendering(board)
            verify(!findChild(board,"diagonalChoice"))
            verify(findChild(board,"positionChoice-4").visible && findChild(board,"positionChoice-8").visible)
            mouseClick(findChild(board,"positionChoice-8"))
            compare(testSession.answeredChoices,[2])
            compare(testSession.answeredSerial,821)
        }
        function test_positionDockPreviewsChosenZone() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const dock=Qt.createQmlObject('import QtQuick; Item { x:60; y:594; width:980; height:166; z:100 }',board)
            board.control.responseHost=dock
            const positions=[{index:0,position:1,label:"表侧攻击",code:89631139},
                             {index:1,position:4,label:"表侧守备",code:89631139},
                             {index:2,position:8,label:"里侧守备",code:89631139}]
            for (const [p,s] of [[0,0],[1,0],[0,5]]) {
                testSession.request={serial:800,message:18,min:1,max:1,options:[{index:0,relativePlayer:p,location:4,sequence:s}]}
                waitForRendering(board)
                const cell=findChild(board,s===5?"fieldSlot-extra-0":"fieldSlot-"+p+"-4-"+s)
                mouseClick(cell)
                compare(testSession.answeredSerial,800)
                wait(20)
                testSession.request={serial:802,message:19,mode:"position",min:1,max:1,options:positions}
                waitForRendering(board)
                const defend=findChild(board,"positionChoice-4")
                verify(!!defend && defend.visible)
                verify(cell.border.width>0)
                const menu=findChild(board,"positionChoices")
                compare(menu.parent,dock)
                compare(menu.x+menu.width/2,dock.width/2)
                verify(menu.y>=0 && menu.y+menu.height<=dock.height)
                const origin=menu.mapToItem(board,0,0)
                for (const button of [findChild(board,"positionChoice-1"),defend]) {
                    const card=findChild(button,"positionArt-"+button.modelData.position)
                    tryCompare(card,"artworkReady",true)
                    compare(card.cardData.code,89631139)
                    compare(card.rotation,button===defend ? -90 : 0)
                    compare(card.height,56)
                    verify(button.width>=card.height+80 && button.height>card.height)
                    mouseMove(button,button.width/2,button.height/2)
                    tryCompare(board.control,"positionPreview",button)
                    compare(testSession.answeredSerial,800)
                    if(cell.modelData.empty) {
                        const ghost=findChild(cell,"positionPreview")
                        verify(ghost && !ghost.enabled)
                        compare(ghost.rotation,(p ? 180 : 0)+card.rotation)
                        compare(ghost.cardData.code,89631139)
                    }
                }
                mouseMove(board,12,12)
                tryCompare(board.control,"positionPreview",null)
                board.field.width=710
                board.field.height=360
                waitForRendering(board)
                compare(menu.mapToItem(board,0,0),origin)
                mouseClick(defend,defend.width/2,p===1 ? defend.height-10 : defend.height/2)
                compare(testSession.answeredSerial,802)
                compare(testSession.answeredChoices,[1])
                board.field.width=900
                board.field.height=440
                testSession.request={serial:804,message:19,mode:"position",options:positions}
                waitForRendering(board)
                verify(board.control.handlesRequest && menu.visible)
                compare(board.control.lastZone,null,"独立询问不能复用上一次的落点")
                mouseClick(findChild(board,"positionChoice-1"))
                compare(testSession.answeredSerial,804)
            }
        }
        function test_faceDownPositionUsesCover() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            testSession.request={serial:805,message:19,mode:"position",options:
                [1,2,4,8].map((position,index)=>({index,position,code:89631139,
                    label:["表侧攻击","里侧攻击","表侧守备","里侧守备"][index]}))}
            board.control.lastZone={player:0,location:4,sequence:2}
            waitForRendering(board)
            for(const pos of [2,8]) {
                const card=findChild(board,"positionArt-"+pos)
                verify(card.visible && card.concealed && !card.cardData.image)
                compare(card.rotation,pos===8 ? -90 : 0)
            }
            mouseClick(findChild(board,"positionChoice-8"))
            compare(testSession.answeredSerial,805)
            compare(testSession.answeredChoices,[3])
        }
        function test_boardPlacementAndExtraDeckGallery() {
            const board = createTemporaryObject(boardFixture, ui.contentItem)
            testSession.request = {serial: 61, message: 18, mode: "places", min: 1, max: 1, options: [
                {index: 0, relativePlayer: 1, location: 4, sequence: 0}
            ]}
            waitForRendering(board)
            const left = findChild(board, "fieldSlot-1-4-4")
            const right = findChild(board, "fieldSlot-1-4-0")
            verify(right.x > left.x, "对方 0 号区域应在右侧")
            mouseClick(left)
            compare(testSession.answeredSerial, -1)
            mouseClick(right)
            compare(testSession.answeredSerial, 61)
            compare(testSession.answeredChoices, [0])
            const extra=client.scene.ownExtra.slice()
            extra[3]=Object.assign({},client.cardInfo(10045474),{instance:503,known:true,faceDown:true})
            board.field.scene=Object.assign({},client.scene,{ownExtra:extra})
            testSession.request = {serial: 62, message: 11, min: 1, max: 1, options: [
                {index: 7, relativePlayer: 0, location: 64, sequence: 3, code: 10045474, action: "特殊召唤", label: "测试额外卡"}
            ]}
            waitForRendering(board)
            mouseClick(findChild(board, "pile-0-64"))
            tryCompare(board.control.pileView, "opened", true)
            const card = findChild(board.control.pileView.contentItem, "extraDeckCard-3")
            verify(card !== null)
            tryCompare(card, "artworkReady", true)
            verify(card.activatable && !card.effectActive,"可特殊召唤的卡片与正在发动的卡片状态独立")
            mouseClick(card)
            compare(testSession.answeredSerial, 62)
            compare(testSession.answeredChoices, [7])
        }
        function verifyExtraGrid(tray) {
            const rail=findChild(tray,"galleryGrid")
            compare(rail.contentX,0)
            compare(rail.contentWidth,rail.width)
            if(tray.entries.length<=30)fuzzyCompare(rail.contentHeight,rail.height,0.01)
            const tile=i=>findChild(tray,"extraDeckCard-"+tray.entries[i].sequence)
            const first=tile(0)
            const gap=(a,b)=>Math.max(Geometry.handGap,first.width*(a && b ? 18 : a || b ? 12 : 0)/80)
            const rowLit=start=>tray.entries.slice(start,start+10).some(e=>e.actions.length)
            const origin=first.mapToItem(rail,0,0)
            let x=origin.x, y=origin.y
            verify(origin.x>=0 && origin.y>=0)
            for(let i=0;i<tray.entries.length;++i) {
                const card=tile(i), p=card.mapToItem(rail,0,0)
                verify(card.visible && card.width>0)
                fuzzyCompare(card.width/card.height,177/254,0.001)
                if (i%10) x+=first.width+gap(tile(i-1).activatable,card.activatable)
                else if (i) {
                    x=origin.x
                    y+=first.height+gap(rowLit(i-10),rowLit(i))
                }
                fuzzyCompare(p.x,x,0.01)
                fuzzyCompare(p.y,y,0.01)
                verify(p.x+card.width<=rail.width && p.y+card.height<=rail.contentHeight)
                verify(card.containmentMask.contains(Qt.point(card.width-1,card.height/2)))
                verify(!card.containmentMask.contains(Qt.point(card.width+1,card.height/2)))
                compare(findChild(card,"extraFaceUp").visible,card.cardData.faceDown===false)
            }
        }
        function test_extraDeckOverflow() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            board.control.handCardHeight=116
            const tray=board.control.pileView, rail=findChild(tray,"galleryGrid")
            for(const count of [10,11,18,20,21,31]) {
                const cards=Array.from({length:count},(_,i)=>Object.assign({},client.cardInfo(89631139),
                    {instance:600+i,sequence:i,known:true,faceDown:i<15,location:64,relativePlayer:0}))
                board.field.scene={ownExtra:cards}
                board.control.activateZone(0,64)
                tryCompare(tray,"opened",true)
                waitForRendering(board)
                compare(tray.entries.length,count)
                verifyExtraGrid(tray)
                compare(tray.entries[0].sequence,count>15 ? 15 : 0)
                if(count>30) {
                    verify(rail.contentHeight>rail.height)
                    tray.position(614)
                    const last=findChild(tray,"extraDeckCard-14")
                    verify(rail.contentY>0 && last.mapToItem(rail,0,last.height).y<=rail.height)
                }
                tray.close()
            }
        }
        function test_extraDeckFitsWithChain() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const ctl=board.control
            const cards=Array.from({length:15},(_,i)=>Object.assign({},client.cardInfo(89631139),
                {instance:600+i,sequence:i,known:true,faceDown:true,location:64,relativePlayer:0}))
            board.field.scene={ownExtra:cards}
            ctl.handCardHeight=116
            ctl.activateZone(0,64)
            tryCompare(ctl.pileView,"opened",true)
            for(const width of [1100,820,680,1100]) {
                board.width=width
                ctl.chainInset=width===1100 ? 0 : 164
                waitForRendering(board)
                verifyExtraGrid(ctl.pileView)
                const mid=findChild(ctl.pileView,"extraDeckCard-9")
                const next=findChild(ctl.pileView,"extraDeckCard-10")
                mouseMove(mid,mid.width/2,mid.height/2)
                tryVerify(()=>mid.hovered && mid.parent.z>next.parent.z)
                mouseMove(next,next.width/2,next.height/2)
                tryVerify(()=>next.hovered && !mid.hovered && next.parent.z>mid.parent.z)
            }
            ctl.pileView.close()
            board.width=820
            ctl.chainInset=164
            testSession.request={serial:409,message:15,min:1,max:1,options:cards.map((card,index)=>Object.assign({},card,{index}))}
            tryCompare(ctl.gallery,"opened",true)
            waitForRendering(board)
            verifyFlatCards(ctl.gallery)
            const rail=findChild(ctl.gallery,"galleryGrid")
            compare(rail.contentHeight,rail.height)
            const tile=i=>findChild(ctl.gallery,"galleryCard-"+i).parent
            compare(tile(0).y,tile(9).y)
            compare(tile(0).x,tile(10).x)
            fuzzyCompare(tile(1).x-tile(0).x-tile(0).width,Geometry.handGap,0.01)
            fuzzyCompare(tile(10).y-tile(0).y-tile(0).height,Geometry.handGap,0.01)
            mouseClick(findChild(ctl.gallery,"galleryCard-14"))
            compare(testSession.answeredChoices,[14])
            compare(testSession.answeredSerial,409)
        }
        function test_extraDeckSpacingByWave() {
            const board=createTemporaryObject(boardFixture,ui.contentItem), ctl=board.control
            ctl.handCardHeight=116
            const cards=Array.from({length:35},(_,i)=>Object.assign({},client.cardInfo(89631139),
                {instance:700+i,sequence:i,known:true,faceDown:true,location:64,relativePlayer:0}))
            board.field.scene={ownExtra:cards}
            const tray=ctl.pileView
            let width=0
            for(const count of [0,1,4,12,35]) {
                testSession.request={serial:810+count,message:11,options:cards.slice(0,count).map((c,index)=>
                    ({index,instance:c.instance,relativePlayer:0,location:64,sequence:index,action:"特殊召唤"}))}
                ctl.activateZone(0,64)
                tryCompare(tray,"visible",true)
                waitForRendering(board)
                verifyExtraGrid(tray)
                if(width)fuzzyCompare(tray.tileWidth,width,0.01,"发光状态不改变卡图尺寸")
                width=tray.tileWidth
                const rail=findChild(tray,"galleryGrid")
                tray.position(734)
                const last=findChild(tray,"extraDeckCard-34")
                verify(rail.contentY>0 && last.mapToItem(rail,0,last.height).y<=rail.height)
                tray.close()
            }
        }
        function test_extraDeckThreeGroupsWithChain() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const ctl=board.control, tray=ctl.pileView, markers=item("chainMarkers")
            ctl.chainMarkers=markers
            ctl.handCardHeight=116
            const cards=Array.from({length:15},(_,i)=>Object.assign({},client.cardInfo(89631139),
                {instance:610+i,sequence:i,known:true,faceDown:i>2,location:64,relativePlayer:0}))
            board.field.scene={ownExtra:cards}
            const chain=createTemporaryObject(temporaryBinding,ui.contentItem,{target:markers,property:"links",
                value:[{number:1,traceInstance:612,instance:612,player:0,code:cards[2].code,targets:[611]}]})
            try {
                testSession.request={serial:668,message:11,options:[{index:26,instance:619,relativePlayer:0,
                    location:64,sequence:9,action:"特殊召唤"},
                    {index:17,instance:611,relativePlayer:0,location:64,sequence:1,action:"发动效果"}]}
                waitForRendering(board)
                mouseClick(findChild(board,"pile-0-64"))
                tryCompare(tray,"visible",true)
                compare(tray.entries.slice(0,4).map(e=>e.sequence),[1,2,9,0])
                compare(tray.entries.slice(0,4).map(e=>e.group),[0,0,1,2])
                for(const w of [1100,820,680,1100]) {
                    board.width=w
                    ctl.chainInset=w===1100 ? 0 : 164
                    waitForRendering(board)
                    const first=findChild(tray,"extraDeckCard-1"), second=findChild(tray,"extraDeckCard-2")
                    verify(first.activatable && !second.activatable)
                    verify(second.parent.x>first.parent.x+first.width,"连锁组内也不遮挡可操作卡")
                    verify(!findChild(tray,"trayChainDivider").visible && !findChild(tray,"trayDivider").visible)
                    verifyExtraGrid(tray)
                }
                mouseClick(findChild(tray,"extraDeckCard-9"))
                compare(testSession.answeredChoices,[26])
            } finally {
                chain.when=false
                tray.close()
            }
        }
        function test_extraDeckGroupsPrioritizeActions() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            board.width=1140
            const cards=Array.from({length:15},(_,i)=>Object.assign({},client.cardInfo(89631139),
                {instance:600+i,known:true,faceDown:i>=3}))
            board.field.scene={ownExtra:cards}
            const popup=board.control.pileView
            const pile=findChild(board,"pile-0-64")
            const option=(index,i,action)=>({index,instance:600+i,relativePlayer:0,location:64,sequence:i,action})
            testSession.request={serial:77,message:11,options:[option(9,7,"特殊召唤"),option(5,2,"发动效果"),
                option(21,7,"发动效果"),Object.assign(option(4,0,"特殊召唤"),{relativePlayer:1})]}
            waitForRendering(board)
            mouseClick(pile);tryCompare(popup,"opened",true)
            const tile=i=>findChild(popup.contentItem,"extraDeckCard-"+i)
            const place=i=>tile(i).mapToItem(popup.contentItem,0,0)
            compare(popup.title,"我方额外卡组")
            compare(popup.entries.map(e=>e.sequence),[2,7,0,1,3,4,5,6,8,9,10,11,12,13,14])
            verifyExtraGrid(popup)
            const divider=findChild(popup,"trayDivider")
            verify(!divider.visible)
            verify(place(2).x<place(0).x && place(7).y===place(0).y && place(7).x<place(3).x)
            verify(place(14).y+tile(14).height<=popup.availableHeight,"十五张卡在两排内同时可见")
            verify(tile(2).enabled && tile(7).enabled && tile(2).activatable && tile(7).activatable)
            compare(tile(7).contentItem.opacity,1,"可操作的里侧卡也显示完整亮度")
            compare(tile(7).backOpacity,0)
            for (const card of [tile(2),tile(7)]) {
                verify(findChild(card,"cardActivityLoader").active)
                verify(findChild(card,"waveTimeline").running)
            }
            verify(!findChild(tile(0),"cardActivityLoader").active)
            fuzzyCompare(place(7).x-place(2).x-tile(2).width,tile(2).width*18/80,0.01)
            fuzzyCompare(place(0).x-place(7).x-tile(7).width,Math.max(Geometry.handGap,tile(7).width*12/80),0.01)
            fuzzyCompare(place(1).x-place(0).x-tile(0).width,Geometry.handGap,0.01)
            mouseClick(popup.contentItem,(place(2).x+tile(2).width+place(7).x)/2,place(2).y+tile(2).height/2)
            verify(!board.control.menu.opened && testSession.answerCount===0)
            verify(findChild(popup,"galleryGrid").clip && tile(2).containmentMask,"底栏统一裁剪，悬停不改变点击范围")
            verify(!tile(0).activatable && tile(0).opacity===1 && tile(0).contentItem.opacity===1 && !tile(0).effectActive && !tile(0).activatable)
            mouseClick(tile(0));compare(testSession.answerCount,0)
            mouseClick(tile(7));tryCompare(board.control.menu,"opened",true)
            mouseClick(findChild(board.control.menu.contentItem,"cardAction-21"))
            compare(testSession.answeredSerial,77);compare(testSession.answeredChoices,[21])
            tryCompare(popup,"visible",false)
            board.field.scene={ownExtra:cards.slice(3)}
            mouseClick(pile);tryCompare(popup,"opened",true)
            verify(!divider.visible && popup.entries.every(e=>e.card.faceDown))
            compare(popup.title,"我方额外卡组")
            verify(!tile(0).activatable);mouseClick(tile(0));compare(testSession.answerCount,1)
            testSession.request={serial:78,message:11,options:[option(6,5,"发动效果")]}
            tryCompare(popup,"visible",false)
            compare(testSession.answerCount,1)
        }
        function test_extraDeckWavesAndGroupHitArea() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            board.control.handCardHeight=116
            const cards=Array.from({length:15},(_,i)=>Object.assign({},client.cardInfo(89631139),
                {instance:600+i,known:true,faceDown:i!==0 && i!==8}))
            board.field.scene={ownExtra:cards}
            testSession.request={serial:78,message:11,options:Array.from({length:8},(_,i)=>
                ({index:40+i,instance:600+i,relativePlayer:0,location:64,sequence:i,
                    action:i===0?"发动效果":"特殊召唤"}))}
            const popup=board.control.pileView
            board.control.activateZone(0,64)
            tryCompare(popup,"opened",true)
            const tile=i=>findChild(popup.contentItem,"extraDeckCard-"+i)
            const rail=findChild(popup,"galleryGrid")
            const pos=i=>tile(i).mapToItem(rail,0,0)
            tryVerify(()=>tile(0).artworkReady && tile(7).artworkReady && tile(8).artworkReady)
            for(const width of [680,1280,1100]) {
                board.width=width
                board.control.chainInset=width===680 ? 164 : 0
                waitForRendering(board)
                verifyExtraGrid(popup)
                for(let i=0;i<15;++i)compare(findChild(tile(i),"cardActivityLoader").active,i<8)
            }
            // 固定透明边缘背后的底色，避免手牌动画影响像素对照。
            popup.background=Qt.createQmlObject('import QtQuick; Rectangle { color: "#14213a" }',popup)
            mouseMove(board,20,20)
            tryVerify(()=>[0,7,8].every(i=>!tile(i).hovered && tile(i).artworkReady))
            function waveFrame(progress) {
                for(const i of [0,7]) {
                    const activity=findChild(tile(i),"cardActivityLoader").item
                    findChild(activity,"waveTimeline").stop()
                    activity.waveProgress=progress
                }
                waitForRendering(ui.contentItem)
                return grabImage(ui.contentItem)
            }
            const frame=waveFrame(0)
            if(captureDirectory)frame.save(captureDirectory+"/extra-deck-waves.png")
            const scale=ui.screen.devicePixelRatio
            function pixel(image,card,x,y) {
                const p=card.mapToItem(ui.contentItem,x,y)
                return image.pixel(Math.round(p.x*scale),Math.round(p.y*scale))
            }
            function gold(image,card,y) {
                for(let d=-2;d<=1;d+=0.5) {
                    const c=pixel(image,card,10,y+d)
                    if(c.r>0.72 && c.g>0.6 && c.g-c.b>0.17)return true
                }
                return false
            }
            function greenRim(image,card,level) {
                for(const d of [2,3,4]) {
                    const c=pixel(image,card,card.width*d/100,card.height*level)
                    if(c.g>0.6 && c.g-c.r>0.28 && c.g-c.b>0.08)return true
                }
                return false
            }
            const later=waveFrame(0.25)
            for(const card of [tile(0),tile(7),tile(8),tile(9)]) {
                for(const image of [frame,later]) {
                    compare(greenRim(image,card,0.85),!card.cardData.faceDown,"绿框只表示表侧，独立于可操作状态")
                    verify(!greenRim(image,card,0.16),"卡名两侧保留原始卡框")
                }
            }
            for(const card of [tile(0),tile(7),tile(8)]) {
                for(const y of [0,card.height]) {
                    compare(gold(frame,card,y),card.activatable)
                    compare(gold(later,card,y),card.activatable)
                    const outside=y===0 ? -1 : 1
                    const changed=[4,5,6,7,8,9,10].some(d=>
                        Math.abs(pixel(later,card,10,y+outside*d).r-pixel(frame,card,10,y+outside*d).r)>0.02)
                    compare(changed,card.activatable,card.objectName+" 仅可操作卡有扩散波纹")
                }
            }
            const y=pos(7).y
            mouseMove(tile(7),tile(7).width-3,40)
            tryVerify(()=>tile(7).hovered)
            compare(pos(7).y,y)
            mouseClick(tile(7),tile(7).width-3,40)
            compare(testSession.answeredChoices,[47])
        }
        function test_centerTrayCoversPileCounts() {
            const ctl=item("duelInteraction"),field=item("duelField")
            const layer=field.counterLayer
            verify(!!layer)
            const floating=item("pileFloatingCount-0-32"),badge=item("pileCountBadge-0-32")
            verify(floating.visible && badge.floating)
            try {
                ctl.browseZone(0,64)
                tryCompare(ctl.pileView,"visible",true)
                compare(field.counterLayer,null)
                verify(!floating.visible && badge.visible && !badge.floating)
                compare(badge.opacity,1)
                verify(item("pileCountBadge-0-1").visible)
            } finally { ctl.pileView.close() }
            compare(field.counterLayer,layer)
            verify(floating.visible && badge.floating)
        }
        function test_extraDeckChainKeepsOriginalResponseIndex() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const cards=[601,602].map(instance=>Object.assign({},client.cardInfo(89631139),
                {instance,known:true,faceDown:false}))
            board.field.scene={ownExtra:cards}
            testSession.request={serial:79,message:16,options:[
                {index:12,instance:602,relativePlayer:0,location:64,sequence:1,action:"发动效果"},
                {index:13,decline:true,label:"不连锁"}]}
            tryCompare(findChild(board.control,"chainNo"),"visible",true)
            compare(testSession.answeredSerial,-1)
            waitForRendering(board)
            const popup=board.control.pileView
            mouseClick(findChild(board,"pile-0-64"))
            tryCompare(popup,"opened",true)
            verify(popup.entries.every(e=>!e.card.faceDown))
            compare(popup.title,"我方额外卡组")
            compare(popup.entries.map(e=>e.sequence),[1,0])
            mouseClick(findChild(popup.contentItem,"extraDeckCard-1"))
            compare(testSession.answerCount,0)
            tryCompare(board.control.menu,"opened",true)
            mouseClick(findChild(board.control.menu.contentItem,"cardAction-12"))
            compare(testSession.answeredChoices,[12])
            compare(testSession.answeredSerial,79)
            tryCompare(popup,"visible",false)
        }
        function test_placeHighlightsUseOneColorAndStroke() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            testSession.request={serial:96,message:18,mode:"places",min:2,max:2,options:[
                {index:0,relativePlayer:0,location:4,sequence:0},
                {index:1,relativePlayer:0,location:4,sequence:5},
                {index:2,relativePlayer:0,location:8,sequence:5}]}
            waitForRendering(board)
            const slots=["fieldSlot-0-4-0","fieldSlot-extra-0","fieldSlot-0-8-5"].map(n=>findChild(board,n))
            for(const slot of slots) {
                verify(slot!==null && slot.pick>=0)
                const outline=slot.children.find(c=>c.phase!==undefined && c.accent!==undefined)
                verify(outline!==undefined && outline.visible)
                compare(slot.border.width,0,"未选格子不能叠加另一层实线")
                compare(outline.accent,Theme.available,"可用区域使用统一黄色")
                compare(outline.lineWidth,2.5)
            }
            board.control.activatePlace(0,4,0)
            const chosen=slots[0],outline=chosen.children.find(c=>c.phase!==undefined && c.accent!==undefined)
            verify(chosen.picked);verify(!outline.visible)
            compare(chosen.border.color,Theme.available);compare(chosen.border.width,2.5)
        }
        function test_directSelectionActionsStayOffShelf() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const control=board.control
            verify(!findChild(control,"expandGallery"))
            const options=[{index:3,instance:42,location:4},{index:5,instance:53,location:8,sequence:2}]
            testSession.request={serial:601,message:15,min:1,max:2,cancelable:true,options}
            const confirm=findChild(control,"directConfirm"), cancel=findChild(control,"directCancel")
            tryCompare(cancel,"visible",true)
            verify(findChild(control,"timingShadow").visible && cancel.rightClick)
            verify(!confirm.visible && !control.gallery.visible)
            mouseClick(findChild(board,"card-42"))
            tryCompare(confirm,"visible",true)
            verify(!confirm.rightClick && !cancel.rightClick && cancel.rightClickUndo)
            verify(!control.gallery.visible)
            mouseClick(confirm)
            compare(testSession.answeredSerial,601)
            compare(testSession.answeredChoices,[3])
            testSession.request={serial:602,message:26,min:1,max:1,finishable:true,cancelable:true,options}
            tryCompare(cancel,"text","完成")
            verify(!confirm.visible)
            mouseClick(cancel)
            compare(testSession.answeredSerial,602)
            compare(testSession.answeredChoices,[])
        }
        function test_boardMaterialSelectionAndRequestReplacement() {
            const board = createTemporaryObject(boardFixture, ui.contentItem)
            testSession.request = {serial: 63, message: 15, mode: "cards", min: 1, max: 2, cancelable: true, options: [
                {index: 0, instance: 42, location: 4, code: 89631139}, {index: 1, instance: 53, location: 8, sequence: 2, code: 10045474}
            ]}
            waitForRendering(board)
            mouseClick(findChild(board, "card-42"))
            compare(board.control.selected, [0])
            compare(testSession.answeredSerial, -1)
            mouseClick(board, 50, 520, Qt.RightButton)
            compare(testSession.answeredSerial, -1)
            compare(board.control.selected, [])
            mouseClick(findChild(board, "card-42"))
            const nearby=findChild(board,"nearConfirm")
            verify(!!nearby && nearby.visible)
            const card=findChild(board,"card-42")
            const center=card.mapToItem(board,card.width/2,card.height/2)
            const point=nearby.mapToItem(board,nearby.width/2,nearby.height/2)
            verify(Math.hypot(center.x-point.x,center.y-point.y)<95)
            mouseClick(nearby)
            compare(testSession.answeredSerial, 63)
            compare(testSession.answeredChoices, [0])
            testSession.request = {serial: 64, message: 26, mode: "cards", min: 1, max: 1, cancelable: true, options: [
                {index: 1, instance: 53, location: 8, sequence: 2, code: 10045474, alreadySelected: true}
            ]}
            waitForRendering(board)
            compare(board.control.selected, [])
            verify(board.control.chosen(53))
            mouseClick(findChild(board, "card-53"))
            compare(testSession.answeredSerial, 64)
            compare(testSession.answeredChoices, [1])
        }
        function test_effectButtonPinsDuelDetail() {
            const panel=item("cardInformationPanel"), first=item("card-42"), other=item("card-13")
            mouseMove(first,first.width/2,first.height/2)
            mouseClick(first,first.width/2,first.height/2,Qt.MiddleButton)
            verify(!ui.pinnedDetail)
            tryVerify(()=>panel.card.code===89631139)
            const lock=item("detailLock")
            verify(lock.visible && lock.enabled)
            mouseClick(lock)
            verify(lock.checked)
            mouseMove(other,other.width/2,other.height/2)
            tryVerify(()=>client.detail.code===14558127)
            compare(panel.card.code,89631139)
            compare(lock.text,"解锁")
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/pinned.png")
            mouseClick(other,other.width/2,other.height/2,Qt.MiddleButton)
            compare(panel.card.code,89631139)
            mouseClick(lock)
            compare(panel.card.code,14558127)
            verify(!lock.checked)
        }
        function test_duelSettingsPreserveSelection() {
            ui.requestActivate()
            tryCompare(ui, "active", true)
            const entry = item("duelSettings"), dialog = item("appearanceDialog")
            const tab = i => findChild(dialog.contentItem, "settingsTab-" + i)
            const counts = findChild(dialog.contentItem, "showPileCounts")
            const original = ui.appearance.showPileCounts
            const lock = item("detailLock"), search = item("searchButton")
            verify(entry.visible && entry.enabled)
            verify(lock.x + lock.width <= search.x && search.x + search.width <= entry.x)
            verify(entry.x + entry.width <= entry.parent.width + 1)
            mouseClick(item("beginSelectionButton"))
            mouseClick(item("card-11"))
            compare(client.selectedCount, 1)
            try {
                mouseClick(entry)
                tryCompare(dialog, "opened", true)
                compare(dialog.title, "对局设置")
                verify(tab(4).checked && !tab(1).visible && !tab(2).visible)
                verify(dialog.x >= 0 && dialog.x + dialog.width <= dialog.parent.width)
                verify(dialog.y >= 0 && dialog.y + dialog.height <= dialog.parent.height)
                const tabs = [0,5,6,4,3].map(tab)
                for (let i = 1; i < tabs.length; ++i) {
                    compare(tabs[i].x, tabs[0].x)
                    verify(tabs[i - 1].y + tabs[i - 1].height <= tabs[i].y)
                }
                verify(tab(4).mapToItem(counts, tab(4).width, 0).x <= 0)
                if (captureDirectory) grabImage(ui.contentItem).save(captureDirectory + "/duel-settings.png")
                mouseClick(counts)
                compare(ui.appearance.showPileCounts, !original)
                verify(counts.followTrack)
                mouseClick(counts)
                tryCompare(counts, "progress", original ? 1 : 0)
                mouseClick(counts)
                compare(ui.appearance.showPileCounts, !original)
                for (const i of [0, 5, 6, 3]) {
                    verify(tab(i).visible)
                    mouseClick(tab(i))
                    tryCompare(tab(i), "checked", true)
                    waitForRendering(dialog.contentItem)
                }
                mouseClick(dialog.contentItem, 10, 10, Qt.RightButton)
                verify(dialog.opened)
                mouseClick(ui.contentItem,8,8,Qt.RightButton)
                verify(dialog.opened)
                mouseClick(ui.contentItem,8,8)
                tryCompare(dialog, "visible", false)
                compare(client.selectedCount, 1)
                mouseClick(entry)
                tryCompare(dialog, "opened", true)
                verify(tab(4).checked)
                compare(counts.checked, !original)
                mouseClick(counts)
                testDriver.pressEscape(dialog.contentItem)
                tryCompare(dialog, "visible", false)
                mouseClick(item("card-12"))
                compare(client.selectedCount, 2)
                verify(item("confirmSelectionButton").enabled)
            } finally {
                dialog.close()
                tryCompare(dialog, "visible", false)
                ui.appearance.showPileCounts = original
                client.cancelSelection()
            }
        }
        function test_pointerSelectionAndConfirmation() {
            mouseClick(item("beginSelectionButton"))
            compare(client.selecting, true)
            compare(item("confirmSelectionButton").enabled, false)
            mouseClick(item("card-11"))
            compare(client.selectedCount, 1)
            compare(client.detail.code, 89631139)
            waitForRendering(ui.contentItem)
            mouseClick(item("card-12"))
            compare(client.selectedCount, 2)
            compare(client.detail.code, 89631139)
            waitForRendering(ui.contentItem)
            compare(item("confirmSelectionButton").enabled, true)
            mouseClick(item("confirmSelectionButton"))
            compare(client.selecting, false)
            verify(client.feedback.indexOf("测试卡 89631139、测试卡 89631139") >= 0, client.feedback)
        }
        function test_serverResponseSelectionAndReplacement() {
            const dialog = createTemporaryObject(responseComponent, ui.contentItem, {session: testSession})
            verify(dialog !== null)
            testSession.request = {serial: 41, title: "选择服务器选项", min: 1, max: 2, mode: "cards", options: [
                {label: "第一张", code: 89631139}, {label: "第二张", code: 14558127}, {label: "第三张", code: 46986414}
            ]}
            tryCompare(dialog, "opened", true)
            const confirm = findChild(dialog.contentItem, "sendResponseButton")
            verify(!confirm.enabled)
            const third = findChild(dialog.contentItem, "responseOption-2")
            const first = findChild(dialog.contentItem, "responseOption-0")
            verify(third !== null && first !== null)
            mouseClick(third); mouseClick(first)
            compare(dialog.selected, [2, 0])
            mouseClick(confirm)
            compare(testSession.answeredSerial, 41)
            compare(testSession.answeredChoices, [2, 0])
            tryCompare(dialog, "opened", false)
            testSession.request = {serial: 42, title: "新的选择", min: 1, max: 1, options: [{label: "新选项", code: 0}]}
            tryCompare(dialog, "opened", true)
            compare(dialog.selected.length, 0)
            compare(dialog.requestSerial, 42)
            testSession.request = ({})
            tryCompare(dialog, "opened", false)
        }
        function test_effectQuestionSingleClick() {
            const dialog = createTemporaryObject(responseComponent, ui.contentItem, {session: testSession})
            testSession.request = {serial: 90, message: 12, title: "是否发动这张卡的效果？", min: 1, max: 1, options: [{label: "是"}, {label: "否"}]}
            tryCompare(dialog, "opened", true)
            verify(dialog.height < 300)
            dialog.contentItem.forceActiveFocus()
            keyClick(Qt.Key_Escape)
            compare(testSession.answeredSerial, -1)
            verify(dialog.opened)
            mouseClick(findChild(dialog.contentItem, "effectAnswer-1"))
            compare(testSession.answeredSerial, 90)
            compare(testSession.answeredChoices, [1])
            tryCompare(dialog, "opened", false)
        }
        function test_duelFactsUsePrintedValues() {
            const printed=client.cardDetails(89631139)
            const live=Object.assign({},printed,{known:true,instance:91,attack:3500,defense:2000,
                baseAttack:3200,level:5,currentAttribute:32,attribute:"暗",currentRace:1,race:"战士"})
            const panel=item("cardInformationPanel")
            try {
                ui.pinnedDetail=live
                compare(item("detailATK").text,"3000")
                compare(item("detailDEF").text,"2500")
                compare(item("detailLevel").text,"★ 8")
                compare(item("detailAttribute").attribute,16)
                compare(item("detailAttribute").label,printed.attribute)
                compare(item("detailRace").text,printed.race ? printed.race+"族" : "")
                compare(panel.card.attack,3500)
                compare(panel.card.instance,91)
                ui.pinnedDetail=Object.assign({},live,{type:0x4000021,link:3,linkMarkers:45})
                verify(!item("detailLINK").visible)
                verify(item("detailDEF").visible)
                compare(item("detailTag-0").text,"通常")
                ui.pinnedDetail=Object.assign({},live,{known:false})
                compare(item("detailName").text,"未公开卡片")
                verify(!item("detailATK").visible)
            } finally { ui.pinnedDetail=null }
        }
        function test_duelFactsHierarchy() {
            const panel=item("cardInformationPanel"), body=item("cardEffectText")
            const fixture=createTemporaryObject(temporaryBinding,ui.contentItem,{
                target:panel,property:"card",value:Object.assign({},client.cardInfo(14558127),
                    {name:"灰流丽",type:0x1021,level:3,race:"不死",attack:0,defense:1800,
                     attribute:"炎",currentAttribute:4,series:["测试"]})
            })
            try {
                for(const [w,h] of [[1100,760],[1920,1080],[2560,1377]]) {
                    ui.width=w; ui.height=h;waitForRendering(ui.contentItem)
                    const facts=item("detailFactsView")
                    const size=key=>item("detail"+key).font.pixelSize*facts.factsScale
                    verify(size("Name")>=body.font.pixelSize*1.2)
                    for(const key of ["Level","Tag-0","Race","ATK","DEF"])
                        verify(size(key)>=body.font.pixelSize,key+" 小于效果正文")
                    verify(facts.contentHeight<=facts.height)
                    const tags=item("detailType"), badge=item("detailAttribute")
                    const pos=badge.mapToItem(tags,0,0)
                    if(w===1100) verify(pos.y>=tags.height,"小窗按整组换行")
                    else {
                        fuzzyCompare(pos.y+badge.height/2,tags.height/2,1)
                        const last=item("detailTag-1")
                        verify(last.x+last.width<pos.x,"卡种与属性之间留有间距")
                    }
                }
            } finally {fixture.when=false}
        }
        function test_duelReaderSeparatesIntro() {
            const panel=item("cardInformationPanel"), body=item("cardEffectText")
            const text="这个卡名的效果1回合只能使用1次。\n①：从卡组抽1张。\n②：将这张卡除外。"
            const fixture=createTemporaryObject(temporaryBinding,ui.contentItem,{
                target:panel,property:"card",value:{type:2,name:"测试卡",text:text}
            })
            try {
                waitForRendering(ui.contentItem)
                const intro=body.sourceLine(0),first=body.sourceLine(text.indexOf("①")),second=body.sourceLine(text.indexOf("②"))
                verify(intro.height<first.height && first.height===second.height)
                verify(second.y-first.y>first.height+body.font.pixelSize*0.5)
                verify(body.font.letterSpacing>0)
                compare(body.documentLayout.dividers.length,1)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/reader-spacing.png")
            } finally { fixture.when=false }
        }
        function test_duelDetailsKeepPositions() {
            const info=item("cardInformationPanel")
            const monster={code:89631139,name:"青眼白龙",type:0x11,level:8,race:"龙",
                currentAttribute:16,attribute:"光",attack:3000,defense:2500,series:["青眼"]}
            const spell={code:83764718,name:"死者苏生",type:2,text:"①：选择1只怪兽。"}
            const fixture=createTemporaryObject(temporaryBinding,ui.contentItem,{
                target:info,property:"card",value:monster
            })
            const art=item("detailArtwork"), name=item("detailName")
            const facts=item("detailFactsView"), text=item("detailEffectScroll")
            const rect=o=>boundsOf(o,info)
            try {
                for(const [w,h] of [[1100,760],[1920,800],[1920,1080],[2560,1377]]) {
                    ui.width=w;ui.height=h
                    fixture.value=monster
                    waitForRendering(ui.contentItem)
                    const image=rect(art), title=rect(name).slice(0,2), base=rect(text)
                    for(const card of [spell,{kind:"hidden",name:"未公开卡片"},
                        {type:4,name:"较长的卡片名称".repeat(5),text:"效果正文".repeat(60)},
                        // 宽窗口中短名能排四列，18 个系列也可能放得下。用长名称稳定覆盖滚动分支。
                        {type:1,name:"多系列",level:4,series:Array.from({length:18},(_,n)=>"测试系列"+n+"（较长的系列名称换行示例）")},
                        monster]) {
                        fixture.value=card
                        waitForRendering(ui.contentItem)
                        compare(rect(art),image)
                        compare(rect(name).slice(0,2),title)
                        fuzzyCompare(text.mapToItem(facts,0,0).y,facts.height+21,1)
                        fuzzyCompare(rect(text)[1]+rect(text)[3],base[1]+base[3],1)
                        if(card.series?.length===18) {
                            verify(facts.interactive && facts.contentHeight>facts.height)
                            facts.contentY=facts.contentHeight-facts.height
                            verify(text.height>info.height*0.27)
                        } else {
                            compare(facts.contentY,0)
                            fuzzyCompare(facts.height,facts.contentHeight,1)
                            if(card.code===83764718 || card.kind==="hidden") {
                                verify(text.height>base[3]+30,"短资料省出的空间都留给卡文")
                                if(captureDirectory && w===1920 && h===1080 && card.code===83764718)
                                    grabImage(ui.contentItem).save(captureDirectory+"/short-facts.png")
                            }
                            if(card.code===89631139)compare(rect(text),base)
                        }
                    }
                }
            } finally { fixture.when=false }
        }
        function test_cardReferenceNavigation() {
            const dialog = item("cardReferenceDialog")
            const clickName = (panel, name, editor=false) => {
                const body = findChild(panel,editor ? "editorEffectText" : "cardEffectText")
                const index = body.getText(0,body.length).indexOf(name)
                verify(index >= 0,name)
                const pos = body.positionToRectangle(index)
                mouseClick(body,pos.x+4,pos.y+pos.height/2)
            }
            client.inspectCode(53129443)
            waitForRendering(ui.contentItem)
            for (const name of ["card-53","card-33","card-11"]) {
                const target = item(name)
                mouseMove(target,target.width/2,target.height/2)
                verify(target.hovered,name)
            }
            mouseMove(item("cardEffectText"),10,12)
            wait(200)
            compare(client.detail.code,53129443)
            clickName(item("cardInformationPanel"),"测试卡 23434538")
            tryCompare(dialog,"opened",true)
            const preview = findChild(dialog.contentItem,"referencePreview")
            compare(preview.card.code,23434538)
            const mentions = findChild(dialog.contentItem,"referenceMentions")
            verify(!!mentions)
            compare(mentions.count,1)
            tryVerify(()=>!!mentions.itemAtIndex(0))
            for(const row of [findChild(dialog.contentItem,"referenceTarget"),mentions.itemAtIndex(0)])
                compare(findChild(row,"searchCardStats").visible,!!(row.modelData.type & 1))
            verify(preview.width > 300)
            verify(preview.mapToItem(dialog.contentItem,preview.width,0).x <= dialog.contentItem.width+1)
            mouseClick(mentions.itemAtIndex(0))
            compare(preview.card.code,53129443)
            mouseClick(findChild(dialog.contentItem,"referenceTarget"))
            compare(preview.card.code,23434538)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/card-reference.png")
            clickName(preview,"测试卡 89631139")
            tryVerify(()=>preview.card.code===89631139)
            compare(mentions.model[0].code,23434538)
            waitForRendering(ui.contentItem)
            mouseClick(findChild(dialog.contentItem,"referenceBack"))
            tryVerify(()=>preview.card.code===23434538)
            compare(mentions.model[0].code,53129443)
            mouseClick(dialog.contentItem,10,10,Qt.RightButton)
            verify(dialog.opened)
            dialog.close()
            tryCompare(dialog,"visible",false)
            compare(client.detail.code,53129443)
            const editor = item("deckEditorDialog")
            client.deckEditor.clear()
            editor.open()
            client.inspectCode(53129443)
            waitForRendering(ui.contentItem)
            mouseClick(findChild(editor,"detailSeries-1"))
            tryCompare(item("deckSeriesFilter"),"visible",true)
            clickName(editor,"测试卡 23434538",true)
            const filter = item("deckReferenceFilter")
            tryVerify(() => filter.visible && filter.text.includes("测试卡 23434538"))
            verify(!dialog.visible)
            compare(editor.matches.map(card => card.code),[23434538,53129443])
            compare(client.detail.code,53129443)
            const results = item("deckSearchResults")
            waitForRendering(ui.contentItem)
            mouseClick(results.itemAtIndex(0))
            mouseClick(results.itemAtIndex(1),10,10,Qt.RightButton)
            compare(client.deckEditor.data,{main:[23434538],extra:[],side:[53129443]})
            mouseClick(filter)
            tryCompare(filter,"visible",false)
            compare(results.count,client.cardCount)
            editor.close()
            client.deckEditor.clear()
        }
        function test_hiddenCardDetails() {
            mouseClick(item("pile-1-32"))
            tryCompare(item("pileTray"),"opened",true)
            mouseClick(findChild(item("pileTray"),"card-105"))
            item("pileTray").close()
            compare(client.detail.code, 0)
            compare(client.detail.image, "")
            compare(item("detailName").text, "未公开卡片")
        }
        function test_pileChainTargetsAndTip() {
            const ctl=item("duelInteraction"), tray=ctl.pileView, markers=item("chainMarkers")
            const cards=Array.from({length:7},(_,i)=>Object.assign({},client.cardInfo(89631139),
                {instance:9600+i,known:true,faceDown:false,sequence:i,location:16,relativePlayer:0}))
            const rival=Object.assign({},client.cardInfo(83764718),{instance:9700,sequence:0,known:true,location:16,relativePlayer:1})
            cards[1].targetSources=[9605,9700]
            const scene=Object.assign({},item("duelField").scene,{ownGrave:cards,opponentGrave:[rival]})
            const c1={number:1,instance:9605,traceInstance:9605,code:cards[5].code,player:0,location:16,targets:[9601,9600]}
            const c2={number:2,instance:9700,traceInstance:9700,code:rival.code,player:1,location:16,targets:[9601]}
            const bind=(target,property,value)=>createTemporaryObject(temporaryBinding,ui.contentItem,{target,property,value})
            const chain=bind(markers,"links",[c1,c2])
            const bindings=[chain,bind(ctl,"session",testSession),bind(item("duelField"),"scene",scene)]
            const tile=i=>findChild(tray,"card-"+(9600+i))
            const order=()=>tray.entries.map(e=>e.sequence)
            try {
                testSession.request={serial:661,message:11,options:[{index:83,instance:9603,relativePlayer:0,
                    location:16,code:cards[3].code,action:"发动效果"}]}
                waitForRendering(ui.contentItem)
                mouseClick(item("pile-0-16"))
                tryCompare(tray,"visible",true)
                compare(order(),[1,5,0,3,6,4,2])
                compare(tray.splits,[3,4])
                const a=findChild(tray,"trayDivider"),b=findChild(tray,"trayChainDivider")
                verify(a.visible && b.visible && a.x<tile(3).parent.x && b.x>tile(3).parent.x+tile(3).width)
                compare(a.height,b.height)
                fuzzyCompare(tile(3).parent.x-a.x-a.width,24,0.01)
                fuzzyCompare(b.x-tile(3).parent.x-tile(3).width,24,0.01)
                fuzzyCompare(tile(6).parent.x-tile(3).parent.x-tile(3).width,tray.groupGap,0.01)
                mouseMove(tile(1),12,30)
                tryCompare(tile(1).hoverTip,"visible",true)
                const tip=tile(1).hoverTip
                verify(tip.background.mapToItem(tile(1),0,tip.background.height).y<=0)
                const text=tip.text
                verify(text.includes("C1 我方墓地的「"+cards[5].name+"」") && text.includes("C2 对方墓地的「"+rival.name+"」"),text)
                verify(!tile(6).hoverTip.text.includes("取为对象"))
                mouseMove(ui.contentItem,10,10)
                chain.value=[c1,Object.assign({},c2,{negated:true})]
                tryVerify(()=>tray.entries[0].chain===1)
                compare(order(),[1,5,0,3,6,4,2])
                tray.close()
                mouseClick(item("pile-0-16"))
                tryVerify(()=>order().join()==="5,1,0,3,6,4,2")
                mouseMove(tile(1),12,30)
                tryCompare(tile(1).hoverTip,"visible",true)
                verify(tile(1).hoverTip.text.includes("C1") && !tile(1).hoverTip.text.includes("C2"))
                chain.value=[Object.assign({},c1,{solved:true})]
                tryVerify(()=>tray.entries.every(e=>!e.chain))
                compare(order(),[5,1,0,3,6,4,2])
                tray.close()
                mouseClick(item("pile-0-16"))
                tryVerify(()=>order().join()==="3,6,5,4,2,1,0")
                compare(tray.splits,[1])
                verify(!b.visible)
                compare(tray.cards.map(c=>c.sequence),[0,1,2,3,4,5,6])
                mouseClick(tile(3))
                compare(testSession.answeredChoices,[83])
            } finally {
                ctl.closeActions()
                tray.close()
                for(const binding of bindings)binding.when=false
            }
        }
        function test_pileLinksAndActions() {
            const ctl=item("duelInteraction"), field=item("duelField"), markers=item("chainMarkers")
            const tray=ctl.pileView
            const cards=Array.from({length:7},(_,i)=>Object.assign({},client.cardInfo(89631139),
                {instance:9400+i,known:true,faceDown:false,sequence:i}))
            const scene=Object.assign({},field.scene,{ownGrave:cards.slice(0,4),ownBanished:cards.slice(4,6),
                opponentExtra:[cards[6],Object.assign({},cards[6],{faceDown:true,instance:9410})]})
            const link=(number,i,location,player=0)=>({number,player,code:cards[i].code,
                instance:cards[i].instance,traceInstance:cards[i].instance,traceZone:{player,location,sequence:i%4}})
            const links=[link(1,0,16),link(2,2,16),link(3,2,16),link(4,5,32),link(5,6,64,1)]
            const bind=(target,property,value)=>createTemporaryObject(temporaryBinding,ui.contentItem,{target,property,value})
            const bindings=[bind(ctl,"session",testSession),bind(field,"scene",scene),bind(markers,"links",links)]
            const option=(index,i,location)=>({index,location,relativePlayer:0,instance:cards[i].instance,
                action:"发动效果",code:cards[i].code})
            const ring=(i,n)=>findChild(findChild(tray,"card-"+cards[i].instance),"pileChainMarker-"+n)
            function checkWaveMargins(first,last) {
                const title=findChild(tray,"trayTitleDivider"), divider=findChild(tray,"trayDivider")
                const left=first.mapToItem(tray,0,0).x-title.mapToItem(tray,title.width,0).x
                const right=divider.mapToItem(tray,0,0).x-last.mapToItem(tray,last.width,0).x
                verify(left>first.width*11.5/80)
                fuzzyCompare(left,right,0.01)
            }
            try {
                testSession.request={serial:641,message:11,options:[option(7,3,16),option(3,1,16),option(9,1,16)]}
                waitForRendering(ui.contentItem)
                mouseClick(item("pile-0-16"))
                tryCompare(tray,"visible",true)
                compare(tray.parent,item("centerOverlay"))
                compare(tray.entries.map(e=>e.card.instance),[9402,9400,9403,9401])
                compare(tray.entries.filter(e=>e.actions.length).map(e=>e.card.instance),[9403,9401])
                verify(item("historyEntries").visible && item("duelLogButton").visible)
                verify(!findChild(ui.contentItem,"pileBrowser"))
                verify(!findChild(tray,"card-9400").activatable && findChild(tray,"card-9401").activatable)
                compare(tray.splitAt,2)
                verify(findChild(tray,"trayDivider").visible)
                compare(tray.cards.map(c=>c.instance),[9400,9401,9402,9403])
                const active=findChild(tray,"card-9403"), other=findChild(tray,"card-9401")
                verify(findChild(active,"cardActivityLoader").active && findChild(other,"cardActivityLoader").active)
                verify(!findChild(findChild(tray,"card-9400"),"cardActivityLoader").active)
                const activeGap=other.parent.x-active.parent.x-active.width
                verify(activeGap>Geometry.handGap && activeGap<2*active.width*11.5/80)
                fuzzyCompare(activeGap,active.width*18/80,0.01)
                const idle=findChild(tray,"card-9402"), last=findChild(tray,"card-9400")
                fuzzyCompare(last.parent.x-idle.parent.x-idle.width,Geometry.handGap,0.01)
                checkWaveMargins(idle,last)
                fuzzyCompare(active.parent.x-last.parent.x-last.width,2*tray.waveClearance+1,0.01)
                verify(ring(0,1) && ring(2,2) && ring(2,3) && !ring(1,1))
                verify(ring(2,2).y+ring(2,2).height<=ring(2,3).y)
                wait(400)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/pile-chain-actions.png")
                mouseMove(ring(2,2),ring(2,2).width/2,ring(2,2).height/2)
                tryCompare(markers,"hoveredNumber",2)
                mouseClick(findChild(tray,"card-9400"))
                verify(!ctl.menu.visible && !testSession.answerCount)
                mouseClick(findChild(tray,"card-9401"))
                tryCompare(ctl.effectDialog,"opened",true)
                compare(ctl.effectDialog.pending.options.map(o=>o.index),[3,9])
                ctl.cancelOrFinish()
                tryCompare(ctl.effectDialog,"visible",false)
                verify(tray.visible && !ctl.menu.visible)
                mouseClick(findChild(tray,"card-9403"))
                compare(testSession.answeredChoices,[7])
                tryCompare(tray,"visible",false)
                mouseClick(item("pile-0-16"))
                tryCompare(tray,"visible",true)
                bindings[2].value=links.map(l=>Object.assign({},l,{solved:l.number===3,negated:l.number===2}))
                tryVerify(()=>!ring(2,2) && !ring(2,3) && !!ring(0,1))
                mouseClick(item("pile-1-64"))
                compare(tray.cards.length,1)
                verify(ring(6,5) && tray.visible && tray.title==="对方表侧额外")
                testSession.request={serial:645,message:16,options:[
                    Object.assign(option(6,6,64),{relativePlayer:1}),{index:7,decline:true}]}
                tryCompare(tray,"opened",false)
                mouseClick(item("pile-1-64"))
                tryCompare(tray,"visible",true)
                verify(ctl.chainAsking)
                mouseClick(findChild(tray,"card-9406"))
                tryCompare(ctl.menu,"opened",true)
                verify(!ctl.chainAsking && testSession.answeredSerial!==645)
                ctl.cancelOrFinish()
                verify(ctl.menu.opened)
                mouseClick(tray,5,5)
                tryCompare(ctl.menu,"visible",false)
                verify(tray.visible)
                mouseClick(item("duelStage"),36,50)
                verify(!tray.opened && !ctl.chainAsking)
                ctl.cancelOrFinish()
                verify(ctl.chainAsking)
                testSession.request={serial:642,message:16,options:[option(8,4,32),{index:10,decline:true}]}
                tryCompare(tray,"opened",false)
                mouseClick(item("pile-0-32"))
                verify(ring(5,4) && tray.visible)
                mouseClick(item("duelStage"),36,50)
                verify(!tray.opened && ctl.chainAsking)
                ctl.acceptChain(642)
                mouseClick(item("pile-0-32"))
                tryCompare(tray,"visible",true)
                compare(tray.entries.map(e=>e.card.instance),[9405,9404])
                verify(ring(5,4) && findChild(tray,"card-9404").activatable)
                verify(findChild(findChild(tray,"card-9404"),"cardActivityLoader").active)
                compare(tray.cardGap,Geometry.handGap)
                const single=findChild(tray,"card-9405")
                checkWaveMargins(single,single)
                mouseClick(findChild(tray,"card-9404"))
                compare(testSession.answeredChoices,[8])
                tryCompare(tray,"visible",false)
                mouseClick(item("pile-0-16"))
                verify(tray.location===16 && tray.opened && tray.entries.length===4)
                verify(!tray.entries.some(e=>e.actions.length))
                compare(tray.entries.map(e=>e.card.instance),[9400,9403,9402,9401])
                compare(tray.splits,[1])
                verify(findChild(tray,"trayDivider").visible)
                testSession.request={serial:643,message:16,options:[option(3,1,16),option(9,1,16),{index:10,decline:true}]}
                tryCompare(tray,"requestSerial",643)
                verify(tray.visible)
                compare(tray.entries.map(e=>e.card.instance),[9400,9403,9402,9401])
                mouseClick(findChild(tray,"card-9401"))
                tryCompare(ctl.effectDialog,"opened",true)
                verify(!ctl.chainAsking)
                mouseClick(findChild(ctl.effectDialog.contentItem,"responseOption-1"))
                compare(testSession.answeredChoices,[9])
                compare(testSession.answeredSerial,643)
                tryCompare(tray,"visible",false)
                tryCompare(ctl.effectDialog,"visible",false)
                testSession.request={serial:644,message:11,options:[option(4,4,32),option(5,5,32)]}
                waitForRendering(ui.contentItem)
                mouseClick(item("pile-0-32"))
                tryCompare(tray,"visible",true)
                compare(tray.splits,[1])
                verify(findChild(tray,"card-9405").activatable && ring(5,4))
                bindings[2].value=[]
                tryVerify(()=>!ring(5,4))
                compare(tray.splits,[1],"正在阅读时只刷新环号，卡片位置不动")
                tray.close()
                mouseClick(item("pile-0-32"))
                tryCompare(tray,"splitAt",0)
                fuzzyCompare(tray.offsetFor(1)-tray.tileWidth,tray.tileWidth*18/80,0.01)
            } finally {
                ctl.closeActions()
                tray.close()
                for(const b of bindings)b.when=false
            }
        }
        function test_graveBrowserKeepsChatDraft() {
            ui.width=1100;ui.height=760
            const field=item("duelField"),stage=item("duelStage"),chat=item("chatPanel")
            waitForRendering(ui.contentItem)
            const grave=Array.from({length:19},(_,i)=>Object.assign({},client.cardInfo(89631139),
                {instance:8700+i,known:true,faceDown:false,location:16,relativePlayer:0}))
            const scene=createTemporaryObject(temporaryBinding,ui.contentItem,{
                target:field,property:"scene",value:Object.assign({},field.scene,{ownGrave:grave})
            })
            const input=item("chatInput"),draft=input.text
            const chatLeft=chat.mapToItem(stage,0,0).x
            input.text="保留草稿"
            stage.forceActiveFocus()
            testDriver.holdTab(stage,true)
            try {
                verify(item("cardPile-0-16").visible)
                mouseClick(item("pile-0-16"))
                const browser=item("pileTray")
                tryCompare(browser,"opened",true)
                const tile=findChild(browser,"card-8718")
                verify(tile && browser.parent===item("centerOverlay"))
                verify(item("historyEntries").visible && item("duelLogButton").visible)
                compare(chat.mapToItem(stage,0,0).x,chatLeft)
                compare(browser.cards.length,19)
                const grid=findChild(browser,"galleryGrid")
                tryVerify(()=>grid.atXBeginning && grid.contentWidth>grid.width)
                compare(browser.entries[0].card.instance,8718)
                const next=findChild(browser,"card-8717")
                verify(tile.parent.x+tile.width<next.parent.x)
                waitForRendering(browser)
                grid.contentX=50
                mouseClick(item("pile-0-16"))
                waitForRendering(browser)
                verify(browser.opened)
                compare(grid.contentX,50)
                testDriver.holdTab(stage,false)
                verify(item("cardPile-0-16").visible)
                verify(chat.visible)
                compare(input.text,"保留草稿")
            } finally {
                testDriver.holdTab(stage,false)
                item("pileTray").close()
                input.text=draft
                scene.when=false
            }
        }
        function test_trayChoiceAcrossZones() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const field=board.field, control=board.control
            const card=id=>({instance:id,code:89631139,known:true,faceDown:false})
            field.scene={ownGrave:[card(981),card(982)],opponentBanished:[card(983)],opponentExtra:[card(984)]}
            const options=[[983,1,32],[982,0,16],[984,1,64]].map(([instance,relativePlayer,location],i)=>
                ({instance,relativePlayer,location,index:i+5,code:89631139}))
            testSession.request={serial:7300,message:15,min:1,max:3,options}
            tryCompare(control.gallery,"opened",true)
            const tile=id=>findChild(control.gallery,"galleryCard-"+options.find(o=>o.instance===id).index)
            compare(control.options.map(o=>o.instance),[983,982,984])
            mouseClick(tile(982))
            compare(control.selected,[6])
            verify(!findChild(board,"nearConfirm").visible && findChild(control.gallery,"trayPrimary").enabled)
            verify(tile(982).chosen)
            mouseClick(tile(983))
            compare(control.selected,[6,5])
            mouseClick(board,60,520,Qt.RightButton)
            compare(control.selected,[6])
            compare(testSession.answeredSerial,-1)
            mouseClick(findChild(control.gallery,"galleryCard-5"))
            mouseClick(tile(984))
            compare(testSession.answeredChoices,[6,5,7])
            compare(testSession.answerCount,1)
            testSession.request={serial:7301,message:26,min:1,max:1,options}
            tryCompare(control.gallery,"opened",true)
            waitForRendering(board)
            mouseClick(tile(982))
            compare(testSession.answeredSerial,7301)
            compare(testSession.answeredChoices,[6])
            testSession.request={serial:7302,message:26,finishable:true,cancelable:true,
                options:[options[0],Object.assign({},options[1],{alreadySelected:true,index:2})]}
            waitForRendering(board)
            mouseClick(board,60,520,Qt.RightButton)
            compare(testSession.answeredSerial,7302)
            compare(testSession.answeredChoices,[2])
        }
        function test_graveBrowserActions() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const field=board.field, control=board.control, menu=control.menu
            const card={instance:987,code:89631139,known:true,faceDown:false}
            const other=Object.assign({},card,{instance:986})
            const option={instance:987,index:2,relativePlayer:0,location:16,action:"发动效果"}
            field.scene={ownGrave:[other,card]}
            for(const message of [11,16,12]) {
                const serial=6800+message
                testSession.request={serial,message,highlightInstance:987,options:message===12 ? [{label:"是"},{label:"否"}] : [option]}
                control.browseZone(0,16)
                tryCompare(control.pileView,"opened",true)
                const tile=findChild(control.pileView,"card-987")
                tryCompare(tile,"activatable",true)
                verify(!findChild(control.pileView,"card-986").activatable)
                const count=testSession.answerCount
                mouseClick(tile)
                verify(!menu.visible)
                compare(testSession.answerCount,count+1)
                const index=message===12 ? 0 : 2
                tryCompare(testSession,"answeredSerial",serial)
                compare(testSession.answeredChoices,[index])
            }
            testSession.request={serial:7010,message:11,options:[option,Object.assign({},option,{index:3,action:"特殊召唤"})]}
            control.browseZone(0,16)
            tryCompare(control.pileView,"opened",true)
            mouseClick(findChild(control.pileView,"card-987"))
            tryCompare(menu,"opened",true)
            field.scene={ownGrave:[other]}
            tryCompare(menu,"visible",false)
            compare(testSession.answerCount,3)
        }
        Component { id: otherWindow; Window { width: 32; height: 32 } }
        function test_tabTemporarilyShowsPileCounts() {
            ui.requestActivate()
            tryCompare(ui,"active",true)
            const field=item("duelField"), input=item("chatInput"), draft=input.text
            // 离线示例牌桌尚未加入房间，临时启用真实聊天框验证焦点和草稿。
            const chatEnabled=createTemporaryObject(temporaryBinding,ui.contentItem,{
                target:input,property:"enabled",value:true})
            const badges=[]
            for (const p of [0,1]) for (const l of [1,64,16,32]) {
                const badge=item("pileFloatingCount-"+p+"-"+l)
                if (badge.visible) badges.push(badge)
            }
            compare(badges.length,8)
            const totals=badges.map(b=>b.text)
            try {
                ui.appearance.showPileCounts=false
                verify(badges.every(b=>!b.visible))
                input.text="保留草稿"
                input.forceActiveFocus()
                tryCompare(input,"activeFocus",true)
                testDriver.holdTab(input,true)
                tryVerify(()=>badges.every(b=>b.visible && b.opacity===1))
                compare(badges.map(b=>b.text),totals)
                verify(input.activeFocus && !ui.appearance.showPileCounts)
                if(captureDirectory) grabImage(ui.contentItem).save(captureDirectory+"/pile-count-tab.png")
                testDriver.holdTab(input,false)
                tryVerify(()=>badges.every(b=>!b.visible))
                compare(input.text,"保留草稿")
                verify(input.activeFocus && !ui.appearance.showPileCounts)
                if(captureDirectory) grabImage(ui.contentItem).save(captureDirectory+"/pile-count-hidden.png")
                testDriver.holdTab(input,true)
                tryVerify(()=>badges.every(b=>b.visible))
                const other=createTemporaryObject(otherWindow,null)
                other.show()
                other.requestActivate()
                tryCompare(ui,"active",false)
                tryCompare(ui,"tabHeld",false)
                other.close()
                ui.requestActivate()
                tryCompare(ui,"active",true)
                tryVerify(()=>badges.every(b=>!b.visible))
            } finally {
                testDriver.holdTab(input,false)
                ui.appearance.showPileCounts=true
                input.text=draft
                chatEnabled.when=false
            }
            verify(badges.every(b=>b.visible))
        }
        function test_tabKeepsPilesStacked() {
            ui.requestActivate()
            tryCompare(ui,"active",true)
            const field=item("duelField"), stage=item("duelStage")
            const info=item("cardInformationPanel"),history=item("duelHistory"),chat=item("chatPanel")
            const stable=()=>[info,field,item("ownHandRow"),item("playerFrame-1"),item("handTimingControls"),item("centerOverlay")].map(c=>boundsOf(c,ui.contentItem))
            const before=stable()
            verify(history.visible && chat.visible)
            stage.forceActiveFocus()
            testDriver.holdTab(stage,true)
            try {
                wait(250)
                verify(!findChild(ui.contentItem,"spreadToggle"))
                verify(stage.activeFocus)
                verify(info.visible && history.visible && chat.visible && stage.clip)
                compare(stable(),before)
                for (const p of [0,1]) for (const l of [16,32]) {
                    verify(item("cardPile-"+p+"-"+l).visible)
                    verify(item("pileFloatingCount-"+p+"-"+l).visible)
                    mouseClick(item("pile-"+p+"-"+l))
                    const browser=item("pileTray")
                    tryCompare(browser,"opened",true)
                    compare([browser.player,browser.location],[p,l])
                    compare(browser.cards.length,item("pile-"+p+"-"+l).cards.length)
                    mouseClick(item("pile-"+p+"-"+l))
                    verify(browser.opened)
                    compare([browser.player,browser.location],[p,l])
                    compare(stable(),before)
                    verify(chat.visible)
                    mouseClick(findChild(browser,"trayPrimary"))
                    tryCompare(browser,"opened",false)
                }
                verify(item("cardPile-0-1").visible && item("cardPile-0-64").visible)
            } finally {
                testDriver.holdTab(stage,false)
                item("pileTray").close()
            }
            verify(!item("pileTray").opened)
            verify(item("cardPile-0-16").visible)
            verify(info.visible && chat.visible && history.visible && stage.clip)
            compare(stable(),before)
            testDriver.holdTab(stage,true);wait(50);testDriver.holdTab(stage,false)
            verify(item("cardPile-0-16").visible)
            verify(history.visible && chat.visible)
            compare(stable(),before)
        }
        function test_trayConfirmsOnlyBeforeLimit() {
            const board=createTemporaryObject(boardFixture,ui.contentItem), ctl=board.control
            const tray=ctl.gallery, confirm=findChild(tray,"trayPrimary")
            const options=[7,4,9].map((index,i)=>({index,instance:440+i,location:16,code:89631139}))
            const pick=i=>mouseClick(findChild(tray,"galleryCard-"+i))
            testSession.request={serial:374,message:15,min:2,max:2,options}
            tryCompare(tray,"visible",true)
            waitForRendering(board)
            verify(!confirm.visible)
            pick(9)
            verify(!confirm.visible && !findChild(board,"nearConfirm").visible)
            mouseClick(board,60,520,Qt.RightButton)
            compare(ctl.selected,[])
            pick(4);pick(7)
            compare(testSession.answeredChoices,[4,7])
            compare(testSession.answerCount,1)

            // 还有名额，但没有剩余候选时也直接提交。
            testSession.request={serial:375,message:15,min:1,max:3,options:options.slice(0,2)}
            tryCompare(tray,"requestSerial",375)
            pick(7)
            verify(confirm.visible && confirm.enabled && confirm.text==="确认选择")
            pick(4)
            compare(testSession.answeredChoices,[7,4])
            compare(testSession.answerCount,2)

            testSession.request={serial:380,message:15,min:2,max:3,options}
            tryCompare(tray,"requestSerial",380)
            pick(9)
            verify(!confirm.visible)
            pick(4)
            verify(confirm.visible && confirm.enabled)
            mouseClick(board,60,520,Qt.RightButton)
            compare(ctl.selected,[9])
            verify(!confirm.visible)
            pick(7)
            compare(testSession.answerCount,2)
            mouseClick(confirm)
            compare(testSession.answeredChoices,[9,7])
            compare(testSession.answerCount,3)
        }
        function test_traySingleClickAndOptionalSkip() {
            const board=createTemporaryObject(boardFixture,ui.contentItem), tray=board.control.gallery
            const confirm=findChild(tray,"trayPrimary")
            const options=[7,4].map((index,i)=>({index,instance:440+i,location:16,code:89631139}))
            for(const min of [1,0]) {
                testSession.request={serial:376+min,message:15,min,max:1,options}
                tryCompare(tray,"visible",true)
                waitForRendering(board)
                if(min)verify(!confirm.visible)
                else verify(confirm.visible && confirm.enabled && confirm.text==="不选")
                mouseClick(findChild(tray,"galleryCard-4"))
                compare(testSession.answeredSerial,376+min)
                compare(testSession.answeredChoices,[4])
            }
            testSession.request={serial:378,message:15,min:0,max:1,options}
            tryCompare(tray,"requestSerial",378)
            waitForRendering(board)
            mouseClick(confirm)
            compare(testSession.answeredChoices,[])
            compare(testSession.answerCount,3)
        }
        function test_trayIterativeMaterialsFinishAtLimit() {
            const board=createTemporaryObject(boardFixture,ui.contentItem), tray=board.control.gallery
            const options=[7,4].map((index,i)=>({index,instance:440+i,location:16,code:89631139,alreadySelected:true}))
            testSession.request={serial:379,message:26,min:1,max:1,finishable:true,cancelable:true,
                options:options.concat({index:9,instance:442,location:16,code:89631139})}
            tryCompare(tray,"visible",true)
            waitForRendering(board)
            compare(testSession.answeredSerial,-1)
            const confirm=findChild(tray,"trayPrimary")
            verify(confirm.visible && confirm.enabled && confirm.text==="确认选择")
            mouseClick(confirm)
            compare(testSession.answeredSerial,379)
            compare(testSession.answeredChoices,[])
            testSession.request={serial:381,message:26,min:1,max:1,finishable:true,cancelable:true,options}
            tryCompare(testSession,"answeredSerial",381)
            compare(testSession.answeredChoices,[])
            tryCompare(tray,"visible",false)
        }
        function test_trayClearKeepsActionsInPlace() {
            const board=createTemporaryObject(boardFixture,ui.contentItem,{visible:false}), ctl=board.control
            ctl.trayHost=item("centerOverlay")
            const options=[10045474,89631139,14558127,46986414,89631139,89631139,46986414].map((code,i)=>({
                index:i,instance:440+i,sequence:i,location:1,relativePlayer:0,code}))
            testSession.request={serial:372,message:15,min:1,max:2,options}
            tryCompare(ctl.gallery,"opened",true)
            waitForRendering(ctl.gallery)
            const tile=findChild(ctl.gallery,"galleryCard-1")
            const confirm=findChild(ctl.gallery,"trayPrimary"), clear=findChild(ctl.gallery,"trayClear")
            const position=item=>item.mapToItem(ctl.gallery,item.width/2,item.height/2)
            const start=position(confirm), reset=position(clear)
            verify(!confirm.visible && !confirm.enabled && clear.visible && !clear.enabled)
            compare(start.x,reset.x)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/tray-empty.png")
            mouseClick(tile)
            waitForRendering(ctl.gallery)
            verify(tile.chosen && clear.enabled && confirm.visible && confirm.enabled)
            compare(position(confirm),start)
            compare(position(clear),reset)
            compare(findChild(tile,"copyCount").text,"1/3")
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/tray-picked.png")
            mouseClick(clear)
            waitForRendering(ctl.gallery)
            compare(ctl.selected,[])
            verify(!tile.chosen && clear.visible && !clear.enabled && !confirm.visible)
            compare(position(confirm),start)
            compare(position(clear),reset)
            testSession.request={serial:373,message:15,min:1,max:1,options}
            tryCompare(ctl.gallery,"requestSerial",373)
            verify(!clear.visible && !confirm.visible)
        }
        function test_deckSearchPicksMultipleCopies() {
            const board=createTemporaryObject(boardFixture,ui.contentItem), ctl=board.control
            const options=[89631139,10045474,89631139,89631139].map((code,i)=>({
                index:8+i,instance:420+i,sequence:i,location:1,relativePlayer:0,code}))
            testSession.request={serial:370,message:15,min:1,max:3,options}
            tryCompare(ctl.gallery,"opened",true)
            waitForRendering(board)
            compare(ctl.gallery.entries.map(e=>e.code),[10045474,89631139])
            compare(ctl.gallery.entries[1].copies,[8,10,11])
            const tile=findChild(ctl.gallery,"galleryCard-8")
            verify(!findChild(ctl.gallery,"galleryCard-10"))
            const counter=findChild(tile,"copyCount")
            compare(counter.text,"×3")
            mouseClick(tile);mouseClick(tile)
            compare(ctl.selected,[8,10])
            compare(counter.text,"2/3")
            verify(!findChild(board,"nearConfirm").visible && findChild(ctl.gallery,"trayPrimary").enabled)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/search-copies.png")
            mouseClick(board,60,520,Qt.RightButton)
            compare(ctl.selected,[8])
            compare(counter.text,"1/3")
            mouseClick(tile)
            mouseClick(findChild(ctl.gallery,"galleryCard-9"))
            compare(testSession.answerCount,1)
            compare(testSession.answeredChoices,[8,10,9])
            testSession.request={serial:371,message:15,min:1,max:2,options:options.map(o=>Object.assign({},o,{location:16}))}
            tryCompare(ctl.gallery,"requestSerial",371)
            verify(!!findChild(ctl.gallery,"galleryCard-10"),"墓地同名卡按实例逐张显示")
            compare(ctl.gallery.entries.map(e=>e.index),[8,9,10,11])
        }
        function test_trayPreservesPendingChoices() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const ctl=board.control
            const options=Array.from({length:35},(_,i)=>({index:i+2,code:89631139,location:1}))
            testSession.request={serial:400,message:15,min:1,max:3,title:"选择卡片",options}
            tryCompare(ctl.gallery,"opened",true)
            waitForRendering(board)
            const rail=findChild(ctl.gallery,"galleryGrid")
            mouseClick(findChild(ctl.gallery,"galleryCard-2"))
            rail.contentY=240
            ctl.activateZone(0,16)
            tryCompare(ctl.pileView,"opened",true)
            waitForRendering(board)
            verify(!ctl.gallery.visible && ctl.gallery.opened)
            mouseClick(findChild(ctl.pileView,"trayPrimary"))
            tryCompare(ctl.gallery,"visible",true)
            waitForRendering(board)
            compare(ctl.selected,[2]);compare(rail.contentY,240)
            ctl.activateZone(0,16)
            tryCompare(ctl.pileView,"visible",true)
            mouseClick(board,50,80,Qt.RightButton)
            verify(ctl.pileView.opened)
            compare(ctl.selected,[2])
            mouseClick(board,50,80)
            tryCompare(ctl.gallery,"visible",true)
            compare(ctl.selected,[2]);compare(rail.contentY,240)
            compare(testSession.answerCount,0)
            const confirm=findChild(ctl.gallery,"trayPrimary")
            verify(confirm.enabled && confirm.visible)
            mouseClick(confirm)
            tryCompare(testSession,"answeredSerial",400);compare(testSession.answeredChoices,[2])
            const dialog=item("responseDialog")
            const bindings=[dialog,item("duelInteraction")].map(target=>createTemporaryObject(
                temporaryBinding,ui.contentItem,{target,property:"session",value:testSession}))
            testSession.request={serial:401,message:22,mode:"counters",title:"移除指示物",counterRequired:3,
                options:[{code:89631139,available:1},{code:89631139,available:2}]}
            tryCompare(dialog,"opened",true)
            verify(!ctl.gallery.visible && !item("duelInteraction").gallery.opened)
            mouseClick(findChild(dialog.contentItem,"counterPlus-1"))
            mouseClick(findChild(dialog.contentItem,"counterPlus-0"))
            mouseClick(findChild(dialog.contentItem,"counterPlus-1"))
            compare(testSession.answeredChoices,[1,2]);compare(testSession.answeredSerial,401)
            tryCompare(dialog,"visible",false)
            for(const binding of bindings)binding.destroy()
            wait(0)
            testSession.request={serial:402,message:31,localOnly:true,revealedCards:[{code:89631139}],options:[{index:0}]}
            tryCompare(ctl.gallery,"requestSerial",402)
            waitForRendering(board)
            mouseClick(board,60,520,Qt.RightButton)
            compare(testSession.answeredSerial,401)
            mouseClick(findChild(ctl.gallery,"trayPrimary"))
            compare(testSession.answeredChoices,[0]);compare(testSession.answeredSerial,402)
            testSession.request={serial:403,message:25,min:3,max:3,options:options.slice(0,3)}
            tryCompare(ctl.gallery,"requestSerial",403)
            waitForRendering(board)
            const choose=i=>mouseClick(findChild(ctl.gallery,"galleryCard-"+i))
            choose(4);choose(2)
            compare(ctl.selected,[4,2])
            const order=findChild(findChild(ctl.gallery,"galleryCard-2"),"sortOrder")
            verify(order.visible)
            compare(order.text,"2")
            const first=findChild(findChild(ctl.gallery,"galleryCard-4"),"sortOrder")
            compare(first.text,"1")
            compare(first.background.color,order.background.color)
            compare(first.background.radius,3)
            if(captureDirectory){waitForRendering(board);grabImage(board).save(captureDirectory+"/ordered.png")}
            mouseClick(confirm)
            compare(ctl.selected,[4])
            verify(!order.visible)
            choose(3);choose(2)
            compare(testSession.answeredChoices,[4,3,2]);compare(testSession.answeredSerial,403)
        }
        function test_tabKeepsFocus() {
            ui.requestActivate()
            tryCompare(ui, "active", true)
            function checkFocus(control) {
                control.forceActiveFocus()
                tryCompare(control, "activeFocus", true)
                keyClick(Qt.Key_Tab)
                verify(control.activeFocus, "Tab 不切换焦点")
                keyClick(Qt.Key_Tab, Qt.ShiftModifier)
                verify(control.activeFocus, "Shift+Tab 不切换焦点")
                keyClick(Qt.Key_Backtab)
                verify(control.activeFocus, "Backtab 不切换焦点")
            }
            checkFocus(item("beginSelectionButton"))
            const library = item("replayLibrary")
            library.open()
            try {
                tryCompare(library, "opened", true)
                const search = findChild(library.contentItem, "replayFilter")
                tryCompare(search,"activeFocus",true)
                search.clear()
                checkFocus(search)
                keyClick(Qt.Key_A)
                compare(search.text, "a")
                search.clear()
            } finally {
                library.close()
                tryCompare(library, "visible", false)
            }
        }
        function test_keyboardActivation() {
            ui.requestActivate()
            tryCompare(ui, "active", true)
            const begin = item("beginSelectionButton")
            begin.forceActiveFocus()
            tryCompare(begin, "activeFocus", true)
            keyClick(Qt.Key_Space)
            compare(client.selecting, true)
        }
        function test_localReplayFailureStaysInLibrary() {
            const library=item("replayLibrary"), failure=item("replayFailure")
            library.open();tryCompare(library,"opened",true)
            const list=findChild(library.contentItem,"localReplayList")
            const search=findChild(library.contentItem,"replayFilter")
            try {
                search.text="practice"
                tryCompare(list,"count",1)
                tryVerify(()=>!!list.itemAtIndex(0))
                mouseClick(list.itemAtIndex(0))
                tryCompare(failure,"opened",true,10000)
                verify(library.opened && !client.engine.busy)
                compare(client.engine.error,"")
                compare(search.text,"practice")
                compare(library.playbackName,"practice.yrp")
                compare(library.loadingFile,"")
                verify(!findChild(list,"replayLoadingArc"))
                const detail=findChild(failure.contentItem,"replayFailureDetail")
                verify(!!detail.text && !detail.visible)
                verify(failure.explain("CallCardFunction: 卡库缺少卡片 101307067").includes("缺少"))
                verify(failure.explain("attempt to call a nil value (method 'IsCardType')").includes("程序更新"))
                verify(!failure.explain("attempt to call a nil value (global 'helper')").includes("程序更新"))
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/replay-error.png")
                mouseClick(findChild(failure.contentItem,"replayFailureToggle"))
                tryCompare(detail,"visible",true)
                verify(detail.readOnly && detail.selectByMouse)
                mouseClick(findChild(failure.contentItem,"replayFailureBack"))
                tryCompare(failure,"visible",false)
                compare(list.count,1)
                compare(search.text,"practice")
                verify(library.opened)
            } finally {
                failure.close();library.close();tryCompare(library,"visible",false)
            }
        }
        function test_localReplayFileActions() {
            ui.requestActivate()
            tryCompare(ui,"active",true)
            const library=item("replayLibrary")
            library.open()
            tryCompare(library,"opened",true)
            const search=findChild(library.contentItem,"replayFilter")
            const list=findChild(library.contentItem,"localReplayList")
            verify(!findChild(library.contentItem,"replayTrashToggle"))
            const title=findChild(library.contentItem,"replayNameInput")
            const confirm=findChild(library.contentItem,"replayEditConfirm")
            function ready(n) {
                tryCompare(list.model,"busy",false)
                tryCompare(list,"count",n)
                waitForRendering(ui.contentItem)
            }
            function action(name) {
                tryVerify(()=>!!list.itemAtIndex(0))
                mouseMove(list.itemAtIndex(0), 50, 20)
                const button=findChild(list.itemAtIndex(0),name)
                tryCompare(button,"enabled",true)
                verify(!!button && button.visible)
                mouseClick(button)
                tryCompare(title,"visible",name==="replayRename")
                verify(library.opened && !client.engine.busy)
            }
            try {
                ready(2)
                search.text="match"
                ready(1)
                action("replayRename")
                compare(title.text,"match")
                tryCompare(title,"activeFocus",true)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/replay-rename.png")
                title.text="../invalid"
                mouseClick(confirm)
                tryVerify(()=>findChild(library.contentItem,"replayEditError").visible)
                compare(list.model.get(0).name,"match")
                tryCompare(title,"activeFocus",true)
                title.text="决赛复盘"
                testDriver.pressReturn(title)
                tryCompare(title,"visible",false)
                compare(list.count,0)
                search.text="复盘"
                ready(1)
                compare(list.model.get(0).name,"决赛复盘")
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/replay-note.png")
                action("replayRename")
                title.text="取消这次修改"
                keyClick(Qt.Key_Escape)
                tryCompare(title,"visible",false)
                verify(library.opened)
                compare(list.model.get(0).name,"决赛复盘")
                compare(list.count,1)
                action("replayDelete")
                ready(0)
                compare(list.model.scanned,1)
                compare(library.deleteError,"")
                search.clear();ready(1)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/replay-delete.png")
                verify(testDriver.resetRecycledFixture())
                library.close();tryCompare(library,"visible",false)
                library.open();tryCompare(library,"opened",true)
                ready(2)
                search.text="match";ready(1)
            } finally {
                library.close();tryCompare(library,"visible",false)
            }
        }
        function test_localReplayLibrary() {
            compare(findChild(ui,"mainMenuButton"),null)
            const library=item("replayLibrary")
            library.open()
            tryCompare(library,"opened",true)
            const search=findChild(library.contentItem,"replayFilter")
            const list=findChild(library.contentItem,"localReplayList")
            tryCompare(list.model,"busy",false)
            compare(list.count,2)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/replay-files.png")
            mouseClick(findChild(library.contentItem,"replayOrigin-1"))
            tryCompare(list,"count",0)
            mouseClick(findChild(library.contentItem,"replayShowAll"))
            tryCompare(list,"count",2)
            mouseClick(findChild(library.contentItem,"replayOrigin-4"))
            tryCompare(list,"count",1)
            compare(list.model.get(0).origin,"对局")
            mouseClick(findChild(library.contentItem,"replayOrigin-0"))
            tryCompare(list,"count",2)
            search.text="__no_replay__"
            tryCompare(list,"count",0)
            const clear=findChild(library.contentItem,"replayShowAll")
            verify(!!clear && clear.visible)
            if(captureDirectory){wait(100);grabImage(ui.contentItem).save(captureDirectory+"/replay-empty.png")}
            mouseClick(clear)
            tryCompare(list,"count",2)
            compare(search.text,"")
            search.text="SIRIUS 辰星"
            compare(list.count,1)
            const game=list.model.get(0)
            compare(game.name,"match")
            verify(!!game.started)
            compare(game.first.name,"辰星")
            compare(game.second.name,"Sirius")
            compare(game.first.mainCount,6)
            compare(game.first.extraCount,1)
            compare(game.first.series,"白龙无垢大艺术后缀")
            compare(game.second.series,"未识别")
            search.text="白龙无垢大艺术后缀"
            compare(list.count,1)
            compare(game.first.opening,[89631139,14558127,53129443,53129443,53129443])
            compare(game.second.opening[0],83764718)
            search.text="无垢者  测试卡 46986414"
            compare(list.count,1)
            search.text="PRACTICE"
            compare(list.count,1)
            compare(list.model.get(0).name,"2026/practice")
            verify(!!list.model.get(0).problem)
            search.text=list.model.get(0).modified.substring(0,10)
            compare(list.count,2)
            search.text="missing"
            compare(list.count,0)
            library.close();tryCompare(library,"visible",false)
            library.open();tryCompare(library,"opened",true)
            tryCompare(list,"count",2);compare(search.text,"")
            library.close();tryCompare(library,"visible",false)
        }
        function test_homeSearchOpensSeriesWithoutLosingSelection() {
            const lookup=item("homeCardSearch"), series=item("seriesDialog")
            try {
                const oldCode=client.detail.code
                lookup.open();tryCompare(lookup,"opened",true)
                const input=findChild(lookup.contentItem,"homeSearchInput")
                input.text="53129443"
                const preview=findChild(lookup.contentItem,"homeSearchPreview")
                compare(preview.card.code,53129443)
                waitForRendering(ui.contentItem)
                const tag=findChild(preview,"detailSeries-1")
                verify(!!tag,"搜索详情应保留卡片所属系列")
                mouseClick(tag)
                tryCompare(series,"opened",true)
                compare(series.presentationCenter,lookup.presentationCenter)
                compare(findChild(series.contentItem,"seriesPreview").card.code,53129443)
                series.close();tryCompare(series,"visible",false)
                verify(lookup.opened)
                compare(input.text,"53129443")
                compare(preview.card.code,53129443)
                compare(client.detail.code,oldCode)
            } finally {
                if(series.visible) series.close()
                lookup.close();tryCompare(lookup,"visible",false)
            }
        }
        function test_seriesPrintsFollowSource() {
            const dialog=item("seriesDialog"), card=client.cardDetails(89631139)
            const print=Object.assign({},card,{alias:card.code,code:card.code+1})
            dialog.matches=[client.cardDetails(53129443),card,print,Object.assign({},card,{code:1234})]
            dialog.selectCode(print.code)
            dialog.open()
            tryCompare(dialog,"opened",true)
            const results=findChild(dialog.contentItem,"seriesResults")
            const preview=findChild(dialog.contentItem,"seriesPreview")
            compare(results.count,3)
            compare(results.currentIndex,1)
            compare(preview.printCount,2)
            compare(preview.printNumber,2)
            compare(preview.card.code,print.code)
            mouseClick(findChild(preview,"nextArtwork"))
            compare(preview.card.code,card.code)
            mouseClick(findChild(preview,"previousArtwork"))
            compare(preview.card.code,print.code)
            results.currentIndex=2
            compare(preview.printNumber,1)
            compare(preview.printCount,1)
            compare(preview.card.code,1234)
            dialog.close()
            tryCompare(dialog,"visible",false)
        }
        function test_seriesLookup() {
            const panel = item("cardInformationPanel")
            const dialog = item("seriesDialog")
            client.inspectCode(53129443)
            waitForRendering(ui.contentItem)
            const tag = findChild(panel,"detailSeries-1")
            compare(tag.text,"神艺")
            mouseClick(tag)
            tryCompare(dialog,"opened",true)
            const results = findChild(dialog.contentItem,"seriesResults")
            compare(results.count,2)
            tryVerify(()=>!!results.itemAtIndex(0))
            const row=results.itemAtIndex(0)
            compare(findChild(row,"searchCardStats").visible,!!(row.modelData.type & 1))
            const preview = findChild(dialog.contentItem,"seriesPreview")
            compare(preview.card.code,53129443)
            mouseClick(results.itemAtIndex(0))
            tryVerify(()=>preview.card.code===23434538)
            compare(client.detail.code,53129443)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/series-lookup.png")
            mouseClick(dialog.contentItem,10,10,Qt.RightButton)
            verify(dialog.opened)
            dialog.close()
            tryCompare(dialog,"visible",false)
            const body = findChild(panel,"cardEffectText")
            const text = body.getText(0,body.length).replace(/[\u2028\u2029]/g,"\n")
            compare(text,client.detail.text.replace(/\r\n/g,"\n").replace(/^([①-⑳])：/gm,"$1\u2002"))
            const pos = body.positionToRectangle(text.indexOf("无垢者"))
            mouseClick(body,pos.x+4,pos.y+pos.height/2)
            tryCompare(dialog,"opened",true)
            compare(results.count,1)
            compare(dialog.matches[0].code,23434538)
            dialog.close()
            tryCompare(dialog,"visible",false)
            const editor = item("deckEditorDialog")
            editor.open()
            client.inspectCode(53129443)
            waitForRendering(ui.contentItem)
            mouseClick(findChild(editor,"detailSeries-1"))
            const filter = item("deckSeriesFilter")
            tryCompare(filter,"visible",true)
            compare(item("deckSearchResults").count,2)
            compare(client.detail.code,53129443)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/series-editor.png")
            // 筛选刚显示时尚未铺满检索栏，等布局完成后再点实际位置。
            waitForRendering(filter)
            mouseClick(filter)
            tryCompare(filter,"visible",false)
            compare(item("deckSearchResults").count,client.cardCount)
            editor.close()
        }
        function test_searchWheel() {
            mouseClick(item("searchButton"))
            const dialog = item("homeCardSearch")
            try {
                tryCompare(dialog,"opened",true)
                item("homeSearchInput").text = "89631139"
                const card = dialog.matches[0]
                dialog.matches = Array.from({length:40},(_,i)=>Object.assign({},card,{name:"测试卡 "+i}))
                const list = item("homeSearchResults")
                tryVerify(()=>list.count===40 && !!list.itemAtIndex(1))
                waitForRendering(ui.contentItem)
                const row = list.itemAtIndex(1).y - list.itemAtIndex(0).y
                const start = list.contentY
                const wheel = delta => mouseWheel(list,80,100,0,delta)
                for(let i=0;i<6;++i) wheel(-120)
                tryCompare(list,"contentY",start+6*row)
                wheel(720)
                tryCompare(list,"contentY",start)
                wheel(-60)
                tryCompare(list,"contentY",start+row/2)
                wheel(-6000)
                tryVerify(()=>list.atYEnd)
                compare(list.currentIndex,0)
                compare(item("homeSearchPreview").card.name,"测试卡 0")
                wheel(6000)
                tryVerify(()=>list.atYBeginning)
            } finally {
                dialog.close()
                tryCompare(dialog,"visible",false)
            }
        }
        function test_searchAndInspect() {
            const original = client.detail.code
            mouseClick(item("searchButton"))
            const dialog = item("homeCardSearch")
            tryCompare(dialog, "opened", true)
            verify(dialog.background.mapToItem(ui.contentItem,0,0).y >= 0 && dialog.background.mapToItem(ui.contentItem,0,dialog.height).y <= ui.height)
            const input = findChild(dialog.contentItem, "homeSearchInput")
            for (const candidate of ["ceshi","テスト"]) {
                testDriver.composeText(input,candidate,"")
                verify(input.inputMethodComposing)
                compare(dialog.matches.length,0)
                testDriver.composeText(input,"","")
                verify(!input.inputMethodComposing)
                compare(input.text,"")
            }
            input.text = "神艺"
            compare(dialog.rows.map(c=>c.code),[53129443])
            verify(dialog.rows[0].textMatch && !dialog.rows[0].mentioned)
            input.text = "测试卡 4"
            compare(dialog.rows.map(c=>c.code),Array.from(client.deckEditor.sortedCodes([42141493,44508094,46986414])))
            input.clear()
            testDriver.composeText(input,"","89631139")
            compare(dialog.matches.length,1)
            for (const term of ["测试卡 8963","测试卡 89631139"]) {
                input.text = term
                compare(dialog.matches.map(c=>c.code),[89631139,23434538])
                verify(!dialog.matches[0].mentioned && dialog.matches[1].mentioned)
            }
            input.text = "89631139"
            compare(dialog.matches.length, 1)
            const results = findChild(dialog.contentItem, "homeSearchResults")
            tryVerify(() => !!results.itemAtIndex(0))
            mouseClick(results.itemAtIndex(0))
            const preview=findChild(dialog.contentItem,"homeSearchPreview")
            tryCompare(preview.card,"code",89631139)
            const card=dialog.matches[0]
            const countLabel=findChild(dialog.contentItem,"searchResultCount")
            compare(countLabel.text,"1 张")
            dialog.matches=[card,Object.assign({},card,{alias:card.code,code:card.code+1}),
                            Object.assign({},card,{code:1234,mentioned:true}),
                            Object.assign({},card,{code:1235,alias:1234,mentioned:true})]
            tryCompare(results,"count",2)
            compare(countLabel.text,"2 张")
            tryVerify(()=>!!results.itemAtIndex(0))
            compare(findChild(results.itemAtIndex(0),"searchCardStats").text,"3000 / 2500")
            verify(!findChild(results.itemAtIndex(0),"searchCardType").text.includes("卡图"))
            results.currentIndex=0
            const nextArt=findChild(preview,"nextArtwork")
            compare(nextArt.iconSize,10)
            verify(nextArt.width>=28 && nextArt.height>=42)
            mouseClick(nextArt)
            compare(preview.card.code,card.code+1)
            compare(countLabel.text,"2 张")
            mouseClick(findChild(preview,"previousArtwork"))
            compare(preview.card.code,card.code)
            tryVerify(()=>!!results.itemAtIndex(1)?.groupStart)
            verify(dialog.opened)
            dialog.close()
            tryCompare(dialog, "visible", false)
            compare(client.detail.code, original)
        }
        function test_layout_data() {
            return [{tag: "minimum", w: 1100, h: 760}, {tag: "standard", w: 1440, h: 940},
                    {tag: "maximized", w: 2560, h: 1360}, {tag: "wide", w: 1920, h: 800}]
        }
        function test_cardAspect_data() { return test_layout_data() }
        function test_cardAspect(data) {
            ui.width = data.w
            ui.height = data.h
            waitForRendering(ui.contentItem)
            // 收拢牌堆只绘制顶牌，检查玩家实际看到的墓地和除外卡。
            for(const id of [11, 33, 42, 53, 103, 105]) {
                const card = item("card-" + id)
                verify(Math.abs(card.width / card.height - (id>100 ? Geometry.sleeveAspectRatio() : 177 / 254)) < 0.001,
                       "卡片 " + id + " 在 " + data.tag + " 下比例错误：" + card.width + "×" + card.height)
            }
        }
        function test_artworkAndPerspective() {
            for(const id of [11, 33, 42, 53, 103, 105])
                tryCompare(item("card-" + id), "artworkReady", true)
            const plane = item("duelPlane")
            const tl = plane.mapToItem(ui.contentItem, 0, 0)
            const tr = plane.mapToItem(ui.contentItem, plane.width, 0)
            const bl = plane.mapToItem(ui.contentItem, 0, plane.height)
            const br = plane.mapToItem(ui.contentItem, plane.width, plane.height)
            const farNearRatio = (tr.x - tl.x) / (br.x - bl.x)
            verify(farNearRatio > 0.78 && farNearRatio < 0.79, "20° 与原版相机距离对应的远近宽度比约为 0.782")
            verify(tl.y < bl.y && tl.x > bl.x && tr.x < br.x)
            // 必须能点击投影后的卡面，不能只画出倾斜效果。
            mouseClick(item("card-33"))
            compare(client.detail.code, 46986414)
            mouseClick(item("card-53"))
            compare(client.detail.code, 10045474)
        }
        function test_fieldGridEdgesMeet() {
            const grid=item("fieldGrid"), lines=grid.geometry.segments
            compare(grid.geometry.cells.length,32)
            verify(grid.antialiasing && grid.smooth)
            // 共线区段不能重复覆盖，否则透视后会重新出现双边框。
            for(let i=0;i<lines.length;++i) for(let j=i+1;j<lines.length;++j) {
                const a=lines[i], b=lines[j], horizontal=a[1]===a[3]
                if(horizontal!==(b[1]===b[3])) continue
                const fixed=horizontal?1:0, along=horizontal?0:1
                if(a[fixed]!==b[fixed]) continue
                verify(Math.min(a[along+2],b[along+2])<=Math.max(a[along],b[along]),"同一条边只能描一次")
            }
            for(const pair of [["fieldSlot-1-8-0","fieldSlot-1-4-0"],
                                ["fieldSlot-0-4-0","fieldSlot-0-8-0"],
                                ["pile-1-1","pile-1-16"]]) {
                const upper=item(pair[0]), lower=item(pair[1])
                const bottom=upper.mapToItem(ui.contentItem,0,upper.height), top=lower.mapToItem(ui.contentItem,0,0)
                verify(Math.hypot(top.x-bottom.x,top.y-bottom.y)<0.5,"上下格子的边线必须相接")
            }
        }
        function test_layout(data) {
            ui.width = data.w
            ui.height = data.h
            waitForRendering(ui.contentItem)
            for (const name of ["opponentGravePanel","opponentBanishedPanel","ownExtraPanel",
                    "ownGravePanel","ownBanishedPanel","opponentExtraPanel"])
                compare(findChild(ui.contentItem,name),null)
            const history=item("duelHistory")
            const hand = item("ownHandRow")
            const info = item("cardInformationPanel")
            const duelInfo = item("duelInformationPanel")
            const workspace = item("workspace")
            const rt = history.mapToItem(workspace,0,0)
            const hp = hand.mapToItem(workspace, 0, 0)
            const ip = info.mapToItem(workspace, 0, 0)
            const reserve=item("centerOverlay")
            compare(findChild(ui.contentItem,"operationPanel"),null)
            compare(ip.x,12);compare(ip.y,12)
            fuzzyCompare(info.height,workspace.height-24,1)
            verify(history.visible && history.height>0 && rt.x>ip.x+info.width)
            const stage=item("duelStage"), hud=item("fieldStatusPanel")
            compare(item("tabletopCameraRig").anchors.verticalCenterOffset,stage.handTopSpace/2-12)
            const hudPoint=hud.mapToItem(stage,0,0)
            verify(hudPoint.x>stage.width && hudPoint.y>=0)
            const ownHud=item("playerFrame-0"), opponentHud=item("playerFrame-1")
            fuzzyCompare(ownHud.mapToItem(stage,0,0).y,opponentHud.mapToItem(stage,0,0).y,1)
            fuzzyCompare(opponentHud.mapToItem(ownHud,0,0).x,ownHud.width,0.01,"双方并排，我方在左")
            verify(item("pile-1-1").mapToItem(stage,128,0).x<hudPoint.x)
            const action = client.liveMode ? item("timingCue") : item("beginSelectionButton")
            const area=client.liveMode?item("centerOverlay"):duelInfo
            const ap = action.mapToItem(area, 0, 0)
            if(action.visible)verify(ap.y>=0 && action.mapToItem(area,0,action.height).y <= area.height + 1, "操作按钮不能溢出操作区")
            verify(info.width>=232)
            compare(info.width%4,0,"右侧牌堆可均分四列")
            const unit=(workspace.width-2*12-2*10)/6
            fuzzyCompare(info.width,Math.max(232,unit),2,"扣除外边距与间距后，每侧占六分之一，按四列就近取整")
            const effectText=item("cardEffectText")
            const textColumns=Math.floor((effectText.width-effectText.rightPadding)/(effectText.font.pixelSize+effectText.font.letterSpacing))
            verify(textColumns>=(data.tag==="maximized" ? 16 : 10),"卡文正文每行可容纳的全角字数 "+textColumns)
            compare(history.width,info.width,"左右边栏等宽")
            const border=item("matchBoard")
            fuzzyCompare(border.width,info.width,0.01)
            fuzzyCompare(border.mapToItem(history,0,0).x,0,0.01,"记分牌与记录对齐")
            fuzzyCompare(stage.mapToItem(workspace,stage.width/2,0).x,workspace.width/2,1,"牌桌居中于窗口")
            verify(ip.x+info.width<hp.x)
            fuzzyCompare(hand.mapToItem(stage,hand.width/2,0).x,stage.width/2,1,"手牌居中于整张决斗场地")
            fuzzyCompare(item("opponentHandRow").mapToItem(stage,hand.width/2,0).x,stage.width/2,1)
            verify(hand.width > 420)
            const field=item("duelField"), fieldPlane=item("duelPlane")
            const ownCard=findChild(hand,"card-"+hand.cards[0].instance)
            const extra=item("duelInteraction").pileView
            extra.location=64;extra.player=0
            compare(extra.tileHeight,ownCard.height)
            compare(extra.tileWidth,ownCard.width)
            const nearLeft=fieldPlane.mapToItem(workspace,500-116*177/254/2,710)
            const nearRight=fieldPlane.mapToItem(workspace,500+116*177/254/2,710)
            verify(Math.abs(ownCard.width/(nearRight.x-nearLeft.x)-1)<0.005,"我方手牌与近端边缘的宽度误差应低于 0.5%")
            for (const side of [0,1]) for (const location of [16,32]) {
                const pile=item("pile-"+side+"-"+location)
                verify(pile.browsable)
                compare(item("cardPile-"+side+"-"+location).count,pile.cards.length)
            }
            compare(findChild(ui.contentItem,"bottomReserve"),null)
            fuzzyCompare(stage.height,workspace.height-24,1)
            verifyFieldCenter(reserve)
            verify(history.mapToItem(stage,0,0).x>stage.width)
            fuzzyCompare(fieldPlane.mapToItem(stage,500,360).x,stage.width/2,1)
            verify(fieldPlane.mapToItem(workspace,993,710).x<rt.x,"记录不能挡住卡垫")
            verify(history.mapToItem(hud,0,0).y>hud.height)
            const markers=item("chainMarkers")
            compare(markers.width,stage.width);compare(markers.height,stage.height)
            const log=item("duelLogButton")
            verify(log.mapToItem(history,0,0).x>0 && log.mapToItem(history,log.width,0).x<=history.width)
            compare(duelInfo.parent.scale,1)
            compare(item("cardEffectText").font.pixelSize,20)
            for(let player=0;player<2;++player) {
                const row=item(player===0?"ownHandRow":"opponentHandRow")
                const pose=field.pointFor({player:player,location:4,sequence:2,position:1},workspace)
                const a=pose.corners[0], b=pose.corners[1]
                const ratio=row.heightFor(16)*177/254/Math.hypot(b.x-a.x,b.y-a.y)
                // 原版风格的近大远小：手牌位于近端，20° 下比怪兽区同尺寸卡片的投影宽约 11%。
                if(player===0) verify(ratio>=1.10 && ratio<=1.12,"20° 下我方手牌与怪兽区的深度比例："+ratio)
            }
            const chat=item("chatPanel"), cp=chat.mapToItem(workspace,0,0)
            verify(chat.visible && !item("replayPanel").visible)
            compare(chat.width,history.width)
            fuzzyCompare(cp.x,rt.x,1)
            fuzzyCompare(cp.y,rt.y+history.height+10,1)
            verify(fieldPlane.mapToItem(workspace,993,710).x<cp.x,"聊天不能挡住卡垫")
            fuzzyCompare(cp.y+chat.height,workspace.height-12,1,"聊天固定在右下")
            verify(chat.height>=130,"聊天保留输入和消息空间")
            for(const name of ["chatInput","sendChatButton"]) {
                const control=item(name), p=control.mapToItem(chat,0,0)
                const end=control.mapToItem(chat,control.width,control.height)
                verify(p.x>=0 && p.y>=0 && end.x<=chat.width && end.y<=chat.height,"聊天控件不能溢出")
            }
            const artwork=item("detailArtwork"),name=item("detailName"),effect=item("detailEffectScroll")
            const edge=artwork.mapToItem(info,artwork.width,artwork.height)
            const title=name.mapToItem(info,0,0),body=effect.mapToItem(info,0,0)
            verify(title.y>edge.y,"卡名在卡图下方")
            verify(artwork.width>=info.width*0.50 && artwork.width<=info.width*0.72,"详情卡图保持适中的宽度")
            fuzzyCompare(artwork.mapToItem(info,artwork.width/2,0).x,info.width/2,1)
            verify(body.y>title.y+name.height && Math.abs(body.x-10)<1,"资料在卡图与卡文之间")
            verify(effect.width>=info.width-20 && effect.height>info.height*0.27,"效果正文占满内宽并可滚动")
            const rp=reserve.mapToItem(workspace,0,0)
            const buttons=item("handTimingControls")
            verify(chat.mapToItem(buttons,0,0).x>buttons.width,"聊天在操作按钮右侧")
            verify(ip.x+info.width<cp.x,"聊天区应在效果栏右侧")
            const opponent=item("opponentHandRow"), plane=item("duelPlane")
            const handCard=findChild(opponent,"card-"+opponent.cards[0].instance)
            // 对方手牌正立，上边缘和落场终点分别使用各自的坐标。
            const handLeft=handCard.mapToItem(workspace,0,0)
            const handRight=handCard.mapToItem(workspace,handCard.width,0)
            const handInStage=handCard.mapToItem(stage,0,0)
            verify(handInStage.y>=24,"对手手牌上方至少留 24 像素："+handInStage.y)
            verify(handInStage.x>=0 && handInStage.x<ownHud.mapToItem(stage,0,0).x)
            const lastHandCard=findChild(opponent,"card-"+opponent.cards[opponent.cards.length-1].instance)
            const handEnd=lastHandCard.mapToItem(stage,lastHandCard.width,0)
            verify(handEnd.x<=opponentHud.mapToItem(stage,0,0).x,"对手手牌不能被对方状态面板遮挡")
            const cardWidth=116*177/254
            const edgeLeft=plane.mapToItem(workspace,500-cardWidth/2,10)
            const edgeRight=plane.mapToItem(workspace,500+cardWidth/2,10)
            const widthRatio=Math.abs(handRight.x-handLeft.x)/(edgeRight.x-edgeLeft.x)
            verify(Math.abs(widthRatio-1)<0.001,"手牌下边宽度必须使用场地边缘的透视比例："+widthRatio)
            const farCard=field.pointFor({player:1,location:8,sequence:2,position:1},workspace)
            const farTopWidth=Math.abs(farCard.corners[3].x-farCard.corners[2].x)
            // 手牌落脚点在 y=10，远端场上卡片上边在 y=46；更强透视下需计入这段深度差。
            const expectedFarRatio=field.depthScale(10)/field.depthScale(46)
            verify(Math.abs(Math.abs(handRight.x-handLeft.x)/farTopWidth-expectedFarRatio)<0.001,
                "手牌与远端场上卡片应保持同一物理尺寸及相应深度差")
            const handBottom=opponent.mapToItem(workspace,0,opponent.height)
            const fieldEdge=plane.mapToItem(workspace,500,10)
            const overlap=handBottom.y-fieldEdge.y
            verify(Math.abs(overlap)<0.5,"对方手牌下边缘应与场地上边缘重合："+overlap)
            verify(rp.y>0 && rp.y+reserve.height<stage.mapToItem(workspace,0,stage.height).y)
            for(const object of [history, info, reserve, chat]) {
                const p = object.mapToItem(ui.contentItem, 0, 0)
                verify(p.x >= 0 && p.y >= 0)
                const edge = object.mapToItem(ui.contentItem,object.width,object.height)
                verify(edge.x <= ui.width)
                verify(edge.y <= ui.height,object.objectName+" 超出窗口："+edge.y+" / "+ui.height)
            }
        }
        // 最后运行真实消息驱动的布局检查，避免改变前面示例场面的测试条件。
        function test_zzReconnectKnownCards_data() {
            return [{tag:"unchanged",draw:false},{tag:"draw",draw:true}]
        }
        function test_zzReconnectKnownCards(row) {
            const s=client.session, old=s.handMemory
            const send=hex=>testDriver.sendFixtureMessage(hex)
            testDriver.startSideLobby()
            try {
                s.handMemory=true
                tryCompare(s,"joined",true)
                testDriver.showRoomSeats(false)
                verify(s.submitDeckData({main:Array(40).fill(89631139),extra:[],side:[]}))
                testDriver.sideTransition(true)
                send("040005401f0000401f000028000f0028000f00")
                send("2800");send("290400")
                send("5a010322489900a3a9570500000000")
                send("3200000000010200000108020800000000")
                if(row.draw) {
                    // 我方怪兽使用单卡一次的效果，断线期间对方抽一张。
                    send("32aef4cc02000000000004020100000000")
                    send("46aef4cc0200040201000402e04acf2c01")
                    send("4701");send("4801");send("4901");send("4a")
                }
                send("03")
                const hand=()=>client.scene.opponentHand[0]
                const back=()=>client.scene.opponentSpells[2]
                tryVerify(()=>hand()?.code===89631139 && back()?.code===10045474)
                tryCompare(item("duelAnimations"),"activeCount",0)
                testDriver.disconnectFixture()
                tryCompare(s,"joined",false)
                const reconnect=item("reconnectDuelButton")
                tryCompare(reconnect,"visible",true)
                mouseClick(reconnect)
                tryCompare(s,"reconnecting",true)
                tryVerify(()=>testDriver.receivedTagParameter("fixture"))
                testDriver.showRoomSeats(false)
                testDriver.sideTransition(true)
                send("040005401f0000401f0000"+"00".repeat(8))
                send("2800");send("290400")
                const own=row.draw?"0000010100"+"00".repeat(12):"00".repeat(15)
                send("a205401f0000"+own+"280000000f00"
                    +"401f0000"+"00".repeat(9)+"0108"+"00".repeat(5)+(row.draw?"2403":"2502")+"00000f0000")
                if(row.draw)send("070004021000000003000000aef4cc0200040201")
                send("060102"+"0800000000000000".repeat(row.draw?3:2))
                testDriver.roomPacket(0x30,"")
                tryVerify(()=>s.joined && !s.reconnecting)
                if(row.draw) {
                    const monster=item("card-"+client.scene.ownMonsters[2].instance)
                    mouseMove(monster,monster.width/2,monster.height/2)
                    tryVerify(()=>client.detail.code===46986414)
                    if(captureDirectory) {
                        wait(600)
                        verify(testDriver.captureScene(ui.contentItem,captureDirectory+"/reconnect-effect.png"))
                    }
                    compare(client.detail.effectUses.length,1)
                    verify(client.detail.effectUses[0].sameInstance)
                    compare(item("cardInformationPanel").usedSpans.length,1)
                    compare(client.scene.opponentHand.length,3)
                    verify(!client.scene.opponentHand[2].code)
                }
                compare(back().code,10045474)
                compare(hand().code,89631139)
                verify(!client.scene.opponentHand[1].code)
                const card=item("card-"+back().instance)
                mouseMove(card,card.width/2,card.height/2)
                tryVerify(()=>client.detail.code===10045474 && client.detail.inferred)
                tryVerify(()=>card.hoverTip.visible)
                verify(card.hoverTip.text.includes("位置为推测"))
                if(captureDirectory && !row.draw) {
                    for(const data of test_layout_data().slice(0,3)) {
                        ui.width=data.w;ui.height=data.h
                        waitForRendering(ui.contentItem)
                        mouseMove(card,card.width/2,card.height/2)
                        wait(900)
                        verify(testDriver.captureScene(ui.contentItem,captureDirectory+"/reconnect-"+data.tag+".png"))
                    }
                }
            } finally {s.leave();s.handMemory=old}
        }
        function test_zzInfernoidSumSelection() {
            const ctl=item("duelInteraction"), tray=ctl.gallery
            testDriver.startSideLobby()
            try {
                tryCompare(client.session,"joined",true)
                testDriver.sideTransition(true)
                testDriver.roomPacket(1,"040005401f0000401f000028000f0028000f00")
                tryCompare(client.session,"inDuel",true)
                // 炼狱的狂宴：9、6、5、3、2 和两张 1 星，最多三张合计 8。
                testDriver.sendFixtureMessage("1700000800000001030007"
                    +"67ab65010001000900000061afb9050001010600000015dc890100010205000000"
                    +"800a1a030001030300000091418d0100010402000000c35a130200010501000000c35a130200010601000000")
                tryCompare(tray,"opened",true)
                const indices=()=>tray.entries.map(e=>e.index).sort()
                const pick=i=>{waitForRendering(tray);mouseClick(findChild(tray,"galleryCard-"+i))}
                const initial=indices()
                pick(1)
                compare(ctl.selected,[1])
                compare(indices(),[1,4,5,6],"6 星后只能再选 2 星或两张 1 星")
                compare(ctl.sumProgress,"合计 6 / 8")
                compare(initial,[1,2,3,4,5,6])
                ctl.toggle(2)
                compare(ctl.selected,[1],"已失效的点击不能选入 5 星")
                pick(6)
                compare(indices(),[1,5,6])
                compare(ctl.sumProgress,"合计 7 / 8")
                mouseClick(ui.contentItem,60,520,Qt.RightButton)
                compare(indices(),[1,4,5,6])
                compare(ctl.sumProgress,"合计 6 / 8")
                pick(4)
                tryCompare(tray,"visible",false)
                compare(client.session.request.serial,undefined)
            } finally {client.session.leave()}
        }
        function test_zzSideDeckingOpensAndRestoresDraft() {
            testDriver.startSideLobby();tryCompare(client.session,"joined",true)
            const deck={main:Array(40).fill(89631139),extra:Array(15).fill(44508094),side:[14558127,23995346,...Array(13).fill(46986414)]}
            verify(client.session.submitDeckData(deck))
            const room=item("connectionDialog")
            verify(!room.visible)
            compare(findChild(room.contentItem,"roomDeckControls"),null)
            verify(item("roomLobbyControls").visible)
            client.deckEditor.clear();client.deckEditor.add(46986414)
            const draft=client.deckEditor.data
            const startGame=number=>{
                testDriver.sideTransition(true)
                testDriver.roomPacket(1,"040005401f0000401f000028000f0028000f00")
                tryVerify(()=>client.session.info.gameNumber===number && !item("homeTransition").moving)
            }
            startGame(1)
            testDriver.sideTransition(false)
            tryCompare(client.session,"siding",true)
            const dialog=item("deckEditorDialog");tryCompare(dialog,"opened",true)
            tryCompare(room,"visible",false)
            compare(findChild(room.contentItem,"roomDeckControls"),null)
            verify(!item("roomLobbyControls").visible)
            verify(ui.unfinishedDuel,"换备期间仍属于未完成的比赛")
            verify(client.deckEditor.siding)
            const submit=findChild(dialog.contentItem,"submitSideButton")
            const sort=item("sortSideButton"),reset=item("resetSideButton")
            compare(reset.text,"重置")
            verify(reset.dangerous)
            verify(!item("deckQuickHints").visible && !item("deckShortcutButton").visible)
            function restoreFirstDeck() {
                mouseClick(reset)
                compare(client.deckEditor.data,deck,"单击重置直接恢复 G1 的主卡组、额外卡组和副卡组及其顺序")
            }
            waitForRendering(ui.contentItem)
            mouseMove(dialog,10,10)
            verify(!item("playerFrame-0").ToolTip.visible,"换备面板挡住下层玩家提示")
            const positions=()=>[0,1,2].map(i=>boundsOf(item("editorZone-"+i),dialog))
            const card=(zone,i)=>item("editorCardMouse-"+zone+"-"+i)
            function shift(zone,i) {
                mouseClick(card(zone,i),5,5,Qt.LeftButton,Qt.ShiftModifier)
                waitForRendering(ui.contentItem)
            }
            // 同宽窗口逐步拉高，按屏幕上的实际卡宽比较，包含界面缩放。
            let landscapeWidth = 0
            for (const [height,columns,otherRows] of [[810,10,1],[1000,10,1],[1080,10,2],[1440,8,2],[1920,7,2],[2560,6,2]]) {
                ui.width=1440;ui.height=height;waitForRendering(ui.contentItem)
                const first=card(0,0)
                const visibleWidth=first.mapToItem(ui.contentItem,first.width,0).x-first.mapToItem(ui.contentItem,0,0).x
                if (height===810) landscapeWidth=visibleWidth
                verify(landscapeWidth>0 && visibleWidth>=landscapeWidth,"换备卡图不应小于同宽 16:9 窗口")
                compare(item("editorZone-0").columns,columns)
                for (const zone of [1,2]) {
                    const grid=item("editorZone-"+zone)
                    compare(grid.rows,otherRows)
                    verify(grid.step>=first.width*0.65,"额外和副卡保留足够的可点击区域")
                    const last=card(zone,14)
                    verify(last.mapToItem(grid,last.width,last.height).y<=grid.height+0.01)
                }
            }
            for(const [width,height,compact] of [[1100,760,false],[1440,1440,true],[2560,1377,false]]) {
                ui.width=width;ui.height=height;waitForRendering(ui.contentItem)
                const bounds=positions(),main=item("editorZone-0"),extra=item("editorZone-1"),side=item("editorZone-2")
                const [sx,sy,sw,sh]=boundsOf(sort,dialog),[rx,ry,rw,rh]=boundsOf(reset,dialog)
                const [tx,ty,tw]=boundsOf(submit,dialog)
                verify(ry+rh<=bounds[0][1] && rx>dialog.width/2,"重置放在卡片上方右侧")
                verify(Math.abs(rx+rw-tx-tw)<1,"重置与换备完成右侧对齐")
                verify(sx+sw<dialog.width/2 && sy===ty && sy>=bounds[2][1]+bounds[2][3],"排序独占左下角")
                compare(card(0,0).width,card(1,0).width);compare(card(1,0).width,card(2,0).width)
                verify(main.step>card(0,0).width)
                if (compact) {
                    compare(main.columns,8)
                    verify(extra.step>card(1,0).width && side.step>card(2,0).width)
                    verify(card(1,14).mapToItem(extra,0,0).y>card(1,0).height)
                    verify(card(2,14).mapToItem(side,0,0).y>card(2,0).height)
                } else {
                    compare(main.columns,10)
                    verify(extra.step<card(1,0).width && side.step<card(2,0).width)
                }
                compare(client.deckEditor.sections.map(s=>s.targetCount),[40,15,15])
                shift(2,0);tryCompare(main,"columns",compact?9:11);verify(!submit.enabled)
                compare(item("exchangeCount-0").text,"41")
                compare(boundsOf(reset,dialog),[rx,ry,rw,rh],"换备提示不挤动重置入口")
                verify(reset.enabled)
                compare(positions(),bounds)
                compare(card(0,40).mapToItem(main,0,0).y,card(0,compact?36:33).mapToItem(main,0,0).y)
                compare(card(0,40).mapToItem(main,0,0).x,card(0,compact?4:7).mapToItem(main,0,0).x)
                verify(main.contentHeight<=main.height && main.step<card(0,0).width)
                shift(2,0);tryCompare(extra,"columns",compact?8:16)
                compare(client.deckEditor.data.extra[15],23995346)
                verify(extra.contentHeight<=extra.height);compare(positions(),bounds)
                wait(150)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/side-pending-"+width+".png")
                mouseClick(card(1,0),5,5,Qt.RightButton)
                waitForRendering(ui.contentItem)
                shift(0,0);tryCompare(submit,"enabled",true)
                compare(client.deckEditor.data.side[13],44508094)
                compare(client.deckEditor.data.main[39],14558127)
                // 原重置按钮的中心点现在应为空白，点偏也不能影响换备。
                const exchanged=client.deckEditor.data
                mouseClick(dialog,sx+sw*1.5+8,sy+sh/2)
                compare(client.deckEditor.data,exchanged)
                mouseMove(reset,reset.width/2,reset.height/2)
                tryCompare(reset,"hovered",true)
                wait(reset.ToolTip.delay+30)
                verify(!reset.ToolTip.visible)
                restoreFirstDeck()
                waitForRendering(ui.contentItem)
            }
            const original=positions()
            function rightClick(zone,index) {
                mouseClick(card(zone,index),5,5,Qt.RightButton)
                waitForRendering(ui.contentItem)
            }
            rightClick(2,1)
            compare(client.deckEditor.data.extra[15],23995346);verify(!submit.enabled)
            rightClick(1,0)
            compare(client.deckEditor.data.extra.length,15);verify(submit.enabled)
            rightClick(0,0)
            compare(client.deckEditor.data.side.length,16);verify(!submit.enabled)
            rightClick(2,0)
            compare(client.deckEditor.data.main[39],14558127);verify(submit.enabled)
            compare(positions(),original)
            const beforeSort=client.deckEditor.data
            mouseClick(sort)
            for(const zone of ["main","extra","side"])
                compare(client.deckEditor.data[zone],client.deckEditor.sortedCodes(beforeSort[zone]))
            verify(!findChild(dialog,"viewSideFieldButton"))
            verify(!findChild(ui.contentItem,"resumeSideDeck"))
            ui.requestActivate()
            tryCompare(ui,"active",true)
            keyClick(Qt.Key_Escape)
            verify(dialog.opened,"换备期间不能返回场地")
            restoreFirstDeck()
            waitForRendering(ui.contentItem)
            testDriver.dragCard(card(0,0),item("editorZone-2"));tryCompare(submit,"enabled",false)
            compare(item("editorZone-2").columns,16)
            waitForRendering(ui.contentItem)
            compare(positions(),original,"换备数量提示不能挤动三个区域")
            verify(client.deckEditor.move(2,0,0));verify(submit.enabled)
            verify(client.deckEditor.move(2,0,1))
            verify(client.deckEditor.move(1,0,2))
            compare(client.deckEditor.data.main[39],14558127)
            compare(client.deckEditor.data.extra[14],23995346)
            wait(150)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/side-deck.png")
            mouseClick(submit);tryCompare(client.session,"sideSubmitted",true);verify(!submit.enabled)
            tryCompare(dialog,"visible",false)
            tryCompare(item("sideWaiting"),"visible",true)
            compare(item("sideWaiting").text,"等待对手更换备牌")
            verify(!item("resetSideButton").enabled)
            const submitted=client.deckEditor.data
            testDriver.roomPacket(0x02,"0300000000000000")
            tryCompare(dialog,"opened",true)
            compare(client.deckEditor.data,submitted,"换备退回后保留提交的修改")
            verify(!item("duelAnimations").collectingSide && !item("sideWaiting").visible)
            waitForRendering(ui.contentItem)
            compare(positions(),original,"退回后保留换备布局")
            mouseClick(submit);tryCompare(client.session,"sideSubmitted",true)
            tryCompare(dialog,"visible",false)
            // 服务端先单独通知我方牌表通过，另一位玩家仍在换备。
            testDriver.sideTransition(true)
            tryCompare(client.session,"siding",false)
            waitForRendering(ui.contentItem)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/side-accepted.png")
            verify(item("sideWaiting").visible,"我方换备通过后仍须显示等待对手更换备牌")
            verifyFieldCenter(item("sideWaiting"))
            verify(!item("chainQuestion").visible)
            testDriver.roomPacket(0x22,"0100")
            tryVerify(()=>client.session.info.watchers===1)
            verify(item("sideWaiting").visible)
            testDriver.roomPacket(1,"040005401f0000401f000028000f0028000f00")
            tryVerify(()=>client.session.info.gameNumber===2)
            verify(!item("sideWaiting").visible)
            tryCompare(dialog,"visible",false)
            compare(client.deckEditor.data,draft);verify(client.deckEditor.dirty)
            testDriver.sideTransition(false)
            tryCompare(dialog,"opened",true)
            waitForRendering(ui.contentItem)
            compare(client.deckEditor.data,submitted,"G3 换备从 G2 实际使用的牌表开始")
            restoreFirstDeck()
            verify(submit.enabled)
            mouseClick(submit);tryCompare(client.session,"sideSubmitted",true)
            testDriver.sideTransition(true)
            tryCompare(dialog,"visible",false)
            tryCompare(item("sideWaiting"),"visible",true)
            testDriver.roomPacket(4,"")
            tryVerify(()=>client.session.request.mode==="turnOrder")
            const opening=item("openingDuel")
            tryCompare(opening,"ordering",true)
            tryCompare(opening,"visible",true)
            verify(!item("sideWaiting").visible && !item("responseDialog").visible)
            mouseClick(findChild(opening,"openingOrder-0"))
            tryVerify(()=>client.session.request.mode!=="turnOrder")
            tryCompare(item("sideWaiting"),"visible",true)
            compare(item("sideWaiting").text,"等待下一局开始")
            testDriver.roomPacket(1,"040005401f0000401f000028000f0028000f00")
            tryVerify(()=>client.session.info.gameNumber===3)
            verify(!item("sideWaiting").visible)
            tryCompare(dialog,"visible",false)
            compare(client.session.submittedDeck,deck)
            compare(client.deckEditor.data,draft);verify(client.deckEditor.dirty)
            const closingRequest=JSON.stringify(client.session.request)
            ui.close();tryCompare(item("exitDialog"),"opened",true);verify(ui.visible)
            mouseClick(findChild(item("exitDialog").contentItem,"exitCancelButton"))
            tryCompare(item("exitDialog"),"visible",false)
            compare(JSON.stringify(client.session.request),closingRequest)
            client.session.leave()
        }
        function checkOwnHandShuffle() {
            const motion=item("duelAnimations")
            tryCompare(motion,"activeCount",0)
            const old=client.scene.ownHand
            compare(old.length,5)
            testDriver.sendFixtureMessage("3222489900000122000002050100000000")
            tryVerify(()=>client.scene.ownHand.length===6)
            tryCompare(motion,"activeCount",0)
            testDriver.sendFixtureMessage("1f00010122489900000205")
            testDriver.sendFixtureMessage("21000622489900"+"a3a95705".repeat(5))
            tryVerify(()=>motion.flights.filter(f=>f.motion==="move").length===2)
            const sliding=motion.flights.filter(f=>f.motion==="move")
            const clock=sliding[0].moveClock
            verify(clock && sliding[1].moveClock===clock)
            clock.pause()
            for(const t of [0,0.25,0.5,0.8,1]) {
                for(const f of sliding) {
                    f.progress=t
                    verify(!f.presentedCard.concealed && !f.flip)
                    compare(f.presentedCard.backOpacity,0)
                    compare(f.faceAngle,0)
                }
                if(captureDirectory && t===0.25)grabImage(ui.contentItem).save(captureDirectory+"/own-hand-slide.png")
            }
            clock.resume()
            tryCompare(motion,"activeCount",0)
            compare(client.scene.ownHand[0].code,10045474)
        }
        function checkOpponentHandMemory() {
            const animation=item("duelAnimations")
            const hand=()=>client.scene.opponentHand
            compare(hand().length,5)
            testDriver.sendFixtureMessage("1f000101a3a95705010200")
            testDriver.sendFixtureMessage("210105"+"00000000".repeat(5))
            testDriver.sendFixtureMessage("060102"+"0800000000000000".repeat(5))
            tryVerify(()=>hand()[0].inferred===true)
            tryCompare(animation,"activeCount",0)
            const remembered=item("card-"+hand()[0].instance)
            compare(remembered.cardData.code,89631139)
            compare(remembered.contentItem.opacity,1)
            compare(remembered.backOpacity,1)
            verify(item("card-"+hand()[1].instance).concealed)
            mouseMove(remembered,remembered.width/2,remembered.height/2)
            tryVerify(()=>client.detail.code===89631139 && client.detail.inferred)
            tryVerify(()=>remembered.hoverTip.visible)
            verify(remembered.hoverTip.text.includes("位置为推测"))
            if(captureDirectory){wait(150);grabImage(ui.contentItem).save(captureDirectory+"/opponent-hand-memory.png")}
            testDriver.sendFixtureMessage("3200000000010204000101000800000000")
            tryVerify(()=>hand().length===4 && hand().every(c=>!c.code))
            tryVerify(()=>!client.detail.code)
        }
        function checkConfirmedOpponentHand() {
            const gallery=item("cardChoiceGallery"), session=client.session
            const send=hex=>testDriver.sendFixtureMessage(hex)
            // 三战之才、强引的番兵先确认手牌，选牌包只带位置。候选顺序与手牌相反，保留同名卡。
            const pick="0f0000010104"+[3,2,1,0].map(i=>"0000000001020"+i+"00").join("")
            const oldArt=ui.appearance.showKnownArt
            try {
                ui.appearance.showKnownArt=false
                send("1f000004a3a9570501020022489900010201af23de00010202a3a95705010203")
                send("020300fb010000")
                send(pick)
                tryCompare(gallery,"visible",true)
                compare(gallery.title,"对方手牌")
                compare(gallery.entries.length,4)
                for(let i=0;i<4;++i) {
                    const card=findChild(gallery,"galleryCard-"+i)
                    verify(card && !card.concealed && !card.knownBackAmount)
                    compare(gallery.entries[i].instance,client.scene.opponentHand[3-i].instance)
                    compare(card.cardData.code,[89631139,14558127,10045474,89631139][i])
                }
                const choice=findChild(gallery,"galleryCard-1")
                mouseMove(choice,choice.width/2,choice.height/2)
                tryVerify(()=>client.detail.code===14558127)
                mouseClick(choice)
                tryVerify(()=>!session.request.message && !gallery.opened)

                // 洗手后只剩推测，匿名询问仍在手牌行盲选。
                send("210104"+"00000000".repeat(4))
                send(pick)
                tryVerify(()=>session.request.message===15 && client.scene.opponentHand[0].inferred)
                verify(session.request.options.every(o=>!o.code))
                verify(item("duelInteraction").directSelection && !gallery.opened)
                const hidden=item("card-"+client.scene.opponentHand[0].instance)
                verify(hidden.concealed)
                mouseClick(hidden)
                tryVerify(()=>!session.request.message)
            } finally { ui.appearance.showKnownArt=oldArt }
        }
        function checkChainMarkers() {
            const strip=item("chainMarkers"),animation=item("duelAnimations")
            const spell=client.scene.ownSpells[1]
            testDriver.sendFixtureMessage("46ee25fe04000801000008010000000001")
            tryVerify(()=>strip.links.length===1)
            const first=item("chainMarker-1")
            compare(first.link.code,spell.code)
            compare(first.link.confirmed,false)
            verify(animation.flights.some(f=>f.style==="activate" && f.card.code===spell.code))
            testDriver.sendFixtureMessage("4701")
            tryVerify(()=>first.link.confirmed)
            compare(item("chainMarker-1"),first)
            testDriver.sendFixtureMessage("46a3a95705000401000140000000000002")
            tryVerify(()=>strip.links.length===2)
            testDriver.sendFixtureMessage("4702")
            compare(findChild(animation,"chainNumber-2"),null)
            const second=item("chainMarker-2")
            verify(second && second.link.player===1 && second.link.location===64)
            mouseMove(second,second.width/2,second.height/2)
            tryVerify(()=>client.detail.code===89631139)
            const firstCard=()=>findChild(item("duelField"),"card-"+spell.instance)
            const secondCard=()=>findChild(item("duelField"),"card-"+second.link.instance)
            tryVerify(()=>secondCard().effectActive && !firstCard().effectActive)
            tryVerify(()=>first.visible && !firstCard().effectActive)
            const earlier=item("chainMarker-1")
            mouseMove(earlier,earlier.width/2,earlier.height/2)
            tryVerify(()=>firstCard().effectActive && !secondCard().effectActive)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/hover-source.png")
            mouseMove(item("centerOverlay"),3,3)
            tryVerify(()=>secondCard().effectActive && !firstCard().effectActive)
            // 翻看其他牌堆时，中央选卡的已选项和滚动位置保持不动。
            const ctl=item("duelInteraction")
            testDriver.sendFixtureMessage("0f000002023c"+"a3a9570500010000".repeat(60))
            tryCompare(ctl.gallery,"visible",true)
            const grid=findChild(ctl.gallery.contentItem,"galleryGrid")
            // 等待列表定位后再开始手动滚动。
            tryVerify(()=>grid.contentHeight>grid.height+78)
            verify(first.visible && second.visible,JSON.stringify(strip.links))
            verifyFieldCenter(ctl.gallery)
            waitForRendering(grid)
            mouseClick(findChild(grid,"galleryCard-0"),8,40)
            compare(ctl.selected,[0])
            grid.contentY=78
            waitForRendering(grid)
            compare(grid.contentY,78)
            ctl.browseZone(1,16)
            tryCompare(ctl.pileView,"visible",true)
            verify(!ctl.gallery.visible && ctl.gallery.opened && first.visible && second.visible)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/inspect-chain.png")
            ctl.pileView.close()
            verify(ctl.gallery.visible)
            compare(ctl.selected,[0])
            compare(grid.contentY,78)
            grid.contentY=0
            mouseClick(findChild(grid,"galleryCard-1"),8,40)
            tryVerify(()=>client.session.request.serial===undefined)
            testDriver.sendFixtureMessage("4802")
            tryVerify(()=>second.link.resolving)
            testDriver.sendFixtureMessage("4902")
            tryCompare(second,"visible",false)
            verify(first.visible && second.link.solved)
            tryVerify(()=>first.visible && !firstCard().effectActive)
            testDriver.sendFixtureMessage("4801")
            tryVerify(()=>firstCard().effectActive)
            testDriver.sendFixtureMessage("4c01")
            tryVerify(()=>!firstCard().effectActive)
            tryVerify(()=>strip.links[0].negated===true)
            verify(!first.visible && !second.visible)
            const source=()=>findChild(item("duelField"),"card-"+spell.instance)
            verify(source().muted)
            tryCompare(findChild(source(),"negationFilter").item,"status",Image.Ready)
            const show=animation.flights.find(f=>f.negated && f.card.code===spell.code)
            verify(!!show && show.motion==="localCue" && show.instance===spell.instance)
            compare(findChild(show,"presentedCard"),null)
            verify(!animation.movingInstances.includes(spell.instance))
            testDriver.sendFixtureMessage("4901")
            tryVerify(()=>strip.active.length===0)
            tryVerify(()=>!source().muted)
            testDriver.finishChainActivity()
            tryVerify(()=>strip.links.length===0)
            compare(findChild(item("centerOverlay"),"setOpacityControls"),null)
        }
        function checkTimingTransition() {
            // 与正式客户端一致，等阶段播报退场交帧后才分发下一条消息。
            testDriver.enablePracticeAnimations()
            const clock=item("timingClock"), question=item("chainQuestionText"), stage=item("duelStage")
            const cue=item("chainQuestion"), decline=item("chainDecline"), control=item("duelInteraction")
            tryCompare(item("responseDialog"),"visible",false)
            const response="10000101"+"00".repeat(10)
            const ribbon=item("duelBanner")
            testDriver.sendFixtureMessage("290800")
            tryCompare(ribbon,"text","战斗阶段")
            tryCompare(ribbon,"opacity",1)
            verify(!cue.visible)
            verifyFieldCenter(ribbon)
            verify(!item("duelAnimations").transitionBusy)
            if(captureDirectory) {
                grabImage(ui.contentItem).save(captureDirectory+"/battle-phase.png")
            }
            compare(ribbon.duration,400)
            testDriver.sendFixtureMessage("290200")
            testDriver.sendFixtureMessage(response+"a3a957050002000000000000")
            tryCompare(ribbon,"text","准备阶段")
            tryCompare(ribbon,"opacity",1)
            compare(ribbon.duration,400)
            verify(ribbon.visible && !cue.visible && !decline.visible)
            tryCompare(decline,"visible",true)
            verify(decline.enabled && !ribbon.playing && !item("duelAnimations").pendingDisplayFrame)
            compare(question.plain,"自由时点，是否发动效果？")
            verify(question.text.includes("自由时点</font>，是否发动效果？"))
            compare(decline.text,"否")
            compare(control.phaseName,"准备阶段")
            compare(item("currentPhaseIndicator").text,"准备阶段")
            verify(!findChild(item("currentPhaseIndicator"),"phaseCaption"),"局数回合牌上方不重复显示中文阶段名")
            compare(ribbon.opacity,0,"阶段播报退场后才显示询问")
            verify(cue.visible)
            compare(item("timingEvent").text,"自由时点")
            verify(control.activatable(client.scene.ownHand[0].instance))
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/free-response.png")
            const oldWidth=ui.width,oldHeight=ui.height
            for(const [w,h] of [[1920,1080],[1440,940],[1100,760]]) {
                ui.width=w;ui.height=h;waitForRendering(ui.contentItem)
                verifyCenterCue(cue)
                compare(question.font.pixelSize,21)
                compare(question.font.weight,Font.DemiBold)
                compare(cue.height,78)
                verify(decline.font.pixelSize>=17 && decline.font.pixelSize<question.font.pixelSize)
                verify(cue.width>=question.contentWidth+30)
                verify(cue.mapToItem(clock,0,cue.height).y<0,"中央询问与时点文字之间要留空隙")
                verify(decline.mapToItem(question,0,0).x>=question.width+5)
                verify(decline.mapToItem(cue,0,decline.height).y<=cue.height)
                if(captureDirectory && w===1920)grabImage(ui.contentItem).save(captureDirectory+"/response-wide.png")
                if(captureDirectory && w===1440) {
                    const card=findChild(item("ownHandRow"),"card-"+client.scene.ownHand[0].instance)
                    mouseMove(card,card.width/2,card.height/2)
                    tryVerify(()=>card.hovered && card.waveSurface.y<=card.y-card.height*0.15)
                    grabImage(ui.contentItem).save(captureDirectory+"/hand-lift.png")
                    mouseMove(item("centerOverlay"),12,120)
                }
                const phase=item("currentPhaseIndicator"), timing=item("timingEvent")
                verify(phase.visible && phase.opacity>0 && !phase.truncated)
                verify(timing.font.pixelSize>=28 && !timing.truncated)
                verify(timing.contentWidth<=clock.width)
                compare(timing.lineCount,1)
                verify(clock.x+clock.width<stage.width/2 && clock.y>stage.height*0.65)
                verify(clock.x+clock.width<item("ownHandRow").leftInset)
                verify(item("duelHistory").mapToItem(clock,0,0).x>clock.width)
                verify(!question.truncated)
                if(captureDirectory && w===1100)grabImage(ui.contentItem).save(captureDirectory+"/standby-response.png")
            }
            const occupied=control.extraOccupied, openSize=Qt.size(cue.width,cue.height)
            control.extraOccupied=true
            waitForRendering(stage)
            verifyCenterCue(cue)
            compare(Qt.size(cue.width,cue.height),openSize)
            verify(cue.width*cue.scale>control.cellWidth && decline.width*cue.scale<cue.width*cue.scale)
            verify(decline.visible && !question.truncated && decline.implicitWidth<=decline.width)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/compact-response.png")
            control.extraOccupied=Qt.binding(()=> (ui.scene.extraMonsters || []).some(c=>!!c.instance))
            compare(control.extraOccupied,occupied)
            waitForRendering(stage)
            mouseClick(item("chainYes"))
            tryCompare(cue,"visible",false)
            verify(clock.visible,"进入选卡后恢复手牌旁的时点")
            const serial=client.session.request.serial
            mouseClick(findChild(item("ownHandRow"),"card-"+client.scene.ownHand[0].instance))
            compare(client.session.request.serial,serial)
            tryCompare(control.menu,"opened",true)
            mouseClick(control.menu.contentItem,10,10,Qt.RightButton)
            verify(control.menu.opened)
            mouseClick(stage,40,220)
            tryCompare(control.menu,"visible",false)
            verify(!cue.visible && client.session.request.serial===serial)
            mouseClick(stage,40,220,Qt.RightButton)
            tryCompare(cue,"visible",true)
            mouseClick(decline,decline.width/2,decline.height/2,Qt.RightButton)
            tryVerify(()=>client.session.request.serial===undefined)
            waitForRendering(ui.contentItem)
            const chatLayout=boundsOf(item("chatPanel"),ui.contentItem)
            testDriver.sendFixtureMessage("290400")
            testDriver.sendFixtureMessage("3f")
            testDriver.sendFixtureMessage("0c00a3a9570500040100dd000000")
            const popup=item("responseDialog")
            tryCompare(popup,"opened",true)
            for (const action of item("duelActionRow").children)
                verify(!action.visible, "底栏询问已打开时，顶部不应重复显示操作入口")
            compare(boundsOf(item("chatPanel"),ui.contentItem),chatLayout)
            verifyFieldCenter(popup.background)
            verify(!findChild(popup.contentItem,"effectSourceCard"))
            verify(popup.height<=90 && popup.standardEffect)
            compare(findChild(popup.contentItem,"effectAnswer-0").text,"发动效果")
            const noEffect=findChild(popup.contentItem,"effectAnswer-1")
            compare(noEffect.text,"不发动")
            verify(noEffect.visible && noEffect.enabled && noEffect.height>=44)
            const source=findChild(item("duelField"),"card-"+client.session.request.highlightInstance)
            verify(source && source.effectQuestion && findChild(source,"cardRimLoader").active,
                   "明确询问某张卡时应在原位高亮这个实例")
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/trigger-effect.png")
            verify(!findChild(source,"fieldTrigger"))
            mouseClick(findChild(popup.contentItem,"effectAnswer-0"))
            tryVerify(()=>client.session.request.serial===undefined)
            tryCompare(popup,"visible",false)
            verify(!control.menu.visible)
            testDriver.sendFixtureMessage("0c00a3a9570500040100dd000000")
            tryCompare(popup,"opened",true)
            control.activateZone(0,64)
            tryCompare(control.pileView,"opened",true)
            tryCompare(popup,"visible",false)
            control.cancelOrFinish()
            verify(control.pileView.opened)
            mouseClick(item("duelStage"),36,50)
            tryCompare(popup,"opened",true)
            verifyFieldCenter(popup.background)
            mouseClick(noEffect)
            tryVerify(()=>client.session.request.serial===undefined)
            tryCompare(popup,"visible",false)
            testDriver.sendFixtureMessage("0c00a3a9570500040100dd000000")
            tryCompare(popup,"opened",true)
            tryVerify(()=>popup.rightClickTarget()===client.session.request.serial)
            mouseClick(noEffect,noEffect.width/2,noEffect.height/2,Qt.RightButton)
            tryCompare(popup,"visible",false)
            testDriver.sendFixtureMessage(response+"224899000010000000000000")
            tryCompare(decline,"visible",true)
            compare(question.plain,"特殊召唤成功时，是否发动效果？")
            verify(question.text.includes("特殊召唤成功时</font>，是否发动效果？"))
            verifyFieldCenter(cue)
            verify(control.zoneActivatable(0,16))
            verify(!control.zoneActivatable(0,64))
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/summon-response.png")
            const field=item("duelField")
            control.browseZone(0,16)
            try {
                const browser=control.pileView
                tryCompare(browser,"visible",true)
                const graveId=client.scene.ownGrave[0].instance
                verify(!!findChild(browser,"card-"+graveId))
                verify(cue.visible && cue.mapToItem(browser,0,0).y>=browser.height)
                verify(browser.visible && control.chainAsking)
                mouseClick(item("duelStage"),36,50)
                tryCompare(cue,"visible",true)
                mouseClick(item("chainYes"))
                mouseClick(item("pile-0-16"))
                tryCompare(browser,"visible",true)
                tryCompare(cue,"visible",false)
                verify(!control.menu.visible && client.session.request.message===16)
                verify(findChild(findChild(browser,"card-"+graveId),"cardActivityLoader").active)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/grave-actions.png")
                mouseClick(item("duelStage"),36,50)
                tryCompare(browser,"visible",false)
                control.cancelOrFinish()
                tryCompare(cue,"visible",true)
            } finally {control.pileView.close()}
            verify(item("cardPile-0-16").visible)
            tryCompare(item("timingEvent"),"text","特殊召唤成功时")
            compare(item("timingEvent").lineCount,1)
            verify(!item("timingEvent").truncated && item("timingEvent").contentWidth<=clock.width)
            control.activateZone(0,64)
            tryCompare(control.pileView,"opened",true)
            verify(control.pileView.viewOnlyResponse)
            verify(!cue.visible && item("responseDock").width===0)
            verify(!cue.visible)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/response-extra.png")
            mouseClick(item("duelStage"),36,50)
            tryCompare(control.pileView,"visible",false)
            verifyCenterCue(cue)
            verify(cue.visible)
            compare(client.session.request.message,16)
            tryVerify(()=>popup.rightClickTarget()===client.session.request.serial)
            mouseClick(decline,decline.width/2,decline.height/2,Qt.RightButton)
            tryVerify(()=>client.session.request.serial===undefined)
            // 同一张墓地卡仍可发动，额外卡组这时才收到特殊召唤指令。
            testDriver.sendFixtureMessage("0b000001a3a95705004000000000012248990000100000000000010100")
            tryVerify(()=>control.commandRequest)
            verify(!cue.visible && !control.chainAsking)
            compare(item("timingEvent").text,"自由行动")
            verify(control.zoneActivatable(0,16) && control.zoneActivatable(0,64))
            verify(!decline.visible && findChild(item("centerOverlay"),"cardResponseActions")===null)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/normal-action.png")
            control.activateZone(0,64)
            tryCompare(control.pileView,"opened",true)
            verify(!control.pileView.viewOnlyResponse)
            mouseClick(findChild(control.pileView.contentItem,"extraDeckCard-0"))
            tryVerify(()=>client.session.request.serial===undefined)
            ui.width=oldWidth;ui.height=oldHeight
        }
        function checkGraveTargetHover() {
            mouseMove(item("centerOverlay"),12,120)
            // 保留另一组场上对象关系，验证只有当前一对框同步运动。
            testDriver.sendFixtureMessage("600004010001040200")
            // 我方发动死者苏生，以对方墓地中间一张卡为对象。
            testDriver.sendFixtureMessage("32ee25fe04000000000008010100000000")
            testDriver.sendFixtureMessage("46ee25fe04000801000008010000000001")
            testDriver.sendFixtureMessage("530101100300")
            testDriver.sendFixtureMessage("4701")
            const targetId=client.scene.opponentGrave[3].instance
            tryVerify(()=>client.scene.ownSpells[1].chainRelated.includes(targetId))
            const sourceId=client.scene.ownSpells[1].instance
            tryCompare(item("duelAnimations"),"activeCount",0)
            const source=findChild(item("duelField"),"card-"+sourceId)
            mouseClick(item("pile-1-16"))
            tryCompare(item("pileTray"),"opened",true)
            const target=findChild(item("pileTray"),"card-"+targetId)
            const sourceMark=findChild(source,"cardRelationOutline")
            const targetMark=findChild(target,"cardRelationOutline")
            const otherSource=findChild(item("duelField"),"card-"+client.scene.ownMonsters[1].instance)
            const otherTarget=findChild(item("duelField"),"card-"+client.scene.opponentMonsters[2].instance)
            const otherA=findChild(otherSource,"cardRelationOutline"),otherB=findChild(otherTarget,"cardRelationOutline")
            const targetsOnly=()=>!sourceMark.visible && !otherA.visible && targetMark.visible && otherB.visible
                && targetMark.scale===1 && otherB.scale===1
            verify(targetsOnly(),"无人悬停时只有两个目标有静态框")
            const restingZ=target.parent.z
            waitForRendering(target)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/target-grid.png")
            mouseMove(target,target.width/3,target.height/3)
            tryCompare(client,"hoveredInstance",targetId)
            verify(sourceMark.visible,"悬停对方墓地时发动源也应高亮")
            verify(targetMark.visible,"被悬停的墓地对象应与发动源同时高亮")
            verify(source.effectActive && !target.effectActive)
            tryVerify(()=>sourceMark.scale<0.95)
            compare(sourceMark.scale,targetMark.scale)
            const firstScale=sourceMark.scale
            tryVerify(()=>Math.abs(sourceMark.scale-firstScale)>0.02)
            compare(sourceMark.scale,targetMark.scale)
            verify(!otherA.visible && otherB.visible && otherB.scale===1 && !otherSource.relationFocused && !otherTarget.relationFocused)
            compare(targetMark.width,target.width);compare(targetMark.height,target.height)
            verify(target.parent.z>client.scene.opponentGrave.length,"底栏对象整张置顶")
            verify(!findChild(item("pileTray"),"card-"+client.scene.opponentGrave[1].instance).related,
                   "同名的其他卡没有被取对象")
            mouseMove(otherTarget,otherTarget.width/2,otherTarget.height/2)
            tryVerify(()=>otherA.visible && otherA.scale<0.95)
            compare(otherA.scale,otherB.scale)
            verify(!sourceMark.visible && targetMark.visible && targetMark.scale===1)
            mouseMove(item("centerOverlay"),12,120)
            tryVerify(targetsOnly)
            compare(ui.relationPulse,0)
            compare(target.parent.z,restingZ)
            mouseMove(source,source.width/2,source.height/2)
            tryCompare(client,"hoveredInstance",sourceId)
            verify(targetsOnly(),"只悬停发动卡时不显示来源框，也不带动目标")
            compare(ui.relationFocus,0)
            mouseMove(target,target.width/3,target.height/3)
            tryVerify(()=>sourceMark.visible && sourceMark.scale<0.95)
            testDriver.finishChainActivity()
            tryVerify(()=>!client.scene.ownSpells[1].chainRelated.length)
            verify(!findChild(item("duelField"),"card-"+sourceId).related)
            verify(!findChild(item("pileTray"),"card-"+targetId).related)
            item("pileTray").close()
            verify(client.scene.ownMonsters[1].targetRelated.length===1)
            testDriver.sendFixtureMessage("610004010001040200")
            tryVerify(()=>!client.scene.ownMonsters[1].targetRelated.length)
        }
        function test_zLiveLayoutAndGraveRefresh() {
            // 断线时检查只有一项后果的短确认，避免继承其他用例编辑中的草稿。
            verify(client.deckEditor.open(client.deckFiles()[0].file))
            verify(!client.deckEditor.hasUnsavedDraft)
            testDriver.startLiveFixture()
            tryCompare(client.session, "inDuel", true)
            tryVerify(() => client.scene.ownGrave.length === 6)
            compare(client.session.error, "")
            tryCompare(item("duelAnimations"), "activeCount", 0)
            for(const data of test_layout_data()) {
                test_layout(data)
                const phase = item("currentPhaseIndicator"), gameTurn=item("currentGameTurn")
                const phasePoint = gameTurn.mapToItem(phase, 0, 0)
                verify(phasePoint.y + gameTurn.height <= phase.height)
                verify(item("firstBadge-0").visible)
                verify(item("playerFrame-0").current)
                verify(!item("playerFrame-1").current)
                compare(gameTurn.text,"第 1 回合")
                verify(!gameTurn.font.italic)
                compare(String(gameTurn.color),"#96e7ff")
                compare(client.scene.opponentGrave.length, 6)
                if(captureDirectory && (data.tag === "minimum" || data.tag === "standard" || data.tag === "maximized")) {
                    wait(750)
                    grabImage(ui.contentItem).save(captureDirectory + "/live-" + data.tag + ".png")
                }
            }
            const animation=item("duelAnimations")
            for(const [packet,player,amount,lp] of [["5b00e8030000",0,"−1000",6500],["5c01e8030000",1,"+1000",7200],
                                                   ["6400f4010000",0,"−500",6000],["5e004c1d0000",0,"",7500]]) {
                testDriver.sendFixtureMessage(packet)
                tryCompare(animation,"lifeBusy",true)
                const change=item("playerLifeDelta-"+player)
                compare(change.visible,!!amount)
                if(amount) {
                    compare(change.text,amount)
                    verify(player ? change.color.g>change.color.r : change.color.r>change.color.g)
                }
                compare(animation.activeCount,0,"场地不能再有 LP 飘字")
                verify(animation.transitionBusy && animation.presentationBusy)
                tryCompare(animation,"lifeBusy",false)
                compare(item("playerLife-"+player).text,String(lp))
                compare(change.visible,!!amount)
                if(amount) {
                    compare(change.text,amount)
                    verify(!animation.presentationBusy,"显示变化量不应延长场地等待时间")
                    if(captureDirectory && player===1) {
                        wait(160)
                        grabImage(ui.contentItem).save(captureDirectory+"/life-after-roll.png")
                    }
                }
            }
            // 合计和解放在没有合法追加素材时自动完成。
            for(const packet of [
                "1700000800000001020002a3a9570500100004000000a3a9570500100104000000",
                "140000020202a3a9570500010001a3a9570500010101"
            ]) {
                testDriver.sendFixtureMessage(packet)
                const ctl=item("duelInteraction")
                tryCompare(ctl.gallery,"visible",true)
                waitForRendering(ctl.gallery)
                const confirm=findChild(ctl.gallery,"trayPrimary")
                mouseClick(findChild(ctl.gallery,"galleryCard-0"))
                verify(!confirm.visible && !confirm.enabled)
                mouseClick(findChild(ctl.gallery,"galleryCard-1"))
                tryCompare(ctl.gallery,"visible",false)
                compare(client.session.request.serial,undefined)
            }
            // 混合区域选卡，使用服务器发来的实际实例和选项序号。
            testDriver.sendFixtureMessage("0f000001020200000000001005000000000001100500")
            const control=item("duelInteraction")
            tryVerify(()=>control.gallery.visible && control.options[0].location===16)
            control.browseZone(0,16)
            tryCompare(control.pileView,"visible",true)
            verify(!control.gallery.visible && control.gallery.opened)
            mouseClick(findChild(control.pileView,"trayPrimary"))
            tryCompare(control.gallery,"visible",true)
            const graveCard=findChild(control.gallery,"galleryCard-0")
            mouseClick(graveCard)
            compare(control.selected,[0])
            verify(!item("nearConfirm").visible && findChild(control.gallery,"trayPrimary").enabled)
            waitForRendering(ui.contentItem)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/grave-choice.png")
            mouseClick(findChild(control.gallery,"trayPrimary"))
            tryVerify(()=>client.session.request.serial===undefined)
            verify(!control.pileView.visible)
            verify(item("cardPile-0-16").visible)
            testDriver.sendFixtureMessage("0f0000010304a3a9570500010000a3a9570500010100a3a95705000102002248990000010300")
            tryVerify(()=>control.gallery.visible && control.options[0]?.location===1)
            const copies=findChild(control.gallery,"galleryCard-0")
            mouseClick(copies);mouseClick(copies)
            compare(control.selected,[0,1])
            verify(!item("nearConfirm").visible && findChild(control.gallery,"trayPrimary").enabled)
            wait(150)
            waitForRendering(ui.contentItem)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/deck-choice.png")
            mouseClick(findChild(control.gallery,"trayPrimary"))
            tryVerify(()=>client.session.request.serial===undefined)
            testDriver.showExtraCardsFixture()
            tryVerify(()=>client.scene.ownExtra.every(c=>c.code===89631139))
            const ownExtra=item("duelInteraction").pileView
            mouseClick(item("pile-0-64"));tryCompare(ownExtra,"opened",true)
            compare(ownExtra.parent,item("centerOverlay"))
            compare(ownExtra.cards.length,15)
            verify(client.scene.opponentExtra[1].known && client.scene.opponentExtra[1].faceDown)
            verify(!client.scene.opponentExtra[2].known && !client.scene.opponentExtra[2].faceDown)
            const extraCard=findChild(ownExtra.contentItem,"extraDeckCard-0")
            verify(extraCard!==null && !extraCard.concealed,"自己的里侧额外仍显示已知卡图")
            verifyExtraGrid(ownExtra)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/extra-full-row.png")
            verify(!extraCard.activatable && extraCard.opacity===1 && extraCard.contentItem.opacity===1)
            mouseMove(extraCard,extraCard.width/2,extraCard.height/2)
            tryVerify(()=>client.detail.code===89631139)
            mouseClick(ownExtra,20,20,Qt.RightButton)
            verify(ownExtra.visible)
            mouseClick(item("duelStage"),36,50);tryCompare(ownExtra,"visible",false)
            mouseClick(item("pile-1-64"))
            tryCompare(control.pileView,"visible",true)
            compare(control.pileView.parent,item("centerOverlay"))
            compare(control.pileView.cards,[client.scene.opponentExtra[0]])
            compare(control.pileView.title,"对方表侧额外")
            verify(!control.pileView.extra && item("historyEntries").visible)
            if(captureDirectory) {
                waitForRendering(control.pileView)
                grabImage(ui.contentItem).save(captureDirectory+"/opponent-extra-tray.png")
            }
            mouseClick(findChild(control.pileView,"trayPrimary"))
            verify(!control.pileView.opened)
            testDriver.sendFixtureMessage("0f0000010101a3a9570500400000")
            tryVerify(()=>client.session.request.message===15)
            wait(100)
            tryCompare(item("duelInteraction").gallery,"opened",true)
            compare(item("duelInteraction").gallery.parent,item("centerOverlay"))
            const gallery=item("duelInteraction").gallery
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/gallery-open.png")
            verify(!findChild(gallery.contentItem,"collapseGallery"))
            verify(!findChild(ui,"expandGallery"))
            verify(gallery.visible)
            mouseClick(findChild(gallery.contentItem,"galleryCard-0"))
            tryVerify(()=>client.session.request.serial===undefined)
            const layout=()=>["chatPanel","chatMessages","chatInput","duelHistory","duelStage","centerOverlay",
                              "surrenderButton","shuffleHandButton","timingMode-1","timingMode-2","timingMode-3"]
                .map(name=>boundsOf(item(name),ui.contentItem))
            waitForRendering(ui.contentItem)
            const shuffle=item("shuffleHandButton"),history=item("duelHistory")
            verify(shuffle.visible && !shuffle.enabled)
            verify(!item("duelInformationPanel").visible)
            fuzzyCompare(item("chatPanel").mapToItem(history,0,0).y,history.height+10,1)
            fuzzyCompare(item("chatPanel").width,history.width,1)
            const resting=layout()
            testDriver.showIdleCommand()
            tryVerify(() => client.session.request.message===11)
            waitForRendering(ui.contentItem)
            compare(layout(),resting,"整理手牌不能挤动对局布局")
            verify(shuffle.enabled)
            compare(item("duelInteraction").shuffleOption.index,2)
            const liveRequest=JSON.stringify(client.session.request)
            const room=item("connectionDialog")
            room.open();tryCompare(room,"opened",true)
            compare(findChild(room.contentItem,"roomDeckControls"),null)
            verify(!item("roomLobbyControls").visible)
            const mode=client.session.chainMode
            client.session.chainMode=mode===3?2:3
            wait(120);verify(room.opened,"房间窗口不能因普通状态刷新自动关闭")
            client.session.chainMode=mode
            mouseClick(findChild(room.contentItem,"leaveRoomButton"))
            const leave=findChild(room,"leaveRoomConfirm");tryCompare(leave,"opened",true)
            verifyFieldCenter(leave.background)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/leave-room.png")
            mouseClick(leave.contentItem,10,10,Qt.RightButton)
            verify(leave.opened)
            leave.close()
            tryCompare(leave,"visible",false);verify(client.session.active)
            compare(JSON.stringify(client.session.request),liveRequest)
            room.close();tryCompare(room,"visible",false)
            mouseClick(item("duelLogButton"))
            tryCompare(item("duelLogDialog"),"opened",true)
            verify(findChild(item("duelLogDialog").contentItem,"duelLogList").count>0)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/duel-history.png")
            mouseClick(findChild(item("duelLogDialog").header,"duelLogCloseButton"))
            tryCompare(item("duelLogDialog"),"visible",false)
            compare(JSON.stringify(client.session.request),liveRequest)
            const warning=item("inactivityWarning"), ring=item("inactivityRing")
            verify(!warning.visible)
            const oldSize=[ui.width,ui.height]
            for(const size of test_layout_data()) {
                ui.width=size.w;ui.height=size.h
                waitForRendering(ui.contentItem)
                const before=layout()
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/inactivity-before-"+size.tag+".png")
                testDriver.warnInactivePlayer()
                tryCompare(warning,"visible",true)
                tryCompare(item("inactivityTime"),"text","10s")
                waitForRendering(ui.contentItem)
                compare(layout(),before)
                const center=ring.mapToItem(shuffle,ring.width/2,ring.height/2)
                fuzzyCompare(center.x,shuffle.width/2,1,size.tag)
                verify(center.y<0 && warning.mapToItem(shuffle,0,warning.height).y<shuffle.height/2,size.tag)
                verify(warning.mapToItem(item("chatPanel"),warning.width,0).x<=0,size.tag)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/inactivity-after-"+size.tag+".png")
                mouseMove(shuffle,shuffle.width/2,shuffle.height/2)
                tryVerify(()=>shuffle.hovered)
                verify(!shuffle.ToolTip.visible,"悬停整理手牌不能挡住剩余秒数")
                if(size.tag!=="wide") {
                    mouseClick(shuffle)
                    tryCompare(warning,"visible",false)
                    testDriver.showIdleCommand()
                    tryVerify(()=>shuffle.enabled)
                }
            }
            ui.width=oldSize[0];ui.height=oldSize[1]
            waitForRendering(ui.contentItem)
            mouseClick(shuffle)
            tryVerify(()=>client.session.request.serial===undefined)
            verify(!warning.visible)
            verify(!shuffle.enabled)
            const replyWait=item("duelReplyWait")
            verify(!replyWait.visible)
            const surface=item("centerOverlay")
            tryCompare(item("responseDock"),"width",0)
            verify(surface.visible && surface.opacity===1)
            const idleBounds=boundsOf(surface,ui.contentItem)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/dock-idle.png")
            tryCompare(replyWait,"visible",true,1800)
            verify(surface.visible && surface.opacity===1)
            verify(!item("chainQuestion").visible && !item("timingCue").visible)
            compare(boundsOf(surface,ui.contentItem),idleBounds)
            verifyFieldCenter(replyWait)
            tryVerify(()=>replyWait.text.includes("1 秒"))
            const sendTip=item("sendTipButton")
            verify(!sendTip.visible)
            tryCompare(sendTip,"visible",true,3500)
            verify(sendTip.caption && sendTip.text.includes("/tip"))
            const reconnect=item("reconnectDuelButton")
            tryVerify(()=>reconnect.visible && reconnect.x>=sendTip.x+sendTip.width)
            verify(reconnect.x+reconnect.width<=replyWait.width)
            verify(!item("timingQuestion").visible,"服务器等待不能叠加对方思考")
            const background=item("replyWaitBackground")
            verify(background.visible && !background.framed && background.openSides)
            verify(reconnect.background.filled && !sendTip.background.filled)
            const waitTitle=item("replyWaitHeading")
            compare(waitTitle.accent,Qt.color(Theme.caution))
            verify(sendTip.mapToItem(replyWait,0,0).y>=waitTitle.height)
            for(const button of [sendTip,reconnect]) {
                const at=button.mapToItem(replyWait,0,0)
                verify(at.x>=0 && at.x+button.width<=replyWait.width && at.y+button.height<=replyWait.height)
            }
            verifyFieldCenter(replyWait)
            compare(testDriver.sentChats,[])
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/duel-reply-wait.png")
            compare(client.session.chainMode,mode)
            compare(layout(),resting)
            compare(item("chatMessages").count,1)
            const chatInput=item("chatInput")
            chatInput.text="你好，测试发送"
            mouseClick(item("sendChatButton"))
            tryCompare(testDriver,"sentChats",["你好，测试发送"])
            compare(chatInput.text,"")
            chatInput.text="保留草稿"
            mouseClick(sendTip)
            verify(!sendTip.enabled && replyWait.visible)
            tryCompare(testDriver,"sentChats",["你好，测试发送","/tip"])
            compare(chatInput.text,"保留草稿")
            mouseClick(item("chatEmoteButton"))
            const emotes=item("chatEmotePicker")
            tryCompare(emotes,"opened",true)
            mouseClick(findChild(emotes.contentItem,"chatEmote-good"))
            tryCompare(testDriver,"sentChats",["你好，测试发送","/tip","&good"])
            compare(chatInput.text,"保留草稿")
            testDriver.roomPacket(0x19,"010026006c0061007500670068000000") // 对方发送 &laugh
            tryCompare(item("chatMessages"),"count",2)
            tryVerify(()=>item("chatMessages").itemAtIndex(1)?.message.label==="[大笑]")
            mouseClick(reconnect)
            tryVerify(()=>client.session.reconnectFailed && reconnect.visible)
            verify(replyWait.text.includes("重连失败"))
            compare(waitTitle.accent,Qt.color(Theme.danger))
            compare(chatInput.text,"保留草稿")
            compare(layout(),resting)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/duel-reconnect-retry.png")
            ui.requestActivate()
            tryCompare(ui,"active",true)
            chatInput.forceActiveFocus()
            tryCompare(chatInput,"activeFocus",true)
            testDriver.pressReturn(chatInput)
            tryCompare(testDriver,"sentChats",["你好，测试发送","/tip","&good","保留草稿"])
            compare(chatInput.text,"")
            item("duelStage").forceActiveFocus()
            for(const name of ["pile-0-1","pile-0-64"]) {
                mouseClick(item(name))
                verify(!ui.activeFocusItem || ui.activeFocusItem.cursorVisible!==true,"点击卡组和额外不应出现输入光标")
            }
            testDriver.showSumSelection()
            tryVerify(() => client.session.request.message===23)
            verify(!replyWait.visible && !sendTip.visible)
            tryCompare(ownExtra,"visible",false)
            waitForRendering(ui.contentItem)
            tryVerify(() => control.selected.length===0)
            verify(control.handlesRequest)
            verify(!control.canConfirm)
            verify(control.directSelection)
            verify(item("timingCue").visible,"场上直选应有操作提示")
            verify(findChild(item("centerOverlay"),"cardResponseActions")===null,"场上能直接选素材时底栏不再列第二份")
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/direct-material.png")
            const mandatory=client.session.request.requiredCards[0].instance
            verify(control.chosen(mandatory))
            const candidates=client.session.request.options
            const dashed=findChild(item("card-"+candidates[0].instance),"cardCandidateOutline")
            verify(dashed.visible && dashed.x+dashed.lineWidth<=0)
            mouseClick(item("card-"+candidates[0].instance))
            compare(control.selected.length,1)
            verify(!control.canConfirm)
            const picked=item("card-"+candidates[0].instance)
            compare(picked.chosen,true)
            mouseClick(picked)
            compare(control.selected.length,0)
            compare(picked.chosen,false)
            verify(!picked.activeFocus,"撤选后不能残留焦点框")
            mouseClick(picked)
            mouseClick(item("card-"+candidates[1].instance))
            tryVerify(() => client.session.request.serial===undefined)
            verify(client.session.active)
            const reading=item("card-"+client.scene.ownMonsters[1].instance)
            mouseMove(reading,reading.width/2,reading.height/2)
            tryCompare(ui,"readingCard",reading)
            const readingCode=reading.cardData.code
            tryVerify(()=>client.detail.code===readingCode)
            testDriver.showChainActivity()
            tryVerify(()=>client.session.request.message===16)
            compare(client.detail.code,readingCode,"发动时保留鼠标正在查看的卡")
            mouseMove(item("cardEffectText"),12,15)
            wait(300)
            compare(client.detail.code,readingCode,"移到详情栏阅读时不能被连锁抢走")
            mouseMove(item("centerOverlay"),12,120)
            const sourceId=client.scene.opponentMonsters[2].instance
            const source=item("card-"+sourceId)
            tryCompare(source,"effectActive",true)
            const panel=item("cardInformationPanel")
            const mark=findChild(panel,"effectHighlight")
            tryVerify(()=>panel.highlight && panel.highlight.text.startsWith("②："))
            tryVerify(()=>mark.visible && mark.height>0)
            const effectBody=item("cardEffectText")
            const shown = effectBody.getText(0,effectBody.length).replace(/[\u2028\u2029]/g,"\n")
            verify(shown.includes("①\u2002") && shown.includes("②\u2002"))
            compare(shown,panel.plainText.replace(/^([①-⑳])：/gm,"$1\u2002"))
            tryVerify(()=>mark.mapToItem(panel,0,mark.height).y<=panel.height)
            const lastLine=effectBody.positionToRectangle(panel.highlight.start)
            tryVerify(()=>Math.abs(mark.mapToItem(panel,0,0).y
                -effectBody.mapToItem(panel,0,lastLine.y).y)<1)
            if(captureDirectory) {
                waitForRendering(panel)
                grabImage(ui.contentItem).save(captureDirectory+"/effect-text.png")
            }
            verifyCenterCue(item("chainQuestion"))
            const sourceName=item("chainQuestionSource")
            compare(sourceName.color,Qt.color(Theme.opponent))
            compare(sourceName.plain,"「"+client.cardInfo(46986414).name+"」的效果发动")
            verify(!sourceName.text.includes("②"))
            client.inspectCode(readingCode)
            compare(client.detail.code,readingCode)
            mouseMove(sourceName,sourceName.width/2,sourceName.height/2)
            wait(180)
            verify(!sourceName.font.underline)
            compare(client.detail.code,readingCode,"经过提示卡名不切换详情")
            mouseClick(sourceName,sourceName.width/2,sourceName.height/2)
            compare(client.detail.code,readingCode)
            compare(client.session.request.message,16)
            mouseMove(item("centerOverlay"),12,120)
            const sourceGlow=findChild(source,"cardActivityLoader")
            tryVerify(()=>sourceGlow.item!==null && sourceGlow.item.effectActive)
            verify(sourceGlow.item.trackOffset>sourceGlow.item.strokeWidth/2,"流光应完全在卡面以外")
            const availableId=client.scene.ownHand[0].instance
            const available=item("card-"+availableId)
            verify(available.activatable)
            const availableGlow=findChild(available,"cardActivityLoader").item
            verify(availableGlow!==null)
            const progress=sourceGlow.item.progress, availableProgress=availableGlow.progress, wave=availableGlow.waveProgress
            wait(120)
            verify(sourceGlow.item.progress!==progress,"正在发动使用绕边流光")
            compare(availableGlow.progress,availableProgress,"可发动标记不应再绕边移动")
            verify(availableGlow.waveProgress!==wave,"可发动使用向外扩散光波")
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/chain-response.png")
            testDriver.finishChainActivity()
            // 状态刷新会重建卡片委托，检查当前实例对应的新控件。
            tryCompare(mark,"visible",false)
            tryVerify(()=>{const card=findChild(ui.contentItem,"card-"+sourceId);return card && card.effectActive===false})
            const decline=item("chainDecline"),cue=item("chainQuestion")
            tryCompare(decline,"visible",true)
            verifyCenterCue(cue)
            verify(decline.x>item("chainYes").x)
            compare(decline.text,"否")
            compare(item("chainQuestionText").text,"是否连锁？")
            compare(item("chainQuestionSource").plain,"「"+client.cardInfo(46986414).name+"」的效果发动")
            compare(item("timingEvent").text,"连锁响应")
            verify(Math.abs(cue.x+cue.width/2-cue.parent.width/2)<1)
            const indicator=item("currentPhaseIndicator")
            verify(indicator.visible && indicator.opacity>0,"连锁询问只在上层覆盖回合与阶段")
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/field-chain.png")
            mouseClick(decline,decline.width/2,decline.height/2,Qt.RightButton)
            tryVerify(()=>{const card=findChild(ui.contentItem,"card-"+availableId);return card && !card.activatable})
            // 询问前按下、显示后松开不能误答。首帧起新按下的右键可立即放弃。
            mousePress(item("duelStage"),40,220,Qt.RightButton)
            testDriver.sendFixtureMessage("0d0000000000")
            tryVerify(()=>client.session.request.message===13)
            const questionDialog=item("responseDialog")
            tryCompare(questionDialog,"visible",true)
            const questionSerial=client.session.request.serial
            tryCompare(questionDialog,"opened",true)
            verifyFieldCenter(questionDialog.background)
            tryVerify(()=>questionDialog.rightClickTarget()===questionSerial)
            mouseRelease(item("duelStage"),40,220,Qt.RightButton)
            compare(client.session.request.serial,questionSerial)
            mouseClick(item("duelStage"),40,220,Qt.RightButton)
            tryVerify(()=>client.session.request.serial===undefined)
            testDriver.sendFixtureMessage("8e00020100000002010040")
            tryVerify(()=>client.session.request.mode==="declareCard")
            const declaration=item("responseDialog")
            tryCompare(declaration,"opened",true)
            verifyFieldCenter(declaration.background)
            const search=findChild(declaration.contentItem,"declarationInput")
            search.text="89631139"
            tryVerify(()=>findChild(declaration.contentItem,"declareCard-89631139")!==null)
            const declared=findChild(declaration.contentItem,"declareCard-89631139")
            const stats=findChild(declared,"searchCardStats")
            verify(stats.visible)
            compare(stats.text,"3000 / 2500")
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/dock-declare.png")
            mouseClick(findChild(declaration.contentItem,"declareCard-89631139"))
            tryVerify(()=>client.session.request.serial===undefined)
            checkTimingTransition()
            checkGraveTargetHover()
            checkChainMarkers()
            client.session.handMemory=true
            try {
                checkOpponentHandMemory()
                checkConfirmedOpponentHand()
            } finally { client.session.handMemory=false }
            checkOwnHandShuffle()
            testDriver.disconnectFixture()
            tryCompare(client.session,"joined",false)
            tryCompare(reconnect,"visible",true)
            verify(replyWait.text.includes("连接已断开"))
            verify(client.session.active && client.scene.ownHand.length>0)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/duel-disconnected.png")
            // 退出确认覆盖断线提示，取消后仍能在原位操作重连和离开。
            ui.close()
            const exitPrompt=item("exitDialog")
            tryCompare(exitPrompt,"opened",true)
            compare(item("responseDock").opacity,0)
            verify(exitPrompt.confirmation)
            const back=findChild(exitPrompt.contentItem,"exitCancelButton")
            verify(back.width>=120 && back.height>=36)
            mouseClick(back)
            tryCompare(exitPrompt,"visible",false)
            compare(item("responseDock").opacity,1)
            verify(reconnect.visible && reconnect.enabled && replyWait.visible)
            verifyFieldCenter(replyWait)
            mouseClick(item("exitDisconnectedDuel"))
            tryCompare(client.session,"active",false)
        }
    }
}
