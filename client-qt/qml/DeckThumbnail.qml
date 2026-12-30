import QtQuick
import "Theme.js" as Theme

// 编辑、换备和自定义起手由外层命中区处理交互，无需为每个卡位创建对局特效和菜单。
Rectangle {
    id: tile
    required property var cardData
    property color edgeColor: "#354254"
    property bool chosen: false
    readonly property real markerScale: Math.min(width/80, height/(80*254/177))
    readonly property bool artworkReady: face.artworkReady
    radius: 2
    color: face.image.preparing ? "transparent" : "#283240"
    border.color: face.image.preparing ? "transparent" : edgeColor
    Accessible.role: Accessible.Graphic
    Accessible.name: cardData.name || "空卡位"
    CardFace {
        id: face
        anchors.fill: parent
        cardData: tile.cardData
        asyncPreview: true
        compact: true
    }
    Rectangle {
        objectName: "cardSelectionOutline"
        anchors.fill: parent
        anchors.margins: -border.width - 0.6*tile.markerScale
        visible: tile.chosen
        color: "transparent"
        radius: 2
        border.width: 3.2*tile.markerScale
        border.color: Theme.selected
    }
}
