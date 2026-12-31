# 对局动画的帧耗时和回归

## 区分等待和慢帧

- 联机先核对对局包、响应与下一条消息的时刻。等对方操作、服务器未回包，或本地仍有询问待答时，不应靠缩短演出或跳过询问追赶。重连成功的场面快照会清理旧飞牌、LP 表现与占位，再处理接续询问。
- 对局窗口按 docs/debugging.md 启用 DuelFrame 诊断。仅在动作期间观察交帧间隔，切换窗口、最小化、静止画面另计。录像还需区分步间计时已到与当前动作已落地。手动单步在忙时先暂停，保留一次预约，期间重复点按合并，定位、切换播放状态或重置取消旧预约。
- 后台比较在 Windows 150% 缩放、隐藏 D3D11 渲染目标上做。每档 3840 × 2160、1920 × 1080 分别记录首次加载、空闲、20 组动作各 3 轮，每轮 40 帧。以 60 Hz 定时，记录每次事件处理、渲染提交以及相邻两次提交结束的间隔。分列 P95、P99、最大间隔、超过 25 和 33.33 毫秒的帧数，以及处理加提交超过 16.67 毫秒的帧数。定时等待会进入间隔，设备显示链路不在这个测量内。
- 同一模型场面、7 张本地合成测试图循环、同一程序，分别加载改前和改后的 QML。对照时保留真实空闲队列，禁用截图读回。动作包括单飞、抽卡、20/40 张错峰、4 倍 40 张、同帧 30 张、20 张交给询问、连续特召和加速、4/12 环、攻击、阶段交接、牌堆打开和跳转、洗牌、掷骰、LP、发动展示和卡组翻开。该对照不含真实网络、物理声卡与显示器，也不衡量 C++ 调度改动。规则及输入另跑 Qt 测试。

## 关键约束

- 首页按空闲预算准备 12 个卡面。对局继续补到 32 个，另准备最多 40 个未绑定实例的飞牌对象，每帧至多补一组。起飞后只回收断开引用的卡面，动作对象销毁；无预热时同步创建。移交可操作卡一次发布，错峰和落地时钟均保持原时序。同批同端点、同翻转及进度才能共用一次空间投影。
- 长墓地与除外区仅实例化视口附近的卡片和需交互的卡。保留原序号和定位。牌桌与录像异步解码小图，进入牌桌异步预热掷骰图集。视频导出保持同步卡图、画布和离线混音。
- 高清卡图落盘不代表已经解码。首页、组卡、详情、飞牌和落地共用 354 × 508 及 `Image.PreserveAspectFit`，填充方式不同也会让 Qt 重读。翻牌沿用起飞时的预读，只取即将公开的正面。对局记录只预热指针下已公开卡片的详情图。切卡、换图源或盖牌必须断开旧正面引用。
- 已安装图源恢复索引或解码期间不画标清、卡框或文字，原有交互和详情卡文仍可用。命中已解码缓存就直接显示。查明无图或解码失败后才显示最终可用的本地图。卡片只读内存中的本地索引。同源整套更新后重查索引，变化的卡图在新图解码前保留原正面，未变化的卡图沿用原纹理。录像视频导出保持原即时绘制路径。
- 每个主窗口按最近使用顺序保留至多 90 张高清图。解码像素按屏幕缩放、每像素 4 字节估算，以 144 MiB 为限。100%、150%、200% 缩放时分别可保留 90、90、52 张。与当前使用的图片共享缓存，不计入额外的界面、驱动和 Qt 自身开销。图源、数据目录或屏幕缩放改变时清空这批引用。
- 实时音频由串行工作线程初始化、播放、释放。待播音效和混音声道分别以 32 为上限。设备不可用时仍可正常对局。离线测试只验证工作线程切换、回退、音量和按帧混音，外设首次启动和听感需另验。

## 持续高亮和高分辨率

- 先保持同一场面，分别让 0、1、5 张卡可发动，再让 19 张可见卡同时高亮做压力对照。最后切到单张发动、攻击和 40 张错峰入墓。每次切换先预热 20 帧，连续计时 120 帧。19 张只用来放大重复绘制的成本。单独记录首帧，持续耗时不包含首次创建画布。
- 以 60 Hz 驱动隐藏的 D3D11 目标，主机硬件记录事件处理到提交结束的时间，另计相邻提交间隔。额外用 Microsoft Basic Render Driver（WARP）测 0、5、19 张，每组 60 帧，逐帧等渲染完成。两种口径只各自做前后对照。软件光栅化不能代表某款核显，真实显示还需核对玩家端 DuelFrame。
- 可发动卡的常亮边和两道光波在创建、尺寸或状态变化时绘制。每拍只改变光波的缩放与透明度。保留两波半周期的间隔及原有扩散距离，手牌与浏览区继续借用置顶层。蓝色发动边框与移动光尾分开，只有光尾随进度重绘。取舍是每张高亮卡多保留一到两张局部画布，移动波纹的描边和亮度会随缩放与合成略有变化。
- 可攻击卡的流光、攻击指向、撞击余光、发动拖尾、选卡虚线、无限泡影电弧和连锁环号共用 `EffectCanvas`。实时画布后台绘制，首次收到 `painted` 前保持透明，动画计时不暂停。导出窗口在创建时设置 `videoRendering`，同步画出首帧。用 `test_effectCanvasFirstFrame`、`test_attackCanvasScheduling` 和 `test_candidateAndColumnCanvasScheduling` 检查两种模式。复核黑块要保留首次合成的帧，不能只看预热后的画面。
- 对局的 binding.webp 只取四周。原图是 2056 × 1496，左右各 42 像素，中央 1972 像素宽区域只取上下各 96 像素。更换素材时确认省略区域 Alpha 全为零。首页实心卡垫不裁切。

## 长局、常驻动效与录像库

- 计时、询问、回放倍速不重发未变的聊天列表。聊天内容或首条偏移变化时必须通知，观战同步时仍使用当前可见视角。对局记录按序号整批追加，只回收复用按序号绑定的行。检查同序号补充内容、旧记录淘汰、拖动中更新和向前回跳。
- 选卡虚线、无限泡影两侧电弧与攻击光效一样，交互时让 Canvas 后台绘制，离线视频导出时同步绘制。检查常驻单列、五列压力场景和多张同时可选。另用 500 行记录逐帧前进一行或往返 230 行，单独量列表刷新，不计入引擎寻址。硬件渲染测到提交为止，WARP 软件渲染若等待 GPU 完成需单独列出。
- 录像库继续输入时缩小已有命中集，退格、换词、切换来源重新筛选。行分组前比较命中的文件序列，避免命中不变时反复创建起手卡图。另查扫描期间追加、更名、删除、同场多局与网站卡组名更新。
- 定向回归增加 ui/AnimationWork::test_historyPublishesOneBatch、ui/QuickClientInteraction::test_zzzReplayChatIgnoresUnrelatedChanges、ui/QuickClientInteraction::test_candidateAndColumnCanvasScheduling 和 model/replayFilterKeepsUnchangedMatches。

## 跨场景复测

- 用临时目录、独立设置和至少一千副牌表启动，首页刚可用就连续打开卡盒、组卡和房间选牌。分开记录请求返回、后台列表就绪、再次打开和单文件更新。后台扫描期间换库、移走文件或另存后，要核对结果所属目录、排序、张数和当前选中项。保存和删除需要立即确定下一副，保留同步确认。缓存命中的目录仍会枚举文件元数据，慢盘和网络盘另测。
- 查卡输入「青眼」「龙」、不存在的数字、英文混合大小写和效果文本。先核对摘要的卡号、名称、原卡、记述和卡文标记，再核对可见行的攻守、图片、预览的引用与异画。滚动前后不应改变选中项。墓地与除外区从最新一张开始，首尾分别在滚动条两端检查，未进入视口的普通卡可尚未创建。
- 进入练习等到主要阶段，收牌返回，连续重复至少十次。记录退出调用和整个过渡的最慢帧，分别统计会话结束、交接、进程私有内存、句柄与画面对象数。首页与对局的尺寸配置在一次正常回程中只交接一次。另验录像退出、联机结算、未完成进场就退出和回程中启动下一局。
- 以 1080p、1440p、2160p 交替跑改前、改后、改后、改前，同场面另做 WARP 对照。分开统计可发动的金色高亮、发动中的蓝色拖尾、30 张同帧起落、40 张错峰和四倍速。拖尾渐变按 257 档复用颜色，实时绘制使用线程画布，视频导出同步完成。飞行卡背按 0.01 弧度共享反光图，离开所有星点受光范围时只保留均匀底光，抬升只改变透明度。固定角度和进度检查星点、亮度、转角与遮挡。
- 任一对照出现反向变化，先比对同批空桌及后台负载，再反转顺序单独重跑，不用整体均值覆盖慢场景。真实显示器、低配机器、声卡与外网延迟需要分别验证。

定向用例包含 model/deckPickerSharesPendingScan、model/detailResolvesOtherCardNames、ui/AnimationWork::test_sharedFlightLight、ui/QuickClientInteraction::test_cardScrollDrag、test_searchWheel、test_consecutiveBannersKeepMarkersVisible 和 practice_ui/PracticeHome 的 test_returnFromReplay、test_returnFromDuel、test_exitPracticeClosesOverlays。

## 可定向复测

使用项目开发入口的 TestFocus，按需组合下列用例。

- ui/QuickClientInteraction::test_waveAnimationReusesPaintedEdges、test_handWaveOverNeighbor、test_extraDeckWavesAndGroupHitArea 验证绘制次数、置顶与点击。ui/AnimationWork::test_trimmedMatSkipsTransparentCenter 验证包边覆盖。
- ui/AnimationWork 的批量投影、交还、预热、窗口连续缩放和卡背复用用例。
- ui/CardLoading 的 test_coldDisk、test_firstVisible、test_preparedProjection 验证首次查盘、等待时逐帧背景和预热后的首帧。test_finalFallback、test_directDecodeFailure 检查缺图、迟到通知和加载失败。
- ui/CardLoading 的 test_stableUpgrade、test_sameCardAndReuse、test_failedUpgrade、test_diskCacheHandoff 用像素比对与隔离 WebP 检查切图。ui/QuickClientInteraction::test_hdAfterSlotRecycling 用唯一卡位连续加载 96 张不同颜色的图，再逐一检查限额内的回看是否立即就绪。
- ui/QuickClientInteraction::test_zzzReplayQueuedStep、test_zzzFastReplayWaitsForVisibleAnimation、test_diceRoll、test_readPileDuringQuestions、test_videoFrameRetiresLandedCards。
- practice_ui/PracticeHome::test_zBatchMillFrames、test_realBatchMoves 和 test_openingDrawFollowsTable，另查 deck_reveal_ui、match_session_ui。
- network/reconnectKeepsMatchAndAcceptsOnlyNewPrompt、batchMillKeepsReplayStepsAndOrder、ownClockPreemptsQueuedAnimations、replaySpeedScalesAllPresentations 与 model/audioQueueSwitchesWithoutOpeningDevice、liveSoundVolumeMix。
