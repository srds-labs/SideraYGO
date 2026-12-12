# 卡片效果正文分段与脚本核对

## 生成可复用的中文分段库

Python 3.10+，只使用标准库。从仓库根目录运行以下命令。输入目录需包含已展开的
`cards.cdb`，可有按文件名排序覆盖的 `expansions/*.cdb`。生成时不需要脚本目录。

```powershell
$contentPath = "build/dev-data"
$database = "build/effect-text/dev.sqlite3"
python -B tools/effect_text.py $contentPath $database
```

工具只读原卡库，另建 SQLite 文件，拒绝覆盖已有文件。正文或分段规则变更时可生成新文件，
核对后再切换使用者。只更新脚本时直接重新分析即可。生成物留在本地，不随仓库发布。

## 查询正文

`PRAGMA user_version` 为 1。库中只有三张表，按卡号读出原文段落即可独立使用。

| 表 | 内容 |
| --- | --- |
| `card` | 卡号 `code` 和卡名 `name`。空正文仍保留卡片记录 |
| `segment` | 每个段落的原文、起止行、区域、类型和效果编号，以卡号和起始行为主键 |
| `bullet` | ● 子项和骰子点数分支的原文与行号。通过 `code, start_line` 关联所属段落 |

```sql
SELECT section, kind, effect_no, start_line, end_line, text
FROM segment WHERE code = 27548199 ORDER BY start_line;
```

- 行号从 1 开始，含首尾，按原文换行计数。段内换行统一为 LF，忽略末尾的换行符。
  按顺序拼接各段时段间加一个 LF。子项已包含在所属段落中，无需重复拼接。
- `section` 为 `main`、`pendulum` 或 `monster`。同一卡的灵摆①与怪兽①分别存储。
- `kind` 区分分区标题 `heading`、前置说明 `preamble`、编号效果 `effect`、
  无编号原文 `unnumbered` 和通常怪兽描述 `flavor`。只有行首的①：等标记产生
  `effect_no`。不按句号切分旧文本，也不把次数限制中引用的编号算作新效果。

## 按当前脚本核对

以下命令需要匹配的完整资源目录。指定卡号时输出逐卡详情，省略卡号时统计全库。

```powershell
python -B tools/effect_map.py $contentPath $database 62782218 27548199
python -B tools/effect_map.py $contentPath $database
```

分析器先逐行比对分段与当前卡库正文，再读取当前 Lua 和卡库提示。只在内存中计算，
不执行 Lua，不向分段库写入描述编号、脚本信息或对应关系。客户端尚未使用分析结果。

- `blocks` 是正文段落。`effects` 中的 `line` 是脚本构造效果的行号，
  `candidates` 给出可能的正文行与依据，`target` 是依据最多且没有并列的候选行。
- `lookup` 以完整的协议描述 ID 为键，值为正文行号。同一脚本中共享描述 ID 的
  发动类注册必须一致指向同一行。缺少描述、跨卡引用、并列或冲突时不提供该定位。
- 静态规则识别常见的单行构造、克隆、属性设置和注册，参考处理类别、发动事件、
  所在区域与提示词。动态生成、辅助函数封装、复制效果和表述相近的效果可能漏判或错判。
  统计的是候选覆盖量。它不能衡量匹配准确率，也不保证每个脚本注册都能在对局中发动。
