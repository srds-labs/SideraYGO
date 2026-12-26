import QtQuick

Item {
    id: intro
    required property Image destination
    property real travel: 0
    signal finished()

    Rectangle {
        anchors.fill: parent
        opacity: 1 - intro.travel
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "#5b070d25" }
            GradientStop { position: 0.5; color: "#b4070d25" }
            GradientStop { position: 1; color: "#5b070d25" }
        }
    }
    AnimatedImage {
        id: movie
        objectName: "startupLogo"
        visible: !intro.expanded
        anchors.centerIn: parent
        width: Math.min(parent.width * 0.40, parent.height * 0.72)
        height: width * 456 / 1728
        source: "art/sidera-startup.webp"
        playing: false
        // 只播一次，无需缓存整段高清帧。
        cache: false
        property int frame: 0
        // 无缓存时顺序解码 WebP，补齐两次刷新之间经过的帧。
        onFrameChanged: {
            for (let i = currentFrame + 1; i <= frame; ++i)
                currentFrame = i
        }
        onStatusChanged: if (status === Image.Error) Qt.callLater(intro.finished)
    }
    readonly property bool expanded: movie.frameCount > 1 && movie.currentFrame === movie.frameCount - 1

    // WebP 末帧中透明字标的原始画板为 (100,16,1520,430)，沿用首页贴图缩放。
    Image {
        objectName: "startupWordmark"
        visible: intro.expanded
        source: intro.destination.source
        fillMode: Image.PreserveAspectFit
        mipmap: true
        readonly property real unit: movie.width / 1728
        // 每帧从实际布局换算落点，兼容首页缩放与播放期间的窗口变化。
        readonly property rect bounds: {
            const p = intro.travel
            const logo = intro.destination
            const goal = logo.mapToItem(intro, 0, 0, logo.width, logo.height)
            return Qt.rect((movie.x + 100 * unit) * (1 - p) + goal.x * p,
                           (movie.y + 16 * unit) * (1 - p) + goal.y * p,
                           1520 * unit * (1 - p) + goal.width * p,
                           430 * unit * (1 - p) + goal.height * p)
        }
        x: bounds.x; y: bounds.y
        width: bounds.width; height: bounds.height
    }
    SequentialAnimation {
        id: timeline
        running: movie.status === Image.Ready && movie.frameCount > 1
        // 图标亮起后从第 43 帧开始展开，完整字标停留片刻再收进首页。
        NumberAnimation { target: movie; property: "frame"; to: 43; duration: 350 }
        NumberAnimation { target: movie; property: "frame"; to: movie.frameCount - 1; duration: 700 }
        PauseAnimation { duration: 150 }
        NumberAnimation {
            target: intro; property: "travel"
            to: 1; duration: 400; easing.type: Easing.InOutSine
        }
        onFinished: intro.finished()
    }
    // 解码器不支持动画或异常停帧时也必须能进入首页。
    Timer { interval: 4000; running: !timeline.running; onTriggered: intro.finished() }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onClicked: mouse => { if (mouse.button === Qt.LeftButton) intro.finished() }
        onWheel: event => event.accepted = true
    }
    Shortcut {
        context: Qt.ApplicationShortcut
        sequence: "Esc"
        onActivated: intro.finished()
    }
}
