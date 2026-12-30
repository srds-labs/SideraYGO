.pragma library

// 卡宽 80 时的设计尺寸。静态轮廓和动画分层，悬停不重启动画。
function frame(ctx, w, h, offset, color, width, alpha) {
    ctx.globalAlpha = alpha
    ctx.strokeStyle = color
    ctx.lineWidth = width
    ctx.strokeRect(-offset, -offset, w + 2 * offset, h + 2 * offset)
}

function halo(ctx, w, h, offset, color, spread, strength, scale = 1) {
    for (let i = 5; i > 0; --i)
        frame(ctx, w, h, offset, color, (0.7 + spread * i / 5) * scale, strength * (6 - i) / 15)
}

// 40% 白光和金光。悬停叠加在已有提示上时，白线收进卡边。
function hover(ctx, w, h, inset) {
    const edge = 1.1 - inset
    frame(ctx, w, h, edge, "#081225", 3, 0.495)
    halo(ctx, w, h, 1.5 - inset, "#dbeeff", 5.8, 0.224)
    frame(ctx, w, h, edge, "#ebf4fd", 1.31, 0.92)
}

function operable(ctx, w, h, gold) {
    frame(ctx, w, h, 1.65, "#081225", 3.5, 0.516)
    halo(ctx, w, h, 1.9, "#ffad24", 7.2, 0.344)
    frame(ctx, w, h, 1.65, gold, 1.85, 1)
    frame(ctx, w, h, 1.02, "#fff4b0", 0.56, 0.896)
}

function faceUpExtra(ctx, width, height) {
    ctx.scale(width / 100, height / 144)
    // 沿灵摆卡的绿色内框提亮，向插画渐隐，外沿留给可操作波纹。
    ctx.lineJoin = "round"
    const jade = ctx.createLinearGradient(0, 64, 0, 144)
    jade.addColorStop(0, "rgba(0,190,128,0)")
    jade.addColorStop(0.31, "rgba(0,216,139,0.62)")
    jade.addColorStop(0.82, "#00d28c")
    jade.addColorStop(1, "#04cc83")
    ctx.strokeStyle = jade
    ctx.lineWidth = 4.4
    ctx.strokeRect(3.3, 60, 93.4, 80.7)
    const light = ctx.createLinearGradient(0, 79, 0, 144)
    light.addColorStop(0, "rgba(98,255,183,0)")
    light.addColorStop(0.6, "#46ffac")
    light.addColorStop(1, "#64ffbb")
    ctx.strokeStyle = light
    ctx.lineWidth = 1.9
    ctx.strokeRect(2.7, 60, 94.6, 81.3)
    const shine = ctx.createLinearGradient(0, 0, 100, 0)
    shine.addColorStop(0, "#eafffe")
    shine.addColorStop(0.38, "rgba(0,180,128,0.55)")
    shine.addColorStop(0.62, "rgba(0,180,128,0.55)")
    shine.addColorStop(1, "#eafffe")
    ctx.fillStyle = shine
    ctx.fillRect(2, 140.4, 96, 1.8)
}

function question(ctx, w, h) {
    const d = 1.7
    halo(ctx, w, h, 1.75, "#0ceaca", 7.8, 0.56)
    frame(ctx, w, h, d, "#061626", 2.7, 0.58)
    frame(ctx, w, h, d, "#54eee4", 1.35, 0.87)
    function corners(dx, dy, color, width, opacity) {
        ctx.beginPath()
        for (const x of [-d, w + d]) {
            for (const y of [-d, h + d]) {
                ctx.moveTo(x + (x < 0 ? dx : -dx), y)
                ctx.lineTo(x, y)
                ctx.lineTo(x, y + (y < 0 ? dy : -dy))
            }
        }
        ctx.globalAlpha = opacity
        ctx.lineWidth = width
        ctx.strokeStyle = color
        ctx.stroke()
    }
    corners(12, 24, "#042438", 5, 0.89)
    corners(12, 24, "#4cf9ea", 3.5, 1)
    corners(9, 16, "#e4fff9", 1.3, 0.98)
}

function spread(phase) { return 1.9 + 9.6 * phase }

function goldEdge(ctx, w, h) {
    // 常亮金边独立于波纹。30% 柔光，两波相隔半周期，保留全行程。
    frame(ctx, w, h, 1.2, "#081225", 3.3, 0.581)
    halo(ctx, w, h, 2, "#ffb513", 6.9, 0.252)
    frame(ctx, w, h, 1.32, "#ffdc76", 1.865, 0.979)
}

// 在行程中点画一次。两道波纹共用同样的描边，扩散和淡出交给场景图。
function wave(ctx, w, h, d, accent) {
    const weight = 0.85
    frame(ctx, w, h, d, "#081225", 3.5 * weight, 0.434)
    halo(ctx, w, h, d, "#ffbd24", 5.72, 0.219, weight)
    frame(ctx, w, h, d, "#ffdf59", 2.575 * weight, 0.838)
    frame(ctx, w, h, d, accent, 0.969 * weight, 0.988)
}

function blueEdge(ctx, w, h, offset) {
    halo(ctx, w, h, offset, "#1c74ff", 10, 0.64)
    frame(ctx, w, h, offset, "#09285d", 3.4, 0.88)
    frame(ctx, w, h, offset, "#438fff", 1.75, 0.94)
}

// 光尾按四条直边分段渐变。拐角处延续同一进度，避免斜切过卡面。
// 两条绕边拖尾共用四层渐变。只在首次显示时生成取样颜色。
let trailColors = null
function ramp(r, g, strength, exponent) {
    return Array.from({length:257}, (_,i)=>Qt.rgba(r/255,g/255,1,strength*Math.pow(i/256,exponent)))
}
function trail(ctx, w, h, offset, width, phase, span, accent) {
    ctx.translate(-offset, -offset)
    const W = w + offset * 2, H = h + offset * 2, length = 2 * (W + H)
    if(!trailColors)trailColors=[ramp(34,113,0.33,1.9),ramp(35,151,0.8,1),
        ramp(85,213,0.94,1.65),ramp(226,255,1,3.3)]
    const ends = [W, W + H, 2 * W + H, length]
    function point(distance) {
        const d = distance % length
        if (d < W) return [d, 0]
        if (d < W + H) return [W, d - W]
        if (d < 2 * W + H) return [2 * W + H - d, H]
        return [0, length - d]
    }
    function segment(start, end, from, to) {
        const a = point(start), b = point(end)
        ctx.beginPath()
        ctx.moveTo(a[0], a[1])
        ctx.lineTo(b[0], b[1])
        function glow(colors, thickness) {
            const gradient = ctx.createLinearGradient(a[0], a[1], b[0], b[1])
            for (let i = 0; i <= 5; ++i) {
                const p = from + (to - from) * i / 5
                gradient.addColorStop(i / 5, colors[Math.round(p*256)])
            }
            ctx.strokeStyle = gradient
            ctx.lineWidth = thickness
            ctx.stroke()
        }
        glow(trailColors[0], width + 5.8)
        glow(trailColors[1], width + 2)
        glow(trailColors[2], width)
        glow(trailColors[3], width * 0.48)
    }
    function dot(pos, radius, color, alpha) {
        ctx.beginPath()
        ctx.arc(pos[0], pos[1], radius, 0, 2 * Math.PI)
        ctx.fillStyle = color
        ctx.globalAlpha = alpha
        ctx.fill()
    }
    ctx.globalAlpha = 1
    ctx.lineCap = "butt"
    for (let head = 0; head < 2; ++head) {
        const tip = (1 + phase + head * 0.5) * length
        const tail = tip - span * length
        let start = tail
        for (let lap = Math.floor(tail / length); lap <= Math.floor(tip / length); ++lap) {
            for (const corner of ends) {
                const end = Math.min(tip, lap * length + corner)
                if (end <= start) continue
                segment(start, end, (start - tail) / (tip - tail), (end - tail) / (tip - tail))
                start = end
            }
        }
        const pos = point(tip)
        dot(pos, width * 1.42, "#35bdff", 0.26)
        dot(pos, width * 0.98, accent, 0.48)
        dot(pos, width * 0.68, "#f5fbff", 1)
    }
}
