# Sidera 内置 MCP 0.4

Windows x64 运行包直接提供 MCP stdio 服务，无需安装 Python。保留完整运行包及资源目录。首次使用前正常打开一次客户端，完成资源安装。

## 连接已打开的窗口

1. 启动 SideraYGO.exe，在「设置 → 辅助功能」开启「允许本地 AI 助手连接」。默认关闭，手动调整后会保存。也可在启动游戏时加 `--allow-mcp` 仅为本次启动开启。
2. 根据安装方式选择下方的附加配置。先打开游戏，再启动或重新连接 MCP 服务。服务只连接同版本、同一安装位置的窗口，不会另开游戏。
3. 调用 sidera_status。如果 practice 为 false 且窗口空闲，可用 sidera_decks 和 sidera_start 开局。已有练习时，用返回的 sessionId 调用 sidera_state 核对局面。
4. 进入已有练习、重新连接或玩家手动答题后，控制权归玩家。玩家要求助手接手时，使用 sidera_practice，传入 op 为 resume、当前 sessionId、expectedSeq 为最新 seq、唯一 commandId。若返回 STALE_DECISION，先重新读局面。用 release 交还玩家，stop 会结束练习。
5. 关闭开关或断开 MCP 后，游戏窗口和练习保留。重新连接时旧 sessionId 失效。每次连接单独记录命令去重信息。

开启后，本机同用户能运行该游戏程序的应用可以通过它访问牌库和练习。仅允许一个连接，MCP 不监听 TCP 端口。只在信任本地应用时开启。

### 从 Build 28 或更早版本在线升级

在线更新保留旧启动器，它不会把标准输入输出交给游戏。用下面的配置，只改 `SIDERA_HOME` 为本机安装目录。它也适用于新装版本。Windows PowerShell 只负责读取当前版本、启动原生程序和等待退出，无需安装脚本或更改执行策略。连接期间更新游戏后，请重开游戏并重新连接。

```json
{
  "mcpServers": {
    "sidera": {
      "command": "C:/Windows/System32/WindowsPowerShell/v1.0/powershell.exe",
      "env": {"SIDERA_HOME": "C:/Games/SideraYGO"},
      "args": [
        "-NoProfile", "-NonInteractive", "-Command",
        "$ErrorActionPreference='Stop'; $h=$env:SIDERA_HOME; if($h -notmatch '^[a-z]:[/\\\\]'){exit 2}; $d=$h+'/build/sideraygo-portable'; $f=$d+'/current.txt'; foreach($i in $h,($h+'/build'),$d,$f){if([IO.File]::GetAttributes($i) -band [IO.FileAttributes]::ReparsePoint){exit 2}}; $v=[IO.File]::ReadAllText($f); if($v -cnotmatch '\\A[0-9a-f]{32}(?:\\r?\\n)?\\z'){exit 2}; $r=$d+'/versions/'+$v.TrimEnd(); $e=$r+'/SideraYGO.exe'; foreach($i in ($d+'/versions'),$r,$e){if([IO.File]::GetAttributes($i) -band [IO.FileAttributes]::ReparsePoint){exit 2}}; $p=[Diagnostics.ProcessStartInfo]::new($e,'--mcp --attach'); $p.UseShellExecute=$false; $p.WorkingDirectory=$r; $s=[Diagnostics.Process]::Start($p); $s.WaitForExit(); exit $s.ExitCode"
      ]
    }
  }
}
```

要使用独立实例，把上方的 `--mcp --attach` 换为 `--mcp`，需要显示窗口时用 `--mcp --show`。不要把某个 `versions` 子目录固定在配置中，后续更新会清理旧版本。

### 新版完整安装包或本地 Package

将 command 改为本机启动器的绝对路径，保留现有配置中的其他服务。下例使用附加模式。

```json
{
  "mcpServers": {
    "sidera": {
      "command": "C:/Games/SideraYGO/SideraYGO.exe",
      "args": ["--mcp", "--attach"]
    }
  }
}
```

使用 TOML 配置时可添加以下段落。

```toml
[mcp_servers.sidera]
command = 'C:/Games/SideraYGO/SideraYGO.exe'
args = ['--mcp', '--attach']
```

## 自定义联机对战

普通窗口在「设置 → 辅助功能」中打开本地 AI 连接后，再打开「允许 AI 操作自定义联机房间」。第二项只对本次运行有效。也可用 `SideraYGO.exe --allow-mcp --allow-room-mcp` 启动游戏。MCP 端依然使用 `--mcp --attach`。关闭联机开关会交还控制权并保留游戏。原生独立模式 `--mcp` 和 `--mcp --show` 直接支持自定义联机。旧 Python 服务只支持练习。

1. 调用 sidera_status 确认 networkEnabled 为 true。所有写入均需唯一 commandId。同一连接内重发相同请求时复用原 commandId。入房和建房后的写入还需 sessionId 和 expectedSeq，取自最新状态的 sessionId 和 seq。
2. sidera_join 传入 address、port、nickname，可选 password、version（默认 0x1362，传十进制整数）。sidera_create 在已有的 YGOPro 服务端建房，另需 roomName，可选 match、startLP、timeLimit，默认单局、8000 LP、180 秒。此工具不会启动服务端。请只连接可信的自定义服务器。
3. sidera_room 读取房间、座位、准备情况、计时和比分。等到 phase 为 lobby 且自己已有玩家座位，再用 sidera_ready 传入 sidera_decks 返回的 deckId。取消准备传 ready=false。服务端回报双方 ready 后，由房主调用 sidera_start_duel。
4. sidera_state 和 sidera_wait 沿用练习接口。decision 时用 sidera_act 回答猜拳、选先后攻、出牌和连锁。waiting 表示等待对方或服务器，reconnecting 时暂停出牌。clock 中倒计时变化不会单独改变 seq。STALE_DECISION 表示局面已变化，重新读状态。accepted 表示本地接受操作，还要等服务器返回结果。
5. Match 中 siding 时可用 sidera_side_submit 提交已有 deckId。客户端会校验卡池和张数，服务器确认后进入下一局。room 中的 gameNumber、ownWins、opponentWins、draws 和 winner 提供局数、比分与胜负，winner 为 0 表示己方胜、1 表示对方胜。
6. 玩家在自定义房间中要求助手接手时，先用 sidera_room 读取当前状态，调用 sidera_control 并传 op=resume。交还时用 op=release。自动猜拳保留控制权，玩家手动出拳或选择先后攻时交还玩家。断开附加连接后不会退出游戏，重新连接后使用新 sessionId。
7. sidera_leave 可离开大厅或已结束的房间，不可用来中途投降。独立无界面实例结算后若服务器断开，仍可用当前 sessionId、最新 seq 和新 commandId 调用 sidera_leave 确认结果，也可直接加入或创建下一局。有窗口时保留玩家的结算确认。

目前支持双人自定义对局。未接入 MyCard 竞技匹配、观战控制、双打、聊天或投降。联机中不能撤销、指定起手或重试。

## 启动独立练习实例

- 新版完整安装包或本地 Package 的 command 指向根目录 SideraYGO.exe，args 使用 ["--mcp", "--show"]。去掉 --show 可离屏练习。启动器要求 --mcp 排在第一个参数。旧启动器请使用上面的在线升级配置。
- 服务默认从当前运行包的 resources/user/deck 读取卡组，使用正式版和超先行资源。练习使用临时玩家配置。可用 --data-root 指定独立 YGOPro 数据目录，其下的 deck 用作牌库。
- 独立模式每个连接启动独立实例，关闭连接会退出对应实例。手动回答问题后请检查控制权。
- 客户端原生实现位于 client-qt/src/native_mcp.h 和 practice_pipe.h，工具定义由 mcp_tools.inc 编译进客户端。保留 --agent-pipe 供旧版 Python 服务使用。

## 开发测试

Windows 运行包生成后，运行 `python -B -m unittest discover -s tests -p "mcp_test.py"`。日常完整 CI 和两种发行流程用 `python -B tests/package_regressions.py` 执行 Python 全发现，发行时另传本轮生成的版本号。缺包、版本不符或 MCP 跳过都会阻止交付。它们使用 Python 标准库、临时卡库、模拟房间和真实客户端，不需要玩家卡组或 MCP SDK。

以下扩展测试使用 `build/dev-data` 的卡库和脚本。在仓库根目录运行 `python -m pip install --target build/agent-libs -r tools/agent/requirements.txt` 安装 Python 测试依赖。练习用例还需要 `build/dev-data/deck/2027.01/皮呐.ydk`，仓库未附带牌表。

每次测试都通过 `--mcp-profile` 指定临时玩家目录。只读开发用资源和指定的测试牌表，不向日常目录写入文件。附加测试复制运行包，用唯一的程序路径建立独立命名管道，不连接玩家窗口。测试结束后清理自己的目录，包括生成的录像。

- `python -B -X utf8 tools/agent/smoke.py` 验证单人练习。加 `--show` 显示窗口，或加 `--legacy` 测试 Python 服务。
- `python -B -X utf8 tools/agent/summon_smoke.py` 验证丢手特召和保存录像。可加 `--legacy`。
- `python -B -X utf8 tools/agent/network_smoke.py` 启动仅监听 127.0.0.1 的服务器和两个客户端。加 `--match` 测试 1 LP 对局、换备和比分。加 `--attach` 让第一方使用独立测试窗口。
- `python -B -X utf8 tools/agent/attach_smoke.py` 验证独占连接、断线重连、交接和继续出牌。

## 单人练习调用顺序

1. 用 sidera_status 检查连接，sidera_decks 列出卡组，sidera_deck 读取各区密码，sidera_cards 每次查询 1 至 32 张卡。
2. 用 sidera_start 传入 deckId、唯一 commandId，可选 opening 为指定起手的卡片密码数组。
3. 用 sidera_state 读取当前 sessionId 对应的状态。若为 resolving，调用 sidera_wait 等待 seq 更新。若为 manual 或 ended，停止自动出牌。练习分出胜负后会返回 ended 和 winner，仍可在停止前保存录像。
4. 若为 decision，调用 sidera_act，传入 sessionId、expectedSeq、questionId、commandId 和 answer。只使用本次 question.allowed 和 choices 里的选项，例如 `{"type":"pick","ids":["0"]}`。动作被接受后重新读状态，等待结算。
5. sidera_practice 支持 undo、retry_same_deal、stop。撤销和重试后使用返回的新 sessionId。仅在重发同一条命令时复用 commandId，服务进程内缓存最多一万条成功命令。

### 召唤试算和录像

- 引擎试算特召手续时，summonPending 或缺少 mode 的临时请求返回 resolving，question 为 null。继续使用 sidera_wait 等待正式提示，不要重发特殊召唤。
- 在停止练习前，确认 canSaveReplay 为 true，调用 sidera_save_replay。参数为 sessionId、expectedSeq、唯一 commandId 和可选 name。name 仅填文件名，不可传路径。成功时返回 name、path、size。按练习规则自动选择 .yrp 或 .syrp，同名文件不会被覆盖。该工具只保存单人练习。
- 默认原生服务保存到 build/sideraygo-portable/resources/user/replay，旧版 server.py 保存到 build/dev-data/replay。使用自定义 --data-root 时保存在指定目录的 replay 下。

当前实现覆盖了设计稿中的基本练习流程。已验证皮呐指定起手和随机起手的离屏与窗口模式。复杂选择和完整对局尚未逐一测试。
