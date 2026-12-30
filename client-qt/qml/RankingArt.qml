import QtQuick

// 横幅只取插画上半部。图层和透明度渐变共用行底色，切换时不保留上一副卡组的画面。
Item {
    id: strip
    required property var candidates
    required property color paper
    property bool headline: false
    property bool highlighted: false
    property real slope: 0
    readonly property var record: {
        if (!visible || !client.cardCount) return null
        let first = null
        for (let code of candidates) {
            const card = client.cardInfo(code)
            if (card.image) return card
            if (!first) first = card
        }
        return first
    }
    clip: true
    CardImage {
        id: image
        record: strip.record
        // 只抵消插画本身的倾斜。渐变仍然贴着银箔行两端。
        transform: Matrix4x4 {
            matrix: Qt.matrix4x4(1,strip.slope,0,strip.slope * (image.y - strip.height / 2),
                                 0,1,0,0, 0,0,1,0, 0,0,0,1)
        }
        thumbnail: true
        asynchronous: true
        sourceSize: Qt.size(354, 508)
        mipmap: true
        // 文字从左侧压入，行图中心略偏右。窄长横幅只取插画的上半部，保留头肩。
        width: strip.headline ? strip.width / 0.70 : Math.max(strip.width / 0.595, strip.height / 0.41)
        height: width * 254 / 177
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.horizontalCenterOffset: strip.headline ? 0 : strip.width * 0.102
        // 按卡宽归一化焦点。少数头部特别靠上、主体居中的图单独校正。
        readonly property real focusY: {
            switch (record?.code) {
            case 92472273: return 0.375
            case 31425736: return 0.505
            case 4881365: return 0.52
            case 60811211: return 0.56
            default: return 0.448
            }
        }
        y: Math.min(-0.28 * width, strip.height / 2 - width * focusY)
        opacity: strip.headline ? 0.68 : strip.highlighted ? 0.75 : 0.61
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: strip.paper }
            GradientStop { position: strip.headline ? 0.14 : 0.25; color: Qt.alpha(strip.paper, 0.92) }
            GradientStop { position: strip.headline ? 0.43 : 0.52; color: Qt.alpha(strip.paper, 0.12) }
            GradientStop { position: strip.headline ? 0.61 : 0.70; color: Qt.alpha(strip.paper, 0.02) }
            GradientStop { position: 0.86; color: Qt.alpha(strip.paper, 0.41) }
            GradientStop { position: 1; color: strip.paper }
        }
    }
}
