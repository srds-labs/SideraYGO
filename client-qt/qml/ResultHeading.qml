import QtQuick
import "Theme.js" as Theme

// 实战按当前视角显示胜负，观战和录像时直接写获胜者的昵称。
Column {
    id: heading
    required property int outcome
    required property string reason
    property bool finalMatch: false
    property bool roundOnly: false
    property string winnerName: ""
    readonly property color accent: outcome < 0 || outcome === 2 ? Theme.own
        : winnerName || outcome === 0 ? "#ffda91" : "#ffa6b1"
    readonly property string title: {
        if (outcome < 0) return "对局结束"
        if (outcome === 2) return finalMatch ? "比赛平局" : "平局"
        if (winnerName) return winnerName + " 获胜"
        if (finalMatch) return outcome === 0 ? "比赛胜利" : "比赛败北"
        if (roundOnly) return outcome === 0 ? "本局胜利" : "本局败北"
        return outcome === 0 ? "我方胜利" : "我方败北"
    }
    spacing: 7
    Text {
        objectName: "duelResultTitle"
        width: parent.width
        text: heading.title
        textFormat: Text.PlainText
        horizontalAlignment: Text.AlignHCenter
        color: heading.accent
        font.pixelSize: heading.finalMatch ? 42 : 33
        font.letterSpacing: heading.winnerName ? 0 : 4
        font.bold: true
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: 17
        elide: Text.ElideMiddle
    }
    Text {
        objectName: "duelResultReason"
        width: parent.width
        visible: !!text
        text: heading.reason
        textFormat: Text.PlainText
        horizontalAlignment: Text.AlignHCenter
        font.pixelSize: 15
        color: Theme.secondary
        wrapMode: Text.Wrap
    }
}
