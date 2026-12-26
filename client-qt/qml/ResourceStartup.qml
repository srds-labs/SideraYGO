import QtQuick
import "Theme.js" as Theme
import QtQuick.Controls
import QtQuick.Layouts

ApplicationWindow {
    id: startup
    width: 540; height: 280
    minimumWidth: 480; minimumHeight: 260
    visible: true
    title: "Sidera YGO"
    color: "#101d35"
    font.family: "Microsoft YaHei UI"
    property string statusText: "正在检查资源…"
    property string startupError: ""
    property string diagnostics: ""
    property real fraction: -1
    property bool failed: false
    property int currentPack: 0
    property int completedPacks: 0
    property string waitingPack: ""
    property bool delayed: false
    onWaitingPackChanged: {
        delayed=false
        if(waitingPack)waitTimer.restart()
        else waitTimer.stop()
    }
    Timer { id:waitTimer;interval:3000;onTriggered:startup.delayed=true }
    readonly property string recovery: {
        const missing = /^暂时无法获取(官方资源版本|(?:正式版资源|超先行卡包|录像兼容脚本)(?:清单|下载信息))，/.exec(statusText)
        if (missing) return "未能获取" + missing[1] + "，请切换网络后重试。"
        if (/下载清单|下载包名称|下载包缺少/.test(statusText))return "下载信息不完整，请稍后重试。"
        if (/创建资源目录|保存资源状态/.test(statusText))return "无法保存游戏资源，请检查安装目录的写入权限。"
        if (/磁盘|空间|写入|不可写|暂存目录|保存下载/.test(statusText))return "请检查目录写入权限和磁盘剩余空间后重试。"
        if (/无法读取资源包/.test(statusText))return "资源包已校验通过。请关闭占用文件的程序，再继续解包。"
        if (/资源包 SHA-256/.test(statusText))return "资源包校验失败，请重试下载。"
        if (/解包|解压|资源包|校验/.test(statusText))return "资源准备失败，请复制诊断并反馈。"
        if (/连接|网络|HTTP|超时/.test(statusText))return "无法连接资源服务器，请检查网络后重试。"
        if (/另一版本决斗核心/.test(statusText))return "请先更新 Sidera 客户端。"
        if (/另一个 Sidera/.test(statusText))return "请等待另一个窗口更新完成后重试。"
        return "暂时无法准备游戏资源，请稍后重试。"
    }
    signal retryRequested()
    signal quitRequested()
    onClosing: function(event) { event.accepted = false; quitRequested() }

    background: AstralGlass {
        floating: true
        radius: 0
        border.width: 0
    }
    component Action: UiButton {
        implicitHeight: 36; implicitWidth: 86
        font.pixelSize: 14
    }
    ColumnLayout {
        transformOrigin: Item.TopLeft
        scale: Math.min(startup.width / 540, startup.height / 280)
        x: 28 * scale; y: 24 * scale
        width: startup.width / scale - 56; height: startup.height / scale - 48
        spacing: 12
        Image {
            source: "art/sidera-wordmark.png"
            Layout.preferredWidth: 108; Layout.preferredHeight: 31
            fillMode: Image.PreserveAspectFit; mipmap: true
        }
        Text {
            text: startup.startupError ? "无法启动游戏" : startup.failed ? (startup.statusText.includes("无法读取资源包") ? "暂时无法打开资源包" : "资源准备未完成") : "正在准备游戏资源"
            color: "#edf3ff"; font.pixelSize: 23; font.bold: true
        }
        RowLayout {
            visible: !startup.startupError
            Layout.fillWidth:true
            Repeater {
                model:["正式版资源","超先行卡包"]
                Text {
                    required property string modelData
                    required property int index
                    readonly property bool ready:index<startup.completedPacks
                    readonly property bool active:index+1===startup.currentPack
                    Layout.fillWidth:true
                    text:modelData+"  ·  "+(ready?"已就绪":active?(startup.failed?"待重试":"处理中"):"待处理")
                    color:ready?"#89e6c8":active?(startup.failed?Theme.error:"#9de9ff"):"#b4c8e5"
                    font.pixelSize:14
                }
            }
        }
        Item { Layout.fillHeight: true }
        RowLayout {
            Layout.fillWidth: true
            Text {
                objectName: "resourceStatus"
                text: startup.startupError || (startup.failed ? startup.recovery : startup.delayed ? "正在等待"+startup.waitingPack+"下载…" : startup.statusText)
                textFormat: Text.PlainText
                color: startup.failed || startup.startupError ? Theme.error : "#edf3ff"; font.pixelSize: 15
                Layout.fillWidth: true; wrapMode: Text.WrapAnywhere; maximumLineCount: 2; elide: Text.ElideRight
            }
            Text {
                visible: !startup.failed && startup.fraction >= 0
                text: Math.round(startup.fraction*100)+"%"; color: "#9de9ff"; font.pixelSize: 15
            }
        }
        Rectangle {
            objectName: "resourceProgress"; Layout.fillWidth: true; implicitHeight: 6; radius: 3; color: "#345270"
            visible: !startup.failed && !startup.startupError; clip: true
            Rectangle {
                id: fillBar
                width: parent.width * (startup.fraction < 0 ? 0.25 : startup.fraction)
                height: parent.height; radius: 3; color: "#9de9ff"
                NumberAnimation on x {
                    running: startup.fraction < 0 && !startup.failed && !startup.startupError
                    from: -fillBar.width; to: fillBar.parent.width; duration: 1200; loops: Animation.Infinite
                    onRunningChanged: if (!running) fillBar.x = 0
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true; Layout.topMargin: 8; spacing: 10
            Action {
                objectName: "copyResourceDiagnostics"
                text: "复制诊断"
                visible: startup.failed && !!startup.diagnostics
                onClicked: {
                    report.selectAll()
                    report.copy()
                    report.deselect()
                }
                TextEdit {
                    id: report
                    visible: false
                    readOnly: true
                    textFormat: TextEdit.PlainText
                    text: "Sidera YGO · " + startup.recovery + "\n" + startup.diagnostics
                }
            }
            Item { Layout.fillWidth: true }
            Action { text: startup.startupError ? "关闭" : startup.failed ? "退出" : "取消"; onClicked: startup.quitRequested() }
            Action { objectName: "resourceRetry"; visible: startup.failed; primary: true; implicitWidth: 102; text: startup.statusText.includes("无法读取资源包") ? "继续解包" : "重试"; onClicked: startup.retryRequested() }
        }
    }
}
