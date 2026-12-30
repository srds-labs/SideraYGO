import QtQuick
import "Theme.js" as Theme

// 原版选择候选的移动虚线；与可发动效果的扩散光波分开。
Canvas {
    id: outline
    property color accent: Theme.link
    property real lineWidth: 2.5
    property real phase: 0
    antialiasing: true
    renderStrategy: Window.window?.videoRendering ? Canvas.Immediate : Canvas.Threaded
    NumberAnimation on phase {from: 0; to: 1; duration: 900; loops: Animation.Infinite; running: outline.visible}
    onPhaseChanged: requestPaint()
    onAccentChanged: requestPaint()
    onLineWidthChanged: requestPaint()
    onPaint: {
        const ctx=getContext("2d"), inset=lineWidth/2
        const w=width-lineWidth, h=height-lineWidth, length=2*(w+h)
        ctx.clearRect(0,0,width,height)
        if(w<=0 || h<=0) return
        function point(d) {
            d=((d%length)+length)%length
            if(d<w) return [inset+d,inset]
            d-=w;if(d<h)return[inset+w,inset+d]
            d-=h;if(d<w)return[inset+w-d,inset+h]
            return[inset,inset+h-(d-w)]
        }
        // 沿周长排整数段，首尾间距一致。跨角时经过顶点，不在接缝处重复描边。
        const count=Math.max(1,Math.round(length/Math.max(10,Math.min(width,height)*0.18)))
        const step=length/count
        ctx.beginPath()
        for(let i=0;i<count;++i) {
            const start=(i+phase)%count*step, end=start+step*0.6
            const a=point(start), b=point(end)
            ctx.moveTo(a[0],a[1])
            if(start<w && end>w)ctx.lineTo(inset+w,inset)
            if(start<w+h && end>w+h)ctx.lineTo(inset+w,inset+h)
            if(start<2*w+h && end>2*w+h)ctx.lineTo(inset,inset+h)
            if(end>length)ctx.lineTo(inset,inset)
            ctx.lineTo(b[0],b[1])
        }
        ctx.strokeStyle=Theme.outlineShadow;ctx.lineWidth=lineWidth+1
        ctx.stroke()
        ctx.strokeStyle=accent;ctx.lineWidth=lineWidth
        ctx.stroke()
    }
}
