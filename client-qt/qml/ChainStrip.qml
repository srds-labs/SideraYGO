import QtQuick
import QtQuick.Controls
import "Theme.js" as Theme

Flickable {
    id: strip
    required property var links
    readonly property bool showing: links.some(link => !link.solved)
    readonly property int gap: 8
    readonly property int columns: Math.max(4, Math.floor((width + gap) / 160))
    readonly property int step: Math.max(152, Math.floor((width + gap) / columns))
    readonly property int resolvingIndex: links.findIndex(link => link.resolving)
    property int hoveredNumber: 0
    onShowingChanged: if (!showing) hoveredNumber = 0
    readonly property var previewLink: links.find(link => link.number === hoveredNumber)
        || (current >= 0 ? links[current] : null)
    readonly property int current: {
        if (resolvingIndex >= 0) return resolvingIndex
        for (let i = links.length - 1; i >= 0; --i)
            if (!links[i].solved) return i
        return -1
    }
    visible: showing
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: Math.max(width, links.length * step - gap)
    contentHeight: height
    ScrollBar.horizontal: ScrollBar { policy: ScrollBar.AsNeeded }

    // 逆序处理时让当前环靠右，左侧留给接下来要处理的环。普通刷新保留手动滚动位置。
    function revealCurrent() {
        cancelFlick()
        const first = Math.max(0, current + 1 - columns)
        contentX = Math.min(contentWidth - width, first * step)
    }
    onCurrentChanged: Qt.callLater(revealCurrent)
    onResolvingIndexChanged: Qt.callLater(revealCurrent)
    onWidthChanged: Qt.callLater(revealCurrent)
    Repeater {
        model: strip.showing ? strip.links.length : 0
        delegate: Rectangle {
            id: entry
            required property int index
            readonly property var link: strip.links[index] || ({})
            readonly property bool resolving: link.resolving === true
            readonly property int code: link.code || 0
            readonly property var card: code ? client.cardInfo(code) : {kind: "hidden", name: "未公开卡片"}
            readonly property color side: link.player ? Theme.opponent : Theme.own
            objectName: "chainEntry-" + link.number
            x: Math.max(0, Math.floor((strip.width + strip.gap - strip.links.length * strip.step) / 2))
                + index * strip.step
            y: 2
            width: strip.step - strip.gap
            height: strip.height - 10
            radius: 7
            color: resolving ? "#494438" : hover.hovered ? Theme.button : Theme.panelRaised
            border.color: resolving ? badge.accent : hover.hovered ? side : Theme.borderSoft
            border.width: resolving ? 2 : 1
            opacity: link.solved ? 0.48 : 1
            HoverHandler {
                id: hover
                onHoveredChanged: {
                    if (hovered && entry.code) {
                        strip.hoveredNumber = entry.link.number
                        client.inspectCode(entry.code)
                    } else if (strip.hoveredNumber === entry.link.number) strip.hoveredNumber = 0
                }
            }
            CardTile {
                id: art
                x: 7
                y: Math.round((entry.height - 32 - height) / 2)
                width: Math.min(entry.width - badge.width - 20, Math.round((entry.height - 42) * 177 / 254))
                height: Math.round(width * 254 / 177)
                enabled: false
                compact: true
                muted: entry.link.negated === true
                cardData: entry.card
            }
            Column {
                x: art.x + art.width
                width: entry.width - x - 3
                y: Math.round((entry.height - 32 - height) / 2)
                spacing: 3
                DuelNumber {
                    id: badge
                    objectName: "chainNumber-" + number
                    number: entry.link.number || 0
                    width: Math.max(64, Math.min(76, Math.round(entry.width * 0.44)))
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: !entry.link.solved
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: entry.link.player ? "对方" : "我方"
                    font.pixelSize: 14; font.bold: true
                    color: entry.side
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: entry.link.solved ? "已处理" : entry.resolving ? "处理中" : entry.link.confirmed === false ? "发动中"
                        : ({1:"卡组",2:"手牌",4:"怪兽区",8:"魔陷区",16:"墓地",32:"除外",64:"额外"})[entry.link.location] || ""
                    font.pixelSize: 13
                    color: entry.resolving ? badge.accent : Theme.secondary
                }
            }
            Text {
                x: 7; width: parent.width - 14
                anchors.bottom: parent.bottom; anchors.bottomMargin: 8
                text: entry.card.name || "#" + entry.code
                font.pixelSize: 14; font.bold: true
                color: Theme.text
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
            }
        }
    }
}
