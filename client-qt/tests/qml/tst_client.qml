import QtQuick
import QtQuick.Controls
import QtTest
import "../../qml" as App
import "../../qml/CardGeometry.js" as Geometry
import "../../qml/Theme.js" as Theme
import "../../qml/EffectText.js" as EffectText

Item {
    width: 1
    height: 1
    App.Main { id: ui; width: 1100; height: 760; avatarLookupEnabled: false }
    Component { id: playerHudComponent; App.DuelStatusPanel { width: 760; avatarLookupEnabled: false } }
    Component { id: responseComponent; App.ResponseDialog {} }
    Component { id: avatarComponent; App.AccountAvatar { width: 58; height: 58 } }
    Component { id: ratingComponent; App.AccountRating {} }
    Component { id: timingComponent; App.TimingControls { session: testSession } }
    Component { id: promptComponent; App.FieldPrompt { maximumWidth: 164; uiScale: 0.85; horizontalAlignment: Text.AlignLeft } }
    Component { id: chatMessageComponent; App.ChatMessage {} }
    Component { id: statusComponent; App.CardStatus { width: 128; height: 128 } }
    Component { id: zoneComponent; App.ZonePanel { width: 290; height: 350 } }
    Component {
        id: relationTileComponent
        App.CardTile {
            width: 120; height: 172; z: 300
            cardData: ({instance: 900, targetSources: [901]})
            contentItem: Rectangle { color: "#162c39" }
        }
    }
    Component { id: animationComponent; App.DuelAnimations { width: 900; height: 600 } }
    Component { id: chainComponent; App.ChainStrip { width: 608; height: 164 } }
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
        property int historyCalls:0
        property int historyMoreCalls:0
        property bool historyHasMore:false
        signal changed()
        function refreshHistory(){++historyCalls}
        function loadMoreHistory(){++historyMoreCalls;historyLoading=true;historyChanged()}
        function cancel(){}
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
        property int chainMode: 0
        property string error: ""
        property int answeredSerial: -1
        property int answerCount: 0
        property var answeredChoices: []
        function answer(serial, values) { ++answerCount; answeredSerial = serial; answeredChoices = values.slice(); request = ({}); return true }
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
                const dialog = findChild(ui, "cardSearchDialog")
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
        function test_projectionReplacesWholeDeckAfterImagesLoad() {
            const base=testDriver.avatarFixtureEndpoint()+"art/"
            const card=(name,url)=>({name:name,kind:"normal",image:base+url,code:1})
            const sections=cards=>[{cards:cards},{cards:[]},{cards:[]}]
            const view=createTemporaryObject(projectionComponent,ui.contentItem,{sections:sections([card("原卡组","initial")])})
            verify(view!==null)
            tryVerify(()=>findChild(view,"projectedDeckCard-0-0") && findChild(view,"projectedDeckCard-0-0").artworkReady)
            view.sections=sections([card("新卡一","fast"),card("新卡二","slow")])
            const animation=createTemporaryObject(loadingAnimationProbe,ui.contentItem)
            wait(120)
            verify(animation.progress>0.03 && animation.progress<0.6,"慢卡图加载期间正常动画仍持续播放")
            compare(findChild(view,"projectedDeckCard-0-0").cardData.name,"原卡组","新图未齐前保留整套旧投影")
            tryVerify(()=>findChild(view,"projectedDeckCard-0-1") && findChild(view,"projectedDeckCard-0-1").artworkReady)
            compare(findChild(view,"projectedDeckCard-0-0").cardData.name,"新卡一")
            verify(findChild(view,"projectedDeckCard-0-0").artworkReady)
            view.sections=sections([card("过时卡组","slow-old")]);wait(60)
            view.sections=sections([card("最新卡组","latest")])
            tryVerify(()=>findChild(view,"projectedDeckCard-0-0").cardData.name==="最新卡组")
            wait(550);compare(findChild(view,"projectedDeckCard-0-0").cardData.name,"最新卡组","过时加载不能覆盖新悬停结果")
            view.sections=sections(Array.from({length:40},()=>card("四十卡","latest")))
            tryVerify(()=>!view.loading && view.displayedSections[0].cards.length===40)
            const cardWidth=findChild(view,"projectedDeckCard-0-0").width,smallHeight=view.height
            view.sections=sections(Array.from({length:60},()=>card("六十卡","latest")))
            tryVerify(()=>!view.loading && view.displayedSections[0].cards.length===60)
            compare(findChild(view,"projectedDeckCard-0-0").width,cardWidth);verify(view.height>smallHeight)
        }
        function test_customOpeningCapsSelectionAtTwenty() {
            const dialog=item("practiceOpeningDialog")
            try {
                dialog.open();tryCompare(dialog,"opened",true)
                dialog.cards=Array.from({length:40},(_,i)=>({code:89631139,practiceId:"main-"+i}))
                dialog.sideCards=[{code:55144522,practiceId:"side-0"}];dialog.selected=[]
                for(let i=0;i<20;++i)dialog.toggle(i,false)
                compare(dialog.selected.length,20)
                dialog.toggle(20,false);dialog.toggle(0,true)
                compare(dialog.selected.length,20);compare(dialog.cards.length,40);compare(dialog.sideCards.length,1)
                dialog.toggle(0,false);compare(dialog.selected.length,19)
                dialog.toggle(20,false);compare(dialog.selected.length,20)
                dialog.move(false,1,true,-1);tryCompare(dialog,"movingId","")
                compare(dialog.selected.length,19)
                dialog.toggle(0,true);tryCompare(dialog,"movingId","")
                compare(dialog.selected.length,20);compare(dialog.cards.length,40)
            } finally {dialog.close();wait(150)}
        }
        function test_customOpeningShowsEveryCard() {
            const dialog=item("practiceOpeningDialog"),saved=JSON.stringify(client.deckEditor.data)
            function card(index,side){return findChild(dialog.contentItem,(side?"practiceOpeningSideCard-":"practiceOpeningCard-")+index)}
            try {
                dialog.open();tryCompare(dialog,"opened",true)
                for(const size of [[1100,760],[1920,1080]])for(const count of [40,60]) {
                    ui.width=size[0];ui.height=size[1]
                    dialog.cards=Array.from({length:count},(_,i)=>({code:89631139,name:"青眼白龙",practiceId:"main-"+i,instance:i}))
                    dialog.sideCards=Array.from({length:15},(_,i)=>({code:55144522,name:"强欲之壶",practiceId:"side-"+i,instance:100+i}))
                    waitForRendering(ui.contentItem);wait(50)
                    const main=findChild(dialog,"practiceOpeningMainGrid"),side=findChild(dialog,"practiceOpeningSideGrid")
                    compare(main.columns,10);compare(side.columns,15)
                    verify(card(count-1,false)!==null,"最后一张主卡组无需滚动就已显示")
                    const first=card(0,false).mapToItem(main,0,0),tenth=card(9,false).mapToItem(main,0,0),next=card(10,false).mapToItem(main,0,0)
                    compare(first.y,tenth.y);verify(next.y>first.y)
                    const last=card(count-1,false),lastPoint=last.mapToItem(main,0,0)
                    verify(lastPoint.y+last.height<=main.height+1)
                    const sideLast=card(14,true),sidePoint=sideLast.mapToItem(side,0,0)
                    verify(sidePoint.x+sideLast.width<=side.width+1);compare(sidePoint.y,0)
                    verify(dialog.height<=ui.height-24,"所有卡片和按钮应在窗口内")
                    const button=findChild(dialog,"practiceOpeningConfirm"),point=button.mapToItem(dialog.contentItem,0,0)
                    verify(point.y+button.height<=dialog.contentItem.height+1)
                    if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/custom-"+count+"-"+size[0]+".png")
                    if(count===60){
                        mouseClick(card(0,false),5,5,Qt.RightButton);tryVerify(()=>dialog.cards.length===59);tryCompare(dialog,"movingId","")
                        compare(dialog.sideCards.length,16)
                        waitForRendering(ui.contentItem)
                        compare(card(9,false).mapToItem(main,0,0).y,card(0,false).mapToItem(main,0,0).y,"移牌后主卡组仍为十列")
                        compare(card(14,true).mapToItem(side,0,0).y,card(0,true).mapToItem(side,0,0).y,"副卡组仍为十五列")
                        verify(card(15,true).mapToItem(side,0,0).y>0)
                        if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/custom-59-"+size[0]+".png")
                    }
                }
                dialog.cards=dialog.cards.slice(0,40);dialog.sideCards=dialog.sideCards.slice(0,15);wait(50)
                mouseClick(card(14,true));compare(dialog.selected.length,1);compare(dialog.cards.length,41)
                verify(dialog.movingCard!==null);compare(dialog.actionError,"");compare(dialog.validationError,"")
                tryCompare(dialog,"movingId","");verify(findChild(dialog,"practiceOpeningConfirm").enabled);compare(dialog.sideCards.length,14)
                const selectedId=dialog.selected[0];waitForRendering(ui.contentItem);wait(100)
                testDriver.dragCard(card(40,false),findChild(dialog,"practiceOpeningSideGrid"));tryVerify(()=>dialog.cards.length===40 && dialog.sideCards.length===15)
                verify(dialog.selected.indexOf(selectedId)<0);verify(!findChild(dialog,"practiceOpeningConfirm").enabled)
                tryCompare(dialog,"movingId","");waitForRendering(ui.contentItem);const backIndex=dialog.sideCards.findIndex(c=>dialog.key(c)===selectedId)
                mouseClick(card(backIndex,true),5,5,Qt.RightButton);tryVerify(()=>dialog.cards.length===41)
                verify(dialog.movingCard!==null);tryCompare(dialog,"movingId","");compare(dialog.selected.length,0)
                mouseClick(card(40,false));verify(findChild(dialog,"practiceOpeningConfirm").enabled)
                waitForRendering(ui.contentItem);const moved=dialog.key(dialog.cards[0])
                testDriver.dragCard(card(0,false),card(6,false));tryVerify(()=>dialog.key(dialog.cards[0])!==moved)
                tryCompare(dialog,"movingId","")
                compare(dialog.cards.length,41);verify(dialog.cards.some(c=>dialog.key(c)===moved))
                compare(JSON.stringify(client.deckEditor.data),saved,"临时换备不能修改保存的构筑")
            } finally {dialog.close();wait(150)}
        }
        function test_failedLoginKeepsPasswordForRetry() {
            const dialog=item("mycardDialog")
            dialog.account=accountFixture;accountFixture.loggedIn=false
            try {
                dialog.openProfile();tryCompare(dialog,"opened",true)
                const name=findChild(dialog,"mycardAccount"),password=findChild(dialog,"mycardPassword"),login=findChild(dialog,"mycardLogin")
                name.text="fixture";password.text="fixture-password"
                mouseClick(login);compare(password.text,"fixture-password")
                verify(dialog.opened);verify(login.enabled)
                accountFixture.loggedIn=true;accountFixture.changed()
                tryCompare(dialog,"visible",false);compare(password.text,"")
            } finally {dialog.close();wait(200);accountFixture.error="";dialog.account=Qt.binding(()=>client.mycard)}
        }
        function test_accountLoginReturnsHomeAndProfileShowsHistory() {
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
            } finally {
                dialog.close();wait(200);dialog.account=Qt.binding(()=>client.mycard)
            }
        }
        function test_editorDenseLayout() {
            const dialog=item("deckEditorDialog")
            client.deckEditor.clear()
            for(let i=0;i<15;++i)verify(client.deckEditor.add(89631139,2))
            for(const count of [40,41,42,43,47,60]) {
                while(client.deckEditor.data.main.length<count)verify(client.deckEditor.add(89631139,0))
                dialog.open()
                for(const size of [[1100,760],[1440,940],[1920,1080]]) {
                    ui.width=size[0];ui.height=size[1]
                    waitForRendering(ui.contentItem)
                    verify(!item("chatPanel").visible && !item("bottomReserve").visible)
                    const results=item("deckSearchResults")
                    verify(results.mapToItem(ui.contentItem,results.width,0).x<=ui.width,"检索区不得溢出")
                    for(const [zone,total] of [[0,count],[2,15]]) {
                        const grid=item("editorZone-"+zone)
                        const first=item("editorCardMouse-"+zone+"-0"),last=item("editorCardMouse-"+zone+"-"+(total-1))
                        verify(first.width>=(zone===0?40:34))
                        verify(grid.cellWidth-first.width>=2 && grid.cellWidth-first.width<=5,"卡图间距应紧凑且无重叠")
                        const corner=last.mapToItem(grid,last.width,last.height)
                        verify(corner.x<=grid.width && corner.y<=grid.height && grid.contentHeight<=grid.height+1,"卡组应完整可见")
                        if(zone===2)compare(grid.width/grid.cellWidth,15)
                        if(zone===0 && total===40)compare(grid.width/grid.cellWidth,10)
                    }
                }
                dialog.close()
            }
            client.deckEditor.clear()
            verify(item("chatPanel").visible)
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
            tryCompare(dialog,"visible",false)
            compare(testSession.answerCount,0);compare(testSession.request.serial,9001);verify(effect.visible)
            testSession.request=({});tryCompare(effect,"visible",false);client.deckEditor.clear()
        }
        function test_editorAdvancedSearchAndCheckAtMinimumSize() {
            const dialog=item("deckEditorDialog");dialog.open();tryCompare(dialog,"opened",true)
            const input=item("attackMinFilter"),results=item("deckSearchResults")
            const advanced=item("advancedDeckFilters")
            verify(!input.visible)
            mouseClick(advanced);tryCompare(input,"visible",true)
            input.text="4000";tryCompare(results,"count",0)
            input.text="2500";tryVerify(()=>results.count>0)
            verify(results.height>80,"最小窗口下搜索结果仍须有可见空间")
            compare(findChild(dialog.contentItem,"deckCheckButton"),null)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/deck-editor-embedded.png")
            mouseClick(item("resetDeckFilters"));compare(input.text,"")
            mouseClick(advanced);tryCompare(input,"visible",false)
            dialog.close();tryCompare(dialog,"visible",false)
        }
        function test_editorLimitBadgesFollowSelectedList() {
            client.deckEditor.clear();client.deckEditor.banlistIndex=0;client.deckEditor.add(10045474)
            const dialog=item("deckEditorDialog");dialog.open();tryCompare(dialog,"opened",true)
            let badge=findChild(dialog.contentItem,"deckLimit-0-0")
            tryCompare(badge,"limit",0);verify(badge.visible)
            const searchBadge=item("searchLimit-10045474")
            tryCompare(searchBadge,"limit",0)
            client.deckEditor.banlistIndex=1
            tryCompare(searchBadge,"limit",3);verify(!searchBadge.visible)
            badge=findChild(dialog.contentItem,"deckLimit-0-0");tryCompare(badge,"limit",3)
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
            waitForRendering(choice);mouseClick(choice)
            tryCompare(client.deckEditor,"file",files[1].file)
            verify(!!client.deckEditor.fileTimes.modified)
            dialog.close();client.deckEditor.clear()
        }
        function test_editorFilterByDeckName() {
            const files=client.deckFiles()
            verify(client.deckEditor.open(files[0].file))
            const dialog=item("deckEditorDialog")
            dialog.open();waitForRendering(ui.contentItem)
            const list=item("editorDeckList")
            mouseClick(list);tryCompare(list.popup,"opened",true)
            const filter=findChild(list.popup.contentItem,"editorDeckFilter")
            filter.text="不存在的卡组";tryCompare(list,"count",0)
            filter.text=files[1].name.toUpperCase();tryCompare(list,"count",1)
            compare(String(client.deckEditor.file),String(files[0].file))
            waitForRendering(list.popup.contentItem)
            mouseClick(findChild(list.popup.contentItem,"deckChoice-0"))
            tryCompare(client.deckEditor,"file",files[1].file)
            tryCompare(list,"count",files.length)
            dialog.close();client.deckEditor.clear()
        }
        function test_roomDialogFitsBothModes() {
            const dialog=item("connectionDialog")
            dialog.open();tryCompare(dialog,"opened",true)
            verify(dialog.height<=ui.height-32)
            const button=findChild(dialog.contentItem,"joinRoomButton")
            verify(button.enabled)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/join-room.png")
            const tabs=findChild(dialog.contentItem,"roomTabs");tabs.currentIndex=1;waitForRendering(ui.contentItem)
            verify(dialog.height<=ui.height-32)
            verify(button.mapToItem(dialog.contentItem,0,0).y+button.height<=dialog.contentItem.height)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/create-room.png")
            tabs.currentIndex=0
            dialog.close();tryCompare(dialog,"visible",false)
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
        function test_accountRatingHidesMissingAndIgnoresOldReply() {
            const rating=createTemporaryObject(ratingComponent,ui.contentItem,{endpoint:testDriver.ratingFixtureEndpoint(),accountName:"known"})
            tryCompare(rating,"points",1186)
            verify(rating.available)
            compare(rating.rank,552);compare(rating.winRate,60)
            for(const name of ["missing","invalid","broken","offline"]) {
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
            compare(findChild(dialog.contentItem,"duelLogList").count,client.session.messages.length)
            mouseClick(findChild(dialog.contentItem,"duelLogCloseButton"))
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
        function test_maskChoicesFitAndSubmitAtRequiredCount() {
            for(const count of [7,26]) {
                testSession.request={serial:950+count,mode:"mask",title:"宣言",min:4,max:4,options:Array.from({length:count},(_,i)=>({label:"选项"+i}))}
                const dialog=createTemporaryObject(responseComponent,ui.contentItem,{session:testSession})
                tryCompare(dialog,"opened",true)
                const last=findChild(dialog.contentItem,"maskChoice-"+(count-1))
                const point=last.mapToItem(dialog.contentItem,0,0)
                verify(point.y>=0 && point.y+last.height<=dialog.contentItem.height+1,"所有种族／属性无需滚动即可看到")
                mouseClick(findChild(dialog.contentItem,"maskChoice-0"))
                mouseClick(findChild(dialog.contentItem,"maskChoice-0"))
                compare(dialog.selected.length,0)
                for(let i=0;i<3;++i) mouseClick(findChild(dialog.contentItem,"maskChoice-"+i))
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
            mouseClick(findChild(dialog.contentItem,"counterPlus-0"))
            dialog.adjustCounter(0,-1)
            compare(dialog.counterTotal,0)
            mouseClick(findChild(dialog.contentItem,"counterPlus-0"))
            mouseClick(findChild(dialog.contentItem,"counterPlus-1"))
            compare(testSession.answerCount,0)
            mouseClick(findChild(dialog.contentItem,"counterPlus-1"))
            compare(testSession.answeredChoices,[1,2])
        }
        function test_playerHudHighLifeAndLiveMetrics() {
            const hud=createTemporaryObject(playerHudComponent,ui.contentItem,{live:true,ownHandCount:6,opponentHandCount:12})
            verify(hud!==null)
            for(const width of [620,840,1400]) for(const lp of [0,4000,8000,12500,100000,2147483647]) {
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
                    compare(portrait.x,0);verify(score.x>=portrait.width)
                    verify(Math.abs(portrait.y+portrait.height-score.height)<0.01,"头像与信息栏底边对齐")
                    const area=findChild(hud,"playerLifeArea-"+player),label=findChild(hud,"playerLife-"+player)
                    verify(label.y>=0 && label.y+label.height<=area.height+1,"数字上下保留空间")
                    compare(String(findChild(hud,"playerAvatar-"+player).imageSource),"")
                }
            }
            compare(findChild(hud,"playerHandCount-0").value,"6")
            compare(findChild(hud,"playerHandCount-1").value,"12")
            compare(findChild(hud,"playerTime-0").value,"19s")
            compare(findChild(hud,"playerTime-1").value,"206s")
            compare(findChild(hud,"firstBadge-0").text,"先")
            verify(findChild(hud,"firstBadge-0").visible && !findChild(hud,"firstBadge-1").visible)
            compare(findChild(hud,"playerName-0").x,findChild(hud,"playerName-1").x)
            verify(!findChild(hud,"playerFrame-0").current)
            verify(findChild(hud,"playerFrame-1").current)
            hud.info={started:true,firstPlayer:1,timeLimit:0,ownLP:8000,opponentLP:8000}
            verify(findChild(hud,"firstBadge-1").visible && !findChild(hud,"firstBadge-0").visible)
            compare(findChild(hud,"playerTime-0").value,"—","无计时房间不能显示虚构的秒数")
        }
        function test_playerLifeRollAndReset() {
            const hud=createTemporaryObject(playerHudComponent,ui.contentItem,{width:620,live:true,info:{ownLP:8000}})
            const value=findChild(hud,"playerLife-0"),delta=findChild(hud,"playerLifeDelta-0")
            const bar=findChild(hud,"playerLifeBar-0")
            hud.playLife({player:0,previousLP:8000,nextLP:7000,delta:-1000,duration:1000})
            hud.info={ownLP:7000}
            compare(value.text,"8000");compare(delta.text,"−1000");verify(delta.visible)
            verify(!findChild(hud,"playerLifeDelta-1").visible)
            tryVerify(()=>Number(value.text)<8000 && Number(value.text)>7000)
            fuzzyCompare(bar.width/bar.parent.width,Number(value.text)/8000,0.001)
            tryCompare(hud,"lifeBusy",false)
            compare(value.text,"7000");verify(!delta.visible)
            hud.playLife({player:0,previousLP:2147483647,nextLP:0,delta:-2147483647,duration:1000})
            hud.info={ownLP:0}
            waitForRendering(hud)
            verify(value.contentWidth<=value.width+1 && delta.contentWidth<=delta.width+1)
            verify(delta.x>=value.x+value.contentWidth && delta.x+delta.contentWidth<=delta.parent.width+1)
            hud.resetLife()
            verify(!hud.lifeBusy && !delta.visible);compare(value.text,"0");compare(bar.width,0)
        }
        function test_playerRatingBelowAvatarAndOrderBesideName() {
            const hud=createTemporaryObject(playerHudComponent,ui.contentItem,{live:true,ownHandCount:20,opponentHandCount:20,
                info:{started:true,firstPlayer:1,ownLP:8000,opponentLP:8000,timeLimit:999,ownTime:999,opponentTime:999}})
            wait(1)
            for(const width of [620,840,1400]) for(const points of [1186,12000]) {
                hud.width=width
                for(const player of [0,1]) {
                    const rating=findChild(hud,"playerRating-"+player),label=findChild(hud,"playerRatingLabel-"+player)
                    rating.points=points
                    waitForRendering(hud)
                    const timer=findChild(hud,"playerTime-"+player),hand=findChild(hud,"playerHandCount-"+player)
                    const portrait=findChild(hud,"playerPortrait-"+player),avatar=findChild(hud,"playerAvatar-"+player)
                    const score=findChild(hud,"playerScore-"+player),badge=findChild(hud,"firstBadge-"+player)
                    const p=label.mapToItem(portrait,0,0),b=badge.mapToItem(score,0,0)
                    verify(label.visible);compare(label.text,"D.P "+points)
                    verify(p.y>=avatar.height,"积分在头像下面")
                    verify(p.x>=0 && p.x+label.width<=portrait.width && p.y+label.height<=portrait.height,"积分不得超出头像栏")
                    verify(b.x>=0 && b.x+badge.width<=findChild(hud,"playerName-"+player).x && b.y+badge.height<=27*hud.hudScale,"先攻标志在姓名左侧")
                    verify(label.contentWidth<=label.width+1,"MC 分数完整显示")
                    rating.points=-1;verify(!label.visible);compare(label.text,"")
                }
            }
        }
        function test_homeAccountUsesProfileMetrics() {
            const hud=createTemporaryObject(playerHudComponent,ui.contentItem,{width:1000,homeProfile:true})
            compare(findChild(hud,"playerLife-0").text,"8000")
            compare(findChild(hud,"playerFrame-0").playerName,"点击登录 MyCard")
            verify(findChild(hud,"playerRatingStrip-0").visible)
            compare(findChild(hud,"playerRatingLabel-0").text,"")
            verify(!findChild(hud,"playerFrame-1").visible)
            verify(!findChild(hud,"playerHandCount-0").visible)
            verify(!findChild(hud,"playerTime-0").visible)
            hud.accountLoggedIn=true;hud.accountUsername="测试玩家"
            compare(findChild(hud,"playerFrame-0").playerName,"测试玩家")
            const rating=findChild(hud,"playerRating-0")
            wait(10)
            rating.points=1186;rating.rank=552;rating.winRate=68.5
            compare(findChild(hud,"homeAccountMetric-0").text,"排名 552")
            compare(findChild(hud,"homeAccountMetric-1").text,"胜率 68.5%")
            compare(findChild(hud,"playerRatingLabel-0").text,"D.P 1186")
            verify(!findChild(hud,"firstBadge-0").visible)
            compare(findChild(hud,"homeAccountMetric-2"),null)
        }
        function test_playerHudKeepsProportionAcrossWindowSizes() {
            const hud=createTemporaryObject(playerHudComponent,ui.contentItem,{live:true,info:{ownLP:8000,opponentLP:8000}})
            let previous=null
            for(const width of [600,900,1200,1800]) {
                hud.width=width;waitForRendering(hud)
                const player=findChild(hud,"playerFrame-0"),avatar=findChild(hud,"playerAvatar-0"),life=findChild(hud,"playerLife-0")
                verify(Math.abs(player.width/width-0.28)<0.001,"玩家信息栏不能在大窗口触发固定宽度上限")
                if(previous) {
                    const factor=width/previous.width
                    verify(Math.abs(player.height/previous.height-factor)<0.001)
                    verify(Math.abs(avatar.width/previous.avatar-factor)<0.001)
                    verify(Math.abs(life.font.pixelSize-previous.font*factor)<=1,"LP 字号随整个信息栏缩放")
                }
                previous={width:width,height:player.height,avatar:avatar.width,font:life.font.pixelSize}
            }
        }
        function test_turnOrderChoiceIsImmediate() {
            testSession.request={serial:931,mode:"turnOrder",title:"选择先后攻",min:1,max:1,options:[{label:"先攻"},{label:"后攻"}]}
            const dialog=createTemporaryObject(responseComponent,ui.contentItem,{session:testSession})
            tryCompare(dialog,"opened",true)
            mouseClick(findChild(dialog.contentItem,"turnOrderChoice-1"))
            compare(testSession.answeredSerial,931);compare(testSession.answeredChoices,[1])
        }
        function test_loadedAvatarReplacesFallback() {
            const hud=createTemporaryObject(playerHudComponent,ui.contentItem,{live:true,info:{started:false,finished:false}})
            const portrait=findChild(hud,"playerPortrait-0"),remote=findChild(hud,"playerAvatar-0")
            const fallback=findChild(remote,"avatarFallback")
            wait(1)
            verify(fallback.visible)
            // 带透明区域的头像也不能透出底下的默认头像。
            remote.imageSource=Qt.resolvedUrl("../../qml/art/rps-paper.svg")
            tryCompare(remote,"status",Image.Ready)
            verify(!fallback.visible)
            remote.imageSource=""
            tryCompare(fallback,"visible",true)
        }
        readonly property int defaultFacePercent: 33
        readonly property int defaultBackPercent: 10
        function test_opponentHandFacesViewerWithoutExposingUnknownCards() {
            const hand=createTemporaryObject(handComponent,ui.contentItem,{opponentHand:true,cards:[
                Object.assign({},client.cardInfo(89631139),{instance:901,known:true,location:2,faceDown:false}),
                Object.assign({},client.cardInfo(89631139),{instance:903,known:true,location:2,publicHand:true}),
                {instance:902,kind:"hidden",known:false,location:2}]})
            const known=findChild(hand,"card-901"),hidden=findChild(hand,"card-902")
            compare(known.rotation,0);compare(hidden.rotation,0)
            compare(known.faceOpacity,defaultFacePercent/100);compare(hidden.faceOpacity,1);verify(hidden.concealed)
            compare(known.backOpacity,defaultBackPercent/100);compare(hidden.backOpacity,0)
            compare(findChild(hand,"card-903").faceOpacity,1)
            compare(findChild(hand,"card-903").backOpacity,0)
            compare(hand.pointFor(0,hand).rotation,0)
            hand.opponentHand=false;compare(known.faceOpacity,1);compare(known.backOpacity,0)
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
                compare(tile.faceOpacity,defaultFacePercent/100)
                compare(findChild(tile,"setCardBack").opacity,defaultBackPercent/100)
            }
            for(const id of [906,907]){
                const tile=findChild(panel,"card-"+id)
                compare(tile.faceOpacity,1);compare(tile.backOpacity,0)
            }
            verify(findChild(panel,"card-907").concealed)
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
                compare(card.faceOpacity,defaultFacePercent/100)
                compare(card.backOpacity,defaultBackPercent/100)
                flight.progress=0.175
                compare(flight.pose.center.x,from.center.x);compare(flight.pose.center.y,from.center.y)
                verify(Math.abs(Math.abs(flight.faceAngle)-90)<0.01)
                flight.progress=0.35;compare(flight.pose.center.x,from.center.x)
                flight.progress=0.7;verify(flight.pose.center.y>from.center.y && flight.pose.center.y<to.center.y)
                flight.progress=1
                compare(card.faceOpacity,knownSet?defaultFacePercent/100:1)
                compare(card.backOpacity,knownSet?defaultBackPercent/100:0)
                for(let i=0;i<4;++i)verify(Math.hypot(flight.pose.corners[i].x-to.corners[i].x,flight.pose.corners[i].y-to.corners[i].y)<0.01)
                verify(!card.concealed)
                animation.clear()
            }
        }
        function test_revealFlipsAtEdgeAndReturnsToKnownHand() {
            const animation=createTemporaryObject(animationComponent,ui.contentItem,{locate:l=>Geometry.rectangle(200,80,90,130,0)})
            animation.play({kind:"reveal",duration:917,from:{player:1,location:2},to:{player:1,location:2},
                fromCard:{code:0,known:false},card:{code:89631139,known:true,location:2,instance:909}})
            const flight=animation.flights[0],card=flight.presentedCard
            findChild(flight,"cardFlightTravel").pause()
            flight.progress=0;verify(card.concealed)
            flight.progress=0.125;verify(Math.abs(Math.abs(flight.faceAngle)-90)<0.01)
            flight.progress=0.5;verify(!card.concealed);compare(card.faceOpacity,1);compare(flight.faceAngle,0)
            compare(card.backOpacity,0)
            flight.progress=1;verify(!card.concealed);compare(card.faceOpacity,defaultFacePercent/100);compare(flight.pose.rotation,0)
            compare(card.backOpacity,defaultBackPercent/100)
            animation.clear()
        }
        function test_knownFacedownFlipStartsDimmed() {
            const animation=createTemporaryObject(animationComponent,ui.contentItem,{locate:l=>Geometry.rectangle(200,80,90,130,0)})
            animation.play({kind:"position",duration:260,from:{player:0,location:4},to:{player:0,location:4},
                fromCard:{code:89631139,known:true,location:4,faceDown:true},card:{code:89631139,known:true,location:4,faceDown:false,instance:909}})
            const flight=animation.flights[0]
            findChild(flight,"cardFlightTravel").pause()
            flight.progress=0;compare(flight.presentedCard.faceOpacity,defaultFacePercent/100)
            flight.progress=1;compare(flight.presentedCard.faceOpacity,1)
            animation.clear()
        }
        function test_knownSetFlipsDirectlyToDimmedFace() {
            const animation=createTemporaryObject(animationComponent,ui.contentItem,{locate:location=>({x:200,y:180,width:80,rotation:0})})
            animation.play({kind:"position",duration:1000,from:{location:4},to:{location:4},
                fromCard:{code:89631139,known:true,faceDown:false},card:{code:89631139,known:true,faceDown:true,location:4,instance:99}})
            const flight=animation.flights[0]
            findChild(flight,"cardFlightTravel").pause()
            verify(flight.knownSet);verify(flight.flip)
            flight.progress=0;compare(flight.presentedCard.faceOpacity,1)
            flight.progress=0.49;compare(flight.presentedCard.faceOpacity,1);verify(flight.faceAngle<0,"右手持牌向左翻转")
            flight.progress=0.5;verify(Math.abs(Math.abs(flight.faceAngle)-90)<0.01)
            compare(flight.presentedCard.faceOpacity,defaultFacePercent/100);verify(!flight.presentedCard.concealed)
            flight.progress=1;compare(flight.faceAngle,0);compare(flight.presentedCard.faceOpacity,defaultFacePercent/100)
            compare(flight.finalCard.code,89631139)
            animation.clear()
        }
        function test_fixedKnownBackOpacity() {
            for(const name of ["setOpacityControls","setOpacitySlider","setBackSlider"])
                compare(findChild(ui.contentItem,name),null)
            const known=item("card-53"), unknown=item("card-22")
            compare(known.faceOpacity,defaultFacePercent/100)
            compare(findChild(known,"setCardBack").opacity,defaultBackPercent/100)
            verify(unknown.concealed);compare(unknown.faceOpacity,1);compare(unknown.backOpacity,0)
            const hand=createTemporaryObject(handComponent,ui.contentItem,{opponentHand:true,
                cards:[{instance:998,code:89631139,known:true,location:2}]})
            const remembered=findChild(hand,"card-998")
            compare(remembered.faceOpacity,known.faceOpacity)
            compare(remembered.backOpacity,known.backOpacity)
            const animation=createTemporaryObject(animationComponent,ui.contentItem,{locate:()=>({x:200,y:180,width:80,rotation:0})})
            animation.play({kind:"move",duration:1000,from:{location:2},to:{location:4},
                fromCard:{code:89631139,known:true,location:2},
                card:{code:89631139,known:true,faceDown:true,location:4,instance:99}})
            const flight=animation.flights[0]
            findChild(flight,"cardFlightTravel").pause()
            flight.progress=0.1;compare(flight.presentedCard.backOpacity,0)
            flight.progress=0.8
            compare(flight.presentedCard.faceOpacity,known.faceOpacity)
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
                compare(card.faceOpacity,progress<0.5?1:defaultFacePercent/100,"翻过侧边后立即使用最终半透明牌面")
                if(progress===0.5)verify(Math.abs(Math.abs(flight.faceAngle)-90)<0.01,"盖放过程必须有翻转")
            }
            verify(Math.abs(card.faceOpacity-defaultFacePercent/100)<0.001)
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
                for(const progress of [0,0.5,1]){flight.progress=progress;compare(flight.faceAngle,0);compare(flight.presentedCard.faceOpacity,defaultFacePercent/100);verify(!flight.presentedCard.concealed)}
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
            compare(board.control.menuOptions[1].description,"选项 2（描述未收录）")
            mouseClick(findChild(board.control.menu.contentItem,"cardAction-1"));compare(testSession.answeredChoices,[1])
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
            verify(b.center.x<a.center.x);verify(b.center.y>a.center.y)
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
                verify(entry(n).resolving && badge(n).visible && !badge(n+1).visible)
                compare(badge(n).width,size)
            }
            strip.links=links.map(link=>Object.assign({},link,{solved:true}))
            verify(!strip.visible)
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
                mouseMove(item("bottomReserve"),12,120)
                verify(testDriver.startFastReplayFixture(false,0,false,true))
                session.seekReplay(3)
                check("②")
                session.seekReplay(5)
                check("①")
                const first=item("chainEntry-1")
                mouseMove(first,first.width/2,first.height/2)
                check("②")
                mouseMove(item("bottomReserve"),12,120)
                check("①")
                session.seekReplay(7)
                check("②")
                session.seekReplay(8)
                tryCompare(panel,"highlight",null)
            } finally {session.leave()}
        }
        function test_zzzReplayTurnButtons(){
            const session=client.session
            try {
                verify(testDriver.startFastReplayFixture(false,3,true))
                session.playReplay(false)
                const prev=item("replayPreviousTurn"),next=item("replayNextTurn")
                compare(prev.text,"上一回合");compare(next.text,"下一回合")
                waitForRendering(ui.contentItem)
                verify(!prev.enabled && next.enabled)
                verify(!prev.contentItem.truncated && !next.contentItem.truncated)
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
        function test_zzzReplayScrub(){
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
                mouseClick(item("replayNext"))
                tryCompare(slider,"value",session.replayPosition)
            } finally {session.replayReset.disconnect(observe);session.leave()}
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
                const hint=findChild(pile,"card-903")
                verify(hint.showingTarget && !hint.effectActive,"取对象提示独立于发动流光")
                compare(hint.cardData.instance,903)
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
        function test_onlyTargetOutlineFlashes_data() {
            return [{tag:"field",location:4,duration:500},{tag:"fast",location:4,duration:160},
                    {tag:"grave",location:16,duration:500},{tag:"hand",location:2,duration:500}]
        }
        function test_onlyTargetOutlineFlashes(data) {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const animation=createTemporaryObject(animationComponent,board,{locate:()=>Geometry.rectangle(200,80,90,130,0)})
            board.field.fieldHints=Qt.binding(()=>animation.fieldHints)
            const card={instance:990,code:89631139,known:true,location:data.location,targetSources:[991]}
            const pos={player:0,location:data.location,sequence:0,position:1}
            board.field.scene=data.location===4?{ownMonsters:[card]}:{ownGrave:[card]}
            const hand=createTemporaryObject(handComponent,board,{cards:[card]})
            hand.targetHints=Qt.binding(()=>animation.targetHints)
            animation.play({kind:"target",from:pos,to:pos,card:card,fromCard:card,duration:data.duration})
            const hint=animation.flights[0]
            const tile=findChild(data.location===2?hand:board.field,"card-990")
            const mark=findChild(tile,"cardRelationOutline")
            tryVerify(()=>hint.departed && mark.item)
            const cycles=data.duration<200?1:3
            const inset=mark.item.inset
            for(let step=0;step<=cycles*2;step++) {
                hint.progress=step/(cycles*2)
                fuzzyCompare(mark.opacity,step%2?0.15:1,0.001)
                compare(mark.scale,1)
                compare(mark.item.inset,inset)
                compare(tile.opacity,1)
                compare(tile.contentItem.opacity,1)
            }
            animation.clear()
            verify(mark.visible)
            compare(mark.opacity,1)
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
            const badge=findChild(tile,"negationBadge").item
            verify(!!badge)
            waitForRendering(tile,100)
            const before=grabImage(ui.contentItem)
            const pos={location:4,player:data.opponent?1:0,sequence:0,position:1}
            animation.play({kind:data.kind,from:pos,to:pos,card:card,fromCard:card,duration:1000})
            tryVerify(()=>animation.flights[0].departed)
            waitForRendering(animation,100)
            compare(findChild(tile,"negationBadge").item,badge)
            const during=grabImage(ui.contentItem)
            for (const id of ["fieldAttack-990","fieldDefense-990","card-990"]) {
                const part=findChild(field,id),p=part.mapToItem(ui.contentItem,part.width/2,part.height/2)
                const cx=Math.round(p.x*scale),cy=Math.round(p.y*scale)
                verify(cx>=9 && cy>=5 && cx+9<=before.width && cy+5<=before.height)
                for(let y=cy-5;y<cy+5;y++) for(let x=cx-9;x<cx+9;x++)
                    if(before.pixel(x,y)!==during.pixel(x,y)) compare(during.pixel(x,y),before.pixel(x,y),id+" 不应被提示覆盖")
            }
            verify(data.kind==="target"?tile.showingTarget:tile.effectActive)
            animation.clear()
            verify(!tile.showingTarget && !tile.effectActive)
        }
        function test_fieldRefreshKeepsArtwork() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const card=Object.assign({},client.cardInfo(89631139),{instance:990,location:4,known:true,status:1,type:1})
            board.field.scene={ownMonsters:[card]}
            const tile=findChild(board.field,"card-990")
            const badge=findChild(tile,"negationBadge").item
            verify(!!badge)
            tryVerify(()=>tile.artworkReady)
            for (let i=1;i<=12;i++) {
                board.field.scene={ownMonsters:[Object.assign({},card,{attack:2000+i})]}
                compare(findChild(board.field,"card-990"),tile,"只刷新数值时应复用卡面")
                compare(findChild(tile,"negationBadge").item,badge,"刷新数值不重建无效标志")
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
            const badge=findChild(tile,"negationBadge")
            verify(badge.item && badge.visible)
            // 在红叉可见时取样卡面中心，测试卡原色为 #ad956c。
            tryVerify(()=>{
                const frame=grabImage(ui.contentItem),point=tile.mapToItem(ui.contentItem,40,58)
                const scale=ui.screen.devicePixelRatio
                const x=Math.round(point.x*scale),y=Math.round(point.y*scale)
                return Math.abs(frame.red(x,y)-173)<=1 && Math.abs(frame.green(x,y)-149)<=1 && Math.abs(frame.blue(x,y)-108)<=1
            },3000,"无效标志不改变卡图原色")
            const cross=findChild(badge,"negationCross")
            verify(cross && cross.visible)
            tryVerify(()=>{
                const frame=grabImage(ui.contentItem),scale=ui.screen.devicePixelRatio
                const p=cross.mapToItem(ui.contentItem,cross.width/2,cross.height/2)
                const x=Math.round(p.x*scale),y=Math.round(p.y*scale)
                return frame.red(x,y)>220 && frame.green(x,y)<170
            },3000,"标志中心应显示红叉")
            compare(findChild(badge,"negationTimeline"),null)
            testSession.request={serial:980,message:10,options:[{instance:990,location:4,index:0,action:"攻击"}]}
            const hint=findChild(board.field,"attackAvailable-990")
            tryVerify(()=>hint.item && hint.item.progress>0)
            testSession.request={}
            tryCompare(hint,"item",null)
            for(const change of [{status:0},{faceDown:true},{known:false},{status:0x4000000}]) {
                board.field.scene={ownMonsters:[Object.assign({},monster,change)]}
                const expected=change.status===0x4000000
                const current=findChild(board.field,"card-990")
                compare(current.muted,expected)
                compare(!!findChild(current,"negationBadge").item,expected)
            }
        }
        function test_negationBadgeStaysTopRight() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const card={instance:990,code:89631139,known:true,status:1,type:1,location:4,targetSources:[999]}
            for (const opponent of [false,true]) for (const defensePosition of [false,true]) {
                const cards=[Object.assign({},card,{defensePosition})]
                board.field.scene=opponent ? {opponentMonsters:cards} : {ownMonsters:cards}
                const tile=findChild(board.field,"card-990"),badge=findChild(tile,"negationBadge")
                verify(badge.item && !badge.enabled && findChild(tile,"cardRelationOutline").visible)
                compare(badge.width,(defensePosition?tile.height:tile.width)-2)
                compare(badge.height,(defensePosition?tile.width:tile.height)-2)
                const cross=findChild(badge,"negationCross")
                const center=tile.mapToItem(ui.contentItem,tile.width/2,tile.height/2)
                const p=cross.mapToItem(ui.contentItem,cross.width/2,cross.height/2)
                verify(p.x>center.x && p.y<center.y,"攻守表示和控制方不改变标志位置")
            }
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
                verify(!!findChild(tile(id),"negationBadge").item)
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
            compare(item("card-53").contentItem.opacity,defaultFacePercent/100)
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
            return [{tag: "turn-order", message: 0, title: "选择先后攻"},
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
            const dialog=createTemporaryObject(responseComponent,ui.contentItem,{session:testSession})
            for(let selected=0;selected<data.count;++selected) {
                testSession.request={serial:120+selected,message:data.message,title:"选择",min:1,max:1,mode:data.mode,
                    options:Array.from({length:data.count},(_,i)=>({label:"选项"+i,code:89631139,position:1<<i}))}
                tryCompare(dialog,"opened",true)
                let lastX=-1, rowY=-1
                for(let i=0;i<data.count;++i) {
                    const button=findChild(dialog.contentItem,"imageOption-"+i)
                    verify(button.visible)
                    verify(button.x>lastX);lastX=button.x
                    if(i)compare(button.y,rowY)
                    rowY=button.y
                    if(data.mode==="rps")tryCompare(findChild(button,"gestureImage-"+i),"status",Image.Ready)
                    if(data.mode==="position") {
                        const card=findChild(button,"positionCard-"+i)
                        compare(card.rotation,i>=2?-90:0)
                        compare(card.concealed,i===1||i===3)
                        tryCompare(card,"artworkReady",true)
                    }
                }
                mouseClick(findChild(dialog.contentItem,"imageOption-"+selected))
                compare(testSession.answeredSerial,120+selected)
                compare(testSession.answeredChoices,[selected])
                tryCompare(dialog,"visible",false)
            }
        }
        function verifyFieldCenter(surface) {
            const center = item("duelPlane").mapToItem(ui.contentItem, 500, 360)
            const actual = surface.mapToItem(ui.contentItem, surface.width / 2, surface.height / 2)
            verify(Math.abs(actual.x - center.x) < 1, "水平对齐中央格")
            verify(Math.abs(actual.y - center.y) < 1, "垂直对齐中央格")
        }
        function test_duelBannerFollowsField() {
            const animation = item("duelAnimations"), banner = item("duelBanner")
            try {
                animation.play({kind:"banner", text:"第 3 回合", duration:5000})
                tryCompare(banner, "opacity", 1)
                tryCompare(banner, "slide", 0)
                for(const size of test_layout_data()) {
                    ui.width = size.w
                    ui.height = size.h
                    wait(100)
                    verifyFieldCenter(banner)
                    if(captureDirectory && size.tag === "standard")
                        grabImage(ui.contentItem).save(captureDirectory + "/field-turn.png")
                }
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
            animation.clear()
            compare(findChild(board.field,"pile-0-1").shuffleOffset,0)
        }
        function test_drawCounterRemainsVisibleAndCountsEachDeparture() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            board.field.scene={ownDeck:Array.from({length:35},(_,i)=>({instance:900+i,kind:"hidden",faceDown:true}))}
            const animation=createTemporaryObject(animationComponent,ui.contentItem,{locate:location=>({x:200,y:180,width:80,rotation:0})})
            board.field.pileDepartures=Qt.binding(()=>animation.pileDepartures)
            board.field.counterLayer=animation
            for(let i=0;i<5;++i)animation.play({kind:"move",duration:240,delay:100+i*83,
                from:{player:0,location:1,sequence:0},to:{player:0,location:2,sequence:i},
                fromCard:{code:0,known:false},card:{instance:100+i,code:89631139,known:true,location:2}})
            const badge=findChild(board.field,"pileCountBadge-0-1"),pile=findChild(board.field,"cardPile-0-1")
            compare(badge.text,"40");compare(pile.count,40);verify(badge.floating)
            verify(animation.flights.every(f=>!f.visible),"延迟中的飞行副本不能覆盖卡组数量")
            const values=[40]
            while(animation.activeCount){
                wait(10)
                const count=Number(badge.text)
                if(count!==values[values.length-1])values.push(count)
                verify(badge.visible);compare(pile.count,count)
            }
            compare(values,[40,39,38,37,36,35]);compare(badge.opacity,0)
            const floating=findChild(animation,"pileFloatingCount-0-1")
            verify(floating.visible);compare(floating.text,"35");verify(floating.z>0)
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
            panel.cards=Array.from({length:20},(_,i)=>Object.assign({},client.cardInfo(89631139),{instance:9100+i,known:true}))
            const grid=findChild(panel,"zoneCardsView")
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
            const cards=Array.from({length:30},(_,i)=>Object.assign({},client.cardInfo(89631139),{instance:9200+i,known:true}))
            const grid=findChild(panel,"zoneCardsView")
            for(const count of [7,12,13,18,10,30]) {
                panel.cards=cards.slice(0,count)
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
                known:true,targetSources:i===9?[499]:[]}))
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
            compare(arrived.mapToItem(grid,0,0).x,original.x)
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
            row.entry={author:"系统",text:"欢迎来到房间",side:"system",role:"系统",self:false}
            verify(!bubble.visible)
            verify(findChild(row,"chatSystemText").visible)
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
            const search=item("cardSearchDialog")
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
                const heightRatio=hud.height/opponentHand.heightFor(opponentHand.cards.length)
                verify(heightRatio>0.90 && heightRatio<0.95,
                    "玩家信息卡略矮于对手手牌，并保留相同比例："+size)
                const hand=item("ownHandRow"),controls=item("handTimingControls")
                const controlStart=controls.mapToItem(stage,0,0),controlEnd=controls.mapToItem(stage,controls.width,controls.height)
                verify(Math.abs(start.x-10)<0.01,"文字固定左边距")
                verify(Math.abs(end.y-(stage.height-8))<0.01,"文字固定底边距")
                verify(Math.abs(controlEnd.x-(stage.width-10))<0.01,"按钮固定右边距")
                verify(Math.abs(controlEnd.y-(stage.height-8))<0.01,"按钮固定底边距")
                verify(end.x<=hand.mapToItem(stage,hand.leftInset,0).x,"提示不能挤进手牌区")
                verify(controls.mapToItem(stage,0,0).x>=hand.mapToItem(stage,hand.width-hand.rightInset,0).x,"时点按钮在手牌右侧")
                const buttons=[findChild(controls,"surrenderButton"),...([1,2,3].map(mode=>findChild(controls,"timingMode-"+mode)))]
                for(let i=0;i<buttons.length;++i) {
                    compare(buttons[i].width,buttons[i].height,"时点按钮保持正方形")
                    compare(buttons[i].y,buttons[0].y,"三个按钮横向排列")
                    if(i>0)verify(buttons[i].x>=buttons[i-1].x+buttons[i-1].width+4)
                    compare(buttons[i].text,"")
                    compare(findChild(buttons[i],"controlIcon-"+i).kind,["surrender","ignore","all","available"][i])
                    compare(buttons[i].ToolTip.text,["投降","忽略时点","全部时点","可用时点"][i])
                }
                compare(prompt.maximumLineCount,1)
                const pile=item("cardPile-1-1"),hudBottom=hud.mapToItem(stage,0,hud.height).y
                const topCard=findChild(pile,"card-0")
                const top=Math.min(...[[0,0],[topCard.width,0],[topCard.width,topCard.height],[0,topCard.height]].map(p=>topCard.mapToItem(stage,p[0],p[1]).y))
                verify(top-hudBottom>=16,"信息栏与抬高的卡堆应至少相隔 16 像素："+size+" / "+(top-hudBottom))
            }
            client.cancelSelection();verify(!prompt.visible)
        }
        function test_whiteFlagOpensConfirmation() {
            const controls=item("handTimingControls"),flag=item("surrenderButton"),dialog=item("surrenderDialog")
            const savedMode=client.session.chainMode
            verify(!controls.surrenderEnabled,"离线预览不能直接投降")
            controls.surrenderEnabled=true
            try {
                mouseClick(flag);tryCompare(dialog,"opened",true)
                verifyFieldCenter(dialog.background)
                ui.width = 1920
                ui.height = 800
                wait(100)
                verifyFieldCenter(dialog.background)
                compare(client.session.chainMode,savedMode,"白旗不能修改时点模式")
                mouseClick(findChild(dialog.contentItem,"cancelSurrenderButton"))
                tryCompare(dialog,"visible",false)
            } finally {
                dialog.close()
                controls.surrenderEnabled=Qt.binding(()=>client.session.inDuel && !client.session.observer && !client.session.info.finished)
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
        function test_statusValuesAndHiddenCards() {
            const status = createTemporaryObject(statusComponent, ui.contentItem,
                {cardData: {code: 1, instance: 91, type: 0x800001, attack: 3300, defense: 2000, baseAttack: 3000, baseDefense: 2500, rank: 4, counterText: "魔力指示物：3", changesText: "暗"}})
            compare(findChild(status, "fieldAttack-91").text, "3300")
            compare(findChild(status, "fieldAttack-91").color, Theme.increased)
            compare(findChild(status, "fieldDefense-91").color, Theme.decreased)
            compare(findChild(status, "fieldLevel-91").text, "R4")
            compare(findChild(status, "fieldCounters-91").text, "魔力指示物：3")
            compare(findChild(status, "fieldChanges-91").text, "暗")
            status.cardData = Object.assign({}, status.cardData, {faceDown: true, printedAttack: 3000, printedDefense: 2500})
            verify(findChild(status, "fieldAttack-91").visible)
            compare(findChild(status, "fieldAttack-91").text,"3000")
            compare(findChild(status, "fieldDefense-91").text,"2500")
            compare(findChild(status, "fieldAttack-91").color,Theme.number)
            status.opponent = true
            verify(findChild(status, "fieldAttack-91").visible)
            compare(findChild(status, "fieldAttack-91").text,"3000")
            verify(!findChild(status, "fieldCounters-91").visible)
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
        function test_pendulumScaleUsesItsZone() {
            const status = createTemporaryObject(statusComponent, ui.contentItem,
                {monsterZone: false, pendulumSide: 0, cardData: {code: 1, instance: 92, type: 0x1000001, lscale: 2, rscale: 8}})
            const scale = findChild(status, "fieldScale-92")
            verify(scale.visible);compare(scale.text, "2")
            status.pendulumSide = 1
            compare(scale.text, "8")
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
            verify(button !== null);compare(button.text, "BP")
            mouseClick(button);compare(testSession.answeredChoices, [4])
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
                const center=button.mapToItem(plane,button.width/2,button.height/2)
                verify(Math.abs(center.x-(option.phase===512?756:500))<0.01,"EP 固定在右格，BP/M2 固定在中格并水平居中")
                verify(Math.abs(center.y-360)<0.01,"阶段按钮应在格子内垂直居中")
            }
            const end=options.find(o=>o.phase===512)
            mouseClick(findChild(board.field,"phaseAction-"+end.index))
            compare(testSession.answeredChoices,[end.index])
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
        function test_declinedQuestionKeepsTextWhileClosing() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const original="对方发动了效果，是否进行连锁？"
            testSession.request={serial:1080,message:16,title:original,min:1,max:1,options:[
                {index:0,instance:11,location:2,action:"发动效果"},{index:1,decline:true,label:"不连锁"}]}
            const question=findChild(board.control,"chainQuestion")
            tryCompare(question,"opened",true)
            mouseClick(findChild(question.contentItem,"chainNo"))
            compare(testSession.answeredChoices,[1])
            compare(findChild(question.contentItem,"chainQuestionText").text,original,"退出动画不能切换成默认询问文字")
            tryCompare(question,"visible",false)
        }
        function test_effectQuestionKeepsLayoutWhileClosing() {
            const dialog=createTemporaryObject(responseComponent,ui.contentItem,{session:testSession})
            testSession.request={serial:1081,message:12,title:"是否发动这张卡的效果？",min:1,max:1,options:[{label:"是"},{label:"否"}]}
            tryCompare(dialog,"opened",true)
            const oldHeight=dialog.height
            testSession.answer(1081,[1])
            compare(dialog.title,"效果确认")
            compare(dialog.height,oldHeight,"关闭时不能突然变成默认窗口尺寸")
            tryCompare(dialog,"visible",false)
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
            verify(question !== null)
            tryCompare(question, "opened", true)
            const candidate=findChild(board,"card-11")
            verify(candidate.activatable,"确认是否连锁之前就应显示可发动提示")
            const glow=findChild(candidate,"cardActivityLoader")
            tryVerify(()=>glow.item!==null)
            const spread=glow.item.waveSpread
            wait(120);verify(glow.item.waveSpread!==spread,"可发动光波必须持续扩散")
            board.control.activateCard(11,candidate)
            verify(!board.control.menu.opened,"亮起候选卡不应绕过是否连锁的确认")
            mouseClick(findChild(question.contentItem, "chainYes"))
            tryCompare(question, "opened", false)
            compare(testSession.answeredSerial, -1, "点是只是回到场地，不能发送发动响应")
            const card = findChild(board, "card-11")
            mouseClick(card)
            tryCompare(board.control.menu, "opened", true)
            compare(board.control.menuOptions.length, 2)
            mouseClick(findChild(board.control.menu.contentItem, "cardAction-1"))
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
            const question = findChild(board.control, "chainQuestion")
            tryCompare(question, "opened", true)
            mouseClick(findChild(question.contentItem, "chainYes"))
            tryCompare(question, "opened", false)
            mouseClick(board, 50, 520, Qt.RightButton)
            tryCompare(question, "opened", true)
            compare(testSession.answeredSerial, -1, "右键回到询问不能直接放弃连锁")
            mouseClick(findChild(question.contentItem, "chainNo"))
            compare(testSession.answeredChoices, [1])
            testSession.request = {serial: 82, message: 16, min: 1, max: 1, options: choices}
            waitForRendering(board)
            tryCompare(question, "visible", false)
            verify(board.control.selectable(11))
            mouseClick(board, 50, 520, Qt.RightButton)
            compare(testSession.answeredSerial, 81)
            mouseClick(card)
            tryCompare(board.control.menu, "opened", true)
            testSession.request = {serial: 83, message: 16, min: 1, max: 1,
                options: choices.concat([{index: 1, decline: true}])}
            tryCompare(question, "opened", true)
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
        function test_iterativeMaterialsCanUnselectAndFinishAutomatically() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            testSession.request={serial:101,message:26,min:1,max:1,finishable:true,cancelable:true,options:[
                {index:0,instance:11,location:2,alreadySelected:true},
                {index:1,instance:12,location:2,alreadySelected:false}]}
            waitForRendering(board)
            compare(testSession.answeredSerial,-1)
            const selected=findChild(board,"card-11")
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
            compare(client.detail.code, 89631139)
            compare(client.selectedCount, 0)
            mouseClick(card)
            tryCompare(board.control.menu, "opened", true)
            compare(board.control.menuOptions.length, 1)
            compare(board.control.menuOptions[0].index, 1)
            compare(testSession.answeredSerial, -1)
            // 右键收起菜单不会发送取消或误选另一个同名实例。
            mouseClick(board, 50, 520, Qt.RightButton)
            tryCompare(board.control.menu, "opened", false)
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
            tryCompare(board.control.extraDeck, "opened", true)
            const card = findChild(board.control.extraDeck.contentItem, "extraDeckCard-3")
            verify(card !== null)
            tryCompare(card, "artworkReady", true)
            verify(card.activatable && !card.effectActive,"可特殊召唤的卡片使用外扩波纹")
            mouseClick(card)
            compare(testSession.answeredSerial, 62)
            compare(testSession.answeredChoices, [7])
        }
        function test_extraDeckGroupsPrioritizeActions() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const cards=Array.from({length:15},(_,i)=>Object.assign({},client.cardInfo(89631139),
                {instance:600+i,known:true,faceDown:i>=3}))
            board.field.scene={ownExtra:cards}
            const popup=board.control.extraDeck
            const pile=findChild(board,"pile-0-64")
            const option=(index,i,action)=>({index,instance:600+i,relativePlayer:0,location:64,sequence:i,action})
            testSession.request={serial:77,message:11,options:[option(9,7,"特殊召唤"),option(5,2,"发动效果"),
                option(21,7,"发动效果"),Object.assign(option(4,0,"特殊召唤"),{relativePlayer:1})]}
            waitForRendering(board)
            mouseClick(pile);tryCompare(popup,"opened",true)
            const tile=i=>findChild(popup.contentItem,"extraDeckCard-"+i)
            const place=i=>tile(i).mapToItem(popup.contentItem,0,0)
            compare(popup.title,"我方额外卡组")
            compare(popup.groups.length,2)
            compare(popup.groups[0].entries.map(e=>e.sequence),[2,0,1])
            compare(popup.groups[1].entries.map(e=>e.sequence),[7,3,4,5,6,8,9,10,11,12,13,14])
            verify(place(2).x<place(0).x && place(7).y>place(0).y && place(7).x<place(3).x)
            verify(place(14).y+tile(14).height<=popup.availableHeight,"十五张卡在最小窗口也要全部显示")
            verify(tile(2).enabled && tile(7).enabled && tile(2).activatable && tile(7).activatable)
            compare(tile(7).faceOpacity,1,"可操作的里侧卡也显示完整亮度")
            compare(tile(7).backOpacity,0)
            const wave=findChild(tile(2),"cardActivityLoader")
            tryVerify(()=>wave.item!==null && wave.item.waveProgress>0)
            verify(!wave.item.effectActive)
            compare(wave.item.accent,Theme.available)
            const spread=wave.item.waveSpread
            wait(120)
            verify(wave.item.waveSpread!==spread,"可发动的额外卡片使用外扩波纹")
            compare(wave.item.progress,0,"可操作提示不能播放正在发动的绕边流光")
            const gapX=place(0).x-place(2).x-tile(2).width
            const gapY=place(8).y-place(7).y-tile(7).height
            const hand=item("ownHandRow")
            const gap=hand.stepFor(2)-hand.heightFor(2)*177/254
            fuzzyCompare(gapX,gap,0.01,"每列间距与展开的手牌相同")
            fuzzyCompare(gapY,gap,0.01,"每行只留卡间距，不留文字行")
            verify(tile(2).parent.clip && tile(2).x>0 && tile(2).y>0,"波纹只在本格内扩散")
            verify(!tile(0).enabled && tile(0).opacity===1 && tile(0).faceOpacity===1 && !tile(0).effectActive && !tile(0).activatable)
            mouseClick(tile(0));compare(testSession.answerCount,0)
            mouseClick(tile(7));tryCompare(board.control.menu,"opened",true)
            mouseClick(findChild(board.control.menu.contentItem,"cardAction-21"))
            compare(testSession.answeredSerial,77);compare(testSession.answeredChoices,[21])
            tryCompare(popup,"visible",false)
            board.field.scene={ownExtra:cards.slice(3)}
            mouseClick(pile);tryCompare(popup,"opened",true)
            compare(popup.groups.length,1);verify(!popup.showSections)
            compare(popup.title,"我方额外卡组")
            verify(!tile(0).enabled);mouseClick(tile(0));compare(testSession.answerCount,1)
            testSession.request={serial:78,message:11,options:[option(6,5,"发动效果")]}
            tryCompare(popup,"visible",false)
            compare(testSession.answerCount,1)
        }
        function test_extraDeckChainKeepsOriginalResponseIndex() {
            const board=createTemporaryObject(boardFixture,ui.contentItem)
            const cards=[601,602].map(instance=>Object.assign({},client.cardInfo(89631139),
                {instance,known:true,faceDown:false}))
            board.field.scene={ownExtra:cards}
            testSession.request={serial:79,message:16,options:[
                {index:12,instance:602,relativePlayer:0,location:64,sequence:1,action:"发动效果"},
                {index:13,decline:true,label:"不连锁"}]}
            const question=findChild(board.control,"chainQuestion")
            tryCompare(question,"opened",true)
            mouseClick(findChild(question.contentItem,"chainYes"))
            tryCompare(question,"visible",false)
            const popup=board.control.extraDeck
            mouseClick(findChild(board,"pile-0-64"))
            tryCompare(popup,"opened",true)
            compare(popup.groups.length,1)
            compare(popup.groups[0].title,"表侧表示")
            compare(popup.title,"我方额外卡组")
            compare(popup.groups[0].entries.map(e=>e.sequence),[1,0])
            mouseClick(findChild(popup.contentItem,"extraDeckCard-1"))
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
        function test_hiddenCardDetails() {
            mouseClick(item("card-105"))
            compare(client.detail.code, 0)
            compare(client.detail.image, "")
            compare(item("detailName").text, "未公开卡片")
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
        function test_localReplayLibrary() {
            mouseClick(item("mainMenuButton"))
            const menu=item("mainMenu")
            tryCompare(menu,"opened",true)
            mouseClick(findChild(menu.contentItem,"replayLibraryButton"))
            const library=item("replayLibrary")
            tryCompare(library,"opened",true)
            const search=findChild(library.contentItem,"replayFilter")
            const list=findChild(library.contentItem,"localReplayList")
            compare(list.count,2)
            search.text="PRACTICE"
            compare(list.count,1)
            compare(list.model[0].name,"2026/practice")
            search.text=list.model[0].modified.substring(0,10)
            compare(list.count,2)
            search.text="missing"
            compare(list.count,0)
            library.close();tryCompare(library,"visible",false)
            library.open();tryCompare(library,"opened",true)
            compare(list.count,2);compare(search.text,"")
            library.close();tryCompare(library,"visible",false)
        }
        function test_searchAndInspect() {
            mouseClick(item("mainMenuButton"))
            const menu=item("mainMenu")
            tryCompare(menu,"opened",true)
            mouseClick(findChild(menu.contentItem,"searchButton"))
            const dialog = item("cardSearchDialog")
            tryCompare(dialog, "opened", true)
            verify(dialog.y >= 0 && dialog.y + dialog.height <= ui.height, "最小窗口下高弹窗不能越界")
            const input = item("cardSearchInput")
            input.text = "89631139"
            compare(dialog.matches.length, 1)
            waitForRendering(ui.contentItem)
            mouseClick(item("search-result-89631139"))
            tryCompare(dialog, "opened", false)
            tryCompare(dialog, "visible", false)
            compare(client.detail.code, 89631139)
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
            for(const id of [11, 33, 42, 53, 101, 105]) {
                const card = item("card-" + id)
                verify(Math.abs(card.width / card.height - 177 / 254) < 0.001,
                       "卡片 " + id + " 在 " + data.tag + " 下比例错误：" + card.width + "×" + card.height)
            }
        }
        function test_artworkAndPerspective() {
            for(const id of [11, 33, 42, 53, 101, 105])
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
            const leftTop = item("opponentGravePanel")
            const leftBottom = item("opponentBanishedPanel")
            compare(findChild(ui.contentItem,"ownExtraPanel"),null)
            const rightTop = item("ownBanishedPanel")
            const rightBottom = item("ownGravePanel")
            const hand = item("ownHandRow")
            const info = item("cardInformationPanel")
            const duelInfo = item("duelInformationPanel")
            const lt = leftTop.mapToItem(ui.contentItem, 0, 0)
            const lb = leftBottom.mapToItem(ui.contentItem, 0, 0)
            const rt = rightTop.mapToItem(ui.contentItem, 0, 0)
            const rb = rightBottom.mapToItem(ui.contentItem, 0, 0)
            const hp = hand.mapToItem(ui.contentItem, 0, 0)
            const ip = info.mapToItem(ui.contentItem, 0, 0)
            const dp = duelInfo.mapToItem(ui.contentItem, 0, 0)
            const opponentExtra=item("opponentExtraPanel"),reserve=item("bottomReserve")
            const op=opponentExtra.mapToItem(ui.contentItem,0,0)
            compare(findChild(ui.contentItem,"operationPanel"),null)
            compare(ip.x,lt.x);compare(ip.y,12)
            verify(ip.y+info.height<lt.y && lb.x===lt.x && info.height>ui.height*0.5,"左侧上半部显示详情，下方为对方墓地、对方除外")
            verify(op.x===rt.x && rt.x===rb.x && op.y+opponentExtra.height<rt.y,"右侧依次为对方表侧额外、我方除外和我方墓地")
            verify(dp.x===rt.x && dp.y>=rb.y+rightBottom.height,"按需操作位于我方墓地下方")
            const stage=item("duelStage"), hud=item("fieldStatusPanel")
            const hudPoint=hud.mapToItem(stage,0,0)
            compare(hudPoint.x,10);compare(hudPoint.y,8)
            const ownHud=item("playerFrame-0"), opponentHud=item("playerFrame-1")
            compare(ownHud.mapToItem(stage,0,0).x,10)
            verify(Math.abs(opponentHud.mapToItem(stage,opponentHud.width,0).x-(stage.width-10))<0.5,"对方信息位于右上角")
            const pile=item("pile-1-1"), pileTop=pile.mapToItem(stage,0,0)
            verify(hudPoint.y+hud.height<=pileTop.y,"状态面板不能遮挡卡组："+(hudPoint.y+hud.height)+" / "+pileTop.y)
            if(client.liveMode) {
                const deckTop=findChild(pile,"card-0")
                const corners=[[0,0],[deckTop.width,0],[deckTop.width,deckTop.height],[0,deckTop.height]].map(p=>deckTop.mapToItem(stage,p[0],p[1]))
                verify(hudPoint.y+hud.height<=Math.min(...corners.map(p=>p.y)),"卡堆升高后也不能被玩家信息遮挡："+data.tag+" / "+(hudPoint.y+hud.height)+" / "+Math.min(...corners.map(p=>p.y)))
            }
            const action = client.liveMode ? item("cardResponseActions") : item("beginSelectionButton")
            const ap = action.mapToItem(duelInfo, 0, 0)
            if(action.visible)verify(ap.y>=0 && ap.y + action.height <= duelInfo.height + 1, "操作按钮不能溢出右侧操作区")
            verify(rightTop.width >= 196 && leftTop.width === rightTop.width, "两侧等宽并保留操作空间")
            compare(info.width,leftTop.width)
            compare(leftBottom.width,leftTop.width)
            if(data.tag==="standard") verify(leftTop.width===247 && leftTop.cardWidth>=48,"放宽侧栏并保留卡图大小")
            verify(lt.y + leftTop.height <= lb.y)
            verify(rt.y + rightTop.height <= rb.y)
            verify(lt.x + leftTop.width < hp.x)
            verify(hp.x + hand.width < rt.x)
            verify(hand.width > 420)
            const field=item("duelField"), fieldPlane=item("duelPlane")
            const ownCard=findChild(hand,"card-"+hand.cards[0].instance)
            const extra=item("duelInteraction").extraDeck
            compare(extra.tileHeight,ownCard.height)
            compare(extra.tileWidth,ownCard.width)
            const nearLeft=fieldPlane.mapToItem(ui.contentItem,500-116*177/254/2,710)
            const nearRight=fieldPlane.mapToItem(ui.contentItem,500+116*177/254/2,710)
            verify(Math.abs(ownCard.width/(nearRight.x-nearLeft.x)-1)<0.005,"我方手牌与近端边缘的宽度误差应低于 0.5%")
            const comparisons=[]
            const gravePose=field.pointFor({player:0,location:16,sequence:0,position:1},ui.contentItem)
            const graveWidth=(Math.abs(gravePose.corners[1].x-gravePose.corners[0].x)+Math.abs(gravePose.corners[2].x-gravePose.corners[3].x))/2
            for(const entry of [[leftTop,1,16],[leftBottom,1,32],[rightTop,0,32],[rightBottom,0,16]]) {
                const panel=entry[0]
                const card=findChild(panel,"card-"+panel.cards[0].instance)
                verify(card!==null)
                compare(card.height,rightBottom.cardHeight,"四个侧栏的卡图尺寸必须一致")
                comparisons.push({zone:panel.title,ratio:card.width/graveWidth})
            }
            verify(comparisons.every(c=>c.ratio<=1),"侧栏卡图不应大于场上我方墓地卡面")
            for(const [panel,rows] of [[leftTop,3],[leftBottom,2],[opponentExtra,1],[rightTop,2],[rightBottom,3]]) {
                compare(panel.cardHeight,rightBottom.cardHeight)
                compare(panel.columns,6);compare(panel.visibleRows,rows)
                const grid=findChild(panel,"zoneCardsView")
                compare(Math.floor(grid.width/grid.cellWidth),panel.columns,"侧栏每行六张")
                fuzzyCompare(panel.cardStep/panel.cardWidth,0.75,0.01,"侧栏卡图横向露出四分之三")
                fuzzyCompare(grid.cellHeight/panel.cardHeight,0.75,0.01,"侧栏卡图纵向露出四分之三")
                fuzzyCompare(grid.height,panel.cardHeight+(rows-1)*grid.cellHeight,1,"视口恰好容纳额定行数")
            }
            verify(leftTop.height > leftBottom.height && rightBottom.height > rightTop.height,"墓地应比除外区更高")
            verify(reserve.height>=184 && reserve.height<=208,"保留原底栏的高度")
            if(data.h===760) compare(Math.round(reserve.height),184)
            compare(reserve.width,stage.width)
            const strip=item("chainStrip")
            verify(strip.x+strip.width<=reserve.width && strip.y+strip.height<=reserve.height)
            compare(duelInfo.parent.scale,1)
            compare(item("cardEffectText").font.pixelSize,16)
            for(let player=0;player<2;++player) {
                const row=item(player===0?"ownHandRow":"opponentHandRow")
                const pose=field.pointFor({player:player,location:4,sequence:2,position:1},ui.contentItem)
                const a=pose.corners[0], b=pose.corners[1]
                const ratio=row.heightFor(16)*177/254/Math.hypot(b.x-a.x,b.y-a.y)
                // 原版风格的近大远小：手牌位于近端，20° 下比怪兽区同尺寸卡片的投影宽约 11%。
                if(player===0) verify(ratio>=1.10 && ratio<=1.12,"20° 下我方手牌与怪兽区的深度比例："+ratio)
            }
            const chat=item("chatPanel"), cp=chat.mapToItem(ui.contentItem,0,0)
            compare(chat.width,rightBottom.width)
            verify(cp.y>=rb.y+rightBottom.height,"聊天位于我方墓地下方")
            verify(chat.height>=130,"聊天保留输入和消息空间")
            for(const name of ["chatInput","sendChatButton","sendTipButton"]) {
                const control=item(name), p=control.mapToItem(chat,0,0)
                verify(p.x>=0 && p.y>=0 && p.x+control.width<=chat.width && p.y+control.height<=chat.height,"聊天控件不能溢出")
            }
            const artwork=item("detailArtwork"),name=item("detailName"),effect=item("cardEffectText")
            const edge=artwork.mapToItem(info,artwork.width,artwork.height)
            verify(name.mapToItem(info,0,0).y>=edge.y && effect.mapToItem(info,0,0).y>name.mapToItem(info,0,name.height).y,"从上到下依次显示卡图、卡名和效果")
            const rp=reserve.mapToItem(ui.contentItem,0,0)
            verify(Math.abs(cp.y+chat.height-rp.y-reserve.height)<1,"聊天底部与预留栏底部对齐")
            verify(ip.x+info.width<cp.x,"聊天区应在效果栏右侧")
            const opponent=item("opponentHandRow"), plane=item("duelPlane")
            const handCard=findChild(opponent,"card-"+opponent.cards[0].instance)
            // 对方手牌正立，上边缘和落场终点分别使用各自的坐标。
            const handLeft=handCard.mapToItem(ui.contentItem,0,0)
            const handRight=handCard.mapToItem(ui.contentItem,handCard.width,0)
            const handInStage=handCard.mapToItem(stage,0,0)
            verify(handInStage.y>=24,"对手手牌上方至少留 24 像素："+handInStage.y)
            verify(handInStage.x>=ownHud.mapToItem(stage,ownHud.width,0).x,"对手手牌不能被我方状态面板遮挡")
            const lastHandCard=findChild(opponent,"card-"+opponent.cards[opponent.cards.length-1].instance)
            const handEnd=lastHandCard.mapToItem(stage,lastHandCard.width,0)
            verify(handEnd.x<=opponentHud.mapToItem(stage,0,0).x,"对手手牌不能被对方状态面板遮挡")
            const cardWidth=116*177/254
            const edgeLeft=plane.mapToItem(ui.contentItem,500-cardWidth/2,10)
            const edgeRight=plane.mapToItem(ui.contentItem,500+cardWidth/2,10)
            const widthRatio=Math.abs(handRight.x-handLeft.x)/(edgeRight.x-edgeLeft.x)
            verify(Math.abs(widthRatio-1)<0.001,"手牌下边宽度必须使用场地边缘的透视比例："+widthRatio)
            const farCard=field.pointFor({player:1,location:8,sequence:2,position:1},ui.contentItem)
            const farTopWidth=Math.abs(farCard.corners[3].x-farCard.corners[2].x)
            // 手牌落脚点在 y=10，远端场上卡片上边在 y=46；更强透视下需计入这段深度差。
            const expectedFarRatio=field.depthScale(10)/field.depthScale(46)
            verify(Math.abs(Math.abs(handRight.x-handLeft.x)/farTopWidth-expectedFarRatio)<0.001,
                "手牌与远端场上卡片应保持同一物理尺寸及相应深度差")
            const handBottom=opponent.mapToItem(ui.contentItem,0,opponent.height)
            const fieldEdge=plane.mapToItem(ui.contentItem,500,10)
            const overlap=handBottom.y-fieldEdge.y
            verify(Math.abs(overlap)<0.5,"对方手牌下边缘应与场地上边缘重合："+overlap)
            verify(rp.y>stage.mapToItem(ui.contentItem,0,stage.height).y)
            for(const object of [leftTop, leftBottom, opponentExtra, rightTop, rightBottom, info, reserve, chat]) {
                const p = object.mapToItem(ui.contentItem, 0, 0)
                verify(p.x >= 0 && p.y >= 0)
                verify(p.x + object.width <= ui.width)
                verify(p.y + object.height <= ui.height,object.objectName+" 超出窗口："+(p.y+object.height)+" / "+ui.height)
            }
        }
        // 最后运行真实消息驱动的布局检查，避免改变前面示例场面的测试条件。
        function test_zzSideDeckingOpensAndRestoresDraft() {
            testDriver.startSideLobby();tryCompare(client.session,"joined",true)
            const deck={main:[89631139,89631139],extra:[],side:[14558127]}
            verify(client.session.submitDeckData(deck))
            const room=item("connectionDialog")
            room.open();tryCompare(room,"opened",true)
            verify(findChild(room.contentItem,"roomDeckControls").visible)
            verify(findChild(room.contentItem,"roomLobbyControls").visible)
            client.deckEditor.clear();client.deckEditor.add(46986414)
            const draft=client.deckEditor.data
            testDriver.sideTransition(false)
            tryCompare(client.session,"siding",true)
            const dialog=item("deckEditorDialog");tryCompare(dialog,"opened",true)
            tryCompare(room,"visible",false)
            verify(!findChild(room.contentItem,"roomDeckControls").visible)
            verify(!findChild(room.contentItem,"roomLobbyControls").visible)
            verify(ui.unfinishedDuel,"换备期间仍属于未完成的比赛")
            verify(client.deckEditor.siding)
            const submit=findChild(dialog.contentItem,"submitSideButton")
            verify(client.deckEditor.move(0,0,2));verify(!submit.enabled)
            verify(client.deckEditor.move(2,0,0));verify(submit.enabled)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/side-deck.png")
            mouseClick(submit);tryCompare(client.session,"sideSubmitted",true);verify(!submit.enabled)
            testDriver.sideTransition(true);tryCompare(client.session,"inDuel",true);tryCompare(dialog,"visible",false)
            compare(client.deckEditor.data,draft);verify(client.deckEditor.dirty)
            const closingRequest=JSON.stringify(client.session.request)
            ui.close();tryCompare(item("exitDialog"),"opened",true);verify(ui.visible)
            mouseClick(findChild(item("exitDialog").contentItem,"exitCancelButton"))
            tryCompare(item("exitDialog"),"visible",false)
            compare(JSON.stringify(client.session.request),closingRequest)
            client.session.leave()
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
            compare(remembered.faceOpacity,defaultFacePercent/100)
            compare(remembered.backOpacity,defaultBackPercent/100)
            verify(item("card-"+hand()[1].instance).concealed)
            mouseMove(remembered,remembered.width/2,remembered.height/2)
            tryVerify(()=>client.detail.code===89631139 && client.detail.inferred)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/opponent-hand-memory.png")
            testDriver.sendFixtureMessage("3200000000010204000101000800000000")
            tryVerify(()=>hand().length===4 && hand().every(c=>!c.code))
            tryVerify(()=>!client.detail.code)
        }
        function checkChainStrip() {
            const strip=item("chainStrip"),animation=item("duelAnimations")
            const spell=client.scene.ownSpells[1]
            testDriver.sendFixtureMessage("46ee25fe04000801000008010000000001")
            tryCompare(strip,"visible",true)
            const first=item("chainEntry-1")
            compare(first.code,spell.code)
            compare(first.link.confirmed,false)
            verify(animation.flights.some(f=>f.style==="activate" && f.card.code===spell.code))
            testDriver.sendFixtureMessage("4701")
            tryVerify(()=>first.link.confirmed)
            compare(item("chainEntry-1"),first)
            testDriver.sendFixtureMessage("46a3a95705000401000140000000000002")
            tryVerify(()=>strip.links.length===2)
            testDriver.sendFixtureMessage("4702")
            compare(findChild(animation,"chainNumber-2"),null)
            const second=findChild(item("bottomReserve"),"chainEntry-2")
            verify(second && second.link.player===1 && second.link.location===64)
            mouseMove(second,second.width/2,second.height/2)
            tryVerify(()=>client.detail.code===89631139)
            testDriver.sendFixtureMessage("4802")
            tryCompare(second,"resolving",true)
            testDriver.sendFixtureMessage("4902")
            tryCompare(item("chainNumber-2"),"visible",false)
            verify(item("chainNumber-1").visible)
            testDriver.sendFixtureMessage("4801")
            testDriver.sendFixtureMessage("4c01")
            tryVerify(()=>strip.links[0].negated===true)
            const source=()=>findChild(item("duelField"),"card-"+spell.instance)
            verify(source().muted && findChild(item("chainEntry-1"),"card-0").muted)
            const show=animation.flights.find(f=>f.negated && f.card.code===spell.code)
            verify(!!show && findChild(show,"presentedCard").grayscale)
            testDriver.sendFixtureMessage("4901")
            tryCompare(strip,"visible",false)
            verify(!source().muted)
            testDriver.finishChainActivity()
            tryVerify(()=>strip.links.length===0)
            compare(findChild(item("bottomReserve"),"setOpacityControls"),null)
        }
        function checkGraveTargetHover() {
            mouseMove(item("bottomReserve"),12,120)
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
            const target=findChild(item("opponentGravePanel"),"card-"+targetId)
            const sourceMark=findChild(source,"cardRelationOutline")
            const targetMark=findChild(target,"cardRelationOutline")
            const otherSource=findChild(item("duelField"),"card-"+client.scene.ownMonsters[1].instance)
            const otherTarget=findChild(item("duelField"),"card-"+client.scene.opponentMonsters[2].instance)
            const otherA=findChild(otherSource,"cardRelationOutline"),otherB=findChild(otherTarget,"cardRelationOutline")
            const targetsOnly=()=>!sourceMark.visible && !otherA.visible && targetMark.visible && otherB.visible
                && targetMark.scale===1 && otherB.scale===1
            verify(targetsOnly(),"无人悬停时只有两个目标有静态框")
            const restingZ=target.z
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
            verify(target.z>client.scene.opponentGrave.length,"侧栏对象整张置顶")
            verify(!findChild(item("opponentGravePanel"),"card-"+client.scene.opponentGrave[1].instance).related,
                   "同名的其他卡没有被取对象")
            mouseMove(otherTarget,otherTarget.width/2,otherTarget.height/2)
            tryVerify(()=>otherA.visible && otherA.scale<0.95)
            compare(otherA.scale,otherB.scale)
            verify(!sourceMark.visible && targetMark.visible && targetMark.scale===1)
            mouseMove(item("bottomReserve"),12,120)
            tryVerify(targetsOnly)
            compare(ui.relationPulse,0)
            compare(target.z,restingZ)
            mouseMove(source,source.width/2,source.height/2)
            tryCompare(client,"hoveredInstance",sourceId)
            verify(targetsOnly(),"只悬停发动卡时不显示来源框，也不带动目标")
            compare(ui.relationFocus,0)
            mouseMove(target,target.width/3,target.height/3)
            tryVerify(()=>sourceMark.visible && sourceMark.scale<0.95)
            testDriver.finishChainActivity()
            tryVerify(()=>!client.scene.ownSpells[1].chainRelated.length)
            verify(!findChild(item("duelField"),"card-"+sourceId).related)
            verify(!findChild(item("opponentGravePanel"),"card-"+targetId).related)
            verify(client.scene.ownMonsters[1].targetRelated.length===1)
            testDriver.sendFixtureMessage("610004010001040200")
            tryVerify(()=>!client.scene.ownMonsters[1].targetRelated.length)
        }
        function test_zLiveLayoutAndGraveRefresh() {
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
                compare(gameTurn.text,"G1 · T1")
                compare(client.scene.opponentGrave.length, 6)
                if(captureDirectory && (data.tag === "minimum" || data.tag === "standard")) {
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
                verify(!change.visible)
            }
            testDriver.showExtraCardsFixture()
            tryVerify(()=>client.scene.ownExtra.every(c=>c.code===89631139))
            const ownExtra=item("duelInteraction").extraDeck,opponentExtra=item("opponentExtraPanel")
            mouseClick(item("pile-0-64"));tryCompare(ownExtra,"opened",true)
            verifyFieldCenter(ownExtra.background)
            compare(ownExtra.cards.length,15)
            tryCompare(opponentExtra,"cards",[client.scene.opponentExtra[0]])
            verify(client.scene.opponentExtra[1].known && client.scene.opponentExtra[1].faceDown)
            verify(!client.scene.opponentExtra[2].known && !client.scene.opponentExtra[2].faceDown)
            const extraCard=findChild(ownExtra.contentItem,"extraDeckCard-0")
            verify(extraCard!==null && !extraCard.concealed,"自己的里侧额外仍显示已知卡图")
            const ownHand=item("ownHandRow")
            const handCard=findChild(ownHand,"card-"+ownHand.cards[0].instance)
            compare(extraCard.height,handCard.height)
            compare(extraCard.width,handCard.width)
            verify(!extraCard.enabled && extraCard.opacity===1 && extraCard.faceOpacity===1)
            mouseMove(extraCard,extraCard.width/2,extraCard.height/2)
            tryVerify(()=>client.detail.code===89631139)
            mouseClick(ownExtra.header,20,20,Qt.RightButton);tryCompare(ownExtra,"visible",false)
            testDriver.sendFixtureMessage("0f0000010101a3a9570500400000")
            tryVerify(()=>client.session.request.message===15)
            wait(100)
            tryCompare(item("duelInteraction").gallery,"opened",true)
            verifyFieldCenter(item("duelInteraction").gallery.background)
            mouseClick(findChild(item("duelInteraction").gallery.contentItem,"galleryCard-0"))
            tryVerify(()=>client.session.request.serial===undefined)
            testDriver.showIdleCommand()
            tryVerify(() => client.session.request.message===11)
            waitForRendering(ui.contentItem)
            const liveRequest=JSON.stringify(client.session.request)
            const room=item("connectionDialog")
            room.open();tryCompare(room,"opened",true)
            verify(!findChild(room.contentItem,"roomDeckControls").visible)
            verify(!findChild(room.contentItem,"roomLobbyControls").visible)
            const mode=client.session.chainMode
            client.session.chainMode=mode===3?2:3
            wait(120);verify(room.opened,"房间窗口不能因普通状态刷新自动关闭")
            client.session.chainMode=mode
            mouseClick(findChild(room.contentItem,"leaveRoomButton"))
            const leave=findChild(room,"leaveRoomConfirm");tryCompare(leave,"opened",true)
            verifyFieldCenter(leave.background)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/leave-room.png")
            mouseClick(leave.contentItem,10,10,Qt.RightButton)
            tryCompare(leave,"visible",false);verify(client.session.active)
            compare(JSON.stringify(client.session.request),liveRequest)
            room.close();tryCompare(room,"visible",false)
            mouseClick(item("duelLogButton"))
            tryCompare(item("duelLogDialog"),"opened",true)
            verify(findChild(item("duelLogDialog").contentItem,"duelLogList").count>0)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/duel-history.png")
            mouseClick(findChild(item("duelLogDialog").contentItem,"duelLogCloseButton"))
            tryCompare(item("duelLogDialog"),"visible",false)
            compare(JSON.stringify(client.session.request),liveRequest)
            const shuffle=item("utilityAction-2"), status=item("duelInformationPanel")
            const shufflePoint=shuffle.mapToItem(status,0,0)
            verify(shufflePoint.x>=0 && shufflePoint.y>=0 && shufflePoint.y+shuffle.height<=status.height,"整理手牌必须位于按需操作区内")
            compare(item("chatMessages").count,1)
            const chatInput=item("chatInput"), sendTip=item("sendTipButton")
            chatInput.text="你好，测试发送"
            mouseClick(item("sendChatButton"))
            tryCompare(testDriver,"sentChats",["你好，测试发送"])
            compare(chatInput.text,"")
            chatInput.text="保留草稿"
            mouseClick(sendTip)
            tryCompare(testDriver,"sentChats",["你好，测试发送","/tip"])
            compare(chatInput.text,"保留草稿")
            ui.requestActivate()
            tryCompare(ui,"active",true)
            chatInput.forceActiveFocus()
            tryCompare(chatInput,"activeFocus",true)
            testDriver.pressReturn(chatInput)
            tryCompare(testDriver,"sentChats",["你好，测试发送","/tip","保留草稿"])
            compare(chatInput.text,"")
            item("duelStage").forceActiveFocus()
            for(const name of ["pile-0-1","pile-0-64"]) {
                mouseClick(item(name))
                verify(!ui.activeFocusItem || ui.activeFocusItem.cursorVisible!==true,"点击卡组和额外不应出现输入光标")
            }
            testDriver.showSumSelection()
            tryVerify(() => client.session.request.message===23)
            tryCompare(ownExtra,"visible",false)
            waitForRendering(ui.contentItem)
            const control=item("duelInteraction")
            tryVerify(() => control.selected.length===0)
            verify(control.handlesRequest)
            verify(!control.canConfirm)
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
            mouseMove(item("bottomReserve"),12,120)
            testDriver.showChainActivity()
            tryVerify(()=>client.session.request.message===16)
            const sourceId=client.scene.opponentMonsters[2].instance
            const source=item("card-"+sourceId)
            tryCompare(source,"effectActive",true)
            const panel=item("cardInformationPanel")
            const mark=findChild(panel,"effectHighlight")
            tryVerify(()=>panel.highlight && panel.highlight.text.startsWith("②："))
            tryVerify(()=>mark.visible && mark.height>0)
            const effectBody=item("cardEffectText")
            verify(effectBody.text.includes("①：") && effectBody.text.includes("②："))
            tryVerify(()=>mark.mapToItem(panel,0,mark.height).y<=panel.height)
            const lastLine=effectBody.positionToRectangle(panel.highlight.start)
            tryVerify(()=>Math.abs(mark.mapToItem(panel,0,0).y
                -effectBody.mapToItem(panel,0,lastLine.y).y)<1)
            if(captureDirectory) {
                waitForRendering(panel)
                grabImage(ui.contentItem).save(captureDirectory+"/effect-text.png")
            }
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
            testDriver.finishChainActivity()
            // 状态刷新会重建卡片委托，检查当前实例对应的新控件。
            tryCompare(mark,"visible",false)
            tryVerify(()=>{const card=findChild(ui.contentItem,"card-"+sourceId);return card && card.effectActive===false})
            const question=item("chainQuestion")
            tryCompare(question,"opened",true)
            verifyFieldCenter(question.background)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/field-chain.png")
            mouseClick(findChild(question.contentItem,"chainNo"))
            tryVerify(()=>{const card=findChild(ui.contentItem,"card-"+availableId);return card && !card.activatable})
            testDriver.sendFixtureMessage("0d0000000000")
            tryVerify(()=>client.session.request.message===13)
            tryCompare(item("responseDialog"),"opened",true)
            verifyFieldCenter(item("responseDialog").background)
            mouseClick(item("duelStage"),40,220,Qt.RightButton)
            tryVerify(()=>client.session.request.serial===undefined)
            testDriver.sendFixtureMessage("8e00020100000002010040")
            tryVerify(()=>client.session.request.mode==="declareCard")
            const declaration=item("responseDialog")
            tryCompare(declaration,"opened",true)
            const search=findChild(declaration.contentItem,"declarationInput")
            search.text="89631139"
            tryVerify(()=>findChild(declaration.contentItem,"declareCard-89631139")!==null)
            mouseClick(findChild(declaration.contentItem,"declareCard-89631139"))
            tryVerify(()=>client.session.request.serial===undefined)
            checkGraveTargetHover()
            checkChainStrip()
            checkOpponentHandMemory()
            client.session.leave()
        }
    }
}
