.pragma library
.import "Theme.js" as Theme

// 卡片详情和检索共用同一套 30 × 30 坐标。四角直角朝外，四边用扁三角。
function drawLinkMarkers(c, size, markers, hovered = 0) {
    c.reset()
    c.translate(size / 2, size / 2)
    c.scale(size / 30, size / 30)
    function triangle(bit, x, y, u, v, a, b) {
        const lit = markers & bit
        c.beginPath()
        c.moveTo(x,y); c.lineTo(u,v); c.lineTo(a,b); c.closePath()
        c.fillStyle = lit ? "#ff7966" : hovered === bit ? "#94cfff" : "#344561"
        c.strokeStyle = hovered === bit ? "#e5f6ff" : lit ? "#ffb49b" : "#647794"
        c.lineWidth = 0.85
        c.fill(); c.stroke()
    }
    for (const [corner,edge] of [[64,128],[256,32],[4,2],[1,8]]) {
        triangle(corner,-13,-13, -6,-13, -13,-6)
        triangle(edge,0,-14, 5.5,-8, -5.5,-8)
        c.rotate(Math.PI/2)
    }
}

var types = [
    {name: "全部", value: 0, accent: Theme.own, columns: 1, options: []},
    {name: "怪兽", value: 1, accent: "#f4c48c", columns: 4, options: [
        ["通常", 0x10, "#f4d580"], ["效果", 0x20, "#ffab76"], ["仪式", 0x80, "#86c5ff"], ["灵摆", 0x1000000, "#69e0b0"],
        ["融合", 0x40, "#d5a4fc"], ["同调", 0x2000, "#eff6ff"], ["超量", 0x800000, "#bdc4d7"], ["连接", 0x4000000, "#6ca0ff"]
    ]},
    {name: "魔法", value: 2, accent: "#75e4c9", columns: 3, options: [
        ["通常", 0], ["速攻", 0x10000], ["永续", 0x20000], ["装备", 0x40000], ["场地", 0x80000], ["仪式", 0x80]
    ]},
    {name: "陷阱", value: 4, accent: "#f4a5ce", columns: 3, options: [
        ["通常", 0], ["永续", 0x20000], ["反击", 0x100000]
    ]}
]

var traits = [
    ["调整", 0x1000], ["特召", 0x2000000], ["反转", 0x200000], ["灵魂", 0x200],
    ["同盟", 0x400], ["二重", 0x800], ["卡通", 0x400000]
]

// 记录缩略图按印刷卡框着色。先区分魔陷（含仪式魔法），再看怪兽的主卡框。
function historyFrameColor(type) {
    if (type & 2) return "#37c6a3" // 魔法
    if (type & 4) return "#ef78ae" // 陷阱
    if (!(type & 1)) return Theme.borderSoft
    if (type & 0x4000) return "#a7a9b2" // 衍生物
    if (type & 0x4000000) return "#367bea" // 连接
    if (type & 0x800000) return "#111421" // 超量
    if (type & 0x2000) return "#f5f8ff" // 同调
    if (type & 0x40) return "#bb80eb" // 融合
    if (type & 0x80) return "#8dcefb" // 仪式
    return type & 0x10 ? "#f6d05a" : "#ed924f" // 通常、效果
}

// 卡框沿用检索配色，其他特性和魔陷子类按各自含义取色。
const accents = {
    "调整": "#76e5ff", "特殊召唤": "#a7baff", "反转": "#ffbd93",
    "灵魂": "#a2ddff", "同盟": "#95d0ed", "二重": "#e5b7ff", "卡通": "#f6add5",
    "衍生物": Theme.secondary, "陷阱": types[3].accent,
    "速攻": Theme.gold, "永续": "#bebaff",
    "装备": "#ffb788", "场地": "#96caff", "反击": "#ffad98"
}

function tag(label, accent) {
    const color = accent || accents[label] || types[1].options.find(option => option[0] === label)?.[2]
    return {label, accent: color || Theme.secondary}
}

function describe(card) {
    const type = Number(card.type)
    if (!(type & 1)) {
        const group = types.find(t => t.value & type)
        if (!group) {
            const label = (card.typeLabel || "").replace(/怪兽$/, "")
            return {label, tags: label ? [tag(label, Theme.own)] : []}
        }
        const subtype = group.options.find(option => option[1] & type)
        const kind = subtype ? subtype[0] : "通常"
        return {label: kind + group.name, tags: [tag(group.name, group.accent), tag(kind)]}
    }
    // 同时保留多种卡框与特性。非效果的额外怪兽不能当成通常怪兽。
    const frames = types[1].options.filter(option => option[1] & type)
    const tags = frames.filter(option => option[1] > 0x20).reverse()
        .map(option => tag(option[0], option[2]))
    if (type & 0x100) tags.push(tag("陷阱"))
    if (type & 0x4000) tags.push(tag("衍生物"))
    for (const [name, bit] of traits)
        if (type & bit) tags.push(tag(bit === 0x2000000 ? "特殊召唤" : name))
    for (const [name, bit, color] of frames)
        if (bit <= 0x20) tags.push(tag(name, color))
    return {label: tags.map(t => t.label).join(" · "), tags}
}

// 卡名相同且指向同一原卡才合并，卡号直查仍只显示命中的卡。
function groupPrints(rows) {
    const groups = new Map(), list = []
    for (const card of rows) {
        const key = JSON.stringify([card.name,card.alias || card.code,!!card.mentioned])
        if (!groups.has(key)) {
            const entry = Object.assign({},card,{prints:[]})
            groups.set(key,entry)
            list.push(entry)
        }
        groups.get(key).prints.push(card)
    }
    return list
}
