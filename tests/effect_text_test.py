"""分段库与按需脚本分析的独立回归，不依赖玩家资源。"""
from contextlib import closing
from pathlib import Path
import sqlite3
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from effect_map import analyze, inspect_cards
from effect_text import build, read_blocks, split_text


def registration(slot, category):
    return f"""
local e=Effect.CreateEffect(c)
e:SetDescription(aux.Stringid(id,{slot}))
e:SetCategory(CATEGORY_{category})
e:SetType(EFFECT_TYPE_IGNITION)
c:RegisterEffect(e)
"""


TEXT = "这个卡名的①②各能使用1次。\r\n①：自己主要阶段才能发动。特殊召唤。\r\n②：自己主要阶段才能发动。破坏。"


class EffectTextTest(unittest.TestCase):
    def test_pendulum_sections_and_number_references(self):
        text = ("←4 【灵摆】 4→\n每回合只能使用①一次。\n①：选择以下效果。\n●抽卡\n●回复\n"
                "【怪兽效果】\n调整＋怪兽\n①：攻击力上升。\n②：抽卡。")
        blocks = split_text(text)
        self.assertEqual([(b["section"], b["number"], b["line"]) for b in blocks if b["number"]],
                         [("pendulum", 1, 3), ("monster", 1, 8), ("monster", 2, 9)])
        self.assertEqual(blocks[2]["bullets"], [4, 5])
        self.assertEqual(blocks[1]["kind"], "preamble")
        self.assertEqual([s for b in blocks for s in b["lines"]], text.splitlines())

    def test_no_invented_effects(self):
        self.assertEqual(split_text("旧文本。还有一句。\n另一行。")[0]["kind"], "unnumbered")
        self.assertEqual(split_text("背景故事", normal=True)[0]["kind"], "flavor")
        self.assertEqual(split_text(""), [])
        blocks = split_text("←1 【灵摆】 1→\n①：效果。\n【怪兽描述】\n故事。", normal=True)
        self.assertEqual([b["kind"] for b in blocks], ["heading", "effect", "heading", "flavor"])

    def test_shared_description_ties_and_unknown_descriptions(self):
        lua = registration(0, "DESTROY") + registration(0, "SPECIAL_SUMMON")
        result = analyze(split_text(TEXT), lua, 101, {})
        self.assertEqual([e["target"] for e in result["effects"]], [3, 2])
        self.assertFalse(result["lookup"])
        tie = TEXT.replace("特殊召唤", "破坏")
        self.assertFalse(analyze(split_text(tie), registration(0, "DESTROY"), 101, {})["lookup"])
        unknown = registration("variable", "DESTROY")
        self.assertFalse(analyze(split_text(TEXT), unknown, 101, {})["lookup"])

    def test_granted_bullets_are_independent_but_conditions_are_not(self):
        text = "①：得到以下效果。\n●自己主要阶段才能发动。特殊召唤。\n●自己主要阶段才能发动。破坏。"
        lua = registration(1, "DESTROY")
        self.assertEqual(analyze(split_text(text), lua, 101, {})["lookup"], {1617: 3})
        text = "①：包含以下内容时才能发动。破坏。\n●加入手卡\n●特殊召唤"
        self.assertEqual(analyze(split_text(text), lua, 101, {})["lookup"], {1617: 1})

    def test_identical_actions_need_trigger_or_zone_evidence(self):
        text = ("←1 【灵摆】 1→\n①：自己主要阶段才能发动。破坏。\n【怪兽效果】\n"
                "①：自己主要阶段才能发动。破坏。\n②：对方的效果发动时才能发动。那个发动无效并破坏。")
        lua = registration(0, "DESTROY").replace("c:Register", "e:SetRange(LOCATION_MZONE)\nc:Register")
        self.assertEqual(analyze(split_text(text), lua, 101, {})["lookup"], {1616: 4})
        self.assertFalse(analyze(split_text(text), registration(0, "DESTROY"), 101, {})["lookup"])

    def test_clone_and_passive_do_not_shift_description(self):
        text = "①：攻击力上升。\n②：对方的效果发动时才能发动。那个发动无效。"
        lua = """--[[
local ghost=Effect.CreateEffect(c)
c:RegisterEffect(ghost)
]]
local p=Effect.CreateEffect(c)
p:SetType(EFFECT_TYPE_EQUIP)
p:SetCode(EFFECT_UPDATE_ATTACK)
c:RegisterEffect(p)
local e=Effect.CreateEffect(c)
e:SetDescription(aux.Stringid(101,0))
e:SetType(EFFECT_TYPE_QUICK_O)
e:SetCode(EVENT_CHAINING)
c:RegisterEffect(e)
local f=e:Clone()
c:RegisterEffect(f)
"""
        result = analyze(split_text(text), lua, 101, {})
        self.assertEqual([e["target"] for e in result["effects"]], [1, 2, 2])
        self.assertEqual(result["lookup"], {1616: 2})

    def test_database_has_no_script_dependency(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            path = root / "seg.sqlite3"
            source = root / "cards.cdb"
            with closing(sqlite3.connect(source)) as db, db:
                db.execute("CREATE TABLE datas(id,alias,setcode,type,atk,def,level,race,attribute)")
                db.execute("INSERT INTO datas VALUES(101,0,0,33,0,0,0,0,0)")
                db.execute("CREATE TABLE texts(id,name,desc," + ",".join(f"str{i}" for i in range(1,17)) + ")")
                db.execute("INSERT INTO texts(id,name,desc,str1) VALUES(101,'测试',?,'不入库')", (TEXT,))
            build(root, path)
            original = path.read_bytes()
            with self.assertRaises(FileExistsError):
                build(root, path)
            with closing(sqlite3.connect(path)) as db:
                self.assertEqual(db.execute("PRAGMA integrity_check").fetchone(), ("ok",))
                self.assertEqual(db.execute("PRAGMA foreign_key_check").fetchall(), [])
                self.assertEqual(read_blocks(db, 101), split_text(TEXT))
                self.assertNotIn("不入库", "".join(db.iterdump()))
            script = root / "script/c101.lua"
            script.parent.mkdir()
            for category, line in (("DESTROY", 3), ("SPECIAL_SUMMON", 2)):
                script.write_text(registration(0, category), encoding="utf-8")
                result, = inspect_cards(root, path, [101])
                self.assertEqual(result["lookup"], {1616: line})
                self.assertEqual(path.read_bytes(), original)
            with closing(sqlite3.connect(source)) as db, db:
                db.execute("UPDATE texts SET desc='新增一行' || char(10) || desc")
            with self.assertRaisesRegex(ValueError, "正文已更新"):
                list(inspect_cards(root, path, [101]))

    def test_text_only_expansion_and_bullet_rows(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "expansions").mkdir()
            text = "①：投掷骰子。\n1·抽卡。\n2·回复。\n②：其他效果。"
            for path, body in [(root / "cards.cdb", "旧版"), (root / "expansions/a.cdb", text)]:
                with closing(sqlite3.connect(path)) as db, db:
                    db.execute("CREATE TABLE datas(id,type)")
                    db.execute("INSERT INTO datas VALUES(101,33)")
                    db.execute("CREATE TABLE texts(id,name,desc)")
                    db.execute("INSERT INTO texts VALUES(101,'测试',?)", (body,))
            build(root, root / "segments.sqlite3")
            with closing(sqlite3.connect(root / "segments.sqlite3")) as db:
                self.assertEqual(read_blocks(db, 101), split_text(text))
                self.assertEqual(db.execute("SELECT start_line,line,text FROM bullet ORDER BY line").fetchall(),
                                 [(1, 2, "1·抽卡。"), (1, 3, "2·回复。")])
