import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme

ColumnLayout {
    id: pane
    readonly property var display: client.cardDisplay
    spacing: 12
    RowLayout {
        Layout.fillWidth: true
        Layout.rightMargin: 34
        Label { text: "卡片展示名"; font.pixelSize: 16; font.bold: true }
        Item { Layout.fillWidth: true }
        Label { text: pane.display.status; color: Theme.secondary; font.pixelSize: 13 }
        UiButton {
            text: "更新译名与卡文"
            enabled: !pane.display.busy && pane.display.language !== "local"
            onClicked: pane.display.refresh()
        }
    }
    RowLayout {
        Layout.fillWidth: true; spacing: 8
        Repeater {
            model: [["local","YGOPro"],["sc_name","简中官方"],["jp_name","日文"],["en_name","英文"]]
            UiButton {
                required property var modelData
                objectName: "cardName-" + modelData[0]
                Layout.fillWidth: true; Layout.preferredWidth: 1; implicitHeight: 38
                text: modelData[1]
                enabled: !pane.display.busy
                checked: pane.display.language === modelData[0]
                onClicked: pane.display.language = modelData[0]
            }
        }
    }
    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderSoft }
    RowLayout {
        Layout.fillWidth: true
        Label { text: "卡图来源"; font.pixelSize: 16; font.bold: true }
        Item { Layout.fillWidth: true }
        Label {
            text: pane.display.pictureDownloads ? "每套约 2 GB" : "离线模式"
            color: Theme.secondary; font.pixelSize: 13
        }
    }
    RowLayout {
        Layout.fillWidth: true; spacing: 8
        Repeater {
            model: [["local","YGOPro 标清"],["ygopro","YGOPro 高清"],["sc","简中官方"],["jp","日文"],["en","英文"]]
            ColumnLayout {
                id: entry
                required property var modelData
                readonly property string key: modelData[0]
                readonly property var pack: pane.display.picturePack
                readonly property var info: pack.states[key] || {}
                readonly property bool ready: key === "local" || !!info.ready
                readonly property bool selected: pane.display.pictures === key && pane.display.pictureTarget === key
                readonly property bool busy: info.phase === "checking" || info.phase === "downloading"
                readonly property bool restoring: info.phase === "restoring"
                readonly property bool paused: info.phase === "paused"
                readonly property bool failed: info.phase === "failed"
                readonly property bool canTransfer: pane.display.pictureDownloads && !restoring
                Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.minimumWidth: 0
                spacing: 2
                UiButton {
                    objectName: "cardArt-" + entry.key
                    Layout.fillWidth: true; Layout.minimumWidth: 0; implicitHeight: 34
                    leftPadding: 2; rightPadding: 2
                    text: entry.modelData[1]
                    checked: entry.selected
                    enabled: entry.ready
                    onClicked: pane.display.pictures = entry.key
                }
                UiButton {
                    objectName: "cardTransfer-" + entry.key
                    Layout.fillWidth: true; Layout.minimumWidth: 0; implicitHeight: 28
                    leftPadding: 1; rightPadding: 1
                    font.pixelSize: 13
                    enabled: entry.busy || entry.failed || entry.paused ? entry.canTransfer
                        : entry.ready ? !entry.selected : entry.canTransfer
                    text: {
                        if (entry.restoring) return "正在核对"
                        if (entry.busy) {
                            const total = entry.info.totalBytes
                            const progress = total ? Math.floor(entry.info.doneBytes * 100 / total) + "%" : ""
                            return (entry.info.phase === "checking" ? "核对" : "下载") + progress + " · 暂停"
                        }
                        if (entry.failed) return "重试"
                        if (entry.paused) return "继续下载"
                        if (entry.ready) return entry.selected ? "已启用" : "启用"
                        return entry.canTransfer ? "下载" : "未下载"
                    }
                    contentItem: Text {
                        text: parent.text
                        font: parent.font
                        color: entry.failed ? Theme.danger : parent.enabled || entry.selected
                            ? Theme.accent(Window.window) : Theme.secondary
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                    }
                    onClicked: {
                        if (entry.busy) entry.pack.pause(entry.key)
                        else if (entry.ready && !entry.paused && !entry.failed) pane.display.pictures = entry.key
                        else pane.display.downloadPictures(entry.key)
                    }
                }
            }
        }
    }
    Label {
        Layout.fillWidth: true
        readonly property var packStates: pane.display.picturePack.states
        readonly property string failure: {
            for (const source of ["ygopro","sc","jp","en"]) {
                if (packStates[source]?.error) return packStates[source].error
            }
            return ""
        }
        text: failure || "卡图与译名由百鸽提供，简中、日文和英文卡文由 Yaml Yugi 提供。"
        color: failure ? Theme.danger : Theme.muted; font.pixelSize: 13; wrapMode: Text.Wrap
    }
    RowLayout {
        Layout.fillWidth: true; Layout.fillHeight: true
        Layout.minimumHeight: 126
        spacing: 10
        Repeater {
            model: [31425736, 11587414]
            Rectangle {
                id: preview
                required property int modelData
                Layout.fillWidth: true; Layout.preferredWidth: 1
                Layout.fillHeight: true
                radius: 2; color: "#5019324b"
                readonly property var sample: {
                    const language = pane.display.language
                    const count = client.cardCount
                    return pane.visible ? client.cardInfo(modelData) : ({})
                }
                RowLayout {
                    anchors.fill: parent; anchors.margins: 10; spacing: 10
                    CardImage {
                        Layout.preferredHeight: parent.height
                        Layout.preferredWidth: Math.min(110, Math.round(parent.height * 177 / 254))
                        record: preview.sample
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true; mipmap: true
                        sourceSize: Qt.size(354,508)
                    }
                    ColumnLayout {
                        Layout.fillWidth: true; Layout.fillHeight: true
                        Layout.minimumWidth: 0
                        spacing: 3
                        Label {
                            objectName: "previewRuby-" + preview.modelData
                            Layout.fillWidth: true
                            visible: pane.display.language === "jp_name"
                            Layout.preferredHeight: 16
                            text: preview.sample.ruby || ""
                            textFormat: Text.PlainText; color: Theme.secondary; font.pixelSize: 12
                        }
                        Label {
                            objectName: "previewName-" + preview.modelData
                            Layout.fillWidth: true
                            text: preview.sample.name || ""
                            textFormat: Text.PlainText; color: Theme.text; font.pixelSize: 16; font.bold: true
                            elide: Text.ElideRight
                        }
                        Label {
                            objectName: "previewText-" + preview.modelData
                            Layout.fillWidth: true; Layout.fillHeight: true
                            Layout.minimumWidth: 0; Layout.minimumHeight: 0
                            text: preview.sample.text || ""
                            textFormat: Text.PlainText; color: Theme.secondary; font.pixelSize: 14
                            wrapMode: Text.Wrap; elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }
}
