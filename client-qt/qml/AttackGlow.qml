import QtQuick
import "AttackEffects.js" as AttackEffects

Item {
    id: glow
    property real progress: 0
    property var launch: null
    readonly property real flow: launch?.flow || 0
    NumberAnimation on progress {
        from: 0; to: 1; duration: 1840; loops: Animation.Infinite
        running: glow.visible
        paused: !!glow.launch
    }
    onProgressChanged: trails.requestPaint()
    onFlowChanged: trails.requestPaint()
    Canvas {
        id: trails
        renderStrategy: Window.window?.videoRendering ? Canvas.Immediate : Canvas.Threaded
        anchors.centerIn: parent
        width: 206; height: 206
        onPaint: {
            const c=getContext("2d")
            c.reset()
            c.translate(width/2,height/2)
            const point=glow.launch?.mergePoint(glow)
            const join=point ? {x:point.x-glow.width/2,y:point.y-glow.height/2} : {x:0,y:-60}
            AttackEffects.ready(c,glow.width/2,glow.progress,glow.flow,join)
        }
    }
}
