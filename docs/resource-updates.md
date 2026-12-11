# 独立资源下载与更新

修改启动、下载、解包或资源存储逻辑时读取本文件；通用后台调试约定见 [debugging.md](debugging.md)。

## 用户入口与目录

Package 在项目主目录生成原生 `SideraYGO.exe`。它打开 `build/sideraygo-portable/SideraYGO.exe`，不经过 CMD，不附加测试资源路径。两种 EXE 入口使用同一运行包和资源，运行包内的 EXE 与 DLL、插件、引擎应一起保留。

未指定 `--data-root` 时，客户端使用运行包下的 `resources/`，首次启动下载，之后每次启动检查。默认不搜索、复制或修改本机 MyCard 的资源、卡组或账号文件。更新在进入主界面前完成，不在对局中替换卡库或脚本。

| 相对运行包的路径 | 内容 |
| --- | --- |
| `resources/active.json` | 当前启用的资源快照指针，原子写入 |
| `resources/versions/<清单摘要>/` | 完整、校验后的资源版本 |
| `resources/downloads/` | 已下载的官方资源包，可复用以减少失败重试流量 |
| `resources/user/deck/` | 本软件卡组目录，保存对话框默认指向这里 |
| `resources/user/replay/` | 本软件录像目录，保存对话框默认指向这里 |

账号仍由原有 Sidera 配置与 DPAPI 机制管理，不从资源包导入账号。既有外部卡组可由用户显式打开或另存；独立资源模式不会自动打开以前记录的 MyCard 卡组路径。资源快照与下载缓存不含玩家数据，不提交到 Git。旧快照和下载缓存保留用于恢复；不会自动批量清理，长期使用时应留意磁盘占用。

## 与 MyCard 相同的官方源

- 应用目录：<https://cdntx.moecube.com/apps.json>，选择 `id=ygopro` 的 Windows 版本。
- 清单：`https://sapi.moecube.com:444/release/update/checksums/ygopro/<版本>?platform=win32&locale=zh-CN&arch=x64`。
- 首次下载：同一接口下的 `metalinks/ygopro/<版本>`；增量下载：向 `update/ygopro/<版本>` 提交变化文件数组。
- 实际下载地址与包大小、SHA-256 来自官方 Metalink。本次核验返回 `cdncf.moecube.com`，不将具体包 URL 写死。只接受 HTTPS 的 `moecube.com` 及其子域，重定向也检查。

2026-12-12 核对本机 MyCard 3.0.87 的更新实现及实际服务，Windows 中文资源版本为 `1.036.2-20`，初次完整包约 1.1 GB。版本与 CDN 地址是当时的观测值，后续以官方返回为准。当前只接受 `1.036.2-*` 核心系列；官方跨系列更新时保留旧资源并提示更新 Sidera。系列匹配不保证所有未来卡片脚本都兼容，需要继续进行引擎回归。

## 安装与恢复边界

只安装卡库、文字、禁限表，以及脚本、卡图、场地图、音效、纹理、字体、卡包和残局资源白名单。上游 EXE、DLL、账号、`system.conf`、`deck/`、`replay/` 不安装到 Sidera 的资源快照或玩家目录。

资源包先校验 SHA-256，再由静态链接的 libarchive/Zstandard 读取。路径必须相对且无穿越、Windows 设备名或大小写冲突；拒绝符号链接、硬链接和特殊文件，限制单文件、总展开大小与条目数。文件通过 Qt 写入新暂存目录，逐文件核对官方摘要并验证 SQLite 卡库，再安装快照并原子切换指针。失败或取消不切换指针；界面提供重试及使用已有资源的选项。未完成的暂存目录不作为可用版本。

下载按包缓存；已完成且校验正确的包可复用，尚未完成的单包失败后重新下载。现阶段不承诺单包断点续传。资源与玩家目录分离；同一资源目录的普通客户端和后台更新命令通过会话锁避免并发更新。

## 开发验证

```powershell
# 无窗口更新独立资源；不会初始化正式账号和用户配置。
./build/sideraygo-portable/SideraYGO.exe --update-resources --resource-home D:/SideraTest/resources

# 仅离屏检查下载界面，不联网；输出目录须已存在。
./build/sideraygo-portable/SideraYGO.exe --resource-startup-smoke --capture D:/SideraTest/startup.png
```

普通 `--offline` 启动跳过网络检查并使用已有快照，仍是可见客户端；代理执行前须有桌面许可。`--data-root` 显式外部资源模式跳过自动管理，供开发夹具使用。Build/Test/Package 仍使用隔离测试资源，不能以它们的少量卡图代替用户日常资源。

`client-qt/tests/resource_test.cpp` 覆盖清单、包摘要、中文路径、增量更新、缓存修复、失败保持旧版、玩家目录隔离和恶意路径/链接。首次同源下载、第二次更新检查及新资源的引擎/卡图验证需要单独记录实际结果。依赖源码版本和下载摘要位于 `tools/windows/prepare-dependencies.ps1`；许可证见 [第三方声明](../THIRD_PARTY_NOTICES.md)。
