import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme

Item {
    id: history
    required property var messages
    property bool readOnly: false
    property bool spectating: false
    property int messageOffset: 0
    signal expand()
    Rectangle {
        x: 12; y: -1; width: parent.width - 24; height: 1
        color: Theme.glassLine
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 6
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 30
            spacing: 3
            Label {
                text: "对局记录"
                color: Theme.text
                font.pixelSize: 16; font.bold: true
            }
            Item {
                Layout.fillWidth: true
                implicitHeight: 22
                readonly property var context: history.messages[view.readingIndex<0 ? history.messages.length-1 : view.readingIndex]
                Text {
                    anchors.centerIn: parent
                    visible: !!parent.context?.turn && implicitWidth<=parent.width
                    color: (parent.context?.turnSide ?? parent.context?.side) ? Theme.opponent : Theme.own
                    font.pixelSize: parent.width<120 ? 11 : 12
                    text: {
                        const r=parent.context
                        if(!r?.turn)return ""
                        const phase=(r.phaseName || "").replace("阶段","").trim()
                        const who=(r.turnSide ?? r.side) ? (history.spectating ? "上方" : "对方") : (history.spectating ? "下方" : "我方")
                        if(parent.width<77)return "第"+r.turn+"回合"
                        const turn="第"+r.turn+"回合·"+who
                        return phase && parent.width>=99 ? turn+" | "+phase : turn
                    }
                }
            }
            IconAction {
                objectName: "historyLatest"
                symbol: "latest"; text: "回到最新记录"
                Layout.preferredWidth: 24; Layout.preferredHeight: 28
                visible: !history.readOnly && !view.atYEnd && view.count > 0
                Rectangle {
                    visible: view.unread
                    anchors.right: parent.right; anchors.top: parent.top
                    width: 6; height: 6; radius: 3; color: Theme.gold
                }
                onClicked: view.showLatest()
            }
            IconAction {
                objectName: "duelLogButton"
                visible: !history.readOnly
                symbol: "history-expand"; text: "展开记录"
                Layout.preferredWidth: 24; Layout.preferredHeight: 28
                onClicked: history.expand()
            }
        }
        HistoryList {
            firstSerial: history.messageOffset || 0
            id: view
            objectName: "historyEntries"
            Layout.fillWidth: true
            Layout.fillHeight: true
            journal: history.messages
            delegate: HistoryEntry { spectating: history.spectating }
        }
    }
}
