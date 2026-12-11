import QtQuick
import QtQuick.Controls
import "Theme.js" as Theme

Item {
    id: grid
    required property var editor
    required property Item dragLayer
    signal inspect(var card)

    readonly property var sections: visible ? editor.sections : []
    readonly property int gap: width >= 800 ? 4 : 3
    readonly property int inset: 10
    readonly property int heading: height >= 700 ? 44 : 36
    readonly property int zoneGap: 8
    readonly property int mainCount: sections.length ? Math.min(60, sections[0].cards.length) : 0
    readonly property int available: height - 3 * (heading + inset) - 2 * zoneGap
    // 以 10 × 4 主卡和两行 15 张为基准，宽屏多出的空间给检索区。
    readonly property real maximumSpan: 2 * inset + (available + 16) * 177 / 254 / (4 / 10 + 2 / 15)

    // 同时预算行数和列数，较高的窗口允许多排一行，避免末行只放一张。
    function fit(rows) {
        const columns = Math.ceil(Math.max(40, mainCount) / rows)
        const span = width - 2 * inset + gap
        const small = Math.max(10, Math.floor(Math.min(span, maximumSpan - 2 * inset) / 15) - gap)
        const smallHeight = Math.round(small * 254 / 177)
        const rowHeight = (available - 2 * smallHeight + gap) / rows - gap
        const large = Math.max(10, Math.floor(Math.min(span / columns - gap, rowHeight * 177 / 254)))
        return {rows, columns, large, small}
    }
    readonly property var layout: {
        let best = fit(4)
        if (mainCount > 40 || height > width * 1.25) {
            const five = fit(5)
            if (five.large > best.large) best = five
        }
        if (mainCount >= 55) {
            const six = fit(6)
            if (six.large > best.large) best = six
        }
        return best
    }
    readonly property int smallHeight: Math.round(layout.small * 254 / 177)
    readonly property int rowGap: Math.max(gap, Math.min(9,
        Math.floor((available - 2 * smallHeight - layout.rows * Math.round(layout.large * 254 / 177)) / (layout.rows - 1))))
    readonly property int mainHeight: layout.rows * (Math.round(layout.large * 254 / 177) + rowGap) - rowGap
    readonly property int spare: Math.max(0, available - mainHeight - 2 * smallHeight)
    readonly property int shortSection: heading + smallHeight + inset + Math.floor(spare / 4)

    Repeater {
        model: grid.sections
        delegate: Rectangle {
            id: section
            required property var modelData
            required property int index
            readonly property int zoneIndex: index
            readonly property int columns: index === 0 ? grid.layout.columns : 15
            readonly property int tileWidth: index === 0 ? grid.layout.large : grid.layout.small
            readonly property int tileHeight: Math.round(tileWidth * 254 / 177)
            readonly property color accent: [Theme.own, Theme.gold, Theme.link][index]
            width: grid.width
            height: index === 0 ? grid.height - 2 * (grid.shortSection + grid.zoneGap) : grid.shortSection
            y: index === 0 ? 0 : grid.height - height - (2 - index) * (height + grid.zoneGap)
            color: drop.containsDrag ? Theme.chatOwn : Theme.input
            radius: 8
            border.color: drop.containsDrag ? accent : "#404b55"

            Rectangle {
                x: 1; y: 1
                width: parent.width - 2
                height: grid.heading - 7
                radius: 7
                color: Theme.buttonDisabled
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 8; color: parent.color }
            }
            Row {
                x: grid.inset + 2
                height: grid.heading - 6
                spacing: 9
                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 3; height: 14; radius: 1; color: section.accent }
                Label { anchors.verticalCenter: parent.verticalCenter; text: section.modelData.name; color: Theme.text; font.pixelSize: 14; font.bold: true }
                Label { anchors.verticalCenter: parent.verticalCenter; text: section.modelData.cards.length; color: section.accent; font.pixelSize: 16; font.bold: true }
            }
            Row {
                visible: section.index === 0
                anchors.right: parent.right
                anchors.rightMargin: grid.inset + 2
                height: grid.heading - 6
                spacing: 16
                Repeater {
                    model: ["怪兽", "魔法", "陷阱"]
                    delegate: Label {
                        required property int index
                        required property string modelData
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData + "  " + section.modelData.cards.filter(c => c.type & (1 << index)).length
                        color: ["#e1bd92", Theme.own, "#e5aeca"][index]
                        font.pixelSize: 12
                    }
                }
            }
            GridView {
                id: cards
                objectName: "editorZone-" + section.index
                cellWidth: section.tileWidth + grid.gap
                readonly property int rowGap: section.index === 0 ? grid.rowGap : grid.gap
                cellHeight: section.tileHeight + rowGap
                width: cellWidth * section.columns
                height: cellHeight * (section.index === 0 ? grid.layout.rows : 1)
                x: Math.round((parent.width - width + grid.gap) / 2)
                y: grid.heading + Math.max(0, Math.floor((parent.height - grid.heading - grid.inset - height + rowGap) / 2))
                clip: true
                model: section.modelData.cards
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}
                delegate: Item {
                    id: deckCard
                    required property var modelData
                    required property int index
                    width: section.tileWidth
                    height: section.tileHeight
                    Item {
                        id: proxy
                        width: section.tileWidth
                        height: section.tileHeight
                        z: 1000
                        property int fromZone: section.zoneIndex
                        property int fromIndex: deckCard.index
                        property int code: deckCard.modelData.code
                        Drag.active: mouse.drag.active; Drag.source: proxy; Drag.keys: ["deckCard"]
                        Drag.hotSpot.x: width/2; Drag.hotSpot.y: height/2
                        states: State { when: mouse.drag.active; ParentChange { target: proxy; parent: grid.dragLayer } }
                        CardTile {
                            anchors.fill: parent
                            compact: true
                            cardData: deckCard.modelData
                            edgeColor: mouse.containsMouse ? section.accent : Theme.input
                        }
                        DeckLimitMarker {
                            objectName: "deckLimit-" + section.index + "-" + deckCard.index
                            x: 1; y: 1
                            limit: deckCard.modelData.limit
                        }
                    }
                    MouseArea {
                        id: mouse
                        objectName: "editorCardMouse-" + section.index + "-" + deckCard.index
                        preventStealing: true
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        z: 1001
                        drag.target: proxy
                        onEntered: grid.inspect(deckCard.modelData)
                        onReleased: { if (drag.active) proxy.Drag.drop(); proxy.x = 0; proxy.y = 0 }
                        onClicked: event => {
                            grid.inspect(deckCard.modelData)
                            if (event.button !== Qt.RightButton) return
                            if (grid.editor.siding) {
                                const extra = Number(deckCard.modelData.type) & (0x40 | 0x2000 | 0x800000 | 0x4000000)
                                grid.editor.move(section.index, deckCard.index, section.index === 2 ? (extra ? 1 : 0) : 2)
                            } else grid.editor.remove(section.index, deckCard.index)
                        }
                    }
                }
            }
            Label {
                visible: cards.count === 0
                anchors.centerIn: cards
                text: "拖入卡片"
                color: Theme.muted
            }
            DropArea {
                id: drop; objectName: "editorDrop-"+section.zoneIndex; anchors.fill: parent; keys: ["deckCard","searchCard"]
                onDropped: event=>{
                    if(!grid.enabled)return
                    const source=event.source
                    // 延后修改模型，避免在正在处理拖放的委托中销毁它自身。
                    const from=source.fromZone,at=source.fromIndex,code=source.code,to=section.zoneIndex
                    Qt.callLater(()=>{if(from>=0)grid.editor.move(from,at,to);else grid.editor.add(code,to)})
                    event.acceptProposedAction()
                }
            }
        }
    }
}
