"""离线核对中文卡片正文与 Lua 注册效果。候选仅用于复核，不参与决斗。"""
from __future__ import annotations

import argparse
from collections import Counter, defaultdict
from contextlib import closing
import json
from pathlib import Path
import re
import sqlite3

from effect_text import read_blocks, source_cards
from replay_log.engine import Content


# 屏蔽字符串和注释，保留源码行号。只处理能静态读出的构造、赋值和注册。
LUA_LITERAL = re.compile(
    r'''(?:--)?\[(=*)\[.*?\]\1\]|--[^\n]*|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*' ''',
    re.S | re.X,
)
CREATE = re.compile(r"(?:local\s+)?(\w+)\s*=\s*(?:Effect\.CreateEffect|(\w+):Clone)\s*\(")
SETTER = re.compile(r"(\w+):Set(Description|Category|Type|Code|Range|Operation)\((.*)\)\s*;?$")
REGISTER = re.compile(r"(?:\w+:|Duel\.)RegisterEffect\(\s*(\w+)\s*[,)]")
ACTIVE = re.compile(r"\bEFFECT_TYPE_(?:ACTIVATE|IGNITION|QUICK_[OF]|TRIGGER_[OF]|FLIP)\b")


def registrations(source: str):
    variables = {}
    source = LUA_LITERAL.sub(lambda m: "\n" * m[0].count("\n"), source)
    for line, raw in enumerate(source.splitlines(), 1):
        s = raw.strip()
        if re.match(r"^(?:local\s+)?function\s", s):
            variables.clear()
        if m := CREATE.match(s):
            init = variables.get(m[2], {})
            variables[m[1]] = dict(init, line=line, variable=m[1])
        elif (m := SETTER.match(s)) and m[1] in variables:
            variables[m[1]][m[2]] = m[3].strip()
        elif (m := REGISTER.match(s)) and m[1] in variables:
            yield dict(variables[m[1]])


def description(expr: str, code: int) -> int | None:
    if expr.isdecimal():
        return int(expr)
    m = re.fullmatch(r"(?:aux|Auxiliary)\.Stringid\(\s*(id|\d+)\s*,\s*(\d+)\s*\)", expr)
    if m and int(m[2]) < 16:
        return (code if m[1] == "id" else int(m[1])) * 16 + int(m[2])
    return None


# 区分发动前的条件、代价和发动后处理，避免把「被破坏时抽卡」当作破坏效果。
ACTIONS = {
    "SPECIAL_SUMMON": "特殊召唤", "DESTROY": "破坏", "TOGRAVE": "送去墓地|送去双方墓地",
    "REMOVE": "除外", "TOHAND": "加入手卡|回到.*手卡", "TODECK": "回到.*卡组|返回.*卡组",
    "DRAW": "抽(?:卡|[0-9一二三四五六七八九十]+张|滤)", "NEGATE": "无效",
    "DISABLE": "无效", "DAMAGE": "伤害", "RECOVER": "回复", "EQUIP": "装备",
    "ATKCHANGE": "攻击力|攻守", "DEFCHANGE": "守备力|攻守", "TOKEN": "衍生物",
    "POSITION": "表示形式|变成.*表示", "HANDES": "丢弃", "CONTROL": "控制权",
    "COUNTER": "指示物",
}
EVENTS = {
    "EVENT_SPSUMMON_SUCCESS": "(?:特殊|融合|同调|超量|连接|灵摆|仪式)召唤",
    "EVENT_SUMMON_SUCCESS": "(?<!特殊)(?<!融合)(?<!同调)(?<!超量)(?<!连接)(?<!反转)召唤",
    "EVENT_CHAINING": "发动时|发动的场合",
    "EVENT_DESTROYED": "被.*破坏", "EVENT_TO_GRAVE": "送去墓地",
    "EVENT_REMOVE": "除外", "EVENT_LEAVE_FIELD": "从场上离开",
    "PHASE_END": "结束阶段", "PHASE_STANDBY": "准备阶段", "PHASE_BATTLE": "战斗阶段",
    "EVENT_ATTACK_ANNOUNCE": "攻击宣言", "PHASE_BATTLE_START": "战斗阶段开始",
}
PASSIVE = {
    "EFFECT_UPDATE_ATTACK": "攻击力|攻守", "EFFECT_UPDATE_DEFENSE": "守备力|攻守",
    "EFFECT_DIRECT_ATTACK": "直接攻击", "EFFECT_INDESTRUCTABLE_BATTLE": "不会被战斗破坏",
    "EFFECT_INDESTRUCTABLE_EFFECT": "不会被.*效果破坏",
    "EFFECT_CANNOT_BE_EFFECT_TARGET": "效果的对象|效果对象",
    "EFFECT_CANNOT_DISABLE_SUMMON": "召唤不会被无效", "EFFECT_CHANGE_BATTLE_DAMAGE": "战斗伤害",
    "EVENT_PRE_BATTLE_DAMAGE": "战斗伤害",
}


def evidence(effect: dict, section: str, text: str, hint: str) -> list[str]:
    zone = effect.get("Range", "")
    if section == "monster" and zone == "LOCATION_PZONE":
        return []
    if section == "pendulum" and zone == "LOCATION_MZONE":
        return []
    code = effect.get("Code", "")
    activation = re.search(r"(?:才能|也能|可以|必须|，|：|时|场合|阶段|对象|1个)发动[。（，]|发动这个效果", text)
    if not ACTIVE.search(effect.get("Type", "")):
        if not activation and code in PASSIVE and re.search(PASSIVE[code], text):
            return [code]
        return []
    if not activation:
        return []
    before, after = text[:activation.end()], text[activation.end():]
    # 自由时点和起动效果不会以「被破坏的场合」等事件为发动时点。
    if ("EFFECT_TYPE_IGNITION" in effect["Type"] or code == "EVENT_FREE_CHAIN") and re.search(
            "发动时|发动的场合|被破坏的场合|准备阶段|结束阶段", before):
        return []
    reasons = []
    categories = set(re.findall(r"CATEGORY_(\w+)", effect.get("Category", "")))
    for key, pattern in ACTIONS.items():
        if key in categories and re.search(pattern, after):
            reasons.append("CATEGORY_" + key)
    for key in re.findall(r"\w+", code):
        if key in EVENTS and re.search(EVENTS[key], before):
            reasons.append(key)
    if hint and any(re.search(p, hint) and re.search(p, after) for p in ACTIONS.values()):
        reasons.append("提示")
    if zone == "LOCATION_GRAVE" and re.search("墓地的这张卡|这张卡在墓地", before):
        reasons.append(zone)
    if zone == "LOCATION_HAND" and re.search("手卡的这张卡|这张卡从手卡|这张卡在手卡", before):
        reasons.append(zone)
    return reasons


def candidates(effect: dict, blocks: list[dict], hint: str) -> list[dict]:
    choices = []
    for b in blocks:
        if not b["number"]:
            continue
        # 「得到以下效果」的子效果可以分别发动。条件列表和选项则属于整段。
        if b["bullets"] and re.search("得到.*以下效果|获得.*以下效果", b["lines"][0]):
            parts = [(line, b["lines"][line - b["line"]]) for line in b["bullets"]]
        else:
            parts = [(b["line"], "".join(b["lines"]))]
        for line, text in parts:
            reasons = evidence(effect, b["section"], text, hint)
            if reasons:
                choices.append(dict(line=line, reasons=reasons))
    return sorted(choices, key=lambda c: -len(c["reasons"]))


def analyze(blocks: list[dict], source: str, code: int, strings: dict) -> dict:
    effects = []
    by_id = defaultdict(set)
    for e in registrations(source):
        active = bool(ACTIVE.search(e.get("Type", "")))
        desc = description(e.get("Description", ""), code)
        slots = strings.get(desc >> 4, ()) if desc else ()
        hint = slots[desc & 15] if desc and (desc & 15) < len(slots) else ""
        choices = candidates(e, blocks, hint or "")
        best = None
        if choices and (len(choices) == 1 or len(choices[0]["reasons"]) > len(choices[1]["reasons"])):
            best = choices[0]["line"]
        item = dict(**e, active=active, description=desc, hint=hint or "", candidates=choices, target=best)
        effects.append(item)
        if active and desc and desc >> 4 == code:
            by_id[desc].add(best)
    # 同一编号可能用于多个注册。只有全部指向同一段，才可作为连锁定位候选。
    lookup = {d: next(iter(lines)) for d, lines in by_id.items() if len(lines) == 1 and None not in lines}
    return dict(blocks=blocks, effects=effects, lookup=lookup)


def current_script(content: Content, code: int) -> str:
    path = Path("script") / f"c{code}.lua"
    folders = [content.root, content.root / "expansions"]
    if content.prefer_expansion:
        folders.reverse()
    for folder in folders:
        candidate = (folder / path).resolve()
        if not candidate.is_relative_to(content.root):
            raise ValueError("脚本路径越出资源目录")
        if candidate.is_file():
            return candidate.read_text(encoding="utf-8-sig")
    return ""


def inspect_cards(root: Path, database: Path, codes: list[int]):
    content = Content(root)
    cards = source_cards(root)
    with closing(sqlite3.connect(database.resolve().as_uri() + "?mode=ro", uri=True)) as db:
        if db.execute("PRAGMA user_version").fetchone()[0] != 1:
            raise ValueError("不支持的正文分段库版本")
        for code in codes or sorted(cards):
            if code not in cards:
                raise ValueError(f"卡库里没有卡号 {code}")
            name, text, _ = cards[code]
            blocks = read_blocks(db, code)
            if [line for b in blocks for line in b["lines"]] != text.splitlines():
                raise ValueError(f"{code} 正文已更新或尚未收录，请重新生成分段库")
            script_code = content.cards[code].alias or code
            source = current_script(content, script_code)
            yield dict(code=code, name=name, script=script_code if source else None,
                       **analyze(blocks, source, script_code, content.descriptions))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("content", type=Path)
    parser.add_argument("database", type=Path)
    parser.add_argument("codes", type=int, nargs="*", help="指定卡号看详情，留空统计全库")
    args = parser.parse_args()
    counts = Counter()
    for card in inspect_cards(args.content, args.database, args.codes):
        if args.codes:
            print(json.dumps(card, ensure_ascii=False, indent=2))
            continue
        counts["卡片"] += 1
        if not any(b["number"] for b in card["blocks"]):
            continue
        counts["有编号正文的卡片"] += 1
        counts["有描述定位候选的卡片"] += bool(card["lookup"])
        counts["可定位候选的描述编号"] += len(card["lookup"])
        for e in card["effects"]:
            if e["active"]:
                counts["识别的发动类注册"] += 1
                counts["有唯一首选段的发动类注册"] += bool(e["target"])
    if not args.codes:
        print(json.dumps(counts, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
