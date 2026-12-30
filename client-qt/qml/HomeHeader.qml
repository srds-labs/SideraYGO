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
    required property bool exitVisible
    required property bool exitEnabled
    required property real rankOffset
    required property bool showRanking
    signal rankingRequested()
    signal editRequested()
    signal searchRequested()
    signal replayRequested()
    signal settingsRequested()
    signal exitRequested()

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "#8507162c" }
            GradientStop { position: 0.67; color: "#46061736" }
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
            visible: wordmark.visible && width >= 16 && (index || x > ranking.x + ranking.width)
            width: Math.min(126, shortcuts.x - wordmark.x - wordmark.width - 39)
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
        width: header.compact ? (glyph === 6 ? 66 : glyph === 5 ? 79 : 93)
                              : (glyph === 6 ? 86 : glyph === 5 ? 100 : 116)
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
                    glyph: button.glyph; width: 19; ink: "#f2cf91"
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
    ShortcutButton {
        id: ranking
        objectName: "homeRanking"
        anchors.verticalCenter: parent.verticalCenter
        x: header.sideInset + header.rankOffset + 4
        visible: header.showRanking
        glyph: 3; text: "天梯排行"
        onClicked: header.rankingRequested()
    }
    Row {
        id: shortcuts
        anchors.right: parent.right; anchors.rightMargin: header.sideInset - 6
        anchors.verticalCenter: parent.verticalCenter
        ShortcutButton { objectName: "homeEdit"; glyph: 4; text: "卡组编辑"; enabled: header.editEnabled; onClicked: header.editRequested() }
        ShortcutButton { objectName: "homeSearch"; glyph: 7; text: "卡片查询"; enabled: header.searchEnabled; onClicked: header.searchRequested() }
        ShortcutButton { objectName: "homeReplay"; glyph: 5; text: "录像库"; enabled: header.replayEnabled; onClicked: header.replayRequested() }
        ShortcutButton { objectName: "homeSettings"; glyph: 6; text: "设置"; onClicked: header.settingsRequested() }
        Item {
            visible: header.exitVisible
            width: 57; height: 42
            Rectangle {
                x: 5; anchors.verticalCenter: parent.verticalCenter
                width: 1; height: 19; color: "#556ba6d9"
            }
            UiButton {
                id: power
                objectName: "homeExit"
                anchors.centerIn: parent; anchors.horizontalCenterOffset: 6
                width: 42; height: 42
                text: "退出游戏"
                enabled: header.exitEnabled
                readonly property bool lit: enabled && (hovered || visualFocus || down)
                background: Rectangle {
                    radius: 6
                    color: power.lit ? Qt.alpha(Theme.danger, power.down ? 0.22 : 0.115) : "transparent"
                }
                contentItem: Item {
                    HomeIcon {
                        anchors.centerIn: parent
                        glyph: 8; width: 21
                        ink: power.lit ? Theme.danger : "#bde3ff"
                    }
                }
                Rectangle {
                    objectName: "homeExitHint"
                    visible: power.enabled && power.hovered
                    anchors.top: parent.bottom; anchors.topMargin: 6
                    anchors.right: parent.right
                    width: 84; height: 33; radius: 5
                    color: "#ef0c1a32"; border.color: "#496a88af"
                    Text { anchors.centerIn: parent; text: power.text; font.pixelSize: 15; color: Theme.text }
                }
                onClicked: header.exitRequested()
            }
        }
    }
}
