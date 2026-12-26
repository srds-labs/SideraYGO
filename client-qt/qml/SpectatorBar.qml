import QtQuick

Item {
    id: bar
    objectName: "spectatorBar"
    required property var session
    readonly property bool live: session.watchLive && !seek.pressed
    readonly property bool ready: session.watchAvailable
    readonly property int length: seek.pressed ? seek.span : session.watchLength
    readonly property int position: seek.pressed ? Math.round(seek.fraction * length) : session.watchPosition
    readonly property real fraction: live ? 1 : Math.min(1, position / Math.max(1, length))
    readonly property int lag: Math.max(0, length-position)
    readonly property color blue: "#9beaff"
    readonly property color mint: "#73f5cf"
    readonly property int turn: seek.pressed
        ? session.watchTurns.filter(step=>step<=position).length : session.info.turn || 0
    component Label: Text {
        color: "#e4f3ff"
        font.family: "Microsoft YaHei UI"
        font.pixelSize: 17
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignHCenter
        height: 36
    }
    Rectangle {
        anchors.fill: parent
        color: "#f30c1b35"
        radius: 14
        border.color: "#698ad1ff"
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
        Item {
            id: track
            visible: bar.ready
            x: bar.width<550 ? 14 : 22; y: 18
            width: parent.width - 2*x
            height: 6
            Rectangle { anchors.fill: parent; radius: 3; color: "#47638e" }
            Rectangle { width: parent.width*bar.fraction; height: 6; radius: 3; color: bar.live ? bar.mint : bar.blue }
            Repeater {
                model: bar.session.watchTurns
                delegate: Rectangle {
                    required property int modelData
                    x: track.width*modelData/Math.max(1,bar.length)
                    visible: x>3 && x<track.width-3
                    y: -1; height: 8; width: 3; color: "#11223e"
                }
            }
            Rectangle { x: track.width*bar.fraction-13; y: -10; width: 26; height: 26; radius: 13; color: "#3672d5ff" }
            Rectangle { x: track.width*bar.fraction-7; y: -4; width: 14; height: 14; radius: 7; color: "#effaff" }
            MouseArea {
                id: seek
                objectName: "watchSeek"
                property int span
                readonly property real fraction: Math.max(0, Math.min(1, (mouseX-10)/track.width))
                x: -10; width: track.width+20; y: -14; height: 32
                cursorShape: Qt.PointingHandCursor
                preventStealing: true
                onPressed: span = bar.session.watchLength
                onReleased: {
                    if (mouseX >= width-14) bar.session.watchLatest()
                    else bar.session.seekWatch(Math.round(span*fraction))
                }
            }
        }
        Item {
            id: actions
            x: track.x; y: bar.ready ? 36 : 9; width: track.width; height: 36
            readonly property bool compact: width<510
            Label {
                visible: !bar.ready
                anchors.left: parent.left
                text: bar.session.inDuel ? "正在观战" : "等待下一局"
                color: "#c4daee"
            }
            Rectangle {
                id: playback
                x: 42; visible: bar.ready
                width: 36; height: 36; radius: 18
                color: play.containsMouse ? "#e0faff" : bar.blue
                Canvas {
                    anchors.fill: parent
                    readonly property bool playing: bar.session.watchPlaying
                    onPlayingChanged: requestPaint()
                    onPaint: {
                        const c=getContext("2d")
                        c.clearRect(0,0,width,height)
                        c.fillStyle="#132843"
                        if (playing) {
                            c.fillRect(12,10,4,16)
                            c.fillRect(20,10,4,16)
                        } else {
                            c.beginPath()
                            c.moveTo(14,9)
                            c.lineTo(27,18)
                            c.lineTo(14,27)
                            c.closePath()
                            c.fill()
                        }
                    }
                }
                MouseArea {
                    id: play
                    objectName: "watchPlay"
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: bar.session.playWatch(!bar.session.watchPlaying)
                }
            }
            IconAction {
                id: previousStep
                objectName: "watchPrevious"
                width: 36; height: 36; visible: bar.ready
                text: "上一步"; symbol: "chevron"; iconSize: 22
                graphic.rotation: 90
                enabled: bar.position>0
                onClicked: bar.session.seekWatch(bar.position-1)
            }
            IconAction {
                id: nextStep
                objectName: "watchNext"
                x: 84; width: 36; height: 36; visible: bar.ready
                text: "下一步"; symbol: "chevron"; iconSize: 22
                graphic.rotation: -90
                enabled: bar.position<bar.length
                onClicked: bar.session.seekWatch(bar.position+1)
            }
            Row {
                id: readout
                x: actions.compact ? 124 : 136
                visible: bar.ready && x+width+10<indicator.x
                spacing: 18
                Label {
                    font.bold: true
                    text: bar.turn ? "第 " + bar.turn + " 回合" : "开局"
                    visible: actions.width>=646
                }
                Label {
                    text: bar.position + (actions.compact ? "/" : " / ") + bar.length + " 步"
                    color: "#c4daee"; font.pixelSize: 16
                }
            }
            Label {
                anchors.right: indicator.left; anchors.rightMargin: 24
                visible: bar.ready && !bar.live && bar.lag>0 && x>readout.x+readout.width+14
                color: "#9de9ff"; font.pixelSize: 16
                text: "落后 " + bar.lag + " 步"
            }
            Rectangle {
                id: indicator
                visible: bar.ready
                anchors.right: exitRule.left; anchors.rightMargin: actions.compact ? 6 : 16
                width: actions.compact ? 100 : 124; height: 36; radius: 8
                color: bar.live ? "transparent" : back.containsMouse ? "#424ddcbb" : "#244ddcbb"
                Row {
                    anchors.centerIn: parent; spacing: 7
                    Rectangle { width: 9; height: 9; radius: 5; color: bar.mint; anchors.verticalCenter: parent.verticalCenter }
                    Label { text: bar.live ? "直播中" : "回到直播"; font.bold: true; color: bar.mint; font.pixelSize: actions.compact ? 16 : 18 }
                }
                MouseArea {
                    id: back
                    objectName: "watchReturn"
                    anchors.fill: parent
                    enabled: !bar.live
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: bar.session.watchLatest()
                }
            }
            Rectangle {
                id: exitRule
                anchors.right: leave.left; anchors.rightMargin: actions.compact ? 5 : 12
                y: 7; width: 1; height: 22; color: "#597698b9"
            }
            IconAction {
                id: leave
                objectName: "exitSpectator"
                anchors.right: parent.right
                width: caption ? 108 : 38; height: 36
                text: "退出观战"; symbol: "exit-practice"
                caption: !actions.compact; compactCaption: true
                idleInk: "#d9e8f8"; font.pixelSize: 17; iconSize: 20
                onClicked: bar.session.leave()
            }
        }
    }
}
