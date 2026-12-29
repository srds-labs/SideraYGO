import "Theme.js" as Theme
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

AnimatedDialog {
    id: dialog
    objectName: "connectionDialog"
    title: showSession ? "房间" : "联机"
    modal: true; focus: true
    closePolicy: session.active || client.engine.busy ? Popup.NoAutoClose : Popup.CloseOnEscape
    width: Math.min(620,parent.width-32)
    height: Math.min(showSession ? 380 : form.implicitHeight + header.implicitHeight + topPadding + bottomPadding + 10, parent.height-32)
    readonly property bool creating: tabs.currentIndex === 1
    component Section: RowLayout {
        required property string title
        Layout.fillWidth: true; Layout.topMargin: 4; spacing: 12
        Label { text: parent.title; color: Theme.accent(dialog.Window.window); font.pixelSize: 14; font.bold: true }
        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.border }
    }
    component FieldLabel: Label {
        Layout.preferredWidth: dialog.creating ? 76 : 46; color: Theme.secondary; font.pixelSize: 14
    }
    component Fields: GridLayout {
        enabled: !dialog.session.active && !client.engine.busy
        Layout.fillWidth: true; columns: 4; columnSpacing: 12; rowSpacing: 8
    }
    component Field: TextField {
        Layout.fillWidth: true; Layout.minimumWidth: 0; implicitHeight: 36
        leftPadding: 11; color: Theme.text; font.pixelSize: 14
        onTextEdited: dialog.resetFeedback()
        background: GlassInput { invalid: dialog.invalidField === parent }
    }
    component Choice: ComboBox {
        popup.closePolicy: Window.window?.windowDisplay?.dismissOnPress === false ? Popup.CloseOnEscape
            : Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
        id: combo
        popup.background: AstralGlass { floating: true; tintOpacity: 1 }
        readonly property int rowHeight: 36
        popup.height: Math.min(count, 9) * rowHeight
        popup.contentItem: GlassInput.ChoiceList { owner: combo }
        delegate: GlassInput.ChoiceRow { owner: combo; height: combo.rowHeight }
        Layout.fillWidth: true; Layout.minimumWidth: 0; implicitHeight: 36
        background: GlassInput {}
        contentItem: Label { text: combo.displayText; color: Theme.text; leftPadding: 8; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight }
        rightPadding: 30
        indicator: ControlIcon { x: combo.width-26; y: (combo.height-height)/2; width: 16; height: 16; kind: "chevron"; rotation: combo.popup.visible ? 180 : 0; ink: Theme.secondary }
    }
    component Segment: RowLayout {
        id: segment
        required property var labels
        property var symbols: []
        property int currentIndex: 0
        Layout.fillWidth: true
        Repeater {
            model: segment.labels
            delegate: IconAction {
                required property int index
                required property string modelData
                Layout.fillWidth: true; Layout.preferredWidth: 1
                caption: true; text: modelData; symbol: segment.symbols[index]
                checked: segment.currentIndex === index
                onClicked: segment.currentIndex = index
            }
        }
    }
    IconAction {
        parent: dialog.header; anchors.right: parent.right; anchors.rightMargin: 8; y: 6
        text: "关闭"; symbol: "close"; onClicked: dialog.close()
    }
    property var session: client.session
    property var account: client.mycard
    readonly property string accountName: account.loggedIn ? account.username.trim() : ""
    property string lastAccountName: ""
    property var lists: []
    readonly property bool localRoom: creating && localHost.currentIndex === 0
    readonly property bool playing: session.inDuel || session.siding
    readonly property bool needsLeaveConfirmation: !session.observer && (session.siding || (session.inDuel && !session.info.finished))
    // 收起入房表单时保留原尺寸，避免退出动画里闪过对局连接页。
    property bool showSession: false
    property bool attempted: false
    property Item invalidField: null
    property string validationError: ""
    // 本地记忆：打开对话框时从最近一次成功进入的房间回填服务器/端口/入房参数与最近昵称。
    property bool nicknameInitialized: false
    property bool historyFilled: false
    // 供测试与外部访问下拉弹层（Popup 不是可视子项，findChild 找不到）。
    readonly property var historyPopupItem: historyPopup
    function setJoinPort(value) {
        // 本机创建时 port.text 显示的是本机端口，真正的加入端口暂存在 otherPort。
        if (dialog.creating && dialog.localRoom) port.otherPort = value
        else port.text = value
    }
    function applyHistory(entry) {
        if (!entry || !entry.address) return
        address.text = entry.address
        setJoinPort(String(entry.port))
        password.drafts[0] = entry.password || ""
        if (password.modeIndex === 0) password.text = password.drafts[0]
        resetFeedback()
    }
    function resetHistoryFields() {
        address.text = "mygo.superpre.pro"
        setJoinPort("888")
        password.drafts[0] = ""
        if (password.modeIndex === 0) password.text = ""
        resetFeedback()
    }
    function resetFeedback() {
        attempted = false
        invalidField = null
        validationError = ""
    }
    function invalid(field, message) {
        invalidField = field
        validationError = message
        field.forceActiveFocus()
        field.selectAll()
    }
    onLocalRoomChanged: resetFeedback()
    function focusParameter() {
        if (opened && !creating && !showSession && joinButton.enabled) password.forceActiveFocus()
    }
    onOpened: Qt.callLater(focusParameter)
    onAboutToShow: {
        resetFeedback()
        const history = client.connectionHistory
        const saved = history && history.lastNickname ? history.lastNickname : ""
        if (!nicknameInitialized || !nickname.text.trim() || lastAccountName !== accountName) {
            // 重启后优先使用最近一次成功进房时的昵称；没有则沿用账号名或 Player。
            // 协议昵称最多 19 个 UTF-16 单元，避免截断末尾的代理对。
            nickname.text = (saved || accountName || "Player").slice(0, nickname.maximumLength).replace(/[\uD800-\uDBFF]$/, "") || "Player"
            lastAccountName = accountName
            nicknameInitialized = true
        }
        // 每次打开都回填最近一次成功进入的房间；从没有历史起保持默认值。
        if (history && history.entries && history.entries.length) {
            applyHistory(history.entries[0])
            historyFilled = true
        } else if (historyFilled) {
            resetHistoryFields()
            historyFilled = false
        }
        showSession=session.joined
        if (!showSession) lists=client.banlists()
    }
    readonly property bool inLobby: session.inLobby
    onInLobbyChanged: if (inLobby) close()
    onPlayingChanged: if(playing)dialog.close()
    onClosed: leaveConfirm.close()
    Connections {target:dialog.session;function onChanged(){if(!dialog.session.joined){dialog.showSession=false;leaveConfirm.close()}}}
    ColumnLayout {
        id: form
        anchors.fill: parent; spacing: 8
        Segment {
            id: tabs; objectName: "roomTabs"; visible: !dialog.showSession
            labels: ["加入房间","创建房间"]; symbols: ["join","new"]
            enabled: !dialog.session.active && !client.engine.busy
            onCurrentIndexChanged: { dialog.resetFeedback(); historyPopup.close(); Qt.callLater(dialog.focusParameter) }
        }
        Section { title: "连接信息"; visible: dialog.creating && !dialog.showSession }
        Fields {
            visible: !dialog.showSession
            FieldLabel { visible: dialog.creating; text: "创建位置" }
            Segment {
                id: localHost; objectName: "roomLocation"; visible: dialog.creating; Layout.columnSpan: 3
                labels: ["本机局域网","远程服务器"]; symbols: ["local","server"]
            }
            FieldLabel { visible: !dialog.localRoom; text: "服务器" }
            Field {
                id: address; objectName: "serverAddress"; visible: !dialog.localRoom
                text: "mygo.superpre.pro"; Layout.preferredWidth: 180
            }
            FieldLabel { text: "端口" }
            Field {
                id: port; objectName: "roomPort"
                Layout.preferredWidth: 180; Layout.columnSpan: dialog.localRoom ? 3 : 1
                text: "888"; validator: RegularExpressionValidator { regularExpression: /[0-9]{1,5}/ }
                property string otherPort: "7911"
                property bool local: dialog.localRoom
                onLocalChanged: {
                    const previous = text
                    text = otherPort
                    otherPort = previous
                }
            }
            FieldLabel { text: "昵称" }
            Field { id: nickname; objectName: "playerNickname"; maximumLength: 19; text: "Player"; Layout.preferredWidth: 180; Layout.columnSpan: dialog.creating ? 3 : 1 }
            FieldLabel { visible: dialog.creating; text: "房间名称" }
            Field { id: roomName; objectName: "roomName"; visible: dialog.creating; maximumLength: 19; text: "我的房间"; Layout.preferredWidth: 180 }
            FieldLabel { text: dialog.creating ? "房间密码" : "密码" }
            Field {
                id: password; objectName: "roomParameter"; maximumLength: 19
                onAccepted: if (!dialog.creating && !inputMethodComposing && joinButton.visible && joinButton.enabled)
                    joinButton.click()
                placeholderText: dialog.creating ? "可留空" : "房间名或入房参数"
                Layout.preferredWidth: 180
                rightPadding: dialog.creating ? 11 : 34
                // 入房参数可能包含房名和规则，不能沿用为新房间的密码。
                property var drafts: ["","",""]
                property int savedMode: 0
                readonly property int modeIndex: !dialog.creating ? 0 : dialog.localRoom ? 1 : 2
                onModeIndexChanged: {
                    drafts[savedMode] = text
                    savedMode = modeIndex
                    text = drafts[modeIndex]
                }
                // 「加入房间」右侧下拉：列出成功进过的服务器/端口/入房参数，点选后自动填三项。
                ControlIcon {
                    visible: !dialog.creating
                    anchors.right: parent.right; anchors.rightMargin: 9
                    anchors.verticalCenter: parent.verticalCenter
                    width: 16; height: 16; kind: "chevron"
                    rotation: historyPopup.visible ? 180 : 0
                    ink: historyHover.hovered || historyPopup.visible ? Theme.text : Theme.secondary
                }
                MouseArea {
                    id: historyHover
                    objectName: "roomParameterHistoryButton"
                    visible: !dialog.creating
                    anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom
                    width: 32
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (historyPopup.visible) historyPopup.close()
                        else { dialog.resetFeedback(); historyPopup.open() }
                    }
                }
                Popup {
                    id: historyPopup
                    objectName: "roomParameterHistoryPopup"
                    parent: password
                    x: password.width - width
                    y: password.height + 4
                    width: Math.max(password.width, 360)
                    padding: 6
                    modal: false
                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
                    background: AstralGlass { floating: true; tintOpacity: 1 }
                    // 每次打开从最新一条开始显示，不沿用上次滚动位置。
                    onOpened: if (historyScroll.contentItem) historyScroll.contentItem.contentY = 0
                    readonly property var entries: client.connectionHistory ? client.connectionHistory.entries : []
                    // Popup 的高度取自 contentItem 的隐式高度：列表高度必须同时约束 implicitHeight，
                    // 否则滚动内容会按全部行数撑开弹层。最多同时显示 6 条，其余滚动（上限 20 条）。
                    readonly property real listHeight: Math.max(1, Math.min(entries.length, 6)) * 34
                    implicitHeight: padding * 2 + contentItem.implicitHeight
                    contentItem: Column {
                        spacing: 4
                        width: historyPopup.availableWidth
                        ScrollView {
                            id: historyScroll
                            objectName: "roomParameterHistoryScroll"
                            visible: historyPopup.entries.length > 0
                            width: parent.width
                            height: historyPopup.listHeight
                            clip: true
                            contentWidth: availableWidth
                            contentHeight: historyRows.implicitHeight
                            ScrollBar.vertical: SideraScrollBar { policy: ScrollBar.AsNeeded }
                            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                            Column {
                                id: historyRows
                                width: historyScroll.availableWidth
                                spacing: 2
                                Repeater {
                                    model: historyPopup.entries
                                    delegate: Rectangle {
                                        required property var modelData
                                        required property int index
                                        objectName: "roomParameterHistoryItem-" + index
                                        width: historyRows.width; height: 32; radius: 4
                                        color: rowHover.hovered ? Theme.buttonHover : "transparent"
                                        HoverHandler { id: rowHover }
                                        Label {
                                            anchors.left: parent.left; anchors.leftMargin: 10; anchors.right: parent.right; anchors.rightMargin: 10
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: modelData.label || ""
                                            color: Theme.text; font.pixelSize: 13; elide: Text.ElideRight
                                        }
                                        MouseArea { anchors.fill: parent; onClicked: { dialog.applyHistory(modelData); historyPopup.close() } }
                                    }
                                }
                            }
                        }
                        Label {
                            visible: historyPopup.entries.length === 0
                            width: parent.width
                            text: "暂无历史记录：成功进入房间后会保存在这里"
                            color: Theme.muted; font.pixelSize: 12; wrapMode: Text.Wrap
                            leftPadding: 6; topPadding: 4; bottomPadding: 4
                        }
                        Item {
                            width: parent.width
                            height: clearButton.visible ? 34 : 0
                            UiButton {
                                id: clearButton
                                objectName: "roomParameterHistoryClear"
                                visible: historyPopup.entries.length > 0
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                text: "清除历史"; outlined: true; implicitHeight: 28; font.pixelSize: 12
                                onClicked: { client.connectionHistory.clearEntries(); historyPopup.close() }
                            }
                        }
                    }
                }
            }
            OptionSwitch { id: spectate; Layout.maximumWidth: 210; objectName: "spectateCheckBox"; visible: !dialog.creating; text: "以观战方式加入"; Layout.columnSpan: 4 }
        }
        Section { title: "房间设置"; visible: dialog.creating && !dialog.showSession }
        Fields {
            visible: dialog.creating && !dialog.showSession
            FieldLabel { text: "对战模式" }
            Segment {
                id: mode; objectName: "roomMode"; Layout.columnSpan: 3; currentIndex: 1
                labels: ["单局","比赛 · 三局两胜"]; symbols: ["play","turn-next"]
            }
            FieldLabel { text: "禁限卡表" }
            Choice { id: banlist; Layout.columnSpan: 3; model: dialog.lists; textRole: "name" }
        }
        RowLayout {
            visible: dialog.creating && !dialog.showSession
            Layout.fillWidth: true; spacing: 12
            IconAction {
                id: advanced; objectName: "roomAdvanced"
                symbol: "filter"; text: "高级规则"; caption: true; checkable: true
            }
            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.border }
        }
        Fields {
            visible: dialog.creating && advanced.checked && !dialog.showSession
            FieldLabel { text: "卡片范围" }
            Choice { id: rule; Layout.preferredWidth: 154; model: ["OCG","TCG","先行卡","自定义","OCG / TCG","全部"]; currentIndex: 4 }
            FieldLabel { text: "初始 LP" }
            NumberStepper { id: life; objectName: "roomLife"; from: 1; to: 999999; value: 8000; editable: true }
            FieldLabel { text: "起始手牌" }
            NumberStepper { id: hand; objectName: "roomHand"; from: 0; to: 60; value: 5; editable: true }
            FieldLabel { text: "每回合抽卡" }
            NumberStepper { id: draw; objectName: "roomDraw"; from: 0; to: 60; value: 1; editable: true }
            FieldLabel { text: "时限（秒）" }
            NumberStepper { id: time; objectName: "roomTime"; from: 0; to: 9999; value: 180; editable: true }
            Item { Layout.columnSpan: 2; Layout.fillWidth: true }
            RowLayout {
                Layout.columnSpan: 4; Layout.fillWidth: true; spacing: 12
                OptionSwitch { id: noCheck; text: "不检查卡组" }
                OptionSwitch { id: noShuffle; text: "不洗切卡组" }
            }
        }
        Item { Layout.fillHeight: true; visible: !dialog.showSession; implicitHeight: 2 }
        Label {
            objectName: "connectionError"
            visible: dialog.playing || !!text
            Layout.fillWidth: true; Layout.minimumWidth: 0
            Layout.preferredHeight: dialog.playing ? 24 : implicitHeight
            readonly property bool localAttempt: dialog.attempted && dialog.localRoom
            readonly property bool startingHost: localAttempt && client.engine.busy
            readonly property string failure: {
                if (!dialog.attempted || dialog.session.joined || startingHost) return ""
                if (localAttempt && client.engine.error) return client.engine.error
                return dialog.session.error
            }
            text: dialog.validationError || failure || (startingHost || client.engine.hosting ? client.engine.status : "")
            color: dialog.validationError || failure ? Theme.error : Theme.accent(dialog.Window.window)
            textFormat: Text.PlainText
            wrapMode: dialog.playing ? Text.NoWrap : Text.Wrap
            elide: dialog.playing ? Text.ElideRight : Text.ElideNone
            HoverHandler { id: roomMessageHover }
            ToolTip.visible: truncated && roomMessageHover.hovered
            ToolTip.text: text
        }
        RowLayout {
            Layout.fillWidth:true
            Label {
                text: dialog.session.active ? dialog.session.status : ""; color: Theme.accent(dialog.Window.window)
                Layout.fillWidth: true; Layout.minimumWidth: 0
                wrapMode: dialog.playing ? Text.NoWrap : Text.Wrap
                elide: dialog.playing ? Text.ElideRight : Text.ElideNone
                HoverHandler { id: roomStatusHover }
                ToolTip.visible: truncated && roomStatusHover.hovered
                ToolTip.text: text
            }
            Label {visible:dialog.showSession;text:"观战 "+(dialog.session.info.watchers || 0);color:Theme.muted}
            UiButton {
                objectName:"leaveRoomButton";text:dialog.showSession?"离开房间":"取消连接";visible:dialog.session.active
                onClicked:{if(dialog.needsLeaveConfirmation)leaveConfirm.open();else dialog.session.leave()}
            }
            UiButton {
                primary: true; implicitHeight: 38; implicitWidth: 118
                id:joinButton;objectName:"joinRoomButton";text:tabs.currentIndex===0?"加入房间":"创建房间"
                visible:!dialog.showSession;enabled:!dialog.session.active && !client.engine.busy
                onClicked:{
                    dialog.resetFeedback()
                    if (!dialog.localRoom && !address.text.trim()) return dialog.invalid(address,"请输入服务器地址")
                    if (!port.acceptableInput || Number(port.text)<1 || Number(port.text)>65535)
                        return dialog.invalid(port,"端口范围为 1–65535")
                    if (!nickname.text.trim()) return dialog.invalid(nickname,"请输入昵称")
                    dialog.attempted=true
                    if(tabs.currentIndex===0)dialog.session.joinRemembering(address.text,Number(port.text),nickname.text,password.text,spectate.checked)
                    else {
                        const settings={mode:mode.currentIndex,rule:rule.currentIndex,lp:life.value,hand:hand.value,draw:draw.value,time:time.value,
                            banlist:banlist.currentIndex>=0?dialog.lists[banlist.currentIndex].hash:0,noCheck:noCheck.checked,noShuffle:noShuffle.checked}
                        if(dialog.localRoom)client.engine.hostRoom(Number(port.text),nickname.text,roomName.text,password.text,settings)
                        else dialog.session.createRoom(address.text,Number(port.text),nickname.text,roomName.text,password.text,settings)
                    }
                }
            }
        }
        ScrollView {
            visible: dialog.showSession
            ScrollBar.vertical: SideraScrollBar {
                anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
            }
            Layout.fillWidth:true;Layout.fillHeight:true;clip:true
            TextArea {text:dialog.session.messages.join("\n");readOnly:true;activeFocusOnPress:false;cursorVisible:false;cursorDelegate:Item{} wrapMode:TextEdit.Wrap;color:Theme.secondary;font.pixelSize:12;background:null}
        }

    }
    AnimatedDialog {
        confirmation: true
        id:leaveConfirm;objectName:"leaveRoomConfirm";width:360;modal:true;title:"离开当前对战？"
        parent: dialog.parent
        presentationCenter: dialog.presentationCenter
        closePolicy:Popup.NoAutoClose
        ColumnLayout {
            anchors.fill: parent; spacing: 16
            Label { horizontalAlignment: Text.AlignHCenter; text: "离开会断开当前对战连接。"; color: Theme.secondary; font.pixelSize: 15; Layout.fillWidth: true; wrapMode: Text.Wrap }
            ConfirmationActions {
                cancelName: "leaveRoomCancel"
                confirmText: "离开房间"; confirmIcon: "exit-practice"
                onCanceled: leaveConfirm.close()
                onConfirmed: { leaveConfirm.close(); dialog.session.leave() }
            }
        }
    }
}
