# 引擎、协议与录像兼容性

修改 `client-qt/engine/`、客户端协议/录像代码、`gframe/` 的复用部分或子模块版本前，读取相关章节。运行环境见 [README](../README.md)，后台操作边界见 [AGENTS.md](../AGENTS.md)。

## 架构边界

- `client-qt/src/` 为自研 C++ 模型、资源、账号、协议及播放控制；命名空间 `sidera`。界面位于 `client-qt/qml/`，QML 模块 `Sidera.Client`。
- `SideraYGO.exe` 管理独立的 `SideraEngine.exe`；运行包中两者应位于同一目录。
- `gframe/` 的服务器、卡组、录像和 LZMA 实现仍被引擎复用。旧 GUI 不进入默认 Sidera 构建，但不能据此删除上游实现。
- `ocgcore/`、`script/` 是固定提交的上游子模块。以当前 Git gitlink 为实际版本，不因排障或品牌调整顺手升级，不批量替换 `ygo`、`YGOPRO_HEADLESS`、协议标识或版权名称。

## 协议与用户数据

保持 MyCard 接口、YGOPRO 网络协议、YDK/YRP、资源目录语义及旧用户配置迁移兼容。当前默认网络协议值 `0x1362` 可由 `--protocol-version` 指定；修改前核对代码与目标服务，不以历史文档代替当前事实。

涉及用户配置迁移时，读取 [开发交接的兼容说明](DEVELOPMENT_HANDOFF.md#6-兼容与后续注意事项) 和 [迁移验收](MIGRATION_VALIDATION.md)：保留中间版本退出登录状态，不覆盖已有最终配置，不重新导入已退出账号，不删除旧数据。测试使用独立设置与不透明密文；不输出敏感内容。

## 无界面引擎

`client-qt/engine/main.cpp` 使用 `QCoreApplication`，不创建桌面 UI：

- `--practice-live` / `--practice`：使用独立资源与请求文件进行练习。
- `--replay`：重建指定录像并输出结果。
- `--host`：建立本机房间，成功后输出 `READY`；父进程关闭 stdin 后结束后台服务，避免遗留无人管理的房间。

具体参数与生命周期以 `engine/main.cpp`、`engine_service.cpp` 和现有引擎测试为准。优先复用测试夹具，不把真实线上匹配当作本地验证。

## 分层验证

| 改动范围 | 对应验证 |
| --- | --- |
| 客户端数据模型/用户配置 | `client-qt/tests/model_test.cpp` |
| 资源下载、校验、解包与增量更新 | `client-qt/tests/resource_test.cpp`，另做官方资源实测 |
| MyCard 账号流程 | `client-qt/tests/mycard_test.cpp` 的模拟服务；线上检查需单独明确范围 |
| 网络协议 | `client-qt/tests/network_test.cpp`；旧 GUI/房间夹具缺失须报告跳过 |
| 练习、撤销、录像保存/重建 | `client-qt/tests/engine_test.cpp`，配置匹配的卡库与脚本 |
| 卡库结构/卡组分享 | `tests/card_data_compat_test.cpp`、`tests/deck_share_test.cpp` |
| 录像手牌可见性 | `tests/replay_hand_visibility_test.py` |
| 录像分析工具与消息边界 | `tests/replay_log_test.py`、`tests/replay_log_integration.py`，再读[录像工具说明](../tools/replay_log/README.md) |

日常 Build/Test/Package 入口覆盖 8 组 CTest（含资源与离屏启动流程）、程序包维护测试、Python discovery、手牌可见性和两个独立 C++ 回归；额外 native 分析桥接与 `replay_log_integration.py` 不在默认 Actions 内。计数和跳过项以本次日志为准。

`Replay` 本地配置或 `-Replay` 可指定匹配的外部 YRP；未提供时对应测试会跳过。通过少量样本不等于支持所有历史核心、卡片脚本或录像。

## 内容包与历史经验

- 卡库、脚本和核心需匹配；玩家原始录像只读，测试输出放在独立 build 目录。私有资源、录像和含双方手牌/玩家名的分析 trace 不入 Public 仓库。
- 录像分析器拒绝越过内容根目录的脚本 junction 和 ZIP/YPK 覆盖包。使用独立、已展开且脚本实际位于目录内的内容包，不放宽边界来绕过失败。
- 练习 UI 需要非空测试卡组；不直接写玩家卡组。MinGW 独立回归采用静态运行库，避免当前 PATH 中其他工具的 DLL 冲突。
- 调整打包时保留离屏插件与显式 CRT 部署，并在不含 Qt SDK 搜索路径的进程中验证。历史 Qt/MSVC、可选 DX/翻译提示与其他硬件后端状态见交接文档，不能把警告存在等同于测试失败，也不能把软件渲染通过等同于全硬件验收。
- 保留 GPL、上游署名和第三方声明。公开二进制发行前核实素材授权与对应源码/Qt 插件清单；不自动发布正式 Release。
