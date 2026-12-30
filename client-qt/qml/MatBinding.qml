import QtQuick

// 首页和对局共用 1000 × 720 场地坐标。内沿贴合 fieldBase，外沿外扩 17～18。
Canvas {
    property bool solid: false
    property int trim: 0
    onTrimChanged: requestPaint()
    x: -14; y: -12
    width: 2056; height: 1496
    transformOrigin: Item.TopLeft
    scale: 0.5
    antialiasing: true
    enabled: false
    onPaint: {
        const c = getContext("2d")
        c.reset()
        c.scale(2, 2)
        c.translate(-x, -y)
        function edge(inset) {
            c.beginPath()
            const side = inset + (inset ? trim / 2 : trim)
            c.roundedRect(-10 + side, -8 + inset, 1020 - 2 * side, 736 - 2 * inset, 18, 18)
        }
        c.translate(0, 5)
        edge(0)
        c.lineWidth = 5
        c.strokeStyle = "#030917"
        c.stroke()
        c.translate(0, -5)
        const cloth = c.createLinearGradient(140, 0, 490, 720)
        cloth.addColorStop(0, "#123e52")
        cloth.addColorStop(0.57, "#092839")
        cloth.addColorStop(0.79, "#114057")
        cloth.addColorStop(1, "#092733")
        edge(0)
        c.fillStyle = cloth
        c.fill()
        if (solid) {
            // 窗台和玻璃支架在布面上投下暗部，前沿保留反光。
            const shade = c.createLinearGradient(0, 0, 0, 720)
            shade.addColorStop(0, "#7903161f")
            shade.addColorStop(0.41, "#a3011019")
            shade.addColorStop(0.58, "#4803111e")
            shade.addColorStop(1, "#8103111e")
            c.fillStyle = shade
            c.fill()
        }
        c.save()
        c.clip()
        c.beginPath()
        for (let i = -20; i < 1760; i += 4) {
            c.moveTo(i, -8)
            c.lineTo(i - 736, 728)
        }
        c.strokeStyle = "#23a9e6ef"
        c.lineWidth = 0.55
        c.stroke()
        c.restore()
        const gold = c.createLinearGradient(0, 0, 1000, 165)
        for (const [at, ink] of [[0,"#825a40"],[0.16,"#ffde95"],[0.31,"#8c673e"],[0.47,"#ffde9f"],
                                 [0.65,"#957354"],[0.84,"#fbdd99"],[0.96,"#896147"],[1,"#e0b578"]])
            gold.addColorStop(at, ink)
        edge(0)
        c.strokeStyle = gold
        c.lineWidth = solid ? 2.7 : 1.9
        c.stroke()
        edge(9)
        c.setLineDash([3, 3.3])
        c.lineWidth = 1
        c.strokeStyle = "#84a7deee"
        c.stroke()
        c.setLineDash([])
        c.beginPath()
        c.roundedRect(7, 10, 986, 700, 18, 18)
        c.strokeStyle = "#8069b5cc"
        c.lineWidth = 1.8
        c.stroke()
        if (!solid) {
            c.globalCompositeOperation = "destination-out"
            c.fillStyle = "white"
            c.fill()
        }
    }
}
