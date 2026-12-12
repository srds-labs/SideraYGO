import QtQuick

Item {
    id: veil
    property real phase: 0
    readonly property bool small: height < 160
    readonly property int period: small ? 16 : 24
    NumberAnimation on phase {
        objectName: "negationTimeline"
        from: 0; to: 1; duration: 5000; loops: Animation.Infinite
        running: veil.visible
    }

    // 只生成一个周期的纱纹，平铺到卡面后整体下移，避免逐帧处理卡图像素。
    Item {
        anchors.fill: parent
        clip: true
        Canvas {
            width: parent.width
            height: parent.height + veil.period
            transform: Translate { y: (veil.phase - 1) * veil.period }
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                const w = Math.ceil(width), h = veil.period, pitch = veil.small ? 3.35 : 4.5
                if (!w) return
                const strip = ctx.createImageData(w, h), pixels = strip.data
                const tau = 2 * Math.PI
                for (let j = 0; j < h; ++j) {
                    const n = j / h
                    let seed = 1927 + j * 433
                    for (let i = 0; i < w; ++i) {
                        seed = seed * 16807 % 2147483647
                        const noise = seed / 2147483647 - 0.5
                        const x = i / pitch + 0.024 * Math.sin(tau*n + i*0.32)
                        const y = n * (veil.small ? 4 : 6) - i / pitch * 0.5
                        const v = Math.cos(tau*x), u = Math.cos(tau*y)
                        const silk = Math.cos(tau*(x*0.423+n)) + Math.sin(tau*(x*0.32-n))
                        const shade = (26*v + 23*u + 13*v*u + 17*noise + 5.5*silk) * (veil.small ? 0.78 : 1)
                        const k = (j*w+i)*4
                        pixels[k] = 78+shade; pixels[k+1] = 91+shade; pixels[k+2] = 115+shade
                        pixels[k+3] = 112 + 15*v + 12*u + 12*noise
                    }
                }
                for (let row = 0; row < height; row += h)
                    ctx.putImageData(strip, 0, row, 0, 0, w, h)
            }
        }
    }

    // 每秒最多重绘 24 次光丝。越靠近下沿，尾迹越淡，只有散开的微粒可以越过卡边。
    Canvas {
        readonly property int extra: veil.small ? 7 : 14
        readonly property int frame: Math.floor(veil.phase * 120)
        width: parent.width; height: parent.height + extra
        antialiasing: true
        onFrameChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            const unit = veil.small ? 0.67 : 1
            const w = width / unit, h = veil.height / unit, total = height / unit
            if (w <= 0 || h <= 0) return
            ctx.scale(unit, unit)
            const count = Math.max(1, Math.round(w/7.3)), step = w/count, stride = total/3
            const clamp = a => Math.min(1, Math.max(0, a))
            function trail(x, y, length, thickness, color, alpha) {
                if (y <= 0 || y - length >= h) return
                const gradient = ctx.createLinearGradient(0, y, 0, y-length)
                gradient.addColorStop(0, "#00d3ecff")
                gradient.addColorStop(0.09, color)
                gradient.addColorStop(0.28, "#85afdaff")
                gradient.addColorStop(1, "#00b2c6ed")
                ctx.fillStyle = gradient
                ctx.globalAlpha = alpha
                ctx.fillRect(x-thickness/2, y-length, thickness, Math.min(y,h) - (y-length))
            }
            for (let i = 0; i < count; ++i) {
                const rate = i%3 === 1 ? 3 : 2
                const offset = (frame/120 * rate + i*0.618033989) % 1
                const q = (i*0.317) % 1, length = stride*(0.18+0.19*q)
                for (let k = 0; k < 3; ++k) {
                    const y = (k+offset)*stride
                    const x = (i+0.5)*step + 1.22*Math.sin(y/total*2*Math.PI+i*31.34)
                    const power = (0.56+0.35*((i*0.384)%1))*clamp(y/(length*0.78))
                    const fade = clamp((1.04-y/h)/(0.23+0.16*q))
                    trail(x, y, length, 4.8, "#cfb9e6ff", power*0.32*fade)
                    trail(x, y, length, 1.48, "#ebf5ffff", power*0.91*fade)
                    trail(x+0.52*step, y-length*0.6, length*0.52, 0.89, "#fae6f8ff", power*0.51*fade)
                    const edge = clamp((total-y)*unit/extra)
                    const tip = (1.45+0.42*q)*(0.5+0.5*fade)
                    ctx.globalAlpha = power*edge*(0.66+fade*0.32)
                    ctx.fillStyle = "#e2edfbff"
                    ctx.fillRect(x-tip/2, y-tip*1.25, tip, tip*1.25)
                    ctx.fillStyle = "#cfddf4ff"
                    ctx.globalAlpha = power*edge*(0.52+(1-fade)*0.27)
                    for (let j = 0; j < 3; ++j) {
                        const spread = (1.7+(1-fade)*3.5)*Math.sin(i*2+j*3.58+(h-y)*0.023)
                        const size = (1.24+0.4*q-j*0.18)*(0.6+0.4*edge)
                        ctx.fillRect(x+spread-size/2, y-(j+1)*2.5*(0.4+0.7*q)-size, size, size)
                    }
                }
            }
        }
    }
}
