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
    readonly property var windowDisplay: client.createWindowDisplay(window)
    // Qt 很快回收离开视口的图片。保留一副完整牌表的近期高清解码结果，
    // 让重建的卡位、飞牌和详情共享它们。填充方式也参与 Qt 的缓存匹配。
    readonly property Item cardImageCache: Item {
        parent: window.contentItem
        visible: false
        readonly property var entries: new Map()
        readonly property string root: client.dataRoot
        readonly property string pictures: client.cardDisplay.pictures
        // 只估算持有的解码像素，按实际屏幕缩放限制为 144 MiB 或 90 张。
        readonly property real ratio: Screen.devicePixelRatio
        readonly property int capacity: Math.min(90, Math.floor(144 * 1024 * 1024
            / (Math.ceil(354 * ratio) * Math.ceil(508 * ratio) * 4)))
        readonly property Component holder: Component {
            Image {
                property int code
                property string path
                visible: false; asynchronous: true; mipmap: true
                fillMode: Image.PreserveAspectFit
                sourceSize: Qt.size(354,508)
            }
        }
        readonly property int revision: client.cardDisplay.pictureRevision
        onRevisionChanged: {
            for (const [key,item] of entries) {
                if (item.code && client.cardDisplay.picture(item.code) === item.path) continue
                entries.delete(key)
                item.source = ""
                item.destroy()
            }
        }
        function keep(source, code=0, path="") {
            if (!capacity) return
            const key = source.toString()
            let item = entries.get(key)
            if (item) entries.delete(key)
            else if (entries.size >= capacity) {
                const oldest = entries.keys().next().value
                item = entries.get(oldest)
                entries.delete(oldest)
                item.source = source
            } else item = holder.createObject(this,{source})
            item.code = code
            item.path = path
            entries.set(key,item)
        }
        function clear() {
            for (const item of entries.values()) {
                item.source = ""
                item.destroy()
            }
            entries.clear()
        }
        onRootChanged: clear()
        onPicturesChanged: clear()
        onRatioChanged: clear()
    }
    // Qt 的 CloseOnPressOutside 也会响应右键。只有左键按下时才允许点外部收起。
    readonly property int popupPolicy: Popup.CloseOnEscape | (windowDisplay.dismissOnPress ? Popup.CloseOnPressOutside : 0)
    minimumWidth: windowDisplay.minimum.width
    minimumHeight: windowDisplay.minimum.height
    visible: true
    title: "Sidera YGO"
    property alias startupAnimation: intro.active
    Loader {
        id: intro
        anchors.fill: parent
        z: 1
        active: false
        sourceComponent: StartupLogo {
            destination: homeHeader.logo
            onFinished: intro.active = false
        }
    }
    color: Theme.canvas
    readonly property alias appearance: sky
    property int runningBuild: 0
    property bool tabHeld: false
    onActiveChanged: if (!active) tabHeld = false
    readonly property alias dialogBackdrop: workspace
    background: AstralBackdrop {
        id: sky
        runningBuild: window.runningBuild
        clientUpdater: window.clientUpdater
        canReviewClientUpdate: workspace.clientUpdateSafe && !replayLibrary.visible
        home: window.preparingPractice
        editing: deckEditorDialog.visible
        updateState:window.updateState
        updateProgress:window.resourceProgress
        updateStatus:window.resourceStatus
        onUpdateRequested:{
            if(window.updateState==="installing" || window.updateState==="pending")return
            window.beginResourceInstall()
        }
        onResourceFolderRequested: folderDialog.open()
        onImportRequested: legacyDialog.showManual()
    }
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
    HomeTransition {
        id: homeTransition
        objectName: "homeTransition"
    }
    readonly property var scene: intermission.idle ? intermission.openingScene : homeTransition.displayedScene
    Connections {
        id: intermission
        target: window.session
        property int game: 0
        property var openingScene: ({})
        property bool idle: false
        property bool orderRequested: false
        function onRequestChanged() {
            if(idle && window.session.request.mode==="turnOrder")orderRequested=true
        }
        function onStateChanged() {
            const session=window.session
            if(!session.inDuel || session.practiceMode || session.replayMode || session.observer)return
            // START 只有双方牌堆，没有手牌。换备期间保留这个空桌，直到下一局真正发来 START。
            const number=session.info.gameNumber
            if(number>0 && number!==game){
                game=number
                openingScene=client.scene
                idle=false
            }
        }
        function onSideStarted() {
            orderRequested=false
            if(homeTransition.entering)homeTransition.finishEntry()
            duelInteraction.pileView.close()
            duelInteraction.gallery.close()
            duelInteraction.menu.close()
            window.pinnedDetail=null
            client.hoveredInstance=0
            duelAnimations.clear()
            duelAnimations.collectSide(window.scene,openingScene)
        }
        function onChanged() {
            const session=window.session
            if(!session.active) {
                if(idle || duelAnimations.collectingSide)deckEditorDialog.close()
                idle=false
                game=0
                openingScene={}
            } else if(idle && session.siding) {
                // 服务端退回换备时继续编辑已提交的草稿，不重新收牌。
                if(session.sideSubmitted && deckEditorDialog.visible)deckEditorDialog.close()
                else if(!session.sideSubmitted && !deckEditorDialog.visible)deckEditorDialog.open()
            }
        }
    }
    readonly property var session: client.session
    property var clientUpdater: null
    readonly property string clientPhase: clientUpdater?.phase ?? ""
    property string resourcePhase: ""
    property string deferredResourcePhase: ""
    onResourcePhaseChanged: if(resourcePhase) deferredResourcePhase=""
    property bool engineUpdateReady: client.engine.engineUpdateReady
    property bool engineDeferred: false
    property bool engineInstallRequested: false
    readonly property bool offerEngine: engineUpdateReady && !engineDeferred && !engineInstallRequested
    readonly property string updateState:resourcePhase || deferredResourcePhase
        || (engineUpdateReady ? (engineInstallRequested ? "pending" : "engine") : "")
    property string resourceStatus: ""
    property real resourceProgress: -1
    property var resourceItems: []
    signal installResources()
    function beginResourceInstall(){
        if(updateState==="engine") {
            engineInstallRequested=true
            return
        }
        if(updateState!=="available" && updateState!=="failed")return
        // 同一次启动已确认安装时，晚到的引擎更新不再重复询问。
        engineInstallRequested=true
        resourceStatus="正在准备下载…"
        resourceProgress=-1
        resourcePhase="installing"
        installResources()
    }
    property bool avatarLookupEnabled: true
    property var videoPortraits: []
    property var videoObservers: ({})
    property bool videoRendering: false
    // 隐藏预览、视频导出没有持续的屏幕刷新，按各自的时钟直接呈现。
    readonly property var frameWorkQueue: visible && !videoRendering ? frameJobs : null
    FrameWorkQueue { id: frameJobs; suspended: !window.frameWorkQueue || window.visibility===Window.Minimized }
    property var videoExport: null
    // 导出任务独立于回放窗口。优先复用当前头像，离开回放后仍可补齐未加载的昵称。
    Repeater {
        id: exportPortraits
        readonly property var names: window.videoExport?.pendingPortraits || []
        model: names.length
        delegate: AccountAvatar {
            id: exportFace
            required property int index
            objectName: "exportPortrait-"+index
            width: 64; height: width; cornerRadius: 12; opacity: 0
            accountName: exportPortraits.names[index] || ""
            readonly property var sourceFace: fieldStatus.replayAvatar(accountName) || duelChat.replayAvatar(accountName)
            readonly property var cached: duelChat.thumbnails?.get(accountName)
            lookupEnabled: window.avatarLookupEnabled && !!accountName && !sourceFace && cached===undefined
            onAccountNameChanged: imageSource=""
            Timer {
                interval: 50; repeat: true; running: !!exportFace.accountName
                onTriggered: {
                    const face=exportFace.sourceFace || exportFace
                    const png=face.snapshot() || exportFace.cached
                    if (!png && (face.lookupPending || face.status===Image.Ready)) return
                    window.videoExport.providePortrait(exportFace.index,exportFace.accountName,png || "")
                }
            }
        }
    }
    property bool exitApproved: false
    property var rankDocument: null
    property var rankEntry: null
    readonly property var exitDeck: rankDocument?.dirty ? rankDocument
        : replayLibrary.deckDocument?.dirty ? replayLibrary.deckDocument : client.deckEditor
    function watchGame(game) {
        if (!deckAvailable || session.active) return
        if (!client.mycard.loggedIn) {mycardDialog.openProfile();return}
        client.mycard.watch(game.id,game.sides[0].name,game.sides[1].name)
    }
    readonly property bool preparingPractice: !homeTransition.departing
        && (homeTransition.staged || homeTransition.retracting || session.inLobby
            || (!homeTransition.hadTable && client.homeMode && !session.active))
    readonly property real homeOpacity: (1 - practiceDeckPicker.zoom) * (homeTransition.moving ? homeTransition.header : 1)
    readonly property bool homeInput: !homeTransition.moving && !practiceDeckPicker.visible && (!session.active || session.inLobby)
    readonly property bool deckLocked: session.inLobby && (session.ready || session.readyPending)
    readonly property bool inRoom: session.inLobby
    // 由房间开局时继续使用盒背镜头，不能在第一帧切回书房。
    property bool seated: false
    onInRoomChanged: {
        if (inRoom) seated = true
        else practiceDeckPicker.close()
    }
    Connections {
        target: window.session
        function onChanged() { if (!window.session.active) window.seated = false }
    }
    readonly property bool deckAvailable: (!session.active || session.inLobby) && !deckLocked && !client.engine.busy && !client.mycard.busy
    readonly property bool networkDuel: session.inDuel && !session.practiceMode && !session.replayMode
    // 观战席换备期间仍在房间，下一局可能直接收到开局场面。
    readonly property bool spectating: session.observer && session.joined && !session.practiceMode && !session.replayMode
        && (session.inDuel || ((session.arenaSpectator || session.info.gameNumber > 0) && !session.finalResultPending))
    onNetworkDuelChanged: if (networkDuel) {
        practiceDeckPicker.close()
        homeCardSearch.close()
        seriesDialog.close()
        sky.closeSettings()
    }
    readonly property bool replayLayout: session.replayMode || (homeTransition.departing && homeTransition.wasReplay)
    // 回放只有在场地获得焦点时响应键盘，滑杆、输入框和弹窗照常处理按键。
    Item {
        id: replayKeys
        objectName:"replayFieldKeys"
        visible:window.session.replayMode
        onVisibleChanged: if(visible) Qt.callLater(function(){
            if(visible && !replayLibrary.visible && !sky.settingsOpen)forceActiveFocus()
        })
        Keys.onPressed: event=>{
            if(event.modifiers!==Qt.NoModifier || !visible || homeCardSearch.visible || cardReference.visible
                || seriesDialog.visible || duelLogDialog.visible || sky.settingsOpen || exitDialog.visible)return
            const s=window.session
            if(event.key===Qt.Key_Space) {
                if(!event.isAutoRepeat)s.playReplay(!s.replayPlaying)
            } else if(event.key===Qt.Key_Left) {
                if(s.replayPosition>1)s.seekReplay(s.replayPosition-1)
            } else if(event.key===Qt.Key_Right) {
                if(s.replayPosition<s.replayLength){ s.playReplay(false); s.stepReplay() }
            } else return
            event.accepted=true
        }
    }
    readonly property bool practiceLayout: session.practiceMode || (homeTransition.departing && homeTransition.collected)
    // 收牌仍需要本局场面。先关闭交互，等浮窗真正退场后再启动收牌，不向引擎提交选择。
    property bool closingPractice: false
    readonly property bool readyToCollect: closingPractice && !duelInteraction.promptOpen
        && !responseDialog.visible && !duelResult.visible
    onReadyToCollectChanged: if (readyToCollect) duelAnimations.collectPractice(scene, client.deckEditor.data)
    function exitPractice() {
        if (session.takeoverMode) {
            client.engine.returnToReplay()
            return
        }
        if (closingPractice || !session.practiceMode || duelAnimations.presentationBusy) return
        duelInteraction.closeActions()
        duelInteraction.gallery.close()
        duelInteraction.pileView.close()
        responseDialog.close()
        duelResult.close()
        openingDuel.reset()
        duelAnimations.clear()
        closingPractice = true
    }
    function editHomeDeck() {
        client.engine.stopPractice()
        deckEditorDialog.open()
    }
    // 换备通过后仍保留上一局胜负，直到下一局开局。比赛以整场结束通知为准。
    readonly property bool unfinishedDuel: !session.practiceMode && !session.observer && !session.replayMode
        && (session.siding || (session.inDuel && (session.info.match || !session.info.finished)))
    readonly property bool closeBlocked: clientPhase === "installing" || clientPhase === "pausing"
    onClosing: event => {
        if (closeBlocked) {
            event.accepted = false
            return
        }
        if(!exitApproved && (exitDeck.hasUnsavedDraft || session.unsavedReplayCount>0 || unfinishedDuel || videoExport?.busy)) {
            event.accepted=false
            exitDialog.open()
        }
    }
    // 首页和对局各自取值，录像沿用对局。组卡有独立的布局空间。
    property var sizes: preparingPractice ? Theme.homeSizes : Theme.duelSizes
    readonly property real uiScale: Theme.windowScale(width, height, sizes)
    readonly property int reserveHeight: reserveHeightFor(workspace.height, sizes)
    function reserveHeightFor(h, profile) {
        const base = 184 + Math.round(Math.min(24, Math.max(0, (h - 760) * 0.04)))
        return Math.round(base * profile.bottom / 100)
    }
    readonly property var chainLinks: session.active && !intermission.idle && !closingPractice && !duelAnimations.collectingSide ? session.info.chainLinks || [] : []
    property Item readingCard: null
    property var pinnedDetail: null
    function toggleDetailPin() {
        if(pinnedDetail) {
            pinnedDetail=null
            chainStrip.followEffect()
            return
        }
        if(client.detail.code)pinnedDetail=client.detail
    }
    // 锁定的是正在读的卡片，次数和当前连锁仍跟随本局。
    Connections {
        target: window.session
        enabled: !!window.pinnedDetail
        function onStateChanged() {
            if (window.pinnedDetail) window.pinnedDetail=client.refreshEffectUses(window.pinnedDetail)
        }
    }
    function showCardReference(source, code) {
        cardReference.showCard(source, code)
    }
    function trackReading(item, reading) {
        if (reading) readingCard = item
        else if (readingCard === item) {
            resumeChain.restart()
            readingCard = null
        }
    }
    // 只延后详情切换。卡面反馈和点击仍在原控件上即时处理。
    function previewOnHover(source, show) {
        hoverPreview.show = show
        hoverPreview.source = source
        if (source.pressed) hoverPreview.finish()
        else hoverPreview.restart()
    }
    Timer {
        id: hoverPreview
        interval: 50
        property Item source: null
        property var show: null
        function finish() {
            const inside = source && source.visible && source.enabled && (source.hovered ?? source.containsMouse)
            const action = show
            stop()
            source = null
            show = null
            if (inside) action()
        }
        onTriggered: finish()
    }
    Connections {
        target: hoverPreview.source?.pressed === undefined ? null : hoverPreview.source
        function onPressed() { hoverPreview.finish() }
    }
    // 离开场上卡片后，穿过空隙进入左栏也算连续阅读。
    Timer { id: resumeChain; interval: 220 }
    HoverHandler {
        parent: window.contentItem
        property point anchor
        onPointChanged: {
            const p = point.position
            if (Math.abs(p.x - anchor.x) < 3 && Math.abs(p.y - anchor.y) < 3) return
            anchor = p
            if (hoverPreview.running) hoverPreview.restart()
            if (resumeChain.running) resumeChain.restart()
        }
    }
    readonly property var activeChainLinks: chainStrip.active
    readonly property var tracedLink: chainStrip.hoveredNumber
        ? chainLinks.find(link=>link.number===chainStrip.hoveredNumber) || null : null
    // 只从当前目标反查来源，场地与底栏共用同一拍。
    readonly property var hoveredTargetSources: client.hoveredInstance ? (client.hoveredCard.targetSources ?? []) : []
    readonly property int relationFocus: hoveredTargetSources.length ? client.hoveredInstance : 0
    property real relationPulse: 0
    onRelationFocusChanged: {
        pairAnimation.stop()
        relationPulse = 0
        if (relationFocus) pairAnimation.start()
    }
    SequentialAnimation {
        id: pairAnimation
        loops: Animation.Infinite
        NumberAnimation { target: window; property: "relationPulse"; to: 1; duration: 440; easing.type: Easing.InOutSine }
        NumberAnimation { target: window; property: "relationPulse"; to: 0; duration: 440; easing.type: Easing.InOutSine }
        PauseAnimation { duration: 120 }
    }
    // 扣除外边距和两道栏间距后按 1∶4∶1 分配。边栏取四列牌堆的整倍数，小窗保留十字正文和操作区。
    readonly property int sideGap: 10
    readonly property real columnWidth: (workspace.width - 2 * (workspaceLayout.frameInset + sideGap)) / 6
    readonly property int sidePanelWidth: videoRendering ? Math.round(workspace.width/4)-workspaceLayout.frameInset : preparingPractice
        ? Math.round(Math.max(186, Math.min(264, workspace.width * 0.118)))
        : Math.max(232, 4 * Math.round(columnWidth / 4))
    onPreparingPracticeChanged: {
        pinnedDetail=null
        if (sky.settingsOpen) sky.closeSettings()
    }

    component ActionButton: UiButton {
        onPressed: client.playUiSound("button")
    }

    component OperationButton: ActionButton { leftPadding: 8; rightPadding: 8 }

    Item {
    id: workspace
    objectName: "workspace"
    enabled: !intro.active
    readonly property real startupProgress: intro.item ? intro.item.travel : 1
    opacity: startupProgress * startupProgress
    transformOrigin: Item.TopLeft
    scale: window.uiScale
    width: window.width / scale
    height: window.height / scale

    // 手动查看更新可以收起发起检查的窗口，不能关掉其他页面或绕过空闲检查。
    readonly property bool homeReady: !intro.active && client.homeMode && !session.active && !homeTransition.moving
        && !client.engine.busy && !client.engine.hosting && !client.mycard.busy && !client.mycard.matching
        && !deckEditorDialog.visible && !practiceDeckPicker.visible && !observatory.selecting && !practiceOpening.visible
        && !homeImport.checked && !deckEditorDialog.importPending
        && !replayLibrary.deckDocument && !replayDialog.visible && !connectionDialog.visible
        && !homeCardSearch.visible && !seriesDialog.visible && !cardReference.visible && !folderDialog.visible
        && !homeLadder.rankingVisible && !watchList.visible && !exitDialog.visible && !mycardDialog.visible && !legacyDialog.visible
    readonly property bool resourceHomeIdle: homeReady && !replayLibrary.visible && !sky.settingsOpen
    LegacyImportDialog {
        id: legacyDialog
        canSuggest: workspace.resourceHomeIdle && !window.clientPhase && !window.resourcePhase && !window.offerEngine
    }
    readonly property bool canApplyEngine: resourceHomeIdle && !window.clientPhase && window.engineUpdateReady && window.engineInstallRequested
    onCanApplyEngineChanged: if (canApplyEngine) Qt.callLater(applyEngine)
    function applyEngine() {
        if (canApplyEngine) client.engine.applyEngineUpdate()
    }
    readonly property bool canApplyResources: resourceHomeIdle && window.resourcePhase === "pending"
    onCanApplyResourcesChanged: if (canApplyResources) Qt.callLater(applyResources)
    function applyResources() {
        // 退出房间或关闭编辑器的信号处理结束后，再次确认没有开始新对局。
        if (!canApplyResources) return
        const applied = client.applyResourceUpdate()
        window.resourcePhase = applied ? "" : "failed"
        if (applied) client.cardDisplay.checkPictures()
    }
    // 资源安装可以在后台继续。仅在玩家没有未保存内容且资源切换结束后才允许重启。
    readonly property bool clientUpdateSafe: homeReady && !window.exitDeck.hasUnsavedDraft
        && !window.session.unsavedReplayCount && !window.videoExport?.busy
        && window.updateState !== "installing" && window.resourcePhase !== "pending"
    readonly property bool clientUpdateIdle: clientUpdateSafe && resourceHomeIdle
    readonly property bool applyClient: clientUpdateIdle && window.clientPhase === "ready"
    onApplyClientChanged: if (applyClient) Qt.callLater(function() {
        if (!workspace.applyClient) return
        if (!window.clientUpdater?.fullInstaller && window.engineUpdateReady && client.engine.applyEngineUpdate()) window.clientUpdater.dismiss()
        else window.clientUpdater.restart()
    })
    AnimatedDialog {
        id: clientNotice
        objectName: "clientUpdateNotice"
        readonly property string phase: window.clientPhase
        readonly property bool pausing: phase === "pausing"
        readonly property bool paused: phase === "paused"
        readonly property bool busy: phase === "installing" || phase === "ready" || pausing
        readonly property bool downloading: phase === "installing" && !window.clientUpdater?.updateStep
        readonly property bool failed: phase === "failed"
        property bool manual: false
        readonly property bool choosing: manual && !busy
        onVisibleChanged: if (!visible) manual = false
        // 只有暂停请求可以跨阶段保留手动选择，失败或重新检查时恢复常规操作。
        onPhaseChanged: if (phase !== "pausing" && phase !== "paused") manual = false
        visible: workspace.clientUpdateIdle && (phase === "available" || busy || failed || paused)
        modal: true
        focus: true
        readonly property string notes: phase === "available" ? (window.clientUpdater?.notes ?? "") : ""
        readonly property bool expanded: notes.length > 0
        confirmation: !expanded
        closePolicy: Popup.NoAutoClose
        title: pausing ? "正在暂停下载…" : paused ? "下载已暂停" : failed ? "更新未完成" : busy ? (window.clientUpdater?.fullInstaller ? "正在使用完整安装包更新" : "正在更新 Sidera YGO") : expanded
            ? "发现新版本  ·  Build " + window.clientUpdater.build : "发现新版本"
        width: expanded ? 548 : 442
        component InstallerLink: IconAction {
            required property url destination
            symbol: "external"
            caption: true
            iconSize: 16
            iconAfter: true
            font.weight: Font.DemiBold
            font.pixelSize: 16
            idleInk: Theme.own
            implicitHeight: 40
            implicitWidth: 100
            onClicked: Qt.openUrlExternally(destination)
        }
        contentItem: ColumnLayout {
            spacing: 18
            ReleaseNotes {
                Layout.fillWidth: true
                visible: clientNotice.expanded
                notes: clientNotice.notes
            }
            ClientUpdateProgress {
                visible: clientNotice.busy || clientNotice.paused
                Layout.fillWidth: true
                updater: window.clientUpdater
            }
            ColumnLayout {
                visible: !clientNotice.busy || clientNotice.downloading
                Layout.fillWidth: true
                spacing: 12
                Rectangle {
                    visible: clientNotice.expanded
                    Layout.fillWidth: true
                    implicitHeight: 1
                    color: "#2d9cbadb"
                }
                Text {
                    Layout.fillWidth: true
                    Layout.leftMargin: 2
                    visible: clientNotice.choosing || (!clientNotice.paused && !clientNotice.busy)
                    color: clientNotice.failed && !clientNotice.choosing ? Theme.error : Theme.muted
                    font.pixelSize: 14
                    lineHeight: 1.12
                    wrapMode: Text.Wrap
                    text: clientNotice.choosing ? "下载完成后，请退出游戏并安装到原目录。"
                        : clientNotice.failed ? "可以重试，或继续使用当前版本。"
                        : clientNotice.expanded ? "更新完成后，游戏可能会自动重启。"
                        : "更新到 Build " + (window.clientUpdater?.build ?? "") + " 后，游戏可能会自动重启。"
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    IconAction {
                        objectName: clientNotice.choosing ? "backToUpdate" : "manualClientUpdate"
                        symbol: clientNotice.choosing ? "back" : "download"
                        implicitHeight: 40
                        compactCaption: true
                        caption: true
                        iconSize: 17
                        font.pixelSize: 15
                        idleInk: Theme.accent(Window.window)
                        text: clientNotice.choosing ? "返回" : "手动下载"
                        onClicked: {
                            if (clientNotice.downloading) {
                                window.clientUpdater.pause()
                                clientNotice.manual = clientNotice.pausing || clientNotice.paused
                            } else {
                                clientNotice.manual = !clientNotice.manual
                            }
                        }
                    }
                    Item { Layout.fillWidth: true }
                    UiButton {
                        objectName: "deferClientUpdate"
                        visible: !clientNotice.busy && !clientNotice.choosing
                        font.pixelSize: 15
                        implicitHeight: 40
                        text: "稍后再说"
                        onClicked: window.clientUpdater.dismiss()
                    }
                    UiButton {
                        objectName: "installClientUpdate"
                        visible: !clientNotice.busy && !clientNotice.choosing
                        implicitWidth: 122
                        implicitHeight: 40
                        primary: true
                        font.pixelSize: 16
                        font.weight: Font.DemiBold
                        text: clientNotice.paused ? "继续下载" : clientNotice.failed ? "重试" : "立即更新"
                        onClicked: if (workspace.clientUpdateIdle) window.clientUpdater.install()
                    }
                    IconAction {
                        visible: clientNotice.downloading
                        objectName: "pauseClientUpdate"
                        symbol: "pause"
                        caption: true
                        iconSize: 14
                        text: "暂停下载"
                        font.pixelSize: 15
                        implicitWidth: 122
                        implicitHeight: 40
                        onClicked: window.clientUpdater.pause()
                    }
                    InstallerLink {
                        id: gitee
                        visible: clientNotice.choosing && !!window.clientUpdater?.mirror
                        objectName: "giteeInstaller"
                        text: "Gitee"
                        destination: visible ? "https://gitee.com/" + window.clientUpdater.mirror
                            + "/releases/tag/build-" + window.clientUpdater.build : ""
                    }
                    Rectangle {
                        visible: gitee.visible
                        implicitHeight: 16
                        implicitWidth: 1
                        color: Theme.glassLine
                    }
                    InstallerLink {
                        visible: clientNotice.choosing
                        objectName: "githubInstaller"
                        text: "GitHub"
                        destination: "https://github.com/srds-labs/SideraYGO/releases/latest/download/SideraYGO-Setup.exe"
                    }
                }
            }
        }
    }
    ResourceNotice {
        host: window
        visible: workspace.resourceHomeIdle && !window.clientPhase && window.resourcePhase !== "pending"
            && (window.resourcePhase !== "" || window.offerEngine)
    }

    // Qt 将弹窗、菜单和悬浮提示移到独立的 Overlay，窗口变化时还会重设它的尺寸。
    // 两层始终使用相同的坐标和边界，避免弹窗避让、遮罩及点击位置偏移。
    readonly property Item overlayLayer: Overlay.overlay
    readonly property Item overlayRoot: deckEditorDialog.visible && !deckEditorDialog.editor.siding ? editorLayer : workspace
    onOverlayRootChanged: syncOverlay()
    function syncOverlay() {
        if (!overlayLayer || !overlayRoot) return
        overlayLayer.width = overlayRoot.width
        overlayLayer.height = overlayRoot.height
    }
    Component.onCompleted: {
        overlayLayer.transformOrigin = Item.TopLeft
        overlayLayer.scale = Qt.binding(() => workspace.scale * (overlayRoot === editorLayer ? editorLayer.scale : 1))
        syncOverlay()
    }
    Connections {
        target: workspace.overlayRoot
        function onWidthChanged() { workspace.syncOverlay() }
        function onHeightChanged() { workspace.syncOverlay() }
    }
    Connections {
        target: workspace.overlayLayer
        function onWidthChanged() { workspace.syncOverlay() }
        function onHeightChanged() { workspace.syncOverlay() }
    }
    // 动画层和操作层铺满工作区，共用场地中央格的投影坐标。
    readonly property point fieldCenter: duelField.presentationCenterFor(workspace)
    readonly property point dialogCenter: window.preparingPractice || deckEditorDialog.visible
        ? Qt.point(overlayRoot.width / 2, overlayRoot.height / 2) : fieldCenter
    ColumnLayout {
        id: workspaceLayout
        anchors.fill: parent
        // 从投影展开时保留背景，进入编辑后整页替换，避免操作穿透到对局。
        // 开屏期间父项禁用输入，首页仍需在字标移动时淡入。
        readonly property bool coveredByEditor: deckEditorDialog.parent === editorLayer && deckEditorDialog.visible
        // 卡面沿独立的拖动层飞行，书房和组卡背景交叠到最后一帧。
        opacity: coveredByEditor && deckEditorDialog.fromProjection ? 1 - deckEditorDialog.smooth(deckEditorDialog.reveal) : 1
        visible: !coveredByEditor || opacity > 0 && deckEditorDialog.fromProjection
        readonly property int frameInset: 12
        anchors.margins: frameInset
        spacing: 10

        Item {
            id: duelBody
            Layout.fillWidth: true; Layout.fillHeight: true
            readonly property real inset: window.preparingPractice || window.videoRendering ? 0 : window.sidePanelWidth + window.sideGap
            Rectangle {
                anchors.fill: parent; anchors.margins: -workspaceLayout.frameInset
                visible: !window.preparingPractice
                opacity: homeTransition.panels
                gradient: Gradient {
                    GradientStop { position: 0; color: Theme.stageTop }
                    GradientStop { position: 0.55; color: Theme.stageMiddle }
                    GradientStop { position: 1; color: Theme.stageBottom }
                }
            }
            DuelWindow {
                anchors.fill: parent; anchors.margins: -workspaceLayout.frameInset
                visible: !window.videoRendering && sky.stars && !sky.customBackground && opacity > 0
                // 在室内退场时先接上木桌。只在镜头落位的地方给透明星海留出格面。
                opacity: window.preparingPractice ? 1 - observatory.opacity : 1
                center: width / 2 - duelStage.roomSpace / 2
                flank: (window.sidePanelWidth + workspaceLayout.frameInset) * homeTransition.panels
                readonly property real factor: duelField.fitScale * tabletopRig.scale
                readonly property real planeTop: tabletopRig.y + workspaceLayout.frameInset + tableTranslation.y
                    + tabletopRig.height/2 + (duelField.y - tabletopRig.height/2) * tabletopRig.scale
                upperWidth: 1000 * duelField.depthScale(10) * factor
                lowerWidth: 1000 * duelField.depthScale(710) * factor
                farEdge: planeTop + 10 * duelField.projectedHeight / 720 * duelField.depthScale(10) * factor
                nearEdge: planeTop + 710 * duelField.projectedHeight / 720 * duelField.depthScale(710) * factor
            }
            // 牌桌本身继续裁剪卡片。边光单独铺到详情栏右边和窗口外沿，不受控件留白影响。
            Item {
                id: fieldEdges
                enabled: false
                visible: !window.preparingPractice && !window.videoRendering
                opacity: homeTransition.panels
                anchors.left: parent.left; anchors.leftMargin: details.width
                anchors.right: parent.right; anchors.rightMargin: activityPanel.width
                y: -workspaceLayout.frameInset
                height: duelStage.height-y
                // 看手牌时也能用余光注意到读秒。只照亮桌沿，不改变响应光带或卡面。
                Rectangle {
                    objectName: "clockWarning"
                    visible: duelField.countdown.urgent
                    anchors.bottom: parent.bottom
                    width: parent.width; height: duelField.countdown.seconds <= 5 ? 50 : 32
                    gradient: Gradient {
                        GradientStop { position: 0; color: Qt.alpha(duelField.countdown.ink, 0) }
                        GradientStop { position: 1; color: Qt.alpha(duelField.countdown.ink, duelField.countdown.seconds <= 5 ? 0.38 : 0.23) }
                    }
                }
                Rectangle {
                    objectName: "duelDivider"
                    width: parent.width; height: 2; y: parent.height-4
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop {position:0;color:"#43588eb8"}
                        GradientStop {position:0.18;color:"#8a78b2d5"}
                        GradientStop {position:0.5;color:"#b19cd8ef"}
                        GradientStop {position:0.82;color:"#8a78b2d5"}
                        GradientStop {position:1;color:"#43588eb8"}
                    }
                }
            }
            ColumnLayout {
                id: details
                anchors.left: parent.left; anchors.top: parent.top
                width: window.sidePanelWidth; height: parent.height
                z: 2
                visible: !window.preparingPractice && !window.videoRendering
                opacity: homeTransition.panels
                transform: Translate { x: -120 * (1 - homeTransition.panels) }
                CardInformationPanel {
                    objectName: "cardInformationPanel"
                    sidebarOpacity: sky.sidebarOpacity
                    showSearch: !window.videoRendering
                    onSearchRequested: homeCardSearch.open()
                    onSettingsRequested: sky.configureDuel()
                    HoverHandler { id: readingPanel }
                    Layout.fillWidth: true; Layout.fillHeight: true
                    Layout.minimumHeight: 0
                    inSidebar: true
                    stacked: true
                    effectPercent: window.sizes.effect
                    effectLink: chainStrip.previewLink
                    onSeriesRequested: name => seriesDialog.lookup(name, card.code)
                    card: visible ? (window.pinnedDetail || client.detail) : ({})
                    locked: !!window.pinnedDetail
                    onLockRequested: window.toggleDetailPin()
                }
            }
            ColumnLayout {
                anchors.fill: parent
                anchors.leftMargin: duelBody.inset
                anchors.rightMargin: window.videoRendering ? window.sidePanelWidth + workspaceLayout.frameInset : duelBody.inset
                spacing: 10
                Item {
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
                    function topSpace(h) { return window.videoRendering ? 24 : 24 + Math.max(24, Math.min(48, h * 0.055)) }
                    readonly property real handTopSpace: topSpace(height)
                    readonly property real handControlSpace: Math.min(width * 0.28, Math.max(180, 220 * sceneScale))
                    readonly property real handCenterY: tabletopRig.y + ownHand.y + ownHand.height / 2
                    readonly property real handControlScale: Math.max(0.85, Math.min(1.35, sceneScale))
                    readonly property real buttonScale: handControlScale * window.sizes.buttons / 100
                    // 固定原先 28°、深度系数 0.07 的缩放预算；改倾角或透视均不触发补偿放大。
                    readonly property real scaleHeight: Math.max(sceneHeight,
                        720 * Math.cos(28 * Math.PI / 180) / 1.07 + 116
                        + 116 / (1 + 2 * 0.07 / 0.93 * (1 - 10 / 720)) - 45)
                    function heightScaleFor(h) { return (h - 12 - topSpace(h)) / scaleHeight }
                    readonly property real heightScale: heightScaleFor(height)
                    function scaleFor(w, h) { return Math.min((w - 12) / 1000, heightScaleFor(h)) }
                    // 两侧信息栏独立占位，按卡垫的完整宽度和双方手牌的总高度取较小缩放。
                    // 房间栏只占首页空间。进场收回投影的同时把牌桌移回中央。
                    property real roomSlide: window.inRoom ? 1 : 0
                    Behavior on roomSlide { NumberAnimation { duration: 200; easing.type: Easing.InOutCubic } }
                    readonly property real roomReserve: roomRail.width + 17
                    readonly property real roomSpace: roomReserve * roomSlide
                    function homeScaleFor(w,h) {
                        const freeWidth=w-2*(homeLadder.railFor(w)+homeLadder.insetFor(w)+8)
                        // 保留对称的进场起点，书房淡出时逐渐释放牌桌两侧的留白。
                        const full=scaleFor(w,h)
                        return full-Math.max(0,full-freeWidth/1000)*(homeTransition.moving ? homeTransition.header : 1)
                    }
                    readonly property real sceneScale: window.preparingPractice
                        ? homeScaleFor(width,height)*(1-roomSlide)+scaleFor(width-roomSpace,height)*roomSlide
                        : scaleFor(width-roomSpace,height)
                    // 首页整张牌桌使用同一相机，场地、卡堆、翻盖共用投影。
                    readonly property real playHeight:height-window.reserveHeight-10
                    readonly property real playScale:Math.min((width-2*window.sidePanelWidth-32)/1000,
                        (playHeight-36-Math.max(24,Math.min(48,playHeight*0.055)))/scaleHeight)
                    // 右侧玩家、操作和时点光带沿整张牌桌排布，卡片可铺到浮窗下方。
                    clip: !window.preparingPractice && !homeTransition.moving
                    SpectatorBar {
                        id: spectatorControls
                        session: window.session
                        visible: window.spectating && !window.videoRendering
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 8
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Math.min(parent.width-24,880)
                        height: session.watchAvailable ? 82 : 54
                        z: 100
                    }
                    Observatory {
                        id: observatory
                        anchors.fill: parent; anchors.margins: -workspaceLayout.frameInset
                        z: 3
                        // 取景、主题和设置页都只改变书房内部。进房才切回立体牌桌。
                        readonly property bool leavingRoom: window.seated && !window.inRoom && window.session.active
                        readonly property real study: window.preparingPractice && !leavingRoom ? 1 - duelStage.roomSlide : 0
                        readonly property bool active: study >= 0.5
                        customWindow: !sky.stars || sky.customBackground
                        tone: sky.current.studyTint
                        opacity: window.homeOpacity * study
                        box: practiceStorage
                        canChoose: study === 1 && window.homeInput && window.deckAvailable && !homeTransition.moving
                        onDeckChosen: file => deckEditorDialog.withSavedDraft(() => client.deckEditor.open(file))
                        onNewDeckRequested: deckEditorDialog.withSavedDraft(() => {
                            deckEditorDialog.editor.clear()
                            deckEditorDialog.open()
                        })
                        illumination: homeProjection.opacity * (homeProjection.sectionCount ? 1 : 0.35)
                    }
                    HomeLadder {
                        id:homeLadder
                        inStudy: true
                        anchors.fill:parent;z:7
                        opacity:observatory.opacity
                        visible:opacity>0
                        canOpen:observatory.study === 1 && window.homeInput && window.deckAvailable && !window.session.active
                        active:window.visible && window.visibility!==Window.Minimized && client.homeMode
                            && !window.session.active && !intro.active && !deckEditorDialog.visible && !replayLibrary.visible
                        onDeckRequested: entry=>{
                            if(!homeLadder.canOpen || deckEditorDialog.visible)return
                            const draft=client.openRankDeck(entry.link)
                            if(!draft){homeLadder.warn("无法打开这份卡组");return}
                            homeLadder.closeRanking()
                            window.rankEntry=entry
                            window.rankDocument=draft
                            deckEditorDialog.open()
                        }
                        onWatchRequested: game=>window.watchGame(game)
                        onListRequested: watchList.open()
                    }
                    HomeHeader {
                        id: homeHeader
                        objectName: "homeHeader"
                        logo.visible: !window.startupAnimation
                        visible: window.preparingPractice && opacity > 0
                        opacity: window.homeOpacity
                        enabled: window.homeInput
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                        anchors.margins: -12
                        sideInset: homeLadder.inset + 12
                        rankOffset: fieldStatus.homeAccountWidth
                        showRanking: !window.inRoom
                        onRankingRequested: homeLadder.openRanking()
                        height: 76; z: 8
                        editEnabled: window.deckAvailable
                        replayEnabled: !window.session.active && !client.engine.busy && !client.mycard.busy
                        searchEnabled: client.cardCount > 0
                        exitVisible: client.homeMode && !window.session.active && !client.mycard.matching && !client.engine.hosting
                        exitEnabled: workspace.resourceHomeIdle && !window.closeBlocked
                        onEditRequested: window.editHomeDeck()
                        onSearchRequested: homeCardSearch.open()
                        onReplayRequested: replayLibrary.open()
                        onSettingsRequested: sky.configure()
                        onExitRequested: exitDialog.open()
                    }
                    RowLayout {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: practiceActions.top; anchors.bottomMargin: 4
                        visible: window.preparingPractice && !replayLibrary.visible && !!homeError.text
                        z: 8
                        Label {
                            id: homeError
                            Layout.maximumWidth: Math.max(100, duelStage.width - 180)
                            text: client.error ? "无法加载卡片资源" : client.engine.error
                            textFormat: Text.PlainText; color: Theme.error; wrapMode: Text.Wrap
                            HoverHandler { id: errorHover }
                            ToolTip.visible: errorHover.hovered && !!client.error
                            ToolTip.text: client.error
                        }
                        IconAction {
                            visible: !!client.error; caption: true
                            symbol: "folder"; text: "数据与资源"
                            onClicked: sky.configureResources()
                        }
                    }
                    DeckProjection {
                        id:homeProjection;objectName:"homeDeckProjection";z:5
                        beamOccluder:practiceStorage.lidSurface
                        deferUpdates:workspaceLayout.coveredByEditor && deckEditorDialog.reveal===1
                        sections:practiceDeckPicker.targetOpen?practiceDeckPicker.previewSections:client.deckEditor.sections
                        // 同一份投影在两个确定端点之间移动；开盖中的盖沿只遮光，不挤动卡表。
                        readonly property real progress:practiceDeckPicker.zoom
                        function blend(closed,opened){return closed+(opened-closed)*progress}
                        function sourceDepth(boxY) {
                            const b=practiceStorage
                            const raised=Geometry.stackLift(b.bodyHeight-6,b.fieldX+b.width/2,boxY-5,20,b.cameraDistance)
                            const py=boxY-5+raised.y
                            const projected=720*Math.cos(20*Math.PI/180)/(1+duelStage.layoutDepthRatio)
                            return projected*py/720*duelStage.layoutDepthScale(py)
                        }
                        readonly property real closedSourceY:tabletopRig.y+duelField.y+sourceDepth(480)*duelStage.sceneScale
                        readonly property real boxBottom: closedSourceY-Math.max(18,26*duelStage.sceneScale)
                        // 固定合盖投影上沿，避免顶栏内容或登录状态改变卡片大小。
                        readonly property real headerBottom: 65
                        readonly property real closedWidth: observatory.active
                            ? observatory.width * 0.357 : Math.min(470,duelStage.width*0.46)
                        readonly property real openWidth:Math.min(620,practiceDeckPicker.width*0.72)
                        readonly property bool besideAccount:(duelStage.width-duelStage.roomReserve-closedWidth)/2
                            >= fieldStatus.x+fieldStatus.homeAccountWidth+8
                        readonly property real closedMaximum: observatory.active ? observatory.height * 0.492 : Math.max(100,boxBottom-headerBottom-11
                            -(besideAccount?0:duelStage.roomSlide*(fieldStatus.y+fieldStatus.height-headerBottom)))
                        property point lightSource:Qt.point(0,0)
                        // 在牌表完全收起时交接光源，反向中断仍按原路径返回。
                        fromLens: observatory.active && progress < 0.5
                        readonly property point emitter: fromLens ? observatory.lens : lightSource
                        beamLength: emitter.y - y - height
                        sourceX: emitter.x - x
                        maximumHeight:blend(closedMaximum,practiceDeckPicker.projectionSpace)
                        maximumWidth:blend(closedWidth,openWidth)
                        // 先求两端尺寸再插值；逐帧对约束取最小值会换挡，导致顶部先上后下。
                        readonly property real closedUnit: unitForSize(closedWidth,closedMaximum,observatory.active ? 7 : 3)
                        // 玻璃板的投影居中。用收起端点的高度定位，避免动画中的高度反过来改变起点。
                        readonly property real closedBottom: observatory.active
                            ? observatory.y + observatory.height * 0.418 + heightForUnit(closedUnit, 7) / 2 : boxBottom
                        readonly property real openUnit: unitForSize(openWidth, practiceDeckPicker.projectionSpace)
                        unit: blend(closedUnit, openUnit)
                        sectionGap: observatory.active ? blend(7, 3) : 3
                        anchors.horizontalCenter:parent.horizontalCenter
                        anchors.horizontalCenterOffset: observatory.active ? 31 * observatory.sx * (1-progress) : -duelStage.roomSpace/2
                        anchors.alignWhenCentered:false
                        y:blend(closedBottom,practiceDeckPicker.projectionBottom)-height
                        visible:window.preparingPractice && opacity>0
                        // 点投影时由编辑卡面接手，投影底板随进度淡出。右上角按钮仍然直达。
                        transferring: deckEditorDialog.fromProjection && deckEditorDialog.origins.length > 0
                        property real editorOpacity:deckEditorDialog.visible && !deckEditorDialog.fromProjection ? 0 : 1
                        readonly property real plateOpacity: deckEditorDialog.fromProjection
                            ? Math.max(0, 1-deckEditorDialog.reveal/0.45) : editorOpacity
                        Behavior on editorOpacity {NumberAnimation {duration:180}}
                        animatePreview: practiceDeckPicker.opened || (observatory.active && !intro.active && !deckEditorDialog.visible)
                        readonly property real reveal:practiceDeckPicker.projectionAmount*previewAmount
                        // 换房间时只在投影收起的区间交接两台相机和两组尺寸。
                        readonly property real handoff: Math.min(1, Math.max(0, (Math.abs(observatory.study - 0.5) - 0.22) / 0.28))
                        opacity:plateOpacity * (homeTransition.moving ? 1-homeTransition.pack : reveal) * handoff
                        // 书房投影收向星象仪，选组和房间内收向盒背。
                        transform: Scale {
                            origin.x: homeProjection.sourceX
                            origin.y: homeProjection.height + homeProjection.beamLength
                            xScale: homeTransition.moving ? 1 - 0.68 * homeTransition.pack : homeProjection.reveal
                            yScale: xScale
                        }
                        enabled:window.deckAvailable && !deckEditorDialog.visible && !loading && !homeTransition.moving
                            && (observatory.study === 0 || observatory.study === 1)
                            && (!practiceDeckPicker.visible || practiceDeckPicker.opened)
                        emptyActions: DeckTransferMenu {
                            id: homeImport
                            objectName: "emptyDeckImport"
                            editor: client.deckEditor
                            allowImport: true; importOnly: true; hasCards: false
                            onLegacyImportRequested: {
                                practiceDeckPicker.close()
                                legacyDialog.showManual()
                            }
                            onImportFileRequested: {
                                practiceDeckPicker.close()
                                deckEditorDialog.importDeckFile()
                            }
                            onImportLinkRequested: link => deckEditorDialog.withSavedDraft(() => {
                                if (homeImport.importLink(link)) practiceDeckPicker.close()
                            })
                        }
                        onEditRequested:{
                            const file=practiceDeckPicker.opened?practiceDeckPicker.loadedPreviewFile:""
                            const enter=()=>{
                                if(file && !practiceStorage.isCurrent(file) && !client.deckEditor.open(file))return
                                deckEditorDialog.openFrom(homeProjection)
                                practiceDeckPicker.close()
                            }
                            if(file && !practiceStorage.isCurrent(file))deckEditorDialog.withSavedDraft(enter)
                            else enter()
                        }
                    }
                    HomeRoomBar {
                        id: roomRail
                        session: window.session
                        choosingDeck: practiceDeckPicker.visible
                        anchors.right: parent.right; anchors.rightMargin: 24
                        anchors.top: parent.top; anchors.topMargin: 92
                        readonly property real bottomInset: 34
                        height: tabletopRig.homeHeight - anchors.topMargin - bottomInset
                        width: Math.max(360, Math.min(425, tabletopRig.homeWidth * 0.31)); z: 9
                        visible: window.preparingPractice && (window.inRoom || opacity > 0)
                        enabled: window.inRoom
                        opacity: duelStage.roomSlide
                        transform: Translate { x: 38 * (1 - duelStage.roomSlide) }
                    }
                    Image {
                        source: "art/observatory/rail.webp"
                        visible: practiceActions.visible && !observatory.active
                        opacity: practiceActions.opacity
                        z: 5
                        width: practiceActions.width * 1588 / 1540; height: 20
                        anchors.horizontalCenter: practiceActions.horizontalCenter
                        y: practiceActions.y - 9 + 14 * (1 - window.homeOpacity)
                        mipmap: true
                    }
                    // 铜边后槽与前挡板夹着四张入口牌，视觉起落不移动按钮热区。
                    Item {
                        id: groove
                        visible: practiceActions.visible && practiceActions.rack
                        width: 1303 * practiceActions.sx
                        height: 39 * practiceActions.sy
                        anchors.horizontalCenter: practiceActions.horizontalCenter
                        y: practiceActions.y + practiceActions.height + 14 * (1 - window.homeOpacity)
                        opacity: practiceActions.opacity
                        z: 5
                        Repeater {
                            model: 12
                            Rectangle {
                                required property int index
                                x: -index * 2 * practiceActions.sx
                                width: groove.width - 2*x
                                y: (9 - index) * practiceActions.sy
                                height: (30 + 2*index) * practiceActions.sy
                                radius: height/2
                                color: Qt.rgba(0,0.006,0.021,0.15-index*0.01)
                            }
                        }
                        Image {
                            width: parent.width; height: 28 * practiceActions.sy
                            y: 1 - height
                            source: "art/observatory/compass.webp"
                            sourceClipRect: Qt.rect(14,311,2144,28)
                            mipmap: true
                        }
                    }
                    Image {
                        visible: groove.visible
                        opacity: groove.opacity
                        z: 7
                        x: groove.x; y: groove.y
                        width: groove.width; height: groove.height
                        source: "art/observatory/compass.webp"
                        sourceClipRect: Qt.rect(14,339,2144,82)
                        mipmap: true
                    }
                    RowLayout {
                        id: practiceActions
                        objectName: "practicePreparation"
                        visible: opacity > 0
                        opacity: window.homeOpacity * observatory.study
                        enabled: window.homeInput && !window.inRoom && !window.networkDuel && observatory.study === 1
                        z: 6
                        readonly property bool rack: true
                        readonly property real sx: observatory.width * 0.653 / 1254
                        readonly property real sy: observatory.height * 0.152 / 166
                        transform: Translate { y: 14 * (1 - window.homeOpacity) }
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: rack ? observatory.height * 0.084 + 37 * sy - workspaceLayout.frameInset : -4
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.alignWhenCentered: false
                        width: rack ? 1230 * sx : Math.min((parent.width + 24) * 1540 / 1920, 1190)
                        height: rack ? 129 * sy : 75
                        spacing: rack ? 14 * sx : 0
                        uniformCellSizes: true
                        HomeActionButton {rack:practiceActions.rack;objectName:"practiceRandomStart";text:"随机起手练习";Layout.fillWidth:true;Layout.fillHeight:true;available:!client.engine.busy && !client.mycard.busy && client.deckEditor.data.main.length>=5;onClicked:client.restartPractice()}
                        HomeActionButton {rack:practiceActions.rack;objectName:"practiceCustomStart";symbol:1;text:"自定义起手练习";Layout.fillWidth:true;Layout.fillHeight:true;available:!client.engine.busy && !client.mycard.busy && client.deckEditor.data.main.length>=5;onClicked:practiceOpening.open()}
                        HomeActionButton {rack:practiceActions.rack;objectName:"homeConnect";symbol:2;text:"自定义联机";Layout.fillWidth:true;Layout.fillHeight:true;available:!client.mycard.busy;onClicked:connectionDialog.open()}
                        HomeActionButton {rack:practiceActions.rack;objectName:"homeMatch";symbol:3;text:"MyCard竞技匹配";Layout.fillWidth:true;Layout.fillHeight:true;available:!client.mycard.busy;onClicked:mycardDialog.openMatch()}
                    }
                    DuelStatusPanel {
                        id: fieldStatus; objectName: "fieldStatusPanel"
                        embedded: true
                        effectScale: Math.max(0.91, Math.min(window.width / 1280, window.height / 950)) / window.uiScale
                        showSurrender: handTimingControls.visible && !window.practiceLayout
                        surrenderEnabled: window.session.inDuel && window.session.joined && !window.session.reconnecting
                            && (!window.session.info.tag || (window.session.info.started && !window.session.info.votedSurrender))
                            && !window.session.observer && !window.session.info.finished
                        onSurrenderRequested: surrenderDialog.open()
                        parent: window.preparingPractice ? duelStage : activityPanel
                        maximumHeight: activityPanel.height * 0.35
                        // 开屏字标接近顶部时显出账号信息。
                        opacity: window.preparingPractice
                            ? window.homeOpacity * Math.max(0, 1 - (1 - workspace.startupProgress) * 16)
                            : homeTransition.panels
                        visible: !activityPanel.showSideCards && opacity>0
                        enabled:!window.preparingPractice || window.homeInput
                        homeProfile:window.preparingPractice
                        practiceMode:window.practiceLayout && !window.session.takeoverMode
                        arenaSpectator:window.session.arenaSpectator
                        account:client.mycard
                        onAccountClicked:mycardDialog.openProfile()
                        // 换父项时直接使用目标区域的宽度，避免先按整张牌桌宽度排版再缩回。
                        width: homeProfile ? homeLadder.rail : activityPanel.width
                        x: homeProfile ? homeLadder.inset : 0
                        y: homeProfile ? homeHeader.y + (homeHeader.height - height) / 2 : 0
                        z: window.preparingPractice ? 9 : 5
                        readonly property bool awaitingGame: window.spectating && !window.session.info.gameNumber
                        info: awaitingGame || intermission.idle
                            ? {ownName:window.session.info.ownName,opponentName:window.session.info.opponentName} : window.session.info
                        live: client.liveMode && !intermission.idle && !awaitingGame
                        avatarLookupEnabled: window.avatarLookupEnabled
                        tagNames: window.session.active && !window.videoRendering ? window.session.info.tagNames : null
                        videoPortraits: window.videoRendering ? window.videoPortraits : []
                        // 按本局昵称复用已加载的头像，换视角不重新请求，退出录像后释放。
                        replayMode: !window.videoRendering && (window.session.replayMode || window.session.takeoverMode)
                    }
                    // 练习起手由牌堆飞入。手牌栏直接用镜头到位后的布局，落下后不再随桌面上移。
                    Item { id: practiceHands; anchors.fill: tabletopRig; z: 2 }
                    Item {
                        id:tabletopRig;objectName:"tabletopCameraRig"
                        opacity: 1 - observatory.opacity
                        enabled: !observatory.active || practiceDeckPicker.visible
                        // 卡垫左右各留 7，纵向从 10 到 710。名牌贴合透视后的左边缘，文字保持水平。
                        function seatEdge(upper) {
                            return Math.max(22, width/2 - 493*duelField.fitScale*duelField.depthScale(upper ? 10 : 710))
                        }
                        function seatInset(upper) {
                            // 手牌很多时只缩小牌间距，保留左右居中和场边昵称。
                            return window.spectating ? Math.min(width*0.36, seatEdge(upper)+172) : 20
                        }
                        readonly property point boxAnchor:{
                            const y=practiceStorage.y+practiceStorage.height/2
                            return Qt.point(width/2,duelField.y+duelField.projectedHeight*y/720*duelField.depthScale(y)*duelStage.sceneScale)
                        }
                        readonly property real targetScale:practiceDeckPicker.openTableScale/(duelStage.sceneScale*duelField.depthScale(practiceStorage.y + practiceStorage.height / 2))
                        // 以当前窗口反算首页端点，局内调整窗口后返回也能对齐。首页四边各留 12。
                        readonly property real homeUi: Theme.windowScale(window.width,window.height,Theme.homeSizes)
                        readonly property real homeHeight: Math.round(window.height/homeUi)-24
                        readonly property real homeWidth: Math.round(window.width/homeUi)-24
                        readonly property real homeScene: duelStage.homeScaleFor(homeWidth,homeHeight)
                        readonly property real homeScale: homeUi*homeScene
                        // 盒身沿桌面向玩家移动 20，抵消出光点在 20° 透视下的纵向位移。
                        readonly property real homeLift: homeProjection.sourceDepth(practiceStorage.fieldY)-homeProjection.sourceDepth(480)
                        readonly property real homeCenterY: homeUi*(12+Math.round((homeHeight+duelStage.topSpace(homeHeight))/2)-homeLift*homeScene)
                        readonly property real blend: window.preparingPractice ? 0 : 1 - homeTransition.camera
                        scale: blend > 0 ? 1 + (homeScale / (window.uiScale * duelStage.sceneScale) - 1) * blend
                            : 1 + (targetScale-1)*practiceDeckPicker.zoom
                        onScaleChanged: if (window.preparingPractice && !practiceDeckPicker.visible)
                            Qt.callLater(practiceDeckPicker.updateProjection)
                        transform:Translate {
                            id: tableTranslation
                            y: tabletopRig.blend > 0
                                ? (tabletopRig.homeCenterY/window.uiScale - pileCounterLayer.stageOrigin.y - tabletopRig.y - tabletopRig.height/2) * tabletopRig.blend
                                : -(window.preparingPractice ? tabletopRig.homeLift*duelStage.sceneScale*(1-practiceDeckPicker.zoom) : 0)
                                  + practiceDeckPicker.zoom*(practiceDeckPicker.openCenterY-tabletopRig.y-tabletopRig.height/2-(tabletopRig.boxAnchor.y-tabletopRig.height/2)*tabletopRig.scale)
                        }
                        width: parent.width - 12; height: duelStage.sceneHeight * duelStage.sceneScale
                        anchors.centerIn: parent
                        anchors.horizontalCenterOffset: -duelStage.roomSpace / 2
                        // 只平移对局端点，保留首页相机以及双方手牌相对场地的位置。
                        anchors.verticalCenterOffset: duelStage.handTopSpace / 2 + (window.preparingPractice ? 37 * duelStage.roomSlide : -12)
                        FieldRow {
                            id: opponentHand; objectName: "opponentHandRow"
                            parent: window.practiceLayout ? practiceHands : tabletopRig
                            opacity: homeTransition.hands
                            transform: Translate { y: window.practiceLayout ? 0 : -48 * (1 - homeTransition.hands) }
                            visible: !window.preparingPractice
                            width: parent.width; height: duelStage.opponentHandSize * duelStage.sceneScale; z: 2
                            // 对齐逻辑平面 y=10 的场地外边缘，仅移动手牌，不改变场地布局。
                            y: (duelField.projectedHeight * 10 / 720 * duelField.depthScale(10) - 10) * duelStage.sceneScale
                            cards: window.scene.opponentHand || []
                            opponentHand: true
                            handCues:duelAnimations.handCues
                            activation:duelAnimations.handActivation
                            leftInset: window.videoRendering ? 0 : tabletopRig.seatInset(true)
                            rightInset: leftInset
                            movingInstances: duelAnimations.movingInstances
                            targetHints: duelAnimations.targetHints
                            interaction: duelInteraction
                            onCardActivated: (instance, anchor) => { client.activateCard(instance); duelInteraction.activateCard(instance, anchor) }
                        }
                        DuelField {
                            hintedZones: duelAnimations.hintedZones
                            impermanenceColumns: window.session.info.impermanenceColumns || 0
                            id: duelField
                            enabled: !intermission.idle
                            TapHandler {
                                enabled:window.session.replayMode
                                onTapped:replayKeys.forceActiveFocus()
                            }
                            tiltDegrees:20*(1-practiceDeckPicker.zoom)
                            objectName: "duelField"
                            width: parent.width; height: projectedHeight * duelStage.sceneScale
                            y: opponentHand.height - 10 * duelStage.sceneScale
                            scene: window.scene
                            chainLinks: window.chainLinks
                            markedLinks: chainStrip.visible ? chainStrip.active : []
                            homeMode: window.preparingPractice
                            homePileOpacity: 1 - duelStage.roomSlide * practiceDeckPicker.zoom
                            peekPileCounts: window.tabHeld && !homeMode && !window.videoRendering
                            // 实体桌面随进退场镜头逐渐透出背景。外观页直接预览对局设置。
                            fieldTransparency: sky.fieldTransparency * (sky.previewingField ? 1 : homeMode ? 0 : homeTransition.camera)
                            entryProgress: homeTransition.hands
                            duelCardOpacity: homeTransition.ease(0.32, 0.70)
                            interaction: duelInteraction
                            phase: window.preparingPractice ? 0 : window.session.info.phase || 0
                            turn: window.preparingPractice ? 0 : window.session.info.turn || 0
                            turnPlayer: window.session.info.turnPlayer ?? 0
                            phaseCovered: duelAnimations.phaseVisible
                            onPhasePointed: duelAnimations.dismissPhase()
                            gameNumber: window.session.info.gameNumber || 1
                            countdown.info: fieldStatus.info
                            countdown.playing: window.networkDuel && !window.session.observer && !window.session.reconnecting && !window.session.info.partnerPlaying
                                && fieldStatus.live && !window.preparingPractice && !window.videoRendering
                            live: client.liveMode && !window.preparingPractice && !intermission.idle
                            movingInstances: duelAnimations.movingInstances
                            fieldHints: duelAnimations.fieldHints
                            strikeLayer: counterSurface
                            attackMotion:duelAnimations.attackMotion
                            activationCues:duelAnimations.activationCues
                            pileShuffles:duelAnimations.pileShuffles
                            pileMoves:duelAnimations.pileMoves
                            revealedDeck:deckWave.instances
                            playbackRate:window.session.replayMode ? window.session.replaySpeed : 1
                            // 中央选卡时数字留在牌桌上，避免浮动计数层越过选卡条。镜头移动时同样跟随牌堆。
                            counterLayer: deckEditorDialog.visible || homeTransition.moving || duelInteraction.trayOpen || deckWave.active
                                || (duelStage.roomSlide > 0 && practiceDeckPicker.visible)
                                ? null : counterSurface
                            collectingPractice:duelAnimations.exitingPractice
                            collectionCounts:duelAnimations.collectionCounts
                            onCardActivated: (instance, anchor) => { client.activateCard(instance); duelInteraction.activateCard(instance, anchor) }
                        }
                        DeckStorageBox {
                            id:practiceStorage
                            objectName:"practiceChangeDeck"
                            parent:duelField.tableSurface
                            x:500-width/2;y:500;width:386;height:120;z:4
                            fieldX:x;fieldY:y
                            tiltDegrees:duelField.tiltDegrees
                            cameraDistance:duelField.cameraDistance
                            visible: window.preparingPractice || homeTransition.tuck < 1
                            opacity: homeTransition.moving ? 1 - homeTransition.ease(0.24, 0.48) : 1
                            transform: Translate {
                                y: homeTransition.moving ? 260 * homeTransition.tuck * homeTransition.tuck : 0
                                // 回程切回首页布局后，卡盒仍在移动，光源和盒盖遮挡要一起更新。
                                onYChanged: if (window.preparingPractice) Qt.callLater(practiceDeckPicker.updateProjection)
                            }
                            showTitleTip: !homeCardSearch.visible && !seriesDialog.visible && !mycardDialog.visible
                                && !sky.settingsOpen && !connectionDialog.visible && !replayLibrary.visible
                                && !legacyDialog.visible && !deckEditorDialog.visible && !practiceOpening.visible
                            deckName:client.deckEditor.title
                            locked:window.deckLocked
                            opening:practiceDeckPicker.lid
                            selectionEnabled:practiceDeckPicker.visible;files:practiceDeckPicker.files
                            interactionReady:practiceDeckPicker.opened
                            onPreviewRequested:file=>practiceDeckPicker.preview(file)
                            onPreviewCancelled:file=>practiceDeckPicker.cancelPreview(file)
                            onDeckChosen:file=>practiceDeckPicker.deckChosen(file)
                            enabled:window.deckAvailable
                            onClicked:if(!practiceDeckPicker.visible)practiceDeckPicker.open()
                        }
                        FieldRow {
                            id: ownHand
                            objectName: "ownHandRow"
                            parent: window.practiceLayout ? practiceHands : tabletopRig
                            opacity: homeTransition.hands
                            transform: Translate { y: window.practiceLayout ? 0 : 58 * (1 - homeTransition.hands) }
                            width: parent.width; height: duelStage.ownHandSize * duelStage.sceneScale; z: 2
                            y: duelField.y + duelField.height - 35 * duelStage.sceneScale
                            cards: window.scene.ownHand || []
                            leftInset: window.videoRendering ? 0 : window.replayLayout || window.spectating ? tabletopRig.seatInset(false) : duelStage.handControlSpace
                            rightInset: leftInset
                            handCues:duelAnimations.handCues
                            activation:duelAnimations.handActivation
                            selectedInstances: client.selectedInstances
                            selectionActive: client.selecting
                            interaction: duelInteraction
                            movingInstances: duelAnimations.movingInstances
                            targetHints: duelAnimations.targetHints
                            onCardActivated: (instance, anchor) => { client.activateCard(instance); duelInteraction.activateCard(instance, anchor) }
                        }
                        Repeater {
                            model: window.spectating && !window.videoRendering && window.session.info.started ? 2 : 0
                            delegate: Item {
                                id: seat
                                required property int index
                                readonly property bool upper: index === 1
                                readonly property var hand: upper ? opponentHand : ownHand
                                readonly property color ink: upper ? Theme.opponent : Theme.own
                                readonly property var info: window.session.info
                                readonly property bool current: info.started && info.turn>0 && info.turnPlayer===index
                                readonly property real space: hand.firstX(hand.cards.length)-x-12
                                readonly property real lowerEdge: Math.min(hand.y+hand.height-4, spectatorControls.y-tabletopRig.y-4)
                                readonly property bool tight: !upper && lowerEdge-hand.y < 48
                                objectName: "spectatorName-" + index
                                x: tabletopRig.seatEdge(upper)
                                width: Math.max(0, Math.min(space, 280))
                                height: tight ? 31 : 44
                                y: upper ? hand.y + hand.height - height - 10 : lowerEdge-height-4
                                visible: width>72
                                opacity: homeTransition.hands; z: 3
                                Rectangle {
                                    anchors.fill: parent
                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: 0; color: Qt.tint("#eb0a152c", Qt.alpha(seat.ink,seat.current?0.23:0.13)) }
                                        GradientStop { position: 0.5; color: "#b00a152c" }
                                        GradientStop { position: 1; color: "transparent" }
                                    }
                                }
                                Rectangle {
                                    width: 3; height: parent.height; color: seat.ink
                                }
                                Rectangle {
                                    anchors.bottom: parent.bottom; width: parent.width; height: 1
                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: 0; color: seat.ink }
                                        GradientStop { position: 1; color: "transparent" }
                                    }
                                }
                                Text {
                                    id: order
                                    objectName: "spectatorOrder-" + seat.index
                                    anchors.left: parent.left; anchors.leftMargin: 14
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: seat.info.firstPlayer===seat.index ? "先攻" : "后攻"
                                    visible: seat.width>155 && seat.info.started
                                    color: seat.ink; font.pixelSize: seat.tight ? 14 : 16; font.weight: Font.DemiBold
                                }
                                Text {
                                    id: caption
                                    objectName: "spectatorNickname-" + seat.index
                                    x: order.visible ? order.x+order.width+14 : 13
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: (seat.upper ? seat.info.opponentName : seat.info.ownName) || (seat.upper ? "上方" : "下方")
                                    textFormat: Text.PlainText; elide: Text.ElideRight
                                    color: "#f6faff"; style: Text.Outline; styleColor: "#960a1021"
                                    font.family: "Microsoft YaHei UI"; font.pixelSize: seat.tight ? 18 : 22; font.weight: Font.DemiBold
                                    width: Math.max(0,seat.width-x-12)
                                }
                            }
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
                            // 实战由场边光带和左下角时点提示，离线选卡体验仍保留引导。
                            message: !client.liveMode && client.selecting ? "请选择手牌" : ""
                            attention: !client.liveMode || window.session.request.serial !== undefined
                            suppressed: sky.settingsOpen || duelAnimations.presentationBusy || duelInteraction.promptOpen || responseDialog.visible
                                || connectionDialog.visible || surrenderDialog.visible || duelLogDialog.visible || homeCardSearch.visible || seriesDialog.visible || exitDialog.visible
                        }
                        TimingControls {
                            opacity: homeTransition.hands
                            id: handTimingControls
                            objectName: "handTimingControls"
                            parent: duelStage
                            handDock: true
                            shuffleOption: duelInteraction.shuffleOption
                            onShuffleRequested: (index, serial) => duelInteraction.send(index, serial)
                            width: Math.min(duelStage.handControlSpace - 16, 176 * duelStage.handControlScale)
                            anchors.right: parent.right
                            anchors.rightMargin: Math.min(12, (duelStage.handControlSpace - width) / 2)
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: Theme.handDockInset
                            spacing: Math.max(5, 8 * duelStage.buttonScale)
                            buttonHeight: Math.min(42 * duelStage.buttonScale, (duelStage.handControlSpace - 16 - (buttonCount-1)*spacing)/buttonCount)
                            textSize: Math.round(12.7 * unit)
                            z: 5
                            visible: !window.session.takeoverMode && !intermission.idle && !duelAnimations.collectingSide && !window.preparingPractice && !window.replayLayout && (!client.liveMode || !window.session.observer) && (client.liveMode || client.cardCount > 0)
                            enabled: !client.liveMode || window.session.inDuel
                        }
                    }
                    WaitHeading {
                        id: sideWaiting
                        objectName: "sideWaiting"
                        parent: responseDock; z: 8
                        cards: true
                        scale: window.sizes.cue/100
                        title: intermission.orderRequested ? "等待下一局开始" : "等待对手更换备牌"
                        // 服务器单独认可我方牌表时已发 DUEL_START，双方仍可处于局间，直到 MSG_START。
                        visible: intermission.idle && (window.session.sideSubmitted || window.session.inDuel)
                            && !deckEditorDialog.visible && !duelInteraction.promptRequested
                            && !openingDuel.visible && !responseDialog.visible && !duelAnimations.presentationBusy
                        anchors.centerIn: parent
                    }
                }
                Item {
                    id:reserve
                    objectName: "centerOverlay"
                    parent: promptStage
                    z: 24
                    opacity: homeTransition.panels
                    visible: !window.preparingPractice && !window.videoRendering
                    width: Math.max(0, parent.width - 32)
                    height: duelInteraction.pileView.mainDeck ? Math.max(180,duelInteraction.pileView.deckHeight)
                        : Math.max(duelInteraction.trayBaseHeight, duelInteraction.pileView.opened
                            ? duelInteraction.pileView.layoutHeight : duelInteraction.gallery.layoutHeight)
                    x: (parent.width-width)/2
                    y: duelInteraction.cueCenter.y-height/2
                    AstralGlass {
                        visible: duelInteraction.trayOpen && !deckWave.choosing
                        anchors.fill: parent
                        floating: true
                        tintOpacity: 0.88
                    }
                    Item {
                        id: responseDock
                        objectName: "responseDock"
                        // 确认退出时，避免两层提示的文字和按钮重叠透出。
                        opacity: exitDialog.visible || surrenderDialog.visible ? 0 : 1
                        // 询问接替阶段播报，查看卡堆时完整让出可用宽度。
                        readonly property real actionWidth: responseDialog.docked && responseDialog.visible ? responseDialog.width
                            : sideWaiting.visible ? Math.ceil(sideWaiting.width*sideWaiting.scale)
                            : duelInteraction.responseWidth
                        width: duelInteraction.trayOpen ? 0 : actionWidth || duelAnimations.noticeWidth
                        height: parent.height
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                    ChainMarkers {
                        id: chainStrip
                        objectName: "chainMarkers"
                        parent: duelStage
                        anchors.fill: parent
                        visible: !window.videoRendering && !window.preparingPractice && !intermission.idle
                        z: 15
                        links: window.chainLinks
                        field: duelField
                        hand: ownHand
                        otherHand: opponentHand
                        playbackRate:window.session.replayMode ? window.session.replaySpeed : 1
                        // 悬停优先。移开时重新读取当前环，不能补播已经结束的发动。
                        onHoveredNumberChanged: if (!hoveredNumber) resumeChain.restart()
                        readonly property string previewKey: !duelInteraction.readingPile && !window.readingCard && !readingPanel.hovered
                            && !resumeChain.running && !hoveredNumber && previewLink?.code
                            && !previewLink.solved && !previewLink.negated
                            ? [previewLink.number, previewLink.instance, previewLink.code, previewLink.description, !!previewLink.resolving].join("/") : ""
                        function followEffect() {
                            if (previewKey) client.inspectEffect(previewLink)
                        }
                        onPreviewKeyChanged: Qt.callLater(followEffect)
                    }
                }
            }
            // 进场时两套布局的缩放和边距不同，聊天随镜头从房间栏收至记分牌下方。
            Item {
                id: chatHandoff
                visible: window.networkDuel && homeTransition.entering && !window.videoRendering
                z: 9
                readonly property real ratio: tabletopRig.homeUi / window.uiScale
                readonly property real progress: homeTransition.camera
                function blend(home, duel) { return home * ratio * (1 - progress) + duel * progress }
                function inset(margin) {
                    const frame = workspaceLayout.frameInset
                    return blend(frame + margin, frame) - frame
                }
                anchors.right: parent.right; anchors.bottom: parent.bottom
                anchors.rightMargin: inset(roomRail.anchors.rightMargin + roomRail.chatArea.x)
                anchors.bottomMargin: inset(roomRail.bottomInset + roomRail.height - roomRail.chatArea.y - roomRail.chatArea.height)
                width: blend(roomRail.chatArea.width, communication.width)
                height: blend(roomRail.chatArea.height, communication.height)
                AstralGlass { anchors.fill: parent; opacity: 1 - homeTransition.panels; z: -1 }
            }
            Item {
                id: activityPanel
                objectName: "activityPanel"
                anchors.right: parent.right
                anchors.top: parent.top
                // 成片右栏按 316 个设计像素排版，超采样和降档时保持相同的字号比例。
                transformOrigin: Item.TopRight
                scale: window.videoRendering ? window.sidePanelWidth / 316 : 1
                width: window.sidePanelWidth / scale
                height: parent.height / scale
                visible: !window.preparingPractice
                readonly property bool showSideCards: intermission.idle
                opacity: homeTransition.panels
                AstralGlass {
                    objectName: "activityGlass"
                    tintOpacity: sky.sidebarOpacity
                    anchors.fill: parent
                    visible: !activityPanel.showSideCards
                    z: -1
                }
                ColumnLayout {
                    visible: !activityPanel.showSideCards
                    anchors.top: parent.top; anchors.topMargin: fieldStatus.y + fieldStatus.height + 10
                    anchors.bottom: communication.top; anchors.bottomMargin: 10
                    width: parent.width
                    spacing: 6
                    ColumnLayout {
                        objectName: "duelInformationPanel"
                        visible: !client.liveMode && !window.replayLayout
                        Layout.fillWidth: true
                        Layout.fillHeight: false
                        Layout.maximumHeight: implicitHeight
                        spacing: 3
                        RowLayout {
                            objectName: "duelActionRow"
                            parent: duelStage
                            visible: !window.preparingPractice && (client.liveMode || window.replayLayout)
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 8
                            height: 32
                            width: Math.min(implicitWidth, Math.max(0, duelStage.width - 36))
                            z: 6
                            spacing: 4
                            Label {
                                objectName: "duelStatusText"
                                visible: text.length > 0
                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                readonly property string failure: client.error || client.engine.error
                                    || (window.session.inDuel || window.session.replayMode ? window.session.error : "")
                                text: failure
                                color: Theme.error
                                textFormat: Text.PlainText; font.pixelSize: 12
                                elide: Text.ElideRight; maximumLineCount: 1
                                HoverHandler { id: statusHover }
                                ToolTip.visible: truncated && statusHover.hovered
                                ToolTip.text: text
                            }
                        }
                        Label { visible: !client.liveMode && !client.homeMode; text: client.liveMode ? window.session.status : client.selecting ? "选择手牌  ·  " + client.selectedCount + " / 2" : "选卡交互"; color: Theme.own; font.weight: Font.DemiBold }
                        Label {
                            Layout.fillWidth: true
                            visible: !client.liveMode && !client.homeMode
                            text: client.error || client.engine.error || client.feedback
                            maximumLineCount: 1; elide: Text.ElideRight
                            wrapMode: Text.Wrap
                            color: Theme.secondary
                            font.pixelSize: 12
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
                    DuelHistory {
                        objectName: "duelHistory"
                        spectating: window.spectating
                        readOnly: window.videoRendering
                        Layout.fillWidth: true; Layout.fillHeight: true
                        messages: window.session.historyGroups
                        onExpand: duelLogDialog.open()
                    }
                    Item {
                        id: replayChat
                        objectName: "replayChat"
                        visible: window.replayLayout && replayControls.availableChat && !window.videoRendering
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(210,activityPanel.height*0.22)
                    }
                }
                Rectangle {
                    visible: activityPanel.showSideCards
                    width: parent.width
                    anchors.top: parent.top
                    anchors.bottom: communication.top; anchors.bottomMargin: 10
                    color: Theme.surface(window)
                    radius: Theme.glassRadius
                    ColumnLayout {
                        id: opponent
                        objectName: "sideOpponent"
                        x: 10; y: 10
                        width: parent.width - 20
                        readonly property real availableHeight: parent.height - 20
                        height: Math.min(availableHeight, implicitHeight)
                        spacing: 10
                        readonly property var codes: visible ? window.session.matchOpponentCards : []
                        readonly property var groups: {
                            const result={main:[],extra:[],other:[]}
                            if(!codes.length)return result
                            for(const code of client.deckEditor.sortedCodes(codes)) {
                                const card=client.cardInfo(code)
                                // 按原始卡种归组。衍生物和未收录卡不能据出现区域推断牌组归属。
                                if(!card.type || (card.type&0x4000)) result.other.push(code)
                                else if(Theme.extraDeckType(card)) result.extra.push(code)
                                else result.main.push(code)
                            }
                            return result
                        }
                        readonly property int ownCardWidth: visible
                            ? deckEditorDialog.sideTileWidth(duelStage.width, duelStage.height) : 0
                        // 各组共用列数，先试能全部放下的大卡。预留标题、空行和组间距，聊天不让位。
                        readonly property int cardColumns: {
                            for (const count of [2, 3]) {
                                const tile = publicMain.tileWidthFor(width, count)
                                if (tile > ownCardWidth) continue
                                const other = publicOther.requiredHeight(count, tile)
                                const needed = publicMain.requiredHeight(count, tile)
                                    + publicExtra.requiredHeight(count, tile) + spacing
                                    + (other ? other + spacing : 0)
                                if (needed <= availableHeight) return count
                            }
                            return 4
                        }
                        component OpponentSection: PublicCardGrid {
                            columns: opponent.cardColumns
                            maximumCardWidth: opponent.ownCardWidth
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.minimumHeight: Math.min(implicitHeight,132)
                            Layout.maximumHeight: implicitHeight
                            siding: true
                            onSeriesRequested: name => seriesDialog.lookup(name,selectedCode)
                        }
                        OpponentSection {
                            id: publicMain
                            objectName: "sideOpponentMain"
                            title: "对方 · 主卡组"
                            reservedRows: 2
                            codes: opponent.groups.main
                        }
                        OpponentSection {
                            id: publicExtra
                            objectName: "sideOpponentExtra"
                            title: "对方 · 额外卡组"
                            reservedRows: 1
                            codes: opponent.groups.extra
                        }
                        OpponentSection {
                            id: publicOther
                            objectName: "sideOpponentOther"
                            title: "对方 · 其他"
                            codes: opponent.groups.other
                        }
                    }
                }
                Item {
                    id: communication
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: window.videoRendering ? (window.session.hasReplayChat ? parent.height*0.36 : 0)
                        : window.practiceLayout ? practiceControls.implicitHeight
                        : window.replayLayout ? Math.max(292, Math.min(316, parent.height*0.32))
                        : parent.height*0.28
                    ReplayPanel {
                        id: replayControls
                        objectName: "replayPanel"
                        anchors.fill: parent
                        visible: window.replayLayout && !window.videoRendering
                        engine: client.engine
                        exporter: window.videoExport
                        scoreboard: fieldStatus
                        chatPanel: duelChat
                        session: window.session
                    }
                    PracticePanel {
                        id: practiceControls
                        width: parent.width
                        visible: window.practiceLayout
                        blocked: window.closingPractice || duelAnimations.presentationBusy
                        onSaveRequested: replayDialog.show(true)
                        interaction: duelInteraction
                        hand: window.scene.opponentHand || []
                        onExitRequested: window.exitPractice()
                    }
                    ChatPanel {
                        id: duelChat
                        objectName: "chatPanel"
                        videoObservers: window.videoRendering ? window.videoObservers : null
                        // 只切换挂载位置，进场时保留消息、滚动位置和输入草稿。
                        parent: replayChat.visible ? replayChat
                            : window.inRoom ? roomRail.chatArea : chatHandoff.visible ? chatHandoff : communication
                        tagPortraits: window.session.active && window.session.info.tag ? fieldStatus.portraitSources : null
                        tagCache: fieldStatus.replayCache
                        avatarLookupEnabled: window.avatarLookupEnabled && !window.videoRendering
                        ownAvatar: fieldStatus.ownAvatar
                        opponentAvatar: fieldStatus.opponentAvatar
                        anchors.fill: parent
                        visible: window.videoRendering ? window.session.hasReplayChat
                            : replayChat.visible || (!window.replayLayout && !window.practiceLayout)
                        contentScale: window.videoRendering ? 1 : window.inRoom ? 1.08 : chatHandoff.visible
                            ? chatHandoff.blend(1.08, window.sizes.chat / 100) : window.sizes.chat / 100
                        session: window.session
                    }
                }
            }
        }

    }

    DeckReveal {
        id: deckWave
        objectName: "deckReveal"
        anchors.fill: parent
        z: duelAnimations.z-1
        controller: duelInteraction
        locate: duelAnimations.locate
        unit: duelStage.sceneScale
    }
    DuelAnimations {
        id: duelAnimations; objectName: "duelAnimations"
        workQueue: window.frameWorkQueue
        deckReveal: deckWave
        attackDeclaration: window.session.active && !intermission.idle ? window.session.info.attackDeclaration || null : null
        entryProgress: homeTransition.retracting ? 0 : homeTransition.entryProgress
        opacity: homeTransition.hands
        anchors.fill: parent; z: 50
        presentationCenter: workspace.fieldCenter
        lifeBusy: fieldStatus.lifeBusy
        inputRequest: !window.session.replayMode && !window.session.observer && !window.session.practiceMode
            && !window.session.request.localOnly ? window.session.request : null
        noticeHost: null
        centerOccupied: sky.settingsOpen || duelInteraction.promptOpen || duelInteraction.promptRequested || responseDialog.visible || sideWaiting.visible
            || duelResult.visible || surrenderDialog.visible || duelLogDialog.visible || homeCardSearch.visible || seriesDialog.visible
        phaseUnit: duelInteraction.cellWidth / 92
        onPracticeCollected:homeTransition.finishPractice()
        onSideCollected:{
            // 换备时若离房，回程镜头也从已经收好的牌桌开始。
            homeTransition.displayedScene=intermission.openingScene
            intermission.idle=true
            if(window.session.siding && !window.session.sideSubmitted)deckEditorDialog.open()
        }
        // 动画结束时落地帧尚未交给窗口。等这一帧显示后再让消息队列刷新场面。
        // 录像和离屏导出由各自的播放时钟推进。
        // 只等需要看清的演出。发牌、LP 滚动等不会延长等待，实际交帧后才接续询问。
        readonly property bool liveTable: window.session.inDuel && !window.session.replayMode && !window.session.observer
        readonly property var localDisplay: liveTable ? {
            cards: flights.filter(f=>(f.motion==="highlight" && !f.randomSelection)
                || (f.motion==="localCue" && f.style==="negate")).map(f=>f.instance),
            zones: !!hintedZones, own: fieldStatus.ownLifeRead, other: fieldStatus.otherLifeRead
        } : null
        onLocalDisplayChanged: window.session.setLocalDisplay(localDisplay?.cards || [],!!localDisplay?.zones,
            localDisplay?.own || 0,localDisplay?.other || 0)
        readonly property string tableDisplay: {
            if(!liveTable)return ""
            if(deckWave.reading)return "deck"
            if(deckWave.collecting)return "collect"
            if(resolvingChain)return "chain"
            if(diceFlights.length)return "dice"
            if(gestureResult)return "gesture"
            if(targetHints.length)return "target"
            if(flights.some(f=>f.randomSelection))return "random"
            if(flights.some(f=>f.motion==="reveal" || f.motion==="showCard"))return "card"
            if(tableBanner.playing && tableBanner.resultKind)return tableBanner.opening ? "opening" : "result"
            if(tableBanner.playing && tableBanner.phase)return "phase"
            if(deckWave.active && !deckWave.choosing)return "deckReady"
            return activationCues.length ? "source" : ""
        }
        property bool pendingDisplayFrame: false
        onTableDisplayChanged: {
            pendingDisplayFrame=!tableDisplay && window.session.inDuel && window.visible
                && window.visibility!==Window.Minimized
            if(!pendingDisplayFrame)
                window.session.setTableDisplay(tableDisplay)
        }
        function finishDisplayFrame() {
            if(!pendingDisplayFrame)return
            pendingDisplayFrame=false
            window.session.setTableDisplay("")
        }
        Connections {
            target: duelAnimations.pendingDisplayFrame ? window : null
            function onFrameSwapped() { duelAnimations.finishDisplayFrame() }
            function onVisibilityChanged() {
                if(!window.visible || window.visibility===Window.Minimized)duelAnimations.finishDisplayFrame()
            }
        }
        // 窗口被遮挡时可能不交帧。只在动画已经结束后兜底。
        Timer { running: duelAnimations.pendingDisplayFrame; interval: 150; onTriggered: duelAnimations.finishDisplayFrame() }
        property bool pendingLandingFrame: false
        onTransitionBusyChanged: {
            pendingLandingFrame = !transitionBusy && window.session.inDuel && !window.session.replayMode
            if (!pendingLandingFrame) window.session.setAnimationBusy(transitionBusy)
        }
        Connections {
            target: duelAnimations.pendingLandingFrame ? window : null
            function onFrameSwapped() {
                if (!duelAnimations.pendingLandingFrame) return
                duelAnimations.pendingLandingFrame = false
                window.session.setAnimationBusy(false)
            }
        }
        locate: (location, motion) => {
            if(location.location!==2)return duelField.pointFor(location,duelAnimations)
            // 直击事件用受击方手牌区代表玩家，不能按手牌序号取第一张牌。
            if(motion==="attack") {
                const table=duelField.tableSurface
                // 手牌占住了一小段桌沿。前缘只越过固定的交界线少许，落点不随手牌数量和悬停移动。
                const y=location.player ? 6 : table.height-26
                const edge=table.mapToItem(duelAnimations,table.width/2,y)
                const pose=Geometry.rectangle(edge.x,edge.y,0,0,0)
                pose.slot={x:table.width/2,y}
                return pose
            }
            return (location.player===0 ? ownHand : opponentHand).pointFor(location.sequence,duelAnimations,location.count)
        }
        Item {
            id:pileCounterLayer;objectName:"pileCounterLayer";clip:duelStage.clip
            opacity: tabletopRig.opacity
            z:duelAnimations.collecting ? 20 : -2
            readonly property point stageOrigin:{
                // 计数层和牌桌共用 workspace 的缩放。直接用各级布局的位移计算裁切原点，
                // 让左右栏改变位置时也能更新，不依赖编译器可能省略的无用属性读取。
                let left=0, top=0
                for(let node=duelStage;node && node!==workspace;node=node.parent) {
                    left+=node.x
                    top+=node.y
                }
                return Qt.point(left,top)
            }
            x:stageOrigin.x;y:stageOrigin.y;width:duelStage.width;height:duelStage.height
            // 计数层与牌桌同步裁切，计数平面跟随相机居中、开盒平移和缩放。
            Item {
                x:tabletopRig.x; y:tabletopRig.y
                width:tabletopRig.width; height:tabletopRig.height
                scale:tabletopRig.scale
                transform:Translate {y:tableTranslation.y}
                Item {
                    id: counterSurface
                    x:duelField.x; y:duelField.y
                    width:duelField.width; height:duelField.height
                }
            }
        }
        Connections {
            target: window.session
            function onRequestChanged() { fieldStatus.endLifeSeries() }
            function onAnimationRequested(event) {
                if (window.closingPractice) return
                if(event.kind!=="life")fieldStatus.endLifeSeries()
                if(event.style==="result")fieldStatus.resetLife()
                if(event.kind==="openingRps") {
                    openingDuel.reveal(event)
                    return
                }
                // 分享视频只在真正结束对局时短暂显示胜负，不把底栏播报移到牌桌中央。
                if (window.videoRendering && event.kind==="banner" && !(event.resetOverlays && window.session.info.finished))return
                if (event.kind === "life" || event.kind === "lifeSet") fieldStatus.playLife(event)
                else {
                    duelAnimations.play(event)
                }
            }
            function resetPresentation() {
                window.pinnedDetail=null
                fieldStatus.resetLife()
                duelAnimations.clear()
                if (openingDuel.effectPending) openingDuel.reset()
            }
            function onChanged() {
                if (!window.session.active) {
                    window.closingPractice = false
                    resetPresentation()
                }
            }
            function onTakeoverViewChanged() { client.hoveredInstance=0; resetPresentation() }
            function onReplayReset() {
                // leave 先发重置信号再清 active。留给退场动画读取已走的行程。
                if (homeTransition.entering) Qt.callLater(homeTransition.finishReset)
                // 跳转或离开对局会重建卡片，旧委托销毁时未必收到鼠标移出。
                client.hoveredInstance = 0
                resetPresentation()
            }
        }
    }
    CardReferenceDialog {
        id: cardReference
        presentationCenter: workspace.dialogCenter
    }
    WatchList {
        id:watchList
        presentationCenter:workspace.dialogCenter
        onSelected: game=>window.watchGame(game)
    }
    MyCardDialog {
        id:mycardDialog;presentationCenter:workspace.dialogCenter;avatarLookupEnabled:window.avatarLookupEnabled
    }
    ConnectionDialog { id: connectionDialog; presentationCenter: workspace.dialogCenter }
    AnimatedDialog {
        id:soundSettings;objectName:"soundSettings"
        presentationCenter:workspace.dialogCenter;title:"音效方案"
        width:466;height:270;modal:true
        ColumnLayout {
            anchors.fill:parent;spacing:10
            RowLayout {
                Layout.fillWidth:true
                Repeater {
                    model:[["original","原版"],["voice","个人配音"],["star","个人配音＋星海"]]
                    UiButton {
                        required property var modelData
                        objectName:"soundMode-"+modelData[0];text:modelData[1]
                        Layout.fillWidth:true;Layout.preferredHeight:38
                        checked:client.soundMode===modelData[0]
                        enabled:modelData[0]==="original" || (modelData[0]==="voice"?client.hasVoice:client.hasStar)
                        onClicked:client.soundMode=modelData[0]
                    }
                }
            }
            Label {
                Layout.fillWidth:true;color:Theme.muted;wrapMode:Text.Wrap
                text:!client.hasVoice?"尚未安装本地配音包。":client.soundMode==="star"?
                     "通常召唤、效果发动和无效叠加星海音效，其余使用个人配音。":
                     client.soundMode==="voice"?"使用本机配音，缺少的动作沿用原版。":"使用原版音效，保留已安装的个人配音。"
            }
            RowLayout {
                Label {text:"试听";color:Theme.text}
                Repeater {
                    model:[["summon","通常召唤"],["activate","效果发动"],["negate","无效"]]
                    IconAction {
                        required property var modelData
                        objectName:"preview-"+modelData[0];text:modelData[1]
                        symbol: "play"; iconSize: 15; caption: true
                        Layout.fillWidth:true;onClicked:client.playUiSound(modelData[0])
                    }
                }
            }
            IconAction {objectName:"soundDone";symbol:"close";parent:soundSettings.header;anchors.right:parent.right;anchors.rightMargin:8;y:5;text:"关闭";onClicked:soundSettings.close()}
        }
    }
    AnimatedDialog {
        id: duelLogDialog; objectName: "duelLogDialog"
        presentationCenter: workspace.dialogCenter; title: "对局记录"
        width: Math.min(680, workspace.width - 64); height: Math.min(570, workspace.height - 80)
        modal: true
        ColumnLayout {
            anchors.fill: parent; spacing: 8
            RowLayout {
                id: turns
                objectName: "logTurnPicker"
                Layout.fillWidth: true
                spacing: 6
                visible: count>1
                readonly property int count: model.length
                readonly property var model: {
                    const list=[]
                    if(duelLogDialog.visible)duelLogList.journal.forEach((entry,index)=>{
                        if(entry.kind==="turn")list.push({game:entry.game,turn:entry.turn,index})
                    })
                    return list
                }
                readonly property bool multiGame: count>1 && model[0].game!==model[count-1].game
                // 每组最多十回合，常见短局直接点数字。长局翻页只浏览编号，不移动记录。
                property int page: 0
                property int selected: -1
                readonly property int lastPage: Math.max(0,Math.ceil(count/10)-1)
                function followReading() {
                    const top=duelLogList.readingIndex
                    let i=model.length-1
                    if(top>=0)while(i>0 && model[i].index>top)--i
                    selected=i
                    page=Math.max(0,Math.floor(i/10))
                }
                onModelChanged: followReading()
                signal activated(int index)
                onActivated: index => {
                    if(!model[index])return
                    selected=index
                    page=Math.floor(index/10)
                    const start=model[index].index
                    if(index===model.length-1) {
                        // 末回合能整段显示时直接贴底，避免变高行跳转使用估算的滚动范围。
                        duelLogList.showLatest()
                        const first=duelLogList.itemAtIndex(start)
                        if(first && first.y>=duelLogList.contentY)return
                    }
                    duelLogList.positionViewAtIndex(start,ListView.Beginning)
                    duelLogList.savePosition()
                }
                Label { text:"回合";color:Theme.secondary; font.pixelSize:14; Layout.rightMargin:6 }
                IconAction {
                    objectName:"previousTurnPage";visible:turns.lastPage>0
                    symbol:"back";text:"前十回合";enabled:turns.page>0
                    onClicked:--turns.page
                }
                Repeater {
                    model: Math.max(0,Math.min(10,turns.count-10*turns.page))
                    AbstractButton {
                        id: turnButton
                        required property int index
                        readonly property int targetIndex: turns.page*10+index
                        readonly property var modelData: turns.model[targetIndex] || ({game:1,turn:0})
                        objectName: "logTurn-"+(targetIndex+1)
                        text: (turns.multiGame ? modelData.game+"·" : "")+modelData.turn
                        Accessible.name:"第 "+modelData.game+" 局，第 "+modelData.turn+" 回合"
                        hoverEnabled:true
                        Layout.preferredWidth:turns.multiGame ? 45 : 40
                        Layout.preferredHeight:32
                        checked: turns.selected===targetIndex
                        contentItem: Text {
                            text:turnButton.text
                            horizontalAlignment:Text.AlignHCenter
                            verticalAlignment:Text.AlignVCenter
                            font.pixelSize:turns.multiGame ? 14 : 16
                            font.weight:turnButton.checked ? Font.Bold : Font.Medium
                            color:turnButton.checked ? Theme.own : turnButton.hovered ? Theme.text : Theme.secondary
                        }
                        background: GlassAction { control: turnButton }
                        onClicked:turns.activated(targetIndex)
                    }
                }
                IconAction {
                    objectName:"nextTurnPage";visible:turns.lastPage>0
                    symbol:"forward";text:"后十回合";enabled:turns.page<turns.lastPage
                    onClicked:++turns.page
                }
                Item { Layout.fillWidth:true }
            }
            HistoryList {
                id: duelLogList; objectName: "duelLogList"
                onMovementEnded: Qt.callLater(turns.followReading)
                Layout.fillWidth: true; Layout.fillHeight: true
                journal: duelLogDialog.visible ? window.session.duelHistory : []
                delegate: HistoryEntry { expanded: true; spectating: window.spectating }
                Label { anchors.centerIn: parent; visible: duelLogList.count===0; text: "暂无记录"; color: Theme.muted }
            }
        }
        IconAction {
            parent: duelLogDialog.header; anchors.right: parent.right; anchors.rightMargin: 7
            anchors.verticalCenter: parent.verticalCenter
            objectName: "duelLogCloseButton"; symbol: "close"; text: "关闭"; onClicked: duelLogDialog.close()
        }
        IconAction {
            parent: duelLogDialog.header
            anchors.right: parent.right; anchors.rightMargin: 42
            anchors.verticalCenter: parent.verticalCenter
            symbol: "latest"; text: "回到最新记录"; visible: !duelLogList.atYEnd && duelLogList.count>0
            onClicked: {duelLogList.showLatest(); turns.followReading()}
        }
        onOpened: duelLogList.showLatest()
    }
    ReplayLibrary {
        id: replayLibrary
        clientUpdater: window.clientUpdater
        canReviewClientUpdate: workspace.clientUpdateSafe && !sky.settingsOpen
        exporter: window.videoExport
        onResourcesRequested:sky.configureResources()
        onClosed:if(window.session.replayMode)replayKeys.forceActiveFocus()
        readonly property bool returning: restorePlayback && !window.session.active && !homeTransition.moving && !client.engine.busy && !visible
        onReturningChanged:if(returning)Qt.callLater(function(){if(returning)open()})
        presentationCenter: workspace.dialogCenter
        onSaveRequested: replayDialog.show(false)
        onDeckRequested: deckEditorDialog.open()
    }
    Connections {
        target: client
        function onLibraryWarning(message) { libraryWarningText.text=message; libraryWarning.open() }
    }
    AnimatedDialog {
        id: libraryWarning; presentationCenter: workspace.dialogCenter; modal: true; width: 450; title: "未能保存本地副本"
        objectName: "libraryWarning"
        ColumnLayout {
            anchors.fill: parent; spacing: 18
            Label { id: libraryWarningText; Layout.fillWidth: true; textFormat: Text.PlainText; color: Theme.text; wrapMode: Text.Wrap }
            UiButton { Layout.alignment: Qt.AlignRight; text: "确定"; primary: true; implicitWidth: 88; onClicked: libraryWarning.accept() }
        }
    }
    // 全屏组卡保持原有倍率。投影展开期间首页本身不变焦，局间换备仍嵌在牌桌内。
    Item {
        id: editorLayer
        z: 110
        transformOrigin: Item.TopLeft
        scale: Math.min(workspace.width / 1280, workspace.height / 940)
        width: workspace.width / scale
        height: workspace.height / scale
        // 展开、收起时首页仍在绘制，只拦截输入，避免整棵牌桌控件树反复切换 enabled。
        MouseArea {
            anchors.fill: parent
            visible: workspaceLayout.coveredByEditor && workspaceLayout.visible
            hoverEnabled: true
            acceptedButtons: Qt.AllButtons
            onWheel: wheel => wheel.accepted = true
        }
    }
    DeckEditorDialog {
        id: deckEditorDialog
        homeIdle: workspace.resourceHomeIdle && !homeProjection.loading && !window.clientPhase
            && !window.resourcePhase && !window.offerEngine
        onSeriesRequested: (name, code) => seriesDialog.lookup(name, code)
        editor: window.rankDocument || replayLibrary.deckDocument || client.deckEditor
        rankName: window.rankEntry?.filename || ""
        replayTitle: window.rankEntry ? window.rankEntry.player+" · "+window.rankEntry.deck
            : replayLibrary.deckDocument ? replayLibrary.deckTitle : ""
        onClosed: {
            if (window.rankDocument) {
                window.rankDocument = null
                window.rankEntry = null
                homeLadder.resumeRanking()
            } else if (replayLibrary.deckDocument) replayLibrary.open()
        }
        parent: editor.siding ? duelStage : editorLayer
        z: editor.siding ? 30 : 110
    }
    PracticeOpeningDialog {
        id: practiceOpening
        anchors.centerIn: parent
        // 换备占满对局中栏，在首页按同一高度换算。
        readonly property real duelScale: Theme.windowScale(window.width, window.height, Theme.duelSizes)
        readonly property real duelHeight: window.height / duelScale
        height: Math.floor(Math.min(window.height-26, (duelHeight-24)*duelScale) / window.uiScale)
    }
    DeckBoxPicker {
        id:practiceDeckPicker;parent:duelStage;sourceBox:practiceStorage;projectionItem:homeProjection
        closeDuration: deckEditorDialog.fromProjection ? deckEditorDialog.expandDuration : boxDuration
        anchors.rightMargin: duelStage.roomSpace
        openWidthRatio: 0.76 - 0.11 * duelStage.roomSlide
        currentSections:client.deckEditor.sections
        allowNewDeck:!window.session.active
        onDeckChosen:file=>{practiceDeckPicker.close();deckEditorDialog.withSavedDraft(()=>client.deckEditor.open(file))}
        // 新建入口对当前卡组只做内存操作；当前卡组若有未保存修改，由组卡器同一套确认框先行询问，取消时不丢草稿。
        onNewDeckRequested:deckEditorDialog.withSavedDraft(()=>{
            practiceDeckPicker.close()
            deckEditorDialog.editor.clear()
            deckEditorDialog.open()
        })
    }

    AnimatedDialog {
        id: exitDialog; objectName: "exitDialog"; presentationCenter: workspace.dialogCenter; z: 3000
        confirmation: !window.exitDeck.hasUnsavedDraft && !window.session.unsavedReplayCount && !window.videoExport?.busy
        title: "退出游戏？"; width: confirmation && !window.unfinishedDuel ? 320 : 376
        modal: true; closePolicy: Popup.NoAutoClose
        ColumnLayout {
            width: parent.width; spacing: 16
            Label { horizontalAlignment: exitDialog.confirmation ? Text.AlignHCenter : Text.AlignLeft; text: "对局仍在进行，退出会断开连接。"; visible: window.unfinishedDuel; color: Theme.secondary; font.pixelSize: 15; Layout.fillWidth: true; wrapMode: Text.Wrap }
            Label { text: window.exitDeck === client.deckEditor ? "卡组有未保存的修改。"
                        : window.rankDocument ? (client.deckEditor.hasUnsavedDraft?"天梯卡组和当前卡组均有未保存的修改。":"天梯卡组有未保存的修改。")
                        : client.deckEditor.hasUnsavedDraft ? "录像卡组和当前卡组均有未保存的修改。" : "录像卡组有未保存的修改。"
                    visible: window.exitDeck.hasUnsavedDraft; color: Theme.text }
            Label { text: window.session.unsavedReplayCount+" 份录像尚未保存。"; visible: window.session.unsavedReplayCount>0; color: Theme.text }
            Label { text: "退出将取消正在导出的视频。"; visible: !!window.videoExport?.busy; color: Theme.error }
            Label { text: window.exitDeck.error; visible: !!text; color: Theme.error; Layout.fillWidth: true; wrapMode: Text.Wrap }
            Flow {
                Layout.fillWidth: true; spacing: 6
                visible: window.exitDeck.hasUnsavedDraft || window.session.unsavedReplayCount > 0
                UiButton {
                    objectName: "exitSaveDeck"
                    outlined: true
                    text: window.exitDeck === client.deckEditor ? "保存卡组" : window.rankDocument ? "保存天梯卡组" : "保存录像卡组"; visible: window.exitDeck.hasUnsavedDraft
                    onClicked: {
                        if(String(window.exitDeck.draftFile).length)window.exitDeck.saveDraft(window.exitDeck.draftFile)
                        else exitDeckSaveFile.open()
                    }
                }
                UiButton { objectName: "exitSaveReplay"; outlined: true; text: "保存录像"; visible: window.session.unsavedReplayCount>0; onClicked: replayDialog.show(false) }
            }
            ConfirmationActions {
                cancelName: "exitCancelButton"
                confirmEnabled: !window.closeBlocked
                confirmText: "退出"; confirmIcon: "exit-practice"
                onCanceled: exitDialog.close()
                onConfirmed: { window.exitApproved = true; window.close() }
            }
        }
    }
    FileDialog {
        id: exitDeckSaveFile; title: "保存卡组"; currentFolder:client.deckDirectory; fileMode: FileDialog.SaveFile; defaultSuffix: "ydk"; nameFilters: ["YGOPro 卡组 (*.ydk)"]
        onAccepted: window.exitDeck.saveDraft(selectedFile)
    }
    ReplaySaveDialog {
        id: replayDialog
        presentationCenter: workspace.dialogCenter
    }
    AnimatedDialog {
        confirmation: true
        id: surrenderDialog; objectName: "surrenderDialog"; presentationCenter: workspace.dialogCenter; width: 320; title: "确认投降？"
        modal: true; focus: true; closePolicy: Popup.CloseOnEscape
        ColumnLayout {
            width: parent.width; spacing: 16
            Label { Layout.alignment: Qt.AlignHCenter; text: window.session.info.tag ? "本回合内你和队友都同意才会投降。" : "投降将结束本局对战。"; color: Theme.secondary; font.pixelSize: 15 }
            ConfirmationActions {
                cancelName: "cancelSurrenderButton"; cancelText: "取消"
                confirmText: "投降"; confirmIcon: "surrender"
                confirmEnabled: fieldStatus.surrenderEnabled
                onCanceled: surrenderDialog.close()
                onConfirmed: { window.session.surrender(); surrenderDialog.close() }
            }
        }
    }
    // 实战首问或我方开始扣时，镜头直接到位。只拦到可读画面第一次交帧，
    // 不再等待动画剩余时长，也不把落位前按住的鼠标补交给新问题。
    MouseArea {
        id: entryGuard
        objectName: "entryGuard"
        anchors.fill: parent
        z: 2001
        acceptedButtons: Qt.AllButtons
        readonly property bool playing: window.networkDuel && !window.session.observer && !window.session.info.finished
        readonly property bool urgent: playing && homeTransition.entering
            && (window.session.request.serial !== undefined
                || (window.session.info.timeLimit > 0 && window.session.info.timePlayer === 0))
        property bool awaitingFrame: false
        visible: playing && (homeTransition.entering || awaitingFrame)
        onUrgentChanged: if (urgent) {
            awaitingFrame = true
            Qt.callLater(land)
        }
        onPlayingChanged: if (!playing) awaitingFrame = false
        function land() {
            if (urgent) homeTransition.finishEntry()
            if (awaitingFrame) window.update()
        }
        Connections {
            target: entryGuard.awaitingFrame ? window : null
            function onFrameSwapped() {
                if (!homeTransition.entering) entryGuard.awaitingFrame = false
            }
        }
    }
    // 询问、选卡和操作条与牌桌同坐标，但必须整体盖在飞牌和攻击演出上。
    Item {
        id: promptStage
        z: duelAnimations.z + 1
        x: pileCounterLayer.stageOrigin.x
        y: pileCounterLayer.stageOrigin.y
        width: duelStage.width; height: duelStage.height
        clip: duelStage.clip
        visible: duelStage.visible
        enabled: duelStage.enabled
    }
    DuelInteraction {
        opacity: homeTransition.hands
        id: duelInteraction; objectName: "duelInteraction"; anchors.fill: parent; z: 100
        deckChoices: deckWave.choosing
        sizes: window.sizes
        playField:duelField
        requestScene: homeTransition.nextScene
        stage:promptStage
        cueCenter:duelField.presentationCenterFor(duelStage)
        cellWidth:128*duelField.fitScale*duelField.depthScale(360)
        extraOccupied:(window.scene.extraMonsters || []).some(c=>!!c.instance)
        phaseName: intermission.idle ? "" : window.session.info.phaseName || ""
        clockWidth: duelStage.handControlSpace - 16
        handCenterY: duelStage.handCenterY
        suspended: window.closingPractice
        // 多效果选择仍拦截场上操作，只有练习退出键可直接点击。
        effectDialog.outsideAction: window.session.practiceMode && !window.session.takeoverMode ? practiceControls.exitButton : null
        showSignal:homeTransition.hands === 1 && !suspended && !window.preparingPractice && !window.replayLayout && (window.session.practiceMode || (!window.session.observer && window.session.inDuel)) && !window.session.info.finished
        waiting:!!window.session.info.waiting
        presentationCenter: workspace.fieldCenter
        trayHost: reserve
        trayBaseHeight: Math.max(212, window.reserveHeight)
        responseHost: responseDock
        edgeHost: fieldEdges
        chainMarkers: chainStrip
        classic: true
        targetHints: duelAnimations.targetHints
        ownExtraCards: window.scene.ownExtra || []
        handCardHeight: ownHand.heightFor(ownHand.cards.length)
    }
    MouseArea {
        anchors.fill:parent;z:2000
        visible:window.closingPractice || duelAnimations.collecting || homeTransition.departing
        acceptedButtons:Qt.AllButtons;onWheel:wheel=>wheel.accepted=true
    }
    MouseArea {
        id: rightClickArea
        objectName: "rightClickArea"
        anchors.fill:parent;z:101;enabled:!deckEditorDialog.visible && !sky.settingsOpen
        acceptedButtons: Qt.RightButton
        // 请求可能先于画面到达。首帧显示后即可右键回答，不再额外等待。
        readonly property var serial: duelInteraction.request.serial
        readonly property bool dialogShown: responseDialog.visible && responseDialog.currentPrompt
        readonly property bool asking: !homeTransition.moving && (duelInteraction.chainPromptVisible
            || (dialogShown && (responseDialog.effectQuestion || responseDialog.request.cancelable === true)))
        property var shownSerial
        onSerialChanged: shownSerial = undefined
        readonly property bool awaitingFrame: asking && shownSerial !== serial
        onAwaitingFrameChanged: if (awaitingFrame) window.update()
        Connections {
            target: rightClickArea.awaitingFrame ? window : null
            function onFrameSwapped() {
                if (!rightClickArea.awaitingFrame) return
                rightClickArea.shownSerial = rightClickArea.serial
            }
        }
        // 首帧之前按下的右键不补交，换了询问或操作也不沿用上一次按下。
        function clickTarget() {
            if (duelInteraction.chainExpanded || (duelInteraction.promptOpen && !duelInteraction.questionBelowPile))
                return "back-" + serial
            if (dialogShown && (responseDialog.counterPicks.length || responseDialog.selected.length))
                return "undo-" + serial
            if (duelInteraction.chainAsking || [12, 13].includes(duelInteraction.request.message)
                    || (dialogShown && responseDialog.request.cancelable)) {
                if (!asking || shownSerial !== serial) return null
                return duelInteraction.questionBelowPile ? "pile-" + serial : serial
            }
            return "action-" + serial
        }
        property var pressedTarget
        onPressed: pressedTarget = clickTarget()
        onClicked: mouse => {
            if (pressedTarget === null || pressedTarget !== clickTarget()) return
            if(practiceDeckPicker.visible)return
            if ((!duelInteraction.promptOpen || duelInteraction.questionBelowPile)
                    && dialogShown && responseDialog.rightClickEnabled) responseDialog.rightClicked()
            else if(replayControls.visible && replayControls.atClipBoundary(rightClickArea,mouse.x,mouse.y))
                replayControls.resetRange()
            else duelInteraction.cancelOrFinish()
        }
    }
    OpeningDuel {
        id: openingDuel
        objectName: "openingDuel"
        session: window.session
        effectResult: duelAnimations.gestureResult
        opacity: window.closingPractice || (effectResult || effectPending) && duelAnimations.centerOccupied && !handlesRequest ? 0 : 1
        x: workspace.fieldCenter.x-width/2
        y: workspace.fieldCenter.y-height/2
        z: 102
    }
    ResponseDialog {
        incomingRequest: duelInteraction.request
        autoOpen: !duelInteraction.handlesRequest && !openingDuel.handlesRequest
        id: responseDialog
        rightClickTarget: rightClickArea.clickTarget
        docked: false
        counterAreaWidth: duelField.width
        covered: duelInteraction.trayOpen && !duelInteraction.questionBelowPile
        parent: workspace
        presentationCenter: duelInteraction.readingPile && effectQuestion
            ? Qt.point(workspace.fieldCenter.x, workspace.fieldCenter.y + reserve.height/2 + 6 + height/2)
            : workspace.fieldCenter
        submitOption: (serial, index) => {
            const choosing = effectQuestion && index === 0 && duelInteraction.readingPile
            if (session.answer(serial, [index]) && choosing) duelInteraction.pileView.close()
        }
    }
    FolderDialog {
        id: folderDialog
        title: "选择 YGOPro 资源目录"
        onAccepted: client.loadData(selectedFolder)
    }
    SeriesDialog {
        id: homeCardSearch
        objectName: "homeCardSearch"
        searchable: true
        title: "卡片查询"
        presentationCenter: workspace.dialogCenter
        onSeriesRequested: (name, code) => seriesDialog.lookup(name, code)
    }
    SeriesDialog {
        id: seriesDialog
        presentationCenter: window.preparingPractice ? workspace.dialogCenter : workspace.fieldCenter
    }
    DuelResultDialog {
        id: duelResult
        session: window.session
        presentationCenter: workspace.fieldCenter
    }
    }
}
