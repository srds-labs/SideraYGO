import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme

Switch {
    property color accent: Theme.accent(Window.window)
    id:toggle
    property bool compact: false
    property bool flush: false
    property bool followTrack: false
    property real progress: checked ? 1 : 0
    Behavior on progress {
        enabled: toggle.visible
        NumberAnimation {
            duration: toggle.followTrack ? 175 : 100
            easing.type: toggle.followTrack ? Easing.OutCubic : Easing.Linear
        }
    }
    implicitHeight:36
    Layout.fillWidth:true
    Layout.preferredWidth:1
    leftPadding: compact ? 0 : 12
    rightPadding: compact ? 40 : flush ? 46 : 56
    hoverEnabled:true
    background:Rectangle {
        radius:4
        color:toggle.hovered ? Theme.buttonHover : "transparent"
        border.color:toggle.visualFocus ? toggle.accent : "transparent"
    }
    indicator:Rectangle {
        width: toggle.compact ? 32 : toggle.flush ? 39 : 42
        height: toggle.compact ? 18 : toggle.flush ? 21 : 22
        radius: height/2
        x: toggle.width-width-(toggle.compact || toggle.flush ? 0 : 12)
        y: (toggle.height-height)/2
        color: !toggle.followTrack && toggle.checked ? toggle.accent : toggle.compact ? Qt.alpha(Theme.secondary,0.22) : Theme.input
        border.color: !toggle.followTrack && toggle.checked ? toggle.accent : toggle.compact ? Qt.alpha(Theme.secondary,0.44) : Theme.border
        Rectangle {
            visible: toggle.followTrack && toggle.progress > 0
            height: parent.height
            width: height + (parent.width - height) * toggle.progress
            radius: height / 2
            color: toggle.accent
            opacity: Math.min(1, toggle.progress * 2)
        }
        Rectangle {
            width: parent.height-6; height: width; radius: width/2; y: 3
            x: 3 + (parent.width - width - 6) * toggle.progress
            color: toggle.checked ? Theme.primaryInk : toggle.compact ? Theme.secondary : Theme.muted
            Behavior on color { enabled: toggle.followTrack && toggle.visible; ColorAnimation { duration: 140 } }
        }
    }
    contentItem:Text {text:toggle.text;color:Theme.text;font.pixelSize:toggle.flush ? 15 : 14;verticalAlignment:Text.AlignVCenter}
}
