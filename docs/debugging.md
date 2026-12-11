# 后台调试与验证

仅在修改界面、动画、启动流程，或排查测试/显示问题时读取本文件。常驻授权约定见 [AGENTS.md](../AGENTS.md)，环境安装与日常入口见 [README](../README.md#codex-项目与日常命令)。

## 选择后台入口

| 任务 | 首选入口 | 注意事项 |
| --- | --- | --- |
| 构建并回归 | `./tools/windows/dev.ps1 -Action Build` | 构建当前代码后运行 Qt、Python 和独立 C++ 回归 |
| 复查现有构建 | `./tools/windows/dev.ps1 -Action Test` | 不构建；不能用旧二进制验证新 C++/QML |
| 打包及独立启动验证 | `./tools/windows/dev.ps1 -Action Package` | 运行包在 `build/sideraygo-portable/`；启动检查移除 Qt SDK 搜索路径 |
| 界面与动画交互 | `client-qt/tests/qml/`、`client-qt/tests/practice-qml/` | Qt Quick 在测试进程内部模拟交互，不注入系统键鼠 |
| 练习、房间、录像重建 | `client-qt/tests/engine_test.cpp` | 驱动无界面的 `SideraEngine.exe`，参见[引擎与兼容性](engine-compatibility.md) |
| 账号与网络协议 | `client-qt/tests/mycard_test.cpp`、`network_test.cpp` | 优先本机模拟服务，明确区分线上可选检查 |
| 资源检查卡住、缓存回退 | `sidera_resource_startup` CTest | 离屏执行真实启动流程，用故障更新器重现网络失败/等待；可选联网检查见[资源管理](resource-updates.md) |

`Run` 会打开上次打包的可见客户端，并使用正常用户配置，不自动登录或加入房间。它供用户主动使用；代理执行须事先获得本次可见操作许可，不作为自动排障的默认入口。

## 离屏环境

Build、Test、Package 已在进程范围内设置：

```powershell
$env:QT_QPA_PLATFORM = 'offscreen'
$env:QT_QUICK_BACKEND = 'software'
```

直接运行界面测试或客户端自检时，也必须同时设置。仅 `--software` 只选择软件渲染，`--smoke-test` 只选择自检流程，两者都不能代替离屏平台。后台辅助进程不得弹出控制台或抢占焦点；不要改全局环境变量。

环境初建、构建入口变更或发布前执行完整 Build/Package；其他任务按风险选择相关测试。失败后先定位环境或实现问题，不通过删除/跳过断言或改变业务行为掩盖错误。

## 程序自身截图

客户端在 `client-qt/src/main.cpp` 提供：

- `--smoke-test`：检查卡库载入和本地选择交互，然后退出。
- `--home-smoke-test`：检查首帧为空桌首页，然后退出。
- `--resource-startup-smoke`：离屏检查资源下载界面，不联网；资源更新测试见 [resource-updates.md](resource-updates.md)。
- `--capture <文件路径>`：配合上述自检保存程序自身画面；输出目录应预先创建。

Qt Quick 测试读取 `YGO_TEST_CAPTURE_DIR`，使用 `grabImage(...).save(...)` 保存实现了截图钩子的测试画面，不是每个用例都会截图。设置为本次任务在 `build/` 下独立创建的输出目录，随后运行相关测试；不要截取用户桌面代替它。

这些截图可以直接读取检查，不需要桌面控制权限。无界面测试、软件渲染截图不能证明实际 GPU 性能、音频听感或所有窗口系统行为；确需额外验收时先报告缺口并取得对应许可，不擅自切换到 Computer Use。

## 数据与配置隔离

- 默认测试资源在 `build/dev-data/`，只包含卡库、匹配脚本、规则文字和独立测试卡组，不把玩家安装目录当作可写夹具。
- Setup 首次复制白名单资源并生成非空卡组，不覆盖已有目录；卡组为空曾导致练习 UI 失败，不能通过修改业务断言规避。
- `--smoke-test` 和 `--home-smoke-test` 使用临时配置，不读取或迁移正式账号与卡组选择；`--update-resources`、`--repair-resources` 和下载界面自检在正式配置初始化前退出。其他正式客户端启动，即使离屏并指定独立 `--data-root`，仍可能读取正式账号缓存、迁移标记和已选卡组；先核查影响，必要时备份与恢复，不得解密、输出或提交凭据。
- worktree 可复用只读 Qt SDK，但必须有独立本地配置、build、测试数据和 CMake 缓存。
- 报告实际执行的测试及跳过原因，不把模拟服务通过描述为真实登录/匹配成功。历史结果只用于对照，见 [迁移验收](MIGRATION_VALIDATION.md)。

## 结果与阶段收尾

测试日志通常在 `build/sidera-main/Testing/Temporary/`、`build/sidera-main/client-qt/*test-results.txt`；部署启动日志为 `build/sideraygo-portable/deployment-smoke.log`。保留当前排障或回滚所需证据。

用户确认阶段完成后，按全局收尾规则完成必要验证、更新相关文档、清理已确认无用的本任务临时产物，再进行范围明确的普通提交和推送。测试失败或必需验收仍缺失时，说明阻塞，不声称阶段已通过。不得为清理而批量删除 build、未跟踪文件、用户数据或恢复备份。
