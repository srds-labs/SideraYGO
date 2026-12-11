# Sidera YGO 开发交接

更新日期：2026-12-12（Asia/Tokyo）。本文面向新工作区及新的 Codex 项目，记录实际状态，不代表所有卡片和线上环境已验收。

## 1. 仓库与身份

- 正式仓库：https://github.com/srds-labs/SideraYGO ，Public，默认分支 `main`，不属于 GitHub Fork 网络。
- 开发组织：SRDS Labs（神人科技），GitHub `srds-labs`；维护者个人账号由 `ParseeX` 更名为 `xyk-one`。
- 产品：Sidera YGO / Sidera；开发者品牌：SRDS。
- 程序：`SideraYGO.exe`、`SideraEngine.exe`；CMake 项目 `SideraYGO`；自研命名空间 `sidera`；QML `Sidera.Client`。
- 原仓库：https://github.com/xyk-one/ygopro ，原开发分支 `codex/qt-quick-client` 保留在 `4ebb7989`。
- 上游：https://github.com/Fluorohydride/ygopro 。上游 `ygo` 命名空间、协议、版权说明保留，不应全局替换 YGOPRO。

先独立创建仓库，再使用 GitHub Transfer ownership 转移到组织。转移前后 repository ID 均为 `1490654233`，提交与原 Actions 运行记录保留，没有删除重建、历史重写、Squash 或强制推送。之后直接将同一个仓库从 `YGOSidera` 更名为 `SideraYGO`，repository ID 仍相同。未创建正式 Release。

两代旧配置目录与 `build/sidera-portable/` 中的旧名称部署包均保留；最终程序包使用 `build/sideraygo-portable/`，不要启动混淆。最终更名前另有 `build/sidera-before-final-name.bundle` 作为额外历史备份。

品牌迁移时的工作区位于 `D:/github/ygopro`，目录名不是产品标识。2026-12-11 已另行克隆独立 Codex 工作区 `D:/github/srds-lab/SideraYGO`；旧工作区保留，不要因为旧目录名再次迁移产品。

```text
origin    https://github.com/srds-labs/SideraYGO.git
legacy    https://github.com/xyk-one/ygopro.git
upstream  https://github.com/Fluorohydride/ygopro.git
main      tracks origin/main
```

阶段提交：

| 提交 | 工作 |
| --- | --- |
| `888ade34` | 保存迁移前资源、子模块版本和已有开发工具 |
| `74c947be` | 产品、程序、QML、命名空间及用户配置迁移 |
| `7998a85e` | 产品 README、许可证索引与历史文档 |
| `28043a14` | 根构建入口、固定依赖准备和 Sidera CI |
| `d3b8538c` | 组织地址、离屏部署插件和首版交接文档 |
| `3c9715f9` | 将运行包验收纳入 CI |
| `b4dd0911` | 最终更名 Sidera YGO，并兼容两代旧配置 |
| 后续文档提交 | 最终验收记录与本交接文档；以 `git log` 为准 |

## 2. 本地备份与安全边界

迁移前备份：`D:/github/_backups/YGOSidera-migration-20261210-103007/`。

包含主仓库与两个子模块的 Git bundle、工作区/索引补丁、原 Git 配置、分支/Remote/状态清单、未跟踪开发文件与校验清单。bundle 已验证。原仓库和原分支未删除。

原工作区中的 `.codex-attachments/`、下载压缩包、`setup.bat`、Python 缓存等仍留在本地；它们不是本次待提交代码，不要用 `git add .`、`git clean` 或强制重置清理。旧 `build/qt-client-*` 运行包保留，新的运行包在 `build/sideraygo-portable/`，未替换 MyCard 安装目录。

新项目建议重新克隆，不要复制含凭据的用户目录。备份中的 Git 配置仅用于本地恢复，勿公开上传。若回退某阶段，应使用普通 revert 并重新构建，不改写历史。所有权回退需另行明确授权。

## 3. 项目结构与实际依赖

- `client-qt/src/`：账号、卡库、卡组、协议、状态、选择、播放及引擎进程管理。
- `client-qt/qml/`：对局、首页卡盒/投影、卡组编辑、练习和登录等界面。本次只改产品标题，没有改布局和动画参数。
- `client-qt/engine/`：独立引擎进程；复用 `gframe/netserver.cpp`、`single_duel.cpp`、`deck_manager.cpp`、`replay.cpp` 和 LZMA。
- `gframe/`：保留上游，不能因新品牌删除。默认产品不编译旧 GUI，也不依赖 Irrlicht。
- `ocgcore/`、`script/`：上游子模块。URL 仍为 Fluorohydride 的真实上游，组织迁移无需改写。
- `client-qt/tests/`：8 组 Qt/QML 测试，含独立资源更新及启动回退回归；`tests/`：原有 C++ 数据/卡组和 Python 录像测试。
- `tools/replay_log/`、`tools/replay_native/`：录像分析及 native bridge；`tools/windows/`：可重复依赖准备和许可证部署。
- 根 `CMakeLists.txt` 是 Sidera 默认构建入口；`cmake/`、`premake5.lua` 是原版历史入口。
- `.github/workflows/build.yml`：Windows Sidera CI；`legacy-build.yml`：原版构建，仅手动触发，不用于 Sidera 验收。

固定版本：ocgcore `a82cf030165cb3b2f0428ca9fc76e6d108845e73`；script `66232744a40518620b921940292e4e6998753acc`；Lua 5.4.8；libevent 2.1.12-stable；SQLite 3.50.1 头文件；miniaudio `b04047d31e5e6184be728264c2e058772a6b963f` 的 split 源码；Qt 6.8.3 MSVC 2022 x64。

旧 `mercury233/miniaudio` 下载地址已失效。准备脚本从 `mackron/miniaudio` 获取同一个提交，保留 COM 补丁。新下载的 C/H 文件与原本使用的文件逐字节一致，并未升级音频实现。

## 4. 新工作区构建

```powershell
git clone --recurse-submodules https://github.com/srds-labs/SideraYGO.git
cd SideraYGO
./tools/windows/prepare-dependencies.ps1
./client-qt/build.ps1 -QtPath C:/Qt/6.8.3/msvc2022_64 -DataRoot D:/Games/MyCard/ygopro -Deploy
```

需要 Visual Studio 2022 C++ x64、CMake 3.24+、PowerShell、Git。Qt 需要 Quick、QuickControls2、Sql、Network；测试需要 Test 和 QuickTest。CI 使用 Python/aqtinstall 3.3.0 安装同版 SDK。

输出：`build/sidera-main/Release/`；部署：`build/sideraygo-portable/`。客户端按同目录寻找 `SideraEngine.exe`。资源路径需包括卡库、对应脚本以及卡组；练习首页测试还需要至少一个主卡组非空的 `deck/*.ydk`，不能只给空源码目录。

依赖准备脚本对下载包校验 SHA256；不覆盖已有依赖目录。发现不完整目录会停止，避免损坏本地修改。新工作区已验证全新子模块初始化及固定依赖获取。

## 5. 测试与证据

```powershell
$env:PATH="C:/Qt/6.8.3/msvc2022_64/bin;"+$env:PATH
$env:QT_QPA_PLATFORM="offscreen"
$env:QT_QUICK_BACKEND="software"
$env:YGO_ENGINE_TEST_DATA="D:/Games/MyCard/ygopro"
ctest --test-dir build/sidera-main -C Release --output-on-failure
python -B -m unittest discover -s tests -p '*_test.py'
python -B tests/replay_hand_visibility_test.py
```

最后一项需要 `g++`；原有 `tests/card_data_compat_test.cpp` 与 `tests/deck_share_test.cpp` 也已用 g++ 编译执行通过。不要把 Python unittest discovery 的 25 项当成执行了所有独立 C++/集成脚本。

初次独立品牌迁移的验证基线如下；最终 SideraYGO 改名后的完整结果见[最终验收记录](MIGRATION_VALIDATION.md)：

| 验证 | 实际结果 |
| --- | --- |
| Release 根目录完整构建 | 成功，客户端与引擎均使用新文件名和 Windows 元数据 |
| Qt 模型 | 最终品牌补充两代迁移回归，结果见最终验收记录 |
| MyCard 模拟服务 | 10 通过，1 个线上认证检查未启用 |
| 网络 | 70 通过，2 个旧版可见客户端/房间夹具未启用 |
| 主界面 QML | 154 通过，2 个线上头像/分数检查未启用 |
| 练习首页 QML | 10 通过 |
| 引擎 | 14 通过，未指定外部录像的项目跳过；随后单独补跑原版录像通过 |
| 部署包引擎集成 | 15 通过、0 跳过，含真实本机对局、练习录像、旧版录像重建 |
| Python 单元测试 | 25 通过 |
| 原版录像分析 | 124 个响应、241 批消息；原版解析边界、完整确定性事件流及损坏响应检查通过 |
| 部署包启动 | 清除 SDK 搜索路径后，窗口 smoke 与首页首帧检查通过，读取 14949 张隔离卡库记录 |
| 部署引擎进程 | READY 握手、TCP 连接、stdin 关闭后退出通过 |
| 用户配置 | 迁移测试通过；实际旧/新加密文件一致，旧文件仍在，不输出或解密凭据内容 |

本地证据在 `build/sidera-final-build-test-deploy.log`、`build/sidera-main/client-qt/*test-results.txt`、`build/sideraygo-packaged-engine-results.txt`、`build/sidera-replay-analysis-integration.log`、部署目录的 `smoke-test.log` / `home-smoke-test.log`。早期部署脚本曾因缺少 offscreen 插件失败；修复已写入脚本。最终 SideraYGO 的完整构建、测试、部署命令已从头执行成功，对应日志为 `build/sideraygo-final-build-test-deploy.log`。

测试使用独立的 `build/sidera-test-data/`，没有修改玩家真实卡组。早先以源码根目录测试时，因没有卡组导致练习测试连带失败；改用非空隔离卡组后全部通过，不是通过修改业务行为绕过断言。

录像分析器有意拒绝越过内容根目录的脚本 junction 和 ZIP 覆盖包。其集成测试应使用展开且脚本实际位于目录内部的内容包。本次额外准备 `build/sidera-analysis-data/` 通过验证，没有放宽这些限制。

GitHub Actions 转移前运行 `48450626784` 成功且已随仓库保留；最终命名提交 `b4dd0911` 的组织仓库运行 [48457767316](https://github.com/srds-labs/SideraYGO/actions/runs/48457767316) 也已成功，包含构建、6 组测试、无 SDK 路径的部署包启动和 Python 测试。CI 没有玩家资源，因此资源依赖和线上测试明确跳过；本机真实引擎验证补足了这部分。CI 还会生成本地部署目录并执行无 SDK 路径的首页启动检查；只上传测试诊断，不上传程序包、不发布正式 Release。

## 6. 兼容与后续注意事项

- 网络默认版本 `0x1362`；MyCard 接口路径、YDK/YRP、内部缓存魔数及旧资源目录语义没有改名。
- 配置主体为 `SRDS/SideraYGO`；本地数据 `%LOCALAPPDATA%/SRDS/SideraYGO/`。首次迁移优先读取中间品牌 `SRDS/YGOSidera`，不存在时再读取 `YGOPro/YGOProQuick`。只复制当前卡组和 DPAPI 密文，保留中间版本的退出登录状态；最终品牌成功后设置独立迁移标记，避免重新导入旧账号。不会迁移或删除旧缓存。
- UI 自动化不等于真实线上登录/匹配、所有录像兼容或硬件声画验收。本次没有发送账号密码或进入真实竞技匹配，也未进行人工听音、GPU 帧率验收。
- 构建仍有 Qt/MSVC 头文件不可达代码警告；本机 windeployqt 还有缺少可选翻译索引、DX 编译器和 VCINSTALLDIR 的提示。所需 CRT 已由脚本复制，软件渲染独立启动已通过；尚未验收所有 GPU/图形后端，不能据此声称零警告或所有硬件均已验证。
- 不要根据迁移前 `docs/history/` 或 `ANIMATION_AUDIT.md` 中的旧命令更新运行包；它们是历史证据。
- 保留 GPL 和上游署名。Qt 及其插件、字体、音频等遵循各自许可证，见 `THIRD_PARTY_NOTICES.md`。MyCard 图标/默认头像的独立再分发授权、完整公开二进制所需对应源码与插件许可清单仍待逐项核实。此时不发布正式 Release。
- 新品牌不代表 KONAMI 授权，也不授予卡图、文字、音频再分发权利。私有资源、录像、账号数据不可提交到 Public 仓库。
- 下步优先：在新工作区复现构建；核实公开发布素材及 Qt 包的合规清单；再单独规划产品功能。不要把迁移任务扩展为无关 UI 或引擎重构。

## 7. 独立 Codex 工作区复现（2026-12-11）

`D:/github/srds-lab/SideraYGO` 已从 `b781a702` 克隆并初始化两个固定子模块。使用本机 VS 2022、CMake 4.1.0、Python 3.12.7，复用旧工作区内 Qt 6.8.3 MSVC 2022 x64；SDK 路径仅保存在忽略的 `.codex/local.psd1`。独立测试资源位于新工作区 `build/dev-data/`，没有修改旧源码、玩家卡组或 MyCard 安装目录。

- 初次 Release 构建及新 `dev.ps1 -Action Package` 均通过。6 组 Qt 测试共 282 项通过、5 项明确跳过：MyCard 真实认证 1 项、旧客户端/房间夹具 2 项、线上头像/分数 2 项。
- Python 25 项、录像手牌可见性回归、卡库兼容和卡组分享的独立 C++ 回归通过。补充 C++ 测试采用与已有录像回归一致的静态 MinGW 运行库，避免当前 PATH 中动态运行库冲突。
- 历史录像样本通过 124 个响应、241 批消息、原版消息边界、完整确定性事件流及损坏响应检查。额外的分析桥接构建和 `tests/replay_log_integration.py` 已执行；它们不包含在日常 Actions 的默认测试中。
- `build/sideraygo-portable/` 独立启动检查通过，读取 14949 张卡；检查进程的 PATH 不含 Qt SDK。Run 对应命令已实际打开运行包窗口并正常关闭。
- 默认图形后端下人工检查了真实窗口：首页、切换测试卡组、卡图显示、独立引擎练习和五张起手牌正常。测试客户端及引擎均已退出；没有发起真实登录或匹配，没有进行音频听感、GPU 性能或全硬件验收。
- Setup 首次创建及重复执行已验证；自动生成的 40 张青眼白龙卡组通过额外 10 项练习界面测试。原用户卡组选择已恢复，注册表导出与备份逐字节一致，加密账号文件未变。
- `AGENTS.md`、README、`tools/windows/dev.ps1` 和 `.codex/environments/environment.toml` 为日常入口；PowerShell 语法、Actions TOML 解析和 Git 差异检查通过。已验证 Actions 对应脚本，未操作 Codex 桌面按钮本身。

本机日志：`build/initial-build-test.log`、`build/package-action.log`、`build/replay-integration.log`、`build/setup-practice-test-results.txt` 和运行包内 `deployment-smoke.log`。配置备份位于忽略的 `build/profile-backup/`，不可提交。

仍存在上游/Qt 编译警告以及 windeployqt 的可选翻译、DX 编译器、VCINSTALLDIR 提示；现有打包脚本已显式复制 CRT。启动与测试通过不代表已消除这些提示或完成正式发布验收。后续可优先处理发布合规清单或明确的产品任务，无需重复品牌迁移。

### 阶段收尾复核（2026-12-11）

用户已确认开发环境、Actions 与文档阶段完成。提交前重新运行 `dev.ps1 -Action Build`：Release 构建、6 组 CTest（282 项通过、5 项跳过）、Python 25 项、录像手牌可见性及两个独立 C++ 回归均通过，日志为 `build/stage-close-build.log`。跳过范围与上文一致，不代表真实服务验收通过。

当前 Release 的客户端及引擎 SHA-256 均与本阶段已通过独立启动检查的运行包一致；收尾未重复启动正式客户端，也未操作桌面。PowerShell 语法、Actions TOML 与命令映射、文档链接及 Git 差异检查通过。清理了已退出验证进程的 PID 文件和空 Run 日志；本地配置、独立资源、测试日志和恢复备份保留在忽略路径中。

根 `AGENTS.md` 仅保留常用约束，并按任务指向 [后台调试](debugging.md) 与 [引擎兼容性](engine-compatibility.md)。全局偏好和基础设施资料留在用户的 Codex 目录，不进入项目仓库。此次推送 `main` 将触发现有 Windows CI，仅上传测试诊断，不发布正式 Release；远程 CI 结果以对应提交的运行记录为准。

## 8. 原生 EXE 与独立资源更新（2026-12-12）

项目主目录的 `SideraYGO.exe` 由 Package 生成，启动 `build/sideraygo-portable/` 内的运行包。已取消 CMD 主入口及日常 Run 强制使用缺图测试资源的行为。普通启动使用运行包自己的 `resources/`，从 MyCard 相同官方源下载并检查更新；不再默认寻找本机 MyCard 资源。目录、更新协议和恢复边界见 [资源管理说明](resource-updates.md)。稳定偏好已补入 `AGENTS.md`。

用户已批准随程序携带独立解包依赖：libarchive 3.8.11 与 Zstandard 1.6.0，固定下载摘要、静态链接，许可证随包保存。Windows 自带 tar 在实际官方包的部分多语言文件名上失败；改用内置解包后，同一官方包完整通过，不需要 MyCard 的解包程序。

- 完整 `dev.ps1 -Action Package` 通过：7 组 CTest，297 项通过、5 项跳过；Python 25 项、录像手牌可见性及两个独立 C++ 回归通过。跳过项仍为公开认证、旧版可见客户端/房间、线上头像/分数，未宣称真实服务验收。
- 官方 `1.036.2-20` 的 3 个包共 1,108,443,216 字节，完整下载、包及逐文件 SHA-256、卡库校验和快照启用通过。载入 15,250 张卡，资源含 15,597 个卡图文件、13,719 个脚本和 428 个卡包文件；玩家目录未导入或改写旧玩家数据。
- 运行包在移除 Qt SDK DLL/插件搜索路径后，默认 `--update-resources`、卡图 smoke、首页首帧和下载界面离屏检查通过；再次检查约 13.5 秒，已有下载包未重写或重复下载。主目录 EXE 的 `--check` 通过。
- 新官方资源下额外运行 15 项引擎回归，全部通过，含练习、撤销、本机对局及历史录像重建；测试程序使用开发用 QtTest，实际引擎与运行包引擎 SHA-256 一致。此结果不代表所有新卡片脚本或全部历史录像兼容。
- 更新回归覆盖中文路径、资源与玩家目录隔离、增量更新、损坏包保留旧版、缓存修复、取消后重试及恶意路径/链接。`--smoke-test` 和 `--home-smoke-test` 改为临时配置，自动验收不会读取或迁移正式账号及卡组选择。

证据：`build/resource-package.log`、`build/resource-live-update.err.log`、`build/resource-package-verification.log`、`build/resource-official-engine-results.txt`、`build/resource-packaged-cards.png`、`build/resource-packaged-startup.png`。本次未启动可见窗口、控制桌面或验收硬件声画。资源、EXE、依赖源码、日志及恢复备份均在忽略路径中，不上传游戏资源或发布 Release。旧快照与完整包缓存保留，未实现单包断点续传或自动清理。

### 快速检查与固定启动器（2026-12-12）

按用户反馈，普通启动改为比较官方清单摘要；清单未变且关键文件存在时复用已校验快照，不再遍历计算所有卡图和脚本摘要。首次安装、清单变化、缺少关键文件仍完整校验；新增 `--repair-resources` 供主动修复。即使版本号不变，清单变化也能触发更新。普通启动不会主动发现单张卡图损坏，修复入口见 [资源管理说明](resource-updates.md)。

主目录 EXE 作为稳定启动器，按 `build/sideraygo-portable/current.txt` 选择 `versions/<程序版本>/SideraYGO.exe`。Package 先在新目录部署并离屏验证，再原子切换指针，旧程序和 DLL 保留，正在运行的旧窗口无需关闭或覆盖。各程序版本共用安装目录下的 `resources/`；下一次正常启动才使用新版，不在运行中的窗口热切换程序。同一资源目录仍限制一个会话。安装目录顶层的旧 EXE 保留作历史版本，日常使用主目录启动器。

- 完整 Package 通过 7 组 CTest（300 项通过、5 项既有条件跳过）、Python 25 项、录像手牌可见性及两个 C++ 回归。资源组 18 项包含快速检查、主动修复、关键文件缺失和程序版本共用资源目录。
- 发布脚本回归验证旧 EXE 锁定时切换新版、拒绝不完整包、指针写入失败保持原版本。原生启动器另验证无旧 EXE 时选择版本目录，以及拒绝越界指针；均未打开可见窗口。
- 同一份已安装的完整官方资源，在移除 SDK 搜索路径的新版程序中两次检查分别为 0.660、0.658 秒；前一实现观测约 13.5 秒。资源指针及包缓存未变化，没有重新下载；这是资源检查耗时，不是完整可见窗口启动时间，网络延迟仍会影响结果。
- 首次在线探测曾遇到 TLS 主机名不匹配错误；未绕过证书验证，后续重试两次成功。未对网络或官方源配置作更改。

证据在 `build/resource-fast-start-package.log`、`build/resource-fast-start-verification.log`、`build/resource-fast-start-1.log` 和 `build/resource-fast-start-2.log`。本次没有关闭用户窗口、控制桌面或改写玩家数据；旧版目录及指针备份保留用于回退。

### 程序版本自动保留（2026-12-12）

发布成功后新增自动清理：保留当前程序、指针记录的上一已验证程序和仍被占用的更老程序。进程、整版文件占用、维护锁、路径链接及回退信息检查任一不确定时保留；退出的旧程序在下次发布或主动维护时重试。共享资源、玩家数据、旧平铺安装和未知目录不清理，详细范围见 [资源管理说明](resource-updates.md#程序版本保留与清理)。

本次仅修改程序包维护脚本和文档，定向执行 `tests/runtime_publish_test.ps1` 的 13 项检查，均通过；包含自己的隐藏 loopback 进程运行时保留整版、退出后清理，不涉及玩家进程。实际安装目录检查通过，当时仅有一个版本，删除 0 个版本；未重建客户端或重复无关 Qt/游戏回归。证据为 `build/runtime-retention-tests.log` 与 `build/runtime-retention-local.log`。

### 已有资源时的启动等待修复（2026-12-12）

用户反馈停留在“正在检查官方资源版本”。本机已安装快照及关键文件存在；旧启动流程仍强制等待网络，只在失败后提供手动使用已有资源，缺少短等待回退。新增直接调用真实启动流程的离屏测试，先复现网络失败与长等待不能进入的问题，再修复为：已有资源时版本检查约等待 3 秒，超时或更新失败自动进入；检查期间始终可点“使用已有资源”。明确取消仍退出，首次安装仍要求下载成功，后台更新/修复命令仍严格报告失败。确认需要更新后的下载不受 3 秒检查期限限制；元数据请求另有 8 秒总期限，包含持续小流量和重定向，保留证书校验。

- 最终 `dev.ps1 -Action Package` 成功：8 组 CTest，310 项通过、6 项明确跳过；13 项版本维护检查、Python 25 项、录像手牌可见性与两个独立 C++ 回归通过。跳过项为既有 5 项外部条件检查及新增默认关闭的真实资源服务器检查。
- 定向显式启用真实元数据检查时，使用与已安装清单一致的隔离夹具，10 项启动检查通过，其中在线检查约 0.59 秒；未下载资源包。模拟测试覆盖失败回退、超时、手动跳过、明确取消、首次安装及真实更新不被短期限中断；资源测试覆盖持续流量仍受总期限约束。
- 新增测试最初与正式 QML 模块共用生成目录，独立包验收发现缺少 Main；测试现使用独立 CMake 子目录。失败包未启用，修正后无 SDK 搜索路径的完整运行包 smoke 通过，载入 14949 张隔离测试卡；主目录启动器 `--check` 返回 0，部署 EXE 与构建产物摘要一致。
- 已原子切换至新程序版本，当前版和上一版均保留，共享官方资源不变。启动界面的程序自身离屏截图已检查；未控制桌面、打开可见窗口、关闭玩家进程或宣称完成真实线上/硬件验收。

证据：`build/startup-fix-package-final.log`、`build/sidera-main/client-qt/resource-startup-test-results.txt`、`build/startup-fix-captures/resource-existing.png` 与新版本的 `deployment-smoke.log`。早期复现和失败打包日志保留在忽略的 build 目录，失败暂存包可清理，不用它回退。
