import QtQuick
import "Theme.js" as Theme

Item {
    id: header
    readonly property alias logo: wordmark
    required property real sideInset
    readonly property bool compact: width < 1320
    required property bool replayEnabled
    property bool editEnabled: true
    required property bool searchEnabled
    signal editRequested()
    signal searchRequested()
    signal replayRequested()
    signal settingsRequested()

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "#99112242" }
            GradientStop { position: 0.67; color: "#81061736" }
            GradientStop { position: 1; color: "#00081837" }
        }
    }
    Image {
        id: wordmark
        objectName: "homeLogo"
        source: "art/sidera-wordmark.png"
        width: 182; height: 51
        anchors.centerIn: parent
        fillMode: Image.PreserveAspectFit
        mipmap: true
    }
    Repeater {
        model: 2
        delegate: Item {
            required property int index
            visible: wordmark.visible
            width: header.compact ? 51 : Math.min(126, (header.width - 1120) / 2)
            height: header.height
            x: wordmark.x + (index ? wordmark.width + 9 : -width - 9)
            rotation: index ? 180 : 0
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width; height: 1
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: 1; color: "#af9eeaff" }
                }
            }
            Rectangle { x: parent.width - 4; anchors.verticalCenter: parent.verticalCenter; width: 5; height: 5; rotation: 45; color: "#c4efff" }
            Rectangle { x: parent.width - 12; anchors.verticalCenter: parent.verticalCenter; width: 3; height: 3; rotation: 45; color: "#90adc8fd" }
        }
    }
    component ShortcutButton: UiButton {
        id: button
        required property int glyph
        width: header.compact ? (glyph === 6 ? 72 : glyph === 5 ? 84 : 97)
                              : (glyph === 6 ? 88 : glyph === 5 ? 106 : 122)
        height: 42
        leftPadding: 0; rightPadding: 0
        background: Rectangle {
            radius: Theme.actionRadius
            color: button.down ? Theme.buttonDown : button.hovered ? Theme.buttonHover : "transparent"
            border.color: button.visualFocus ? Theme.own : "transparent"
            Behavior on color { ColorAnimation { duration: 100 } }
            Rectangle {
                visible: button.glyph !== 4
                width: 1; height: 16; anchors.verticalCenter: parent.verticalCenter
                color: "#324f91cf"
            }
        }
        contentItem: Item {
            opacity: button.enabled ? 1 : 0.5
            Row {
                anchors.centerIn: parent; spacing: 7
                HomeIcon {
                    glyph: button.glyph; width: 19; ink: "#90dcff"
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: button.text; color: Theme.text
                    font.family: button.font.family; font.pixelSize: 15; font.weight: Font.Medium
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }
    }
    Row {
        anchors.right: parent.right; anchors.rightMargin: header.sideInset - 6
        anchors.verticalCenter: parent.verticalCenter
        ShortcutButton { objectName: "homeEdit"; glyph: 4; text: "卡组编辑"; enabled: header.editEnabled; onClicked: header.editRequested() }
        ShortcutButton { objectName: "homeSearch"; glyph: 7; text: "卡片查询"; enabled: header.searchEnabled; onClicked: header.searchRequested() }
        ShortcutButton { objectName: "homeReplay"; glyph: 5; text: "录像库"; enabled: header.replayEnabled; onClicked: header.replayRequested() }
        ShortcutButton { objectName: "homeSettings"; glyph: 6; text: "设置"; onClicked: header.settingsRequested() }
    }
}
