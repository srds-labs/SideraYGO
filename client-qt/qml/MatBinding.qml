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
    Repeater {
        model: mat.solid ? 0 : 3
        delegate: Image {
            required property int index
            readonly property int edge: 21
            source: "art/observatory/binding.webp"
            sourceClipRect: Qt.rect(2 * (index === 0 ? 0 : index === 1 ? edge : mat.width-edge), 0,
                                    2 * (index === 1 ? mat.width-2*edge : edge), 2 * mat.height)
            x: index === 0 ? mat.trim : index === 1 ? edge : mat.width - edge
            width: index === 1 ? mat.width - 2*edge : edge - mat.trim
            height: mat.height
            mipmap: true
        }
    }
}
