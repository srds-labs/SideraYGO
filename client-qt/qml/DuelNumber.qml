import QtQuick

// 数字始终正向。连锁用金色动环，回合计数用静止的刻度盘。
Item {
    id: badge
    required property int number
    property bool turnCounter: false
    readonly property color accent: turnCounter ? "#b1f4ed" : "#ffdb55"
    height: width
    FontLoader { id: digits; source: "art/Oxanium.ttf" }
    Rectangle {
        anchors.fill: parent
        radius: width/2
        color: "#eb142030"
        border.width: Math.max(1, width*0.023)
        border.color: badge.accent
    }
    Canvas {
        anchors.fill: parent
        antialiasing: true
        NumberAnimation on rotation {
            from: 0; to: 360; duration: 3200; loops: Animation.Infinite
            running: badge.visible && !badge.turnCounter
        }
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.translate(width/2, height/2)
            ctx.scale(width/100, height/100)
            ctx.strokeStyle = badge.accent
            if (badge.turnCounter) {
                for (let i=0; i<24; ++i) {
                    ctx.lineWidth = i%6 ? 1 : 3
                    ctx.beginPath()
                    ctx.moveTo(0, 46); ctx.lineTo(0, i%6 ? 43 : 39); ctx.stroke()
                    ctx.rotate(Math.PI/12)
                }
            } else {
                ctx.lineWidth = 5
                for (let i=0; i<3; ++i) {
                    ctx.beginPath(); ctx.arc(0,0,43,0,1.32); ctx.stroke()
                    ctx.rotate(2*Math.PI/3)
                }
            }
        }
    }
    Text {
        objectName: "duelNumberText"
        anchors.centerIn: parent
        anchors.verticalCenterOffset: badge.width*0.04
        width: parent.width*0.73
        horizontalAlignment: Text.AlignHCenter
        text: badge.number
        font.family: digits.name; font.weight: Font.ExtraBold
        font.pixelSize: badge.width*0.87
        fontSizeMode: Text.HorizontalFit; minimumPixelSize: 8
        color: badge.turnCounter ? "#f5fffd" : "#ffeb80"
        style: Text.Outline; styleColor: "#0a111b"
    }
}
