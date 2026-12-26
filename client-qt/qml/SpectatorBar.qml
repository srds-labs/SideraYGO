import QtQuick

Item {
    id: bar
    objectName: "spectatorBar"
    required property var session
    readonly property bool live: session.watchLive && !seek.pressed
    readonly property bool expanded: visible && (intro.running || hover.hovered || seek.pressed || play.pressed || back.pressed)
    readonly property int duration: seek.pressed ? seek.span : session.watchDuration
    readonly property int position: seek.pressed ? Math.round(seek.fraction * duration) : session.watchPosition
    readonly property real fraction: live ? 1 : Math.min(1, position / Math.max(1, duration))
    readonly property int lag: Math.max(0, Math.floor((duration-position)/1000))
    readonly property color blue: "#9beaff"
    readonly property color mint: "#73f5cf"
    function time(ms) {
        const s = Math.floor(ms/1000)
        return String(Math.floor(s/60)).padStart(2,"0") + ":" + String(s%60).padStart(2,"0")
    }
    onVisibleChanged: {
        if (visible) intro.restart()
        else intro.stop()
    }
    Timer { id: intro; interval: 1800 }
    HoverHandler { id: hover; blocking: false }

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
        opacity: bar.expanded ? 1 : 0
        enabled: bar.expanded
        Behavior on opacity { NumberAnimation { duration: 140 } }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
        Item {
            id: track
            x: 24; y: 24
            width: parent.width - 2*x
            height: 6
            Rectangle { anchors.fill: parent; radius: 3; color: "#47638e" }
            Rectangle { width: parent.width*bar.fraction; height: 6; radius: 3; color: bar.live ? bar.mint : bar.blue }
            Repeater {
                model: bar.session.watchTurns
                delegate: Rectangle {
                    required property int modelData
                    x: track.width*modelData/Math.max(1,bar.duration)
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
                x: -10; width: track.width+20; y: -15; height: 36
                cursorShape: Qt.PointingHandCursor
                preventStealing: true
                onPressed: span = bar.session.watchDuration
                onReleased: {
                    if (mouseX >= width-14) bar.session.watchLatest()
                    else bar.session.seekWatch(Math.round(span*fraction))
                }
            }
        }
        Item {
            x: track.x; y: 43; width: track.width; height: 38
            Rectangle {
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
            Label {
                x: 48; font.bold: true
                text: "第 " + (bar.session.info.turn || 1) + " 回合"
                visible: parent.width >= 440
            }
            Label {
                x: parent.width >= 440 ? 146 : 48
                text: bar.time(bar.position) + (parent.width >= 340 ? " / "+bar.time(bar.duration) : "")
                color: "#b2ccea"; font.pixelSize: 16
            }
            Label {
                visible: !bar.live && parent.width >= 620
                anchors.right: indicator.left; anchors.rightMargin: 24
                color: "#9de9ff"; font.pixelSize: 16
                text: "落后 " + (bar.lag >= 60 ? Math.floor(bar.lag/60)+" 分 " : "") + (bar.lag%60)+" 秒"
            }
            Rectangle {
                id: indicator
                anchors.right: parent.right
                width: parent.width >= 340 ? 130 : 108; height: 36; radius: 8
                color: bar.live ? "transparent" : back.containsMouse ? "#424ddcbb" : "#244ddcbb"
                Row {
                    anchors.centerIn: parent; spacing: 7
                    Rectangle { width: 9; height: 9; radius: 5; color: bar.mint; anchors.verticalCenter: parent.verticalCenter }
                    Label { text: bar.live ? "直播中" : "回到直播"; font.bold: true; color: bar.mint; font.pixelSize: 18 }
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
        }
    }
}
