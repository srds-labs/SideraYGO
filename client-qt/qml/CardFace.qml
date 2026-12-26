import QtQuick
import "Theme.js" as Theme

// 组卡和对局共用相同的高清图、低清过渡和缺图占位。对局遮罩由 CardTile 叠加。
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
    readonly property bool artworkReady: artwork.status === Image.Ready || previewArt.status === Image.Ready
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
        visible: status === Image.Ready
    }
    // 高清缓存仍需异步解码。只在等待时读当前卡的小图，切卡或盖牌不沿用旧正面。
    Image {
        id: previewArt
        // 批量飞行期间不在界面线程解码。静态卡片仍保证立即显示本地小图。
        asynchronous: face.asyncPreview
        anchors.fill: artwork
        source: !face.concealed && !face.emptySlot
            && (artwork.status === Image.Loading || artwork.status === Image.Error)
            ? face.cardData.image || "" : ""
        sourceSize: Qt.size(177, 254)
        fillMode: Image.PreserveAspectFit
    }
    // 默认卡面命中缓存时，不创建缺图用的色条和文字布局。
    Loader {
        anchors.fill: parent
        z: 1
        active: !face.artworkReady && (!face.emptySlot || face.visible)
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
