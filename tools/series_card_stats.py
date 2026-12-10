#!/usr/bin/env python3
"""按 YGOPRO 的 setcode 匹配规则统计系列卡牌数量。

默认读取本仓库根目录下的 cards.cdb 和 strings.conf，并生成 CSV。
默认排除衍生物，并按 texts.name 去重，因此同名、不同卡图（不同密码）的记录只计一次。
"""

from __future__ import annotations

import argparse
import csv
import re
import sqlite3
import sys
from dataclasses import dataclass
from pathlib import Path


SCRIPT_ROOT = Path(__file__).resolve().parent.parent
SETNAME_PATTERN = re.compile(r"^!setname\s+0x([0-9a-fA-F]+)\s+([^\t\r\n]+)")

# 与 gframe/data_manager.cpp 中 DataManager::extra_setcode 保持一致。
EXTRA_SETCODES: dict[int, set[int]] = {
    8512558: {0x8F, 0x54, 0x59, 0x82, 0x13A},
    55088578: {0x8F, 0x54, 0x59, 0x82, 0x13A},
}
TYPE_TOKEN = 0x4000


@dataclass(frozen=True)
class Card:
    card_id: int
    alias: int
    card_type: int
    name_key: str
    setcodes: frozenset[int]


def parse_setnames(path: Path) -> list[tuple[int, str]]:
    """读取 strings.conf 内的 !setname 条目，保留文件中的显示顺序。"""
    setnames: list[tuple[int, str]] = []
    seen_codes: set[int] = set()

    for line_number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        match = SETNAME_PATTERN.match(line)
        if not match:
            continue
        code = int(match.group(1), 16)
        if code in seen_codes:
            raise ValueError(f"{path}:{line_number} 的系列 code 0x{code:X} 重复")
        seen_codes.add(code)
        setnames.append((code, match.group(2)))

    if not setnames:
        raise ValueError(f"{path} 中没有 !setname 条目")
    return setnames


def unpack_setcodes(card_id: int, packed_setcode: int) -> frozenset[int]:
    """复现 write_setcode：将 datas.setcode 的 64 位值分解成 16 位标签。"""
    if card_id in EXTRA_SETCODES:
        return frozenset(EXTRA_SETCODES[card_id])

    tags: set[int] = set()
    value = packed_setcode & ((1 << 64) - 1)
    while value:
        tag = value & 0xFFFF
        if tag:
            tags.add(tag)
        value >>= 16
    return frozenset(tags)


def load_cards(path: Path) -> list[Card]:
    """从客户端实际使用的 datas/texts 表读取卡牌。"""
    with sqlite3.connect(path) as connection:
        rows = connection.execute(
            """
            SELECT datas.id, datas.alias, datas.type, datas.setcode, texts.name
            FROM datas
            INNER JOIN texts ON datas.id = texts.id
            """
        ).fetchall()

    cards: list[Card] = []
    for card_id, alias, card_type, packed_setcode, name in rows:
        # 无名称记录不与其他无名称记录合并，避免意外丢失数据。
        name_key = name.strip() if name and name.strip() else f"__unnamed_id_{card_id}"
        cards.append(
            Card(
                card_id=card_id,
                alias=alias,
                card_type=card_type,
                name_key=name_key,
                setcodes=unpack_setcodes(card_id, packed_setcode),
            )
        )
    return cards


def matches_setcode(card_setcode: int, wanted_setcode: int) -> bool:
    """逐位复现 ocgcore/card_data.h 的 check_setcode。"""
    set_type = wanted_setcode & 0x0FFF
    set_subtype = wanted_setcode & 0xF000
    return bool(
        card_setcode
        and (card_setcode & 0x0FFF) == set_type
        and (card_setcode & set_subtype) == set_subtype
    )


def card_belongs_to(card: Card, series_code: int) -> bool:
    return any(matches_setcode(tag, series_code) for tag in card.setcodes)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="按 YGOPRO setcode 统计系列卡牌数量")
    parser.add_argument(
        "--cards-db",
        type=Path,
        default=SCRIPT_ROOT / "cards.cdb",
        help="cards.cdb 路径（默认：仓库根目录/cards.cdb）",
    )
    parser.add_argument(
        "--strings",
        type=Path,
        default=SCRIPT_ROOT / "strings.conf",
        help="strings.conf 路径（默认：仓库根目录/strings.conf）",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=SCRIPT_ROOT / "series-card-counts-dedup-by-name.csv",
        help="输出 CSV 路径",
    )
    parser.add_argument(
        "--no-dedup",
        action="store_true",
        help="不按卡名去重，直接统计 datas 表记录数",
    )
    parser.add_argument(
        "--include-tokens",
        action="store_true",
        help="将衍生物（datas.type 的 TYPE_TOKEN / 0x4000 位）纳入统计",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    for path in (args.cards_db, args.strings):
        if not path.is_file():
            print(f"找不到输入文件：{path}", file=sys.stderr)
            return 2

    try:
        setnames = parse_setnames(args.strings)
        loaded_cards = load_cards(args.cards_db)
    except (OSError, sqlite3.Error, ValueError) as error:
        print(f"统计失败：{error}", file=sys.stderr)
        return 1

    token_count = sum(bool(card.card_type & TYPE_TOKEN) for card in loaded_cards)
    cards = (
        loaded_cards
        if args.include_tokens
        else [card for card in loaded_cards if not card.card_type & TYPE_TOKEN]
    )

    results: list[tuple[int, str, int, int, int]] = []
    for code, name in setnames:
        matches = [card for card in cards if card_belongs_to(card, code)]
        raw_count = len(matches)
        name_count = len({card.name_key for card in matches})
        alias_count = len({card.alias or card.card_id for card in matches})
        selected_count = raw_count if args.no_dedup else name_count
        results.append((code, name, selected_count, raw_count, alias_count))

    args.output.parent.mkdir(parents=True, exist_ok=True)
    with args.output.open("w", encoding="utf-8-sig", newline="") as file:
        writer = csv.writer(file)
        writer.writerow(
            [
                "series_code",
                "series_name",
                "card_count",
                "card_rows_before_name_dedup",
                "canonical_original_cards_by_alias",
            ]
        )
        writer.writerows(
            (f"0x{code:X}", name, count, raw_count, alias_count)
            for code, name, count, raw_count, alias_count in results
        )

    unique_names = {card.name_key for card in cards}
    cards_with_series = [card for card in cards if card.setcodes]
    unique_names_with_series = {card.name_key for card in cards_with_series}
    mode = "未去重（datas 表记录）" if args.no_dedup else "按完整卡名去重"
    print(f"统计口径：{mode}")
    print(
        "衍生物：已纳入" if args.include_tokens else f"衍生物：已排除 {token_count} 条 TYPE_TOKEN 记录"
    )
    print(f"数据库记录：{len(cards)}；不同卡名：{len(unique_names)}")
    print(
        f"带系列记录：{len(cards_with_series)}；"
        f"带系列的不同卡名：{len(unique_names_with_series)}"
    )
    print(f"系列数：{len(results)}；结果已写入：{args.output}")
    print("数量前 20：")
    for code, name, count, raw_count, _ in sorted(
        results, key=lambda row: (-row[2], row[0])
    )[:20]:
        suffix = f"（原始记录 {raw_count}）" if not args.no_dedup else ""
        print(f"  0x{code:X} {name}: {count}{suffix}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
