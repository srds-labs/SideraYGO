import QtQuick
import "OpeningArt.js" as Art

Item {
    id: panel
    required property var session
    readonly property var request: session.request
    readonly property bool picking: request.mode === "rps" && (request.message === 0 || request.message === 132)
    readonly property bool ordering: request.mode === "turnOrder" && request.message === 0
    readonly property bool handlesRequest: picking || ordering
    property var result: null
    property var effectResult: null
    property bool effectPending: false
    readonly property real rate: result?.playbackRate || 1
    property int submitted: 0
    property int leavingChoice: -1
    readonly property bool tie: !!result && result.own === result.opponent
    readonly property bool won: !!result && (result.own-result.opponent+3)%3 === 1
    // 卡片效果是否重猜由下一条请求决定。录像与观战只显示双方手势。
    readonly property bool showHands: picking || submitted !== 0 || (tie && !effectResult && !session.observer && !ordering)
    readonly property string outcome: submitted ? "等待对方出拳"
        : !result ? (ordering || leavingChoice >= 0 ? "选择先后攻" : "请选择出拳")
        : tie ? "平局" : session.observer ? (won ? "左方胜" : "右方胜") : won ? "猜拳胜利" : "对方胜利"
    width: 584; height: 276
    visible: handlesRequest || submitted !== 0 || !!result || leavingChoice >= 0

    function reset() {
        exitMotion.stop()
        clash.stop()
        launch.stop()
        leavingChoice = -1
        effectPending = false
        result = null
        submitted = 0
        captionOpacity = 1
        pulse = 0
        depart = 0
    }
    function reveal(event) {
        reset()
        result = event
        clash.restart()
    }
    onEffectResultChanged: {
        if (effectResult) reveal(effectResult)
        else if (result?.kind === "rps") reset()
    }
    function choose(serial, index, automatic = false) {
        if (!handlesRequest || serial !== request.serial) return
        const hand = picking ? index + 1 : 0
        const effect = request.message === 132
        if (!(automatic ? session.answerAutomaticRps(serial, index) : session.answer(serial, [index]))) return
        if (hand) {
            reset()
            effectPending = effect
            submitted = hand
            launch.restart()
        } else {
            leavingChoice = index
            exitMotion.restart()
        }
    }
    // 等本次请求解析完再提交。平局时先展示碰拳，只有新请求才能触发重猜。
    readonly property int autoSerial: picking && client.autoRps && !session.observer && !session.replayMode
                                      && !clash.running ? request.serial : -1
    onAutoSerialChanged: if (autoSerial >= 0) Qt.callLater(autoChoose, autoSerial)
    function autoChoose(serial) {
        if (serial === autoSerial) choose(serial, Math.floor(Math.random() * 3), true)
    }
    onHandlesRequestChanged: if (handlesRequest) {
        if (leavingChoice >= 0 || submitted) reset()
        if (!picking || !client.autoRps) client.playUiSound("question")
    }
    Connections {
        target: panel.session
        function onChanged() {
            if (!panel.visible || (panel.effectResult && !panel.effectPending)) return
            if (panel.effectPending) {
                if (!panel.session.inDuel || panel.session.info.finished || panel.request.serial !== undefined
                    || panel.session.reconnecting || (panel.session.canReconnect && !panel.session.joined)) panel.reset()
            } else if (!panel.session.inDuel || panel.session.info.gameNumber > 0 && !panel.ordering) panel.reset()
        }
    }

    // 重猜复用原来的三张牌。上一组退场时，下一组已能接收当前请求的点击。
    Repeater {
        model: 5
        OpeningCard {
            shown: order ? panel.ordering : panel.showHands
            enabled: order ? panel.ordering : panel.picking
            serial: panel.request.serial ?? -1
            submitted: panel.submitted
            leavingChoice: panel.leavingChoice
            onChosen: (serial, option) => panel.choose(serial, option)
        }
    }
    property real depart: 0
    property real flight: 0
    property real collide: 0
    property real captionOpacity: 1
    property real pulse: 0
    NumberAnimation {
        id: exitMotion
        target: panel; property: "depart"; from: 0; to: 1
        duration: 180; easing.type: Easing.InOutQuad
        onFinished: panel.reset()
    }
    NumberAnimation {
        id: launch
        target: panel; property: "flight"; from: 0; to: 1
        duration: 140; easing.type: Easing.OutCubic
    }
    SequentialAnimation {
        id: clash
        PropertyAction { target: panel; property: "captionOpacity"; value: 0 }
        NumberAnimation { target: panel; property: "collide"; from: 0; to: 1; duration: Math.round(116/panel.rate); easing.type: Easing.InQuad }
        ParallelAnimation {
            NumberAnimation { target: panel; property: "captionOpacity"; to: 1; duration: Math.round(83/panel.rate) }
            NumberAnimation { target: panel; property: "collide"; to: 0; duration: Math.round(233/panel.rate); easing.type: Easing.OutBack; easing.overshoot: 1.4 }
            NumberAnimation { target: panel; property: "pulse"; from: 1; to: 0; duration: Math.round(250/panel.rate); easing.type: Easing.OutCubic }
        }
    }

    Rectangle {
        id: strip
        objectName: "gestureResult"
        x: 130; y: panel.effectResult && !panel.handlesRequest ? (panel.height-height)/2 : 17; z: 10
        width: 324; height: 48; radius: 24
        color: "#e0102036"
        opacity: 1-panel.depart
        Text {
            id: caption
            anchors.centerIn: parent
            text: panel.outcome
            font.pixelSize: panel.submitted ? 17 : 20
            font.weight: panel.submitted ? Font.Normal : Font.DemiBold
            opacity: panel.submitted ? Math.max(0, (panel.flight-.85)/.15)
                     : panel.captionOpacity
            scale: 1+panel.pulse*.16
            color: !panel.result ? "#e0f1ff" : panel.tie || panel.won ? "#f7dca5" : "#ffadc1"
        }
        Repeater {
            model: 2
            delegate: Image {
                id: hand
                required property int index
                readonly property bool mine: index === 0
                readonly property int sign: mine ? -1 : 1
                readonly property int move: panel.result ? (mine ? panel.result.own : panel.result.opponent)
                                                        : mine ? panel.submitted : 0
                readonly property bool winner: !!panel.result && !panel.tie && panel.won === mine
                readonly property real recoil: panel.tie ? 0 : (winner ? -9 : 20)*panel.pulse
                readonly property real startX: 162+(panel.submitted-2)*127
                objectName: "openingHand-"+index
                visible: move !== 0
                width: 46; height: 46
                x: (panel.submitted ? startX+(54-startX)*panel.flight
                                    : 162+sign*(108-88*panel.collide+recoil))-width/2
                y: 24-height/2 + (panel.submitted ? 95*(1-panel.flight)-Math.sin(panel.flight*Math.PI)*27 : 0)
                source: Art.gesture(move, winner ? "#ffde94" : mine ? "#a0e6ff" : "#ffadc1")
                sourceSize: Qt.size(164,164)
                opacity: panel.submitted ? Math.min(1,panel.flight*2) : 1
                mirror: !mine
                rotation: -sign*(panel.submitted ? panel.flight*78 : 78-recoil)
                scale: panel.submitted ? 1.15-.37*panel.flight : .78+.35*panel.collide+.23*panel.pulse+(winner ? .13 : 0)
                mipmap: true
            }
        }
        Item {
            anchors.centerIn: parent
            visible: panel.pulse > 0
            opacity: panel.pulse
            Rectangle {
                x: -91; y: -1; width: 182; height: 2
                scale: 1.25-.58*panel.pulse
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: .5; color: "#f5ffff" }
                    GradientStop { position: 1; color: "transparent" }
                }
            }
            Repeater {
                model: 10
                Rectangle {
                    required property int index
                    rotation: 36*index+14
                    x: (1-panel.pulse)*76*Math.cos(rotation*Math.PI/180)
                    y: (1-panel.pulse)*34*Math.sin(rotation*Math.PI/180)
                    width: (index%2===0 ? 24 : 15)*panel.pulse; height: 2
                    color: panel.won ? "#ffdf9c" : index%2 ? "#ffbbcd" : "#c7f6ff"
                    transformOrigin: Item.Left
                }
            }
        }
    }
}
