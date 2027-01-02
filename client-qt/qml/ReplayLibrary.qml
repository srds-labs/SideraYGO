import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import "Theme.js" as Theme

AnimatedDialog {
    id: library
    property var clientUpdater: null
    required property bool canReviewClientUpdate
    objectName: "replayLibrary"
    width: Math.min(1280, parent.width - 40)
    height: Math.min(824, parent.height - 44)
    title: "录像库"
    readonly property int rail: library.width < 1140 ? 168 : 186
    readonly property color lead: "#7cdcf9"
    readonly property color reply: "#ffd29b"
    readonly property color brand: "#b8a6ff"
    readonly property color spectatorTone: "#c6b2ff"
    readonly property var categories: [
        {origin: "",     title: "全部",        tone: brand,     glyph: 4},
        {origin: "练习", title: "练习",        tone: "#81d1ff", glyph: 1},
        {origin: "普通", title: "普通对局",    tone: "#5ee0bc", glyph: 2},
        {origin: "竞技", title: "MyCard 竞技", tone: "#ffc479", glyph: 3},
        {origin: "对局", title: "其他对局",    tone: "#b3bbd3", glyph: 0},
        {origin: "观战", title: "观战录像",    tone: spectatorTone, glyph: -1}
    ]
    background: Rectangle {
        radius: 13
        color: "#0e1221"
        border.color: "#465f729d"
        Rectangle {
            anchors.fill: parent; anchors.margins: 1; radius: 12
            gradient: Gradient {
                GradientStop {position: 0; color: "#252748"}
                GradientStop {position: 0.18; color: "#0e1325"}
                GradientStop {position: 1; color: "#0f1324"}
            }
        }
        Rectangle {
            x:1; y:1; width: library.rail + 1; height:parent.height-2; radius:12
            gradient: Gradient {
                GradientStop {position: 0; color:"#363164"}
                GradientStop {position: 0.43; color:"#1b2141"}
                GradientStop {position: 1; color:"#131c35"}
            }
            Rectangle {anchors.right: parent.right; height:parent.height; width:1; color:"#257787bc"}
            Image {
                anchors.left:parent.left; anchors.right:parent.right; anchors.bottom:parent.bottom; anchors.margins:1
                height:parent.height*0.55
                source:"art/astral.jpg";fillMode: Image.PreserveAspectCrop
                horizontalAlignment: Image.AlignRight; opacity: 0.78
                Rectangle {
                    anchors.fill:parent
                    gradient: Gradient {
                        GradientStop {position:0;color:"#1b2141"}
                        GradientStop {position:0.58;color:"#451a1b36"}
                        GradientStop {position:1;color:"#001a1b36"}
                    }
                }
            }
        }
    }
    inlineHeading: true
    modal: true
    signal saveRequested()
    signal deckRequested()
    property var deckDocument: null
    property string deckTitle: ""
    function showDeck(row,seat,info) {
        if (loading || deckDocument) return
        deckDocument = client.openReplayDeck(row,seat)
        if (!deckDocument) return
        deckTitle = (info.name || (seat % 2 ? "后攻" : "先攻")) + " · " + (seriesName(info) || "录像卡组")
        close()
    }
    function seriesName(info) {
        return info.series || ""
    }

    readonly property var catalog: client.replayIndex
    readonly property color accent: Theme.accent(Window.window)
    property string sourceFilter: ""
    function filterRows(changingCategory = false) {
        // 筛选会重建索引。只记录屏内的文件和当前位置，不依赖委托或行号的复用顺序。
        const positions = new Map()
        if (opened) {
            for (const row of list.contentItem.children) {
                if (!row.record || row.index < 0 || list.itemAtIndex(row.index) !== row) continue
                const y = row.y - list.contentY + row.shift
                if (y < list.height && y + row.height > 0) positions.set(String(row.record.file), {y, record: row.record})
            }
        }
        catalog.filter(search.text,sourceFilter)
        list.positionViewAtBeginning()
        if (!opened || !list.count) return
        list.forceLayout()
        let bottom = -Infinity
        for (let i = 0; i < list.count; ++i) {
            const row = list.itemAtIndex(i)
            if (!row || row.y >= list.contentY + list.height) break
            // 新行与保留行共用进度。向下推开后续行，避免从屏外补入的录像穿过前一行。
            const key = String(row.record.file)
            const old = positions.get(key)
            positions.delete(key)
            const start = Math.max(bottom, old?.y ?? (row.y - list.contentY + 14))
            row.arrive(start, !old)
            bottom = start + row.height + list.spacing
        }
        // 只在从全部切到某一类时淡出离场的可见行，输入搜索词时不额外创建卡图。
        if (changingCategory) {
            positions.forEach(old => list.delegate.createObject(list.contentItem, {
                index: -1, record: old.record, departing: true, enabled: false, y: list.contentY + old.y
            }))
        }
    }
    readonly property int timeWidth: 232
    readonly property int playerWidth: Math.floor((list.width - timeWidth - 176) / 2)
    readonly property int handWidth: Math.floor(Math.min(playerWidth * 0.555,playerWidth-111))
    property string deleteError: ""
    property bool loading: false
    property string loadingFile: ""
    onLoadingChanged: if (!loading) loadingFile = ""
    property bool acceptingInput: false
    signal resourcesRequested()
    property bool restorePlayback: false
    property bool fromLibrary: false
    property real savedScroll: 0
    property bool restoring: false
    function restorePosition() {
        if (!restoring || catalog.busy || !visible) return
        list.forceLayout()
        list.contentY=list.originY+Math.max(0,Math.min(savedScroll,list.contentHeight-list.height))
        restoring=false
    }
    Connections {
        target:library.catalog
        function onProgressChanged(){ if(library.restoring)Qt.callLater(library.restorePosition) }
    }
    property string playbackName: ""
    property var exporter: null
    onOpened: search.forceActiveFocus()
    onAboutToShow: {
        acceptingInput = true
        if (deckDocument) {
            deckDocument = null
            return
        }
        deleteError = ""
        if (restorePlayback) {
            restorePlayback=false
            restoring=true
            client.refreshReplays()
            catalog.filter(search.text,sourceFilter)
            Qt.callLater(restorePosition)
            return
        }
        search.clear()
        client.refreshReplays()
        filterRows()
        list.positionViewAtBeginning()
    }
    onAboutToHide: {
        // 回放已开始时，录像库还会短暂淡出，期间不能再次打开录像。
        acceptingInput = false
        if(exporter)exporter.clearError()
        restoring=false
        if (loading) {
            loading = false
            client.engine.cancel()
        }
        failure.close()
        edit.close()
    }
    onClosed: {
        if (deckDocument) deckRequested()
        else catalog.clear()
    }
    Connections {
        target: client.session
        function onReplaySaved(file) {
            if (library.visible) client.refreshReplays()
        }
    }
    function tip(value) {
        return "<span>" + value.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/\n/g, "<br>") + "</span>"
    }
    function play(file,externalFile=false) {
        if (!acceptingInput || loading) return
        if (client.session.practiceMode) client.engine.stopPractice()
        fromLibrary=!externalFile
        savedScroll=list.contentY-list.originY
        playbackName = decodeURIComponent(file.toString().split("/").pop())
        loadingFile = externalFile ? "" : String(file)
        loading = true
        if (!client.engine.openReplay(file))
            failure.show("", "当前无法开始回放，请稍后再试。")
    }
    Connections {
        target: client.engine
        function onReplayAvailable(file) {
            if (!library.loading) return
            library.loading = false
            library.restorePlayback=library.fromLibrary
            library.close()
        }
        function onReplayFailed(detail) {
            if (library.loading) failure.show(detail, "")
        }
    }
    AnimatedDialog {
        id: failure
        objectName: "replayFailure"
        parent: library.parent
        presentationCenter: library.presentationCenter
        title: "无法播放录像"
        width: Math.min(492, parent.width - 32)
        modal: true
        focus: true
        property string detail: ""
        property string reason: ""
        property bool expanded: false
        function explain(message) {
            if (/卡库缺少卡片/.test(message)) return "当前卡库缺少录像中使用的卡片，请更新卡库后再试。"
            if (/超时/.test(message)) return "还原录像超时，请稍后再试。"
            if (/无法启动本机引擎/.test(message)) return "回放引擎未能启动，请检查客户端是否完整。"
            if (/attempt to call a nil value \(method '[^']+'\)/.test(message))
                return "回放引擎可能不支持这版卡片脚本，请检查 Sidera 程序更新。"
            if (/不支持此录像格式|扩展头不受支持/.test(message)) return "暂不支持这种录像格式。"
            if (/解压|读取录像|读取不完整|数据不足|数据截断|数据越界|数据不完整/.test(message))
                return "无法读取录像，请检查文件是否完整。"
            return "录像可能与当前卡库或脚本版本不兼容，请检查资源更新。"
        }
        function show(message, hint) {
            library.loading = false
            expanded = false
            detail = message
            reason = hint || explain(message)
            open()
        }
        ColumnLayout {
            width: parent.width
            spacing: 14
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                Rectangle {
                    implicitWidth: 44; implicitHeight: 44
                    color: "transparent"
                    ControlIcon { anchors.centerIn: parent; width: 28; height: 28; kind: "film"; ink: Theme.error }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Line {
                        Layout.fillWidth: true; Layout.minimumWidth: 0
                        text: library.playbackName; font.pixelSize: 16; font.bold: true
                        color: Theme.text; elide: Text.ElideMiddle
                    }
                    Label {
                        objectName: "replayFailureReason"
                        Layout.fillWidth: true; Layout.minimumWidth: 0
                        text: failure.reason; textFormat: Text.PlainText
                        color: Theme.secondary; font.pixelSize: 14; wrapMode: Text.Wrap
                    }
                }
            }
            ScrollView {
                id: diagnostic
                visible: failure.expanded
                Layout.fillWidth: true; Layout.minimumWidth: 0
                Layout.preferredHeight: 138
                clip: true
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                ScrollBar.vertical: SideraScrollBar {
                    anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
                }
                background: Rectangle { color: Qt.alpha(Theme.canvas, 0.38); radius: 2 }
                TextArea {
                    objectName: "replayFailureDetail"
                    text: failure.detail
                    readOnly: true; selectByMouse: true; textFormat: TextEdit.PlainText
                    wrapMode: TextEdit.Wrap
                    color: Theme.secondary; font.pixelSize: 13
                    padding: 12; background: null
                }
            }
            RowLayout {
                Layout.fillWidth: true
                UiButton {
                    objectName: "replayFailureToggle"
                    visible: !!failure.detail
                    text: failure.expanded ? "收起详情" : "查看详情"
                    onClicked: failure.expanded = !failure.expanded
                }
                Item { Layout.fillWidth: true }
                ClientUpdateCheck {
                    objectName: "replayCheckUpdate"
                    updater: library.clientUpdater
                    sourceActive: visible && library.opened && failure.opened && failure.activeFocus
                    canReview: library.canReviewClientUpdate
                    showAutomatic: true
                    visible: !!updater?.enabled && !/卡库缺少卡片|不支持此录像格式|扩展头|解压|读取录像|数据截断|数据不完整/.test(failure.detail)
                    onReview: { failure.close(); library.close() }
                }
                IconAction {
                    objectName:"replayFailureResources"
                    visible:/卡库缺少卡片/.test(failure.detail)
                    symbol:"folder";text:"游戏资源";caption:true
                    onClicked:{ failure.close(); library.resourcesRequested() }
                }
                IconAction {
                    symbol: "back"; caption: true
                    objectName: "replayFailureBack"
                    text: "返回录像库"; primary: true
                    onClicked: failure.close()
                }
            }
        }
    }
    FileDialog {
        id: external
        title: "打开录像并保存本地副本"
        nameFilters: ["对局与练习录像 (*.yrp *.syrp)"]
        onAccepted: library.play(selectedFile,true)
    }

    // 编辑器只绑定当前文件。列表滚动复用委托或切到另一小局时不能把草稿写给新行。
    Rectangle {
        id: edit
        property Item target: null
        property url file
        property string problem: ""
        parent: target || library.contentItem
        visible: !!target
        width: target?.width ?? 0
        height: 25
        color: "#10172a"; border.color: problem ? Theme.error : Theme.own; radius: 4
        function show(item,record,automatic) {
            library.deleteError = ""
            problem = ""
            file = record.file
            target = item
            titleInput.text = automatic ? "" : record.name.slice(record.name.lastIndexOf("/") + 1)
            titleInput.forceActiveFocus()
            titleInput.selectAll()
        }
        function close() {
            target = null
            problem = ""
        }
        function save() {
            if (!target || !confirm.enabled) return
            const error = library.catalog.renameReplay(file,titleInput.text)
            if (!error) close()
            else {
                problem = error
                titleInput.forceActiveFocus()
            }
        }
        TextField {
            id: titleInput
            objectName: "replayNameInput"
            width: Math.max(0,parent.width - confirm.width); height: parent.height
            padding: 0; leftPadding: 6; rightPadding: 2
            background: null
            color: Theme.text; font.pixelSize: 14
            placeholderText: "添加备注"
            selectByMouse: true
            onTextEdited: edit.problem = ""
            onAccepted: edit.save()
            Keys.onEscapePressed: edit.close()
        }
        AbstractButton {
            id: confirm
            objectName: "replayEditConfirm"
            anchors.right: parent.right
            width: 39; height: parent.height
            text: "保存"; enabled: !!titleInput.text.trim()
            contentItem: Line {
                text: confirm.text; font.pixelSize: 13
                color: confirm.enabled ? Theme.own : Theme.muted
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
            }
            onClicked: edit.save()
        }
    }

    component RowAction: IconAction {
        width: 34; height: 32
        iconSize: 17
    }
    component Line: Label {
        textFormat: Text.PlainText
        elide: Text.ElideRight
        font.pixelSize: 13
        color: Theme.secondary
        HoverHandler { id: lineHover }
        ToolTip.visible: truncated && lineHover.hovered
        ToolTip.text: library.tip(text)
    }

    component Player: Item {
        id: player
        required property int winner
        Canvas {
            objectName: "replayCrown-" + player.seat
            visible: player.won
            onVisibleChanged: if (visible) requestPaint()
            width:80; height:80; scale:0.25; transformOrigin:Item.TopLeft
            x:-25; y:nameText.parent.y + nameText.y + nameText.height / 2 - 10 + 0.65; antialiasing:true; smooth:true
            onPaint: {
                const c=getContext("2d")
                c.reset(); c.scale(4,4)
                c.strokeStyle="#f4d790"; c.fillStyle="#f4d790"
                c.lineJoin="round"; c.lineCap="round"; c.lineWidth=1.55
                c.beginPath()
                c.moveTo(3.95,13.4); c.lineTo(2.15,5.0); c.lineTo(7.05,8.4)
                c.lineTo(10,3.25); c.lineTo(12.95,8.4); c.lineTo(17.85,5.0)
                c.lineTo(16.05,13.4); c.closePath()
                c.fillStyle="rgba(239,199,112,0.12)"; c.fill(); c.stroke()
                c.lineWidth=1.35; c.beginPath(); c.moveTo(4.7,16.2); c.lineTo(15.3,16.2); c.stroke()
            }
        }
        readonly property bool won: winner === seat % 2
        required property var info
        required property color ink
        required property int seat
        required property int rowIndex
        width: library.playerWidth
        height: 82
        Column {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - library.handWidth - 9
            spacing: 2
            Line {
                width: parent.width
                id: nameText; text: player.info.name || "未命名玩家"
                font.pixelSize: 17; font.weight: Font.DemiBold
                color: player.won ? "#f5dfad" : "#f3f4ff"
            }
            AbstractButton {
                id: deckButton
                objectName: "replayDeck-" + player.seat
                width: parent.width
                height: 22
                enabled: player.info.mainCount > 0 || player.info.extraCount > 0
                hoverEnabled: true
                Accessible.name: "打开" + (player.info.name || (player.seat % 2 ? "后攻" : "先攻")) + "的卡组"
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                background: Rectangle {
                    radius: 5; color: player.ink
                    opacity: deckButton.down ? 0.25 : deckButton.hovered || deckButton.visualFocus ? 0.13 : 0
                }
                contentItem: Item {
                    HomeIcon {
                        glyph: 0; ink: player.ink; width: 17
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Line {
                        x: 21; width: parent.width - x
                        anchors.verticalCenter: parent.verticalCenter
                        text: library.seriesName(player.info) || (deckButton.enabled ? "查看卡组" : "—")
                        color: player.ink; font.pixelSize: 14; elide: Text.ElideMiddle
                        font.underline: deckButton.hovered || deckButton.visualFocus
                    }
                }
                onClicked: library.showDeck(player.rowIndex,player.seat,player.info)
            }
            Line {
                width: parent.width
                text: "主卡 " + player.info.mainCount + "   额外 " + player.info.extraCount
                font.pixelSize: 12; color: "#969fb9"
            }
        }
        Item {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: library.handWidth
            height: 58
            readonly property int shown: Math.min(5, player.info.opening.length)
            readonly property int cardWidth: Math.floor((width - 12) / 5)
            Repeater {
                model: parent.shown
                delegate: Rectangle {
                    id: thumb
                    required property int index
                    readonly property var card: client.cardInfo(player.info.opening[index])
                    x: index * (width + 3)
                    width: parent.cardWidth
                    height: width * 254 / 177
                    anchors.verticalCenter: parent.verticalCenter
                    color: face.preparing ? "transparent" : Theme.button
                    border.color: face.preparing ? "transparent" : Theme.border
                    radius: 2
                    CardImage {
                        id: face
                        anchors.fill: parent
                        record: thumb.card
                        sourceSize.width: 128
                        asynchronous: true
                    }
                    Label {
                        anchors.fill: parent
                        anchors.margins: 2
                        visible: !face.imageAvailable && !face.loading && !face.preparing
                        text: thumb.card.name
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        wrapMode: Text.WrapAnywhere
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        font.pixelSize: 11; color: Theme.secondary
                    }
                    HoverHandler { id: handHover }
                    ToolTip.visible: handHover.hovered
                    ToolTip.text: library.tip(thumb.card.name)
                }
            }
            Line { visible: !parent.shown; anchors.centerIn: parent; text: "无起手"; color: "#8a92ae" }
            Rectangle {
                visible: player.info.opening.length > 5
                anchors.right: parent.right; anchors.bottom: parent.bottom
                width: 36; height: 22; radius: 6; color: Theme.badge; border.color: player.ink
                Label { anchors.centerIn: parent; text: "+" + (player.info.opening.length - 5); color: Theme.text }
                HoverHandler { id: moreHover }
                ToolTip.visible: moreHover.hovered
                ToolTip.text: moreHover.hovered ? library.tip(player.info.opening.slice(5).map(code => client.cardInfo(code).name).join("\n")) : ""
            }
        }
    }

    GridLayout {
        anchors.fill: parent
        columns: 2
        columnSpacing: 28
        rowSpacing: 9
        enabled: library.acceptingInput
        RowLayout {
            Layout.columnSpan: 2
            Layout.fillWidth: true
            spacing: 10
            enabled: !library.loading
            Row {
                Layout.preferredWidth: library.rail - 10; spacing: 10
                leftPadding: 10
                ControlIcon { kind: "film"; width: 29; height: width; ink: library.brand; anchors.verticalCenter: parent.verticalCenter }
                Label { text: library.title; color: Theme.text; font.pixelSize: 23; font.bold: true }
            }
            SearchInput {
                id: search
                objectName: "replayFilter"
                clearName: "clearReplayFilter"
                Layout.fillWidth: true
                Layout.preferredHeight: 42
                background: Rectangle {
                    radius: 8
                    color: "#75060918"
                    border.color: search.activeFocus ? Qt.alpha(library.brand,0.36) : "#335799a3"
                }
                placeholderText: "搜索玩家、系列、卡名、日期或备注"
                onTextChanged: {
                    library.deleteError = ""
                    library.filterRows()
                }
                onAccepted: if (!library.catalog.busy && list.count === 1) library.play(list.model.get(0).file)
            }
            UiButton {
                objectName: "savePendingReplays"
                visible: client.session.unsavedReplayCount > 0
                text: "待保存录像（" + client.session.unsavedReplayCount + "）"
                onClicked: library.saveRequested()
            }
            IconAction {
                id: openFile
                symbol: "import"; idleInk: "#dddaff"
                text: "打开录像"; caption: true; hint: "打开外部录像"
                background: Rectangle {
                    color: openFile.hovered ? "#674eaa" : "#533d8a"
                    radius: 7; border.color: "#4dcbbeff"
                }
                onClicked: external.open()
            }
            IconAction {
                symbol: "folder"; idleInk: "#cbd3e9"
                text: "录像目录"; caption: true; hint: "打开录像目录"
                onClicked: Qt.openUrlExternally(client.replayDirectory)
            }
            IconAction { symbol: "close"; text: "关闭"; onClicked: library.close() }
        }

        Rectangle {
            Layout.columnSpan: 2
            Layout.fillWidth: true; Layout.leftMargin: library.rail
            implicitHeight: 1; color: "#2b7581b1"
        }
        Column {
            Layout.rowSpan: 2
            Layout.alignment: Qt.AlignTop
            Layout.topMargin: 14
            spacing: 7
            Repeater {
                model: library.categories
                AbstractButton {
                    id: tab
                    required property int index
                    required property var modelData
                    readonly property color tone: modelData.tone
                    objectName: "replayOrigin-" + index
                    text: modelData.title
                    width: library.rail - 28; height: 46
                    hoverEnabled: true
                    checked: library.sourceFilter === modelData.origin
                    enabled: !library.loading
                    onClicked: {
                        const narrow = !library.sourceFilter && !!modelData.origin
                        library.sourceFilter = modelData.origin
                        library.filterRows(narrow)
                    }
                    contentItem: Item {
                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            x: 12; spacing: library.rail < 180 ? 8 : 11
                            HomeIcon { visible: glyph >= 0; glyph: tab.modelData.glyph; width: 24; ink: tab.tone; anchors.verticalCenter: parent.verticalCenter }
                            ControlIcon { visible: tab.modelData.glyph < 0; kind: "view"; width: 24; height: width; ink: tab.tone; anchors.verticalCenter: parent.verticalCenter }
                            Line {
                                anchors.verticalCenter: parent.verticalCenter
                                text: tab.text; font.pixelSize: 15; font.weight: tab.checked ? Font.DemiBold : Font.Normal
                                color: tab.checked || tab.hovered ? "#ffffff" : "#cad2e8"
                            }
                        }
                    }
                    background: Rectangle {
                        radius: 7
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop {position:0; color:Qt.alpha(tab.tone,tab.checked?0.29:tab.hovered?0.13:0)}
                            GradientStop {position:1; color:Qt.alpha(tab.tone,tab.checked?0.08:tab.hovered?0.045:0)}
                        }
                        Rectangle {
                            visible:tab.checked; x:0; width:3; height:22; radius:1.5
                            anchors.verticalCenter:parent.verticalCenter; color:tab.tone
                        }
                    }
                }
            }
        }
        Row {
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.topMargin: 4
            spacing: 0
            Line { width: 62; text: "类型"; color: "#a8b0cc" }
            Line { width: library.timeWidth - 48; text: "时间 / 局次 / 备注"; color: "#a8b0cc" }
            Repeater {
                model: ["先攻", "后攻"]
                Row {
                    required property string modelData
                    required property int index
                    Line {
                        width: library.playerWidth - library.handWidth
                        text: modelData + "  /  卡组"
                        font.bold: true
                        color: index ? library.reply : library.lead
                    }
                    Line { width: library.handWidth + (index ? 0 : 44); text: "起手"; color: Theme.muted }
                }
            }
        }

        ListView {
            id: list
            Layout.topMargin: 1
            objectName: "localReplayList"
            enabled: !library.loading
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 7
            snapMode: ListView.NoSnap
            reuseItems: true
            boundsBehavior: Flickable.StopAtBounds
            model: library.catalog
            ScrollBar.vertical: SideraScrollBar {}
            delegate: ItemDelegate {
                id: row
                required property int index
                required property var record
                property bool departing: false
                Accessible.ignored: departing
                Component.onCompleted: if (departing) leave.start()
                NumberAnimation {
                    id: leave
                    target: row; property: "departure"; from: 0; to: 1; duration: 155
                    easing.type: Easing.OutCubic
                    onFinished: row.destroy()
                }
                property real departure: 0
                property real entry: 1
                property real distance: 0
                property bool entering: false
                readonly property real shift: distance * (1 - entry)
                transform: Translate { x: row.departure * 42; y: row.shift }
                opacity: entering ? entry : 1 - departure
                function arrive(start, fresh) {
                    motion.stop()
                    entering = fresh
                    distance = start - (y - list.contentY)
                    entry = Math.abs(distance) < 0.5 ? 1 : 0
                    if (entry === 0) motion.start()
                }
                NumberAnimation {
                    id: motion
                    target: row; property: "entry"; to: 1; duration: 300
                    easing.type: Easing.InOutCubic
                }
                ListView.onPooled: {
                    motion.stop()
                    entry = 1
                    if (edit.target === note) edit.close()
                }
                onRecordChanged: {
                    motion.stop()
                    entry = 1
                    if (note && edit.target === note && String(edit.file) !== String(record.file)) edit.close()
                }
                readonly property string time: record.started || record.modified
                readonly property bool grouped: !!record.game
                readonly property bool spectator: !!record.spectator
                width: list.width - 12
                height: record.tagReplay ? 173 : 91
                padding: 0
                hoverEnabled: true
                Accessible.name: (spectator ? "播放观战录像 " : "播放 ") + (grouped ? "G" + record.game + " " : "") + record.name
                background: Rectangle {
                    radius: 9
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position:0; color: Qt.tint("#191f35",Qt.alpha(stamp.tone,0.12)) }
                        GradientStop { position:0.24; color: "#1b233a" }
                        GradientStop { position:0.76; color: "#1c2138" }
                        GradientStop { position:1; color: "#22243b" }
                    }
                    border.color: Qt.alpha(stamp.tone,row.hovered ? 0.48 : 0.08)
                    Rectangle { anchors.fill:parent; radius:parent.radius; color:row.down ? "#32438baf" : row.hovered ? "#10d8ebff" : "transparent" }
                }
                contentItem: Item {
                    Rectangle {
                        x: 13; width: 49; height: 26; radius: 5
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: row.spectator ? 12 : 0
                        color: Qt.alpha(stamp.tone,0.125); visible: !!stamp.source
                        Line {
                            objectName: "replayType"
                            anchors.centerIn: parent
                            text: stamp.source; color: stamp.tone
                            font.pixelSize: 14; font.weight: Font.DemiBold
                        }
                    }
                    Rectangle {
                        visible: row.spectator
                        x: 0; width: 3; height: 44; radius: 1.5; color: library.spectatorTone
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Row {
                        objectName: "replaySpectator"
                        visible: row.spectator
                        x: 14; spacing: 4
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: -15
                        ControlIcon { kind: "view"; width: 17; height: 17; ink: library.spectatorTone; anchors.verticalCenter: parent.verticalCenter }
                        Line {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "观战"; color: library.spectatorTone
                            font.pixelSize: 13; font.weight: Font.DemiBold
                        }
                    }
                    Column {
                        id: stamp
                        objectName: "replayStamp"
                        x: 78; width: library.timeWidth - x - 10
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 1
                        readonly property bool automaticName: /^\d{4}-\d\d-\d\d \d\d-\d\d-\d\d( G\d+)?$/.test(row.record.name)
                        readonly property string source: row.record.tagReplay ? "双打" : row.record.origin === "对局" ? "其他" : (row.record.origin || "")
                        readonly property color tone: library.categories.find(c => c.origin === row.record.origin)?.tone || library.brand
                        Row {
                            objectName: "replayDateTime"
                            width: parent.width; spacing: 9
                            HoverHandler { id: timeHover }
                            ToolTip.visible: timeHover.hovered
                            ToolTip.text: library.tip((row.record.started ? "开局时间  " : "修改时间  ")+row.time
                                +(stamp.automaticName ? "\n"+row.record.name+(String(row.record.file).toLowerCase().endsWith(".syrp") ? ".syrp" : ".yrp") : ""))
                            Line {
                                anchors.verticalCenter: parent.verticalCenter
                                id: monthDay
                                text: row.time.slice(5,10); color: "#a5adc8"
                                font.pixelSize: 14
                            }
                            Line {
                                anchors.verticalCenter: parent.verticalCenter
                                objectName: "replayClock"
                                width: parent.width - monthDay.width - parent.spacing
                                minimumPixelSize: 13; fontSizeMode: Text.HorizontalFit
                                text: row.time.slice(11); color: Theme.text
                                font.pixelSize: 16; font.bold: true
                            }
                        }
                        Flickable {
                            visible: row.grouped
                            width: parent.width; height: 27
                            contentWidth: gameTabs.width; contentHeight: height
                            boundsBehavior: Flickable.StopAtBounds
                            clip: true
                            onContentWidthChanged: contentX = 0
                            Row {
                                id: gameTabs
                                height: parent.height
                                spacing: 5
                                Repeater {
                                    model: row.record.games || []
                                    delegate: AbstractButton {
                                        id: game
                                        required property int modelData
                                        readonly property bool chosen: row.record.game === modelData
                                        objectName: "replayGame-" + modelData
                                        width: modelData < 10 ? 30 : 46; height: gameTabs.height
                                        hoverEnabled: true
                                        Accessible.name: "切换到第 " + modelData + " 局"
                                        Accessible.checked: chosen
                                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                                        onClicked: library.catalog.selectGame(row.index, modelData)
                                        contentItem: Line {
                                            text: "G" + game.modelData
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: Text.AlignVCenter
                                            font.pixelSize: 15; font.bold: game.chosen
                                            color: game.chosen || game.hovered ? Theme.text : "#a5adc6"
                                        }
                                        background: Item {
                                            Rectangle {
                                                anchors.fill: parent; anchors.topMargin: 2; anchors.bottomMargin:2
                                                color: Qt.alpha(stamp.tone,game.chosen ? 0.21 : game.hovered ? 0.12 : 0)
                                                radius: 5
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        AbstractButton {
                            id: note
                            objectName: "replayRename"
                            hoverEnabled: true
                            Accessible.name: stamp.automaticName ? "添加备注" : "修改备注"
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            width: parent.width; height: 23
                            readonly property color tone: note.hovered ? "#b8edff" : stamp.automaticName ? "#93a6c4" : "#d0dcf2"
                            background: Rectangle { radius:4; color:note.hovered ? "#227fdfff" : "transparent" }
                            contentItem: Item {
                                ControlIcon { kind:"edit"; width:15; height:15; x:1; anchors.verticalCenter:parent.verticalCenter; ink:note.tone }
                                Line {
                                    x:22; width:parent.width-x-2; anchors.verticalCenter:parent.verticalCenter
                                    objectName: "replayNote"
                                    text:stamp.automaticName ? (note.hovered ? "添加备注" : "备注") : row.record.name
                                    font.pixelSize:14; font.weight:stamp.automaticName? Font.Normal:Font.DemiBold; color:note.tone
                                    elide:Text.ElideMiddle
                                }
                            }
                            onClicked: edit.show(note,row.record,stamp.automaticName)
                        }
                    }
                    Rectangle {
                        x: library.timeWidth; y: 14
                        height: parent.height - 28; width: 1; color: Theme.borderSoft
                    }
                    Row {
                        x: library.timeWidth + 30
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !row.record.problem
                        Column {
                            Player { winner: row.record.winner ?? -1; info: row.record.first || ({"opening":[]}); ink: library.lead; rowIndex: row.index; seat: 0 }
                            Player { visible: !!row.record.tagReplay; winner: row.record.winner ?? -1; info: row.record.firstPartner || ({"opening":[]}); ink: library.lead; rowIndex: row.index; seat: 2 }
                        }
                        Line {
                            width: 44; height: row.record.tagReplay ? 164 : 82; text: (row.record.winner ?? -1) < 0 ? "VS" : ""; color: "#8f94b5"
                            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                            font.pixelSize: 13; font.italic: true; font.bold: true
                        }
                        Column {
                            Player { winner: row.record.winner ?? -1; info: row.record.second || ({"opening":[]}); ink: library.reply; rowIndex: row.index; seat: 1 }
                            Player { visible: !!row.record.tagReplay; winner: row.record.winner ?? -1; info: row.record.secondPartner || ({"opening":[]}); ink: library.reply; rowIndex: row.index; seat: 3 }
                        }
                    }
                    Column {
                        x: library.timeWidth + 30
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !!row.record.problem
                        spacing: 4
                        Line { text: row.record.name; width: row.width - library.timeWidth - 160; font.pixelSize: 16; color: Theme.text }
                        Line { text: "无法预览  ·  " + (row.record.problem || ""); color: Theme.muted }
                    }
                    Rectangle {
                        anchors.right: actions.left; anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        width: 32; height: 32; radius: width/2
                        Loader {
                            anchors.centerIn: parent
                            active: !row.departing && library.loading && library.loadingFile === String(row.record.file)
                            sourceComponent: Canvas {
                                objectName: "replayLoadingArc"
                                width: 42; height: 42
                                onPaint: {
                                    const c = getContext("2d")
                                    c.reset()
                                    c.strokeStyle = Theme.gold
                                    c.lineCap = "round"
                                    c.lineWidth = 2
                                    c.beginPath()
                                    c.arc(21,21,19,0,Math.PI * 1.5)
                                    c.stroke()
                                    c.fillStyle = "white"
                                    c.beginPath()
                                    c.arc(21,2,2,0,Math.PI * 2)
                                    c.fill()
                                }
                                RotationAnimation on rotation { from: 0; to: 360; duration: 830; loops: Animation.Infinite }
                            }
                        }
                        color: row.hovered ? stamp.tone : Qt.alpha(stamp.tone,0.1)
                        border.color: Qt.alpha(stamp.tone, row.hovered ? 0.9 : 0.45)
                        ControlIcon {
                            anchors.centerIn: parent; anchors.horizontalCenterOffset: 1
                            kind:"play"; width:15; height:15
                            ink: row.hovered ? "#15102d" : stamp.tone
                        }
                    }
                    HoverHandler { id: rowHover }
                    Column {
                        id: actions
                        readonly property bool revealed: rowHover.hovered || row.hovered || row.activeFocus
                        opacity: revealed ? 1 : 0
                        enabled: revealed
                        Behavior on opacity { NumberAnimation { duration: 90 } }
                        anchors.right: parent.right; anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        RowAction {
                            objectName: "replayDelete"
                            text: "删除"; symbol: "delete"; dangerous: true
                            onClicked: library.deleteError = library.catalog.deleteReplay(row.record.file)
                        }
                    }
                }
                onClicked: {
                    if (edit.target) edit.close()
                    else library.play(record.file)
                }
            }
            Column {
                anchors.centerIn: parent
                visible: !list.count
                spacing: 12
                ControlIcon { anchors.horizontalCenter: parent.horizontalCenter; kind: "film"; width: 48; height: 48; ink: Theme.muted }
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    color: Theme.secondary; font.pixelSize: 16
                    text: library.catalog.busy ? "正在读取录像…" : search.text.trim() || library.sourceFilter ? "没有匹配的录像"
                        : "暂无录像"
                }
                IconAction {
                    objectName: "replayShowAll"
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: !library.catalog.busy && (!!search.text.trim() || !!library.sourceFilter) && library.catalog.scanned > 0
                    text: "显示全部录像"; symbol: "reset"; caption: true
                    onClicked: { library.sourceFilter=""; search.clear(); library.filterRows(); search.forceActiveFocus() }
                }
            }
        }
        RowLayout {
            Layout.columnSpan: 2
            Layout.fillWidth: true
            spacing: 12
            Label {
                text: search.text.trim() || library.sourceFilter ? library.catalog.matched + " / " + library.catalog.scanned + " 份录像" : library.catalog.scanned + " 份录像"
                leftPadding: 12; color: "#abb5d2"; font.pixelSize: 14
            }
            Label {
                objectName: "replayEditError"
                text: library.loading ? "正在还原录像…" : edit.problem || library.deleteError || library.exporter?.error || ""
                visible: text.length > 0
                color: library.loading ? Theme.muted : Theme.error
            }
            Item { Layout.fillWidth: true }
            IconAction {
                visible: !!library.exporter && (!!library.exporter.busy || !!String(library.exporter.folder))
                symbol: library.exporter?.busy ? "close" : "folder"
                caption: true
                text: library.exporter?.pendingPortraits?.length ? "取消导出"
                    : library.exporter?.busy ? "取消导出 " + library.exporter.progress + "%" : "视频目录"
                onClicked: library.exporter.busy ? library.exporter.cancel() : Qt.openUrlExternally(library.exporter.folder)
            }
            UiButton {
                text: "取消加载"; visible: library.loading
                onClicked: {
                    library.loading = false
                    client.engine.cancel()
                }
            }
        }
    }
}
