import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme
import "EffectText.js" as EffectText

Rectangle {
    id: panel
    required property var card
    signal seriesRequested(string name)
    property var referenceSearch: null
    property bool inSidebar: false
    property real sidebarOpacity: Theme.glassReadOpacity
    property bool stacked: false
    property bool showSearch: false
    signal searchRequested()
    signal settingsRequested()
    property bool standalone: false
    readonly property real detailHeight: artwork.Layout.preferredHeight + body.contentHeight
                                         + 2 * (stack.anchors.margins + stack.spacing) + 1
    property real effectPercent: Theme.duelSizes.effect
    property int printNumber: 1
    property int printCount: 1
    signal changePrint(int delta)
    property alias effectView: scroll.contentItem
    property bool locked: false
    signal lockRequested()
    property var effectLink: null
    readonly property int effectCode: inSidebar && effectLink && !effectLink.solved && !effectLink.negated
        && card.code === effectLink.code && (!card.instance || card.instance === effectLink.instance)
        && (card.effectInstance === undefined || card.effectInstance === effectLink.instance)
        ? card.code : 0
    readonly property string plainText: (card.text || "").replace(/\r\n?/g, "\n")
    readonly property string ruleText: card.ruleText ? card.ruleText.replace(/\r\n?/g, "\n") : plainText
    function effectContext(code, desc, location) {
        return Object.assign({location}, client.effectContext(code, desc))
    }
    readonly property var highlight: effectCode ? EffectText.translatedSpan(
        EffectText.linkHighlight(client,ruleText,effectLink),ruleText,plainText) : null
    // 只有当前卡的记录变化才重新读脚本，场面和倒计时刷新不重排正文。
    readonly property string usageKey: inSidebar && card.effectUses
        && (card.effectUses.length || EffectText.hasCountLimit(ruleText))
        ? JSON.stringify([card.code,card.effectUses]) : ""
    // 计数从 0 开始，只有卡文写明多次上限的对局卡片才需要提前读取注册。
    readonly property var counters: {
        if (!usageKey || !EffectText.hasCountLimit(ruleText)) return []
        const [code, uses] = JSON.parse(usageKey)
        const counts = EffectText.effectCounters(ruleText, effectContext(code,0,0), uses)
        const result = []
        for (const counter of counts) {
            const part = EffectText.translatedSpan(counter,ruleText,plainText)
            if (part) result.push(Object.assign({},part,{count:counter.count,limit:counter.limit}))
        }
        return result
    }
    readonly property var usedSpans: {
        const spans = []
        if (!usageKey) return spans
        const [code, uses] = JSON.parse(usageKey)
        for (const use of uses) {
            const context = effectContext(code, EffectText.usageDescription(code,use.description), use.location)
            const part = EffectText.translatedSpan(EffectText.locate(ruleText, context,
                use.description, use.selectedOption, use),ruleText,plainText)
            if (part && !counters.some(s => s.start === part.start) && !spans.some(s => s.start === part.start)) spans.push(part)
        }
        return spans
    }
    // 选项正在发动时，整条效果的已用标记也等到结算后再显示。
    readonly property var visibleUsedSpans: highlight
        ? usedSpans.filter(s => s.end <= highlight.start || s.start >= highlight.end) : usedSpans
    color: inSidebar ? "transparent" : Theme.surface(Window.window)
    radius: inSidebar ? Theme.glassRadius : 15
    border.color: inSidebar ? "transparent" : Theme.border
    AstralGlass {
        anchors.fill: parent
        visible: panel.inSidebar
        objectName: "detailGlass"
        tintOpacity: panel.sidebarOpacity
    }

    ColumnLayout {
        id: stack
        anchors.fill: parent
        anchors.margins: panel.stacked ? 10 : panel.inSidebar ? 8 : 12
        spacing: panel.stacked ? 10 : panel.inSidebar ? 6 : 8
        // 切卡时保持图高，基本资料按内容增减行数。
        readonly property int sidebarImageWidth: panel.stacked
            ? Math.floor(Math.min(width*0.71,height*0.30*177/254)) : panel.standalone ? 156
            : Math.floor(Math.min(Math.max(81, width * 0.38), Math.max(120, height - 338) * 177 / 254, 126))
        GridLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            columns: panel.inSidebar && !panel.stacked ? 2 : 1
            columnSpacing: 10
            rowSpacing: stack.spacing
            Item {
                id: artwork
                Layout.alignment: Qt.AlignHCenter | Qt.AlignTop
                Layout.preferredWidth: panel.inSidebar
                    ? stack.sidebarImageWidth
                    : Math.max(30, Math.floor(Math.min(stack.width * 0.8, stack.height * 0.32)))
                Layout.preferredHeight: Math.round(Layout.preferredWidth * 254 / 177)
                Layout.minimumWidth: 0; Layout.minimumHeight: 0
                CardTile {
                    objectName: panel.inSidebar ? "detailArtwork" : "editorArtwork"
                    anchors.fill: parent; enabled: false; knownBackAmount: 0
                    cardData: !panel.card.name ? {kind: "hidden"} : panel.card.image ? panel.card
                        : Object.assign({}, panel.card, {typeLabel: facts.category.label})
                }
                HoverHandler { id: artHover; enabled: panel.printCount > 1 }
                Repeater {
                    model: panel.printCount > 1 ? 2 : 0
                    IconAction {
                        required property int index
                        objectName: index ? "nextArtwork" : "previousArtwork"
                        anchors.verticalCenter: parent.verticalCenter
                        x: index ? parent.width-width : 0
                        width: 28; height: 42; iconSize: 10
                        opacity: hovered || visualFocus ? 1 : artHover.hovered ? 0.82 : 0.54
                        Behavior on opacity { NumberAnimation { duration: 100 } }
                        text: index ? "下一幅" : "上一幅"
                        symbol: index ? "forward" : "back"
                        background: Rectangle {
                            anchors.centerIn:parent; width:15; height:21; radius:7
                            color:parent.hovered ? "#e5162a3c" : "#a7071729"
                        }
                        onClicked: panel.changePrint(index ? 1 : -1)
                    }
                }
                Label {
                    visible: panel.printCount>1
                    anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
                    padding:2; font.pixelSize:11; color: Theme.text
                    background: Rectangle { radius:3; color:"#df091528" }
                    objectName: "artworkIndex"
                    text: panel.printNumber + "/" + panel.printCount
                }
            }
            Flickable {
                id: factsView
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                objectName: panel.inSidebar ? "detailFactsView" : "editorFactsView"
                // 外层已按窗口等比缩放。侧栏变宽后，整组资料再利用新增的空间。
                readonly property real preferredScale: panel.stacked ? 1 : Math.max(1, Math.min(1.22,
                    panel.inSidebar ? Math.min(width / 170, artwork.height / 136) : width / 280))
                // 先定排版宽度，再按实际行高等比适配，避免缩放和换行互相影响。
                // 对局仅限制最长资料的高度。用上限计算缩放，避免依赖自身实际高度。
                readonly property int heightLimit: Math.floor(stack.height * 0.28)
                readonly property real factsScale: panel.stacked
                    ? Math.min(1, heightLimit / Math.max(1, facts.firstRowHeight))
                    : panel.inSidebar
                        ? Math.min(width / Math.max(1, facts.width), Math.max(0, height - 1) / Math.max(1, facts.firstRowHeight))
                        : preferredScale
                implicitHeight: panel.stacked ? Math.min(contentHeight, heightLimit)
                    : panel.inSidebar ? artwork.Layout.preferredHeight : contentHeight
                contentWidth: width; contentHeight: Math.ceil(facts.implicitHeight * factsScale)
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                interactive: panel.inSidebar && contentHeight > height
                ScrollBar.vertical: ScrollBar { policy: factsView.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
                readonly property string identity: [panel.card.instance, panel.card.code, panel.card.name].join("/")
                onIdentityChanged: contentY = 0
                CardFacts {
                    id: facts
                    onSeriesRequested: name => panel.seriesRequested(name)
                    transformOrigin: Item.TopLeft
                    scale: factsView.factsScale
                    width: Math.max(inSidebar && pendulum ? pairedStatsWidth : 0, factsView.width / factsView.preferredScale)
                    card: {
                        const card = panel.card
                        if (card.known === false || card.kind === "hidden") return {name: "未公开卡片"}
                        // 对局实例的基本资料按卡面显示，效果标记仍跟随原实例。
                        return panel.inSidebar && card.instance && card.code ? client.cardDetails(card.code) : card
                    }
                    inSidebar: panel.inSidebar
                    duelReader: panel.stacked
                }
            }
        }
        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderSoft }
        ScrollView {
            id: scroll
            objectName: panel.inSidebar ? "detailEffectScroll" : "editorEffectScroll"
            Layout.minimumWidth: 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 0
            clip: true
            contentWidth: availableWidth
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            ScrollBar.vertical: SideraScrollBar {
                anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
            }
            // 隔开 ScrollView 对 TextArea 光标的自动跟随，结算换色时保留阅读位置。
            Item {
                implicitHeight: body.contentHeight
                width: scroll.availableWidth
                TextArea {
                    id: body
                    width: parent.width
                    objectName: panel.inSidebar ? "cardEffectText" : "editorEffectText"
                    readonly property var series: facts.card.textSeries || []
                    // 组卡时也可以从本卡的自引查找记述它的卡。
                    readonly property var cardLinks: panel.referenceSearch && facts.card.code
                        ? Object.assign({}, facts.card.textCards, { [facts.card.name]: facts.card.code })
                        : facts.card.textCards || {}
                    readonly property var documentLayout: EffectText.layout(panel.plainText, panel.highlight,
                        panel.visibleUsedSpans, font.pixelSize, series, cardLinks, facts.pendulum, panel.stacked, panel.counters)
                    // 同一份富文本写回 TextArea 也会重置滚动位置。先按字符串值过滤场面刷新。
                    readonly property string effectHtml: documentLayout.html
                    text: effectHtml
                    onLinkActivated: link => {
                        const match = /^(card|series):(\d+)$/.exec(link)
                        if (!match) return
                        const id = Number(match[2])
                        if (match[1] === "series") {
                            if (series[id]) panel.seriesRequested(series[id])
                        } else if (panel.referenceSearch) panel.referenceSearch(id)
                        else panel.Window.window?.showCardReference?.(panel,id)
                    }
                    HoverHandler { cursorShape: body.hoveredLink ? Qt.PointingHandCursor : Qt.IBeamCursor }
                    placeholderText: panel.inSidebar ? "悬停卡片查看详情" : ""
                    readOnly: true
                    selectByMouse: true
                    activeFocusOnPress: false
                    cursorVisible: false
                    cursorDelegate: Item {}
                    textFormat: TextEdit.RichText
                    wrapMode: TextEdit.Wrap
                    color: Theme.secondary
                    font.weight: Font.Normal
                    font.letterSpacing: panel.stacked ? 0.4 : 0
                    font.pixelSize: panel.inSidebar ? Math.round((panel.stacked ? 22 : 18) * panel.effectPercent / 100) : 14
                    padding: 0
                    rightPadding: Math.max(panel.inSidebar ? 5 : 6, scroll.effectiveScrollBarWidth)
                    background: null
                    function sourceLine(start) {
                        // 换行、字号或高亮变化都会更新富文本布局。
                        const layout = [text, width, contentHeight]
                        return positionToRectangle(Math.min(length, documentLayout.positions[start] ?? 0))
                    }
                    Repeater {
                        model: body.documentLayout.dividers
                        delegate: Rectangle {
                            required property var modelData
                            objectName: modelData.split ? "pendulumDivider" : "effectDivider"
                            y: Math.round(body.sourceLine(modelData.start).y - modelData.gap / 2)
                            width: body.width - body.rightPadding
                            height: 1
                            color: modelData.split ? "#6395ae" : "#3a506b"
                            Rectangle {
                                visible: parent.modelData.split
                                anchors.centerIn: parent
                                width: 7; height: 7; rotation: 45
                                color: "#79daca"; border.color: Theme.panel
                            }
                        }
                    }
                    component EffectMark: Item {
                        required property var span
                        property bool active: false
                        visible: !!span
                        width: body.font.pixelSize
                        height: line.height
                        y: line.y
                        readonly property rect line: body.sourceLine(span?.start || 0)
                        Rectangle {
                            width:16; height:16; radius:8; scale: parent.width / 20
                            anchors.centerIn: parent
                            visible: !parent.active
                            color: "#70e6bd"
                        }
                        Canvas {
                            anchors.centerIn: parent
                            width:16; height:16; scale: parent.width / 20
                            onPaint: {
                                const c=getContext("2d")
                                c.reset()
                                c.beginPath()
                                if (parent.active) {
                                    c.fillStyle="#ffda78"
                                    c.moveTo(2,1.5); c.lineTo(13,8); c.lineTo(2,14.5); c.fill()
                                } else {
                                    c.strokeStyle="#0d2934"; c.lineWidth=2.2; c.lineCap="round"; c.lineJoin="round"
                                    c.moveTo(3.5,8.5); c.lineTo(6.5,11.5); c.lineTo(12.5,4.5); c.stroke()
                                }
                            }
                        }
                    }
                    EffectMark { objectName: "effectHighlight"; active: true; span: panel.highlight }
                    Repeater {
                        model: panel.counters
                        delegate: Item {
                            id: counter
                            required property var modelData
                            objectName: "effectCounter-"+modelData.start
                            readonly property rect line: body.sourceLine(modelData.start)
                            readonly property bool active: panel.highlight?.start===modelData.start
                            readonly property bool full: modelData.count===modelData.limit
                            readonly property bool numbered: /^[①-⑳]/.test(modelData.text)
                            readonly property int unit: body.font.pixelSize
                            readonly property color ink: active ? "#ffda78" : full ? "#a2b5cc"
                                : modelData.count ? "#78e7ff" : "#a9d8f7"
                            x: active ? unit : 0
                            y: line.y
                            height: line.height
                            Text {
                                visible: counter.numbered
                                text: counter.modelData.text[0]
                                color: counter.ink
                                font.family: body.font.family
                                font.pixelSize: counter.unit
                                font.bold: true
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Rectangle {
                                x: counter.numbered ? Math.round(counter.unit*1.25) : 0
                                width: Math.round(counter.unit*1.95)
                                height: counter.unit
                                radius: Math.round(height/4)
                                anchors.verticalCenter: parent.verticalCenter
                                color: counter.active ? "#493b25" : counter.full ? "#202e42" : "#1d405f"
                                border.color: counter.active ? "#997943" : counter.full ? "#43556b" : "#416c8e"
                                Row {
                                    anchors.centerIn: parent
                                    spacing: Math.max(1,Math.round(counter.unit*0.09))
                                    Repeater {
                                        model: [counter.modelData.count,"/",counter.modelData.limit]
                                        delegate: Text {
                                            required property int index
                                            required property var modelData
                                            text: modelData
                                            font.family: "Segoe UI"
                                            font.pixelSize: Math.round(counter.unit*(counter.modelData.limit>9 ? 0.58 : 0.74))
                                            font.weight: index ? Font.DemiBold : Font.Bold
                                            color: counter.ink
                                            opacity: index===1 ? 0.6 : index===2 ? 0.86 : 1
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Repeater {
                        model: panel.visibleUsedSpans
                        delegate: EffectMark {
                            required property var modelData
                            objectName: "usedEffect-" + modelData.start
                            span: modelData
                        }
                    }
                    function revealEffect() {
                        const span = panel.highlight
                        if (!span) return
                        const first = sourceLine(span.start)
                        const view = scroll.contentItem
                        view.contentY = Math.max(0, Math.min(first.y, view.contentHeight - view.height))
                    }
                    readonly property string revealKey: panel.highlight
                        ? [panel.effectCode, panel.effectLink?.instance, panel.effectLink?.number,
                           panel.highlight.start, panel.highlight.end].join("/") : ""
                    onRevealKeyChanged: if (revealKey) Qt.callLater(revealEffect)
                    onContentHeightChanged: if (panel.highlight) Qt.callLater(revealEffect)
                    onWidthChanged: if (panel.highlight) Qt.callLater(revealEffect)
                    Connections {
                        target: panel
                        function onPlainTextChanged() { scroll.contentItem.contentY = 0 }
                    }
                }
            }
        }
        RowLayout {
            visible: panel.showSearch
            Layout.fillWidth: true; Layout.preferredHeight: 26
            uniformCellSizes: panel.stacked
            IconAction {
                objectName: panel.showSearch ? "detailLock" : ""
                Layout.fillWidth: panel.stacked
                font.pixelSize: panel.stacked ? 16 : 14
                symbol: "pin"; text: panel.locked ? "解锁" : "锁定"; caption: true
                checked: panel.locked
                hint: panel.locked ? "解锁「" + panel.card.name + "」" : "锁定当前卡片"
                enabled: panel.locked || !!panel.card.code
                Layout.preferredHeight: 26
                onClicked: panel.lockRequested()
            }
            IconAction {
                objectName: panel.showSearch ? "searchButton" : ""
                font.pixelSize: panel.stacked ? 16 : 14
                symbol: "search"; text: panel.width < 300 ? "查卡" : "卡片查询"; caption: true
                Layout.fillWidth: true; Layout.preferredHeight: 26
                enabled: client.cardCount > 0
                onClicked: panel.searchRequested()
            }
            IconAction {
                id: settingsButton
                objectName: panel.showSearch ? "duelSettings" : ""
                Layout.fillWidth: true; Layout.preferredHeight: 26
                font.pixelSize: panel.stacked ? 16 : 14
                symbol: "settings"; text: "设置"; caption: true
                graphic: HomeIcon { glyph: 6; width: settingsButton.iconSize; ink: settingsButton.ink }
                onClicked: panel.settingsRequested()
            }
        }
    }
}
