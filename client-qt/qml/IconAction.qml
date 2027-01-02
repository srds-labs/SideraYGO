import QtQuick
import QtQuick.Controls
import "Theme.js" as Theme

AbstractButton {
    id: action
    required property string symbol
    property bool compactCaption: false
    property bool caption: false
    property bool iconAfter: false
    property bool primary: false
    property bool dangerous: false
    property bool outlined: false
    property color idleInk: Theme.text
    property string hint: text
    property int iconSize: 19
    property Item graphic: ControlIcon {
        anchors.centerIn: parent
        width: action.iconSize * 2; height: width; scale: 0.5
        kind: action.symbol; ink: action.ink
    }
    readonly property color accent: Theme.accent(Window.window)
    readonly property color ink: !enabled ? Theme.disabledText : primary && !dangerous && !checked ? Theme.primaryInk
        : dangerous ? Theme.danger : hovered || visualFocus ? "white" : checked ? accent : idleInk
    implicitWidth: caption ? label.implicitWidth + iconSize + (compactCaption ? 12 : 30) : 34
    implicitHeight: 34
    hoverEnabled: true
    font.pixelSize: 14
    Accessible.name: text
    ToolTip.visible: hovered && hint.length > 0 && (!caption || hint !== text)
    ToolTip.delay: 320
    ToolTip.text: hint
    background: GlassAction {
        control: action
        primary: action.primary
        dangerous: action.dangerous
        outlined: action.outlined
    }
    contentItem: Item {
        Row {
            anchors.centerIn: parent
            spacing: 7
            layoutDirection: action.iconAfter ? Qt.RightToLeft : Qt.LeftToRight
            Item {
                anchors.verticalCenter: parent.verticalCenter
                width: action.iconSize; height: width
                children: [action.graphic]
            }
            Text {
                id: label
                visible: action.caption
                anchors.verticalCenter: parent.verticalCenter
                text: action.text; color: action.ink; font: action.font
            }
        }
    }
}
