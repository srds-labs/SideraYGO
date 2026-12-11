import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import "Theme.js" as Theme

AnimatedDialog {
    id: library
    objectName: "replayLibrary"
    anchors.centerIn: parent
    width: Math.min(670, parent.width - 48)
    height: Math.min(570, parent.height - 64)
    title: "本地录像"
    modal: true
    rightClickEnabled: true
    onRightClicked: close()
    property var files: []
    readonly property string keyword: search.text.trim().toLowerCase()
    onAboutToShow: {
        search.clear()
        files = client.replayFiles()
        list.positionViewAtBeginning()
    }
    onClosed: files = []
    function play(file) {
        if (client.session.practiceMode) client.engine.stopPractice()
        if (client.engine.openReplay(file)) close()
    }
    FileDialog {
        id: external
        title: "打开录像并保存本地副本"
        nameFilters: ["YGOPro 录像 (*.yrp)"]
        onAccepted: library.play(selectedFile)
    }
    ColumnLayout {
        anchors.fill: parent
        spacing: 10
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            TextField {
                id: search
                objectName: "replayFilter"
                Layout.fillWidth: true
                placeholderText: "搜索录像名、文件夹或日期"
                onAccepted: if (list.count === 1) library.play(list.model[0].file)
            }
            UiButton { text: "打开外部录像…"; onClicked: external.open() }
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 6
            color: Theme.input
            ListView {
                id: list
                objectName: "localReplayList"
                anchors.fill: parent
                anchors.margins: 4
                clip: true
                reuseItems: true
                boundsBehavior: Flickable.StopAtBounds
                model: library.keyword ? library.files.filter(f => f.name.toLowerCase().includes(library.keyword)
                    || f.modified.includes(library.keyword)) : library.files
                ScrollBar.vertical: ScrollBar {}
                delegate: ItemDelegate {
                    required property var modelData
                    width: list.width - 12
                    height: 42
                    hoverEnabled: true
                    background: Rectangle { color: parent.hovered || parent.down ? Theme.button : "transparent"; radius: 4 }
                    contentItem: RowLayout {
                        spacing: 14
                        Label {
                            text: modelData.name
                            textFormat: Text.PlainText
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            elide: Text.ElideMiddle
                            color: Theme.text
                        }
                        Label { text: modelData.modified; color: Theme.muted; font.pixelSize: 12 }
                        Label { text: "▶  播放"; color: Theme.own; font.bold: true }
                    }
                    onClicked: library.play(modelData.file)
                }
                Label {
                    anchors.centerIn: parent
                    visible: !list.count
                    color: Theme.muted
                    text: library.keyword ? "没有匹配的录像" : "保存或成功打开的录像会显示在这里"
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Label { Layout.fillWidth: true; text: list.count + " 份录像  ·  最近修改优先"; color: Theme.secondary }
            UiButton { text: "打开录像目录"; onClicked: Qt.openUrlExternally(client.replayDirectory) }
            UiButton { text: "关闭"; onClicked: library.close() }
        }
    }
}
