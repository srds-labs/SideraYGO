import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme
import "CardTypes.js" as CardTypes

AnimatedDialog {
    id: dialog
    objectName: "cardReferenceDialog"
    modal: true
    focus: true
    duelPanel: true
    inlineHeading: true
    width: Math.min(mentions.length ? 840 : 510, parent.width - 32)
    height: Math.min(630, parent.height - 32, mentions.length ? 580 : Math.max(380, 86 + (preview.item?.detailHeight || 0)))

    // 查卡和对局共用一扇预览窗，不改变原卡和场上效果状态。
    property Item origin: null
    property var historyCard: null
    property var trail: []
    readonly property var page: trail[trail.length-1]
    readonly property int targetCode: page?.code || 0
    readonly property var target: targetCode ? client.cardDetails(targetCode) : ({name:""})
    readonly property var mentions: targetCode ? CardTypes.groupPrints(client.cardsMentioning(targetCode)) : []
    readonly property var selectedGroup: mentions[page?.selected]
    function select(index, printIndex = 0) {
        trail = trail.slice(0,-1).concat([{code:targetCode, selected:index, printIndex}])
    }
    function showCard(source, code) {
        if (!visible) {
            origin = source
            const ref=source?.previewContext
            historyCard=ref && [0,1].includes(ref.player)
                ? client.refreshEffectUses(client.cardDetails(code),ref) : null
        }
        if (page && preview.item) {
            page.scroll = preview.item.effectView.contentY
            page.list = mentionsView.contentY-mentionsView.originY
        }
        const index = trail.findIndex(entry => entry.code === code)
        const previous = index < 0 ? trail : trail.slice(0,index)
        trail = previous.concat([{code, selected:-1}])
        if (!visible) open()
    }
    function back() {
        if (trail.length <= 1) { close(); return }
        trail = trail.slice(0,-1)
        const returning = page
        Qt.callLater(function() {
            if (page !== returning || !preview.item) return
            const view=preview.item.effectView
            view.contentY=Math.max(0,Math.min(returning.scroll || 0,view.contentHeight-view.height))
            mentionsView.forceLayout()
            mentionsView.contentY=mentionsView.originY+Math.max(0,Math.min(returning.list || 0,mentionsView.contentHeight-mentionsView.height))
        })
    }
    onClosed: {
        trail = []
        origin = null
        historyCard = null
    }
    Connections {
        target: client.session
        enabled: !!dialog.historyCard
        function onStateChanged() {
            if (dialog.historyCard) dialog.historyCard=client.refreshEffectUses(dialog.historyCard)
        }
    }
    ColumnLayout {
        anchors.fill: parent
        spacing: 10
        RowLayout {
            Layout.fillWidth: true
            IconAction {
                symbol: "back"
                objectName: "referenceBack"
                visible: dialog.trail.length > 1
                text: "返回"
                onClicked: dialog.back()
            }
            Label {
                Layout.fillWidth: true
                text: "卡片详情"
                color: Theme.text; font.pixelSize: 18; font.bold: true
            }
            IconAction { symbol: "close"; text: "关闭"; onClicked: dialog.close() }
        }
        RowLayout {
            Layout.fillWidth: true; Layout.fillHeight: true
            spacing: 14
            ColumnLayout {
                visible: dialog.mentions.length > 0
                Layout.fillWidth: false
                Layout.preferredWidth: 342
                Layout.maximumWidth: 342
                Layout.fillHeight: true
                spacing: 10
                CardSearchResult {
                    objectName: "referenceTarget"
                    Layout.fillWidth: true
                    modelData: dialog.target
                    selected: dialog.page?.selected === -1
                    onClicked: dialog.select(-1)
                }
                Label {
                    text: "记述此卡名的卡  ·  " + dialog.mentions.length + " 张"
                    color: Theme.secondary; font.pixelSize: 14
                }
                ListView {
                    id: mentionsView
                    objectName: "referenceMentions"
                    Layout.fillWidth: true; Layout.fillHeight: true
                    clip: true; spacing: 4
                    model: dialog.mentions
                    currentIndex: dialog.page?.selected ?? -1
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: SideraScrollBar {}
                    delegate: CardSearchResult {
                        required property int index
                        selected: dialog.page?.selected === index
                        onClicked: dialog.select(index)
                    }
                }
            }
            Loader {
                id: preview
                Layout.fillWidth: true; Layout.fillHeight: true
                active: dialog.trail.length > 0
                sourceComponent: CardInformationPanel {
                    objectName: "referencePreview"
                    inSidebar: true
                    standalone: !dialog.mentions.length
                    printCount: dialog.selectedGroup?.prints.length || 1
                    printNumber: (dialog.page?.printIndex || 0) + 1
                    card: dialog.selectedGroup?.prints[printNumber-1]
                        || (dialog.historyCard?.code===dialog.targetCode ? dialog.historyCard : dialog.target)
                    onChangePrint: delta => dialog.select(dialog.page.selected,(printNumber-1+delta+printCount)%printCount)
                    onSeriesRequested: name => {
                        dialog.origin?.seriesRequested(name)
                        dialog.close()
                    }
                }
            }
        }
    }
}
