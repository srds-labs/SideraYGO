import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme
import "ChatEmotes.js" as Emotes

Item {
    id: panel
    property url ownAvatar
    property url opponentAvatar
    property var tagPortraits: null
    property var tagCache: null
    property bool avatarLookupEnabled: true
    readonly property var observerCache: sessionActive ? new Map() : null
    property var videoObservers: null
    readonly property bool replaying: !!session?.replayMode && !videoObservers
    readonly property int replaySteps: replaying ? session.replayLength : 0
    readonly property var observerNames: replaySteps ? session.replayObservers(1,replaySteps) : []
    readonly property var thumbnails: replaying ? new Map() : null
    function replayAvatar(name) {
        if (!replaying || !name) return null
        for (let i=0;i<observers.count;++i) {
            const face=observers.itemAt(i)
            if (face?.accountName===name) return face
        }
        return null
    }
    function observerPortraits() {
        const images=Object.create(null)
        thumbnails?.forEach((png,name)=>images[name]=png)
        return images
    }
    // 从开局即可导出尚未出现的发言。只按不同昵称加载，限制同时请求的数量。
    Repeater {
        id: observers
        readonly property int parallelism: 4
        model: Math.min(parallelism,panel.observerNames.length)
        delegate: AccountAvatar {
            id: portrait
            required property int index
            property int cursor: index
            objectName: "replayObserver-"+index
            width: 48; height: width; cornerRadius: 8; opacity: 0
            accountName: panel.observerNames[cursor] || ""
            lookupEnabled: panel.avatarLookupEnabled && !!accountName
            replayCache: panel.observerCache
            onAccountNameChanged: imageSource=""
            Timer {
                interval: 100; repeat: true
                running: !!portrait.accountName && (!!String(portrait.imageSource) || portrait.lookupEnabled)
                property int ticks: 0
                onTriggered: {
                    const png=portrait.snapshot()
                    // 查无头像时立即让给下一人。图片挂起时也不能卡住整条队列。
                    if (!png && (portrait.lookupPending || portrait.status===Image.Ready) && ++ticks<120) return
                    // 空串表示本次已确认缺图，导出时无需重新查询。
                    if (panel.thumbnails) {
                        panel.thumbnails.set(portrait.accountName,png)
                        panel.thumbnailsChanged()
                    }
                    ticks=0
                    portrait.cursor+=observers.parallelism
                }
            }
        }
    }
    required property var session
    property real contentScale: 1
    readonly property bool sessionActive: !!session?.active
    onSessionActiveChanged: if (!sessionActive) chatInput.clear()
    property var entries: session.chatEntries
    onSessionChanged: notices.clear()
    Connections {
        target: panel.session?.chatNoticeReceived ? panel.session : null
        function onChatNoticeReceived(text) { noticeView.enqueue(text) }
    }
    ListModel { id: notices }
    Rectangle {
        x: 12; y: -1; width: parent.width - 24; height: 1
        color: Theme.glassLine
    }
    ColumnLayout {
        // 外框留白不变，按实际可用宽度换行，输入框和气泡共用缩放。
        anchors.centerIn: parent
        anchors.alignWhenCentered: false
        scale: panel.contentScale
        width: (panel.width - 18) / scale
        height: (panel.height - 18) / scale
        spacing: 8
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 28
            Label { text: "聊天"; font.pixelSize: 16; font.weight: Font.DemiBold; color: Theme.text }
            Item {
                id: noticeView; objectName: "chatNoticeView"
                Layout.fillWidth: true; implicitHeight: 28
                Layout.leftMargin: 6
                clip: true
                readonly property bool connected: !!panel.session?.active
                onConnectedChanged: if (!connected) notices.clear()

                // 共用位移，后一条从右边缘或前一条末尾三字之后进入。
                property real distance: 0
                function enqueue(text) {
                    const line = text.replace(/[\r\n\u2028\u2029]+/g, " ").trim()
                    if (!line) return
                    if (!notices.count) distance = 0
                    const tail = lines.itemAt(lines.count - 1)
                    const start = tail ? Math.max(width, tail.x + tail.width + 3 * tail.font.pixelSize) : width
                    notices.append({message: line, origin: distance + start})
                }
                Repeater {
                    id: lines; objectName: "chatNoticeLines"
                    model: notices
                    Text {
                        required property string message
                        required property real origin
                        x: origin - noticeView.distance
                        anchors.verticalCenter: parent.verticalCenter
                        text: message; textFormat: Text.PlainText; wrapMode: Text.NoWrap
                        color: Theme.chatNotice; font.pixelSize: 13
                    }
                }
                FrameAnimation {
                    running: noticeView.visible && lines.count > 0
                    onTriggered: {
                        noticeView.distance += Math.min(frameTime, 0.1) * 78
                        const first = lines.itemAt(0)
                        if (first && first.x + first.width <= 0) notices.remove(0)
                    }
                }
            }
            IconAction {
                objectName: "chatReconnect"
                Layout.preferredWidth: 28; Layout.preferredHeight: 28
                visible: !!panel.session.canReconnect && panel.session.joined && !panel.session.reconnectFailed
                    && panel.session.info.waiting && panel.session.replyWaitSeconds < 0
                symbol: "reset"; text: "一键重连"
                onClicked: panel.session.reconnectDuel()
            }
            IconAction {
                objectName: "chatLatest"
                Layout.preferredWidth: 28; Layout.preferredHeight: 28
                visible: chatMessages.count > 0 && !chatMessages.atYEnd
                symbol: "latest"; text: "回到最新消息"
                Rectangle {
                    visible: chatMessages.unread
                    anchors.right: parent.right; anchors.top: parent.top
                    width: 6; height: 6; radius: 3; color: Theme.gold
                }
                onClicked: chatMessages.showLatest()
            }
        }
        HistoryList {
            firstSerial: panel.session.chatOffset || 0
            id: chatMessages; objectName: "chatMessages"
            Layout.fillWidth: true; Layout.fillHeight: true
            spacing: 5
            model: panel.entries
            delegate: Item {
                id: line
                readonly property alias message: bubbleRow.message
                required property int index
                required property var modelData
                readonly property var prior: index > 0 ? panel.entries[index - 1] : null
                // 按座位归组，不能把同名玩家或匿名观战者的消息合并。
                readonly property bool continuation: !!prior && modelData.side !== "observer"
                    && modelData.seat !== undefined && modelData.seat === prior.seat
                    && modelData.self === prior.self && modelData.author === prior.author && modelData.side === prior.side
                readonly property real gutter: 38
                width: ListView.view.width - 12
                height: bubbleRow.y + bubbleRow.height
                AccountAvatar {
                    objectName: "chatAvatar"
                    visible: !line.continuation
                    width: 30; height: width
                    cornerRadius: String(sharedSource).startsWith("data:image/png;base64,") ? 0 : 5
                    y: bubbleRow.y
                    x: bubbleRow.selfMessage ? line.width - width : 0
                    accountName: line.modelData.observerAccount || ""
                    lookupEnabled: panel.sessionActive && panel.avatarLookupEnabled && !panel.replaying && accountName.length>0
                    replayCache: panel.observerCache
                    sharedSource: {
                        if (line.modelData.side === "observer") {
                            if (!accountName) return ""
                            if (panel.videoObservers) {
                                const image=panel.videoObservers[accountName]
                                return typeof image==="string" ? image : ""
                            }
                            return panel.thumbnails?.get(accountName) || ""
                        }
                        if (panel.tagPortraits) {
                            const {seat,author}=line.modelData
                            const names=panel.session.info.tagNames
                            if (!author || !(seat>=0 && seat<4) || !names) return ""
                            // 候场可能换座或离房，旧发言不能借用新入座玩家的头像。
                            if (names[seat]!==author) return panel.tagCache?.get(author) || ""
                            return panel.tagPortraits[seat] || ""
                        }
                        const own=line.modelData.side === "own"
                        return own ? panel.ownAvatar : line.modelData.side === "opponent" ? panel.opponentAvatar : ""
                    }
                }
                ChatMessage {
                    id: bubbleRow
                    width: line.width - line.gutter
                    x: selfMessage ? 0 : line.gutter
                    y: !line.continuation && line.index > 0 ? 6 : 0
                    entry: line.modelData
                    continuation: line.continuation
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true; spacing: 6
            visible: !panel.session.replayMode
            TextField {
                id: chatInput; objectName: "chatInput"
                Layout.fillWidth: true; Layout.minimumWidth: 0
                implicitHeight: 36; maximumLength: 255
                font.pixelSize: 16; color: Theme.text
                leftPadding: 9; rightPadding: 74
                placeholderText: panel.session.watchLive === false ? "发送到直播间"
                    : panel.session.joined || panel.session.inDuel ? "输入消息" : "加入房间后聊天"
                enabled: panel.session.active && panel.session.joined && !panel.session.reconnecting
                onEnabledChanged: if (!enabled) picker.close()
                background: GlassInput {}
                function sendMessage() { if(panel.session.sendChat(text)) clear() }
                onAccepted: sendMessage()
            }
            IconAction {
                id: emoteButton; objectName: "chatEmoteButton"
                parent: chatInput; anchors.right: parent.right; anchors.rightMargin: sendButton.width
                anchors.verticalCenter: parent.verticalCenter
                width: 34; height: 32
                text: "表情"; symbol: "smile"; checked: picker.visible
                onClicked: picker.visible ? picker.close() : picker.open()
            }
            IconAction {
                id: sendButton
                parent: chatInput; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                objectName: "sendChatButton"; text: "发送"; symbol: "send"; width: 36; height: 32
                enabled: chatInput.enabled && chatInput.text.trim().length > 0
                onClicked: chatInput.sendMessage()
            }
        }
    }
    Popup {
        id: picker; objectName: "chatEmotePicker"
        parent: emoteButton
        padding: 7
        width: Math.min(panel.width - 18, 238 * panel.contentScale); height: width
        x: emoteButton.width + sendButton.width - width / panel.contentScale
        y: - (height + 8) / panel.contentScale
        focus: true
        closePolicy: panel.Window.window?.windowDisplay?.dismissOnPress === false ? Popup.CloseOnEscape
            : Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
        background: AstralGlass { floating: true }
        contentItem: Item {
            Repeater {
                model: picker.visible ? Emotes.all : []
                delegate: AbstractButton {
                    required property int index
                    required property var modelData
                    objectName: "chatEmote-" + modelData.code
                    width: picker.availableWidth / 4; height: width
                    x: (index % 4) * width; y: Math.floor(index / 4) * height
                    text: modelData.name; Accessible.name: text
                    hoverEnabled: true; padding: 5
                    background: Rectangle { radius: Theme.actionRadius; color: parent.hovered ? Theme.buttonHover : "transparent" }
                    contentItem: Image { source: parent.modelData.source; mipmap: true }
                    onClicked: if (panel.session.sendChat("&" + modelData.code)) picker.close()
                }
            }
        }
    }
    onVisibleChanged: if (!visible) picker.close()
}
