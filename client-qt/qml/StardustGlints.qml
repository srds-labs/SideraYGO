import QtQuick

// 底图已含静态磨砂和星尘。只有飞行中的里侧卡需要补上接光的颗粒。
Canvas {
    id: glints
    required property real angle
    required property real lift
    antialiasing: true
    renderStrategy: Window.window?.videoRendering ? Canvas.Immediate : Canvas.Threaded
    onAngleChanged: requestPaint()
    onLiftChanged: requestPaint()
    // 前两列是以 416 × 596 为基准的反光位置，第三列是接光角（百分之一弧度）。
    readonly property var stars: [
        [370,263,38], [13,337,2], [353,172,-18], [273,483,-27],
        [143,467,-49], [363,311,38], [95,423,-19], [182,481,-25],
        [359,122,49], [343,226,-25], [70,427,36], [343,193,0],
        [36,242,-48], [368,253,16], [258,71,-16], [210,498,-46],
        [299,72,-5], [72,140,0], [308,424,19], [112,442,26],
        [87,388,-21], [366,208,26], [336,248,13], [301,79,9]
    ]
    onPaint: {
        const c = getContext("2d")
        c.reset()
        c.clearRect(0, 0, width, height)
        if (lift <= 0) return
        c.fillStyle = "#d2deff"
        c.globalAlpha = 0.036 * lift
        c.fillRect(0, 0, width, height)
        for (const [u, v, tilt] of stars) {
            const delta = (angle - tilt / 100) / 0.12
            if (Math.abs(delta) > 2) continue
            const light = Math.exp(-delta * delta) * lift
            const x = width * u / 416, y = height * v / 596
            const r = Math.max(0.7, width / 200)
            c.fillStyle = u < 208 ? "#a7e6ff" : "#e4d3ff"
            c.globalAlpha = 0.17 * light
            c.beginPath()
            c.arc(x, y, 2.5 * r, 0, 2 * Math.PI)
            c.fill()
            c.fillStyle = "#f2faff"
            c.globalAlpha = 0.84 * light
            c.beginPath()
            c.arc(x, y, r, 0, 2 * Math.PI)
            c.fill()
        }
    }
}
