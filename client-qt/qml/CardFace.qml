import QtQuick
import "Theme.js" as Theme

// 组卡、对局和飞牌共用卡面。完整图源未解码前保持透明，操作区与卡文照常可用。
Item {
    id: face
    required property var cardData
    property bool compact: false
    property bool asyncPreview: false
    property bool showName: true
    property bool concealed: false
    property string backPath: ""
    readonly property bool emptySlot: cardData.empty === true
    readonly property alias image: artwork
    readonly property bool artworkReady: artwork.imageAvailable || previewArt.status === Image.Ready
    CardImage {
        id: artwork
        objectName: "cardArtwork"
        record: face.concealed ? null : face.cardData
        anchors.fill: parent
        anchors.margins: 1
        fallback: face.concealed ? Theme.backSource(face.backPath) : (face.cardData.image || "")
        fillMode: face.concealed ? Image.Stretch : Image.PreserveAspectFit
        asynchronous: true
        // 固定解码尺寸可复用纹理缓存；窗口缩放和飞行动画不重复解码原始大图。
        sourceSize: Qt.size(354,508)
        mipmap: true
        antialiasing: face.concealed
    }
    // 仅静态预览和逐帧导出需要立即拿到首张本地图。异步入口与飞牌共用上面的解码尺寸。
    Image {
        id: previewArt
        anchors.fill: artwork
        source: !face.asyncPreview && !face.concealed && !face.emptySlot && !artwork.preparing
            && !artwork.imageAvailable && artwork.loading
            ? face.cardData.image || "" : ""
        sourceSize: Qt.size(177, 254)
        fillMode: Image.PreserveAspectFit
    }
    // 默认卡面命中缓存时，不创建缺图用的色条和文字布局。
    Loader {
        anchors.fill: parent
        z: 1
        active: !face.artworkReady && !artwork.loading && !artwork.preparing && (!face.emptySlot || face.visible)
        sourceComponent: Item {
            id: placeholder
            // 卡图本身在边框内等比显示。只有缺图文字可能越界，避免每张卡单独裁剪。
            clip: true
            readonly property color cardColor: {
                switch (face.cardData.kind) {
                case "spell": return "#4da99b"
                case "trap": return "#be87b7"
                case "fusion": return "#a78ed0"
                case "synchro": return "#c8d2d6"
                case "xyz": return "#8992a0"
                case "link": return "#729bd8"
                default: return "#c6a376"
                }
            }
            Rectangle {
                visible: !face.emptySlot && !face.concealed
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 4 }
                height: 3
                radius: 1
                color: placeholder.cardColor
            }
            Column {
                visible: !face.emptySlot
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 6 }
                anchors.verticalCenterOffset: face.cardData.faceDown === true && !face.concealed ? -5 : 0
                spacing: 5
                Text {
                    visible: face.concealed || !face.compact || face.height >= 60
                    width: parent.width
                    text: face.concealed ? "?" : (face.cardData.typeLabel || "卡片")
                    color: face.concealed ? "#687b92" : placeholder.cardColor
                    font.pixelSize: face.compact ? 11 : 13
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                }
                Text {
                    visible: !face.concealed && face.showName
                    width: parent.width
                    text: face.cardData.name || ""
                    color: Theme.text
                    font.pixelSize: face.compact ? 11 : 12
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    maximumLineCount: face.compact ? (face.height < 60 ? 2 : 3) : 4
                    elide: Text.ElideRight
                }
            }
            Text {
                visible: face.emptySlot
                anchors.centerIn: parent
                text: "+"
                color: "#334252"
                font.pixelSize: 18
            }
        }
    }
}
