# Sidera YGO
## 约定与偏好
- SideraYGO（`srds-labs/SideraYGO`）是用户的个人项目。完成本次改动所需的验证后，直接提交任务范围内的改动并推送当前分支（包括 `main`），无需再次确认。
- 主界面两侧保持紧凑。左栏依次为卡片详情、对方墓地、对方除外，右侧依次为对方额外（表侧）、我方除外、我方墓地。我方额外从场上卡堆点开查看，不占常驻侧栏。
- 场地上居中弹出的提示和窗口，包括回合提示、连锁确认与选卡窗口，水平和垂直方向都对齐透视投影后的中央格中心。
- 卡片动效区分可操作与正在发动。可操作提示用黄色外扩波纹，蓝色绕边流光只表示效果正在发动。我方额外卡组弹窗的卡图尺寸和间距与正常展开的我方手牌一致，不为波纹加大间距。
- 取对象关系有效时，悬停发动卡或对象卡都要同时高亮两端，包括从墓地侧栏反查场上卡片。关联标记应与发动流光清晰区分，能同时看见。
- 通用开发、授权、Git 和用户确认阶段完成后的收尾遵循全局 AGENTS.md，不新增逐任务确认；本项目另遵循以下后台调试和桌面许可偏好。主动根据用户明确表达、纠正或反复一致的稳定偏好维护本文件；不固化临时要求，不自行增加审批或扩大授权，并说明改动与恢复方式。用户本轮只读要求优先，不修改文件。
- 默认后台代码、日志和测试调试。未经针对该操作的明确许可，不控制桌面、切换/激活窗口、注入系统键鼠、截桌面或启动可见窗口；不得用其他脚本绕过。确需操作先说明后台方法不足、对象、影响和结束方式，已有同范围明确许可不重复申请。
- 用户日常入口使用主目录原生 EXE，不提供 CMD 作为主入口；日常启动不得强制使用缺图的测试资源。资源应由 Sidera 自行从 MyCard 同源下载、保存和更新，不默认依赖本机 MyCard 安装目录。
- 无更新时快速启动，不常规遍历校验全部资源；完整校验用于更新或主动修复。外部 EXE 作为稳定启动器，程序按版本分目录切换，更新不打断旧窗口、不覆盖正在使用的程序文件。
- 程序版本更新后自动保留当前版与上一可回退版；仍运行或无法确认安全的版本暂留，后续维护重试。清理仅针对已验证程序包，不触碰资源、玩家数据或不明目录。
- 日常使用的卡组和已保存录像在独立的本地玩家目录持久保留，重启或升级后不需要重新导入。导入保留源文件，不默认持续同步外部客户端目录。
## 项目边界
- Windows 优先的 Qt Quick 客户端。根 CMakeLists.txt 为构建入口；client-qt/src 为模型/协议，client-qt/qml 为界面，client-qt/engine 为无界面 SideraEngine；gframe 仍复用上游，ocgcore 与 script 是固定子模块。
- 不顺手升级核心、删除上游或全局改名。保持 MyCard/YGOPRO、YDK/YRP、资源格式和旧用户配置迁移兼容；保留 GPL 和第三方署名。不自动发布 Release 或上传游戏资源/录像；历史修改遵循全局授权。
- 使用独立 build/dev-data；禁止测试改写玩家安装、卡组、账号、原始录像。卡库与脚本匹配，练习需非空卡组；配置/资源/凭据不入 Git。worktree 不共享可写 build、测试数据或 CMake 缓存，可共享只读 SDK。
## 开发与验证
- 统一入口 pwsh -NoProfile -File ./tools/windows/dev.ps1 -Action <Setup|Build|Test|Package|Run>；Actions 同用此入口，本机路径在忽略的 .codex/local.psd1。
- Build 构建并测试；Test 只测试现有二进制，改代码后先 Build；Package 构建测试并生成独立包。Run 打开上次打包的可见程序，代理执行须获上述许可。
- Build/Test/Package 已启用 QT_QPA_PLATFORM=offscreen 和 QT_QUICK_BACKEND=software。直接运行界面验证也必须设置；仅 --software/--smoke-test 不保证隐藏。后台助手不得弹窗抢焦点。
- 界面变更检查程序自身的离屏截图与测试。环境初建、构建入口变更或发布前运行完整 Build/Package；其他修改按风险验证。外部录像缺失和用例跳过如实报告；离屏/模拟通过不等于真实线上、硬件声画验收。
- 启动正式客户端前检查进程和配置影响（离屏和独立资源目录不等于隔离用户配置），必要时备份并恢复用户选择。推送前核查 .github/workflows/ 的当前触发行为，遵循全局授权。
## 按需阅读
- 初次认识架构：[README](README.md#架构与目录) 的架构章节。准备环境、依赖、Actions 或 worktree：[README](README.md#windows-构建与运行) 的构建与日常命令章节。
- 界面/启动/动画调试前：[docs/debugging.md](docs/debugging.md)，含 Qt Quick 测试、YGO_TEST_CAPTURE_DIR、smoke/home-smoke、程序截图及隔离设置。
- 资源下载/更新/启动入口改动前：[docs/resource-updates.md](docs/resource-updates.md)，遵守快照切换、官方源校验和玩家目录隔离约束。
- 引擎/协议/录像改动前：[docs/engine-compatibility.md](docs/engine-compatibility.md)；录像分析工具再读 [tools/replay_log/README.md](tools/replay_log/README.md)。
- 品牌/配置迁移、恢复旧工作区、核对历史验证或公开发行：[开发交接](docs/DEVELOPMENT_HANDOFF.md)、[迁移验收](docs/MIGRATION_VALIDATION.md) 对应章节；历史路径和验证记录不当作当前事实。
