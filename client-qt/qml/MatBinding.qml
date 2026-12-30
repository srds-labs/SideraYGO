import QtQuick

// 用原 1000 × 720 矢量绘制程序离线生成两倍分辨率的织纹与金线。
// 对局包边的中部透明，窄屏只压缩两侧，不改变 fieldBase 的透出范围。
Item {
    id: mat
    property bool solid: false
    property int trim: 0
    x: -14; y: -12
    width: 1028; height: 748
    enabled: false
    Image {
        anchors.fill: parent
        visible: mat.solid
        source: mat.solid ? "art/observatory/felt.webp" : ""
        mipmap: true
    }
    // 原图的中段完全透明。只提交四周的纹理，保留圆角、阴影和缩小采样的余量。
    readonly property int edge: 21
    readonly property int band: 48
    Repeater {
        model: mat.solid ? 0 : 4
        delegate: Image {
            required property int index
            readonly property bool side: index < 2
            readonly property real sourceX: side ? (index === 0 ? 0 : mat.width - mat.edge) : mat.edge
            source: "art/observatory/binding.webp"
            sourceClipRect: Qt.rect(2 * sourceX, 2 * y, 2 * (side ? mat.edge : width), 2 * height)
            x: sourceX + (index === 0 ? mat.trim : 0)
            y: index === 3 ? mat.height - mat.band : 0
            width: side ? mat.edge - mat.trim : mat.width - 2 * mat.edge
            height: side ? mat.height : mat.band
            mipmap: true
        }
    }
}
