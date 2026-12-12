import "Theme.js" as Theme
import QtQuick

Item {
    id: status
    property var cardData: ({})
    property bool monsterZone: true
    property bool opponent: false
    property int pendulumSide: -1
    readonly property bool known: !!cardData.code && !cardData.empty && cardData.known !== false
    readonly property bool visibleStatus: known && !(opponent && cardData.faceDown)
    readonly property bool monster: monsterZone && known && (Number(cardData.type) & 1) !== 0
    readonly property bool negated: visibleStatus && !cardData.faceDown && (Number(cardData.status) & 0x4000001) !== 0
    // 里侧时不沿用翻面前的临时加成；卡面原始值不受对局查询覆盖。
    readonly property var attack: cardData.faceDown ? cardData.printedAttack : cardData.attack
    readonly property var defense: cardData.faceDown ? cardData.printedDefense : cardData.defense
    readonly property bool link: (Number(cardData.type) & 0x4000000) !== 0
    readonly property bool xyz: (Number(cardData.type) & 0x800000) !== 0
    function number(v) {
        return v === undefined || v < 0 ? "?" : String(v);
    }
    function valueColor(v, base) {
        return v > base ? Theme.increased : v < base ? Theme.decreased : Theme.number;
    }
    MetricBadge {
        id: stats
        color: Qt.alpha(Theme.badge, 1)
        visible: status.monster
        anchors.horizontalCenter: parent.horizontalCenter
        y: status.opponent ? 0 : parent.height - height
        Row {
            spacing: 4
            Text {
                objectName: "fieldAttack-" + (status.cardData.instance || 0)
                text: status.number(status.attack)
                color: status.cardData.faceDown ? Theme.number : status.valueColor(status.attack, status.cardData.baseAttack)
                font.family: stats.numberFamily
                font.pixelSize: 18
                font.weight: Font.Medium
            }
            Text {
                text: "/"
                color: "#92a4b4"
                font.family: stats.numberFamily
                font.pixelSize: 18
            }
            Text {
                objectName: "fieldDefense-" + (status.cardData.instance || 0)
                text: status.link ? "Link" + status.number(status.cardData.link) : status.number(status.defense)
                color: status.link ? Theme.link : status.cardData.faceDown ? Theme.number : status.valueColor(status.defense, status.cardData.baseDefense)
                font.family: stats.numberFamily
                font.pixelSize: 18
                font.weight: Font.Medium
            }
        }
    }
    MetricBadge {
        id: levelBadge
        visible: status.monster && !status.link
        y: status.opponent ? parent.height - height : 0
        textObjectName: "fieldLevel-" + (status.cardData.instance || 0)
        text: (status.xyz ? "R" : "L") + status.number(status.xyz ? status.cardData.rank : status.cardData.level)
        ink: status.xyz ? Theme.gold : "#e2e9ee"
        textSize: 15
    }
    MetricBadge {
        textObjectName: "fieldScale-" + (status.cardData.instance || 0)
        visible: status.visibleStatus && !status.monsterZone && status.pendulumSide >= 0 && !status.cardData.equipped && !status.cardData.faceDown && (Number(status.cardData.type) & 0x1000000) !== 0 && status.cardData.lscale !== undefined && status.cardData.rscale !== undefined
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        text: String((status.pendulumSide === 0 ? status.cardData.lscale : status.cardData.rscale) ?? "?")
        ink: Theme.link
        textSize: 18
    }
    MetricBadge {
        visible: status.negated && !status.monsterZone
        anchors.centerIn: parent
        text: "×"
        ink: Theme.decreased
        textSize: 26
    }
    MetricBadge {
        textObjectName: "fieldCounters-" + (status.cardData.instance || 0)
        visible: status.visibleStatus && text.length > 0
        anchors.right: parent.right
        y: status.opponent ? parent.height - height : 0
        text: {
            let rows = [];
            if (status.cardData.overlayCount)
                rows.push("素材 " + status.cardData.overlayCount);
            if (status.cardData.counterText)
                rows.push(status.cardData.counterText);
            return rows.join("\n");
        }
        ink: Theme.gold
        textSize: 14
    }
    MetricBadge {
        textObjectName: "fieldChanges-" + (status.cardData.instance || 0)
        visible: status.visibleStatus && !status.cardData.faceDown && text.length > 0
        readonly property real offset: levelBadge.visible ? levelBadge.height + 3 : 0
        y: status.opponent ? parent.height - height - offset : offset
        text: status.cardData.changesText || ""
        ink: Theme.increased
        textSize: 14
        horizontalPadding: 6
        verticalPadding: 2
        scale: Math.min(1, parent.width / Math.max(1,width))
        transformOrigin: status.opponent ? Item.BottomLeft : Item.TopLeft
    }
}
