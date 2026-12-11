import "Theme.js" as Theme
import QtQuick
import QtQuick.Controls

Dialog {
    id: dialog
    // 中心点使用弹窗父项坐标。大窗口放不下时只沿越界的轴平移。
    property point presentationCenter: parent ? Qt.point(parent.width / 2, parent.height / 2) : Qt.point(0, 0)
    x: presentationCenter.x - width / 2
    y: presentationCenter.y - height / 2
    margins: 8
    padding: 16
    topPadding: 12
    background: Rectangle { color: Theme.panelRaised; radius: 12; border.color: Theme.border; border.width: 1 }
    header: Rectangle {
        implicitHeight: heading.implicitHeight + 26
        color: Theme.header
        radius: 12
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 12; color: Theme.header }
        Rectangle { x: 16; y: 15; width: 3; height: 17; radius: 1.5; color: Theme.own }
        Text {
            id: heading
            x: 29; y: 12; width: parent.width - 45
            text: dialog.title; color: Theme.text; font.pixelSize: 15; font.weight: Font.DemiBold
            wrapMode: Text.Wrap
        }
    }
    property bool rightClickEnabled: false
    signal rightClicked()
    // 覆盖完整弹框，包括标题和内边距；只接收右键，左键仍交给原控件。
    MouseArea {
        parent: dialog.contentItem ? dialog.contentItem.parent : null
        anchors.fill: parent; z: 10000
        enabled: dialog.visible && dialog.rightClickEnabled
        acceptedButtons: Qt.RightButton
        onClicked: dialog.rightClicked()
    }
    enter: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 140 }
            NumberAnimation { property: "scale"; from: 0.96; to: 1; duration: 140; easing.type: Easing.OutCubic }
        }
    }
    exit: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; to: 0; duration: 90 }
            NumberAnimation { property: "scale"; to: 0.98; duration: 90 }
        }
    }
}
