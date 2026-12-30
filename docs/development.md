# Sidera YGO 开发指南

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
| `tools/` | 依赖准备、录像分析、[卡片效果正文分段与脚本核对](effect-text.md)及开发工具 |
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

游戏资源不包含在程序包中。普通启动会从 MyCard 相同的官方源下载中文资源，保存在本软件运行目录的 `resources/`，之后先进入首页，再后台检查更新，新资源下次启动生效；不再依赖本机 MyCard 的安装目录。首装优先从 MyCard 安装记录和默认目录复用校验一致的资源，完整下载约 1.1 GB，进度在启动界面显示；更新失败可重试，已有资源时也可离线使用。卡组与录像另存于 `resources/user/`，不会被资源更新覆盖。详见[资源管理说明](resource-updates.md)。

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

## Codex 项目与日常命令

本机已有运行包时，双击项目主目录的 `SideraYGO.exe` 即可打开测试版。这是原生启动器，不经过 CMD 或 PowerShell，也不强制指定 `build/dev-data/`。它根据 `build/sideraygo-portable/current.txt` 打开 `versions/` 中的当前程序；资源和卡组共用安装目录下的 `resources/`。Package 在独立版本目录生成并验证新版后切换指针，不覆盖旧窗口使用的 EXE/DLL；下次启动使用新版。不要单独移动版本目录内的 EXE，也不要再从安装目录顶层遗留的旧 EXE 启动。入口由 Package 生成并被 Git 忽略；它不自动构建，更新源码后先执行 Package。

仓库的 [AGENTS.md](../AGENTS.md) 记录开发约定，[Actions 配置](../.codex/environments/environment.toml) 提供准备环境、构建并测试、运行测试、生成运行包和 Run。这些按钮统一调用 `tools/windows/dev.ps1`，需要 PowerShell 7（`pwsh`）；完整补充回归还需要 PATH 中的 `g++`。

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
./tools/windows/dev.ps1 -Action Preview
./tools/windows/dev.ps1 -Action Run
```

日常小改用 `-Focus` 选择实际受影响的测试。下面的例子检查对局询问和练习取消并直接生成本地运行包。只需验证代码时改用 Build，复用已有构建时用 Test。

```powershell
./tools/windows/dev.ps1 -Action Package -Focus 'ui/QuickClientInteraction::test_newQuestionRightClickGuard,practice_ui/PracticeHome::test_zSummonPreviewCanCancel'
```

逗号分隔多个选择。每项可写整组（如 `network`）或 `组名/用例名`。QML 用例带测试类名，C++ 用例写函数名。组名取自 CTest，去掉 `sidera_client_` 或 `sidera_` 前缀。定向打包仍验证运行包切换与独立启动。改到 Python、独立 C++ 或发布脚本时，另跑对应脚本测试。

日常推送在最后一条提交正文单列 `Sidera-Tests: ui/QuickClientInteraction::test_newQuestionRightClickGuard`，列出整批改动对应的用例或测试组。仅 main 推送读取这一行，定向构建不归档发布用引擎。未指定时保留完整检查。拉取请求、手动完整构建和正式发布不读取此行。普通发布执行完整回归。紧急发布的定向清单需另行指定，见[正式发布](resource-updates.md#正式发布)。

只改发行日志和发布记录时跳过普通推送构建。其余 Windows CI 在 VS 2022 的 x64 环境中用 Ninja Multi-Config 调用 MSVC，通过 [sccache](https://github.com/mozilla/sccache) 复用编译结果。日常与发行的缓存分开，只缓存对象，不缓存运行包。工具下载或校验失败时直接编译。首次定向构建从 CTest 标签读取目标，只构建选中的测试程序和打包需要的程序。完整回归保留所有测试组，优先启动耗时最长的界面组，同时运行另一组。组内顺序不变。本机日常构建仍使用 Visual Studio 生成器。

Build 包含 Release 构建、CTest、Python 单元测试、录像手牌可见性及两个独立 C++ 回归；Test 只测试当前已有构建。Package 另外生成并验证独立运行包，同时生成主目录 EXE 入口。Preview 用隐藏窗口输出[原生分辨率预览](debugging.md#windows-客户端外观预览)，不切换运行包。Run 打开上次打包的可见程序，默认与双击运行包 EXE 的参数一致，不自动构建；供用户主动使用，代理调用前需获明确许可。修改源码后需重新 Package。`-DataRoot` 可显式指定另一份独立测试资源，`-Replay` 可指定录像；未提供录像会明确跳过该外部样本用例。

每个 worktree 有独立的 build 目录；本地配置不随 Git 复制，需要在新工作树中配置后再次 Setup。可复用只读 Qt SDK，不要复制旧 CMake 缓存，也不要共享可写测试卡组。自动测试默认离屏、软件渲染；实际窗口、硬件声画和真实服务验收属于独立范围，代理不得因此自行操作桌面。

Package 成功后自动清理多余的程序版本，通常只保留当前版和上一可回退版；正在运行、被占用或无法确认安全的旧版额外保留，后续更新时重试。资源、卡组和录像不参与程序版本清理，详见[保留规则](resource-updates.md#程序版本保留与清理)。
