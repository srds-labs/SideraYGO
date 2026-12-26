import QtQuick

// 同一张牌桌切换布局。只保留即将退场的画面，协议会话和后续消息照常推进。
Item {
    id: transition
    readonly property var nextScene: client.scene
    property var displayedScene: ({})
    property bool hadTable: false
    property bool wasReplay: false
    property bool collected: false
    // 房间等待阶段沿用首页镜头，收到第一局场面后才开始收起投影。
    property bool staged: false
    property real entryProgress: 1
    property real progress: 1
    readonly property bool returning: progress < 1
    readonly property bool entering: !returning && entryProgress < 1
    readonly property bool moving: entering || returning
    // 镜头、卡盒、投影和侧栏共用同一个位置，回程只改变方向。
    readonly property real position: returning ? 1 - progress : entryProgress
    readonly property bool departing: returning && position >= 0.27
    readonly property bool retracting: entering && position < 0.27
    readonly property real header: 1 - ease(0, 0.24)
    readonly property real pack: ease(0, 0.27)
    readonly property real tuck: ease(0.14, 0.49)
    readonly property real camera: ease(0.28, 0.91)
    readonly property real panels: ease(0.48, 0.96)
    readonly property real hands: ease(0.63, 1)
    readonly property int duration: 800

    function ease(start, end) {
        const t = Math.max(0, Math.min(1, (position - start) / (end - start)))
        return t * t * (3 - 2 * t)
    }
    function finishEntry() {
        entry.stop()
        entryProgress = 1
    }
    function finishPractice() {
        // 只有主动收牌后才回到首页，切换到组卡等操作不额外播放回程。
        collected = true
        hadTable = true
        client.engine.stopPractice()
    }
    onRetractingChanged: if (!retracting && !departing) displayedScene = nextScene
    onNextSceneChanged: {
        const session = client.session
        if (session.active || session.resultPending) {
            // 新对局可以直接替换未播完的首页过渡。跳步、切换视角仍在原会话里。
            if (departing) staged = false
            if (returning) {
                timeline.stop()
                progress = 1
            }
            collected = false
            wasReplay = session.replayMode
            if (staged && (session.practiceMode || wasReplay || session.inDuel || session.arenaSpectator)) {
                entry.duration = Math.round(duration / (wasReplay ? session.replaySpeed : 1))
                entryProgress = 0
                staged = false
                entry.restart()
            }
            hadTable = !session.practiceMode && (wasReplay || session.inDuel || session.arenaSpectator || hadTable)
        } else {
            staged = client.homeMode
            if (hadTable && staged && !returning) {
                // 练习已收牌，直接使用空桌。录像和联机保留离场前的画面直到交接。
                if (collected) displayedScene = nextScene
                timeline.duration = Math.round(duration * entryProgress)
                progress = 1 - entryProgress
                if (returning) timeline.restart()
            }
            hadTable = false
            if (entryProgress < 1) finishEntry()
        }
        if (!departing && !retracting && !(staged && session.active && !session.inLobby)) displayedScene = nextScene
    }
    onDepartingChanged: if (!departing) displayedScene = nextScene
    NumberAnimation {
        id: timeline
        objectName: "homeReturnTimeline"
        target: transition; property: "progress"; to: 1
    }
    NumberAnimation {
        id: entry
        objectName: "homeEntryTimeline"
        target: transition; property: "entryProgress"; from: 0; to: 1
    }
}
