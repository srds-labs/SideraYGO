import QtQuick

// 光带在固定大小的局部画布上流动，数字和鼠标命中区不跟着旋转。
Canvas {
    required property real phase
    required property bool opponent
    required property real entrance
    required property real resolving
    width: 160; height: width
    antialiasing: true
    renderStrategy: Window.window?.videoRendering ? Canvas.Immediate : Canvas.Threaded
    onPhaseChanged: requestPaint()
    onOpponentChanged: requestPaint()
    onEntranceChanged: requestPaint()
    onResolvingChanged: requestPaint()

    onPaint: {
        const c = getContext("2d")
        c.reset()
        c.translate(80,80)
        const ink = Qt.tint(opponent ? "#ff427a" : "#00caff",Qt.alpha("#ffb019",resolving))
        const low = Qt.tint(opponent ? "#ff88d4" : "#5c72ff",Qt.alpha("#ff6226",resolving))
        const light = Qt.tint(ink,"#abffffff")
        const deep = "#030a1c"
        const turn = Math.PI*2
        const angle = phase + resolving*0.5
        function halo(x,y,r,stops) {
            const g = c.createRadialGradient(x,y,0,x,y,r)
            for (const [at,color,alpha] of stops) g.addColorStop(at,Qt.alpha(color,alpha))
            c.fillStyle = g
            c.fillRect(x-r,y-r,r*2,r*2)
        }
        if (entrance < 1 || (resolving > 0 && resolving < 1)) {
            const progress = resolving > 0 ? resolving : entrance
            c.beginPath()
            c.arc(0,0,37+34*progress,0,turn)
            c.lineWidth = 2.5-1.5*progress
            c.strokeStyle = Qt.alpha(light,(1-progress)*0.88)
            c.stroke()
        }
        halo(0,0,65,[[0,deep,0.96],[0.5,deep,0.9],[0.7,deep,0.7],[0.77,deep,0.65],[1,deep,0]])
        halo(0,0,61,[[0,deep,0.22],[0.52,deep,0.3],[0.66,low,0.6],[0.735,ink,0.92],[0.82,ink,0.38],[1,ink,0]])

        // 径向起伏在一帧内只由相位决定。六条光带共享采样角，用和差公式得到相移。
        const points=[]
        for(let k=0;k<64;++k) {
            const a=turn*k/64, p=2*a+angle*0.9, q=3*a-angle*0.42
            points.push([Math.cos(a),Math.sin(a),4.4*Math.sin(p)+2.6*Math.sin(q),4.4*Math.cos(p)-2.6*Math.cos(q)])
        }
        // 六条光带沿圆周交错起伏，入场时加速转入。
        c.rotate(angle-2.2*Math.pow(1-entrance,3))
        for (let j=0;j<6;++j) {
            const shift = j*turn/6
            const g = c.createLinearGradient(-42,-12,40,13)
            g.addColorStop(0,Qt.alpha(j%2 ? ink : low,0.85))
            g.addColorStop(0.37,Qt.alpha(ink,0.08))
            g.addColorStop(0.84,Qt.alpha(j%2 ? light : ink,0.95))
            g.addColorStop(1,"#d9ffffff")
            c.beginPath()
            const cs=Math.cos(shift),sn=Math.sin(shift)
            for (let k=0;k<64;++k) {
                const p=points[k],r=43+p[2]*cs+p[3]*sn
                if (!k) c.moveTo(r,0)
                else c.lineTo(r*p[0],r*p[1])
            }
            c.closePath()
            c.lineWidth = j%2 ? 1.2 : 2.4
            c.strokeStyle = g
            c.stroke()
        }
        for (let i=0;i<3;++i) {
            const a = i*turn/3+Math.sin(angle+i)*0.42
            halo(44*Math.cos(a),44*Math.sin(a),14,[[0,light,0.86],[0.35,light,0.344],[1,light,0]])
        }
    }
}
