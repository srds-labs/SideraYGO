# 独立资源下载与更新

修改启动、下载、解包或资源存储逻辑时读取本文件；通用后台调试约定见 [debugging.md](debugging.md)。

## 用户入口与目录

Package 在项目主目录生成原生 `SideraYGO.exe` 启动器。它读取 `build/sideraygo-portable/current.txt`，打开 `versions/<程序版本>/SideraYGO.exe`，不经过 CMD，不附加测试资源路径。运行包内的 EXE 与 DLL、插件、引擎一起保存于该版本目录。启动器启动客户端后退出，不驻留。

未指定 `--data-root` 时，各程序版本共用安装目录下的 `resources/`，不会每次更换程序版本都重新下载。首次启动下载，之后仅比较远端清单摘要与已启用资源快照；摘要相同且四个关键文件存在时直接复用，不遍历或计算卡图、脚本等资源摘要。默认不搜索、复制或修改本机 MyCard 的资源、卡组或账号文件。资源更新在进入主界面前完成，不在对局中替换卡库或脚本。

普通启动已有可用快照时，版本检查约等待 3 秒；超时或更新失败会使用已有资源继续启动，检查期间也始终提供“使用已有资源”。已确认需要更新后不受这段短检查期限限制，仍可手动使用旧资源。明确点击“取消”则退出，不自动进入旧版。首次安装没有资源时仍须下载成功；`--update-resources` / `--repair-resources` 是严格的后台维护命令，失败返回错误，不以缓存掩盖失败。单次元数据请求（含其重定向）另有 8 秒总期限，包下载保留独立的无数据超时与取消处理，不绕过 HTTPS 证书校验。

程序打包先在新的暂存目录部署、验证，再安装到独立的 `versions/<程序版本>/`，原子切换 `current.txt`。旧版程序及其 DLL 不覆盖，当前窗口继续运行旧版；正常退出后从主目录启动器打开新版。每次发布成功后清理多余程序版本，保留当前版和上一已通过打包启动验证的版本；仍运行或被占用的更老版本额外保留。同一资源目录仍只允许一个客户端会话。没有指针的旧运行包仍可由启动器兼容打开；迁移后安装目录顶层旧 EXE 属于旧版，请使用项目主目录启动器。

### 程序版本保留与清理

`tools/windows/publish-runtime.ps1` 在更新完成后自动调用 `cleanup-runtime.ps1`，不在每次启动时扫描程序文件。回退版本取自 `.previous-<当前程序版本>`，不按文件夹时间猜测；切换失败、从未启用的包不会取代上一有效版本。当前版或回退版信息缺失、损坏时取消清理。

清理先查询客户端、引擎及版本内其他 EXE 的进程路径，再尝试同时占用整版全部文件；任何占用都在删除前使整版保留。进程查询失败、同名进程路径不可读时同样保留。发布与清理共用维护锁，避免并发切换时误删。旧进程退出后，在下一次发布或主动维护时重试，不强制结束进程。

只处理安装目录 `versions/` 下可识别、通过启动验证的 GUID 程序目录。链接、含 `resources/user/deck/replay` 顶层目录的版本、未知目录均保留。文件逐项删除后只删除空目录，不使用递归删除；失败残留有清理标记供后续重试。共享 `resources/`、资源快照、下载缓存、旧平铺安装遗留文件及未完成的 `.package-*` 暂存目录不在此次自动清理范围。

必要时可单独执行（不打开客户端窗口）：

```powershell
./tools/windows/cleanup-runtime.ps1 -InstallPath ./build/sideraygo-portable
```

| 相对运行包的路径 | 内容 |
| --- | --- |
| `current.txt`、`versions/<程序版本>/` | 当前程序版本与完整运行文件；不包含共享资源 |
| `resources/active.json` | 当前启用的资源快照指针，原子写入 |
| `resources/versions/<清单摘要>/` | 完整、校验后的资源版本 |
| `resources/downloads/` | 已下载的官方资源包，可复用以减少失败重试流量 |
| `resources/user/deck/` | 本地 YDK 卡组库，保存、导入和启动恢复共用 |
| `resources/user/replay/` | 本地 YRP 录像库，保存和播放列表共用 |

账号仍由原有 Sidera 配置与 DPAPI 机制管理，不从资源包导入账号。独立资源模式只在本地卡组库恢复选择。旧设置指向外部路径时只尝试匹配本地同名卡组，不访问或扫描 MyCard。用户显式导入、通过房间提交或另存的外部卡组，以及成功载入或主动保存的外部录像，会复制到本地库。重名时先核对内容，内容不同则另存为带编号的文件。卡组和录像保留修改时间，分别用于选择禁限表和排序。录像只在打开列表时枚举，播放时才解析。

菜单中的「本地数据目录」打开 `resources/user/`，可单独备份。删除整个运行包或构建目录前须先备份玩家文件。资源快照与下载缓存不含玩家数据，不提交到 Git。旧快照和下载缓存保留用于恢复；不会自动批量清理，长期使用时应留意磁盘占用。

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

清单变化、首次安装或缺少关键文件时才进行完整本地校验；即使官方版本号没变，清单变化也会触发更新。普通启动不主动发现单张卡图的损坏或缺失，需要时执行 `--repair-resources` 完整核对并修复。所有新下载文件仍保留 SHA-256 校验，快速启动不会绕过安装校验。

## 开发验证

```powershell
# 获取当前程序路径；直接运行此 EXE 也会共用安装目录的 resources。
$install = Join-Path (Get-Location) 'build/sideraygo-portable'
$version = (Get-Content (Join-Path $install 'current.txt')).Trim()
$program = Join-Path $install "versions/$version/SideraYGO.exe"

# 无窗口检查更新；清单未变时快速返回，不初始化正式账号和配置。
& $program --update-resources --resource-home D:/SideraTest/resources

# 仅资源有问题时主动执行完整校验与修复。
& $program --repair-resources --resource-home D:/SideraTest/resources

# 仅离屏检查下载界面，不联网；输出目录须已存在。
& $program --resource-startup-smoke --capture D:/SideraTest/startup.png
```

普通 `--offline` 启动跳过网络检查并使用已有快照，仍是可见客户端；代理执行前须有桌面许可。`--data-root` 显式外部资源模式跳过自动管理，供开发夹具使用。Build/Test/Package 仍使用隔离测试资源，不能以它们的少量卡图代替用户日常资源。

`client-qt/tests/resource_test.cpp` 覆盖清单、包摘要、中文路径、快速检查、主动修复、增量更新、缓存修复、失败保持旧版、玩家目录隔离和恶意路径/链接。`tests/runtime_publish_test.ps1` 验证发布/回退指针、仅保留两版、文件占用及真实后台进程保留、退出后重试、目录链接与玩家数据保护、维护锁及异常指针时停止清理。修改程序包维护脚本时可单独运行此测试，无需重复无关游戏回归。首次同源下载、第二次更新检查及新资源的引擎/卡图验证需要单独记录实际结果。依赖源码版本和下载摘要位于 `tools/windows/prepare-dependencies.ps1`；许可证见 [第三方声明](../THIRD_PARTY_NOTICES.md)。

`client-qt/tests/resource_startup_test.cpp` 直接运行离屏启动流程，覆盖有缓存时网络失败/长等待、主动跳过、明确取消、首次安装失败、后台命令失败和真实更新不被短检查期限中止。可选真实元数据检查须显式设置 `SIDERA_TEST_LIVE_RESOURCE_STARTUP=1` 与 `SIDERA_TEST_RESOURCE_MANIFEST`（指向已安装快照的 `manifest.sha256`），在独立临时目录运行且不下载资源包；不能用随机清单标识测试“无更新”，否则会实际触发资源更新扫描。
