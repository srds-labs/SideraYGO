# Sidera YGO

**Sidera YGO** 是 [SRDS Labs（神人科技）](https://github.com/srds-labs) 开发的开源游戏王客户端，目前主要面向 Windows，仍在持续开发中。

[下载 Windows 版](https://ygo.xyk.one/tools/sidera/) · [GitHub 发布记录与对应源码](https://github.com/srds-labs/SideraYGO/releases) · [核验安装包](docs/resource-updates.md#核验安装包)

## 主要功能

- **[MCP 接口](tools/agent/README.md)**：通过本机助手读取卡组、操作单人练习或参与自定义联机对局。普通窗口默认关闭连接。
- **数据导入**：从 YGOPro、YGOPro2、MDPro3 中选择卡组和录像，保留原文件并跳过重复内容。
- **组卡**：按卡名、卡号或卡文搜索，另存为新卡组来调整构筑，管理本地卡组，通过 YDK 文件或 OURYGO 链接导入、分享卡组。
- **卡片显示**：选择不同的中文译名，或用日文、英文阅读卡名和效果。日文卡名带假名注音，卡图语言可单独选择。
- **练习**：随机或自定义起手，对手空手开局。可以随时给对手添加手坑、手动连锁，撤销操作或恢复起手。
- **联机**：登录或切换 MyCard 账号参加竞技匹配，在账号页按月查看 PT 走势和胜率，浏览近期战绩。也可以创建房间、加入对局或观战。
- **复盘**：可自动保存每局联机对战的 YRP 录像。录像库支持按练习、普通对局和 MyCard 竞技筛选，也能按玩家、系列或卡名查找对局，预览双方起手。双打录像可以查看四人的牌表和起手，回放时跟随换人更新昵称和手牌。带空手开局和中途加牌的练习使用实验格式 .syrp，仅限 Sidera YGO 播放。回放时可切换视角、调整倍速、按回合跳转，从中途接管双方尝试不同走法，也能按当前倍速将整局或选定片段导出为横屏 MP4 视频。联机录像的聊天会随回放进度显示，导出视频时可选择是否带聊天。
- **外观**：切换界面配色，星尘磨砂卡背用蓝紫两色区分双方，也可统一换成原版卡背或本地图片。

源码构建与开发环境配置见[开发指南](docs/development.md)。

## 开源许可证与致谢

本项目沿用 [GNU GPL v2 许可证](LICENSE)。第三方组件及其许可证见[第三方声明](THIRD_PARTY_NOTICES.md)。

感谢 [Fluorohydride/ygopro](https://github.com/Fluorohydride/ygopro)、[ygopro-core](https://github.com/Fluorohydride/ygopro-core)、[ygopro-scripts](https://github.com/Fluorohydride/ygopro-scripts)、MyCard 社区，以及 Qt、Lua、libevent、SQLite、miniaudio、LZMA 和字体项目的作者与贡献者。

Sidera YGO 是非官方社区项目，与 KONAMI 无隶属、赞助或授权关系。Yu-Gi-Oh! 及相关商标、卡片图片和其他内容的权利属于各自权利人；源码许可证不授予这些素材的使用或再分发权利。
