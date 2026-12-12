import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme

Rectangle {
    id: panel
    required property var card
    property bool inSidebar: false
    color: Theme.input
    radius: 8
    border.color: "#404b55"

    ColumnLayout {
        id: stack
        anchors.fill: parent
        anchors.margins: panel.inSidebar ? 8 : 12
        spacing: panel.inSidebar ? 6 : 10
        CardTile {
            objectName: panel.inSidebar ? "detailArtwork" : "editorArtwork"
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: Math.max(30, Math.floor(Math.min(stack.width,
                stack.height * (panel.inSidebar ? 0.35 : 0.40))))
            Layout.preferredHeight: Math.round(Layout.preferredWidth * 254 / 177)
            Layout.minimumWidth: 0; Layout.minimumHeight: 0
            enabled: false
            faceOpacity: 1
            backOpacity: 0
            cardData: panel.card.name ? panel.card : ({kind: "hidden"})
        }
        Label {
            objectName: panel.inSidebar ? "detailName" : "editorPreviewName"
            Layout.fillWidth: true
            text: panel.card.name || "卡片详情"
            color: Theme.text
            font.pixelSize: panel.inSidebar ? 16 : 18
            font.bold: true
            maximumLineCount: 2
            wrapMode: Text.Wrap
            elide: Text.ElideRight
        }
        Label {
            Layout.fillWidth: true
            font.pixelSize: panel.inSidebar ? 12 : 13
            readonly property var info: panel.card
            readonly property string level: !info.level || info.kind === "link" ? ""
                : info.level + (info.kind === "xyz" ? "阶" : "星")
            text: [info.typeLabel, info.attribute, info.race, level].filter(x => !!x).join(panel.inSidebar ? " · " : "  ·  ")
            color: Theme.secondary
            wrapMode: Text.Wrap
            maximumLineCount: 2; elide: Text.ElideRight
        }
        RowLayout {
            Layout.fillWidth: true
            Label {
                Layout.fillWidth: true; Layout.minimumWidth: 0
                text: panel.card.stats || ""; color: Theme.own; font.bold: true
                font.pixelSize: 12; minimumPixelSize: 9; fontSizeMode: Text.HorizontalFit
            }
            Label { text: panel.card.code || ""; color: Theme.muted; font.pixelSize: 12 }
        }
        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderSoft }
        ScrollView {
            Layout.minimumWidth: 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 0
            clip: true
            contentWidth: availableWidth
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            TextArea {
                objectName: panel.inSidebar ? "cardEffectText" : "editorEffectText"
                text: panel.card.text || ""
                placeholderText: panel.inSidebar ? "悬停卡片查看详情" : ""
                readOnly: true
                selectByMouse: true
                activeFocusOnPress: false
                cursorVisible: false
                cursorDelegate: Item {}
                textFormat: TextEdit.PlainText
                wrapMode: TextEdit.Wrap
                color: Theme.secondary
                font.pixelSize: panel.inSidebar ? 16 : 14
                padding: 0
                rightPadding: 6
                background: null
            }
        }
    }
}
