"""从已展开的中文卡库制作独立的效果正文分段库，仅依赖 Python 标准库。"""
from __future__ import annotations

import argparse
from contextlib import closing
from pathlib import Path
import re
import sqlite3


SCHEMA = """
PRAGMA foreign_keys = ON;
PRAGMA user_version = 1;
CREATE TABLE card (
    code INTEGER PRIMARY KEY,
    name TEXT NOT NULL
);
CREATE TABLE segment (
    code INTEGER NOT NULL REFERENCES card(code),
    start_line INTEGER NOT NULL CHECK (start_line >= 1),
    end_line INTEGER NOT NULL CHECK (end_line >= start_line),
    section TEXT NOT NULL CHECK (section IN ('main','pendulum','monster')),
    kind TEXT NOT NULL CHECK (kind IN ('heading','preamble','effect','unnumbered','flavor')),
    effect_no INTEGER CHECK (effect_no BETWEEN 1 AND 20),
    text TEXT NOT NULL,
    PRIMARY KEY (code, start_line),
    CHECK ((kind = 'effect') = (effect_no IS NOT NULL))
) WITHOUT ROWID;
CREATE TABLE bullet (
    code INTEGER NOT NULL,
    start_line INTEGER NOT NULL,
    line INTEGER NOT NULL,
    text TEXT NOT NULL,
    PRIMARY KEY (code, line),
    FOREIGN KEY (code, start_line) REFERENCES segment(code, start_line)
) WITHOUT ROWID;
"""


def split_text(text: str, normal: bool = False) -> list[dict]:
    """每行原文只归属一个段落，分支是段内的附加定位。保留旧版无编号正文。"""
    blocks = []
    section = "main"
    flavor = normal
    for line, raw in enumerate(text.splitlines(), 1):
        value = raw.strip()
        heading = False
        if re.match(r"^(?:←\d+\s*)?【灵摆(?:效果)?】", value):
            section, heading, flavor = "pendulum", True, False
        elif value in ("【怪兽效果】", "【怪兽描述】"):
            section, heading, flavor = "monster", True, value == "【怪兽描述】"
        number = re.match(r"^([①-⑳])\s*[：:]", value)
        if heading or number or not blocks or blocks[-1]["kind"] == "heading":
            kind = "flavor" if flavor else "unnumbered"
            if heading:
                kind = "heading"
            elif number:
                kind = "effect"
                if blocks and blocks[-1]["kind"] == "unnumbered":
                    blocks[-1]["kind"] = "preamble"
            blocks.append(dict(line=line, section=section, kind=kind, lines=[], bullets=[],
                               number=ord(number[1]) - ord("①") + 1 if number else None))
        block = blocks[-1]
        block["lines"].append(raw)
        if value.startswith("●") or re.match(r"^[1-6]·", value):
            block["bullets"].append(line)
    return blocks


def source_cards(root: Path) -> dict:
    root = root.resolve()
    expansions = root / "expansions"
    if any(p.suffix.lower() in (".zip", ".ypk") for d in (root, expansions) for p in d.glob("*")):
        raise ValueError("请使用已展开且没有压缩覆盖包的卡库目录")
    cards = {}
    for path in [root / "cards.cdb", *sorted(expansions.glob("*.cdb"))]:
        with closing(sqlite3.connect(path.as_uri() + "?mode=ro", uri=True)) as db:
            for code, name, text, typ in db.execute("SELECT id,name,desc,type FROM texts JOIN datas USING(id)"):
                cards[code] = (name or "", text or "", typ)
    return cards


def build(root: Path, output: Path) -> None:
    cards = source_cards(root)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.touch(exist_ok=False)
    try:
        with closing(sqlite3.connect(output)) as db, db:
            db.executescript(SCHEMA)
            for code, (name, text, typ) in sorted(cards.items()):
                db.execute("INSERT INTO card VALUES (?,?)", (code, name))
                for b in split_text(text, bool(typ & 0x10)):
                    start = b["line"]
                    db.execute("INSERT INTO segment VALUES (?,?,?,?,?,?,?)",
                               (code, start, start + len(b["lines"]) - 1, b["section"],
                                b["kind"], b["number"], "\n".join(b["lines"])))
                    db.executemany("INSERT INTO bullet VALUES (?,?,?,?)",
                                   ((code, start, n, b["lines"][n - start]) for n in b["bullets"]))
    except BaseException:
        output.unlink(missing_ok=True)
        raise


def read_blocks(db: sqlite3.Connection, code: int) -> list[dict]:
    rows = db.execute("SELECT start_line,section,kind,effect_no,text FROM segment "
                      "WHERE code=? ORDER BY start_line", (code,))
    blocks = {line: dict(line=line, section=section, kind=kind, number=number,
                         lines=text.split("\n"), bullets=[])
              for line, section, kind, number, text in rows}
    for start, line in db.execute("SELECT start_line,line FROM bullet WHERE code=? ORDER BY line", (code,)):
        blocks[start]["bullets"].append(line)
    return list(blocks.values())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("content", type=Path, help="含 cards.cdb 的目录")
    parser.add_argument("output", type=Path, help="新建 SQLite 文件，不覆盖已有文件")
    args = parser.parse_args()
    build(args.content, args.output)
