import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme
import "CardTypes.js" as CardTypes

AnimatedDialog {
    id: dialog
    objectName: "seriesDialog"
    modal: true
    focus: true
    duelPanel: true
    inlineHeading: true
    readonly property bool browsing: searchable && !query.text.trim()
    readonly property bool showRecentCards: visible && searchable && (client.session.inDuel || client.session.replayMode)
    readonly property int historyHeight: opponent.implicitHeight + own.implicitHeight
        + (opponent.codes.length && own.codes.length ? 12 : 0)
    readonly property int browseHeight: 76 + (historyHeight ? historyHeight + 12 : 0)
    width: Math.min(840, parent.width - 32)
    height: Math.min(browsing ? browseHeight : searchable && !matches.length ? 140 : 580, parent.height - 32)
    // 展开结果时固定输入框，清空后回到原处。
    y: presentationCenter.y - Math.min(parent.height - 32, searchable ? Math.max(580,browseHeight) : 580) / 2
    property bool searchable: false
    signal seriesRequested(string name, int code)
    property var matches: []
    readonly property var rows: CardTypes.groupPrints(matches)
    readonly property var chosen: rows[results.currentIndex]
    property int printIndex: 0
    onMatchesChanged: printIndex = 0
    // 预览使用本地卡库记录，不替换场上正在读的卡片或其效果状态。
    function selectCode(code) {
        const row = rows.findIndex(group => group.prints.some(c => c.code === code))
        results.currentIndex = rows.length ? Math.max(0,row) : -1
        printIndex = row < 0 ? 0 : rows[row].prints.findIndex(c => c.code === code)
    }
    function lookup(name, code) {
        matches = client.deckSearchRows("", {series:name}, null)
        title = "「" + name + "」"
        selectCode(code)
        if (!visible) open()
        else Qt.callLater(revealSelection)
    }
    function revealSelection() {
        if (results.currentIndex >= 0) results.positionViewAtIndex(results.currentIndex,ListView.Center)
    }
    onOpened: {
        if (searchable) query.forceActiveFocus()
        else revealSelection()
    }
    onClosed: {
        query.clear()
        matches = []
    }
    ColumnLayout {
        anchors.fill: parent
        spacing: 12
        RowLayout {
            Label {
                text: dialog.title; textFormat: Text.PlainText
                font.pixelSize: 20; font.bold: true; color: Theme.own
            }
            SearchInput {
                id: query
                objectName: "homeSearchInput"
                clearName: "clearHomeSearch"
                visible: dialog.searchable
                Layout.fillWidth: true; Layout.leftMargin: 12; Layout.rightMargin: 8
                placeholderText: "输入卡名或效果文本"
                font.pixelSize: 15
                onTextChanged: {
                    const term = text.trim()
                    dialog.matches = term ? client.searchRows(term) : []
                    results.currentIndex = dialog.matches.length ? 0 : -1
                    results.positionViewAtBeginning()
                }
                Keys.onDownPressed: event => { event.accepted = !inputMethodComposing; if (event.accepted) results.incrementCurrentIndex() }
                Keys.onUpPressed: event => { event.accepted = !inputMethodComposing; if (event.accepted) results.decrementCurrentIndex() }
            }
            Label {
                objectName: "searchResultCount"
                visible: !dialog.searchable || dialog.rows.length > 0
                Layout.fillWidth: !dialog.searchable
                Layout.preferredWidth: 92
                horizontalAlignment: dialog.searchable ? Text.AlignHCenter : Text.AlignLeft
                text: (dialog.searchable && dialog.matches.length === 100 ? "显示前 " : "") + dialog.rows.length + " 张"
                color: Theme.secondary
            }
            IconAction { symbol: "close"; text: "关闭"; onClicked: dialog.close() }
        }
        RowLayout {
            Layout.fillWidth: true; Layout.fillHeight: true
            visible: !dialog.searchable || results.count > 0
            spacing: 14
            ListView {
                id: results
                objectName: dialog.searchable ? "homeSearchResults" : "seriesResults"
                Layout.preferredWidth: 342; Layout.fillHeight: true
                clip: true
                // 结果数量变化只增减末尾行。每行按 index 读取新卡片，保留可见控件。
                ListModel { id: slots }
                readonly property int wanted: dialog.rows.length
                onWantedChanged: {
                    if (wanted < slots.count) slots.remove(wanted, slots.count - wanted)
                    else if (wanted > slots.count)
                        slots.append(Array.from({length: wanted - slots.count}, () => ({slot: true})))
                }
                model: slots
                onCurrentIndexChanged: dialog.printIndex = 0
                spacing: 4
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: SideraScrollBar {}
                WheelHandler {
                    target: null
                    enabled: results.contentHeight > results.height
                    onWheel: event => {
                        // 每格滚动一条普通结果，直接累加，避免连滚时覆盖尚未走完的位移。
                        const delta = event.pixelDelta.y || event.angleDelta.y / 120 * (CardSearchResult.RowHeight + results.spacing)
                        if (!delta) return
                        results.cancelFlick()
                        const bottom = results.originY + results.contentHeight - results.height
                        results.contentY = Math.max(results.originY, Math.min(bottom, results.contentY - delta))
                        event.accepted = true
                    }
                }
                delegate: CardSearchResult {
                    required property int index
                    readonly property var entry: dialog.rows[index]
                    modelData: !entry ? ({name:""}) : entry.image !== undefined ? entry
                        : Object.assign({},client.cardInfo(entry.code),entry)
                    groupTitle: {
                        const previous = dialog.rows[index-1]
                        if (modelData.mentioned && !previous?.mentioned) return "记述卡名"
                        if (modelData.textMatch && previous && !previous.textMatch) return "效果文本"
                        return ""
                    }
                    selected: ListView.isCurrentItem
                    onClicked: results.currentIndex = index
                }
            }
            Loader {
                Layout.fillWidth: true; Layout.fillHeight: true
                active: results.currentIndex >= 0 && !!dialog.chosen
                sourceComponent: CardInformationPanel {
                    objectName: dialog.searchable ? "homeSearchPreview" : "seriesPreview"
                    inSidebar: true
                    readonly property var selectedPrint: dialog.chosen?.prints?.[dialog.printIndex] || dialog.chosen
                    card: !selectedPrint ? ({}) : selectedPrint.text !== undefined ? selectedPrint
                        : Object.assign({},client.cardDetails(selectedPrint.code),selectedPrint)
                    printCount: dialog.chosen?.prints?.length || 1
                    printNumber: dialog.printIndex + 1
                    onChangePrint: delta => dialog.printIndex = (dialog.printIndex + delta + printCount) % printCount
                    onSeriesRequested: name => {
                        if (dialog.searchable) dialog.seriesRequested(name,card.code)
                        else dialog.lookup(name,card.code)
                    }
                }
            }
            Label {
                Layout.fillWidth: true; visible: !results.count
                text: "卡库中暂无该系列卡片"; color: Theme.muted
            }
        }
        Flickable {
            visible: dialog.browsing && dialog.historyHeight>0
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumHeight: 0
            contentHeight: dialog.historyHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: SideraScrollBar {}
            PublicCardGrid {
                id: opponent
                objectName: "recentOpponent"
                width: parent.width
                title: "对方最近公开"
                codes: dialog.showRecentCards ? client.session.recentOpponentCards : []
                onSeriesRequested: name => dialog.seriesRequested(name,selectedCode)
            }
            PublicCardGrid {
                id: own
                objectName: "recentOwn"
                y: opponent.height ? opponent.height+12 : 0
                width: parent.width
                title: "我方最近公开"
                accent: Theme.own
                codes: dialog.showRecentCards ? client.session.recentOwnCards : []
                onSeriesRequested: name => dialog.seriesRequested(name,selectedCode)
            }
        }
        Label {
            visible: dialog.searchable && !dialog.browsing && !results.count
            Layout.fillWidth: true; Layout.fillHeight: true
            text: "没有找到匹配的卡片"
            color: Theme.secondary
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
}
