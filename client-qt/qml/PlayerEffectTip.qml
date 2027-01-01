import QtQuick
import QtQuick.Controls
import "Theme.js" as Theme

// 锚定在记分牌下方，不参与右栏布局。长列表在原悬停区滚动，不必跨过投降按钮。
Item {
    id: tip
    required property real unit
    required property real railWidth
    required property real availableHeight
    required property real playerCenter
    required property color accent
    required property var rows
    readonly property bool overflow: implicitHeight > height
    width: Math.max(278 * unit, railWidth)
    implicitHeight: Math.ceil(entries.height + 24 * unit)
    height: Math.min(availableHeight, implicitHeight)
    onVisibleChanged: list.contentY = 0
    function scroll(delta) {
        list.contentY = Math.max(0, Math.min(list.contentHeight - list.height, list.contentY - delta))
    }

    Rectangle {
        anchors.fill: parent
        radius: 8 * tip.unit
        gradient: Gradient {
            GradientStop { position: 0; color: "#fc1c304f" }
            GradientStop { position: 1; color: "#f9112039" }
        }
        border.color: Theme.glassEdge
        Rectangle {
            x: parent.width - tip.railWidth + tip.playerCenter - width / 2
            width: 68 * tip.unit; height: 2 * tip.unit
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Qt.alpha(tip.accent, 0) }
                GradientStop { position: 0.5; color: tip.accent }
                GradientStop { position: 1; color: Qt.alpha(tip.accent, 0) }
            }
        }
    }
    Flickable {
        id: list
        anchors.fill: parent
        anchors.topMargin: 11 * tip.unit
        anchors.bottomMargin: 13 * tip.unit
        clip: true
        interactive: false
        contentHeight: entries.height
        contentWidth: width
        ScrollBar.vertical: SideraScrollBar { interactive: false }
        Column {
            id: entries
            x: 14 * tip.unit
            width: list.width - 28 * tip.unit
            spacing: 9 * tip.unit
            Repeater {
                model: tip.visible ? tip.rows : []
                delegate: Column {
                    id: row
                    required property var modelData
                    required property int index
                    width: entries.width
                    spacing: 5 * tip.unit
                    Item {
                        width: parent.width
                        visible: sourceName.text || duration.text
                        height: Math.max(sourceName.implicitHeight, duration.implicitHeight)
                        Text {
                            id: sourceName
                            objectName: "effectSource-" + row.index
                            width: parent.width - duration.width - 10 * tip.unit
                            text: (row.modelData.source || "") + (row.modelData.inferred ? " · 推断" : "")
                            color: "#bbd5f3"; font.family: "Microsoft YaHei UI"
                            font.pixelSize: 14 * tip.unit; textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                        }
                        Text {
                            id: duration
                            objectName: "effectDuration-" + row.index
                            anchors.right: parent.right; y: tip.unit
                            text: row.modelData.duration || ""
                            color: Theme.gold; font.family: "Microsoft YaHei UI"
                            font.pixelSize: 13 * tip.unit; textFormat: Text.PlainText
                        }
                    }
                    Text {
                        objectName: "effectBody-" + row.index
                        width: parent.width
                        text: row.modelData.text
                        color: Theme.text; font.family: "Microsoft YaHei UI"
                        font.pixelSize: 16 * tip.unit; textFormat: Text.PlainText
                        lineHeight: 1.1; wrapMode: Text.Wrap
                    }
                    Item {
                        visible: row.index + 1 < tip.rows.length
                        width: parent.width; height: 5 * tip.unit
                        Rectangle { y: 4 * tip.unit; width: parent.width; height: 1; color: Theme.glassLine }
                    }
                }
            }
        }
    }
}
