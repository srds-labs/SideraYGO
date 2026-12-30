import "Theme.js" as Theme
import QtQuick
import "CardRim.js" as Rim

Item {
    id: activity
    property bool effectActive: false
    property Item waveSurface: null
    readonly property color accent: effectActive ? Theme.active : Theme.available
    // 以 80 像素宽卡图为基准；场地透视会继续等比变换整张卡及其动画。
    property real displayProgress: -1
    readonly property real unitScale: displayProgress>=0 ? 0.93 : Math.min(width/80, height/(80*254/177))
    readonly property real strokeWidth: 4.1*unitScale
    readonly property real trackOffset: 2.4*unitScale
    readonly property real wavePadding: 15*unitScale
    readonly property real waveSpread: Rim.spread(waveProgress)*unitScale
    property real progress: 0
    property real waveProgress: 0
    NumberAnimation on progress { from: 0; to: 1; duration: 2250; loops: Animation.Infinite; running: activity.visible && activity.effectActive && activity.displayProgress<0 }
    NumberAnimation on waveProgress {
        objectName: "waveTimeline"
        from: 0; to: 1; duration: 1800; loops: Animation.Infinite; running: activity.visible && !activity.effectActive
    }
    component RimCanvas: Canvas {
        anchors.fill: parent
        anchors.margins: -activity.wavePadding
        antialiasing: true
        readonly property real unit: activity.unitScale
        onUnitChanged: requestPaint()
        function beginRim() {
            const ctx = getContext("2d")
            ctx.reset()
            if (unit <= 0 || activity.width <= 0 || activity.height <= 0) return null
            ctx.translate(activity.wavePadding, activity.wavePadding)
            ctx.scale(unit, unit)
            ctx.lineJoin = "round"
            return ctx
        }
    }

    // 手牌和浏览区的波纹单独置顶，点击区域仍由原卡片决定。
    Item {
        parent: !activity.effectActive && activity.waveSurface ? activity.waveSurface : activity
        anchors.fill: parent
        RimCanvas {
            readonly property bool blue: activity.effectActive
            onBlueChanged: requestPaint()
            onPaint: {
                const ctx = beginRim()
                if (!ctx) return
                const w = activity.width / unit, h = activity.height / unit
                if (blue) Rim.blueEdge(ctx, w, h, activity.trackOffset / unit)
                else Rim.goldEdge(ctx, w, h)
            }
        }
        Loader {
            anchors.fill: parent
            active: activity.effectActive
            sourceComponent: RimCanvas {
                objectName: "effectTrail"
                renderStrategy: Window.window?.videoRendering ? Canvas.Immediate : Canvas.Threaded
                // 飞出的手牌跟随原有展示进度，常驻卡片使用独立的绕边周期。
                readonly property bool presenting: activity.displayProgress >= 0
                readonly property real phase: presenting ? activity.displayProgress * 0.58 : activity.progress
                onPhaseChanged: requestPaint()
                onPresentingChanged: requestPaint()
                onPaint: {
                    const ctx = beginRim()
                    if (!ctx) return
                    Rim.trail(ctx, activity.width / unit, activity.height / unit,
                              activity.trackOffset / unit, activity.strokeWidth / unit,
                              phase + 0.075, presenting ? 0.15 : 0.247, activity.accent)
                }
            }
        }
        Repeater {
            model: activity.effectActive ? 0 : 2
            delegate: RimCanvas {
                id: wave
                required property int index
                readonly property real phase: (activity.waveProgress + index * 0.5) % 1
                readonly property real inset: Rim.spread(0.5) * unit
                readonly property real travel: Rim.spread(phase) * unit - inset
                opacity: Math.min(1, Math.sin(phase * Math.PI) * Math.pow(1 - phase, 0.68) * 1.78)
                // 按描边中心线的宽高分别缩放，四边向外移动相同距离。
                transform: Scale {
                    origin.x: wave.width / 2; origin.y: wave.height / 2
                    xScale: 1 + 2 * wave.travel / Math.max(1, activity.width + 2 * wave.inset)
                    yScale: 1 + 2 * wave.travel / Math.max(1, activity.height + 2 * wave.inset)
                }
                onPaint: {
                    const ctx = beginRim()
                    if (ctx) Rim.wave(ctx, activity.width / unit, activity.height / unit, inset / unit, activity.accent)
                }
            }
        }
    }
}
