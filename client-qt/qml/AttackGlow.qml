import QtQuick

// 两侧升起橙红光焰，留出卡面中央和攻守数字。光晕只绘制一次。
Item {
    id: glow
    property real progress: 0
    NumberAnimation on progress {
        from: 0; to: 1; duration: 1250; loops: Animation.Infinite; running: glow.visible
    }
    Repeater {
        model: 2
        delegate: Item {
            required property int index
            x: index ? glow.width : 0
            height: glow.height
            transform: Scale { xScale: index ? 1 : -1 }
            Canvas {
                x: -5; width: 26; height: parent.height
                opacity: 0.82 + 0.18*Math.sin(glow.progress*2*Math.PI)
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.reset()
                    ctx.scale(width/26, height/116)
                    ctx.translate(6,55)
                    ctx.scale(1,3)
                    const aura = ctx.createRadialGradient(0,0,0,0,0,19)
                    aura.addColorStop(0,"#fff3ac")
                    aura.addColorStop(0.28,"#ffff8a21")
                    aura.addColorStop(0.62,"#afff431a")
                    aura.addColorStop(1,"#00ff3816")
                    ctx.fillStyle = aura
                    ctx.fillRect(-6,-19,26,38)
                }
            }
            Repeater {
                model: 3
                Rectangle {
                    required property int index
                    readonly property real phase: (glow.progress + index/3) % 1
                    x: 2 + index*4 + 3*Math.sin(Math.PI*phase)
                    y: (0.84 - phase*0.84)*glow.height
                    width: index === 0 ? 3 : 2
                    height: (index === 0 ? 0.25 : 0.12)*glow.height
                    radius: 1
                    opacity: Math.sin(Math.PI*phase)
                    gradient: Gradient {
                        GradientStop { position: 0; color: "#00ffcc66" }
                        GradientStop { position: 0.28; color: "#fffbd0" }
                        GradientStop { position: 1; color: "#00ff8a26" }
                    }
                }
            }
        }
    }
}
