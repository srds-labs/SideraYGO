import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme

IconAction {
    id: transfer
    objectName: "deckTransferButton"
    required property var editor
    required property bool allowImport
    property bool importOnly: false
    required property bool hasCards
    signal importFileRequested()
    signal legacyImportRequested()
    signal exportFileRequested()
    signal importLinkRequested(string link)

    text: importOnly ? "导入" : allowImport ? "导入导出" : "导出"
    symbol: importOnly ? "import" : allowImport ? "swap" : "export"
    caption: true
    checked: menu.visible
    implicitWidth: heading.implicitWidth + 64
    onClicked: menu.open()
    onVisibleChanged: if (!visible) menu.close()
    contentItem: Row {
        spacing: 7; leftPadding: 10
        Glyph { kind: transfer.symbol; ink: transfer.ink }
        Text {
            id: heading
            anchors.verticalCenter: parent.verticalCenter
            text: transfer.text; font: transfer.font; color: transfer.ink
        }
    }
    ControlIcon {
        anchors.right: parent.right; anchors.rightMargin: -1
        anchors.verticalCenter: parent.verticalCenter
        width: 30; height: width; scale: 0.5
        kind: "chevron"; rotation: transfer.checked ? 180 : 0; ink: transfer.ink
    }
    component Glyph: Item {
        required property string kind
        required property color ink
        anchors.verticalCenter: parent.verticalCenter
        width: 19; height: width
        ControlIcon {
            anchors.centerIn: parent
            width: parent.width * 2; height: width; scale: 0.5
            kind: parent.kind; ink: parent.ink
        }
    }
    component Entry: AbstractButton {
        id: entry
        required property string symbol
        width: parent.width; height: 38
        hoverEnabled: true
        readonly property bool lit: hovered || visualFocus
        readonly property color tone: Theme.accent(Window.window)
        background: Rectangle {
            radius: 4
            color: entry.lit && entry.enabled ? Qt.alpha(entry.tone, entry.down ? 0.18 : 0.115) : "transparent"
        }
        contentItem: Row {
            spacing: 11; leftPadding: 12
            Glyph {
                kind: entry.symbol
                ink: !entry.enabled ? Theme.disabledText : entry.lit ? entry.tone : Theme.secondary
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: entry.text; font.pixelSize: 15
                color: !entry.enabled ? Theme.disabledText : entry.lit ? entry.tone : Theme.text
            }
        }
    }
    component LinkRow: RowLayout {
        id: row
        required property string format
        property string link
        spacing: 14
        ColumnLayout {
            spacing: 3
            Layout.fillWidth: true
            Label { text: row.format; font.pixelSize: 16; font.weight: Font.DemiBold; color: Theme.text }
            Text {
                Layout.fillWidth: true; Layout.preferredWidth: 0
                text: row.link; textFormat: Text.PlainText; elide: Text.ElideRight
                font.pixelSize: 14; color: Theme.secondary
            }
        }
        IconAction {
            objectName: "copy" + row.format
            readonly property bool copied: feedback.running && clipboard.text === row.link
            symbol: copied ? "confirm" : "copy"
            text: copied ? "已复制" : "复制"
            Accessible.name: text + row.format
            caption: true; idleInk: accent
            Layout.preferredWidth: 96; Layout.preferredHeight: 40
            onClicked: {
                clipboard.text = row.link
                clipboard.selectAll()
                clipboard.copy()
                feedback.restart()
            }
        }
    }
    TextEdit { id: clipboard; visible: false; readOnly: true; textFormat: TextEdit.PlainText }
    Timer { id: feedback; interval: 1200 }

    // 放弃修改的确认框盖在输入框上，取消确认后仍可继续修改链接。
    function importLink(link) {
        if (!menu.visible || !menu.entering || !allowImport || editor.siding) return false
        menu.problem = editor.importDeckLink(link)
        if (menu.problem) return false
        menu.close()
        return true
    }

    Popup {
        id: menu
        closePolicy: parent?.Window.window?.popupPolicy ?? (Popup.CloseOnEscape | Popup.CloseOnPressOutside)
        objectName: transfer.importOnly ? "homeImportMenu" : "deckTransferMenu"
        property string page: "menu"
        readonly property bool entering: page === "import"
        property string problem: ""
        x: (transfer.width - width) / 2; y: transfer.height + 5
        leftMargin: 8; rightMargin: 8
        width: page === "export" ? 384 : entering ? 334 : 183
        height: page === "menu" ? entries.implicitHeight + 12 : form.implicitHeight + 16
        modal: true; dim: false; focus: true; padding: 0
        function back() {
            if (page === "menu") { close(); return }
            page = "menu"
            feedback.stop()
            problem = ""
            contentItem.forceActiveFocus()
        }
        function submit() {
            if (!submitLink.enabled || !entering || !opened) return
            const link = field.text.trim()
            if (!transfer.editor.validDeckLink(link)) {
                problem = "请粘贴有效的卡组链接。"
                field.forceActiveFocus()
                return
            }
            transfer.importLinkRequested(link)
        }
        onClosed: {
            page = "menu"
            feedback.stop()
            problem = ""
            field.clear()
        }
        background: AstralGlass {
            floating: true; tintOpacity: 0.98
            border.color: Qt.alpha(accent, 0.24)
        }
        contentItem: FocusScope {
            focus: true
            Keys.onEscapePressed: menu.back()
            Column {
                id: entries
                visible: menu.page === "menu"
                x: 7; y: 6; width: parent.width - 14
                Entry {
                    objectName: "importDeckFile"
                    visible: transfer.allowImport
                    symbol: "import"; text: "从文件导入"
                    onClicked: { menu.close(); transfer.importFileRequested() }
                }
                Entry {
                    objectName: "importDeckLink"
                    visible: transfer.allowImport
                    symbol: "link"; text: "从链接导入"
                    onClicked: {
                        menu.page = "import"
                        field.forceActiveFocus()
                    }
                }
                Item {
                    visible: transfer.allowImport
                    width: parent.width; height: 7
                    Rectangle {
                        anchors.centerIn: parent; width: parent.width - 18; height: 1
                        color: Qt.alpha(Theme.accent(Window.window), 0.19)
                    }
                }
                Entry {
                    objectName: "importLegacyLibrary"
                    visible: transfer.importOnly
                    symbol: "folder"; text: "从 YGOPro 导入"
                    onClicked: { menu.close(); transfer.legacyImportRequested() }
                }
                Entry {
                    objectName: "exportDeckFile"
                    visible: !transfer.importOnly
                    symbol: "export"; text: "导出为文件"
                    onClicked: { menu.close(); transfer.exportFileRequested() }
                }
                Entry {
                    objectName: "copyDeckLink"
                    visible: !transfer.importOnly
                    enabled: transfer.hasCards
                    symbol: "link"; text: "导出为链接"
                    onClicked: {
                        webRow.link = transfer.editor.deckLink()
                        ydkeRow.link = transfer.editor.ydkeLink()
                        menu.page = "export"
                        menu.contentItem.forceActiveFocus()
                    }
                }
            }
            ColumnLayout {
                id: form
                visible: menu.page !== "menu"
                x: 17; y: 4; width: parent.width - 34; spacing: 7
                RowLayout {
                    spacing: 4; Layout.leftMargin: -11
                    IconAction { objectName: "deckTransferBack"; symbol: "back"; text: "返回"; onClicked: menu.back() }
                    Label { text: menu.entering ? "从链接导入" : "导出为链接"; color: Theme.text; font.pixelSize: 16; font.bold: true }
                }
                ColumnLayout {
                    objectName: "deckExportLinks"
                    visible: menu.page === "export"
                    Layout.fillWidth: true; spacing: 10
                    LinkRow { id: webRow; format: "OURYGO"; Layout.fillWidth: true }
                    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.border }
                    LinkRow { id: ydkeRow; format: "YDKe"; Layout.fillWidth: true }
                }
                TextField {
                    id: field
                    visible: menu.entering
                    objectName: "deckLinkInput"
                    Layout.fillWidth: true; Layout.preferredHeight: 36
                    leftPadding: 4; rightPadding: 4
                    placeholderText: "粘贴卡组链接"; placeholderTextColor: Theme.muted
                    background: GlassInput { invalid: !!menu.problem }
                    font.pixelSize: 15; color: Theme.text; selectByMouse: true
                    onTextChanged: menu.problem = ""
                    onAccepted: menu.submit()
                }
                Label {
                    visible: menu.entering && !!text; text: menu.problem
                    Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.error
                }
                RowLayout {
                    visible: menu.entering
                    Layout.topMargin: 4; spacing: 5
                    Item { Layout.fillWidth: true }
                    UiButton { text: "取消"; Layout.preferredWidth: 70; font.pixelSize: 14; onClicked: menu.close() }
                    UiButton {
                        id: submitLink
                        objectName: "submitDeckLink"
                        text: "导入"; Layout.preferredWidth: 76; font.pixelSize: 14
                        primary: true; enabled: !!field.text.trim()
                        onClicked: menu.submit()
                    }
                }
            }
        }
    }
}
