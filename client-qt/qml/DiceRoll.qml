import QtQuick

Item {
    id: roll
    objectName: "diceRoll"
    required property var event
    readonly property string motion: "dice"
    readonly property bool opponent: event.player === 1
    readonly property real edge: event.values.length > 3 ? 58 : 68
    readonly property real spacing: edge * 1.55
    property real progress: 0
    // 最后一颗真正落定后才起算，避免把跨帧的时间算进读数段。
    readonly property bool settled: !!event.settle && progress*event.duration>=event.settle
    property double fadeAfter: 0
    onSettledChanged: fadeAfter=settled ? Date.now()+event.duration-event.settle-80 : 0
    signal finished()
    width: spacing * event.values.length
    height: edge * 2.8
    opacity: settled && progress<1 && Date.now()<fadeAfter ? 1
        : Math.min(1, progress * 14, (1 - progress) * (event.settle ? event.duration/80 : 9))

    NumberAnimation on progress {
        objectName: "diceTimeline"
        from: 0; to: 1; duration: roll.event.duration
        onFinished: roll.finished()
    }
    Repeater {
        model: roll.event.values
        delegate: Item {
            id: die
            required property int index
            required property int modelData
            objectName: "die-" + index
            width: roll.edge; height: width
            // 各骰略微错开落地。三段抛物线的滞空时间随回弹高度递减。
            readonly property real offset: index * 0.019
            readonly property real travel: roll.event.settle
                ? roll.event.settle / roll.event.duration - (roll.event.values.length-1)*0.019 : 0.46
            readonly property real t: Math.min(1, Math.max(0, (roll.progress - offset) / travel))
            function arc(u) { return 4 * u * (1 - u) }
            readonly property real lift: t < 0.6 ? arc(t / 0.6)
                : t < 0.87 ? 0.20 * arc((t - 0.6) / 0.27) : 0.047 * arc((t - 0.87) / 0.13)
            readonly property real spin: (1 - t) * (1 - 0.62 * t)
            x: (index + 0.5) * roll.spacing - width / 2 - spin * width * 0.9
            y: (roll.height - height) / 2

            Canvas {
                width: die.width * 4; height: die.width
                anchors.centerIn: parent
                anchors.verticalCenterOffset: die.width * 0.52
                scale: 0.5
                opacity: 0.9 - die.lift * 0.48
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.reset()
                    ctx.translate(width / 2, height / 2)
                    ctx.scale(die.width * 1.75, die.width * 0.44)
                    const shadow = ctx.createRadialGradient(0,0,0,0,0,1)
                    shadow.addColorStop(0, "#010617")
                    shadow.addColorStop(1, "transparent")
                    ctx.fillStyle = shadow
                    ctx.fillRect(-1,-1,2,2)
                }
            }
            // 直接按弹跳进度选帧，倍速回放与导出跳帧时也停在同一点数。
            Item {
                id: view
                width: die.width * 1.6; height: width
                anchors.centerIn: parent
                anchors.verticalCenterOffset: -die.lift * die.width * 0.61
                clip: true
                Image {
                    objectName: "dieFaces"
                    asynchronous: !Window.window?.videoRendering
                    readonly property int columns: 6
                    readonly property int rows: 5
                    readonly property int frame: Math.round(die.t * (columns * rows - 1))
                    source: "art/dice/" + (roll.opponent ? "red-" : "blue-") + die.modelData + ".webp"
                    width: view.width * columns; height: view.height * rows
                    x: -(frame % columns) * view.width
                    y: -Math.floor(frame / columns) * view.height
                    mipmap: true
                }
            }
        }
    }
}
