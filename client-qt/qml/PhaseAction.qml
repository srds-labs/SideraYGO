import QtQuick
import QtQuick.Controls

// 整格响应，文字和透光带与左侧阶段名及进度条对齐。
Button {
    id: action
    required property int phase
    signal pointed()
    width: 122; height: 122
    padding: 0
    focusPolicy: Qt.NoFocus
    hoverEnabled: true
    readonly property color ink: phase === 8 ? "#e8c385" : phase === 512 ? "#b1c5dc" : "#afd5ec"
    readonly property color rim: phase === 8 ? "#e8af60" : phase === 512 ? "#a4bad3" : "#7dc5ec"
    readonly property bool lit: hovered || down
    property real lightX: width/2
    onPressed: pointed()
    HoverHandler {
        cursorShape: Qt.PointingHandCursor
        // 进入时直接在落点亮起。离开后不再读取悬停坐标，余光原地消退。
        onHoveredChanged: {
            follow.stop()
            if (hovered) action.lightX = point.position.x
        }
        onPointChanged: {
            if (!hovered) return
            action.pointed()
            const x = Math.max(0, Math.min(action.width, point.position.x))
            // 同一落点可能连续收到悬停事件，避免每帧重启跟随动画。
            if (follow.running && follow.to === x) return
            follow.to = x
            follow.restart()
        }
    }
    NumberAnimation {
        id: follow
        target: action; property: "lightX"
        duration: 65; easing.type: Easing.OutQuad
    }
    contentItem: Text {
        text: action.text
        font.pixelSize: 20; font.weight: Font.DemiBold; font.letterSpacing: 0.7
        fontSizeMode: Text.HorizontalFit; minimumPixelSize: 15
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        topPadding: action.down ? 21 : 18
        color: action.lit ? Qt.tint(action.ink,"#45e6edf6") : action.ink
        Behavior on color { ColorAnimation { duration: 130 } }
    }
    background: Item {
        // 只在颜色变化时绘制一张柔光纹理，移入时沿光带平移。
        Canvas {
            id: haze
            width: 102; height: 58
            x: Math.max(0,Math.min(parent.width-width,(action.lit ? action.lightX : action.width/2)-width/2))
            Behavior on x { NumberAnimation { duration: 80 } }
            anchors.bottom: strip.bottom
            opacity: action.lit ? 0.18 : action.phase === 512 ? 0.08 : 0.115
            Behavior on opacity { NumberAnimation { duration: 170 } }
            readonly property color tint: action.rim
            onTintChanged: requestPaint()
            onPaint: {
                const ctx=getContext("2d")
                ctx.reset()
                const glow=ctx.createRadialGradient(51,58,0,51,58,51)
                glow.addColorStop(0,tint)
                glow.addColorStop(0.45,Qt.alpha(tint,0.32))
                glow.addColorStop(1,Qt.alpha(tint,0))
                ctx.fillStyle=glow
                ctx.fillRect(0,0,width,height)
            }
        }
        Rectangle {
            id: strip
            objectName: "phaseStrip"
            anchors.horizontalCenter: parent.horizontalCenter
            y: 96; height: 2.2
            width: action.down ? 70 : action.lit ? 116 : 96
            opacity: action.lit ? 0.86 : action.phase === 512 ? 0.66 : 0.75
            Behavior on width { NumberAnimation { duration: action.down ? 45 : 130; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 150 } }
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Qt.alpha(action.rim,0) }
                GradientStop { position: 0.42; color: action.rim }
                GradientStop { position: 0.58; color: action.rim }
                GradientStop { position: 1; color: Qt.alpha(action.rim,0) }
            }
            Rectangle {
                id: highlight
                objectName: "phaseHighlight"
                width: 34; height: 3
                anchors.verticalCenter: parent.verticalCenter
                // 光点相对整格定位，底线伸缩和按压不会带着它横移。
                x: (parent.width-action.width)/2 + Math.max(0,Math.min(action.width-width,action.lightX-width/2))
                opacity: action.lit ? 0.6 : 0
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Qt.alpha(action.ink,0) }
                    GradientStop { position: 0.5; color: action.ink }
                    GradientStop { position: 1; color: Qt.alpha(action.ink,0) }
                }
                Behavior on opacity { NumberAnimation { duration: 100 } }
            }
        }
    }
}
