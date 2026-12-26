import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme

AnimatedDialog {
    id: dialog
    objectName: "saveReplayDialog"
    title: practice ? "保存练习录像" : "保存录像"
    inlineHeading: true
    width: Math.min(376, parent.width - 32)
    padding: 22
    topPadding: 10
    z: 3100
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape

    readonly property color accent: Theme.accent(Window.window)
    property bool practice: false
    property var games: []
    property var selectedId: 0
    property var drafts: ({})
    property string problem: ""
    property string savedName: ""

    function selectGame(id) {
        drafts[selectedId] = note.text
        selectedId = id
        note.text = drafts[id] || ""
        problem = ""
        if (opened) note.forceActiveFocus()
    }
    function show(isPractice) {
        saved.close()
        practice = isPractice
        games = practice ? [] : client.session.replays.slice()
        const first = games.find(game => !game.saved) || games[0]
        if (!practice && !first) return
        drafts = ({})
        selectedId = practice ? 0 : first.id
        note.clear()
        problem = ""
        savedName = ""
        open()
    }
    Connections {
        target: client.session
        enabled: dialog.opened && !dialog.practice
        function onChanged() {
            // 新录像到达时保留当前所选局和备注，不因插入行而切换对象。
            const entries = client.session.replays
            if (entries.length && entries[entries.length - 1].id !== dialog.games[dialog.games.length - 1]?.id)
                dialog.games = entries.slice()
        }
    }
    onOpened: {
        if (!practice) choices.positionViewAtIndex(games.findIndex(game => game.id === selectedId), ListView.Contain)
        note.forceActiveFocus()
    }
    function save() {
        if (!opened || !saveButton.enabled) return
        const result = client.saveLocalReplay(selectedId, note.text)
        if (result.error) {
            problem = result.error
            note.forceActiveFocus()
            return
        }
        savedName = result.name
        if (!practice) {
            games = client.session.replays.slice()
            const next = games.findIndex(game => !game.saved)
            if (next >= 0) {
                selectGame(games[next].id)
                choices.positionViewAtIndex(next, ListView.Contain)
                return
            }
        }
        close()
        saved.open()
        dismiss.restart()
    }

    ColumnLayout {
        width: parent.width
        spacing: 14
        Label { text: dialog.title; color: Theme.text; font.pixelSize: Theme.titleFont; font.weight: Font.DemiBold }
        Label {
            visible: dialog.practice || dialog.games.length === 1
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: dialog.practice ? client.deckEditor.title : (dialog.games[0]?.title || "")
            textFormat: Text.PlainText
            elide: dialog.practice ? Text.ElideMiddle : Text.ElideRight; color: Theme.secondary; font.pixelSize: 14
        }
        Label {
            visible: dialog.practice && client.engine.specialPracticeReplay
            text: "实验格式 .syrp · 仅限 Sidera YGO 回放"
            color: Theme.own; font.pixelSize: 14
        }
        ListView {
            id: choices
            objectName: "replaySaveChoices"
            visible: dialog.games.length > 1
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(3, count) * 46 - 4
            clip: true
            spacing: 4
            model: dialog.games
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: SideraScrollBar {}
            delegate: ItemDelegate {
                id: row
                required property var modelData
                readonly property bool chosen: modelData.id === dialog.selectedId
                width: choices.width - (choices.count > 3 ? 12 : 0)
                height: 42
                leftPadding: 12; rightPadding: 12
                background: Rectangle {
                    color: row.hovered ? Theme.buttonHover : "transparent"
                    Rectangle {
                        anchors.fill: parent
                        visible: row.chosen
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Qt.alpha(dialog.accent, 0.15) }
                            GradientStop { position: 1; color: "transparent" }
                        }
                        Rectangle { width: 2; height: parent.height - 12; y: 6; color: dialog.accent }
                    }
                }
                contentItem: RowLayout {
                    spacing: 10
                    Text {
                        Layout.preferredWidth: 17
                        text: row.chosen ? "✓" : ""
                        color: dialog.accent; font.pixelSize: 17; font.bold: true
                    }
                    Label {
                        Layout.fillWidth: true; Layout.minimumWidth: 0
                        text: row.modelData.title; textFormat: Text.PlainText
                        color: row.chosen ? dialog.accent : Theme.text
                        font.weight: row.chosen ? Font.DemiBold : Font.Normal
                        elide: Text.ElideRight; font.pixelSize: Theme.actionFont
                    }
                    Label {
                        text: row.modelData.saved ? "已保存" : "待保存"
                        color: row.modelData.saved ? Theme.increased : row.chosen ? Theme.gold : Theme.muted
                    }
                }
                onClicked: dialog.selectGame(modelData.id)
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 7
            Label { text: "文件名或备注"; color: Theme.muted; font.pixelSize: 14 }
            TextField {
                id: note
                objectName: "replaySaveName"
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                leftPadding: 0; rightPadding: 0
                color: Theme.text; font.pixelSize: 16
                placeholderText: dialog.games.find(game => game.id === dialog.selectedId)?.defaultName || "留空按时间命名"
                selectByMouse: true
                background: GlassInput { invalid: !!dialog.problem }
                onTextEdited: dialog.problem = ""
                onAccepted: dialog.save()
            }
            Label {
                objectName: "replaySaveHint"
                Layout.fillWidth: true; Layout.minimumWidth: 0
                visible: text.length > 0
                text: dialog.problem || (dialog.savedName ? "已保存「" + dialog.savedName + "」" : "")
                textFormat: Text.PlainText; elide: Text.ElideMiddle
                color: dialog.problem ? Theme.error : Theme.increased
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 20
            component Action: IconAction {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                implicitHeight: Theme.actionHeight
                font.pixelSize: Theme.actionFont
                iconSize: 18
                caption: true
            }
            Action {
                objectName: "cancelReplaySave"
                text: "取消"; symbol: "close"; idleInk: Theme.secondary
                onClicked: dialog.close()
            }
            Action {
                id: saveButton
                objectName: "confirmReplaySave"
                text: "保存"; symbol: "save"; primary: true
                font.weight: Font.DemiBold
                enabled: dialog.practice ? client.engine.canSavePractice : dialog.selectedId > 0
                onClicked: dialog.save()
            }
        }
    }

    Popup {
        id: saved
        objectName: "replaySavedNotice"
        parent: dialog.parent
        z: 3101
        x: (parent.width - width) / 2; y: 24
        width: Math.min(parent.width - 32, 460, receipt.implicitWidth + 36)
        padding: 12
        focus: false
        closePolicy: Popup.NoAutoClose
        background: AstralGlass { floating: true }
        contentItem: Label {
            id: receipt
            text: "已保存到录像库  ·  " + dialog.savedName
            color: Theme.own; textFormat: Text.PlainText; font.pixelSize: 14
            horizontalAlignment: Text.AlignHCenter; elide: Text.ElideMiddle
        }
        Timer { id: dismiss; interval: 1600; onTriggered: saved.close() }
    }
}
