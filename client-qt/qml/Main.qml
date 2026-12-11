import "Theme.js" as Theme
import "CardGeometry.js" as Geometry
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

ApplicationWindow {
    id: window
    width: 1440
    height: 940
    minimumWidth: 1100
    minimumHeight: 760
    visible: true
    title: "Sidera YGO"
    color: Theme.canvas
    font.family: "Microsoft YaHei UI"
    font.pixelSize: 13
    palette.mid: Theme.borderSoft
    palette.dark: Theme.input
    palette.light: Theme.header
    palette.alternateBase: Theme.panel
    palette.placeholderText: Theme.muted
    palette.accent: Theme.own
    palette.window: Theme.panelRaised
    palette.windowText: Theme.text
    palette.base: Theme.input
    palette.text: Theme.text
    palette.button: Theme.button
    palette.buttonText: Theme.text
    palette.highlight: Theme.own
    palette.highlightedText: Theme.primaryInk
    readonly property var scene: client.scene
    readonly property var session: client.session
    property bool avatarLookupEnabled: true
    property bool exitApproved: false
    readonly property bool preparingPractice: client.homeMode && !session.practiceMode
    function editHomeDeck() {
        client.engine.stopPractice()
        deckEditorDialog.open()
    }
    readonly property bool unfinishedDuel: !session.practiceMode && !session.observer && !session.replayMode && (session.siding || (session.inDuel && !session.info.finished))
    onClosing: event => {
        if(!exitApproved && (client.deckEditor.hasUnsavedDraft || session.unsavedReplayCount>0 || unfinishedDuel)) {
            event.accepted=false
            exitDialog.open()
        }
    }
    readonly property real informationHeight: 184 + Math.min(24, Math.max(0, (height - 760) * 0.04))
    // 侧栏共用卡图尺寸，至少容纳五张；高度为八行卡片和操作区预留空间。
    readonly property real sideCardHeight: Math.max(36, Math.min(
        (Math.max(210, width * 276 / 1440) - 29) / 5 * 254 / 177,
        (duelBody.height - 458) / 8))
    readonly property real sidePanelWidth: Math.max(Math.max(210, width * 276 / 1440),
        5 * (Math.ceil(sideCardHeight * 177 / 254) + 3) + 14)

    component SideZone: ZonePanel {
        Layout.fillWidth: true
        Layout.preferredHeight: implicitHeight; Layout.minimumHeight: implicitHeight; Layout.maximumHeight: implicitHeight
        cardHeight: window.sideCardHeight
        movingInstances: duelAnimations.movingInstances
        interaction: duelInteraction
        onCardActivated: (instance, anchor) => { client.activateCard(instance); duelInteraction.activateCard(instance, anchor) }
    }

    component ActionButton: UiButton {
        onPressed: client.playUiSound("button")
    }

    component OperationButton: ActionButton { leftPadding: 8; rightPadding: 8 }

    Item {
    anchors.fill: parent
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 10

        Rectangle {
            visible: client.error.length > 0
            Layout.fillWidth: true
            implicitHeight: errorLabel.implicitHeight + 24
            radius: 8; color: "#49332c"
            Label {
                id: errorLabel
                anchors.fill: parent; anchors.margins: 6
                text: client.error + "\n请通过左下角“资源目录”选择包含 cards.cdb 的 YGOPro 文件夹。"
                wrapMode: Text.Wrap; color: "#f5d4c1"
            }
        }

        RowLayout {
            id: duelBody
            Layout.fillWidth: true; Layout.fillHeight: true; spacing: 10
            ColumnLayout {
                Layout.preferredWidth: window.sidePanelWidth
                Layout.minimumWidth: window.sidePanelWidth; Layout.maximumWidth: window.sidePanelWidth
                Layout.fillHeight: true; spacing: 6
                SideZone {
                    objectName: "opponentGravePanel"; visible: !deckEditorDialog.visible || deckEditorDialog.editor.siding
                    title: "对方墓地"; visibleRows: 3
                    cards: window.scene.opponentGrave || []
                }
                SideZone {
                    objectName: "opponentBanishedPanel"; visible: !deckEditorDialog.visible || deckEditorDialog.editor.siding
                    title: "对方除外"; visibleRows: 2
                    cards: window.scene.opponentBanished || []
                }
                SideZone {
                    objectName: "ownExtraPanel"; visible: !deckEditorDialog.visible || deckEditorDialog.editor.siding
                    title: "我方额外"; visibleRows: 3
                    dimFaceDown: true
                    cards: window.scene.ownExtra || []
                }
                Rectangle {
                    visible: deckEditorDialog.visible && !deckEditorDialog.editor.siding
                    Layout.fillWidth:true;Layout.fillHeight:true;Layout.minimumHeight:300
                    color:Theme.panel;radius:8;border.color:Theme.border
                    Item {id:editorLibraryHost;anchors.fill:parent;anchors.margins:10}
                }
                Rectangle {
                    objectName: "operationPanel"
                    Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumHeight: 240
                    color: Theme.panelRaised; radius: 8; border.color: Theme.border
                    ColumnLayout {
                        objectName: "duelInformationPanel"
                        anchors.fill: parent; anchors.margins: 8
                        spacing: 3
                        ColumnLayout {
                            visible:window.session.replayMode;Layout.fillWidth:true;spacing:4
                            Label {text:"录像回放";color:Theme.own;font.bold:true}
                            RowLayout {
                                Layout.fillWidth:true;spacing:4
                                UiButton {objectName:"replayPlay";Layout.fillWidth:true;Layout.preferredWidth:1;Layout.minimumWidth:0;Layout.preferredHeight:32;font.pixelSize:12;text:window.session.replayPlaying?"暂停":"播放";onClicked:window.session.playReplay(!window.session.replayPlaying)}
                                UiButton {objectName:"replayPrevious";Layout.fillWidth:true;Layout.preferredWidth:1;Layout.minimumWidth:0;Layout.preferredHeight:32;font.pixelSize:12;text:"上一步";enabled:window.session.replayPosition>1;onClicked:window.session.seekReplay(window.session.replayPosition-1)}
                                UiButton {objectName:"replayNext";Layout.fillWidth:true;Layout.preferredWidth:1;Layout.minimumWidth:0;Layout.preferredHeight:32;font.pixelSize:12;text:"下一步";enabled:window.session.replayPosition<window.session.replayLength;onClicked:{window.session.playReplay(false);window.session.stepReplay()}}
                            }
                            Slider {Layout.fillWidth:true;Layout.preferredHeight:22;from:1;to:Math.max(1,window.session.replayLength);stepSize:1;value:window.session.replayPosition;onMoved:window.session.seekReplay(Math.round(value))}
                            RowLayout {
                                Layout.fillWidth:true;spacing:4
                                ComboBox {Layout.preferredWidth:66;Layout.preferredHeight:32;font.pixelSize:12;model:["0.5×","1×","2×","4×"];currentIndex:1;onActivated:window.session.replaySpeed=[0.5,1,2,4][currentIndex]}
                                UiButton {objectName:"replaySwap";Layout.fillWidth:true;Layout.preferredWidth:1;Layout.minimumWidth:0;Layout.preferredHeight:32;font.pixelSize:12;text:"切换视角";onClicked:window.session.swapReplayView()}
                                UiButton {objectName:"replayExit";Layout.fillWidth:true;Layout.preferredWidth:1;Layout.minimumWidth:0;Layout.preferredHeight:32;font.pixelSize:12;text:"退出录像";onClicked:window.session.leave()}
                            }
                        }
                        Label {visible:client.engine.busy || !!client.engine.error;Layout.fillWidth:true;wrapMode:Text.Wrap;text:client.engine.error || client.engine.status;color:client.engine.error?Theme.error:Theme.own}
                        UiButton {visible:client.engine.busy;text:"取消加载";onClicked:client.engine.cancel()}
                        Label { visible: !client.liveMode && !client.homeMode; text: client.liveMode ? window.session.status : client.selecting ? "选择手牌  ·  " + client.selectedCount + " / 2" : "选卡交互"; color: Theme.own; font.weight: Font.DemiBold }
                        Label {
                            Layout.fillWidth: true
                            visible: window.session.replayMode || !!window.session.error || !client.liveMode
                            text: window.session.replayMode ? (window.session.error || "第 "+window.session.replayPosition+" / "+window.session.replayLength+" 步") : client.liveMode ? window.session.error : client.feedback
                            maximumLineCount: 1; elide: Text.ElideRight
                            wrapMode: Text.Wrap
                            color: Theme.secondary
                            font.pixelSize: 12
                        }
                        Flow {
                            objectName: "mainTools"; Layout.fillWidth: true; spacing: 5
                            ActionButton { objectName: "connectButton"; text: "联机"; enabled: !client.mycard.busy; onClicked: {client.engine.stopPractice();connectionDialog.open()} }
                            ActionButton { objectName: "deckEditorButton"; visible:!window.preparingPractice; text: window.session.siding ? "换备" : "卡组编辑"; enabled: !client.mycard.busy && (!window.session.inDuel || window.session.practiceMode); onClicked: window.editHomeDeck() }
                            ActionButton { text: "保存录像"; enabled: window.session.replays.length>0; onClicked: replayDialog.open() }
                            ActionButton { text: "播放录像"; enabled: (!window.session.active || window.session.practiceMode) && !client.engine.busy && !client.mycard.busy; onClicked: {client.engine.stopPractice();replayOpenFile.open()} }
                            ActionButton { objectName: "searchButton"; text: "查找卡片"; enabled: client.cardCount>0; onClicked: searchDialog.open() }
                            ActionButton { text: "资源目录"; enabled: (!window.session.active || window.session.practiceMode) && !client.engine.busy && !client.mycard.busy; onClicked: {client.engine.stopPractice();folderDialog.open()} }
                        }
                        Item { Layout.fillHeight: true }
                        Flow {
                            Layout.fillWidth: true; spacing: 4
                            visible: duelInteraction.utilityOptions.length > 0
                            Repeater {
                                model: duelInteraction.utilityOptions
                                delegate: OperationButton {
                                    required property var modelData
                                    objectName: "utilityAction-" + modelData.index
                                    text: modelData.label
                                    onClicked: duelInteraction.send(modelData.index, window.session.request.serial)
                                }
                            }
                        }
                        Flow {
                            Layout.fillWidth: true; spacing: 4
                            objectName: "cardResponseActions"
                            visible: client.liveMode && (duelInteraction.cardRequest || duelInteraction.placeRequest)
                            OperationButton {
                                text: "确认"; enabled: duelInteraction.canConfirm; onClicked: duelInteraction.confirm()
                                SelectionOutline {anchors.fill: parent;visible: duelInteraction.canConfirm;accent: Theme.available}
                            }
                            OperationButton {
                                text: window.session.request.cancelLabel || "取消";visible: window.session.request.cancelable===true;onClicked: window.session.cancelRequest(window.session.request.serial)
                                SelectionOutline {anchors.fill: parent;visible: window.session.request.finishable===true;accent: Theme.available}
                            }
                            OperationButton { text: "卡图选卡"; visible: duelInteraction.cardRequest; onClicked: duelInteraction.showChoices() }
                        }
                        Flow {
                            Layout.fillWidth: true; spacing: 4
                            visible: client.liveMode && duelInteraction.chainChoosing
                            OperationButton { text: "返回询问"; visible: !!duelInteraction.declineOption; onClicked: duelInteraction.askChain() }
                            OperationButton { text: "卡图选卡"; visible: duelInteraction.chainOptions.some(o => !duelInteraction.onBoard(o)); onClicked: duelInteraction.showChoices() }
                        }
                        OperationButton { visible: client.liveMode && window.session.request.serial !== undefined && !duelInteraction.handlesRequest; text: "处理当前操作"; primary: true; onClicked: responseDialog.open() }
                        Flow {
                            Layout.fillWidth: true; spacing: 4
                            OperationButton {
                                objectName: "duelLogButton"; text: "对局记录"
                                onClicked: duelLogDialog.open()
                            }
                        }
                        Flow {
                            Layout.fillWidth: true; spacing: 4
                            visible: !client.liveMode && !client.homeMode
                            OperationButton {
                                objectName: "beginSelectionButton"
                                visible: !client.selecting
                                text: "体验选卡"; primary: true
                                enabled: client.cardCount > 0
                                onClicked: client.beginSelection()
                            }
                            OperationButton {
                                objectName: "confirmSelectionButton"
                                visible: client.selecting
                                text: "确认选择"; primary: true
                                enabled: client.canConfirm
                                onClicked: client.confirmSelection()
                            }
                            OperationButton {
                                visible: client.selecting
                                text: "取消"
                                onClicked: client.cancelSelection()
                            }
                        }
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true; Layout.fillHeight: true; spacing: 10
                Rectangle {
                    id: duelStage
                    objectName: "duelStage"
                    Layout.fillWidth: true
                    Layout.preferredWidth: 700
                    Layout.fillHeight: true
                    // 同一物理尺寸；立起的对手手牌按其落脚边缘的深度投影，不能用怪兽区深度。
                    readonly property real layoutDepthRatio:360*Math.sin(20*Math.PI/180)/duelField.cameraDistance
                    function layoutDepthScale(y){return 1/(1+2*layoutDepthRatio/(1-layoutDepthRatio)*(1-y/720))}
                    readonly property real ownHandSize:116*layoutDepthScale(710)
                    readonly property real opponentHandSize:116*layoutDepthScale(10)
                    readonly property real sceneHeight:720*Math.cos(20*Math.PI/180)/(1+layoutDepthRatio)+ownHandSize+opponentHandSize-45
                    // 拉开信息栏与场地、实体卡堆的距离。
                    readonly property real handTopSpace: 24 + Math.max(24, Math.min(48, height * 0.055))
                    readonly property real handControlSpace: Math.max(180, 220 * sceneScale)
                    readonly property real handControlScale: Math.max(0.85, Math.min(1.35, sceneScale))
                    // 固定原先 28°、深度系数 0.07 的缩放预算；改倾角或透视均不触发补偿放大。
                    readonly property real scaleHeight: Math.max(sceneHeight,
                        720 * Math.cos(28 * Math.PI / 180) / 1.07 + 116
                        + 116 / (1 + 2 * 0.07 / 0.93 * (1 - 10 / 720)) - 45)
                    readonly property real sceneScale: Math.min((width - 12) / 1000, (height - 12 - handTopSpace) / scaleHeight)
                    // 以低对比的石墨色托住卡图，避免风景图片干扰场面阅读。
                    color: Theme.stageMiddle
                    gradient: Gradient {
                        GradientStop { position: 0; color: Theme.stageTop }
                        GradientStop { position: 0.55; color: Theme.stageMiddle }
                        GradientStop { position: 1; color: Theme.stageBottom }
                    }
                    radius: 8
                    border.color: Theme.border
                    clip: true
                    DeckProjection {
                        id:homeProjection;objectName:"homeDeckProjection";z:5
                        beamOccluder:practiceStorage.lidSurface
                        sections:practiceDeckPicker.targetOpen?practiceDeckPicker.previewSections:client.deckEditor.sections
                        // 同一份投影在两个确定端点之间移动；开盖中的盖沿只遮光，不挤动卡表。
                        readonly property real progress:practiceDeckPicker.zoom
                        function blend(closed,opened){return closed+(opened-closed)*progress}
                        readonly property real closedSourceY:{
                            const b=practiceStorage,s=duelStage.sceneScale
                            const raised=Geometry.stackLift(b.bodyHeight-6,b.fieldX+b.width/2,b.fieldY-5,20,b.cameraDistance)
                            const py=b.fieldY-5+raised.y
                            const projected=720*Math.cos(20*Math.PI/180)/(1+duelStage.layoutDepthRatio)
                            return tabletopRig.y+duelField.y+projected*py/720*duelStage.layoutDepthScale(py)*s
                        }
                        readonly property real closedBottom:closedSourceY-Math.max(18,26*duelStage.sceneScale)
                        readonly property real closedAvailable:Math.max(100,(closedSourceY-Math.max(36,65*duelStage.sceneScale)-fieldStatus.height-34)*1.12)
                        readonly property real closedMaximum:Math.max(100,closedBottom-Math.max(20,duelStage.height*0.03))
                        property point lightSource:Qt.point(0,0)
                        beamLength:Math.max(0,lightSource.y-y-height)
                        sourceX:lightSource.x-x
                        availableHeight:blend(closedAvailable,practiceDeckPicker.projectionSpace)
                        maximumHeight:blend(closedMaximum,practiceDeckPicker.projectionSpace)
                        maximumWidth:blend(Math.min(470,duelStage.width*0.46),Math.min(620,duelStage.width*0.72))
                        // 先求两端尺寸再插值；逐帧对约束取最小值会换挡，导致顶部先上后下。
                        unit:blend(unitForSize(Math.min(470,duelStage.width*0.46),closedAvailable,closedMaximum),
                                   unitForSize(Math.min(620,duelStage.width*0.72),practiceDeckPicker.projectionSpace,practiceDeckPicker.projectionSpace))
                        anchors.horizontalCenter:parent.horizontalCenter
                        anchors.alignWhenCentered:false
                        y:blend(closedBottom,practiceDeckPicker.projectionBottom)-height
                        visible:window.preparingPractice && opacity>0
                        opacity:deckEditorDialog.visible?0:1
                        enabled:!client.engine.busy && !client.mycard.busy && !deckEditorDialog.visible && !loading
                            && (!practiceDeckPicker.visible || practiceDeckPicker.opened)
                        onEditRequested:{
                            const file=practiceDeckPicker.opened?practiceDeckPicker.loadedPreviewFile:""
                            const enter=()=>{
                                if(file && String(client.deckEditor.file)!==file && !client.deckEditor.open(file))return
                                deckEditorDialog.openFrom(homeProjection)
                                practiceDeckPicker.close()
                            }
                            if(file && String(client.deckEditor.file)!==file)deckEditorDialog.withSavedDraft(enter)
                            else enter()
                        }
                        Behavior on opacity {NumberAnimation {duration:180}}
                    }
                    ColumnLayout {
                        id:practiceActions;objectName:"practicePreparation";visible:window.preparingPractice && opacity>0;z:6
                        opacity:1-practiceDeckPicker.zoom;enabled:!practiceDeckPicker.visible
                        anchors.horizontalCenter:parent.horizontalCenter
                        anchors.bottom:parent.bottom;anchors.bottomMargin:20
                        width:Math.min(940,parent.width-32);spacing:8
                        RowLayout {
                            Layout.fillWidth:true;spacing:8;uniformCellSizes:true
                            HomeActionButton {objectName:"practiceRandomStart";text:"随机起手练习";Layout.fillWidth:true;available:!client.engine.busy && !client.mycard.busy && client.deckEditor.data.main.length>=5;onClicked:client.restartPractice()}
                            HomeActionButton {objectName:"practiceCustomStart";symbol:1;text:"自定义起手练习";accent:"#bdc9ef";Layout.fillWidth:true;available:!client.engine.busy && !client.mycard.busy && client.deckEditor.data.main.length>=5;onClicked:practiceOpening.open()}
                            HomeActionButton {objectName:"homeConnect";symbol:2;text:"自定义联机";accent:Theme.link;Layout.fillWidth:true;available:!client.mycard.busy;onClicked:connectionDialog.open()}
                            HomeActionButton {objectName:"homeMatch";symbol:3;text:"MyCard竞技匹配";accent:Theme.gold;Layout.fillWidth:true;available:!client.mycard.busy;onClicked:mycardDialog.openMatch()}
                        }
                    }
                    DuelStatusPanel {
                        id: fieldStatus; objectName: "fieldStatusPanel"
                        opacity:window.preparingPractice?1-practiceDeckPicker.zoom:1
                        visible:opacity>0
                        enabled:!window.preparingPractice || !practiceDeckPicker.visible
                        homeProfile:window.preparingPractice
                        practiceMode:window.session.practiceMode
                        accountLoggedIn:client.mycard.loggedIn
                        accountUsername:client.mycard.username
                        onAccountClicked:mycardDialog.openProfile()
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                        anchors.leftMargin: 10; anchors.rightMargin: 10; anchors.topMargin: 8; z: 5
                        info: window.session.info; live: client.liveMode
                        ownHandCount: (window.scene.ownHand || []).length
                        opponentHandCount: (window.scene.opponentHand || []).length
                        avatarLookupEnabled: window.avatarLookupEnabled
                        // 首页、登录后和对局共用同一高度；只切换内容，不改变信息卡尺寸。
                        targetPlayerHeight: opponentHand.heightFor(opponentHand.cards.length)
                    }
                    Item {
                        id:tabletopRig;objectName:"tabletopCameraRig"
                        readonly property point boxAnchor:{
                            const y=practiceStorage.y+practiceStorage.height/2
                            return Qt.point(width/2,duelField.y+duelField.projectedHeight*y/720*duelField.depthScale(y)*duelStage.sceneScale)
                        }
                        readonly property real targetScale:practiceDeckPicker.openTableScale/(duelStage.sceneScale*duelField.depthScale(465))
                        scale:1+(targetScale-1)*practiceDeckPicker.zoom
                        transform:Translate {
                            y:practiceDeckPicker.zoom*(duelStage.height*0.78-tabletopRig.y-tabletopRig.height/2-(tabletopRig.boxAnchor.y-tabletopRig.height/2)*tabletopRig.scale)
                        }
                        width: parent.width - 12; height: duelStage.sceneHeight * duelStage.sceneScale
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: duelStage.handTopSpace / 2
                        FieldRow {
                            id: opponentHand; objectName: "opponentHandRow"
                            visible: !window.preparingPractice
                            width: parent.width; height: duelStage.opponentHandSize * duelStage.sceneScale; z: 2
                            // 对齐逻辑平面 y=10 的场地外边缘，仅移动手牌，不改变场地布局。
                            y: (duelField.projectedHeight * 10 / 720 * duelField.depthScale(10) - 10) * duelStage.sceneScale
                            cards: window.scene.opponentHand || []
                            opponentHand: true
                            leftInset: fieldStatus.playerWidth + 18
                            rightInset: fieldStatus.playerWidth + 18
                            movingInstances: duelAnimations.movingInstances
                            interaction: duelInteraction
                            onCardActivated: (instance, anchor) => { client.activateCard(instance); duelInteraction.activateCard(instance, anchor) }
                        }
                        DuelField {
                            hintedZones: duelAnimations.hintedZones
                            id: duelField
                            tiltDegrees:20*(1-practiceDeckPicker.zoom)
                            objectName: "duelField"
                            width: parent.width; height: projectedHeight * duelStage.sceneScale
                            y: opponentHand.height - 10 * duelStage.sceneScale
                            scene: window.scene
                            homeMode: window.preparingPractice
                            interaction: duelInteraction
                            phase: window.preparingPractice ? 0 : window.session.info.phase || 0
                            turn: window.preparingPractice ? 0 : window.session.info.turn || 0
                            gameNumber: window.session.info.gameNumber || 1
                            live: client.liveMode && !window.preparingPractice
                            movingInstances: duelAnimations.movingInstances
                            pileShuffles:duelAnimations.pileShuffles
                            pileDepartures:duelAnimations.pileDepartures
                            counterLayer:deckEditorDialog.visible?null:pileCounterLayer
                            collectingPractice:duelAnimations.exitingPractice
                            collectionCounts:duelAnimations.collectionCounts
                            onCardActivated: (instance, anchor) => { client.activateCard(instance); duelInteraction.activateCard(instance, anchor) }
                        }
                        DeckStorageBox {
                            id:practiceStorage
                            objectName:"practiceChangeDeck"
                            parent:duelField.tableSurface
                            x:500-width/2;y:405;width:386;height:120;z:4
                            Behavior on y {NumberAnimation {duration:380;easing.type:Easing.InOutCubic}}
                            fieldX:x;fieldY:y
                            tiltDegrees:duelField.tiltDegrees
                            cameraDistance:duelField.cameraDistance
                            visible:window.preparingPractice
                            deckName:client.deckEditor.title
                            opened:practiceDeckPicker.targetOpen
                            selectionEnabled:practiceDeckPicker.visible;files:practiceDeckPicker.files
                            interactionReady:practiceDeckPicker.opened
                            onPreviewRequested:file=>practiceDeckPicker.preview(file)
                            onPreviewCancelled:file=>practiceDeckPicker.cancelPreview(file)
                            onDeckChosen:file=>practiceDeckPicker.deckChosen(file)
                            enabled:!client.engine.busy && !client.mycard.busy
                            onClicked:if(!practiceDeckPicker.visible)practiceDeckPicker.open()
                        }
                        FieldRow {
                            id: ownHand
                            objectName: "ownHandRow"
                            width: parent.width; height: duelStage.ownHandSize * duelStage.sceneScale; z: 2
                            y: duelField.y + duelField.height - 35 * duelStage.sceneScale
                            cards: window.scene.ownHand || []
                            // 多手牌只增加相互重叠，始终给两侧提示和操作留出空间。
                            leftInset: duelStage.handControlSpace
                            rightInset: duelStage.handControlSpace
                            selectedInstances: client.selectedInstances
                            selectionActive: client.selecting
                            interaction: duelInteraction
                            movingInstances: duelAnimations.movingInstances
                            onCardActivated: (instance, anchor) => { client.activateCard(instance); duelInteraction.activateCard(instance, anchor) }
                        }
                        FieldPrompt {
                            objectName: "fieldActivityPrompt"
                            parent: duelStage
                            anchors.left: parent.left; anchors.leftMargin: 10
                            anchors.bottom: parent.bottom; anchors.bottomMargin: 8
                            horizontalAlignment: Text.AlignLeft
                            maximumWidth: duelStage.handControlSpace - 16
                            uiScale: duelStage.handControlScale
                            z: 5
                            waiting: window.session.inDuel && !window.session.replayMode && !window.session.info.finished
                                && window.session.info.waiting && !duelInteraction.commandRequest && !window.session.request.title
                            message: window.session.inDuel && !window.session.replayMode && !window.session.info.finished
                                ? (duelInteraction.commandRequest ? "" : window.session.request.title || "")
                                : (!client.liveMode && client.selecting ? "请选择手牌" : "")
                            attention: !client.liveMode || window.session.request.serial !== undefined
                            suppressed: duelAnimations.presentationBusy || duelInteraction.promptOpen || responseDialog.visible
                                || connectionDialog.visible || surrenderDialog.visible || duelLogDialog.visible || searchDialog.visible || exitDialog.visible
                        }
                        TimingControls {
                            id: handTimingControls
                            objectName: "handTimingControls"
                            parent: duelStage
                            squareButtons: true; compact: true
                            showSurrender: !window.session.practiceMode
                            surrenderEnabled: window.session.inDuel && !window.session.observer && !window.session.info.finished
                            onSurrenderRequested: surrenderDialog.open()
                            width: buttonCount * buttonHeight + (buttonCount-1) * spacing
                            anchors.right: parent.right; anchors.rightMargin: 10
                            anchors.bottom: parent.bottom; anchors.bottomMargin: 8
                            spacing: 6 * duelStage.handControlScale
                            buttonHeight: 34 * duelStage.handControlScale
                            textSize: 16 * duelStage.handControlScale
                            z: 5
                            visible: !window.preparingPractice && !window.session.replayMode && (!client.liveMode || !window.session.observer) && (client.liveMode || client.cardCount > 0)
                            enabled: !client.liveMode || window.session.inDuel
                        }
                    }
                    Row {
                        objectName:"practiceControls";z:6
                        parent:duelStage
                        anchors.right:parent.right;anchors.rightMargin:10
                        anchors.bottom:parent.bottom;anchors.bottomMargin:16+handTimingControls.height
                        height:handTimingControls.buttonHeight
                        spacing:handTimingControls.spacing
                        visible:window.session.practiceMode
                        Repeater {
                            model:[{name:"homeUndo",label:"撤销上一步",icon:"undo"},
                                {name:"practiceSaveReplay",label:"保存录像",icon:"replay-save"},
                                {name:"homeRestart",label:"退出练习",icon:"exit-practice"}]
                            delegate:UiButton {
                                id:practiceButton
                                required property var modelData
                                objectName:modelData.name;text:modelData.label
                                readonly property color accent:modelData.icon==="undo"?Theme.link:modelData.icon==="replay-save"?Theme.own:Theme.opponent
                                readonly property bool available:modelData.icon==="undo"?client.engine.hasPracticeUndo:modelData.icon==="replay-save"?client.engine.hasPracticeReplay:true
                                width:handTimingControls.buttonHeight;height:width
                                Accessible.name:modelData.label
                                enabled:!duelAnimations.exitingPractice && (modelData.icon==="undo" ? client.engine.canUndo && !client.mycard.busy && !duelAnimations.presentationBusy
                                    : modelData.icon==="replay-save" ? client.engine.canSavePractice && !duelAnimations.presentationBusy
                                    : !client.engine.busy && !client.mycard.busy && !duelAnimations.presentationBusy)
                                background:Rectangle {
                                    radius:6
                                    color:practiceButton.available?Qt.tint(Theme.button,Qt.rgba(practiceButton.accent.r,practiceButton.accent.g,practiceButton.accent.b,practiceButton.down?0.3:practiceButton.hovered?0.24:0.12)):Theme.buttonDisabled
                                    border.color:practiceButton.activeFocus?practiceButton.accent:Qt.tint(Theme.borderSoft,Qt.rgba(practiceButton.accent.r,practiceButton.accent.g,practiceButton.accent.b,0.4))
                                }
                                contentItem:Item {
                                    ControlIcon {
                                        anchors.centerIn:parent;width:practiceButton.width*0.62;height:width
                                        kind:practiceButton.modelData.icon;ink:practiceButton.accent
                                        opacity:practiceButton.available?1:0.45
                                    }
                                }
                                ToolTip.visible:hovered;ToolTip.text:modelData.label
                                onClicked:{
                                    if(modelData.icon==="undo")client.engine.undoPractice()
                                    else if(modelData.icon==="replay-save")practiceReplaySaveFile.open()
                                    else duelAnimations.collectPractice(window.scene,client.deckEditor.data)
                                }
                            }
                        }
                    }
                }
                Rectangle {
                    objectName: "cardInformationPanel"
                    Layout.fillWidth: true
                    Layout.preferredHeight: window.informationHeight
                    Layout.minimumHeight: window.informationHeight; Layout.maximumHeight: window.informationHeight
                    color: Theme.panelRaised; radius: 8; border.color: Theme.border
                    RowLayout {
                        anchors.fill: parent; anchors.margins: 8; spacing: 12
                        CardTile {
                            Layout.preferredHeight: Math.min(156, window.height * 0.19)
                            Layout.preferredWidth: Layout.preferredHeight * 177 / 254
                            cardData: client.detail
                            enabled: false
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; Layout.fillHeight: true
                            spacing: 7
                            Label {
                                objectName: "detailName"
                                Layout.fillWidth: true
                                text: client.detail.name || "卡片详情"
                                color: Theme.text; font.pixelSize: 20; font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Label {
                                Layout.fillWidth: true
                                text: [client.detail.typeLabel, client.detail.attribute, client.detail.race, client.detail.stats].filter(x => !!x).join("  ·  ")
                                color: Theme.muted; font.pixelSize: 12; elide: Text.ElideRight
                            }
                            ScrollView {
                                Layout.fillWidth: true; Layout.fillHeight: true
                                clip: true
                                contentWidth: availableWidth
                                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                                TextArea {
                                    objectName: "cardEffectText"
                                    readOnly: true
                                    activeFocusOnPress: false
                                    cursorVisible: false
                                    cursorDelegate: Item {}
                                    selectByMouse: true
                                    text: client.detail.text || ""
                                    textFormat: TextEdit.PlainText
                                    wrapMode: TextEdit.Wrap
                                    color: Theme.secondary
                                    font.pixelSize: 14
                                    padding: 0
                                    background: null
                                }
                            }
                        }
                    }
                }
            }
            ColumnLayout {
                Layout.preferredWidth: window.sidePanelWidth
                Layout.minimumWidth: window.sidePanelWidth; Layout.maximumWidth: window.sidePanelWidth
                Layout.fillHeight: true; spacing: 6
                SideZone {
                    objectName: "opponentExtraPanel"; visible: !deckEditorDialog.visible || deckEditorDialog.editor.siding
                    title: "对方额外（表侧）"; visibleRows: 1
                    cards: (window.scene.opponentExtra || []).filter(c => c.faceDown === false && c.known === true && c.code > 0)
                }
                SideZone {
                    objectName: "ownBanishedPanel"; visible: !deckEditorDialog.visible || deckEditorDialog.editor.siding
                    title: "我方除外"; visibleRows: 2
                    cards: window.scene.ownBanished || []
                }
                SideZone {
                    objectName: "ownGravePanel"; visible: !deckEditorDialog.visible || deckEditorDialog.editor.siding
                    title: "我方墓地"; visibleRows: 3
                    cards: window.scene.ownGrave || []
                }
                Rectangle {
                    id: editorSearchHost; objectName: "editorSearchHost"
                    visible: deckEditorDialog.visible && !deckEditorDialog.editor.siding
                    Layout.fillWidth:true;Layout.fillHeight:true
                    color:Theme.panel;radius:8
                }
                ChatPanel {
                    objectName: "chatPanel"; visible: !deckEditorDialog.visible || deckEditorDialog.editor.siding
                    Layout.fillWidth: true; Layout.minimumHeight: 130
                    Layout.fillHeight: true
                    session: window.session
                }
            }
        }

    }

    DuelAnimations {
        id: duelAnimations; objectName: "duelAnimations"
        anchors.fill: parent; z: 50
        presentationCenter: duelField.presentationCenterFor(duelAnimations)
        onPracticeCollected:client.engine.stopPractice()
        onTransitionBusyChanged:window.session.setAnimationBusy(transitionBusy)
        locate: location => location.location === 2
            ? (location.player === 0 ? ownHand : opponentHand).pointFor(location.sequence, duelAnimations, location.count)
            : duelField.pointFor(location, duelAnimations)
        Item {
            id:pileCounterLayer;objectName:"pileCounterLayer";z:20;clip:true
            readonly property point stageOrigin:{
                const layout=[window.width,window.height,duelStage.x,duelStage.y,duelStage.width,duelStage.height]
                return duelStage.mapToItem(duelAnimations,0,0)
            }
            x:stageOrigin.x;y:stageOrigin.y;width:duelStage.width;height:duelStage.height
        }
        Connections {
            target: window.session
            function onAnimationRequested(event) { duelAnimations.play(event) }
            function onChanged() { if(!window.session.active) duelAnimations.clear() }
            function onReplayReset() {duelAnimations.clear()}
        }
    }
    MyCardDialog {id:mycardDialog;anchors.centerIn:parent;avatarLookupEnabled:window.avatarLookupEnabled}
    ConnectionDialog { id: connectionDialog; anchors.centerIn: parent; onEditDeckRequested: {connectionDialog.close();deckEditorDialog.open()} }
    AnimatedDialog {
        id: duelLogDialog; objectName: "duelLogDialog"
        anchors.centerIn: parent; title: "对局记录"
        width: Math.min(620, window.width - 64); height: Math.min(480, window.height - 80)
        modal: true; rightClickEnabled: true; onRightClicked: close()
        ColumnLayout {
            anchors.fill: parent; spacing: 12
            ListView {
                id: duelLogList; objectName: "duelLogList"
                Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 1
                model: window.session.messages
                ScrollBar.vertical: ScrollBar {}
                delegate: Rectangle {
                    required property string modelData
                    required property int index
                    width: ListView.view.width; height: recordText.implicitHeight + 20
                    color: index % 2 ? Theme.panel : Theme.input; radius: 5
                    Text {
                        id: recordText; x: 12; y: 10; width: parent.width - 24
                        text: modelData; textFormat: Text.PlainText; wrapMode: Text.Wrap
                        color: modelData.indexOf("G")===0 ? Theme.own : Theme.text
                        font.pixelSize: 13
                    }
                }
                Label { anchors.centerIn: parent; visible: duelLogList.count===0; text: "暂无记录"; color: Theme.muted }
            }
            RowLayout {
                Layout.fillWidth: true
                UiButton { text: "最新"; enabled: duelLogList.count>0; onClicked: duelLogList.positionViewAtEnd() }
                Item { Layout.fillWidth: true }
                UiButton { objectName: "duelLogCloseButton"; text: "关闭"; onClicked: duelLogDialog.close() }
            }
        }
        onOpened: duelLogList.positionViewAtEnd()
    }
    FileDialog {id:replayOpenFile;title:"播放录像";nameFilters:["YGOPro 录像 (*.yrp)"];onAccepted:client.engine.openReplay(selectedFile)}
    FileDialog {
        id:practiceReplaySaveFile;title:"保存练习录像";currentFolder:client.replayDirectory;fileMode:FileDialog.SaveFile
        defaultSuffix:"yrp";nameFilters:["YGOPro 录像 (*.yrp)"]
        onAccepted:client.engine.savePracticeReplay(selectedFile)
    }
    DeckEditorDialog {id:deckEditorDialog;parent:duelStage;searchHost:editorSearchHost;libraryHost:editorLibraryHost}
    PracticeOpeningDialog {id:practiceOpening;anchors.centerIn:parent}
    DeckBoxPicker {
        id:practiceDeckPicker;parent:duelStage;sourceBox:practiceStorage;projectionItem:homeProjection
        currentSections:client.deckEditor.sections
        onDeckChosen:file=>{practiceDeckPicker.close();deckEditorDialog.withSavedDraft(()=>client.deckEditor.open(file))}
    }

    AnimatedDialog {
        id: exitDialog; objectName: "exitDialog"; anchors.centerIn: parent; z: 3000
        title: "退出游戏？"; width: 430; modal: true; closePolicy: Popup.NoAutoClose
        rightClickEnabled: true; onRightClicked: close()
        ColumnLayout {
            width: parent.width; spacing: 12
            Label { text: "对局仍在进行，退出会断开连接。"; visible: window.unfinishedDuel; color: Theme.error; Layout.fillWidth: true; wrapMode: Text.Wrap }
            Label { text: "卡组有未保存的修改。"; visible: client.deckEditor.hasUnsavedDraft; color: Theme.text }
            Label { text: window.session.unsavedReplayCount+" 份录像尚未保存。"; visible: window.session.unsavedReplayCount>0; color: Theme.text }
            Label { text: "现在可以安全退出。"; visible: !window.unfinishedDuel && !client.deckEditor.hasUnsavedDraft && !window.session.unsavedReplayCount; color: Theme.text }
            Label { text: client.deckEditor.error; visible: !!text; color: Theme.error; Layout.fillWidth: true; wrapMode: Text.Wrap }
            Flow {
                Layout.fillWidth: true; spacing: 6
                UiButton {
                    text: "保存卡组"; visible: client.deckEditor.hasUnsavedDraft
                    onClicked: {
                        if(String(client.deckEditor.draftFile).length)client.deckEditor.saveDraft(client.deckEditor.draftFile)
                        else exitDeckSaveFile.open()
                    }
                }
                UiButton { text: "保存录像"; visible: window.session.unsavedReplayCount>0; onClicked: {exitDialog.close();replayDialog.open()} }
            }
            RowLayout {
                Layout.fillWidth: true
                UiButton { objectName: "exitCancelButton"; text: "返回"; primary: true; onClicked: exitDialog.close() }
                Item { Layout.fillWidth: true }
                UiButton { text: "退出"; onClicked: {window.exitApproved=true;window.close()} }
            }
        }
    }
    FileDialog {
        id: exitDeckSaveFile; title: "保存卡组"; currentFolder:client.deckDirectory; fileMode: FileDialog.SaveFile; defaultSuffix: "ydk"; nameFilters: ["YGOPro 卡组 (*.ydk)"]
        onAccepted: client.deckEditor.saveDraft(selectedFile)
    }
    AnimatedDialog {
        id:replayDialog;anchors.centerIn:parent;title:"保存录像";width:570;height:400;modal:true
        property var selectedReplayId:0
        ColumnLayout {
            anchors.fill:parent
            Label {text:"收到的各局录像会保留在此列表，关闭程序前可分别保存。";Layout.fillWidth:true;wrapMode:Text.Wrap}
            ListView {
                Layout.fillWidth:true;Layout.fillHeight:true;clip:true;model:window.session.replays
                delegate:ItemDelegate {
                    required property var modelData
                    width:ListView.view.width;text:(modelData.saved?"已保存 · ":"未保存 · ")+modelData.title
                    onClicked:{replayDialog.selectedReplayId=modelData.id;replaySaveFile.open()}
                }
            }
            Label {text:window.session.error;visible:!!text;Layout.fillWidth:true;wrapMode:Text.Wrap;color:Theme.error}
            UiButton {text:"关闭";onClicked:replayDialog.close()}
        }
    }
    FileDialog {
        id:replaySaveFile;title:"保存本局录像";currentFolder:client.replayDirectory;fileMode:FileDialog.SaveFile;defaultSuffix:"yrp";nameFilters:["YGOPro 录像 (*.yrp)"]
        onAccepted:window.session.saveReplayById(replayDialog.selectedReplayId,selectedFile)
    }
    AnimatedDialog {
        id: surrenderDialog; objectName: "surrenderDialog"; anchors.centerIn: parent; width: 320; title: "确认投降？"
        modal: true; closePolicy: Popup.NoAutoClose; rightClickEnabled: true; onRightClicked: close()
        ColumnLayout {
            width: parent.width
            Label { text: "投降将结束本局对战。"; color: Theme.text }
            RowLayout {
                UiButton { objectName: "cancelSurrenderButton"; text: "继续对战"; onClicked: surrenderDialog.close() }
                UiButton { text: "投降"; onClicked: { window.session.surrender(); surrenderDialog.close() } }
            }
        }
    }
    DuelInteraction { id: duelInteraction; objectName: "duelInteraction"; anchors.fill: parent; z: 100 }
    MouseArea {anchors.fill:parent;z:2000;visible:duelAnimations.exitingPractice;acceptedButtons:Qt.AllButtons;onWheel:wheel=>wheel.accepted=true}
    MouseArea {
        anchors.fill:parent;z:101;enabled:!deckEditorDialog.visible;acceptedButtons:Qt.RightButton
        onClicked: {if(practiceDeckPicker.visible)practiceDeckPicker.close();else duelInteraction.cancelOrFinish()}
    }
    ResponseDialog {
        autoOpen: !duelInteraction.handlesRequest
        id: responseDialog; anchors.centerIn: parent
    }
    FolderDialog {
        id: folderDialog
        title: "选择 YGOPro 资源目录"
        onAccepted: client.loadData(selectedFolder)
    }
    AnimatedDialog {
        id: searchDialog
        objectName: "cardSearchDialog"
        closePolicy: Popup.CloseOnPressOutside
        title: "查找卡片"
        anchors.centerIn: parent
        width: Math.min(720, window.width - 80)
        height: Math.min(600, window.height - 80)
        modal: true
        footer: DialogButtonBox {
            ActionButton { text: "关闭"; DialogButtonBox.buttonRole: DialogButtonBox.RejectRole }
            onRejected: searchDialog.close()
        }
        property var matches: []
        onOpened: { matches = client.search(searchInput.text); searchInput.forceActiveFocus() }
        ColumnLayout {
            anchors.fill: parent
            spacing: 6
            TextField {
                id: searchInput
                objectName: "cardSearchInput"
                Layout.fillWidth: true
                placeholderText: "输入卡名或完整卡号"
                onTextChanged: searchDialog.matches = client.search(text)
            }
            ListView {
                Layout.fillWidth: true; Layout.fillHeight: true
                clip: true
                model: searchDialog.matches
                ScrollBar.vertical: ScrollBar {}
                delegate: ItemDelegate {
                    required property var modelData
                    objectName: "search-result-" + modelData.code
                    width: ListView.view.width
                    height: 48
                    text: modelData.name + "  ·  " + modelData.code
                    onClicked: { client.inspectCode(modelData.code); searchDialog.close() }
                }
            }
        }
    }
    AnimatedDialog {
        id: duelResult
        objectName: "duelResultDialog"
        closePolicy: Popup.CloseOnPressOutside
        anchors.centerIn: parent
        title: window.session.info.winner === 2 ? "平局" : window.session.observer
            ? ((window.session.info.winner === 0 ? window.session.info.ownName : window.session.info.opponentName) || "获胜方") + " 获胜"
            : window.session.info.winner === 0 ? "我方胜利" : "对方胜利"
        width: 360
        Label { text: window.session.info.match ? "本局决斗已结束。比分 "+window.session.info.ownWins+" : "+window.session.info.opponentWins : "本局决斗已结束。" }
        footer: DialogButtonBox {
            ActionButton { text: "确定"; DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole }
            onAccepted: duelResult.close()
        }
        Connections {
            target: window.session
            function onChanged() {
                if(window.session.info.finished && !window.session.replayMode && !duelResult.shown) { duelResult.shown = true; duelResult.open() }
                else if(!window.session.info.finished) { duelResult.shown = false; duelResult.close() }
            }
        }
        property bool shown: false
    }
    }
}
