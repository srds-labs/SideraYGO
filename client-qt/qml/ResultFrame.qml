import QtQuick
import "Theme.js" as Theme

// 结算与录像共用一块深色玻璃。整场结算仅略微提亮上沿。
Item {
    id: frame
    required property color accent
    property bool finale: false
    property real spread: 1
    readonly property bool glass: Window.window?.appearance?.glass ?? true
    Rectangle {
        anchors.fill: parent
        radius: Theme.glassRadius
        color: frame.glass ? "#f20a152a" : "#0a152a"
        border.color: Qt.alpha(frame.accent, 0.20)
        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            radius: parent.radius - 1
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.alpha(frame.accent, 0.12) }
                GradientStop { position: 0.50; color: "#142e517f" }
                GradientStop { position: 1; color: "#45050917" }
            }
        }
    }
    Canvas {
        id: light
        anchors.fill: parent
        anchors.topMargin: -12
        transform: Scale { origin.x: light.width / 2; xScale: frame.spread }
        opacity: Math.min(1, frame.spread * 3)
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onVisibleChanged: if (visible) requestPaint()
        Connections {
            target: frame
            function onAccentChanged() { light.requestPaint() }
            function onFinaleChanged() { light.requestPaint() }
        }
        onPaint: {
            if (width < 2 || height < 2) return
            const c = getContext("2d"), ink = frame.accent, w = width / 2
            c.reset()
            c.translate(w, -anchors.topMargin)
            function glow(rx, ry, strength) {
                c.save()
                c.scale(rx, ry)
                const g = c.createRadialGradient(0,0,0,0,0,1)
                g.addColorStop(0, Qt.alpha(ink, strength))
                g.addColorStop(1, Qt.alpha(ink, 0))
                c.fillStyle = g
                c.fillRect(-1,-1,2,2)
                c.restore()
            }
            // 上沿高光延伸至面板外，面内只留一束柔和的顶光。
            c.save()
            c.beginPath()
            c.rect(-w,0,2*w,height)
            c.clip()
            glow(w*0.94,Math.min(156,height),frame.finale ? 0.16 : 0.12)
            c.restore()
            glow(w*0.76,10,frame.finale ? 0.56 : 0.38)
            const edge = c.createLinearGradient(-w,0,w,0)
            edge.addColorStop(0,Qt.alpha(ink,0))
            edge.addColorStop(0.36,ink)
            edge.addColorStop(0.5,"#ffffff")
            edge.addColorStop(0.64,ink)
            edge.addColorStop(1,Qt.alpha(ink,0))
            c.fillStyle = edge
            c.fillRect(-w+12,-0.5,2*w-24,1.5)
        }
    }
}
