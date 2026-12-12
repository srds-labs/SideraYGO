# Sidera YGO

A modern, open-source Yu-Gi-Oh! client developed by SRDS.

**Sidera YGO**（简称 **Sidera**）是 SRDS 开发的现代化开源游戏王客户端。Sidera 源自拉丁语，意为群星。项目采用 Qt Quick 界面和独立决斗引擎进程，在保留 YGOPRO 协议、资源格式与开源贡献的基础上，发展独立的产品与开发路线。

开发组织：[SRDS Labs（神人科技）](https://github.com/srds-labs)，专注于游戏王相关软件及工具。

独立仓库：[srds-labs/SideraYGO](https://github.com/srds-labs/SideraYGO)，默认分支 `main`。本仓库完整保留上游及既有开发提交历史；原 [xyk-one/ygopro](https://github.com/xyk-one/ygopro) 作为历史来源保留。

## 当前进度

项目处于持续开发阶段，目前以 Windows x64 为构建和验证平台，并非已完成跨平台发布的稳定产品。

已实现的主要能力：

- Qt Quick 对局桌面、选择交互、阶段提示、卡片动画与音效。
- MyCard 登录、账号战绩和竞技匹配入口，以及 YGOPRO 协议联机、建房、观战和换备流程。
- YDK 卡组编辑、卡组选择、自定义起手、自由练习和撤销。
- 独立引擎运行本机对局、练习及标准 YRP 录像重建；录像保存、播放和分析工具。
- 读取既有卡库、卡图、卡片脚本、卡组、禁限卡表和音效资源。

自动化测试覆盖模型、MyCard 模拟服务、网络协议、QML 交互、真实本地引擎和练习录像。通过这些测试不等于所有线上服务器、所有卡片脚本、历史录像或硬件均已验证。MyCard 线上可用性取决于官方服务、账号及协议版本；双打、旧规则兼容与 AI/残局入口不作为本次发布承诺。

## 界面与操作

- 在首页点击卡组投影进入编辑。顶部可按名称或文件夹筛选卡组、切换禁限表，右侧可按卡名、卡号或进阶条件检索单卡。左键点击检索结果加入主卡组或额外卡组，右键加入副卡组。拖动卡片可跨区移动，右键点击卡组中的卡片可移除它。
- 悬停卡片查看详情。左上角从上到下显示卡图、卡名、基本信息和效果，下方为对方墓地、对方除外。右栏依次为对方表侧额外、我方除外、我方墓地。两侧每行叠放六张，右侧卡片盖住左侧卡片的四分之一，从第二排起每排也盖住上一排的四分之一。滚动可查看后续卡片。
- 对局和录像中，连锁发动或结算时，左侧详情会滚动到能识别的效果段并高亮。悬停底栏的某一环可查看该环的效果。无法确定对应段落时保留普通正文。
- 取对象时，被取对象的卡短暂闪烁亮洋红色四角框，随后保留静态框，卡面和攻守数字保持稳定。鼠标移到目标上时，发动卡才出现对应的框，两端同步收放，其他目标保持静止。移开后仅保留目标框。墓地和除外侧栏的带框卡在原位置顶，当前组优先，关系解除后恢复叠放。蓝色绕边流光表示效果正在发动。
- 怪兽种族或属性有变化时，场上小标签只显示变化后的值。两项都改变时合并显示，例如「战士 · 暗」。
- 双方玩家卡片均在左侧显示头像和 D.P，姓名左侧的圆形「先」表示先攻。受到伤害或支付 LP 时，当前 LP 后显示红色减值，回复时显示绿色加值，随后数字和顶部血条同步变化。血条以 8000 LP 为满，超过 8000 仍显示完整数值。
- 场上表侧怪兽、魔法和陷阱的效果被无效时，卡图保持原色，右上方显示静态红叉。横放和倒置时标志仍在画面右上方。场地魔法和被无效的连锁缩略图沿用同一效果。
- 发动、选卡或无效处理时，取对象框位置保持不变，攻守数值始终显示在上层。可以攻击时，卡片两侧有橙红色光焰。选卡候选的黄虚线、已选卡的绿实线和发动时的蓝色流光都沿卡外缘显示。
- 第一环发动时，手牌下方的底栏立即显示连锁。各环按发动顺序从左到右排列，显示金色编号、卡图、卡名和发动方，悬停可查看详情。金框标出正在处理的一环，已处理的卡片变暗。长连锁可横向滚动，底栏会自动跟随当前处理的位置。连锁结束后底栏留空。
- 发动或效果被无效时，中央大卡短暂闪出电弧，随后整张变暗、褪色。若仅该次发动或效果被无效，处理完该环后场上卡片的红叉消失。浅青色刻度盘中的数字表示回合计数。
- 已知里侧卡的卡面和卡背不透明度分别固定为 33% 和 10%，包括对方已知但未持续公开的手牌、双方场上的盖卡和已知的里侧除外卡。未知卡只显示卡背，公开手牌、我方额外卡组弹窗和卡片详情保持全亮。
- 联机对战时自动记住本局见过的对方手牌。洗手后仍显示记得的卡名和张数，位置仅供参考。对方从洗过的手牌盖卡时，会按怪兽、普通魔陷区和场地区匹配卡图。公开、发动或翻开时会自动纠正，同名卡逐张计算。推测不会作为选卡窗口里的已确认身份。
- 无法判断对方将哪张手牌放回卡组时，清除未持续公开的手牌记忆和相关盖卡推测，保留独立确认的盖卡。盖卡洗切只清除参与洗切的卡。记忆不跨局保存，录像按原始消息显示双方手牌。
- 点击场上我方额外卡堆，可查看全部额外卡片。卡图尺寸和间距与正常展开的手牌一致，全部保持全亮。有表侧卡时，表侧在上，里侧在下。各组中当前能特殊召唤或发动效果的卡片排在前面，显示黄色外扩波纹。其他卡片仅可悬停查看。右键或点击「关闭」返回场地。
- 右上角「菜单」提供联机、录像保存与播放、查找卡片和资源目录等入口。对局中需要确认的操作和录像播放控件会按需出现在聊天区上方。

### 本地卡组与录像

从主目录启动器进入后，点「菜单 → 本地数据目录」可打开玩家文件夹。卡组保存在 `deck/`，录像保存在 `replay/`。两个目录跨程序版本和资源更新共用。迁移安装或清理整个构建目录前，先备份 `build/sideraygo-portable/resources/user/`。

- 在卡组编辑器点「导入…」选择 YDK。导入后编辑和保存的是本地副本，重启时会恢复上次选择的本地卡组。联机房间通过「浏览…」成功提交的外部卡组也会加入本地列表。
- 在「菜单 → 播放录像」按文件名、子目录或修改日期搜索本地 YRP。通过「打开外部录像…」成功载入的录像，以及主动保存的练习和对局录像，都会保留本地副本。没有选择保存的对局不会自动归档。
- 录像载入后自动播放。「上一回合」「下一回合」可跳到相邻回合的开头，跳转和切换视角都会保留播放或暂停状态。拖动进度条可预览步数，松手后跳到目标场面并暂停。0.5×、1×、2× 和 4× 会同步调整文字提示、动画和步骤间隔，音效和背景音乐始终保持原速。
- 可以直接把 YDK 和 YRP 放进对应目录，重新打开选择列表即可看到。导入文件同名同内容时复用已有副本，内容不同则加编号。通过保存对话框主动指定的目标仍按用户选择写入。

## 架构与目录

| 路径 / 程序 | 职责 |
| --- | --- |
| `client-qt/src/` | 自研 C++ 模型、协议客户端、资源、账号和播放控制，命名空间 `sidera` |
| `client-qt/qml/` | Qt Quick 界面，模块 `Sidera.Client` |
| `client-qt/engine/` | `SideraEngine.exe`：独立本机房间、练习、录像引擎 |
| `SideraYGO.exe` | 产品入口，启动并管理引擎子进程 |
| `ocgcore/`、`script/` | 固定版本的上游 Git 子模块 |
| `gframe/` | 保留的上游实现；引擎仍使用服务器、卡组与录像代码，原版 GUI 不进入 Sidera 构建 |
| `client-qt/tests/`、`tests/` | Qt/QML 与原有数据、录像回归测试 |
| `tools/` | 依赖准备、录像分析、[卡片效果正文分段与脚本核对](docs/effect-text.md)及开发工具 |
| `docs/` | 维护说明、上游说明和历史开发记录 |
| `cmake/` | Sidera 资源解包依赖配置及原版 CMake 辅助文件 |
| `premake5.lua`、`resource/` | 原版构建及资源历史，非 Sidera 默认入口 |

客户端通过现有 TCP 协议连接房间，使用独立进程完成练习与录像重建。保留 `ygo` 命名空间的上游代码和 `YGOPRO_HEADLESS` 等兼容标识，不按品牌名称替换协议内容。

## Windows 构建与运行

需要 Git、PowerShell、CMake 3.24+、Visual Studio 2022 的 C++ x64 工具链，以及 **Qt 6.8.3 MSVC 2022 64-bit**（Quick、QuickControls2、Sql、Network；测试还需要 Test、QuickTest）。Python 3 用于原有录像工具测试。

```powershell
git clone --recurse-submodules https://github.com/srds-labs/SideraYGO.git
cd SideraYGO
./tools/windows/prepare-dependencies.ps1
./client-qt/build.ps1 -QtPath C:/Qt/6.8.3/msvc2022_64 -Deploy
```

依赖脚本准备客户端与引擎所需的固定版本源码，校验下载摘要；已有目录不会被覆盖。构建入口位于仓库根目录，输出在 `build/sidera-main/Release/`；部署输出为 `build/sideraygo-portable/`。运行包中的客户端与引擎两个可执行文件必须放在同一目录。

游戏资源不包含在程序包中。普通启动会从 MyCard 相同的官方源下载中文资源，保存在本软件运行目录的 `resources/`，之后启动时自动检查更新；不再依赖本机 MyCard 的安装目录。首次下载约 1.1 GB，进度在启动界面显示；更新失败可重试，已有资源时也可离线使用。卡组与录像另存于 `resources/user/`，不会被资源更新覆盖。详见[资源管理说明](docs/resource-updates.md)。

开发或手动资源模式仍可将 `--data-root` 指向自己已有的合法资源目录（含 `cards.cdb`，以及相配套的 `script/`、`pics/` 等）；显式指定时不自动更新该目录：

```powershell
./SideraYGO.exe --data-root D:/Games/MyCard/ygopro
```

也可手动构建：

```powershell
cmake -S . -B build/sidera-main -G "Visual Studio 17 2022" -A x64 -DCMAKE_PREFIX_PATH=C:/Qt/6.8.3/msvc2022_64 -DBUILD_TESTING=ON
cmake --build build/sidera-main --config Release --parallel 4
$env:PATH="C:/Qt/6.8.3/msvc2022_64/bin;"+$env:PATH
$env:QT_QPA_PLATFORM="offscreen"
$env:QT_QUICK_BACKEND="software"
$env:YGO_ENGINE_TEST_DATA="D:/Games/MyCard/ygopro"
ctest --test-dir build/sidera-main -C Release --output-on-failure
python -B -m unittest discover -s tests -p "*_test.py"
```

未设置真实资源路径时，依赖本地卡库的测试会明确跳过。`YGO_ENGINE_TEST_REPLAY` 可指定与卡库及脚本匹配的 YRP 录像开展额外重建测试。上述 `YGO_*` 环境变量保留，以兼容既有验证工具。旧录像若缺少对应卡片脚本或核心版本不匹配，不能保证重建。

## 兼容性与用户数据

保留 YGOPRO 网络协议、MyCard 服务端接口、YDK/YRP 文件格式及资源目录语义。默认协议版本为 `0x1362`，可通过 `--protocol-version` 指定；品牌改名不会自动改变网络协议。

Windows 配置使用 `SRDS/SideraYGO`，本地数据位于 `%LOCALAPPDATA%/SRDS/SideraYGO/`。首次启动优先复制中间版本 `SRDS/YGOSidera` 的当前卡组设置和加密登录状态；没有中间配置时，再读取最早的 `YGOPro/YGOProQuick`，不删除原数据、不覆盖新配置，也不会从旧版本恢复已经退出登录的账号。登录状态仍由 Windows DPAPI 保护；无需迁移旧缓存，Qt 会在新应用目录生成缓存。引擎使用 `SideraEngine-*` 临时工作目录。日志通过标准错误输出及构建/测试日志提供，不收集或记录密码。

## 开源许可证与致谢

本项目保留原有 [GNU GPL v2 许可证](LICENSE)，并保留原作者署名和上游历史。第三方组件按照各自许可证使用，见 [第三方声明](THIRD_PARTY_NOTICES.md)。独立品牌不意味着重新许可上游代码。

感谢 [Fluorohydride/ygopro](https://github.com/Fluorohydride/ygopro)、[ygopro-core](https://github.com/Fluorohydride/ygopro-core)、[ygopro-scripts](https://github.com/Fluorohydride/ygopro-scripts)、MyCard 社区，以及 Qt、Lua、libevent、SQLite、miniaudio、LZMA 和字体项目的作者与贡献者。

Sidera YGO 是非官方社区项目，与 KONAMI 无隶属、赞助或授权关系。Yu-Gi-Oh! 及相关商标、卡片图片和其他内容的权利属于各自权利人；源码许可证不授予这些素材的使用或再分发权利。

## 继续开发

从 [AGENTS.md](AGENTS.md) 的按需索引开始：环境配置阅读本页构建与日常命令章节，界面/启动问题阅读[后台调试指南](docs/debugging.md)，引擎/协议/录像改动阅读[兼容性指南](docs/engine-compatibility.md)。涉及旧工作区恢复、品牌或配置迁移、历史验收与公开发行时，再读取[开发交接](docs/DEVELOPMENT_HANDOFF.md)和[迁移验收](docs/MIGRATION_VALIDATION.md)的对应章节；普通改动无需全文重读历史文档。

### Codex 项目与日常命令

本机已有运行包时，双击项目主目录的 `SideraYGO.exe` 即可打开测试版。这是原生启动器，不经过 CMD 或 PowerShell，也不强制指定 `build/dev-data/`。它根据 `build/sideraygo-portable/current.txt` 打开 `versions/` 中的当前程序；资源和卡组共用安装目录下的 `resources/`。Package 在独立版本目录生成并验证新版后切换指针，不覆盖旧窗口使用的 EXE/DLL；下次启动使用新版。不要单独移动版本目录内的 EXE，也不要再从安装目录顶层遗留的旧 EXE 启动。入口由 Package 生成并被 Git 忽略；它不自动构建，更新源码后先执行 Package。

仓库的 [AGENTS.md](AGENTS.md) 记录开发约定，[Actions 配置](.codex/environments/environment.toml) 提供准备环境、构建并测试、运行测试、生成运行包和 Run。这些按钮统一调用 `tools/windows/dev.ps1`，需要 PowerShell 7（`pwsh`）；完整补充回归还需要 PATH 中的 `g++`。

先在本机创建 `.codex/local.psd1`（已被 Git 忽略），填写实际路径：

```powershell
@{
    QtPath = 'C:/Qt/6.8.3/msvc2022_64'
    DataSource = 'D:/Games/isolated-ygo-data'
    # 可选：与卡库、脚本匹配的本地录像，不提交到 Git。
    # Replay = 'D:/Replays/example.yrp'
}
```

`DataSource` 应包含 `cards.cdb` 和展开的 `script/`，可包含 `lflist.conf`、`strings.conf`。Setup 首次复制这些资源到 `build/dev-data/`，生成 40 张青眼白龙的测试卡组；不会复制账号或玩家卡组，也不会更新已有测试目录。真实卡库/脚本需自行保持匹配，不要将资源包中的扩展覆盖机制误当成已展开资源。Qt 也可用进程环境变量 `SIDERA_QT_PATH` 或命令行 `-QtPath` 指定。

```powershell
./tools/windows/dev.ps1 -Action Setup
./tools/windows/dev.ps1 -Action Build
./tools/windows/dev.ps1 -Action Test
./tools/windows/dev.ps1 -Action Package
./tools/windows/dev.ps1 -Action Run
```

Build 包含 Release 构建、CTest、Python 单元测试、录像手牌可见性及两个独立 C++ 回归；Test 只测试当前已有构建。Package 另外生成并验证独立运行包，同时生成主目录 EXE 入口。Run 打开上次打包的可见程序，默认与双击运行包 EXE 的参数一致，不自动构建；供用户主动使用，代理调用前需获明确许可。修改源码后需重新 Package。`-DataRoot` 可显式指定另一份独立测试资源，`-Replay` 可指定录像；未提供录像会明确跳过该外部样本用例。

每个 worktree 有独立的 build 目录；本地配置不随 Git 复制，需要在新工作树中配置后再次 Setup。可复用只读 Qt SDK，不要复制旧 CMake 缓存，也不要共享可写测试卡组。自动测试默认离屏、软件渲染；实际窗口、硬件声画和真实服务验收属于独立范围，代理不得因此自行操作桌面。

Package 成功后自动清理多余的程序版本，通常只保留当前版和上一可回退版；正在运行、被占用或无法确认安全的旧版额外保留，后续更新时重试。资源、卡组和录像不参与程序版本清理，详见[保留规则](docs/resource-updates.md#程序版本保留与清理)。
