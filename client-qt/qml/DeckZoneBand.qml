import QtQuick
import "Theme.js" as Theme

Item {
    id: band
    property string countName: "exchangeCount-" + zoneIndex
    required property var zone
    required property int zoneIndex
    required property color zoneColor
    required property int railWidth
    required property real railEnd
    readonly property int count: zone.cards.length
    readonly property bool siding: zone.targetCount !== undefined
    readonly property bool showTypes: !siding && zoneIndex === 0
    readonly property bool mismatch: siding && count !== zone.targetCount
    readonly property color accent: mismatch ? Theme.danger : zoneColor
    readonly property bool compact: height < 116

    FontLoader { id: digits; source: "art/Oxanium.ttf" }
    DeckDivider {
        visible: band.zoneIndex > 0
        y: -3.5; width: parent.width
        mid: 0.12; tone: band.accent; strength: 0.54
    }
    Rectangle {
        x: band.railEnd - 11; y: 3
        height: parent.height - 6; width: 1
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.alpha(band.accent, 0.04) }
            GradientStop { position: 0.5; color: Qt.alpha(band.accent, 0.66) }
            GradientStop { position: 1; color: Qt.alpha(band.accent, 0.04) }
        }
    }
    DeckGlow {
        anchors.verticalCenter: parent.verticalCenter
        width: band.railEnd - 8
        height: Math.min(parent.height, 216)
        tone: band.accent; opacity: 0.17
    }
    Item {
        width: Math.max(band.railWidth - 4, band.railEnd - 10)
        height: parent.height
        Column {
            id: summary
            anchors.centerIn: parent
            anchors.verticalCenterOffset: band.showTypes ? -24 : 0
            spacing: band.compact ? 2 : 5
            DeckZoneIcon {
                visible: band.height > 91
                anchors.horizontalCenter: parent.horizontalCenter
                width: band.compact ? 21 : 28; height: width
                tone: band.accent; glyph: band.zoneIndex
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: band.zone.name
                color: band.accent
                font.pixelSize: band.railWidth < 70 ? 13 : band.railWidth < 80 ? 14 : 16
                font.weight: Font.DemiBold; font.letterSpacing: 0.3
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 3
                Text {
                    objectName: band.countName
                    text: band.count
                    color: band.mismatch ? band.accent : Theme.number
                    font.family: digits.name; font.pixelSize: band.railWidth < 80 ? 22 : 26
                    font.weight: Font.Bold
                }
                Text {
                    visible: band.siding
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: 2
                    text: "/ " + (band.zone.targetCount ?? "")
                    color: Theme.muted
                    font.family: digits.name; font.pixelSize: band.railWidth < 80 ? 13 : 15
                    font.weight: Font.Medium
                }
            }
        }
        Column {
            visible: band.showTypes
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: summary.bottom; anchors.topMargin: 16
            spacing: 4
            DeckDivider { width: parent.width; strength: 0.35 }
            Repeater {
                model: band.showTypes ? ["怪兽", "魔法", "陷阱"] : []
                Row {
                    id: trait
                    required property int index
                    required property string modelData
                    spacing: 5
                    Text {
                        text: trait.modelData
                        color: ["#e1bd92", Theme.own, "#e5aeca"][trait.index]
                        font.pixelSize: 12
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 18; horizontalAlignment: Text.AlignRight
                        objectName: band.countName + "-type-" + trait.index
                        text: band.zone.cards.filter(card => card.type & (1 << trait.index)).length
                        color: Theme.secondary
                        font.family: digits.name; font.pixelSize: 14; font.weight: Font.DemiBold
                    }
                }
            }
        }
    }
}
