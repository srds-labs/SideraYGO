import "Theme.js" as Theme
import QtQuick
import QtQuick.Controls
import QtQuick.Effects

Dialog {
    id: dialog
    closePolicy: parent?.Window.window?.popupPolicy ?? (Popup.CloseOnEscape | Popup.CloseOnPressOutside)
    // 中心点使用弹窗父项坐标。大窗口放不下时只沿越界的轴平移。
    property point presentationCenter: parent ? Qt.point(parent.width / 2, parent.height / 2) : Qt.point(0, 0)
    x: presentationCenter.x - width / 2
    y: presentationCenter.y - height / 2
    margins: 8
    padding: 16
    topPadding: 12
    property bool inlineHeading: false
    property bool duelPanel:false
    property bool confirmation: false
    background: AstralGlass {
        id: surface
        floating: true
        tintOpacity: dialog.confirmation ? 0.87 : 1
        // 弹窗位于 Overlay，取样限定在下层场景的同一块区域，避免把弹窗本身采入。
        Loader {
            anchors.fill: parent
            active: dialog.confirmation && dialog.visible && surface.glass
                && !!surface.Window.window?.dialogBackdrop && GraphicsInfo.api !== GraphicsInfo.Software
            sourceComponent: Item {
                ShaderEffectSource {
                    id: capture
                    anchors.fill: parent
                    visible: false
                    sourceItem: surface.Window.window.dialogBackdrop
                    sourceRect: surface.mapToItem(sourceItem, 0, 0, surface.width, surface.height)
                    textureSize: Qt.size(Math.ceil(width), Math.ceil(height))
                }
                Rectangle {
                    id: mask
                    anchors.fill: parent
                    radius: surface.radius
                    layer.enabled: true
                    visible: false
                }
                MultiEffect {
                    anchors.fill: parent
                    source: capture
                    autoPaddingEnabled: false
                    maskEnabled: true
                    maskSource: mask
                    blurEnabled: true
                    blur: 0.82
                    blurMax: 32
                }
                Rectangle {
                    anchors.fill: parent
                    radius: surface.radius
                    color: surface.color
                    border.color: surface.border.color
                }
            }
        }
    }
    header: Item {
        implicitHeight: dialog.inlineHeading ? 10 : heading.implicitHeight + (dialog.confirmation ? 30 : 24)
        Text {
            id: heading
            visible: !dialog.inlineHeading
            horizontalAlignment: dialog.confirmation ? Text.AlignHCenter : Text.AlignLeft
            x: 18; y: dialog.confirmation ? 17 : 12; width: parent.width - 36
            text: dialog.title; color: Theme.text; font.pixelSize: Theme.titleFont; font.weight: Font.DemiBold
            wrapMode: Text.Wrap
        }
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
