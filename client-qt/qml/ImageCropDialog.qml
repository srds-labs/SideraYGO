import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme
import "ImageCrop.js" as Crop

AnimatedDialog {
    id: dialog
    required property string prefix
    required property real aspectRatio
    property real maxFrameWidth: 356
    property color previewColor: Theme.canvas
    property real previewOpacity: 1
    property string sourcePrefix: ""
    readonly property real frameHeight: Math.min(406, Math.max(200, (parent?.height ?? 760) - 216),
                                                 maxFrameWidth / aspectRatio)
    objectName: prefix + "Dialog"
    parent: Overlay.overlay
    modal: true
    width: Math.max(388, frameHeight * aspectRatio + leftPadding + rightPadding)
    onClosed: path = ""
    signal changeFile()
    property string path
    property real zoom: 1
    property real panX: 0.5
    property real panY: 0.5
    readonly property color accent: Theme.accent(parent?.Window.window)
    readonly property bool ready: preview.status === Image.Ready
    readonly property Image photo: preview.image

    function edit(file, current) {
        const view = Crop.parse(file === Crop.parse(current).path ? current : file)
        path = view.path
        zoom = view.zoom
        panX = view.panX
        panY = view.panY
        if (!visible) open()
    }
    function resultPath() { return Crop.encode(dialog) }
    function resetCrop() {
        zoom = 1
        panX = panY = 0.5
    }
    function fraction(offset, overflow) {
        return overflow > 0.001 ? Math.max(0, Math.min(1, offset / overflow)) : 0.5
    }
    function zoomAt(value, x, y) {
        const next = Math.max(1, Math.min(4, value))
        if (next === zoom) return
        // 滚轮以指针为中心，滑杆以取景框中心为准。
        const ratio = next / zoom
        const u = fraction((x - photo.x) * ratio - x, photo.width * ratio - frame.width)
        const v = fraction((y - photo.y) * ratio - y, photo.height * ratio - frame.height)
        zoom = next
        panX = u
        panY = v
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 12
        Rectangle {
            id: frame
            Layout.alignment: Qt.AlignHCenter
            implicitHeight: dialog.frameHeight
            implicitWidth: implicitHeight * dialog.aspectRatio
            color: dialog.previewColor
            CroppedImage {
                id: preview
                anchors.fill: parent
                view: dialog
                source: !dialog.path ? "" : dialog.sourcePrefix
                    ? dialog.sourcePrefix + encodeURIComponent(dialog.path) : dialog.path
                cache: !dialog.sourcePrefix
                mipmap: !!dialog.sourcePrefix
                opacity: dialog.previewOpacity
            }
            Label {
                objectName: dialog.prefix + "Error"
                anchors.centerIn: parent
                visible: photo.status === Image.Error
                text: "无法读取图片，请换一张"
                color: Theme.secondary
            }
            MouseArea {
                objectName: dialog.prefix + "Area"
                anchors.fill: parent
                enabled: dialog.ready
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                property point last
                onPressed: mouse => last = Qt.point(mouse.x, mouse.y)
                onPositionChanged: mouse => {
                    if (!pressed) return
                    dialog.panX = dialog.fraction(last.x - mouse.x - photo.x, photo.width - width)
                    dialog.panY = dialog.fraction(last.y - mouse.y - photo.y, photo.height - height)
                    last = Qt.point(mouse.x, mouse.y)
                }
                onWheel: wheel => dialog.zoomAt(dialog.zoom * Math.pow(1.12, wheel.angleDelta.y / 120), wheel.x, wheel.y)
            }
        }
        RowLayout {
            Layout.fillWidth: true
            enabled: dialog.ready
            spacing: 10
            Label { text: "缩放"; color: Theme.secondary }
            Slider {
                id: slider
                objectName: dialog.prefix + "Zoom"
                Accessible.name: "缩放"
                Layout.fillWidth: true
                Layout.preferredHeight: 30
                from: 1; to: 4; value: dialog.zoom
                onMoved: dialog.zoomAt(value, frame.width / 2, frame.height / 2)
                padding: 0
                background: Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: slider.width; height: 4; radius: 2; color: Theme.border
                    Rectangle {
                        width: slider.visualPosition * parent.width
                        height: parent.height; radius: parent.radius; color: dialog.accent
                    }
                }
                handle: Rectangle {
                    x: slider.visualPosition * (slider.width - width)
                    anchors.verticalCenter: parent.verticalCenter
                    width: 16; height: 16; radius: 8
                    color: slider.pressed ? Theme.text : dialog.accent
                    border.width: 2; border.color: Theme.primaryInk
                }
            }
            Label {
                Layout.preferredWidth: 46; horizontalAlignment: Text.AlignRight
                text: Math.round(dialog.zoom * 100) + "%"; color: dialog.accent
            }
            IconAction {
                objectName: dialog.prefix + "Reset"
                symbol: "reset"; text: "重置取景"
                onClicked: dialog.resetCrop()
            }
        }
        RowLayout {
            Layout.fillWidth: true
            IconAction {
                symbol: "import"; caption: true; text: "换图"
                onClicked: dialog.changeFile()
            }
            Item { Layout.fillWidth: true }
            IconAction {
                objectName: dialog.prefix + "Cancel"
                symbol: "close"; caption: true; text: "取消"
                onClicked: dialog.reject()
            }
            IconAction {
                objectName: dialog.prefix + "Apply"
                symbol: "confirm"; caption: true; text: "应用"; primary: true
                enabled: dialog.ready
                onClicked: dialog.accept()
            }
        }
    }
}
