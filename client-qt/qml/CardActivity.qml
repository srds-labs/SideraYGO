import "Theme.js" as Theme
import QtQuick

Item {
    id: activity
    property bool effectActive: false
    readonly property color accent: effectActive ? Theme.active : Theme.available
    // 以 80 像素宽卡图为基准；场地透视会继续等比变换整张卡及其动画。
    readonly property real unitScale: Math.min(width/80, height/(80*254/177))
    readonly property real strokeWidth: 4.2*unitScale
    readonly property real trackOffset: 2.5*unitScale
    readonly property real wavePadding: 12*unitScale
    readonly property real waveSpread: (1.5+9*waveProgress)*unitScale
    property real progress: 0
    property real waveProgress: 0
    NumberAnimation on progress { from: 0; to: 1; duration: 1900; loops: Animation.Infinite; running: activity.visible && activity.effectActive }
    NumberAnimation on waveProgress { from: 0; to: 1; duration: 1800; loops: Animation.Infinite; running: activity.visible && !activity.effectActive }
    Rectangle {
        visible: activity.effectActive
        anchors.fill: parent; color: "transparent"; radius: 2*activity.unitScale
        anchors.margins: -5*activity.unitScale
        border.color: activity.accent; border.width: 5*activity.unitScale
        opacity: 0.28
    }
    Rectangle {
        visible: activity.effectActive
        anchors.fill: parent; anchors.margins: -activity.trackOffset-border.width/2; color: "transparent"; radius: activity.unitScale
        border.color: activity.accent; border.width: 2.2*activity.unitScale; opacity: 0.9
    }
    Canvas {
        id: trail
        anchors.fill: parent; antialiasing: true
        // 给卡边外的光波留出绘制空间，不扩大卡片本身的点击范围。
        anchors.margins: -activity.wavePadding
        Connections {
            target: activity
            function onProgressChanged() { trail.requestPaint() }
            function onAccentChanged() { trail.requestPaint() }
            function onWaveProgressChanged() { trail.requestPaint() }
            function onEffectActiveChanged() { trail.requestPaint() }
            function onUnitScaleChanged() { trail.requestPaint() }
        }
        onPaint: {
            const ctx=getContext("2d"), inset=activity.wavePadding-activity.trackOffset
            const w=width-2*inset, h=height-2*inset, perimeter=2*(w+h)
            ctx.clearRect(0,0,width,height)
            if(w<=0 || h<=0) return
            if(!activity.effectActive) {
                ctx.lineJoin="round"
                for(let i=0;i<2;++i) {
                    const phase=(activity.waveProgress+i*0.5)%1
                    const spread=(1.5+9*phase)*activity.unitScale
                    const alpha=Math.min(0.98,Math.sin(Math.PI*phase)*(1-phase)*2.3)
                    ctx.strokeStyle=Qt.rgba(0.08,0.13,0.16,alpha*0.65)
                    ctx.lineWidth=(5.0-1.0*phase)*activity.unitScale
                    ctx.strokeRect(activity.wavePadding-spread,activity.wavePadding-spread,
                                   activity.width+spread*2,activity.height+spread*2)
                    ctx.strokeStyle=Qt.rgba(activity.accent.r,activity.accent.g,activity.accent.b,alpha)
                    ctx.lineWidth=(3.5-1.0*phase)*activity.unitScale
                    ctx.strokeRect(activity.wavePadding-spread,activity.wavePadding-spread,
                                   activity.width+spread*2,activity.height+spread*2)
                }
                return
            }
            function point(distance) {
                let d=((distance%perimeter)+perimeter)%perimeter
                if(d<w) return [inset+d,inset]
                d-=w
                if(d<h) return [inset+w,inset+d]
                d-=h
                if(d<w) return [inset+w-d,inset+h]
                return [inset,inset+h-(d-w)]
            }
            ctx.lineWidth=activity.strokeWidth;ctx.lineCap="round"
            for(let head=0;head<2;++head) for(let i=0;i<28;++i) {
                const a=point((activity.progress+head*0.5-0.25+i/28*0.25)*perimeter)
                const b=point((activity.progress+head*0.5-0.25+(i+1)/28*0.25)*perimeter)
                ctx.strokeStyle=Qt.rgba(activity.accent.r,activity.accent.g,activity.accent.b,0.24+0.76*i/27)
                ctx.beginPath();ctx.moveTo(a[0],a[1]);ctx.lineTo(b[0],b[1]);ctx.stroke()
            }
        }
    }
}
