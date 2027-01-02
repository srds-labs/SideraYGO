import "Theme.js" as Theme
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

FocusScope {
    id: dialog
    objectName: "deckEditorDialog"
    property var editor: client.deckEditor
    property var session: client.session
    property var matches: []
    property string lastSearch: ""
    onMatchesChanged: lastSearch=""
    property bool initializingSearch: false
    property bool pendingResults: false
    function initialSearch() {
        initializingSearch=true
        filters.search()
        initializingSearch=false
    }
    function showPendingResults() {
        if (!pendingResults || !visible || reveal!==1 || projectionCollapse.running) return
        pendingResults=false
        initialSearch()
        if (!preview.code && matches.length) preview=matches[0]
    }
    // 首页投影稳定后分帧准备当前牌表，不触发搜索、预览和文件扫描。
    property bool homeIdle: false
    property int warmSlots: 0
    readonly property int warmTarget: homeIdle && canKeepGrid && !keepGrid && !visible
        ? editor.sections.reduce((n, group) => n + group.cards.length, 0) : 0
    // 首页稳定后再启动预热。与其他准备任务共用帧预算，离开首页时不在转场里补建卡位。
    readonly property var workQueue: Window.window?.frameWorkQueue
    function warmNext() {
        if (warmSlots>=warmTarget) return
        warmSlots=Math.min(warmTarget, warmSlots+4)
        if (warmSlots<warmTarget && workQueue) workQueue.enqueue(dialog,warmNext)
    }
    Timer {
        interval: dialog.warmSlots ? 16 : 250
        repeat: !dialog.workQueue
        running: dialog.warmSlots < dialog.warmTarget
        onTriggered: {
            if (dialog.workQueue) dialog.workQueue.enqueue(dialog,dialog.warmNext)
            else dialog.warmNext()
        }
    }
    // 换文档或进入对局时释放，避免保留两副牌。
    function releaseGrid() { warmSlots=0; keepGrid=false }
    readonly property bool canKeepGrid: !fromReplay && !editor.siding && (!session.active || session.inLobby)
    property bool keepGrid: false
    onCanKeepGridChanged: if (!canKeepGrid) releaseGrid()
    onEditorChanged: { releaseGrid(); lastSearch="" }
    Connections {
        target: client
        function onCatalogChanged() { dialog.lastSearch="" }
    }
    property var preview: ({})
    // 关闭后延迟检索仍可更新列表，但不能覆盖对局正在显示的卡片。
    onPreviewChanged: if(visible && preview.code)client.inspectCode(preview.code)
    property var files: []
    property string listedFile: ""
    property var pendingAction: null
    property string rankName: ""
    readonly property bool unsavedRank: !!rankName && !String(editor.file)
    property string replayTitle: ""
    readonly property bool fromReplay: !!replayTitle
    property string title: (fromReplay && !String(editor.file) ? replayTitle : editor.title) + (editor.dirty ? " *" : "")
    readonly property bool opened: visible
    property alias contentItem: editorContent
    // 等待对手时编辑器已经收起，仍按当前牌桌尺寸确定公开卡的上限。
    function sideTileWidth(w, h) {
        const gridWidth = w - 2 * editorContent.sideMargin(w, h)
        const gridHeight = h - 2 * (editorContent.anchors.margins + editorContent.spacing)
            - sideHeader.Layout.minimumHeight - submitSide.implicitHeight
        return deckAreas.sideTileWidth(gridWidth, gridHeight)
    }
    signal closed()
    signal seriesRequested(string name, int code)
    visible:false;z:30
    width: parent.width; height: parent.height
    property Item projectionSource: null
    readonly property bool fromProjection: projectionSource !== null
    readonly property int expandDuration: 200
    property var origins: []
    property real reveal: 1
    function smooth(value) {
        const t = Math.max(0,Math.min(1,value))
        return t*t*(3-2*t)
    }
    enabled: !projectionExpand.running && !projectionCollapse.running
    function resetProjection() {
        if (!fromProjection) return
        projectionExpand.stop()
        projectionCollapse.stop()
        projectionSource=null
        origins=[]
        reveal=1
    }
    function open() {
        resetProjection()
        visible=true
        if(pendingResults)showPendingResults()
        forceActiveFocus()
    }
    function openFrom(source) {
        if (visible) return
        // 用同一分区内的序号对应重复卡；文件在预览后被修改时直接打开最新牌表。
        origins=source.cardOrigins(parent,editor.sections)
        if (!origins.length) { open(); return }
        reveal=0
        projectionSource=source
        visible=true
        forceActiveFocus()
        projectionExpand.start()
    }
    function refreshOrigins() {
        if (!visible || !fromProjection || reveal===1 || !origins.length) return
        origins=projectionSource.cardOrigins(parent,editor.sections)
    }
    Connections {
        target: dialog.fromProjection ? dialog.Window.window : null
        function onWidthChanged() { Qt.callLater(dialog.refreshOrigins) }
        function onHeightChanged() { Qt.callLater(dialog.refreshOrigins) }
    }
    function close() {
        if (fromReplay && visible) withSavedDraft(()=>{dialog.visible=false})
        else if (fromProjection && visible) {
            if (projectionCollapse.running) return
            projectionExpand.stop()
            // 开盒进入后回到合盖位置。编辑过的牌表可能尚未发布，不能飞向旧牌的位置。
            if (reveal===1) origins=projectionSource.cardOrigins(parent,editor.sections)
            projectionCollapse.duration=Math.round(160 * reveal)
            projectionCollapse.start()
        } else visible=false
    }
    NumberAnimation {
        id: projectionExpand; objectName: "openProjectionMotion"
        target: dialog; property: "reveal"; to: 1; duration: dialog.expandDuration
        onFinished: {
            if (!dialog.pendingResults) return
            if (dialog.workQueue) dialog.workQueue.enqueue(dialog,dialog.showPendingResults)
            else dialog.showPendingResults()
        }
    }
    NumberAnimation {
        id: projectionCollapse; objectName: "closeProjectionMotion"
        target: dialog; property: "reveal"; to: 0; duration: 160
        onFinished: dialog.visible=false
    }
    // 列表中的 URL 可能带百分号编码，统一按 url 比较中文、空格等字符。
    readonly property string currentFileUrl: Qt.url(editor.file).toString()
    function isCurrentFile(file) { return Qt.url(file).toString() === currentFileUrl }
    readonly property int currentFileIndex: files.findIndex(d => isCurrentFile(d.file))
    readonly property var currentEntry: currentFileIndex >= 0 ? files[currentFileIndex] : undefined
    function syncDeckSelection() {
        deckList.currentIndex=deckList.keyword ? deckList.model.findIndex(d=>isCurrentFile(d.file)) : currentFileIndex
        listedFile=String(editor.file)+":"+String(editor.fileTimes.modifiedAt || 0)
    }
    Connections {
        target: dialog.editor
        function onChanged() {
            if (dialog.editor.dirty || dialog.editor.file !== saved.file) saved.stop()
            if (!dialog.visible) { dialog.releaseGrid(); return }
            const key=String(dialog.editor.file)+":"+String(dialog.editor.fileTimes.modifiedAt || 0)
            if(!dialog.fromReplay && !dialog.editor.siding && key!==dialog.listedFile){dialog.files=client.deckFiles();dialog.syncDeckSelection()}
        }
    }
    Connections {
        target: client
        function onDeckFilesReady(rows) {
            if(!dialog.visible || dialog.fromReplay || dialog.editor.siding)return
            dialog.files=rows
            dialog.syncDeckSelection()
        }
    }
    function withSavedDraft(action) {
        if(editor.dirty && !editor.siding) {pendingAction=action;discardDialog.open()}
        else action()
    }
    function importDeckFile() { withSavedDraft(() => openFile.open()) }
    readonly property bool importPending: openFile.visible || discardDialog.visible
    onVisibleChanged: {
        pendingResults=false
        if(!visible){resetProjection();saved.stop();libraryDialog.close();closed();return}
        if(editor.siding){preview=editor.sections[0].cards[0] || ({});return}
        keepGrid=canKeepGrid
        if(!fromReplay){files=client.requestDeckFiles();syncDeckSelection()}
        // 首次从投影进入时，先让牌落位，再查询并创建右侧首屏。已有结果、直接打开仍即时刷新。
        pendingResults=fromProjection && !!workQueue && !lastSearch && !matches.length
        if(!pendingResults)initialSearch()
        preview=editor.sections[0].cards[0] || matches[0] || ({})
    }
    Connections {
        target: dialog.session
        function onChanged() {if(dialog.visible && dialog.session.inDuel)dialog.close()}
    }
    component Choice: ComboBox {
        id: choice
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.preferredWidth: 100
        Layout.preferredHeight: 32
        textRole: "name"
        valueRole: "value"
        leftPadding: 10
        rightPadding: 26
        background: GlassInput {}
        contentItem: Text {
            text: choice.displayText
            color: Theme.text
            font: choice.font
            elide: choice===deckList ? Text.ElideMiddle : Text.ElideRight
            verticalAlignment: Text.AlignVCenter
        }
        indicator: ControlIcon {
            x: choice.width - 21; y: (choice.height - height) / 2
            width: 16; height: 16; kind: "chevron"; ink: Theme.secondary
            rotation: choice.popup.visible ? 180 : 0
        }
    }
    Rectangle {
        anchors.fill: parent
        color: "#ba070e22"
        opacity: dialog.smooth(dialog.reveal*1.6)
        // 换备面板的空白处也要挡住下层玩家信息的悬停提示。
        MouseArea { anchors.fill: parent; enabled: dialog.editor.siding; hoverEnabled: true; acceptedButtons: Qt.AllButtons }
    }
    AstralGlass {
        visible: dialog.editor.siding
        anchors.fill: editorContent
        anchors.margins: -12
        floating: true
        DeckDivider { x: 12; y: 43; width: parent.width-24; mid: 0.09; strength: 0.53 }
        Rectangle { x: 12; y: parent.height-53; width: parent.width-24; height: 1; color: Theme.glassLine }
    }
    // 拖动中的卡片独立悬浮，不能成为 ColumnLayout 的新行。
    Item { id: floatingCards; anchors.fill: parent; z: 1 }
    SequentialAnimation {
        id: saved
        property url file
        function show() { file = dialog.editor.file; restart() }
        NumberAnimation { target: savedNotice; property: "opacity"; from: 0; to: 1; duration: 100 }
        PauseAnimation { duration: 1350 }
        NumberAnimation { target: savedNotice; property: "opacity"; to: 0; duration: 180 }
    }
    Item {
        id: savedNotice
        objectName: "deckSavedNotice"
        visible: saved.running && !dialog.editor.siding
        enabled: false
        anchors.centerIn: parent
        z: 2
        width: 404; height: 136
        DuelPromptGlass { anchors.fill: parent; openSides: true }
        Row {
            anchors.centerIn: parent
            spacing: 24
            Rectangle {
                width: 62; height: width; radius: width/2
                color: Theme.own
                ControlIcon {
                    anchors.centerIn: parent
                    width: 40; height: 40
                    kind: "confirm"; ink: Theme.primaryInk
                }
            }
            Text {
                objectName: "deckSavedText"
                anchors.verticalCenter: parent.verticalCenter
                text: "保存成功"; color: Theme.text
                font.pixelSize: 38; font.weight: Font.DemiBold; font.letterSpacing: 3
            }
        }
    }
    Shortcut {
        sequence: "Ctrl+Z"
        enabled: dialog.visible && dialog.enabled && dialog.editor.canUndo
                 && !(dialog.Window.window.activeFocusItem instanceof TextInput) && !discardDialog.visible && !libraryDialog.visible && !transfer.checked
        onActivated: dialog.editor.undo()
    }
    ColumnLayout {
        id: editorContent
        opacity: dialog.smooth((dialog.reveal-0.24)/0.65)
        anchors.fill: parent
        anchors.margins: 12
        // 超宽牌桌上让数量、卡片和操作栏仍靠在一起。
        function sideMargin(w, h) { return Math.max(12, Math.round((w - h * 1.16) / 2)) }
        anchors.leftMargin: dialog.editor.siding ? sideMargin(dialog.width, dialog.height)
            : Math.max(12, Math.round((dialog.width - 2000) / 2))
        anchors.rightMargin: anchors.leftMargin
        spacing: 10

        RowLayout {
            visible: !dialog.editor.siding
            Layout.fillWidth: true
            id: editorToolbar
            readonly property bool hasCards: dialog.editor.sections.some(section => section.cards.length > 0)
            readonly property bool narrow: width < 1580
            objectName: "editorToolbar"
            spacing: width < 1300 ? 2 : 4
            Loader {
                active: dialog.fromReplay
                visible: active
                Layout.fillWidth: true
                sourceComponent: RowLayout {
                    spacing: 14
                    IconAction {
                        objectName: "returnToReplayLibrary"
                        symbol: "back"; text: dialog.rankName ? "返回天梯排行" : "返回录像库"; caption: true
                        onClicked: dialog.close()
                    }
                    Label {
                        Layout.fillWidth: true; Layout.minimumWidth: 0
                        text: dialog.title; textFormat: Text.PlainText; elide: Text.ElideMiddle
                        font.pixelSize: 16; font.bold: true; color: Theme.text
                    }
                }
            }
            Choice {
                id: deckList
                visible: !dialog.fromReplay
                objectName: "editorDeckList"
                Layout.preferredWidth: editorToolbar.narrow ? 372 : 320; Layout.maximumWidth: 440; Layout.minimumWidth: editorToolbar.narrow ? 220 : 174
                Layout.preferredHeight: 38
                Accessible.name: "切换卡组 " + dialog.title
                leftPadding: 42
                font.pixelSize: 16
                hoverEnabled: true
                background: Rectangle {
                    radius: 4
                    color: deckList.hovered || deckList.popup.visible ? Theme.buttonHover : Theme.button
                    border.color: deckList.popup.visible || deckList.visualFocus ? Theme.own : "transparent"
                    HomeIcon {
                        anchors.verticalCenter: parent.verticalCenter; x: 10
                        glyph: 0; width: 24; ink: Theme.own
                    }
                }
                readonly property string keyword: deckFilter.text.trim().toLowerCase()
                property int keyboardIndex: -1
                onKeywordChanged: keyboardIndex = -1
                model: keyword ? dialog.files.filter(d => d.name.toLowerCase().includes(keyword)) : dialog.files
                textRole: "displayName"
                valueRole: "file"
                displayText: dialog.title
                font.bold: true
                ToolTip.visible: hovered && !popup.visible && !!dialog.editor.fileTimes.modified
                ToolTip.delay: 450
                ToolTip.text: dialog.title + "\n" + (dialog.editor.fileTimes.created ? "创建 " + dialog.editor.fileTimes.created + "\n" : "")
                            + "修改 " + (dialog.editor.fileTimes.modified || "")
                popup: Popup {
                    closePolicy: parent?.Window.window?.popupPolicy ?? (Popup.CloseOnEscape | Popup.CloseOnPressOutside)
                    y: deckList.height + 6
                    width: Math.max(440, deckList.width)
                    height: 64 + 44 * Math.max(1, Math.min(9, deckList.count))
                    padding: 10
                    background: AstralGlass { floating: true; tintOpacity: 0.90 }
                    onOpened: deckFilter.forceActiveFocus()
                    onClosed: {
                        deckList.keyboardIndex = -1
                        deckFilter.clear()
                        dialog.syncDeckSelection()
                    }
                    contentItem: ColumnLayout {
                        spacing: 8
                        SearchInput {
                            id: deckFilter
                            objectName: "editorDeckFilter"
                            clearName: "clearDeckName"
                            Layout.fillWidth: true
                            Layout.preferredHeight: 36
                            placeholderText: "搜索卡组或文件夹"
                            function move(step) {
                                if (!deckList.count) return
                                const index = deckList.keyboardIndex
                                deckList.keyboardIndex = index < 0 ? (step > 0 ? 0 : deckList.count - 1)
                                    : Math.min(deckList.count-1,Math.max(0,index+step))
                            }
                            Keys.onDownPressed: event => { event.accepted = !inputMethodComposing; if (event.accepted) move(1) }
                            Keys.onUpPressed: event => { event.accepted = !inputMethodComposing; if (event.accepted) move(-1) }
                            onAccepted: {
                                const index = deckList.count === 1 ? 0 : deckList.keyboardIndex
                                if (index < 0 || index >= deckList.count) return
                                deckList.chooseFile(index)
                                deckList.popup.close()
                            }
                        }
                        ListView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            // 弹层展开后再接管选项，避免隐藏时预建的当前行在首次展开或筛选时丢失。
                            model: deckList.popup.visible ? deckList.delegateModel : null
                            currentIndex: deckList.keyboardIndex >= 0 ? deckList.keyboardIndex : deckList.highlightedIndex
                            ScrollBar.vertical: SideraScrollBar {}
                            Label { anchors.centerIn: parent; visible: !deckList.count; text: "没有匹配的卡组"; color: Theme.muted }
                        }
                    }
                }
                delegate: ItemDelegate {
                    required property var modelData
                    required property int index
                    objectName: "deckChoice-"+index
                    id: entry
                    width: deckList.popup.availableWidth; height: 44
                    leftPadding: 10; rightPadding: 16
                    readonly property bool current: dialog.isCurrentFile(modelData.file)
                    highlighted: ListView.isCurrentItem
                    Accessible.name: modelData.name
                    hoverEnabled: true
                    background: Rectangle {
                        radius: 1
                        color: entry.highlighted || (entry.hovered && deckList.keyboardIndex < 0) ? Theme.buttonHover
                            : entry.current ? Qt.alpha(Theme.own, 0.11) : "transparent"
                        border.color: deckList.keyboardIndex === entry.index ? Theme.own : "transparent"
                    }
                    contentItem: RowLayout {
                        spacing: 10
                        ControlIcon {
                            Layout.preferredWidth: 17; Layout.preferredHeight: 17
                            kind: "confirm"; ink: Theme.own; opacity: entry.current ? 1 : 0
                        }
                        Text {
                            Layout.fillWidth: true; Layout.minimumWidth: 0
                            text: entry.modelData.name; textFormat: Text.PlainText
                            color: entry.current ? Theme.own : Theme.text
                            font.pixelSize: 15; font.bold: entry.current; elide: Text.ElideMiddle
                            ToolTip.visible: truncated && entry.hovered
                            ToolTip.text: text
                        }
                        Text { text: entry.modelData.modified; color: Theme.muted; font.pixelSize: 12 }
                    }
                }
                function chooseFile(index) {
                    const file = model[index].file
                    dialog.withSavedDraft(() => dialog.editor.open(file))
                }
                onActivated: index => chooseFile(index)
            }
            Item { Layout.fillWidth: true }
            Choice {
                objectName: "editorBanlist"
                id: editorList
                readonly property int rowHeight: 42
                // 只在使用默认弹层的禁限表上配置。若在 Choice 提前访问 popup，
                // 隐藏的默认列表会随悬停高亮取走自定义卡组列表中的同一行。
                popup.closePolicy: Window.window?.windowDisplay?.dismissOnPress === false ? Popup.CloseOnEscape
                    : Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
                popup.height: Math.min(count, 9) * rowHeight
                popup.contentItem: GlassInput.ChoiceList { owner: editorList }
                popup.background: AstralGlass { floating: true; tintOpacity: 1 }
                delegate: GlassInput.ChoiceRow { owner: editorList; height: editorList.rowHeight }
                Layout.preferredWidth: 212; Layout.maximumWidth: 242; Layout.minimumWidth: 176
                leftPadding: 60
                Label {
                    x: 11; anchors.verticalCenter: parent.verticalCenter
                    text: "禁限表"; font.pixelSize: 13; color: Theme.secondary
                }
                Accessible.name: "禁限表"
                ToolTip.visible: hovered
                ToolTip.text: "禁限表  " + displayText
                model: dialog.editor.banlists
                currentIndex: dialog.editor.banlistIndex
                onActivated: dialog.editor.banlistIndex = currentIndex
            }
            Rectangle { implicitWidth: 1; implicitHeight: 20; color: Theme.border }
            IconAction {
                objectName: "undoDeckEdit"; symbol: "undo"; text: "撤销"; caption: true
                hint: "撤销上一步  Ctrl+Z"; enabled: dialog.editor.canUndo
                onClicked: dialog.editor.undo()
            }
            DeckAction { inToolbar: true; symbol: "sort"; text: "排序"; onClicked: dialog.editor.sort() }
            Rectangle { implicitWidth: 1; implicitHeight: 20; color: Theme.border }
            IconAction { visible: !dialog.fromReplay; symbol: "new"; caption: true; text: "新建"; hint: "新建卡组"; onClicked: dialog.withSavedDraft(() => dialog.editor.clear()) }
            IconAction {
                objectName: "renameDeckButton"
                visible: !dialog.fromReplay
                symbol: "edit"; compactCaption: editorToolbar.narrow; caption: true; text: "重命名"; hint: "重命名当前卡组"
                enabled: !!dialog.currentEntry
                onClicked: libraryDialog.show("rename")
            }
            IconAction {
                objectName: "deleteDeckButton"
                visible: !dialog.fromReplay
                symbol: "delete"; compactCaption: editorToolbar.narrow; caption: true; text: "删除"; hint: "删除当前卡组"; dangerous: true
                enabled: !!dialog.currentEntry
                onClicked: libraryDialog.show("delete")
            }
            DeckTransferMenu {
                id: transfer
                editor: dialog.editor
                allowImport: !dialog.fromReplay
                hasCards: editorToolbar.hasCards
                onImportFileRequested: dialog.importDeckFile()
                onExportFileRequested: exportFile.open()
                onImportLinkRequested: link => dialog.withSavedDraft(() => {
                    if (transfer.importLink(link))
                        dialog.preview = dialog.editor.sections.find(s => s.cards.length)?.cards[0] || ({})
                })
            }
            Rectangle { implicitWidth: 1; implicitHeight: 20; color: Theme.border }
            IconAction {
                objectName: "saveDeckAsButton"
                symbol: "save-as"; primary:dialog.unsavedRank; caption:true; text:dialog.unsavedRank ? "保存到本地" : "另存为"; hint: "另存为新卡组"
                onClicked: libraryDialog.show("copy")
            }
            DeckAction {
                objectName: "saveDeckButton"; visible:!dialog.unsavedRank
                text: "保存"; symbol: "save"; inToolbar: true
                enabled: dialog.editor.dirty && (!!String(dialog.editor.file) || editorToolbar.hasCards)
                onClicked: {
                    if (!String(dialog.editor.file)) libraryDialog.show("save")
                    else if (dialog.editor.save(dialog.editor.file)) saved.show()
                }
            }
            IconAction { visible: !dialog.fromReplay; text: "关闭"; symbol: "close"; onClicked: dialog.close() }
        }
        RowLayout {
            Layout.fillWidth: true
            id: sideHeader
            visible: dialog.editor.siding
            spacing: 16
            Layout.minimumHeight: 26; Layout.maximumHeight: 26
            RowLayout {
                spacing: 8
                DeckZoneIcon { glyph: 3; Layout.preferredWidth: 24; Layout.preferredHeight: 24; tone: Theme.accent(Window.window) }
                Label { text: "局间换备"; font.pixelSize: 18; font.bold: true; color: Theme.text }
            }
            Label {
                objectName: "sideHint"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                readonly property string warning: dialog.editor.error || (dialog.session.siding ? dialog.session.error : "")
                text: warning || (dialog.editor.sideValid ? "" : "请将各区张数调整至原数量")
                color: warning || !dialog.editor.sideValid ? Theme.error : Theme.secondary
                textFormat: Text.PlainText; elide: Text.ElideRight
                HoverHandler { id: sideHintHover }
                ToolTip.visible: sideHintHover.hovered && (truncated || !!dialog.editor.sideHint)
                ToolTip.text: warning || dialog.editor.sideHint || text
            }
            DeckAction {
                objectName: "resetSideButton"
                symbol: "reset"; text: "重置"
                enabled: !dialog.session.sideSubmitted
                onClicked: dialog.editor.resetSide()
            }
        }
        Item {
            id: editorBody
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 0
            readonly property int spacing: 10
            // 先给检索留够四列和进阶筛选。牌表达到 1080 后，余量再分给检索。
            readonly property real freeWidth: width - previewPane.width - 2 * spacing
            readonly property int searchWidth: Math.max(freeWidth - 1080,
                352 + Math.round(Math.max(0, width - 1480) * 0.205))

            CardInformationPanel {
                id: previewPane
                visible: !dialog.editor.siding
                card: visible ? client.detail : ({})
                onSeriesRequested: name => filters.reset(name)
                referenceSearch: code => filters.reset("", code)
                height: parent.height
                width: Math.round(Math.min(parent.width * 0.19, height * 0.41))
            }
            AstralGlass {
                visible: !dialog.editor.siding
                x: deckAreas.x; width: deckAreas.width; height: parent.height
                tintOpacity: Theme.glassReadOpacity
            }
            DeckEditorGrid {
                id: deckAreas
                objectName: "deckCardGrid"
                origins: dialog.origins
                travel: dialog.reveal
                retainSlots: dialog.keepGrid
                warmSlots: dialog.warmSlots
                x: dialog.editor.siding ? 0 : previewPane.width + editorBody.spacing
                height: parent.height - (dialog.editor.siding ? 0 : deckHints.height)
                width: dialog.editor.siding ? parent.width
                    : Math.max(360, editorBody.freeWidth - editorBody.searchWidth)
                editor: dialog.editor
                dragLayer: floatingCards
                enabled: !dialog.session.sideSubmitted
                onInspect: card => dialog.preview = card
            }
            AstralGlass {
                id: searchPane
                objectName: "deckSearchPane"
                visible: !dialog.editor.siding
                x: deckAreas.x + deckAreas.width + editorBody.spacing
                width: Math.max(0, parent.width - x)
                height: parent.height
                tintOpacity: Theme.glassReadOpacity
                ColumnLayout {
                    // 窄窗口优先保证卡组宽度，检索区等比缩放。
                    scale: Math.max(0.5, Math.min(1, searchPane.width / 352, searchPane.height / 850))
                    transformOrigin: Item.TopLeft
                    x: 10; y: 10
                    width: (searchPane.width - 20) / scale
                    // 底栏只占用结果区的高度，不改变筛选器倍率和检索列数。
                    height: (deckAreas.height - 20) / scale
                    spacing: 7
                    DeckSearchFilters {
                        id: filters
                        Layout.fillWidth: true
                        Layout.fillHeight: false
                        resultCount: dialog.matches.length
                        readonly property int selectedList: dialog.editor.banlistIndex
                        onSelectedListChanged: if (dialog.visible && limitMask) search()
                        onSearchRequested: (text, options) => {
                            dialog.pendingResults=false
                            // 复用上次结果，避免相同查询重建整个 GridView。禁限筛选还取决于当前表。
                            const key = JSON.stringify([text, options, filters.rangeError, limitMask ? selectedList : -1])
                            if (key !== dialog.lastSearch) {
                                dialog.matches = filters.rangeError ? [] : client.deckSearchRows(text, options, dialog.editor)
                                dialog.lastSearch = key
                            }
                            results.positionViewAtBeginning()
                            if (!dialog.initializingSearch && dialog.matches.length && !filters.scoped)
                                dialog.preview = dialog.matches[0]
                        }
                    }
                    GridView {
                        id: results
                        objectName: "deckSearchResults"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 0
                        clip: true
                        // 相同数量的结果直接换内容，不销毁首屏全部卡位。
                        model: dialog.matches.length
                        // 预留滚动条，给卡图限宽，避免刚好换列时卡图尺寸突变。
                        readonly property int columns: Math.max(4, Math.floor((width - 8) / 84))
                        cellWidth: Math.max(1, Math.floor((width - 8) / columns))
                        readonly property int artWidth: Math.max(1, Math.min(82, cellWidth - 8))
                        readonly property int artInset: Math.round((cellWidth - artWidth) / 2)
                        cellHeight: Math.round(artWidth * 254 / 177) + 26
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: SideraScrollBar {}
                        Label {
                            objectName: "deckRangeError"
                            anchors.centerIn: parent; visible: !results.count && !!filters.rangeError
                            text: filters.rangeError; color: Theme.error; font.pixelSize: 15
                        }
                        Label { anchors.centerIn: parent; visible: !dialog.pendingResults && !results.count && !filters.rangeError; text: "没有符合条件的卡片"; color: Theme.muted }
                        delegate: Rectangle {
                            id: result
                            required property int index
                            readonly property var modelData: dialog.matches[index] ?? ({code:0, name:""})
                            readonly property var card: modelData.code ? client.cardInfo(modelData.code) : ({empty:true})
                            width: results.cellWidth
                            height: results.cellHeight
                            color: searchMouse.containsMouse ? Theme.button : "transparent"
                            radius: 5
                            Item {
                                id: searchProxy
                                width: results.artWidth
                                height: results.cellHeight - 26
                                x: results.artInset; y: 4; z: 1000
                                property int fromZone: -1
                                property int fromIndex: -1
                                // 防抖检索在按住或拖动期间返回时，手里的卡面和落牌卡号保持一致。
                                readonly property var shownCard: searchMouse.pressed && searchMouse.pressedCard
                                    ? searchMouse.pressedCard : result.card
                                readonly property int code: searchMouse.pressedCard?.code || 0
                                Drag.active: searchMouse.drag.active
                                Drag.onActiveChanged: if(Drag.active)client.playUiSound("cardpick")
                                Drag.source: searchProxy
                                Drag.keys: ["searchCard"]
                                Drag.hotSpot.x: width / 2
                                Drag.hotSpot.y: height / 2
                                states: State { when: searchMouse.drag.active; ParentChange { target: searchProxy; parent: floatingCards } }
                                DeckThumbnail { anchors.fill: parent; cardData: searchProxy.shownCard }
                                DeckLimitMarker {
                                    objectName: "searchLimit-" + result.modelData.code
                                    limit: {
                                        const list = filters.selectedList
                                        return dialog.editor.cardLimit(searchProxy.shownCard.code || 0, searchProxy.shownCard.alias || 0)
                                    }
                                }
                            }
                            Text {
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 4
                                x: 3
                                width: parent.width - 6
                                text: result.modelData.name
                                color: searchMouse.containsMouse ? Theme.own : Theme.secondary
                                elide: Text.ElideRight
                                horizontalAlignment: Text.AlignHCenter
                                font.pixelSize: 12
                            }
                            MouseArea {
                                id: searchMouse
                                anchors.fill: parent
                                z: 1001
                                hoverEnabled: true
                                preventStealing: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                drag.target: searchProxy
                                drag.smoothed: false
                                property var pressedCard: null
                                onPressed: pressedCard = result.card
                                onEntered: Window.window.previewOnHover(searchMouse, () => dialog.preview = result.modelData)
                                onReleased: {
                                    if (drag.active) searchProxy.Drag.drop()
                                    searchProxy.x = Qt.binding(() => results.artInset)
                                    searchProxy.y = 4
                                }
                                onClicked: event => {
                                    if (!searchProxy.code || searchProxy.code !== result.modelData.code) return
                                    dialog.forceActiveFocus()
                                    deckAreas.addCard(searchProxy.code, event.button === Qt.RightButton ? 2 : -1, searchProxy)
                                }
                            }
                        }
                    }
                }
            }
            DeckQuickHints {
                id: deckHints
                visible: !dialog.editor.siding
                grid: deckAreas
                search: searchPane
                width: parent.width
                anchors.bottom: parent.bottom
            }
        }
        Label {
            objectName: "deckEditError"
            visible: !dialog.editor.siding && !!text
            text: dialog.editor.error
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            color: Theme.error
        }
        RowLayout {
            visible: dialog.editor.siding
            spacing: 8
            DeckAction { objectName: "sortSideButton"; symbol: "sort"; text: "排序"; enabled: !dialog.session.sideSubmitted; onClicked: dialog.editor.sort() }
            Item { Layout.fillWidth: true }
            DeckAction {
                id: submitSide
                objectName: "submitSideButton"
                symbol: "confirm"; text: "换备完成"
                enabled: dialog.editor.sideValid && !dialog.session.sideSubmitted
                onClicked: dialog.session.submitDeckData(dialog.editor.data)
            }
        }
    }
    FileDialog {
        id: openFile
        objectName: "deckImportFileDialog"
        title: "导入卡组到本地"; nameFilters: ["YGOPro 卡组 (*.ydk)"]
        onAccepted: dialog.editor.open(selectedFile)
    }
    FileDialog {
        id: exportFile
        objectName: "deckExportFileDialog"
        title: "导出卡组"; fileMode: FileDialog.SaveFile
        defaultSuffix: "ydk"; nameFilters: ["YGOPro 卡组 (*.ydk)"]
        onAccepted: if (dialog.editor.exportFile(selectedFile) && !dialog.fromReplay) {
            dialog.files=client.deckFiles()
            dialog.syncDeckSelection()
        }
    }
    AnimatedDialog {
        id: libraryDialog
        confirmation: deleting
        objectName: "deckLibraryDialog"
        width: 420; modal: true; focus: true
        title: deleting ? "删除卡组？" : renaming ? "重命名卡组" : dialog.unsavedRank ? "保存到本地" : "另存为新卡组"
        property string operation
        readonly property bool deleting: operation === "delete"
        readonly property bool renaming: operation === "rename"
        property url source
        property string sourceName
        property string problem
        function show(action) {
            operation = action
            source = dialog.editor.file
            sourceName = dialog.currentEntry?.name || dialog.editor.title
            deckName.text = deleting ? "" : renaming ? dialog.editor.title : dialog.unsavedRank ? dialog.rankName : dialog.editor.suggestedCopyName()
            problem = ""
            open()
        }
        onOpened: if (!deleting) {
            deckName.forceActiveFocus()
            deckName.selectAll()
        }
        function submit() {
            if (!opened || !confirmDeck.enabled) return
            if (deleting) problem = dialog.editor.recycleDeck(source)
            else if (renaming) problem = dialog.editor.renameDeck(source, deckName.text)
            else problem = dialog.editor.saveAs(deckName.text)
            if (problem) {
                if (!deleting) deckName.forceActiveFocus()
                return
            }
            if (operation === "save" || dialog.rankName) saved.show()
            if (deleting) {
                // 删除会先同步列表。跳过读不了的文件，库空时保留干净的空白页。
                for (const entry of dialog.files) {
                    if (dialog.editor.open(entry.file)) break
                }
                dialog.preview = dialog.editor.sections[0].cards[0] || dialog.matches[0] || ({})
            }
            close()
        }
        ColumnLayout {
            width: parent.width; spacing: 14
            Label {
                visible: libraryDialog.deleting
                horizontalAlignment: Text.AlignHCenter
                Layout.fillWidth: true; Layout.minimumWidth: 0
                text: "将「" + libraryDialog.sourceName + "」移到系统回收站。"
                textFormat: Text.PlainText; wrapMode: Text.Wrap
                color: Theme.text; font.pixelSize: 15
            }
            Label {
                visible: libraryDialog.deleting && dialog.editor.dirty
                Layout.alignment: Qt.AlignHCenter
                text: "未保存的修改将丢失。"; color: Theme.error
            }
            TextField {
                id: deckName
                objectName: "newDeckName"
                visible: !libraryDialog.deleting
                Layout.fillWidth: true; Layout.preferredHeight: 42
                leftPadding: 12; rightPadding: 12
                placeholderText: "卡组名称"; placeholderTextColor: Theme.muted
                color: Theme.text; font.pixelSize: 16; selectByMouse: true
                background: GlassInput { invalid: !!libraryDialog.problem }
                onTextEdited: libraryDialog.problem = ""
                onAccepted: libraryDialog.submit()
            }
            Label {
                visible: !!text; text: libraryDialog.problem
                Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.error
            }
            RowLayout {
                Layout.fillWidth: true; spacing: 10
                Item { Layout.fillWidth: true; visible: !libraryDialog.deleting }
                IconAction {
                    Layout.fillWidth: libraryDialog.deleting
                    objectName: "cancelDeckAction"
                    symbol: libraryDialog.deleting ? "back" : "close"; caption: true
                    idleInk: libraryDialog.deleting ? accent : Theme.secondary
                    font.pixelSize: Theme.actionFont
                    text: "取消"
                    implicitWidth: libraryDialog.deleting ? 150 : 94
                    implicitHeight: Theme.actionHeight
                    onClicked: libraryDialog.close()
                    ActionBeam { anchors.centerIn: parent; width: 94; height: parent.height; visible: libraryDialog.deleting; tone: parent.accent }
                }
                IconAction {
                    id: confirmDeck
                    symbol: libraryDialog.deleting ? "delete" : libraryDialog.renaming ? "edit" : "save"
                    caption: true
                    font.pixelSize: Theme.actionFont
                    font.weight: Font.DemiBold
                    Layout.fillWidth: libraryDialog.deleting
                    objectName: "confirmDeckAction"
                    text: libraryDialog.deleting ? "移到回收站" : libraryDialog.renaming ? "重命名" : "保存"
                    primary: !libraryDialog.deleting; dangerous: libraryDialog.deleting
                    implicitWidth: libraryDialog.deleting ? 150 : 108; implicitHeight: Theme.actionHeight
                    enabled: libraryDialog.deleting || deckName.text.trim().length > 0
                    onClicked: libraryDialog.submit()
                }
            }
        }
    }
    AnimatedDialog {
        confirmation: true
        id: discardDialog
        objectName: "discardDeckChanges"
        anchors.centerIn: parent; width: 380; modal: true; title: "放弃未保存的修改？"
        ColumnLayout {
            anchors.fill: parent; spacing: 18
            Label {
                Layout.fillWidth: true; wrapMode: Text.Wrap; textFormat: Text.PlainText
                id:discardMessage
                horizontalAlignment: Text.AlignHCenter
                font.pixelSize: 15
                FontMetrics { id: discardMetrics; font: discardMessage.font }
                text: "「" + discardMetrics.elidedText(dialog.fromReplay ? dialog.replayTitle : dialog.editor.title,
                    Qt.ElideMiddle,Math.max(0,width*2-32)) + "」的修改将丢失。"
                color: Theme.secondary; maximumLineCount: 3; elide: Text.ElideRight
            }
            ConfirmationActions {
                objectName: "discardDeckActions"
                cancelText: "返回编辑"
                confirmText: "放弃并继续"; confirmIcon: "delete"
                onCanceled: discardDialog.close()
                onConfirmed: { discardDialog.close(); if (dialog.pendingAction) dialog.pendingAction() }
            }
        }
    }
}
