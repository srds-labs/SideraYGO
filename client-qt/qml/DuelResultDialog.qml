import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme

AnimatedDialog {
    id: dialog
    objectName: "duelResultDialog"
    required property var session
    property var matchRating: client.mycard.matchRating
    readonly property var info: session.info
    readonly property bool pending: session.resultPending || (session.practiceMode && info.finished)
    readonly property bool showScore: info.match && !session.practiceMode
    // 胜负包先到，整场结束通知可以稍后到达。确认退场时保留最后一次显示的样式。
    property bool finalMatch: false
    readonly property bool roundOnly: showScore && !finalMatch
    readonly property bool rated: finalMatch && (matchRating.loading !== undefined || matchRating.delta !== undefined)
    readonly property string leftName: info.ownName || (session.observer ? "玩家一" : "我方")
    readonly property string rightName: info.opponentName || (session.observer ? "玩家二" : "对方")
    readonly property int outcome: {
        if (!info.finished) return -1
        // 三局中有平局时，最后一局的胜者未必赢得比赛。提前结束的特殊胜利沿用胜负包。
        if (finalMatch && info.gameNumber === 3 && info.draws > 0)
            return info.ownWins === info.opponentWins ? 2 : info.ownWins > info.opponentWins ? 0 : 1
        return info.winner
    }
    readonly property color accent: resultHeading.accent
    title: resultHeading.title
    Binding {
        target: dialog
        property: "finalMatch"
        when: dialog.pending
        value: dialog.showScore && dialog.session.finalResultPending
        restoreMode: Binding.RestoreNone
    }
    onPendingChanged: { if (pending) open(); else close() }
    onAccepted: session.confirmResult()
    modal: !session.practiceMode
    closePolicy: modal || parent?.Window.window?.windowDisplay?.dismissOnPress === false ? Popup.NoAutoClose : Popup.CloseOnPressOutside
    focus: true
    header: null
    width: Math.min(finalMatch ? 516 : 432, parent.width - 32)
    padding: 24
    topPadding: finalMatch ? 26 : 22
    bottomPadding: 0
    readonly property bool celebrating: pending && visible && finalMatch
    onCelebratingChanged: {
        if (celebrating) finaleLight.restart()
        else {
            finaleLight.stop()
            frame.spread = 1
            scoreLight.opacity = 0
        }
    }
    background: ResultFrame { id: frame; accent: dialog.accent; finale: dialog.finalMatch }
    component Glint: Rectangle {
        id: glint
        required property color ink
        opacity: 0
        height: 2
        anchors.horizontalCenter: parent.horizontalCenter
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Qt.alpha(glint.ink, 0) }
            GradientStop { position: 0.5; color: glint.ink }
            GradientStop { position: 1; color: Qt.alpha(glint.ink, 0) }
        }
    }
    SequentialAnimation {
        id: finaleLight
        NumberAnimation { target: frame; property: "spread"; from: 0; to: 1; duration: 290; easing.type: Easing.OutCubic }
        NumberAnimation { target: scoreLight; property: "opacity"; from: 0; to: 0.85; duration: 135 }
        NumberAnimation { target: scoreLight; property: "opacity"; to: 0; duration: 245 }
    }

    FontLoader { id: numbers; source: "art/Oxanium.ttf" }
    contentItem: ColumnLayout {
        spacing: 7
        Row {
            visible: dialog.roundOnly
            Layout.alignment: Qt.AlignHCenter
            spacing: 12
            Rectangle { width: 34; height: 1; anchors.verticalCenter: parent.verticalCenter; color: Qt.alpha(dialog.accent,0.47) }
            Text {
                objectName: "duelResultStage"
                text: "第 " + dialog.info.gameNumber + " 局"
                font.pixelSize: 14
                color: dialog.accent
            }
            Rectangle { width: 34; height: 1; anchors.verticalCenter: parent.verticalCenter; color: Qt.alpha(dialog.accent,0.47) }
        }
        ResultHeading {
            id: resultHeading
            Layout.fillWidth: true
            outcome: dialog.outcome
            finalMatch: dialog.finalMatch
            roundOnly: dialog.roundOnly
            winnerName: dialog.session.observer ? (outcome === 0 ? dialog.leftName : dialog.rightName) : ""
            reason: dialog.info.finished ? client.victoryReason(dialog.info.winReason) : ""
        }
        Rectangle {
            visible: dialog.showScore
            Layout.fillWidth: true
            Layout.topMargin: 9
            Layout.preferredHeight: dialog.finalMatch ? 62 : 46
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 0.25; color: Qt.alpha(Theme.own,0.10) }
                GradientStop { position: 0.5; color: "#15000000" }
                GradientStop { position: 0.75; color: Qt.alpha(Theme.opponent,0.10) }
                GradientStop { position: 1; color: "transparent" }
            }
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                spacing: 16
                Text {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    horizontalAlignment: Text.AlignRight
                    text: dialog.leftName
                    textFormat: Text.PlainText
                    font.pixelSize: 16
                    color: Theme.own
                    elide: Text.ElideRight
                }
                Text {
                    objectName: "duelResultScore"
                    Glint {
                        id: scoreLight
                        ink: dialog.accent
                        y: parent.height - 2
                        width: parent.width * 2.6
                    }
                    text: dialog.info.ownWins + "  :  " + dialog.info.opponentWins
                    font.family: numbers.name
                    font.pixelSize: dialog.finalMatch ? 38 : 27
                    font.weight: Font.Bold
                    color: Theme.text
                }
                Text {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    text: dialog.rightName
                    textFormat: Text.PlainText
                    font.pixelSize: 16
                    color: Theme.opponent
                    elide: Text.ElideRight
                }
            }
        }
        Row {
            visible: dialog.rated
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredHeight: 34
            spacing: 12
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "D.P"
                color: Theme.secondary
                font.pixelSize: 16
                font.weight: Font.DemiBold
            }
            Text {
                objectName: "duelResultDelta"
                anchors.verticalCenter: parent.verticalCenter
                readonly property var delta: dialog.matchRating.delta
                readonly property bool showChange: dialog.celebrating && delta !== undefined && Math.abs(delta) >= 0.005
                onShowChangeChanged: {
                    if (showChange) ratingLight.restart()
                    else { ratingLight.stop(); changeLight.opacity = 0 }
                }
                Glint {
                    id: changeLight
                    ink: parent.color
                    width: parent.width + 60
                    y: parent.height
                    Glint { anchors.verticalCenter: parent.verticalCenter; ink: changeLight.ink; width: parent.width; height: 12; opacity: 0.13 }
                    SequentialAnimation {
                        id: ratingLight
                        NumberAnimation { target: changeLight; property: "opacity"; from: 0; to: 1; duration: 95 }
                        NumberAnimation { target: changeLight; property: "opacity"; to: 0; duration: 155 }
                    }
                }
                text: delta === undefined ? (dialog.matchRating.loading ? "…" : "—")
                    : Math.abs(delta) < 0.005 ? "0.00" : (delta > 0 ? "+" : "") + delta.toFixed(2)
                color: delta >= 0.005 ? Theme.increased : delta <= -0.005 ? Theme.opponent : Theme.secondary
                font.family: numbers.name
                font.pixelSize: 26
                font.bold: true
            }
        }
    }
    footer: Item {
        implicitHeight: dialog.finalMatch ? 88 : 78
        UiButton {
            id: confirm
            objectName: "confirmDuelResult"
            anchors.centerIn: parent
            width: dialog.finalMatch ? 184 : 156
            height: 40
            text: "确定"
            font.pixelSize: 16
            font.weight: Font.DemiBold
            font.letterSpacing: 2
            background: ActionBeam {
                tone: dialog.accent
                opacity: confirm.down ? 0.45 : confirm.hovered ? 1 : 0.76
            }
            contentItem: Text {
                text: confirm.text
                font: confirm.font
                color: confirm.hovered ? Theme.text : dialog.accent
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
            onPressed: client.playUiSound("button")
            onClicked: dialog.accept()
        }
    }
}
