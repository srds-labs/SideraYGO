import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import "Theme.js" as Theme

AnimatedDialog {
    id: dialog
    objectName: "legacyImportDialog"
    required property bool canSuggest
    readonly property var transfer: client.legacyImport
    readonly property bool suggest: canSuggest && transfer.pending
    readonly property color accent: Theme.accent(Window.window)
    readonly property int selectedCount: decks.count + replays.count
    property int expanded: -1
    property bool manual: false
    width: Math.min(526,parent.width-32)
    padding: 22
    topPadding: 12
    inlineHeading: true
    modal: true
    focus: true
    closePolicy: transfer.copying ? Popup.NoAutoClose : Popup.CloseOnEscape
    onAboutToHide: transfer.dismiss()
    onSuggestChanged: if (suggest) Qt.callLater(showSuggestion)
    function showSuggestion() {
        if (!suggest || visible) return
        manual = false
        open()
    }
    function showManual() {
        manual = true
        transfer.preview()
        open()
    }
    Connections {
        target: dialog.transfer
        function onChanged() {
            if (dialog.transfer.busy) return
            decks.selection = Array(dialog.transfer.decks.length).fill(true)
            replays.selection = Array(dialog.transfer.replays.length).fill(true)
            dialog.expanded = -1
        }
        function onCompleted() {
            if (!dialog.transfer.message) dialog.close()
        }
    }
    FolderDialog {
        id: sourcePicker
        title: "选择 YGOPro 目录"
        onAccepted: dialog.transfer.preview(selectedFolder)
    }

    component Mark: Rectangle {
        required property bool selected
        property bool partial: false
        implicitWidth: 19; implicitHeight: 19; radius: 5
        color: selected || partial ? dialog.accent : Theme.input
        border.color: selected || partial ? dialog.accent : Theme.muted
        Text {
            anchors.centerIn: parent
            text: parent.partial ? "−" : parent.selected ? "✓" : ""
            color: Theme.primaryInk; font.pixelSize: 15; font.bold: true
        }
    }
    component Group: ColumnLayout {
        id: group
        required property int category
        required property string title
        required property var names
        property var selection: []
        readonly property int count: selection.filter(flag=>flag).length
        readonly property bool unfolded: dialog.expanded === category
        visible: dialog.manual || names.length>0
        Layout.fillWidth: true
        spacing: 4
        function selectAll(value) { selection = Array(names.length).fill(value) }
        function indexes() {
            const result = []
            for (let i=0;i<selection.length;++i) if (selection[i]) result.push(i)
            return result
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 58
            color: group.count ? Qt.alpha(dialog.accent, 0.07) : "transparent"
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: group.unfolded ? dialog.accent : Theme.borderSoft }
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12; anchors.rightMargin: 6
                spacing: 6
                AbstractButton {
                    objectName: "importAll"+group.category
                    Accessible.name: "全选"+group.title
                    onClicked: group.selectAll(group.count!==group.names.length)
                    enabled: group.names.length>0
                    implicitWidth: 32; implicitHeight: 44
                    Mark {
                        anchors.centerIn: parent
                        selected: group.count>0
                        partial: group.count>0 && group.count<group.names.length
                    }
                }
                AbstractButton {
                    objectName: "importGroup"+group.category
                    Layout.fillWidth: true; implicitHeight: 52
                    enabled: group.names.length>0
                    Accessible.name: group.title
                    onClicked: dialog.expanded = group.unfolded ? -1 : group.category
                    contentItem: RowLayout {
                        spacing: 10
                        HomeIcon { glyph: group.category ? 5 : 4; width: 30; ink: group.category ? Theme.gold : dialog.accent }
                        Label { text: group.title; font.pixelSize: 16; font.bold: true; color: Theme.text; Layout.fillWidth: true }
                        Label {
                            text: group.names.length ? (group.count===group.names.length ? group.count : group.count+" / "+group.names.length)
                                + (group.category ? " 份" : " 副") : "无新增"
                            color: group.count ? dialog.accent : Theme.muted
                            font.pixelSize: 15
                        }
                        ControlIcon {
                            Layout.preferredWidth: 18; Layout.preferredHeight: 18; Layout.rightMargin: 5
                            kind: "chevron"; ink: Theme.secondary
                            opacity: group.names.length ? 1 : 0
                            rotation: group.unfolded ? 0 : -90
                        }
                    }
                }
            }
        }
        ListView {
            id: files
            objectName: "importList"+group.category
            visible: group.unfolded
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(5,count)*36
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: SideraScrollBar {}
            model: group.unfolded ? group.names : []
            delegate: ItemDelegate {
                id: row
                required property string modelData
                required property int index
                width: files.width-10; height: 36
                leftPadding: 19
                hoverEnabled: true
                Accessible.name: modelData
                background: Rectangle { color: row.hovered ? Theme.buttonHover : "transparent" }
                contentItem: RowLayout {
                    spacing: 12
                    Mark { selected: !!group.selection[row.index] }
                    Label {
                        Layout.fillWidth: true
                        text: row.modelData.slice(0,-4)
                        textFormat: Text.PlainText
                        color: Theme.text; font.pixelSize: 14; elide: Text.ElideMiddle
                    }
                }
                onClicked: {
                    const next = group.selection.slice()
                    next[index] = !next[index]
                    group.selection = next
                }
            }
        }
    }

    contentItem: ColumnLayout {
        spacing: 14
        Label {
            text: "从 YGOPro 导入"
            font.pixelSize: 21; font.bold: true; color: Theme.text
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Label {
                Layout.fillWidth: true; Layout.minimumWidth: 0
                text: dialog.transfer.folder
                textFormat: Text.PlainText; elide: Text.ElideMiddle
                font.pixelSize: 13; color: Theme.secondary
                ToolTip.visible: truncated && folderHover.hovered
                ToolTip.text: text
                HoverHandler { id: folderHover }
            }
            IconAction {
                symbol: "folder"; caption: true
                text: dialog.transfer.folder ? "更换目录" : "选择目录"
                enabled: !dialog.transfer.busy
                onClicked: sourcePicker.open()
            }
        }
        ColumnLayout {
            Layout.fillWidth: true; spacing: 8
            visible: !dialog.transfer.busy && !!dialog.transfer.folder
            Group { id: decks; category: 0; title: "卡组"; names: dialog.transfer.decks }
            Group { id: replays; category: 1; title: "录像"; names: dialog.transfer.replays }
        }
        Label {
            Layout.fillWidth: true
            visible: text.length>0
            text: dialog.transfer.copying ? "正在导入  "+dialog.transfer.progress+" / "+dialog.selectedCount
                : dialog.transfer.busy ? "正在查找新卡组和录像…" : dialog.transfer.message
            color: dialog.transfer.busy || !dialog.transfer.folder ? Theme.secondary : Theme.error
            wrapMode: Text.Wrap
        }
        RowLayout {
            Layout.fillWidth: true; spacing: 10
            Item { Layout.fillWidth: true }
            IconAction {
                symbol: dialog.manual ? "close" : "back"; caption: !dialog.manual
                objectName: "skipLegacyImport"
                text: dialog.manual ? "关闭" : "跳过"
                enabled: !dialog.transfer.copying
                implicitHeight: 36; implicitWidth: dialog.manual ? 36 : 78
                onClicked: dialog.close()
            }
            IconAction {
                symbol: "import"; caption: true
                objectName: "confirmLegacyImport"
                primary: true; implicitHeight: 36; implicitWidth: 106
                enabled: !dialog.transfer.busy && dialog.selectedCount>0
                text: "导入所选"
                onClicked: dialog.transfer.confirm(decks.indexes(),replays.indexes())
            }
        }
    }
}
