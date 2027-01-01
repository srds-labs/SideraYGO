# 后台调试与验证

仅在修改界面、动画、启动流程，或排查测试/显示问题时读取本文件。常驻授权约定见 [AGENTS.md](../AGENTS.md)，环境安装与日常入口见 [开发指南](development.md#windows-构建与运行)。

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

局间回归见 `sidera_match_session_ui`（`client-qt/tests/match-qml/tst_arena_session.qml`）。换备通过至下一局开局前，上一局胜负仍保留，关闭窗口时按整场比赛状态确认。观战席收到等待换备消息后仍能退出，下一局可直接从开局场面恢复。练习启动失败后进入房间，打开卡组编辑器应保留连接。启动错误窗口与目录占用的离屏用例见 `client-qt/tests/resource_startup_test.cpp`。

Build、Test、Package 已在进程范围内设置：

```powershell
$env:QT_QPA_PLATFORM = 'offscreen'
$env:QT_QUICK_BACKEND = 'software'
```

直接运行界面测试或客户端自检时，也必须同时设置。仅 `--software` 只选择软件渲染，`--smoke-test` 只选择自检流程，两者都不能代替离屏平台。后台辅助进程不得弹出控制台或抢占焦点；不要改全局环境变量。

日常小改使用 Build、Test 或 Package 的 `-Focus` 选择相关用例，发布给玩家前执行完整回归。失败后先定位环境或实现问题，不通过删除/跳过断言或改变业务行为掩盖错误。

## Windows 客户端外观预览

给用户看界面时，用独立工具加载本地 `Main.qml`，以正式客户端的 Qt Quick 默认后端在隐藏窗口绘制。工具使用临时配置与独立测试数据，禁止显示窗口，不读桌面像素，不启动或替换正式运行包。

```powershell
pwsh -NoProfile -File ./tools/windows/dev.ps1 -Action Preview -CardCode 14558127
pwsh -NoProfile -File ./tools/windows/dev.ps1 -Action Preview -Scene Home
pwsh -NoProfile -File ./tools/windows/dev.ps1 -Action Preview -Scene Startup
pwsh -NoProfile -File ./tools/windows/dev.ps1 -Action Preview -Scene Phase
pwsh -NoProfile -File ./tools/windows/dev.ps1 -Action Preview -Scene Dice
```

输出在 `build/preview/`，同场景同卡号再次出图会覆盖上次预览。对局使用本地示例牌桌，输出 `duel-卡号.png` 和同帧裁出的 `duel-卡号-detail.png`，首页输出 `home.png`。使用主屏可用区域扣除标题栏估算最大化内容区，按主屏实际缩放绘制。对照字重请打开 PNG 原图，聊天缩略图会再次缩放。

Startup 输出 `startup-0.png` 至 `startup-4.png`，依次检查图标、展开过程、完整字标、缩小移动和首页落位。用 `QuickClientInteraction::test_startupLogo` 检查播放结束和跳过后首页恢复操作。启动动画仅在普通启动时加载，命令行直连和自检直接进入目标场景。

Preview 单独构建 `sidera_preview`，不加入常规构建、测试和发行包。在正常的 Windows 开发环境单独调用，若当前环境强制离屏平台或软件后端，工具会拒绝输出。可在调用进程中设置 `QSG_INFO=1` 核对图形设备。升级 Qt 后复核高 DPI 下画面四边和详情裁剪。特殊交互仍用下方的软件离屏测试验证，交付此类截图时注明渲染差异。

阶段预览使用实际对局组件和示例指令。`phase.png` 和 `phase-strip.png` 用于对照常驻信息、阶段操作区及其与格线的对齐。`phase-1.png`、`phase-4.png`、`phase-8.png` 分别定格对方新回合、我方主要阶段和战斗阶段。动画时序和指令提交另由 `test_phaseRibbonYieldsAndFollowsReplaySpeed`、`test_phaseTouchReleaseAndDoubleClick` 和 `phasePrecedesQuickResponse` 验证。

骰子预览从对局动画入口播放我方三颗、对方五颗骰子。检查 `dice-blue.png` 和 `dice-red.png` 的停靠位置，用同名的 `-flight.png`、`-result.png` 对照翻滚和落地时的六面细线。白瓷骰子的图集由 `tools/dice_atlas.cpp` 离线生成，正式客户端按事件点数取图，跟随对局时间轴选帧。改图后运行 `QuickClientInteraction::test_diceRoll` 核对双方的六种点数与录像倍速。

## 程序自身截图

结算用 `DuelResult` 检查小局到整场的切换、含平局的比分和确认操作。界面按 `DuelSession.finalResultPending` 区分整场与小局，整场的标题和比分更大，顶光略亮。实战和练习沿用结算框，胜负横幅只清除残留演出，不占用消息队列。录像回放和导出共用单局结算的 ResultFrame 和 ResultHeading，按倍速自动退场。用 `PracticeHome::test_confirmResultWhileRoomStillConnected` 检查服务器结束通知和 D.P 返回，用 `PublicCards::test_sideCollection` 核对局间收牌和换备等待的渐隐背景。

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

## 图文对局记录

`DuelJournal` 在实战中按当前视角生成记录。展开窗口按原始顺序展示 `duelHistory`，侧栏用 `groups()` 按发动序号归入费用、对象和结果，紧邻召唤的素材归入召唤行。`HistoryEntry.qml` 负责主行，`HistoryBranches.qml` 显示分支。检查同一回合多次连锁、逆序处理和多张检索时，核对每一环的归属、未读提示及回看位置。

回卡组、回额外、加手和里侧除外等移动先看落点是否能确认身份，再按离开原区域前的实例补图。实战只显示我方已知的身份，洗手后的推测和禁止查看的墓地不补图。录像通过 `DuelState::replayHistoryView()` 合并双方在当时能确认的卡片，包括检索结果、盖卡、里侧除外、额外卡组和仅一方收到的 `MSG_CONFIRM_CARDS`。侧栏和展开记录都保留这些信息。切换视角只交换双方归属。回到卡组后不按原位置认牌。

录像双方与实战我方抽卡按 `MSG_DRAW` 中的顺序保留卡图和实际张数，同名卡不合并，侧栏保留常规抽卡。实战对方和观战的抽卡行只保留张数，常规单抽只进展开记录。起手沿用开局前不记账的规则。用 `replayJournalSharesPrivateCardsFromBothPlayers` 检查回放与实战的可见范围，用 `test_zzzReplayJournalSharesCards` 对照 `replay-journal.png` 和 `replay-journal-full.png` 检查两处记录和悬停详情，用 `DuelJournal::test_cardFlow`、`test_returnHandBeforeRedraw` 和 `test_delayedDrawShowsEffectCard` 检查常规抽卡、同环多抽和延迟补上来源后的卡图。

用 `journalLiveAndPracticeHandReturns` 和 `journalReturnsHandsBeforeRedraw` 核对联机批量移动、练习重建、录像单步、跳转和切换视角。用 `journalUsesOnlyTraceableIdentities` 和 `journalKeepsKnownSetsAndCostsWithoutGuessing` 检查隐藏区域、费用和观战，用 `journalGroupsDrawAndFusionUsingKnownMaterials` 核对融合素材和抽卡。用 `DuelJournal::test_returnHandBeforeRedraw` 对照 `history-return.png` 和 `history-return-full.png`，检查「上膛」洗回手牌的卡图、悬停详情和重新抽卡的张数。

网络 `MSG_DRAW` 不含效果来源。用 `publicDrawProbeUsesResolvedScripts` 检查「合乘」的匿名加手、抽卡数量不符、分批多抽和零网络回应。用 `DuelJournal::test_delayedDrawShowsEffectCard` 检查增殖的 G 与山雀同时适用时侧栏和展开记录的异步补图，对照 `history-draw.png` 和 `history-draw-full.png`。换回合或重连后不复用上次的效果。旧缓存和未配置试算资源的会话保留 G 和欢聚友伴的召唤判断，见 `journalAttributesSummonDraws`。

影子决斗用 `shadowContinuousDraws` 检查开局占位数量、「娱乐决斗」受到伤害后的 LP 和「便乘」跨回合抽卡。用 `shadowUsesOnlySynchronizedCards` 在隔离资源目录验证洗手后占位、持有者变化、装备、取对象、指示物、超量素材和服务器覆盖的数值。只记录汇总数量，避免将快照、手牌和卡组内容写入调试日志。

练习和录像用 `practiceEffectResolutionAndUndoAll` 检查引擎读到的实际抽卡来源、撤销、保存、拖动和切换视角。更换核心版本时要核对产生 `MSG_DRAW` 的那次 `process()` 返回后，队首是否仍为第 1 步的 `PROCESSOR_DRAW`。详见[抽卡来源](engine-compatibility.md#抽卡来源)。

用 `journalGroupsEffectSetWithMatchingConfirmation` 检查效果盖放。以「王之仆人-黑魔术师」为例，手牌公开、特召、盖放应在同一环下。我方已知的盖卡直接显示，未知盖卡只在同一环的公开消息匹配盖放实例时补图。用 `replayEffectSetKeepsCoverUntilFieldReveal` 和 `test_effectSetRevealsInPlace` 核对从卡组飞出时保持卡背朝上，公开时原格翻开再盖回，切换倍速后时长同步变化。

用 `journalTracksChainPublicCardsAndReplayView` 和 `replayJournalSharesMovesAndCombinesBattleDamage` 核对连锁、隐藏卡、切换视角和伤害。在 `tst_history.qml` 中运行 `DuelJournal::test_cardFlow`，对照 `history-flow-1100.png`、`history-flow-2560.png` 与 `history-full.png`。用 `test_cardNamesFollowRowCount` 和 `history-names-228.png` 核对卡名。测试资源缺图时使用卡片占位图标，图片不会写回资源目录。

## 换备测试

执行 `pwsh -NoProfile -File tools/side-lab/build.ps1`，然后双击 `build/side-lab/SideraSideLab.exe`。保持 EXE 在生成目录，它直接加载仓库里的正式 QML。改 QML 后重开即可，改 C++ 后重新构建。工具使用临时配置和本机回环房间，优先只读使用本机运行包的资源快照，缺少快照时使用 `build/dev-data`。不登录、不更新资源、不写回玩家文件，不加入正式包。

F2 调出或收起独立控制窗。默认在 G2 换备，可以用 40 或 60 张样例，也可选自己的 YDK。对方公开记录可切换常规、大量、无，或选择 YRP 后取先攻方或后攻方。录像需要当前引擎和脚本能够重建，只采用回放模型记下的公开卡片。切换场景会丢弃当前临时换备。

提交后在控制窗点「退回换备」检查原草稿，或点「进入 G3 换备」检查构筑继承。「第三局」预设已交换第一张主卡和第一张副卡。左下角「排序」只调整各区内部顺序。单击右上角「重置」直接还原 G1 各区的卡片和顺序，不弹提示或确认窗。控制窗的「重置场景」重新生成所选场景。

换备和等待期间，右栏下方沿用对局聊天，上方固定为对方公开卡面板，主卡组和额外卡组标题始终保留，未公开的分组留空。测试房间会在本机回显发出的聊天消息和表情。

构建时加 `-Check` 使用独立测试数据离屏操作并在工具目录保存截图。可选的 `build/dev-data/validation.yrp` 用于测试录像提取。加 `-Check -Snapshot` 可以用运行包的只读资源快照检查实际卡图。两种检查都只打开测试目录中的卡组和录像。

## 界面尺寸预览

从仓库根目录运行 `pwsh -NoProfile -File tools/size-lab/preview.ps1 -BuildOnly`，之后可直接打开 `build/size-lab/SideraSizeLab.exe`。省略 `-BuildOnly` 会在构建后打开窗口。工具使用开发用 Qt SDK，加载本仓库的界面源码、静态对局和组卡样例，可用的卡图取自 `build/dev-data/pics`。请将 EXE 保留在生成目录。预览不登录、不连接房间、不修改正式客户端或玩家设置。

1. 最大化后选「当前窗口」，先看实际可用空间。显示器的物理分辨率除以系统缩放倍率，得到整屏逻辑尺寸。例如 4K 开 150% 时是 2560 × 1440，标题栏和任务栏还会占用一部分高度。预设模拟整屏尺寸。「看全局」会按需缩小画面，判断字号时用「原尺寸」并拖动查看。原尺寸以本机逻辑像素显示，不能模拟不同显示器的物理大小和观看距离。
2. 按 F3 在旧尺寸参考、当前版、自调之间切换。旧尺寸参考用当前布局、固定倍率和约 12 像素聊天正文近似以前的效果。自调从当前版开始，「恢复当前版」只复位当前方案。「大窗起点 · 70%」另将全局调到 70% 并打开小窗下限，保留各组设置。小窗下限将自调的全局倍率托到至少 0.85，分组仍可继续缩小。关闭下限可比较等比缩小的效果。
3. 先调全局和侧栏、底栏，再分别调聊天、卡文、阶段和中央询问。点百分比可复位单项。F4 切换面板位置，F2 收起或展开。切换对局、首页、录像和组卡可看各自的控件，画面本身不接收游戏操作。
4. 保持同一组参数，依次对照 1080p、最小窗口和超宽屏。留意换行、遮挡和手牌空间。聊天或卡文估算字号小于 13 个逻辑像素时读数变橙。1080p 开 150% 时整屏高度只有 720，红色区域示意客户端最小高度 760 可能超出的部分。极端组合可能造成重叠。
5. 首页、对局和全屏组卡各自保留草稿与 A、B、C 三个存档，录像和对局共用。选槽后点「保存自调」覆盖对应方案，点「读取」恢复。新槽尚未保存时仍能读取旧版同名方案。方案保存在 `build/size-lab/presets.ini`，「复制自调参数」包含当前界面名和该界面可调的项目。更改不会应用到正式客户端。

后台验证用 `pwsh -NoProfile -File tools/size-lab/preview.ps1 -Capture`。软件离屏模式使用独立的 `check.ini`，检查分组、保存读取、场景和窗口切换，在 `build/size-lab` 生成带调节面板的 `preview.png` 以及正式尺寸方案的 `home.png`、`large.png`、`replay.png` 和 `small.png`。不覆盖真实桌面和 GPU 验收。

## 对局就近操作

- 中央选卡优先显示本次脚本给出的动作，下方显示进度和来源。混合来源仍在各张卡下标注。用 `TimedInput::test_cardChoicePurpose` 检查加手、特招、无提示回退和翻开对方卡组选除外，用 `DeckReveal::test_excavate` 检查翻开选卡后切换到排序时清除原动作。

- 随机和自定义练习中，对手起手均为零。右栏「恢复起手」复用我方随机种子和临时牌表，移除本局加牌。圆箭头仍按原起手模式重新开始。用 `test_opponentHandPicker` 核对预设、查卡、逐张添加、撤销和恢复，用 `test_opponentHandChain` 从右下角发动灰流丽响应增援。对照 `practice-presets.png`、`practice-add.png`、`practice-search.png`、`practice-chain.png`。用 `standardPracticeReplayOpening` 对比恢复前后的开局录像，用 `test_customOpeningUsesExchangedExtra` 检查开局前的临时换备和 20 张起手悬停。

- 单卡诱发在中央直接选「发动效果」或「不发动」，也可点高亮的来源卡打开操作菜单。用 `test_fieldTriggerAtSource` 检查同名卡、横放卡、场地魔法和按住时更换请求，用 `test_zLiveLayoutAndGraveRefresh` 检查点卡、查看牌堆和右键跳过。对照 `trigger-effect.png`。
- 连锁确认和攻守选择优先放在两排怪兽之间。连锁询问只用卡名颜色区分发动方，可点「是」选卡，也可直接点击高亮卡片。用 	est_chainShortcutUsesTheSameMenuAndBackSteps、	est_zRespondToOpponentFromHand 和 	est_undoRestoresChainAfterTimingChange 核对直点和先点「是」的菜单、逐层撤回与响应序号。用 	est_pileLinksAndActions 检查单独浏览牌堆不会确认。多效果选择用 `test_multipleEffectsKeepOriginalIndicesAndCanGoBack` 检查框内外右键逐层返回和原始响应序号。用 `test_effectQuestionKeepsLayoutWhileClosing` 检查长问题的按钮位置和浏览牌堆后的滚动位置，用 `test_counterSelectionSubmitsTotalWithoutConfirmation` 检查指示物的末行、撤回和自动提交。

- `test_parallelTunerChoicesStayLocal` 分别用攻击和守备完成同调召唤。测试资源中有 `pics/90953320.jpg` 时可对照同一卡图的竖放与横放，截图为 `summon-position.png`、`summon-attack.png` 和 `summon-defense.png`。
- `test_centeredPositionFollowsZone` 检查双方怪兽区和共享额外区的中央攻守选择、缩放、卡图与文字点击及跨区取消，交换选项顺序后仍提交原始索引。`test_zoneDoubleClickDoesNotChoosePosition` 模拟选区后立刻返回询问，验证双击只选格、下一次单击可直接落牌。`test_positionCoverAndRequestChange` 检查里侧卡背、按下后请求变化及独立询问。`test_positionChoiceAvailability` 检查临时看牌后恢复、落点被占和同方向选表里。`test_positionDockPreviewsChosenZone` 和 `test_faceDownPositionUsesCover` 检查三、四项选择的落点预览和卡背。
- 场上、手牌与中央多选共用请求序号和原始选项索引。达到下限后仍可右键撤回，逐张往返的请求只撤回服务器仍允许取消的实例。场上直选保留卡旁确认。中央选卡和翻牌选卡只在可以提前结束时显示右侧「确认选择」，允许空选时提供「不选」。选满或选尽候选后自动提交。用 `test_trayConfirmsOnlyBeforeLimit`、`test_traySingleClickAndOptionalSkip` 和 `test_trayIterativeMaterialsFinishAtLimit` 检查张数边界、单选和逐张选材。`test_trayChoiceAcrossZones` 检查同名卡、混合区域、返回列表和逐次选材时的索引重排。
- 普通选卡请求仅在全部候选来自我方主卡组、卡号已知且位置可区分时按卡号合并，按组卡器默认顺序排列。每组保留原始响应索引和组内顺序。角标分母是请求中该卡号的可选张数，不能据此推断未列出的副本。每次点击依次取一个未选序号，可多选同名卡。用 `test_deckSearchPicksMultipleCopies` 和 `test_zLiveLayoutAndGraveRefresh` 检查，截图为 `deck-choice.png` 和 `grave-choice.png`。
- 中键锁定左栏当时的详情，悬停仍更新场上关系。再次中键、点击图钉、回到首页或重置录像解除。见 `test_middlePinsDuelDetail`。再次点击当前时点按钮回到默认时点，自动略过部分普通可选窗口。「可用」在有可发动效果时询问。见 `test_timingButtonsIgnoreLetterKeys`。

## 星海界面和交互检查

本轮玩家流程、已改项和候选方向见[界面体验复查](ux-review-2026-12.md)。运行 `Package` 时不需要设置截图目录。检查多个场景时可在构建后分组运行 Qt Quick 用例，避免大量截图写入挤占单套测试的时限。

- `test_homeShortcutsAndSettings` 检查左侧导航、七个分类边界、主题切换和恢复默认。对局从辅助功能打开，隐藏数据与资源、关于，见 `test_duelSettingsPreserveSelection`。用 `DuelTransparency::test_independentSliders` 核对两个滑条与旧版关闭面板透明的偏好。只查看设置或调场地不改变原有面板效果，主动调节或复位侧栏才恢复面板透明。对照 `settings-0.png` 和 `theme-gold.png`。卡背和主题有独立选中状态，切换主题不改四处卡背的旧选择。
- `test_editorFilterByDeckName` 检查清空、上下键预选和回车换组，`test_statRangeRecovery` 覆盖重复点击大类和攻守区间冲突。搜索框共用 `SearchInput.qml`。组卡清除关键词时保留类型、系列和进阶条件。
- `test_roomDraftsStayWithLocation` 和 `test_joinFeedbackOnlyForCurrentAttempt` 检查入房与两种建房参数、端口和错误焦点。`test_loginErrorEndsWithAttempt`、`test_failedLoginKeepsPasswordForRetry` 分别检查重开清除错误和原窗口重试。
- 聊天、侧栏和展开记录使用 `HistoryList.qml`。对局记录按事件序号增删行，结算与公开卡片原位更新。用 `DuelJournal::test_readingDuringAppend` 检查追加时可见行和卡图实例、行内偏移、旧记录淘汰和录像回跳，对照 `history-reading.png` 与 `history-narrow.png`。聊天按累计淘汰数和邻行内容恢复位置，用 `test_chatReadingPositionAndLatest`、`test_historyReadingWhileOldRowsExpire` 检查长消息和首行淘汰。
- `test_confirmResultWhileRoomStillConnected` 检查结算原因与底栏互斥。原因读取当前卡库的 `!victory` 文本，未收到胜负时不填原因。回放在场地中央自动展示，无确认按钮。用 `test_localReplayLibrary`、`test_zzzReplayScrub` 复核筛空恢复、拖动与播完重播，`test_zzzReplayPanelLayout` 检查 5、12、20、40 张手牌与回放控制互不遮挡。

首页展开 MyCard 账号时，月度统计与最近战绩分别请求公开竞技历史。右侧从十场开始加载，左侧默认本月，按北京时间的开局月份筛选，排除 PT 无变化的场次。切月时按需从官方接口每页读取 1000 场，直到覆盖目标月。翻页时若总场次变化，从头重读一次。切月复用已读取的记录，重新打开账号页或换号时清空缓存。历史月份显示该月最后一场计分对局的赛后 PT 和官方结算排名，右侧近期战绩不随月份变化。胜率用胜场除以计分场次。曲线从月初重置分开始，后续按结算时间逐场绘制。季度首月从 1000 起算，其他月份只将上月结算分超出 1000 的部分减半。明确没有上月快照时按 1000 处理，请求失败时保留场次和胜率，允许单独重试。

用 `monthlyTrendMatchesWebsite` 和 `recentHistoryIsIndependentAndUsesOwnSide` 检查跨月、跨页计分、请求取消和退出登录。用 `test_accountMonthTrend` 检查切月、回到本月、悬停、键盘选点和重试，离屏截图为 `mycard-1100.png`、`mycard-2560.png` 和 `mycard-previous.png`。Windows 离屏截图时可在测试进程中设置 `QT_QPA_FONTDIR` 指向系统 Fonts 目录以显示中文。

竞技匹配用 `mycard/matchRecovery` 模拟验证超时、拒绝连接、临时故障、取消和排队后断开。每次尝试使用独立连接池。首次验证遇到短暂故障，或排队请求尚未发出就连接失败时，等 500 毫秒重新验证一次。验证和排队建连均等 15 秒，排队请求发出后不限等待时间。取消会使待执行的重试失效。登录失效、账号冲突、已提交的排队请求均不自动重试。

Windows 客户端只在本机写入 `%LOCALAPPDATA%\SRDS\SideraYGO\mycard-match.log`。单份上限 128 KiB，轮换时保留上一份 `.1`。按 UTC 时间和本次进程内的 `match` 编号查找，`attempt` 为尝试次数，`phase=auth` 为身份验证，`phase=queue` 为排队。结合事件、阶段耗时、HTTP 状态、Qt 网络错误编号和是否已发送定位问题。HTTP 为 0 表示尚未收到状态码。日志不含账号、凭据、牌表或响应正文，不自动上传。排查时只需对应时间段的日志，切勿分享同目录的登录文件。

联机结算由 `DuelSession::resultPending` 保留到玩家确认。若连接关闭时队列里已有胜负或结束消息，先按原顺序处理完。等待确认时保留最后的场面，比赛局间的确认不离房。用 `disconnectedResultWaitsForConfirmation` 检查断线、动画积压和只有结束通知的情况，用 `matchSideDeckingKeepsConnectionAndValidatesEntireDeck` 核对换备与整场结束，用 `test_returnFromDuel` 检查弹窗、牌桌和退场时机，截图为 `duel-result-disconnected.png`。

MyCard 整场结算单独读取最近一条竞技战绩，核对双方昵称和结束时间，按自己的座次取赛后与赛前 PT 之差。战绩尚未更新时有限重试，确认后停止。首页分数仍在离房后独立刷新。用 `loginCancelAndJoin` 检查同一对手的旧战绩、不同对手、换备、断线、零变化和提前确认。用 `test_confirmResultWhileRoomStillConnected` 核对正负号、颜色、等待和缺失状态以及确认按钮位置，离屏截图为 `duel-rating-loss.png`。

加入或创建房间成功后，联机弹窗和底部入口收起。牌桌左移，右侧显示房间信息、双方座位、房间操作和聊天。开盒期间可以聊天和离开，合盖后才能切换身份、准备或开局。点「准备」依次发送当前卡盒的数据和准备请求，等待回执或已经准备时锁定卡盒和编辑入口。取消准备得到确认后可重新换组。单局与比赛房间由服务器分配空位，观战者在有空位时可转回决斗者。MyCard 竞技匹配保留自动准备，局间换备仍使用已提交的卡组。

用 `test_roomUsesHomeDeck` 在本地模拟房间检查两种窗口尺寸下的布局、文字收发、开盒时发送表情、准备、取消、校验失败、观战与离房清空草稿，截图为 `room-home-1100.png`、`room-home-2560.png`、`room-box.png`、`room-ready.png` 和 `room-observer.png`。用 `test_roomObserverEntersWithBoxOpen` 检查满座时的观战、开盒中进场和聊天消息及草稿的延续，用 `test_zzSideDeckingOpensAndRestoresDraft` 检查换备和草稿恢复。双客户端与本机引擎的观战人数、重新入座和准备回执由 `localMatchAndRecordedReplay` 验证。

客户端和预览工具共用 `Theme.js` 内的尺寸方案。以窗口内容区的 `min(宽 / 1280, 高 / 940)` 为基础倍率，乘以当前界面的全局比例，再应用 0.85 下限，并为布局留出至少 1100 × 760。以 2560 × 1377 为例，对局和录像约 1.17 倍，首页约 1.76 倍。全屏组卡沿用基础倍率，局间换备随牌桌。各组只在所属界面生效，首页的卡盒和玩家面板按首页空间排版。

Qt 的 `Overlay.overlay` 跟随当前工作区或全屏组卡层，子项按布局尺寸排版，不再单独乘窗口倍率。资源更新窗口按自身默认尺寸 560 × 310 缩放。比较同层间距时统一映射到工作区，检查屏幕占比和越界时将控件两角映射到 `ui.contentItem`，弹窗取实际显示的 `background`。

用 `test_windowSizeProfile` 检查分组倍率与小窗下限。用 `test_windowScalesChatPromptsAndPopups` 检查等比放大再缩小后的聊天气泡、输入框、底栏询问、阶段和时点、卡文、玩家面板和底栏，并点击弹窗按钮。设置 `YGO_TEST_CAPTURE_DIR` 后可对照 `scale-1280.png`、`scale-1920.png`、`scale-2560.png`。用 `test_layout` 另查最小、标准、最大化和超宽窗口。

左栏显示卡片详情，右栏依次放玩家信息、操作、对局记录和聊天。`test_layout` 检查两侧宽度以及卡垫、手牌和选卡区的边界。`test_duelReaderSeparatesIntro` 检查前置说明、编号效果和段距，`test_duelFactsHierarchy` 比较卡名、基础资料和正文的实际字号，`test_duelDetailsKeepPositions` 检查切卡时卡图和卡名起点固定，分隔线跟随实际资料高度，短资料让出空间给正文。

点击墓地、除外区或额外卡组，在牌桌中央浏览，右栏保留对局记录。用 `test_graveBrowserKeepsChatDraft` 检查长列表和聊天草稿，`test_tabKeepsPilesStacked` 检查 Tab 只临时显示张数、不移动焦点，`test_graveBrowserActions` 检查从列表发动和卡片离开后的菜单收起。

墓地发动时，牌桌把发动卡移到当时的堆顶。每环的 `graveTop` 记录这个位置，原有卡离墓时下移，后来入墓的卡直接叠在上面。对局数据保留真实顺序。用 `graveTopTracksCardsPresentAtActivation` 检查各环位置，用 `test_graveArrivalDuringResolution` 和 `test_zGraveChainTrace` 检查新卡落下和移走后的堆顶及堆叠顺序。用 `test_graveChainDisplayOrder` 检查双方、多环、重复来源、逐环归位和离墓起点，用 `graveChainDoesNotPromoteReturningCard` 检查同一实例再入墓不继承旧环的置顶。

`DuelInteraction` 分开管理底栏选卡和临时浏览，两者共用 `DuelTray`，只向服务器提交原始选项索引。`test_trayPreservesPendingChoices` 检查横向滚动、临时浏览后返回、移除指示物和公开确认。`test_extraDeckFitsWithChain` 检查预留连锁后额外 15 张仍分两排完整显示，效果选卡保留单行叠放。`test_zzSearchShowsSharedSummonUse` 在曲奇饼猫按①特殊召唤后检索双方同名卡，核对已用效果的归属和编号。

固定窗口尺寸后，再切换对局状态比较各区边界。`test_zLiveLayoutAndGraveRefresh` 检查聊天区是否紧接对局记录，对照整理手牌启用前后和诱发效果询问弹出前后的布局，并验证整理手牌不会切换时点。对照 `trigger-effect.png` 确认底栏询问自动打开，顶部没有重复操作按钮。`test_duelDetailsKeepPositions` 对照不同种类和长度的卡片详情。`test_galleryRestoresChoicesAndKeepsOriginalIndex`、`test_effectQuestionKeepsLayoutWhileClosing` 和 `test_zzSideDeckingOpensAndRestoresDraft` 分别检查底栏选卡、回答按钮和换备区域。右下角的时点与练习按钮共用 `duelSizes.buttons`，不影响底栏时点询问的 `cue`。

录像库按文件修改时间倒序，列表时间优先取 YRP 的开局时间，缺失时标注「修改」。纯时间文件名悬停查看，自定义文件名常显。先后攻顺序和卡组来自标准单人录像，起手按主卡组末尾起的抽取顺序显示，超过五张悬停「+N」查看其余卡名。搜索包含显示的卡组名以及完整主卡和额外中的卡名、卡号及系列，空格分隔的条件需同时命中同一份录像。标准开局数据不包含可靠的比赛局号、回合总数和胜负。

按小局优先读取房间胜方，其次读取通过摘要、开局和逐帧校验的事件结果。旧录像在本机成功载入并还原出结算后，按完整文件的 SHA-256 在录像目录的 `replay-results.json` 中缓存胜方。改备注不影响缓存，同名替换不会沿用旧结果。列表扫描不启动引擎，缓存不参与回放或分享，也不改写原录像。平局不显示皇冠，未知保留 VS。检查 `replayEventFileBoundaries`、`replayEventsFollowRound`、`localMatchAndRecordedReplay` 和 `ReplayDeck::test_matchTabs`。

常规启动时，打开录像库后在后台向 `https://ygo.xyk.one/mc/api/deck-names` 查询命名版本。只将缺失或过期的匿名主卡组排序后去重分批提交，保留实卡张数，不发送起手顺序、玩家、文件名、额外卡组或录像。服务器使用 MyCard 前排卡组的分类规则和卡片主库，按输入顺序返回名称。规则或主库有变化时，下次打开录像库重新识别。识别时不调整原牌表、起手和回放顺序。

与 `replay/` 同级的 `mycard-deck-names.json` 只缓存主卡组摘要、命名版本和名称。离线启动或接口失败保留缓存，没有结果的牌表仍可点击「查看卡组」。手动资源模式和测试可以继续使用本机 `mycard-deck-rules.json` 规则快照。

有规则时仅匹配每局实际主卡组。每条规则任一卡命中即计入，同标签的实卡合并去重后计张数，按张数升序拼接，同数保留首次命中规则的顺序，后置标签整体放到最后。60 张主卡且有命中时加「60」前缀，零命中显示「未识别」。网站按整场展示时可能使用第一局的构筑，录像库的换备局按该局构筑计算。用 `replayTitlesUseMainDeckAndWebsiteRuleOrder` 核对命中顺序、重叠规则和额外排除。

播放期间保留录像库和筛选条件，成功后进入回放。还原失败时在库内显示文件名和简短原因，展开「查看详情」才能看到可选中复制的引擎原文。用 `test_localReplayFailureStaysInLibrary` 核对失败返回和首页错误隔离。

列表与本机回放共用玩家目录中的可选快照 `replay-card-ids.json`，格式为 `{"version":1,"pairs":[[101307067,71599345]]}`。该旧号替换表只读本机文件，不随程序提交或联网刷新。快照按卡片主库同一身份关联的 `temporary` 与 `passcode` 导出，正式卡密保留数值。只在旧号至少为 100000000、本地卡库无旧号且有正式号时替换双方主卡和额外中的对应编号。搜索同时保留旧号。快照缺失或有冲突时保留原编号，移走快照后重新打开录像库即可停用。原始 YRP、操作响应和联机卡组不变，脚本效果或规则差异仍可能导致还原失败。用 `replayCardIdsOnlyReplaceMissingTemporaryCodes` 验证换号边界和原文件不变。

练习、待保存列表和退出提醒共用 `ReplaySaveDialog`。保存到玩家目录的 `replay/`，留空使用保存时间，重名追加序号。对局按收到时分配的 ID 保存原始数据，练习保存当前分支。只有完整写入并改名成功后才标记已保存。用 `saveNamedReplaysToLibrary` 检查名称、重名和内容，用 `practiceReplayKeepsOnlyCurrentBranch` 核对练习分支。离屏用例 `test_preparationAndCustomOpening` 和 `test_zzzHomeReplayLibraryPendingSave` 使用临时玩家目录，检查取消、切换时保留输入、连续保存和返回退出提醒。

点击时间下方的备注原地修改，回车或「保存」提交，Esc 取消。只改本地录像的文件名，保留原目录和扩展名，遇到同名文件提示换名。删除时核对录像路径、大小和修改时间，调用 `QFile::moveToTrash`。仅在系统接收后移除列表项，失败时保留文件，不尝试永久删除。旧版 `replay-trash/` 中的文件原位保留，不再扫描。用 `replayRenameAndSystemRecycle` 和 `test_localReplayFileActions` 在临时目录模拟回收，核对筛选、重命名、单击删除、失败保护和外部恢复后刷新。离屏截图为 `replay-rename.png`、`replay-note.png` 和 `replay-delete.png`。

用 `test_localReplayLibrary` 检查搜索与异常文件回退，截图为 `replay-files.png`。用 `replayIndexFiltersDuringScanAndCancelsOldResults` 检查取消、换目录和分批索引，用 `localMatchAndRecordedReplay` 检查本地生成的压缩 YRP2。列表不启动核心，能预览不代表当前脚本可以还原整局。

用 `test_zzzReplayTurnTrack` 核对单步录像、密集回合和游标定位。用 `test_zzzReplayPanelLayout` 检查无聊天录像的面板、五档播放倍速和片段起止按钮。用 `test_zzzVideoWithChat` 检查带聊天的录像在右栏同时显示记录、只读聊天与回放控件，并核对跳步和切换视角后的发言。用 `test_zzzReplayVideoRange` 检查「导出为视频」的悬停提示、选段、右键恢复整局和倍速同步。设置截图目录后对照 `replay-panel-minimum.png` 和 `replay-panel-maximized.png`。用 `test_zzzReplayScrub`、`test_zzzReplayTurnButtons` 和 `test_zzzReplaySwap` 检查拖动进度、跳转回合和换视角。

星海对局使用 `AstralGlass.qml` 与 `Theme.js` 的玻璃和状态色。右栏记分牌、记录与聊天共享底板，左栏使用更深的阅读底色。用 `test_handControlsAndHudKeepClearOfCards` 和 `test_matchClockAndScore` 检查扇形手牌图标和三个时点浮字距牌桌下沿 12 个设计像素、白旗与「投降」在双方计时条下方居中，无计时时保留 LP 字样并将按钮放在血条下方。用 `test_phaseTouchReleaseAndDoubleClick` 检查阶段高光停留和跟随、移出取消与防双击。用 `test_windowScalesChatPromptsAndPopups`、`test_zLiveLayoutAndGraveRefresh` 核对询问与牌桌中央格对齐、下方回合与阶段保持显示、时点去重和选卡后的恢复。用 `test_effectQuestionKeepsLayoutWhileClosing` 检查同一弹窗达到 120 个设计像素高时恢复圆角玻璃底板，长文可滚动且回答按钮固定。用 `test_whiteFlagOpensConfirmation` 检查无框白旗旁的红字、悬停和二次确认。危险操作、错误提示和最后 5 秒读秒共用 `Theme.danger`，提前预警用 `Theme.caution`。用 `test_loginErrorEndsWithAttempt` 核对登录错误，用 `test_zLiveLayoutAndGraveRefresh` 核对等待和重连失败。用 `test_groupChatBySeat` 和 `test_chatNoticeAndEmotes` 核对连续发言、表情及低亮度的系统消息。头像复用记分牌已解析的图片地址，不按消息请求玩家资料。

右上角记分牌左边是我方，右边是对方。三局两胜在两头像之间显示局次和比分，先攻标记贴在头像外侧，当前回合用亮框和箭头标记。设置 `YGO_TEST_CAPTURE_DIR` 后，用 `test_playerAvatarFollowsFrameCorner` 对照 `avatar-home.png` 和 `avatar-duel.png`，检查首页原图四角、对局圆角和竖版头像居中。用 `test_scoreboardGlassCorners` 检查共用玻璃外框，截图为 `player-rating.png`。

玩家悬停提示只读取核心发来的 `MSG_PLAYER_HINT`。按玩家和描述编号计数，同一来源的不同限制分开显示，最后一份解除时移除。按卡片脚本的 `aux.Stringid`、目标玩家和重置条件核对 [player_effects.cpp](../client-qt/src/player_effects.cpp) 中的文案和期限。未知描述保留卡库提示，无法判断期限时留空。没有收到提示的效果不从出牌动作推断。

用 `network/playerEffectDurationsAndPerspective` 验证换回合、重复提示、解除、录像跳转和切换视角，用 `ui/QuickClientInteraction::test_playerEffectHover` 检查鼠标悬停、长列表滚动和清空。离屏截图为 `player-effects-*.png`。

血条和时间条从中线向两侧延伸。双方读数保留在记分牌，阶段和选卡标题下不再放时钟。联机以房间的 `timePlayer` 判断扣时方。我方 30 秒以内亮桌沿，15 秒起以卡垫背景显示透视数字，5 秒以内转红，读秒期间隐藏场地魔法背景。操作提交后停表最多保留 380 毫秒，收到对方计时立即收起。连续操作补时直接更新数字，超过 20 秒或换回合清除读秒状态。用 `test_matchClockAndScore` 检查补时、切换扣时方、选卡与布局，对照 `countdown-15.png`、`countdown-5.png` 和 `match-tray.png`。用 `test_playerTimeBarFollowsClock`、`test_playerHudHighLifeAndLiveMetrics` 核对比例和大数值，用 `matchSideDeckingKeepsConnectionAndValidatesEntireDeck` 检查 G2 交换先后攻后的比分和时钟。

联机的高级规则默认收起。用 `test_roomDialogFitsBothModes` 检查加入、本机建房、远程建房和高级规则的布局。对局查卡沿用首页的 `SeriesDialog`，查询不改变左侧原有卡片。数据与资源页只显示启用时与两套快照匹配的版本。

首页与对局使用同一张星图和场地投影。外观偏好只在日常客户端的 `appearance` 分组保存。通过 `test_homeShortcutsAndSettings` 检查首页四个快捷入口、卡片查询和设置分页，用 `test_homeSearchOpensSeriesWithoutLosingSelection` 检查从卡片详情查看系列后保留查询与选中项，通过 `test_preparationAndCustomOpening` 检查全宽牌桌、开盒与卡组编辑。离屏截图里的卡图和账号来自测试数据。对比 `home-1100.png`、`home-profile-2560.png` 和 `home-60-1100.png`，检查游客、已登录和满卡组布局。首页牌桌与牌堆数字应延伸到窗口四边，开盒时检查左右牌堆没有被布局留白截断。用盒身前沿两个上顶点的屏幕投影检查下方留白，不能只看贴在桌面上的底座。以 2560 × 1377 内容区、150% 缩放为例，开盒后前沿距窗口底边约 48 个物理像素。进场结束后恢复中栏裁剪。合盖时卡盒在牌桌平面的纵坐标为 500。桌面向上补偿出光点从 480 移到 500 的透视位移，底部入口距场景下沿 26。以 1440 × 940 内容区及 40 + 15 + 15 张卡为例，合盖投影约为 512 × 420，三个区域的单卡宽度均约为 47 像素。开合卡盒共用 600 毫秒的时间线。投影绕盒背出光点等比收束，镜头和盒盖移动时暂时消失，随后重新展开。用 `test_projectionRetractsAndReopens` 核对 40 和 60 张主卡在大小窗口的投影朝向、出光点、两端尺寸和中途反向。

悬停另一卡盒时先等 16 毫秒，后台卡图就绪后用 32 毫秒收束、48 毫秒展开。用 `test_projectionReplacesWholeDeckAfterImagesLoad` 检查慢卡图、过时结果和收束时的整组切换。查看 `deck-hover-1100.png` 和 `deck-hover-1920.png`，检查盒面抬起、金边、鼠标图标与页码。小卡盒只保留名称和日期贴纸，悬停时不加文字标签。对照合盖、开盖中途和展开截图，检查外盒的卡组名与换组提示居中，前折边能独立翻转，大小卡盒表面均无装饰图案。只有一排时隐藏提示，多排时可在卡盒或提示上滚动换页。

投影和编辑器用 `CardGeometry.js` 计算每排列数和卡片之间的水平步长。主卡以十列为起点，超过 40 张后按总数除以四向上取整，末排左对齐。额外与副卡分别按各自数量排布。十列时保留间距，增加列数时逐步叠放，右卡在上。用 `test_editorDenseLayout` 核对 41 张时的 11、11、11、8 排列、满排重叠处的鼠标命中和跨区拖动。悬停时卡图和限卡标记一起在原位置顶，鼠标区域保持原叠放顺序。横向扫过相邻卡片时，上一张应立即复位。

进出场共用 `HomeTransition.qml` 的镜头曲线，常速各 800 毫秒，录像进场按进入时的倍速折算。退场时按当前窗口反算首页镜头，练习收牌后直接显示已归堆的牌，联机和录像在布局交接前保留原场面。投影收回后切换布局，镜头先按首页的实际倍率和纵向中心补偿，再向对局位置移动。练习起手直接飞到最终手牌栏，牌堆起点随镜头更新。用 `test_openingDrawFollowsTable` 核对随机五张和自定义七张在进场过程中每张牌的起点与落点。用 `test_tableEntersPractice` 检查中央格和场地边角的连续性，设置截图目录后对比 `entry-home.png`、`entry-handoff.png`、`entry-middle.png`、`entry-duel.png`、`entry-return-middle.png` 和 `entry-return-home.png`。用 `test_returnFromDuel`、`test_returnFromLobby` 和 `test_returnFromReplay` 覆盖本地模拟房间、录像换视角与快速重新进入。

自定义起手、局间换备和组卡共用 `DeckEditorGrid`。练习和换备时，Shift + 左键与右键只移卡，副卡按卡种返回主卡组或额外卡组。练习时普通左键选择主卡，点副卡里的主卡会同时换入并选中，额外怪兽只能查看和换备。练习使用独立副本。局间换备显示各区当前和原有张数，数量不符时不能提交。临时超出 60 / 15 / 15 张时继续横向叠放。

用 `PublicCards::test_sideCollection` 检查局间结算、双方收牌、自动打开换备和提交后待机，对照 `side-return.png` 和 `side-wait.png`。待机时显示本局开局时的空桌，保留下一局的先后攻询问，直到收到新的 `MSG_START` 才切换场面。用 `test_zzSideDeckingOpensAndRestoresDraft` 检查服务器退回后保留换备草稿，进入下一局后恢复原组卡草稿。

用 `test_customOpeningShowsEveryCard`、`test_customOpeningExtraExchange` 和 `test_zzSideDeckingOpensAndRestoresDraft` 检查第 41 张主卡、临时第 16 张额外或副卡、拖动和提交锁定。用 `test_customOpeningUsesExchangedExtra` 在本机引擎核对起手和换入的额外怪兽。对照 `custom-41.png`、`custom-exchanged.png`、`side-pending-1100.png` 和 `side-deck.png`。

组卡工具栏的 `DeckTransferMenu` 统一提供文件与链接导入导出。录像牌表只可导出。「从链接导入」在本机识别 OURYGO v1、v0 和 [YDKe](https://github.com/ProjectIgnis/ydke.js)，不访问链接。导入前先校验，再确认是否放弃当前修改，写入库内新文件成功后才切换牌表。重名附加序号，无有效名称时使用「导入的卡组」。OURYGO 按卡号合并重复卡，保留各区首次出现顺序和张数。YDKe 不带名称，和 YDK 文件一样保留逐张顺序。

「导出为链接」和「从链接导入」共用菜单与返回键。点击左上角返回或按 Esc 回到菜单，左键点击外部收起。导出时原地展开并读取当前编辑稿，分别显示 OURYGO 和 YDKe，点每行右侧的「复制」才将对应完整链接写入剪贴板。用 `shareEditedDeck`、`importDeckLinkFormats`、`ydkeDeckLinks`、`invalidDeckLinkPreservesDraft` 和 `DeckEditing` 的链接、菜单用例覆盖编解码、本地保存、撤销保护和离屏剪贴板。

在 `practice_ui` 中用 `PracticeHome::test_resizeAndReverseProjection` 核对组卡展开中改窗、反向回收和投影坐标，用 `test_interruptEntry` 检查镜头行进 10%、40%、70% 时退出能从原地返回，用 `test_returnFromReplay` 检查立即重开，用 `test_returnClickGuard` 在返程 90% 时连续点击三次，检查落稳前不误开、落稳后第一次点击正常进入。用 `test_earlyClockAndChain` 在入场 35% 时送入我方扣时和首问，检查场面直接落稳、首帧前按下右键不能误答、首帧后正常提交。隐藏渲染时注意转场按交帧推进，长表单和列表需等到弹窗不透明度到 1 再判断背景干扰。

首页空投影共用导入菜单，保留「从其他客户端导入」入口。`LegacyImport::test_multipleClients` 检查三个来源和同名卡组的显示。`LegacyImport::test_emptyHomeImport` 核对文件选择、链接导入、返回编辑和投影刷新。`ReplayDeck::test_openBothPlayersAndReturn` 和 `PracticeHome::test_rankDeckCopyAndWatchList` 分别检查录像双方和天梯副本的链接，防止误用首页牌表。

组卡器的「另存为」把当前草稿按原顺序写入新卡组，沿用库内原文件夹。写入完成后切到副本并清空撤销记录，重名时保留原稿。「导出」只写所选 YDK，不切换当前卡组。删除前核对库内路径和上次保存的牌表，确认后移到系统回收站，失败时保留原稿。用 `saveDeckCopyAndRecycle` 和 `test_saveAsAndDeleteDeck` 检查重名、草稿、副本独立性和删除后的选中项。测试在临时目录模拟回收，截图为 `deck-save-as.png` 和 `deck-delete.png`。

「重命名」在原文件夹修改当前卡组的文件名，首页记住新路径。未保存的修改和撤销记录保留在编辑器里。用 `renameDeckKeepsDraftAndSelection` 和 `test_renameCurrentDeck` 检查文件内容、重名保护、列表选中项、撤销与重启后的选择，截图为 `deck-rename.png`。

组卡和换备按窗口宽高比共用牌表布局。标准宽屏按十列卡宽排布，窄高窗口减少列数、增加行数。各区的行数固定，临时增减卡片只调整横向间距。用 `test_editorDenseLayout` 和 `test_zzSideDeckingOpensAndRestoresDraft` 核对末排位置、重叠选取与换区落点。自定义起手保留原有排布。

组卡时，牌表和检索各自的底栏标明所在区域的操作。牌表内右键移除，检索结果右键加入副卡组。用 `DeckEditing::test_hintLayout` 检查两栏对齐、换列和小窗留白，用 `test_shortcutHelp` 检查「全部快捷键」向上展开及关闭。换备和自定义起手不显示组卡提示。

中键在原卡旁复制一张，三个区域合计同名卡最多三张，同时遵循区域容量。禁限表沿用普通加卡的提示规则。Shift + 左键在副卡组与主卡组或额外卡组之间转移。每次复制可单独撤销。撤销保留当前编辑稿最近 100 步，新建或打开卡组时清空，换备时隔离。拖动测试同时检查主卡组高度、副卡组位置与实际落点，防止浮动卡片被纵向布局当成新的一行。

详情、检索和对局宣言共用 `AttributeBadge.qml`。用 `test_monsterMultiSelection` 检查类型、特性和属性能连续点选及独立取消，用 `test_maskChoicesFitAndSubmitAtRequiredCount` 检查对局勾选和提交数量。设置截图目录后可查看 `deck-shortcuts.png` 和 `duel-attributes.png`。若升级后仍是单选，先对照运行进程所在版本目录和启动器的 `current.txt`，已打开的窗口会继续运行原版本。

对局和组卡详情的 `CardFacts.qml` 与检索共用 `CardTypes.js` 中的分类和配色。用 `test_cardFacts` 检查窄栏、属性变化、连接方向、左右刻度和切卡后字段显隐。对照 `facts-*-fusion.png` 和 `facts-*-pendulum.png`，确认「灵摆」在融合和超量卡上保持同色，各标签完整换行。用 `test_sidebarKeepsRoomForText` 检查长卡名、卡图和正文空间。`test_linkMarkersFollowCardFrame` 检查连接标记的四角、四边和切卡后的颜色。

系列名取自卡库的 `setcode` 和已加载的 `!setname`。成员按 `check_setcode` 匹配，包含下属系列。`detailUsesNamedSeriesFromCardAndExpansion` 检查扩展覆盖、去重和系列筛选。用 `test_seriesLookup` 点击系列按钮和卡文链接，对照 `series-lookup.png` 和 `series-editor.png`，检查独立预览、原卡保留和组卡筛选移除。

卡文链接匹配「」内完整的卡名和系列名。两者重名时按引号后的类别词区分，例如「融合」与「融合」魔法卡。`CardCatalog` 在扩展覆盖后按卡名反查记述该名称的卡，同一张卡多次记述只列一次。调整类别词时同步核对 `EffectText.layout`。用 `detailResolvesOtherCardNames` 覆盖同名异画、自身引用、系列排除与截取顺序，用 `test_cardAndSeriesLinksShareName` 检查混合链接。

首页和对局的卡片查询按完整卡名、直接记述、部分卡名、部分卡名对应的记述、其余效果文本命中依次显示，完整卡号直接定位。卡文匹配本地中文和当前显示语言的正文，包括灵摆效果。可用「终刻」检查结果中是否包含「狱神影机-宙斯黑化机」。查卡在各组内按组卡器的默认顺序排列，再截取结果。系列查询按同一顺序展示全部成员。用 `test_searchAndInspect` 对照查卡与组卡顺序，用 `detailResolvesOtherCardNames` 检查记述顺序和截取边界，用 `test_cardReferenceNavigation` 检查查卡窗连续查看、返回和关闭后保留原卡，以及组卡右栏直接加卡。离屏截图为 `card-reference.png`。可用「宿神像 凯尔多」卡文中的「现世与冥界的逆转」和搜索词「现世与」对照两个入口。

普通组卡检索按卡组默认顺序遍历，完整卡名优先，最后截取前 200 张。用 `test_deckSearchOrder` 核对空查询和「光与暗」的排序。组卡器内点击卡文中的卡名会替换右栏筛选，保留左栏原卡。结果依次为所点卡、同名异画和直接记述该卡名的卡，可继续筛选或直接加卡。组卡器也允许点卡文中引用的本卡名。用 `test_referenceFromOwnEffect` 检查「光与暗的仪式」②，截图为 `deck-self-reference.png`。

对局和录像中，查卡窗口每方列出本局最近公开的 16 种卡，同名异画保留最新一张。返回首页或进入房间后，从顶部打开查卡或清空搜索时只显示搜索栏。换备右栏合并本场比赛各局的对方公开记录，不限 16 种。主卡和额外按原始卡种分组，衍生物和类型未知的卡归入「其他」。各组按组卡器规则排序，按聊天上方的可用高度共用两至四列。先尝试两列和三列，要求全部放下且卡宽不超过我方换备卡图，否则用四列并按组滚动。提交后按同一规则适配窗口。悬停只显示蓝色内框，卡图尺寸不变。公开记录优先使用卡片原持有者，归属未知时沿用消息中的玩家。用 `sideCardsUseOriginalOwner`、`publicCardsFollowRevealsAndPerspective`、`publicCardsIgnorePrivateAndRepeatedRefreshes` 和 `sideCardsSpanGamesUntilNextMatch` 检查跨场特召、隐藏信息、录像跳转、先后攻互换和新比赛清空。用 `PublicCards::test_emptySideKeepsRail`、`PublicCards::test_searchAndSide` 和 `PublicCards::test_scrollAllOpponentCards` 检查空面板、排序、悬停和滚动，对照 `lookup-empty.png`、`lookup-recent.png`、`lookup-home.png` 和 `side-public-1100.png`。

用 `test_duelDetailsKeepPositions` 核对卡图、基本信息与卡文视口在切卡时的位置。用 `test_windowScalesChatPromptsAndPopups` 在窗口坐标中核对星级、卡种和攻守的等比缩放。侧栏额外可用空间由 `factsScale` 统一调节，极窄时攻守标签移到数值上方。系列换行时可在资料区单独滚动。

用 `DeckSearch` 检查先选大类、卡框取并集、特性取交集、等级双向拖选和种族弹层。带本地测试卡库时设置 `YGO_TEST_CAPTURE_DIR`，查看 `effect-levels.png`、`races-1100.png` 和 `filters-1440.png`。在卡库截取前 200 条结果前应用全部条件，避免界面先取结果再过滤时漏卡。

决斗盘的 `dockSurface` 在空闲和有内容时保持可见。回合、阶段、投掷结果、响应、选项和服务器等待提示共用 `responseDock`。短提示两侧使用 `DockAccent`，操作项共用 `DockFace`。底栏内的 `ResponseDialog` 将题目与选项左右排列，单卡效果确认把回答放在正文右侧，卡名宣言并排显示输入和结果。对照 `dock-idle.png`、`duel-reply-wait.png`、`dock-14.png`、`dock-140.png`、`dock-declare.png` 和 `trigger-effect.png` 检查外框、内容边界与操作位置。以 `test_duelBannerFollowsDock`、`test_dockChoicesAndResultFit` 和 `test_zLiveLayoutAndGraveRefresh` 核对小窗、缩放和阶段切换，检查阶段播报完整退场后再出询问。卡片大图仍按投影后的中央格定位。

场地与决斗盘之间始终保留分界线。我方操作时下沿光条与分界线重合，对方思考时上沿亮起。两侧光效和分界线独立于牌桌的裁剪区。用 `test_tableDividerAndEdgeGlow` 检查两侧贴边、对方思考、关闭装饰光效及窗口缩放。阶段在额外怪兽区左侧，左下角显示时点文字，右下角依次放整理手牌、忽略、全部和可用。底栏的响应询问按收到请求时的连锁状态区分首次发动和继续连锁，青色光条和左下角「自由行动」表示可以正常行动。发动和连锁询问使用两侧渐隐的金色光线。可选连锁显示发动卡名和对应效果，整行文字不接收悬停和点击，不切换卡片详情。连锁、自由时点、诱发和单卡效果确认用右键跳过。连锁提示在当前环右侧，无连锁时在底栏居中。浏览卡堆和选卡优先占用提示区域，收起后继续等待响应。「不连锁」「不发动」「跳过」和无可发动时的「继续」是纯提示，必须发动时隐藏。独立场地测试没有底栏时，场上「选卡」按钮按卡片实际投影排除重叠部分。用 `test_chainCueHugsVisibleContent` 检查留白及额外怪兽区占用变化，用 `test_chainCuePassesClicksToAdjacentCards` 检查两侧守备怪兽、下方怪兽的边缘点击、卡名与右键提示重叠卡面时的穿透和选卡入口布局。黄光只反映卡片是否可用。单卡诱发确认显示卡图和动作，通用是非题保留原文。用 `test_zLiveLayoutAndGraveRefresh` 中的 `checkTimingTransition` 检查准备阶段、特召成功、墓地响应、额外卡组仅查看和恢复特殊召唤。场上直选不重复显示底栏列表。右键优先收起当前卡片菜单或列表，仅在服务器提供放弃选项时才能跳过响应。动作按卡片实例分组，仍按原始序号提交。用 `test_actionMenuFollowsContentAndKeepsCardClear` 验证菜单随内容收放、消除重复说明并避开悬停卡名。用 `test_galleryRestoresChoicesAndKeepsOriginalIndex` 检查卡堆操作分组、选卡恢复及响应索引，用 `test_zLiveLayoutAndGraveRefresh` 检查悬停连锁时的流光转移。对象离区后移除相应关系，来源的历史记录仍保留。另有 `test_graveScrollFollowsOnlyCardChanges` 和 `test_fieldCornersTrackOccupiedExtraZone` 覆盖墓地末排及共享格归属。

场上选卡、选素材和选区域在底栏显示提示，保留场上的直接点击。逐张选材时直接显示选材提示。右键可以撤回素材时仍在「取消」前显示鼠标图标，右键优先撤回最近一张，点「取消」退出整次选择。用 `test_materialRightClickUndoesIncompleteSelection`、`test_directSelectionActionsStayOffShelf` 和 `test_zzSynchroWithYummyTuners` 检查。

检索和多区域选卡在中央完成，墓地浏览与选卡相互独立。用 `test_zLiveLayoutAndGraveRefresh` 检查混合候选、选择后的确认位置和右栏保留，用 `test_zGraveChainTrace` 检查手牌送墓后的环号追踪。

两到四个短效果或数值选项在宽度足够时等宽并排，长效果改用纵向列表。属性徽记按实际属性位配色，种族用网格，多选进度放在标题旁。用 `test_compactOptionsFitContent` 和 `test_maskChoicesFitAndSubmitAtRequiredCount` 检查尺寸、撤选和提交。

## 卡背与本地图片

首页设置的「外观」可选择星尘磨砂、原版或本地 PNG、JPEG。我方和对方并排选择，单侧更换只覆盖该方主卡组与额外卡组。「双方一起换」切换选择范围，选定图片才统一写入四处。旧版分区选择保留到对应一方主动换图或恢复默认。卡背只在本机生效，不写入卡组、录像或联机消息。恢复默认会同时重置主题、卡背和外观开关。

用 `CardBackCrop::test_independentSides` 检查双方同图不同取景、取消、重开和单侧回退。完整卡背和已知盖卡的背面叠层启用边缘抗锯齿。场地两侧功能格使用雾蓝色 `#657482`，沿用原有透明度。

星尘磨砂卡背按当前视角显示我方冰蓝、对方浅紫。飞牌时由现有动画进度驱动星点反光，沿用旧版已关闭星光装饰的偏好时不反光，恢复外观默认值后重新启用。内置卡背上居中显示白色总数，表侧额外数量大于零时在总数下方加一行小号括号数字。堆顶是正面或其他卡背时沿用带底的单行数字，表侧额外为零时也省略括号。「原版」读取当前资源的 `textures/cover.jpg`，缺少时不可选。本地图片按各自路径和取景参数保存，默认居中裁切并为透明区域铺底。下次启动读不到图片时回退到星尘磨砂。卡组外的未知牌不按隐藏卡号推断卡背。

`test_cardBackChoices` 检查位置映射、换图、裁切和回退，配置 `YGO_TEST_CAPTURE_DIR` 后输出 `card-back-settings.png`、`card-back-table.png`。未知卡显示完整卡背，身份已知的里侧卡统一使用两端以卡背为主、中央透出插画的渐变遮罩。`test_knownHandKeepsCoverRimAndReadableArt` 使用纯色夹具验证对方手牌的像素混合，`test_knownSetsShareCoverAcrossZones` 检查横放怪兽、盖放魔陷和里侧除外卡共用遮罩，翻正后移除遮罩。

## 牌桌动效回归

同一批飞牌从 `DuelAnimations.play` 进入，原有的延迟、时长和录像倍速由各张牌保留。抽卡、手牌让位、堆墓、除外和收牌共用批次时钟。每帧只发布一次落地结果，排队期间不创建卡面。增加动效时，避免在逐张回调里重建整组绑定、同步读图或改动下一次询问的放行时间。

用 `deck_reveal_ui/DeckReveal::test_sharedPile` 核对 5、20、40 张同批翻开与回收，每次几何更新只定位一次牌堆。用 `ui/QuickClientInteraction::test_pileBatchPublishesOncePerFrame` 模拟一帧落十张，检查出发计数、投影、清场和里侧卡。用 `practice_ui/PracticeHome::test_realBatchMoves` 跑割草、强欲而贪欲之壶和手札抹杀。

同批移动只在牌堆归属、区域和厚度相同时复用堆顶投影。飞牌层空闲时逐帧准备 12 个卡面，按需增加，回收时最多保留 32 个。每次解绑都要清空卡号、正面、预读地址和特效。用 `ui/AnimationWork::test_compactPileProjection` 和 `test_coverAfterReuse` 检查窗口缩放后重新定位、清场和明牌转暗牌。

窗口的 `frameWorkQueue` 用于可延迟的显示工作。同一对象只留最新请求，回调须核对当前内容、可见性和目标。每帧最多 4 次，前帧超过 22 毫秒时最多 1 次，累计约 2 毫秒后让出。单次回调不能被抢占，大任务仍要主动切小块。不要把规则、输入、计时、牌序和落地确认放进队列。导出视频不依赖下一次窗口交帧。

对局记录先给出卡名与交互，再为可见行补图。首页换盒准备新卡位时保留旧投影，组卡器在首页空闲后预热。分别用 `ui/HistoryThumbnails::test_viewport`、`ui/ProjectionWork::test_retargetWhilePreparing` 和 `ui/AnimationWork::test_queueLifetime` 验证滚动、改目标和销毁。卡图路径在后台索引，索引未就绪或外部可写目录有缺图时仍即时查找。高清缓存按批异步检查，切换图源后忽略旧结果，用 `model/cardPictureAsyncCache` 覆盖。

从首页投影首次进入组卡器，右侧的首次检索在飞牌结束后进入窗口队列。提前关闭、手动检索会取消待执行的默认查询。已有查询和右上角直接打开仍即时刷新。用 `ui/ProjectionWork::test_searchAfterLanding` 检查提前关闭、重新打开和已有结果复用。

用 `-Action Test -Focus practice_ui/PracticeHome::test_zBatchMillFrames` 在模拟房间发送 20 和 40 张不同卡号，核对牌序和数量。筛选日志 `BatchMill`，对比发消息到首帧的耗时、飞行期间最长交帧间隔和落地刷新次数。使用相同的缩放、卡图、倍速和渲染后端，分别跑多轮比较中位数。精简测试资源缺图时只检查逻辑。自动回归检查每帧的重复工作次数，不用机器负载敏感的毫秒值决定成败。

需要复查偶发停顿时，在客户端进程环境设置 `SIDERA_SLOW_FRAME_MS=34`，从标准错误筛选 `DuelFrame`。默认关闭。首条间隔从演出请求开始，随后按窗口交帧通知计算。`gapMs` 为间隔，`motion` 为动作类型，`flights` 为含等待出发的动画对象数。这些记录不含昵称、卡号或发言。交帧通知包含事件循环的等待，不能单凭它归因到显卡或网络。

底栏在当前询问需要答复时点亮两端和下沿的金边，不受旧版星光装饰偏好影响。用 `test_tableDividerAndEdgeGlow` 检查小窗和大窗的实际边缘颜色。用 `test_zLiveLayoutAndGraveRefresh` 对照 `dock-phase.png` 和 `dock-response.png`，检查阶段切换到自由时点、临时只读看牌和返回选卡时的变化。普通行动、播报、等待服务器和单纯回看连锁都沿用常驻细框。

临时文字播报时，`DuelRibbon` 让连锁和落点星光一起淡出，保留连锁委托及滚动位置。播报结束后，恢复动画独立于消息队列，后续播报可以接替它。操作询问仍与连锁并排。用 `test_selectionBannerKeepsChainStill` 对照 `chain-choice-two.png` 和 `chain-return-two.png`，检查整栏居中、落点和长连锁手动滚动。用 `test_consecutiveBannersKeepChainHidden` 检查录像解除等待后接续下一条、播报中直接换字两种情况，两条之间连锁透明度始终为零。

连锁卡的 `choiceText` 与卡文定位用的 `selectedOption` 分开。发动手续期间记录发动方的选择，逆序处理期间记录正在处理的那一环的选择，环间提示不关联。用 `chainChoicesFollowDeclarationAndResolution` 检查多个选择、宣言卡名、录像回退和切换视角。用 `test_chainChoiceHover` 对照 `chain-choice-hover.png` 检查单行省略、悬停全文和原对象离场时的排版。

用 `test_negatedMonsterAndAttackGlow` 核对可攻击光丝与卡面无效效果。用 `test_attackGlowSurvivesTargetSelection` 核对从提交攻击、询问直攻到选目标期间，出手卡的光点保持流动，取消后收起。宣言时沿用当前光点的位置，在卡片前缘汇入主光束。流星持续指向受击卡中心或桌沿中点，前探结束后仍可响应。用 `test_attackArcStaysOverTargetLine` 核对双方五个主怪兽区出发的路径，俯视时主光束沿两端连线前进，最高点在路程中点。

用 `test_strikeFollowsCurveToTarget` 检查宣言、取消和伤害计算。命中后光屑独立淡出，不延长动作等待。直击消息里的手牌区代表受击方，落点取该侧桌沿中点。用 `test_directAttackHitsPlayerCenter` 核对双方直击及手牌遮挡。对照 `attack-arc.png`、`attack-rush.png`、`attack-landing.png`、`direct-0.png` 和 `direct-1.png`。

`CardRim.js` 以卡宽 80 为基准。悬停白光和可操作金边采用 40% 柔光，叠加时白光靠内。单卡确认用青色长角。`CardActivity` 以 2.25 秒为周期显示蓝色双光点，黄色双波纹用 30% 柔光、完整行程和 85% 线宽，周期 1.8 秒。手牌、场上、墓地、除外和额外卡组共用这套波纹。浏览额外卡组时每排十张，卡距固定，超过三排时在卡片区纵向滚动。我方额外按每张卡的实际朝向区分表里，表侧卡下半部用静态绿色内框，向上渐隐，能特殊召唤或发动的卡独立显示金色波纹。用 `test_extraDeckOverflow` 核对换行和末张定位，用 `test_extraDeckWavesAndGroupHitArea` 对照 `extra-deck-waves.png`，检查扩散波纹和卡片点击区域。用 `test_extraDeckGroupsPrioritizeActions` 和 `test_extraDeckChainKeepsOriginalResponseIndex` 核对多操作、仅查看和实际提交的索引。

中央选卡时，场地计数改用牌堆自身的数字，防止动画层的浮动数字挡住选卡条。用 `test_centerTrayCoversPileCounts` 检查展开和收起，用 `test_passingCardCoversPileCount` 检查平时飞牌遮挡顺序。

用 `test_layout` 核对局内场地与双方手牌的共同容器上移 12 个设计像素。用 `test_handWaveOverNeighbor` 检查手牌黄光可以覆盖邻卡边缘且不拦截点击，悬停时跟随卡面抬起，叠放时仍能看到侧边提示。沿用旧版已关闭星光装饰的偏好时，场边扫光消失，操作提示仍保留，见 `test_decorationLeavesActionSignalsVisible`。

用 `test_handChainHover` 检查发动中的手牌。鼠标停在连锁环号正中或上沿外侧时，手牌只抬起一次。环号移到指针下时保持抬起和白边，点击仍选中本卡，移出手牌后复位。用 `test_handLiftKeepsLowerEdgeClickable` 另查抬起前的底边仍能点击。

`DuelSession::visualEvents` 中的 `duration` 控制播放长度，实战消息默认等待该时长加上 `delay`。原地的 `localCue` 使用 `hold=0`，不占用卡片的移动状态，也不抑制操作提示。录像仍按所选倍速缩放时长与错峰间隔。特殊召唤的局部光纹按可见卡片的类型选择，不能据此推断实际召唤手续或怪兽在卡组中的地位。

星光从卡图朝向底栏的下沿出发。场上发动按投影和表示形式定位，双方墓地发动从场地上对应墓地牌堆的下沿偏外侧起飞。除外区与额外卡组按实体堆位置定位。手牌发动保留中央展示，星光从实际手牌下沿出发。对方未公开手牌及找不到可见实例的中央展示改用大图下沿，普通展示不会生成连锁。星光沿左右外侧向下收弧，中间位置近似直落，抵达底栏时才显出本环。`ChainStrip` 按连锁编号和卡片实例匹配，未找到可见起点时保留底栏自身的入场动效。快速处理完毕的连锁仅保留不可交互的收尾画面，新组连锁与录像跳转会清除旧轨迹。轨迹不进入飞牌队列，不占用操作和录像的等待时间。`test_zGraveChainTrace` 检查同名墓地卡、手牌发动、落点与连锁按钮，`test_chainTrailBendsOutwardAndSurvivesFastResolution` 检查两侧方向和即时处理，`test_activationTrailTracksItsLinkAndResets` 检查后续环入列时的重排、录像倍速和重置。

结束阶段等时点的效果提示、卡片提示和回合计数也会显示中央大图。用 `TimedInput::test_effectDisplayStaysCentered` 在读牌时暂停，送入下一次询问或另一张大图。检查原图仍在牌桌中央、大小不变，退场后才接续。结束阶段用例同时模拟我方扣时，主要阶段用例不发计时包。

手牌发动时，已公开的实例在手牌行抬起。练习和联机中，双方手牌发动大图统一为 400 毫秒，其他普通中央大图仍为 650 毫秒。保持原位播完、退场并交帧后，再展示另一张手牌或弹出询问。场上原地光效仍可和操作并行。用 `test_zHandActivationFinishesBeforeInput` 检查选择展示卡、普通询问与连续发动。

在 `MSG_CHAINING` 到 `MSG_CHAINED` 之间，发动方重复公开发动卡自身时不重播。单独展示另一张手牌时，从卡面在中央停稳开始计时，双方均停留 400 毫秒。飞入和收回另计，我方已知牌各用 70 毫秒，其他牌各用 110 毫秒。观战和原速回放仍用 680 毫秒。只有发动卡入链，回手后的连锁询问列出两张卡名，原手牌按实例亮框。洗牌或离区后只保留展示的名字，推测位置不亮框。用 `activationRevealUsesInstancesAndDeclarationWindow` 和 `test_zHandActivationAndReveal` 检查同名实例、洗手、录像倍速和翻面。

收到我方计时包仍立即确认，计时照常进行。展示另一张手牌时，即使我方已扣时，也须等这张牌完整回手并交帧后再推进场面和询问。聊天与计时确认不排队。普通操作保留提前放行，手动确认公开卡仍须点选。用 `TimedInput::test_revealBeforeChain` 暂停发动和回手动画，核对双方正常播放、发动中扣时与展示中扣时。用 `ownClockPreemptsQueuedAnimations` 验证抽牌等普通动画不延迟操作。

联机单张飞牌持续 167 毫秒，通常等 50 毫秒。一次抽多张错开 36 毫秒，累计错开至多 240 毫秒，整组等待至多 200 毫秒。洗主卡组动画 240 毫秒，不单独阻塞。

抽卡、准备、主要阶段 1、战斗、主要阶段 2、结束统一使用小号光带，中文阶段名下方显示英文。每段含入场和淡出共 400 毫秒，录像按播放倍速缩放。联机和练习以实际退场交帧为准，即使服务器已经开始扣时，也要逐段播完再接续动作或询问。计时确认和聊天不受影响。伤害步骤和伤害计算不重复播报。用 `phasePrecedesQuickResponse`、`TimedInput::test_answerDuringPresentation` 和 `test_duelBannerFollowsDock` 检查。

练习和联机中，同一效果的对象按消息顺序逐张展示。场上每张 400 毫秒，洋红边框亮起，四角向内收拢后淡回静态关联框。卡面、底色和攻守保持不变。墓地和除外区每张从原牌堆移出 80 毫秒，停稳 400 毫秒，再用 80 毫秒收回。跨区域也等上一张收回再显示下一张，里侧和推测的卡不显示正面。最后一张播完并交帧后再出询问，扣时也不提前。用 `targetsFollowMessageOrderAcrossZones`、`test_targetFlashByLocation`、`test_stationaryFieldHint`、`TimedInput::test_revealBeforeChain` 和 `TimedInput::test_sequentialTargetsAndResults` 核对。

练习和联机中，双方翻开主卡组顶多张牌后，最后一张翻正再计时。2–3 张停留 400 毫秒，4–5 张 500 毫秒，6 张以上 600 毫秒。扣时不截断翻面、读牌和收回。联机选卡或排序的候选与这批牌匹配时，直接在原位翻正供点选。不同实例的同名卡不能误接，匿名序号按卡号逐张消耗。回放与观战保留原有 650 毫秒读牌时间。用 `tableResultReadingTimes`、`TimedInput::test_cardChoicePurpose` 和 `TimedInput::test_answerDuringPresentation` 核对。

普通公开的单张牌顶、手牌和盖卡翻正后停稳 400 毫秒，翻面和收回另计。同批手牌并排公开，已知的我方手牌仍只在原位提示。用 `TimedInput::test_protectedReads` 模拟读牌时开始扣时、同卡立刻送墓、无关询问和连续结算。单独检查最后一张翻正到收回之间的时间，不能只检查动画总长。

LP 从当前读数滚动 240 毫秒，联机等待 100 毫秒，变化量多留 1.3 秒。350 毫秒内同一方同类连续变化可以合计，换人、支付与伤害切换、其他演出或询问会中断合计。同侧不能合计的下一笔等当前变化量显示满 400 毫秒，另一侧的变化和询问可并行。逐笔结算和记录不变。用 `test_continuousLifeRoll` 和 `TimedInput::test_protectedReads` 核对。

联机和练习的「决斗开始」入场 100 毫秒、停稳 400 毫秒、淡出 180 毫秒。联机发起手牌可与横幅同时进行，首阶段和询问等横幅退场并交帧。用 `test_openingThroughDealAndFirstPhase` 和 `test_startRibbonSharesDealOnly` 检查。回合数和归属保留在场边。

随机选中由卡片脚本的 `Group:RandomSelect` 触发，例如「元素英雄 水波新宇侠」随机破坏对方手牌。`MSG_ADD_COUNTER` 和 `MSG_REMOVE_COUNTER` 是另一类消息，例如「魔导战士 破坏者」放置和移除魔力指示物。实战两类提示都只在卡片边缘亮一次冰蓝双描边，持续 220 毫秒，内外两层均为透明填充。随机选中的多张牌同时亮起，交帧后才移动。指示物数量立即更新，同卡后续加减或离场等蓝边亮完。场上无效光效同样在离场前播完 240 毫秒，其他格子的移动可并行。连续区域提示各保留 360 毫秒，连锁逐环处理各保留 110 毫秒。用 `test_openingThroughDealAndFirstPhase` 和 `test_onlyCurrentChainSourceHasBlueRim` 核对。

同一次投出的硬币或骰子按原顺序并排显示，重复的结果也保留。连续投掷按次播放，每次停稳 400 毫秒。骰子用 300 毫秒落定，再在停稳后淡出 80 毫秒。投币结果和对方的短选择结果各自入场 100 毫秒、停稳 400 毫秒、淡出 180 毫秒。选择文本含「已选择：」超过 22 字时停稳 600 毫秒，入场和退场不变。停留从最后一颗落定或文字完全亮起的帧算起，跨帧差额从淡出段补足。

练习和联机时，当前结果完整退场再播下一条，最后一条结束并交帧后再出询问。投币、选择、掷骰及卡片效果猜拳均留在中央。即使已扣时也不截短演出，计时照常。用 `TimedInput::test_answerDuringPresentation` 和 `TimedInput::test_sequentialTargetsAndResults` 逐条暂停，确认期间不提前换结果或出现询问。

跨区移卡为 167 毫秒。普通手牌确认区分已展示的我方手牌和需要向玩家展示的牌面。前者在手牌行按实例短暂亮起，无需再等待。后者保留展示时间，同批手牌同时展示。用 `handConfirmationDoesNotBlockOwnRevealedCard`、`test_handPulseDoesNotHideOrBlock`、`test_strikeFollowsCurveToTarget` 检查时序和攻击落点。

录像双方手牌使用与实战我方相同的正面展示和洗牌动效。收到 `MSG_SHUFFLE_HAND` 时只平移换位的已知卡图，未知卡仍显示卡背。手牌正面展示不改写 `publicHand` 或公开卡片列表。用 `replayHandsReorderFaceUpFromEitherView`、`liveOpponentHandStillShufflesConcealed` 和 `checkOwnHandShuffle` 检查洗牌。用 `test_zzzReplayHandsStayVisible` 核对抽牌、盖放、切换视角和悬停详情，对照 `replay-hands-0.png` 和 `replay-hands-1.png`。

左下角时点按最小字号的实际字宽判断是否换行。用 `test_timingClockKeepsSingleLinePosition` 对比「即将结束主要阶段」和「结束阶段中」的垂直位置，并检查长事件仍能换行。

离屏检查时可配合 `YGO_TEST_CAPTURE_DIR` 运行 `test_preparationAndCustomOpening`，核对合盖、开盒与 60 张主卡组投影。用 `test_tableCueLeavesCardInteractive`、`test_shuffleKeepsWholePileThickness` 和 `test_chainNumbersScaleAndSeparate` 检查原地动作、切牌分层和长连锁回看。界面用例以外，`fieldCuesAndTargetsScaleWithReplay` 覆盖录像中的局部光纹、多目标和连锁处理时长。

## 首次打开、查卡和对局响应

- 分开记录卡库加载、首页选中牌表、首次打开卡组列表和再次打开。用隔离的测试库，分别测试有上次选择和没有上次选择。后台准备卡盒时，列表仍核对目录中的变化。首次打开早于准备完成时会同步读取。用 `model/homeDeckMatchesLibraryDuringRefresh`、`model/deckBoxesRefreshOnExternalChanges` 核对排序、同时间的文件、子目录和改名。
- `ui/InteractionWork` 在客户端界面中检查查卡结果增减时首行复用、隐藏的组卡卡文不重排、同一实例详情去重和额外卡组候选判断。计时可轮换输入「龙、光、卡、魔、青眼、龙族、融合、效果、攻击、暗」，每次输入间处理事件。区分界面线程同步耗时、下一次交帧和高清图到达。
- 效果次数与独立实例跟随实际状态变化，另测 `practice_ui/DuelEffectUsage::test_lockTracksUseAndReset` 和 `test_multipleUsesOnBoard`。遇到联机等待先核对询问是否已提交、下一条消息何时到达，再对照 DuelFrame。回放跳转在松开时重建到目标步，需按录像长度和跳转位置分开复测。

## 发动流光实验室

在仓库根目录运行 `pwsh -NoProfile -File tools/effect-lab/preview.ps1` 打开独立 Qt Quick 预览窗口。使用开发 SDK 的 qml.exe，支持与 dev.ps1 相同的 QtPath 配置。工具不加载客户端、账号或玩家目录。

点击卡片选择编辑对象，可拖入本地 PNG、JPEG 或 WebP 作为统一背景。四张卡共用进度和播放速度，拖动进度暂停，下一帧按 60 FPS 前进。保存方案只记录选中卡的光效参数，写入 build/effect-lab/presets.ini。选中另一张卡再载入即可复制参数。恢复默认只影响当前卡，不删除保存记录。

光轨与星尘由 Canvas 生成，硬件模式用 MultiEffect 叠加模糊层，软件模式用分层描线近似。加 `-Capture` 会在软件离屏模式检查参数隔离和保存载入，并生成 build/effect-lab/preview.png，使用独立的 check.ini。该检查不覆盖 GPU 渲染。此工具独立于客户端构建与打包。
