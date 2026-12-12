// 只分析可静态确认的注册和处理函数。脚本来自资源包，始终作为文本读取。
function registrations(source, code) {
    const variables = Object.create(null), operations = Object.create(null), result = []
    const lines = source.replace(/(?:--)?\[(=*)\[[\s\S]*?\]\1\]|--[^\n]*|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'/g, " ").split("\n")
    let fn = ""
    for (let raw of lines) {
        const line = raw.trim()
        let m = /^(?:local\s+)?function\s+([\w.]+)/.exec(line)
        if (m) {
            fn = m[1]
            operations[fn] = ""
            for (let name in variables) delete variables[name]
        }
        if (fn && /Duel\.|:SetCode\(|:AddCounter\(|:GetOperation\(/.test(line)) operations[fn] += " " + line
        m = /^(?:local\s+)?(\w+)\s*=\s*(?:Effect\.CreateEffect|(\w+):Clone)\s*\(/.exec(line)
        if (m) {
            variables[m[1]] = Object.assign({}, m[2] ? variables[m[2]] : {})
            continue
        }
        m = /^(\w+):Set(Description|Type|Category|Range|Operation|Code|Cost|Target)\((.*)\)\s*;?$/.exec(line)
        if (m && variables[m[1]]) {
            variables[m[1]][m[2]] = m[3].trim()
            continue
        }
        m = /^(?:\w+:|Duel\.)RegisterEffect\(\s*(\w+)\s*[,)]/.exec(line)
        if (!m || !variables[m[1]]) continue
        const e = Object.assign({}, variables[m[1]])
        if (!/\bEFFECT_TYPE_(ACTIVATE|IGNITION|QUICK_[OF]|TRIGGER_[OF]|FLIP)\b/.test(e.Type)) continue
        const expr = e.Description || "0"
        const id = /^(?:aux|Auxiliary)\.Stringid\(\s*(id|\d+)\s*,\s*(\d+)\s*\)$/.exec(expr)
        e.id = id && Number(id[2]) < 16
            ? (id[1] === "id" ? code : Number(id[1])) * 16 + Number(id[2])
            : /^\d+$/.test(expr) ? Number(expr) : -1
        result.push(e)
    }
    for (let effect of result) {
        effect.body = operations[effect.Operation] || ""
        effect.cost = (operations[effect.Cost] || "") + " " + (operations[effect.Target] || "")
    }
    return result
}

// 偏移使用 Qt 文本编辑器的 UTF-16 坐标，换行统一为 LF。
function segments(text) {
    const parts = []
    let start = 0, zone = "", parent = null
    for (let line of text.split("\n")) {
        const end = start + line.length
        if (/^(?:←\d+\s*)?【灵摆(?:效果)?】/.test(line)) {
            zone = "pendulum"
            parent = null
        } else if (/^【怪兽(?:效果|描述)】/.test(line)) {
            zone = "monster"
            parent = null
        } else if (/^\s*[①-⑳]\s*[：:]/.test(line)) {
            parent = {start, end, zone, text:line, grants:/(得到|获得).*以下效果/.test(line)}
            parts.push(parent)
        } else if (parent && parent.grants && /^\s*●/.test(line)) {
            parts.push({start, end, zone, text:line})
        } else if (parent) {
            const last = parts[parts.length - 1]
            last.end = end
            last.text += "\n" + line
        }
        start = end + 1
    }
    return parts
}

// 类别、实际调用与提示里的同一动作只计一次。代价不作为效果处理。
const actions = [
    ["DESTROY", "Destroy", /破坏/], ["SPECIAL_SUMMON", "SpecialSummon", /特殊召唤/],
    ["NEGATE", "NegateActivation", /发动无效/], ["DISABLE", "NegateEffect", /无效/],
    ["TOGRAVE", "SendtoGrave", /送去墓地/], ["TOHAND", "SendtoHand", /加入手卡|回到.*手卡/],
    ["TODECK", "SendtoDeck", /回到.*卡组|返回.*卡组/], ["REMOVE", "Remove", /除外/],
    ["DRAW", "Draw", /抽(?:卡|\d+张|滤)/], ["EQUIP", "Equip", /装备/],
    ["DAMAGE", "Damage", /伤害/], ["RECOVER", "Recover", /回复/],
    ["CONTROL", "GetControl", /控制权/], ["ATKCHANGE", "", /攻击力|攻守/],
    ["TOKEN", "CreateToken", /衍生物/], ["COUNTER", "", /指示物/],
    ["XYZ", "XyzSummon", /超量召唤/], ["SYNCHRO", "SynchroSummon", /同调召唤/],
    ["HANDES", "DiscardHand", /丢弃/]
]
const events = {
    EVENT_SPSUMMON_SUCCESS: /(?:特殊|融合|同调|超量|连接|灵摆|仪式)召唤/,
    EVENT_SUMMON_SUCCESS: /召唤/, EVENT_CHAINING: /发动时|发动的场合/,
    EVENT_DESTROYED: /被.*破坏/, EVENT_TO_GRAVE: /送去墓地|丢弃去墓地/, EVENT_REMOVE: /除外/,
    EVENT_DRAW: /抽卡|抽\d+张/,
    EVENT_LEAVE_FIELD: /从场上离开/, EVENT_ATTACK_ANNOUNCE: /攻击宣言/,
    PHASE_END: /结束阶段/, PHASE_BATTLE: /战斗阶段/, PHASE_STANDBY: /准备阶段/
}

function score(e, part, hint) {
    if ((part.zone === "monster" && e.Range === "LOCATION_PZONE")
        || (part.zone === "pendulum" && e.Range === "LOCATION_MZONE")) return 0
    const trigger = /(?:才能|也能|可以|必须|，|：|时|场合|阶段|对象|1个)发动[。（，]|发动这个效果/.exec(part.text)
    // 通常魔法等的卡片发动可直接写处理内容，没有「才能发动」。
    if (!trigger && (e.Type !== "EFFECT_TYPE_ACTIVATE" || !e.Operation || !/^①[：:]/.test(part.text))) return 0
    const before = trigger ? part.text.slice(0, trigger.index + trigger[0].length) : ""
    const after = part.text.slice(before.length)
    if ((e.Type.indexOf("IGNITION") >= 0 || e.Code === "EVENT_FREE_CHAIN")
        && /发动时|发动的场合|被破坏的场合|准备阶段|结束阶段/.test(before)) return 0
    let points = 0
    for (let event of (e.Code || "").split(/\W+/)) {
        if (Object.prototype.hasOwnProperty.call(events, event)) {
            const condition = event === "EVENT_SUMMON_SUCCESS"
                ? before.replace(/(?:特殊|融合|同调|超量|连接|反转|灵摆|仪式)召唤/g, "") : before
            if (!events[event].test(condition)) return 0
            points += 3
        }
    }
    const categories = (e.Category || "").split(/\W+/)
    for (let rule of actions) {
        if (!rule[2].test(after)) continue
        if (rule[1] && e.body.indexOf("Duel." + rule[1] + "(") >= 0) points += 4
        else if (categories.indexOf("CATEGORY_" + rule[0]) >= 0) points += 3
        else if (hint && rule[2].test(hint)) points += 1
    }
    if (e.Range === "LOCATION_GRAVE" && /墓地的这张卡|这张卡在墓地/.test(before)) points += 2
    if (e.Range === "LOCATION_HAND" && /手卡的这张卡|这张卡从手卡|这张卡在手卡/.test(before)) points += 2
    if (/EFFECT_CHANGE_ATTRIBUTE/.test(e.body) && /属性/.test(after)) points += 3
    if (/EFFECT_UPDATE_ATTACK/.test(e.body) && /攻击力|攻守/.test(after)) points += 3
    if (/EFFECT_UPDATE_LEVEL/.test(e.body) && /等级/.test(after)) points += 3
    if (/EFFECT_TO_GRAVE_REDIRECT/.test(e.body) && /墓地.*除外/.test(after)) points += 3
    if (/:AddCounter\(/.test(e.body) && /指示物/.test(after)) points += 3
    if (/:GetOperation\(/.test(e.body) && /变成.*效果/.test(after)) points += 3
    if (/Duel\.PayLPCost\(/.test(e.cost) && /支付.*基本分/.test(before)) points += 2
    return points
}

function locate(text, context, description) {
    if (!context.source || !text || (description && Math.floor(description / 16) !== context.code)) return null
    const matches = registrations(context.source, context.code).filter(e => e.id === description)
    const parts = segments(text)
    if (!matches.length || !parts.length || (!description && parts.length !== 1)) return null
    let result = null
    for (let e of matches) {
        let best = 0, second = 0, target = null
        for (let part of parts) {
            const points = score(e, part, context.hint)
            if (points > best) {
                second = best
                best = points
                target = part
            } else second = Math.max(second, points)
        }
        // 无实质证据、近似并列、共享描述号指向不同段落时保留普通正文。
        if (best < 3 || best - second < 2 || (result && result !== target)) return null
        result = target
    }
    return result
}
