# 对局动画的帧耗时和回归

## 区分等待和慢帧

- 联机先核对对局包、响应与下一条消息的时刻。等对方操作、服务器未回包，或本地仍有询问待答时，不应靠缩短演出或跳过询问追赶。重连成功的场面快照会清理旧飞牌、LP 表现与占位，再处理接续询问。
- 对局窗口按 docs/debugging.md 启用 DuelFrame 诊断。仅在动作期间观察交帧间隔，切换窗口、最小化、静止画面另计。录像还需区分步间计时已到与当前动作已落地。手动单步在忙时先暂停，保留一次预约，期间重复点按合并，定位、切换播放状态或重置取消旧预约。
- 后台比较在 Windows 150% 缩放、隐藏 D3D11 渲染目标上做。每档 3840 × 2160、1920 × 1080 分别记录首次加载、空闲、20 组动作各 3 轮，每轮 40 帧。以 60 Hz 定时，记录每次事件处理、渲染提交以及相邻两次提交结束的间隔。分列 P95、P99、最大间隔、超过 25 和 33.33 毫秒的帧数，以及处理加提交超过 16.67 毫秒的帧数。定时等待会进入间隔，设备显示链路不在这个测量内。
- 同一模型场面、7 张本地合成测试图循环、同一程序，分别加载改前和改后的 QML。对照时保留真实空闲队列，禁用截图读回。动作包括单飞、抽卡、20/40 张错峰、4 倍 40 张、同帧 30 张、20 张交给询问、连续特召和加速、4/12 环、攻击、阶段交接、牌堆打开和跳转、洗牌、掷骰、LP、发动展示和卡组翻开。该对照不含真实网络、物理声卡与显示器，也不衡量 C++ 调度改动。规则及输入另跑 Qt 测试。

## 关键约束

- 首页按空闲预算准备 12 个卡面。对局继续补到 32 个，另准备最多 40 个未绑定实例的飞牌对象，每帧至多补一组。起飞后只回收断开引用的卡面，动作对象销毁；无预热时同步创建。移交可操作卡一次发布，错峰和落地时钟均保持原时序。同批同端点、同翻转及进度才能共用一次空间投影。
- 长墓地与除外区仅实例化视口附近的卡片和需交互的卡。保留原序号和定位。牌桌与录像异步解码小图，进入牌桌异步预热掷骰图集。视频导出保持同步卡图、画布和离线混音。
- 高清卡图落盘不代表已经解码。首页、组卡、详情、飞牌和落地共用 354 × 508 及 `Image.PreserveAspectFit`，填充方式不同也会让 Qt 重读。切换到同卡的高清图时保留已解码的当前卡面，成功才替换。切卡、换图源或盖牌必须断开旧正面引用。
- 每个主窗口按最近使用顺序保留至多 90 张高清图。解码像素按屏幕缩放、每像素 4 字节估算，以 144 MiB 为限。100%、150%、200% 缩放时分别可保留 90、90、52 张。与当前使用的图片共享缓存，不计入额外的界面、驱动和 Qt 自身开销。图源、数据目录或屏幕缩放改变时清空这批引用。
- 实时音频由串行工作线程初始化、播放、释放。待播音效和混音声道分别以 32 为上限。设备不可用时仍可正常对局。离线测试只验证工作线程切换、回退、音量和按帧混音，外设首次启动和听感需另验。

## 可定向复测

使用项目开发入口的 TestFocus，按需组合下列用例。

- ui/AnimationWork 的批量投影、交还、预热、窗口连续缩放和卡背复用用例。
- ui/CardLoading 的 test_stableUpgrade、test_sameCardAndReuse、test_failedUpgrade、test_diskCacheHandoff 用像素比对与隔离 WebP 检查切图。ui/QuickClientInteraction::test_hdAfterSlotRecycling 用唯一卡位连续加载 96 张不同颜色的图，再逐一检查限额内的回看是否立即就绪。
- ui/QuickClientInteraction::test_zzzReplayQueuedStep、test_zzzFastReplayWaitsForVisibleAnimation、test_diceRoll、test_readPileDuringQuestions、test_videoFrameRetiresLandedCards。
- practice_ui/PracticeHome::test_zBatchMillFrames、test_realBatchMoves 和 test_openingDrawFollowsTable，另查 deck_reveal_ui、match_session_ui。
- network/reconnectKeepsMatchAndAcceptsOnlyNewPrompt、batchMillKeepsReplayStepsAndOrder、ownClockPreemptsQueuedAnimations、replaySpeedScalesAllPresentations 与 model/audioQueueSwitchesWithoutOpeningDevice、liveSoundVolumeMix。
