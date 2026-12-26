# 第三方组件与来源

Sidera YGO 由 SRDS 继续开发，基于 Fluorohydride/ygopro 及后续贡献。保留根目录 GPL v2 原文、原作者署名、完整提交历史和源码中的许可证说明。本文件是索引，不替代完整许可证，也不将第三方内容重新许可。

| 组件 | 本次使用版本 / 位置 | 许可证与来源 |
| --- | --- | --- |
| YGOPRO | `gframe/` 等上游历史 | [GPL v2](LICENSE)，[上游](https://github.com/Fluorohydride/ygopro)；原说明见 `docs/upstream/README.ygopro.md` |
| ocgcore | 子模块 `2ba354e0741739576b3a87d6cb69ae4599f8389b` | MIT，见 `ocgcore/LICENSE`，Copyright 2015 Fluorohydride |
| 卡片脚本 | 子模块 `66232744a40518620b921940292e4e6998753acc` | GPL v2，见 `script/LICENSE`；脚本各自保留贡献者信息 |
| Qt | 6.8.3，Core/Gui/Quick/QuickControls2/Qml/Sql/Network 等 | 多许可证，按具体文件及模块声明选择；本次 SDK 中所用主要模块头文件均列出 LGPL-3.0-only、GPL-2.0-only、GPL-3.0-only 或商业授权选项；不是将所有 Qt 模块一概视为 GPL v2 |
| Qt Image Formats | Qt 6.8.3 的 qwebp 插件 | [Qt Image Formats](https://code.qt.io/cgit/qt/qtimageformats.git/tree/?h=v6.8.3)，随包保留插件 SBOM，内含 [libwebp](https://chromium.googlesource.com/webm/libwebp/+/refs/heads/main/COPYING) |
| libevent | 2.1.12-stable，`event/` | BSD 3-Clause 及随附的个别文件声明，保留 `event/LICENSE` |
| libarchive | 3.8.11，`libarchive/`，静态链接的资源解包组件 | BSD 类许可证及各文件声明，原文 `libarchive/COPYING`；[固定发布版本](https://github.com/libarchive/libarchive/releases/tag/v3.8.11) |
| Zstandard | 1.6.0，`zstd/`，静态链接 | 采用 BSD 3-Clause，原文 `zstd/LICENSE`；[固定发布版本](https://github.com/meta/zstd/releases/tag/v1.6.0) |
| Lua | 5.4.8，`lua/` | MIT，原文在 `lua/src/lua.h` 末尾 |
| SQLite | 3.50.1 头文件，`sqlite3/`；运行时 SQLite 随 Qt Sql 插件 | SQLite 公共领域声明，见源码；Qt 插件本身遵循 Qt 许可 |
| miniaudio | `b04047d31e5e6184be728264c2e058772a6b963f` 的 `extras/miniaudio_split/` | 公共领域或 MIT-0，原文在 `miniaudio.h` 末尾；[来源](https://github.com/mackron/miniaudio/commit/b04047d31e5e6184be728264c2e058772a6b963f) |
| LZMA SDK | `gframe/lzma/` | Igor Pavlov，文件头公共领域声明 |
| Oxanium | `client-qt/qml/art/Oxanium.ttf` | SIL Open Font License 1.1，完整原文 `Oxanium-LICENSE.txt` |

Qt 官方资料：[Qt 6.8 licensing](https://doc.qt.io/qt-6.8/licensing.html)、[开源许可义务](https://www.qt.io/development/open-source-lgpl-obligations)。准确的第三方清单以所使用 SDK 的 `sbom/`、模块源码及插件声明为准。发行前必须保留许可证、提供适用许可证所要求的对应源码，并核对实际打包插件及其依赖。不能仅凭几个头文件判断整个可分发包的合规性。

本地部署脚本随包复制本项目及已准备依赖的许可证、Qt SDK 的 SBOM 索引。开发用本地部署不等于已经完成公开二进制发行审核。GitHub 自动化以源码构建和测试为主，不自动发布正式二进制 Release。

## 素材与商标

现有 MyCard 图标、默认头像和其他界面素材为既有实现所引用内容，独立迁移不改变其作者和权属。图标和头像的独立再分发授权尚需逐项核实，不能将其自动列为本项目 GPL 授权；本次不添加或重绘正式 Logo。

可选译名、日文读音和在线卡图来自[百鸽](https://ygocdb.com/api)，日英效果文字取自 [Yaml Yugi](https://github.com/DawnbrandBots/yaml-yugi)。客户端按需读取这些来源的公开数据，程序包和源码仓库不包含其卡库或卡图。

外部 `cards.cdb`、卡图、音效及玩家自己的卡组等不随程序自动打包。卡片文字、图像、商标和音频可能拥有独立权利，使用者及发行者应分别确认。Yu-Gi-Oh! 属于其权利人，本项目不暗示 KONAMI 的认可或授权。

## 未进入默认产品构建的历史依赖

原版 GUI 的 Irrlicht、FreeType、irrKlang 等构建文件仍保留供追溯。它们没有因为目录保留就被链接到 Sidera；若单独恢复原版构建，需要遵守它们各自的许可证及再分发条件。不要将原版 GUI 的许可证/素材情况套用于新的默认部署清单。
