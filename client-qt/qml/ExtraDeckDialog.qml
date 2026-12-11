import QtQuick
import QtQuick.Controls
import "Theme.js" as Theme

AnimatedDialog {
    id: dialog
    objectName: "extraDeckDialog"
    required property var cards
    required property var choices
    property var requestSerial
    signal chosen(var options, Item anchor)

    // 先按原始位置匹配，再分组排序。同名卡和同卡的多条指令都保留各自的响应索引。
    readonly property var groups: {
        if (!visible) return []
        const up = [], down = []
        cards.forEach((card, sequence) => {
            const actions = choices.filter(o => o.instance > 0
                ? o.instance === card.instance : o.sequence === sequence)
            const target = card.faceDown === false ? up : down
            target.push({card, sequence, actions})
        })
        const result = []
        for (const entries of [up, down]) {
            if (!entries.length) continue
            const available = entries.filter(e => e.actions.length)
            result.push({
                title: entries === up ? "表侧表示" : "里侧表示",
                entries: available.concat(entries.filter(e => !e.actions.length))
            })
        }
        return result
    }
    readonly property bool showSections: groups.length > 1 || cards.some(c => c.faceDown === false)
    readonly property int columns: 5
    readonly property int rows: groups.reduce((n, group) => n + Math.ceil(group.entries.length / columns), 0)
    readonly property int headings: showSections ? groups.length * 30 : 0
    required property real tileHeight
    readonly property real tileWidth: tileHeight * 177 / 254
    // 按 CardActivity 的外扩范围给每张卡四周留白，波纹不裁切也不盖住操作名。
    readonly property int waveMargin: Math.ceil(tileWidth * 12 / 80)
    readonly property int cellWidth: Math.ceil(tileWidth) + 2 * waveMargin
    readonly property int rowStep: Math.ceil(tileHeight) + 2 * waveMargin + 22
    anchors.centerIn: parent
    width: leftPadding + rightPadding + columns * cellWidth
    height: Math.min(parent.height - 32, header.implicitHeight + topPadding + bottomPadding + rows * rowStep + headings)
    modal: true
    // 收到下一条请求时立即释放模态遮罩，不拦截新场面的第一次点击。
    exit: Transition {}
    title: "我方额外卡组  ·  " + cards.length
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    rightClickEnabled: true
    onRightClicked: close()
    onOpened: view.contentY = 0
    UiButton {
        parent: dialog.header
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        implicitHeight: 28
        text: "关闭"
        onClicked: dialog.close()
    }

    Flickable {
        id: view
        anchors.fill: parent
        clip: true
        contentHeight: stack.height
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}
        Column {
            id: stack
            width: parent.width
            Repeater {
                model: dialog.groups
                delegate: Column {
                    id: section
                    required property var modelData
                    width: stack.width
                    Label {
                        visible: dialog.showSections
                        height: 30
                        text: section.modelData.title + "  " + section.modelData.entries.length
                        font.bold: true
                        color: Theme.secondary
                    }
                    Grid {
                        columns: dialog.columns
                        Repeater {
                            model: section.modelData.entries
                            delegate: Item {
                                id: entry
                                required property var modelData
                                readonly property bool playable: modelData.actions.length > 0
                                readonly property var info: modelData.card
                                readonly property string actionText: [...new Set(modelData.actions.map(o => o.action || "选择"))].join(" / ")
                                width: dialog.cellWidth
                                height: dialog.rowStep
                                HoverHandler {
                                    cursorShape: entry.playable ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onHoveredChanged: if (hovered && entry.info.code && entry.info.known !== false)
                                        client.inspectCode(entry.info.code)
                                }
                                Rectangle {
                                    anchors.fill: tile
                                    color: "#555c63"
                                    radius: 3
                                }
                                CardTile {
                                    id: tile
                                    objectName: "extraDeckCard-" + entry.modelData.sequence
                                    x: dialog.waveMargin
                                    y: dialog.waveMargin
                                    width: dialog.tileWidth
                                    height: dialog.tileHeight
                                    enabled: entry.playable
                                    faceOpacity: 1
                                    opacity: entry.playable ? 1 : 0.44
                                    activatable: entry.playable
                                    compact: true
                                    cardData: entry.info
                                    onClicked: dialog.chosen(entry.modelData.actions, tile)
                                }
                                Label {
                                    y: dialog.tileHeight + 2 * dialog.waveMargin
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: parent.width - 4
                                    text: entry.playable ? entry.actionText : entry.info.name || "未公开卡片"
                                    color: entry.playable ? Theme.available : Theme.muted
                                    font.pixelSize: 12
                                    font.bold: entry.playable
                                    elide: Text.ElideRight
                                    horizontalAlignment: Text.AlignHCenter
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
