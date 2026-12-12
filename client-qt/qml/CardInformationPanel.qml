import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme
import "EffectText.js" as EffectText

Rectangle {
    id: panel
    required property var card
    property bool inSidebar: false
    property var effectLink: null
    readonly property int effectCode: inSidebar && effectLink && !effectLink.solved && !effectLink.negated
        && card.code === effectLink.code && (!card.instance || card.instance === effectLink.instance)
        ? card.code : 0
    readonly property real description: effectCode ? effectLink.description : -1
    readonly property string plainText: (card.text || "").replace(/\r\n?/g, "\n")
    readonly property var highlight: effectCode && description >= 0
        ? EffectText.locate(plainText, client.effectContext(effectCode, description), description) : null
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
            knownBackAmount: 0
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
            id: scroll
            Layout.minimumWidth: 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 0
            clip: true
            contentWidth: availableWidth
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            TextArea {
                id: body
                objectName: panel.inSidebar ? "cardEffectText" : "editorEffectText"
                text: panel.plainText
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
                // 保留纯文本和正常的鼠标选择。按实际换行后的首尾字符定位底色。
                background: Item {
                    clip: true
                    Rectangle {
                        id: mark
                        objectName: "effectHighlight"
                        property real textY: 0
                        // ScrollView 中 TextArea 的背景固定在可视区，只有正文随 contentY 移动。
                        y: textY - scroll.contentItem.contentY
                        visible: !!panel.highlight
                        width: parent.width - body.rightPadding
                        radius: 3
                        color: "#415967"
                        Rectangle {
                            anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                            width: 2; color: Theme.own
                        }
                    }
                }
                function revealEffect() {
                    const span = panel.highlight
                    if (!span) return
                    const first = positionToRectangle(span.start)
                    const last = positionToRectangle(span.end)
                    mark.textY = first.y
                    mark.height = last.y + last.height - first.y
                    const view = scroll.contentItem
                    view.contentY = Math.max(0, Math.min(first.y, view.contentHeight - view.height))
                }
                onContentHeightChanged: if (panel.highlight) Qt.callLater(revealEffect)
                onWidthChanged: if (panel.highlight) Qt.callLater(revealEffect)
                Connections {
                    target: panel
                    function onHighlightChanged() { Qt.callLater(body.revealEffect) }
                    function onPlainTextChanged() { scroll.contentItem.contentY = 0 }
                }
            }
        }
    }
}
