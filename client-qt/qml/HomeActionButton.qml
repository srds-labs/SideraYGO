import QtQuick

UiButton {
    id: control
    property int symbol: 0
    readonly property color accent: ["#8bebff", "#b7b6ff", "#82baff", "#ffda87"][symbol]
    // 开合卡盒时由父容器统一淡入淡出，临时禁止输入不改变按钮材质。
    property bool available: true
    enabled: available
    implicitHeight: 82
    padding: 0; leftPadding: 0; rightPadding: 0
    font.family: "Microsoft YaHei UI"
    font.pixelSize: width < 175 ? 14 : 16
    font.weight: Font.DemiBold
    font.letterSpacing: 0.6

    background: Item {
        opacity: control.available ? 1 : 0.5
        Canvas {
            anchors.fill: parent
            readonly property bool light: control.Window.window?.appearance?.light ?? true
            readonly property color tint: control.accent
            onLightChanged: requestPaint()
            onTintChanged: requestPaint()
            onPaint: {
                const c = getContext("2d")
                c.reset()
                const face = c.createLinearGradient(0, 0, 0, height)
                face.addColorStop(0, Qt.alpha(tint, 0.18))
                face.addColorStop(0.65, "#aa0f2242")
                face.addColorStop(1, "#220b203c")
                c.fillStyle = face
                c.fillRect(6, 1, width - 12, height - 2)
                c.strokeStyle = Qt.alpha(tint, 0.55)
                c.lineWidth = 0.85
                c.beginPath()
                c.moveTo(6, 8)
                c.lineTo(6, 0)
                c.lineTo(width - 6, 0)
                c.lineTo(width - 6, 8)
                c.stroke()
                if (!light) return

                c.save()
                c.translate(width / 2, 25)
                c.rotate(-0.19)
                c.strokeStyle = Qt.alpha(tint, 0.44)
                c.lineWidth = 0.9
                c.beginPath()
                c.ellipse(-37, -8, 74, 16)
                c.stroke()
                c.fillStyle = tint
                c.beginPath()
                c.ellipse(30, -6, 3.5, 3.5)
                c.fill()
                c.restore()

                const glow = c.createRadialGradient(width / 2, 0, 0, width / 2, 0, width * 0.56)
                glow.addColorStop(0, Qt.alpha(tint, 0.16))
                glow.addColorStop(1, Qt.alpha(tint, 0))
                c.fillStyle = glow
                c.fillRect(0, 0, width, height)
            }
        }
        Rectangle {
            anchors.fill: parent
            anchors.leftMargin: 6; anchors.rightMargin: 6
            color: control.accent
            opacity: control.down ? 0.22 : control.hovered || control.visualFocus ? 0.12 : 0
            Behavior on opacity { NumberAnimation { duration: 100 } }
        }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width * 0.77; height: 1.5
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 0.5; color: control.accent }
                GradientStop { position: 1; color: "transparent" }
            }
        }
    }
    contentItem: Item {
        opacity: control.available ? 1 : 0.5
        HomeIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 8; width: 36
            glyph: control.symbol; ink: control.accent
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 44; width: Math.max(0, parent.width - 14)
            text: control.text.replace("MyCard竞技", "MyCard 竞技")
            font: control.font
            color: control.symbol === 3 ? "#ffdf9f" : "#edf5ff"
            horizontalAlignment: Text.AlignHCenter
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 12
            elide: Text.ElideRight
        }
    }
}
