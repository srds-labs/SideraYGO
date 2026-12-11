import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ApplicationWindow {
    id: startup
    width: 560; height: 310
    minimumWidth: 480; minimumHeight: 300
    visible: true
    title: "Sidera YGO"
    color: "#101823"
    font.family: "Microsoft YaHei UI"
    property string statusText: "正在检查资源…"
    property real fraction: -1
    property bool failed: false
    property bool canUseExisting: false
    property bool useExistingRequested: false
    signal retryRequested()
    signal offlineRequested()
    signal quitRequested()
    onOfflineRequested: useExistingRequested = true
    onClosing: function(event) { event.accepted = false; quitRequested() }
    ColumnLayout {
        anchors.fill: parent; anchors.margins: 30; spacing: 18
        Label { text: "Sidera YGO"; color: "#edf3ff"; font.pixelSize: 28; font.bold: true }
        Label { text: startup.canUseExisting ? "正在检查更新，也可以直接使用已有资源。" : "首次启动下载游戏资源，之后自动检查更新。"; color: "#a9bbd0"; Layout.fillWidth: true; wrapMode: Text.WordWrap }
        Label { objectName: "resourceStatus"; text: startup.statusText; color: startup.failed ? "#ffad9f" : "#edf3ff"; Layout.fillWidth: true; Layout.fillHeight: true; wrapMode: Text.WrapAnywhere }
        ProgressBar { objectName: "resourceProgress"; Layout.fillWidth: true; visible: !startup.failed; indeterminate: startup.fraction < 0; value: Math.max(0, startup.fraction) }
        RowLayout {
            Layout.alignment: Qt.AlignRight
            Button { objectName: "resourceOffline"; visible: startup.canUseExisting; text: "使用已有资源"; onClicked: startup.offlineRequested() }
            Button { objectName: "resourceRetry"; visible: startup.failed; text: "重试"; onClicked: startup.retryRequested() }
            Button { text: startup.failed ? "退出" : "取消"; onClicked: startup.quitRequested() }
        }
    }
}
