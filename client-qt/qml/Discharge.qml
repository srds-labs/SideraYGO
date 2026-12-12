import QtQuick

// 用相同的时间片生成相同的分叉，让录像和低帧率下的电弧也能与卡面闪动同步。
Item {
    id: spark
    required property int phase
    Canvas {
        anchors.fill: parent
        anchors.margins: -spark.width*0.17
        antialiasing: true
        readonly property int step: spark.phase
        onStepChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.translate((width-spark.width)/2, (height-spark.height)/2)
            ctx.scale(spark.width/177, spark.height/254)
            let seed = 19 + step*123
            function jitter() {
                seed = (seed*16807)%2147483647
                return seed/2147483647-0.5
            }
            function bolt(x,y,dx,dy,segments,spread) {
                ctx.moveTo(x,y)
                for (let i=1; i<segments; ++i) {
                    const t = i/segments
                    ctx.lineTo(x+dx*t+jitter()*spread, y+dy*t+jitter()*spread)
                }
                ctx.lineTo(x+dx,y+dy)
            }
            ctx.beginPath()
            for (let side=0; side<2; ++side) {
                const dir = side ? -1 : 1
                const x = side ? 177 : 0
                const y = 127 + jitter()*112
                bolt(x, 6, 0, y-6, 9, 27)
                bolt(x, y, 0, 248-y, 9, 29)
                bolt(x, y, dir*(66+jitter()*46), jitter()*126, 8, 21)
                bolt(x, y, -dir*18, jitter()*78, 4, 12)
            }
            bolt(0,6,177,0,14,19)
            bolt(0,248,177,0,14,19)
            ctx.lineJoin = "round"
            for (const [weight,ink] of [[16,"#354982ff"],[8,"#8054caff"],[3.6,"#62eaff"],[1.6,"#ffffff"]]) {
                ctx.lineWidth = weight
                ctx.strokeStyle = ink
                ctx.stroke()
            }
        }
    }
}
