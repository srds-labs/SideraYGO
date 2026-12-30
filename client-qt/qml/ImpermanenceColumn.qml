import QtQuick
import "Theme.js" as Theme

Item {
    id: column
    property real playbackRate: 1
    property int columnIndex: 0
    property bool phaseTextVisible: false
    property real elapsed: 0
    readonly property real travel: (elapsed / 3.2) % 1
    readonly property real progress: Math.min(1,elapsed / 0.5)
    readonly property real discharge: Theme.negationDischarge(progress)
    readonly property real powerLoss: Theme.negationPowerLoss(progress)
    FrameAnimation {
        running: column.visible
        onTriggered: column.elapsed += frameTime * column.playbackRate
    }
    Rectangle {
        anchors.fill: parent
        anchors.margins: 3
        color: Theme.negationFlash
        opacity: 0.19 * column.discharge
    }
    Repeater {
        model: 2
        delegate: Item {
            id: side
            required property int index
            anchors.fill: parent
            rotation: index * 180
            // 仅魔陷格沿用无效卡面的冷灰和红边，怪兽区只连通两侧电弧。
            Rectangle {
                objectName: "impermanenceSpell-" + side.index
                x: 3; y: 3; width: parent.width-6; height: width
                opacity: column.powerLoss
                border.width: 1.6; border.color: Theme.negationEdge
                gradient: Gradient {
                    GradientStop { position: 0; color: "#da87909e" }
                    GradientStop { position: 0.48; color: "#ce596471" }
                    GradientStop { position: 1; color: "#cf444c5b" }
                }
                Rectangle {
                    anchors.fill: parent; anchors.margins: 2
                    color: "transparent"; border.width: 1; border.color: "#7bffb9b8"
                }
            }
            Rectangle {
                y: 3; width: 23; height: parent.height-6
                opacity: column.powerLoss
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: 0.32; color: "#50c35364" }
                    GradientStop { position: 1; color: "transparent" }
                }
            }
            // 只重绘两条窄边。相位随位置推进，主弧连续偏转，分叉从主弧上长出再收回。
            Canvas {
                objectName: "impermanenceArc-" + side.index
                width: 32; height: parent.height
                antialiasing: true
                renderStrategy: Window.window?.videoRendering ? Canvas.Immediate : Canvas.Threaded
                opacity: 0.61 + 0.39 * column.discharge
                readonly property real phase: column.travel * Math.PI * 2 + side.index * 1.7 + column.columnIndex * 2.4
                onPhaseChanged: requestPaint()
                readonly property bool avoidText: column.phaseTextVisible
                onAvoidTextChanged: requestPaint()
                onPaint: {
                    const ctx=getContext("2d")
                    ctx.reset()
                    ctx.lineJoin="round"
                    ctx.beginPath()
                    ctx.moveTo(8,3)
                    for (let i=1; i<80; ++i) {
                        const wave=i*0.48-phase*5
                        const y=i*8 + 2.4*Math.cos(i*1.38-phase*7)
                        // 经过回合、阶段文字时贴近格线，分叉也要在进入文字区之前收起。
                        const spread=avoidText
                            ? Math.min(1,Math.max(0,(Math.abs(y-height/2)-43)/25)) : 1
                        const jitter=3.1*Math.sin(wave) + 2.7*Math.sin(i*2.43-phase*9)
                            + 1.6*Math.sin(i*4.16+phase*13)
                        const x=3 + 5*spread + (0.2+0.8*spread)*jitter
                        ctx.lineTo(x,y)
                        if (i<5 || i%3!==0 || spread<1) continue
                        const reach=Math.sin(i*1.72-phase*6) * Math.cos(i*0.36-phase*2)
                        if (reach<=0.25) continue
                        const d=(reach-0.25)*1.32
                        ctx.lineTo(x+9*d,y-10*d)
                        ctx.lineTo(x+6*d,y-14*d)
                        ctx.lineTo(x+15*d,y-26*d)
                        ctx.moveTo(x,y)
                    }
                    ctx.lineTo(8,height-3)
                    const layers=column.powerLoss>0
                        ? [[8,"#4e973944"],[3.6,Theme.negationEdge],[1.2,"#ffe9e5"]]
                        : [[12,"#8054caff"],[5,"#62eaff"],[1.8,"#ffffff"]]
                    for (const [weight,ink] of layers) {
                        ctx.lineWidth=weight
                        ctx.strokeStyle=ink
                        ctx.stroke()
                    }
                }
            }
        }
    }
}
