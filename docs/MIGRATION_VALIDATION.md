# Sidera YGO 迁移最终验收

日期：2026-12-11（Asia/Tokyo）。验证代码提交：`b4dd0911668fafea8a4a5403a776d187e90c0edb`。本记录与交接文档补充提交仅修改文档，不改变已验证程序。

## 仓库与历史

- 正式地址：[srds-labs/SideraYGO](https://github.com/srds-labs/SideraYGO)，Public、`fork=false`、默认分支 `main`。
- 先独立创建，再以 GitHub Transfer ownership 转移到 SRDS Labs，最后在同一仓库内改名；repository ID 始终为 `1490654233`。原提交、作者和 Actions 记录仍在。
- `origin` 指向组织仓库；`legacy` 指向 `xyk-one/ygopro`；`upstream` 仍是 Fluorohydride/ygopro。`main` 跟踪 `origin/main`。
- 原开发分支仍为 `4ebb7989`，已核对远端。该提交是最终 `main` 的祖先。
- 未重写历史、未 Squash、未强制推送、未删除原仓库，未创建正式 Release。
- 子模块从新仓库全新克隆并递归初始化成功；固定依赖可重新获取，与原本构建所用关键源码逐字节一致。音频源码获取地址改为同一提交仍可取得的上游，不升级实现。

## 最终命名与用户数据

CMake 项目和客户端为 `SideraYGO`，产品名称为 Sidera YGO，Windows 公司信息为 SRDS；独立引擎 `SideraEngine`、自研 C++ 命名空间 `sidera`、QML `Sidera.Client`。

已检查旧产品标识：活动代码中的 `YGOSidera` 仅留作中间版本配置迁移；文档中的旧名用于描述迁移历史、真实备份路径及兼容来源。上游、协议和第三方版权名称按原语义保留。

配置最终写入 `SRDS/SideraYGO`，数据目录 `%LOCALAPPDATA%/SRDS/SideraYGO/`。专项回归验证：

- 从 YGOProQuick 直接迁移到最终名称。
- 从中间版本 YGOSidera 迁移并优先使用更新的卡组、账号密文。
- 不覆盖已有最终配置和账号数据。
- 最终版本退出登录后不重新导入中间账号。
- 中间版本已退出登录时，不回落恢复最老账号。

实机只比较不透明密文与设置值：中间/最终登录文件一致、当前卡组设置一致，旧文件仍在。未输出密码、Token 或解密内容。

## 构建、测试及部署

```powershell
./client-qt/build.ps1 -QtPath ./build/qt-sdk/6.8.3/msvc2022_64 -DataRoot D:/github/ygopro/build/sidera-test-data -Deploy
```

Windows x64 Release 完整执行成功。6 个 CTest 套件全部通过（173.50 秒）：

| 套件 | 通过 | 跳过 |
| --- | ---: | ---: |
| 模型及两代配置迁移 | 23 | 0 |
| MyCard 模拟服务 | 10 | 1 |
| 网络协议 | 70 | 2 |
| 主界面 QML | 154 | 2 |
| 练习首页 QML | 10 | 0 |
| 真实本地引擎 | 14 | 1 |

跳过项目为未开启的线上认证、头像、分数、旧版可见 GUI/房间夹具，以及未在主套件指定的外部录像。外部录像随后通过部署包的完整引擎套件补验：**15 通过、0 失败、0 跳过**，包括本机对局、练习、撤销、标准录像保存与旧版录像重建。

部署目录：`build/sideraygo-portable/`。清除 SDK DLL/QML/插件搜索路径，使用包内程序及库完成：

- `SideraYGO.exe --smoke-test`：通过，读取 14949 张隔离卡库记录。
- `--home-smoke-test`：通过，首帧为空桌首页。
- 同一部署包的 `SideraEngine.exe` 实际通信、完整引擎集成和旧版 YRP 重建：通过。
- Windows 元数据：Sidera YGO / SRDS，OriginalFilename 分别为 SideraYGO.exe 与 SideraEngine.exe。

未受最终改名影响的验证沿用本次迁移中已经执行的结果，不重复运行：Python 25 项单元测试、原有 C++ 卡库兼容及卡组分享测试、回放手牌可见性测试均通过；真实录像分析的 124 个响应、241 批消息、原版解析边界、确定性事件流与损坏响应检查通过。

[GitHub Actions 48457767316](https://github.com/srds-labs/SideraYGO/actions/runs/48457767316) 已完成并成功，检出的正是最终命名提交 `b4dd0911`。包含全新依赖准备、Qt 安装、编译、测试、部署包独立启动及 Python 测试。云端缺少玩家资源时，资源相关测试明确跳过，本机隔离资源测试补足这部分。

## 证据与恢复

本地证据（不随 Public 仓库分发玩家资源）：

- `build/sideraygo-final-build-test-deploy.log`
- `build/sidera-main/client-qt/*test-results.txt`
- `build/sideraygo-profile-migration.txt`
- `build/sideraygo-packaged-engine-results.txt`
- `build/sideraygo-portable/deployment-smoke.log` 和 `home-smoke-test.log`
- `build/sidera-replay-analysis-integration.log`

迁移前备份为 `D:/github/_backups/YGOSidera-migration-20261210-103007/`，主仓库和两个子模块 bundle 已验证。最终改名前还保留 `build/sidera-before-final-name.bundle`。旧数据、旧运行包、本地未跟踪下载及截图继续保留，不进行清理。

## 尚未验收的范围

- 本次未输入账号密码、进入真实 MyCard 竞技匹配或人工验收声效/GPU 表现。自动化通过不代表所有服务器、卡片脚本及历史录像均支持。
- 本机构建/部署存在 Qt/MSVC 及可选 DX/翻译索引提示；软件渲染独立运行已通过，其他后端仍需实际硬件验收。
- 正式公开二进制发行前，仍需逐项核实既有 MyCard 图标/头像授权，以及实际 Qt 插件与对应源码的许可清单。保留 GPL、上游署名及第三方声明；没有发布正式 Release。
