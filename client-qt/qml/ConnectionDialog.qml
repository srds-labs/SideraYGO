import "Theme.js" as Theme
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

AnimatedDialog {
    id: dialog
    objectName: "connectionDialog"
    title: showSession ? "房间" : "自定义联机"
    readonly property bool joining: !creating && !showSession
    header: Item { implicitHeight:0 }
    padding:0;topPadding:0
    background: Rectangle {
        radius:18;border.color:"#658dcaf2"
        gradient:Gradient {
            GradientStop {position:0;color:"#1a3051"}
            GradientStop {position:0.48;color:"#111f38"}
            GradientStop {position:1;color:"#0c182e"}
        }
    }
    modal: true; focus: true
    closePolicy: session.active || client.engine.busy ? Popup.NoAutoClose : Popup.CloseOnEscape
    width: Math.min(joining?858:680,parent.width-40)
    height: Math.min(showSession ? 380 : joining ? (directory.compact?502:562)+(feedback.visible?28:0)
        : form.implicitHeight+102, parent.height-42)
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
        id:input
        property string caption:""
        Layout.fillWidth: true; Layout.minimumWidth: 0; implicitHeight: dialog.joining?46:36
        Layout.topMargin:dialog.joining?29:0
        leftPadding: 12; color: Theme.text; font.pixelSize: dialog.joining?17:14
        placeholderTextColor:Theme.muted;selectByMouse:true
        Text {visible:dialog.joining;x:0;y:-27;text:input.caption;color:Theme.secondary;font.pixelSize:15}
        onTextEdited: dialog.resetFeedback()
        background: Rectangle {
            radius:8;color:Theme.input
            border.color:dialog.invalidField===input?Theme.danger:input.activeFocus?Theme.own:Theme.border
        }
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
    RowLayout {
        x:28;y:0;width:parent.width-46;height:70;spacing:13
        HomeIcon {glyph:2;ink:"#ffdfa1";Layout.preferredWidth:30;Layout.preferredHeight:30}
        Text {text:dialog.title;color:Theme.text;font.pixelSize:25;font.bold:true}
        Row {
            id:tabs; objectName:"roomTabs";visible:!dialog.showSession;spacing:22
            Layout.leftMargin:24
            property int currentIndex:0
            enabled:!dialog.session.active && !client.engine.busy
            onCurrentIndexChanged:{dialog.resetFeedback();Qt.callLater(dialog.focusParameter)}
            Repeater {
                model:["加入房间","创建房间"]
                delegate:AbstractButton {
                    required property int index
                    required property string modelData
                    width:80;height:48;hoverEnabled:true;text:modelData
                    checked:tabs.currentIndex===index;onClicked:tabs.currentIndex=index
                    contentItem:Text {
                        text:parent.text;font.pixelSize:17;font.bold:parent.checked
                        horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter
                        color:parent.checked?Theme.own:parent.hovered?Theme.text:Theme.secondary
                    }
                    Rectangle {visible:parent.checked;width:34;height:3;radius:2;anchors.horizontalCenter:parent.horizontalCenter;anchors.bottom:parent.bottom;color:Theme.own}
                }
            }
        }
        Item {Layout.fillWidth:true}
        IconAction {text:"关闭";symbol:"close";onClicked:dialog.close()}
    }
    RoomDirectory {
        id:directory;visible:dialog.joining;enabled:joinButton.enabled
        x:1;y:70;width:Math.min(348,parent.width*0.41);height:parent.height-y-14
        host:address.text;port:dialog.portNumberText;parameter:password.text
        presentationCenter:dialog.presentationCenter
        onPicked:(serverName,portText,param,joinNow)=>{
            dialog.resetFeedback()
            address.text=serverName;dialog.setPort(portText);password.text=param
            if(joinNow)joinButton.click()
            else dialog.focusParameter()
        }
        onEdited:dialog.resetFeedback()
    }
    Rectangle {visible:dialog.joining;color:Theme.borderSoft;x:directory.width;y:70;width:1;height:directory.height}
    readonly property string portNumberText:port.text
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
    function setPort(text) { port.text=text }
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
    onOpened: focusParameter()
    onAboutToShow: {
        resetFeedback()
        directory.reload()
        if (!nickname.text.trim() || lastAccountName !== accountName) {
            // 协议昵称最多 19 个 UTF-16 单元，避免截断末尾的代理对。
            nickname.text = accountName.slice(0, nickname.maximumLength).replace(/[\uD800-\uDBFF]$/, "") || "Player"
            lastAccountName = accountName
        }
        showSession=session.joined
        if (!showSession) lists=client.banlists()
    }
    readonly property bool inLobby: session.inLobby
    onInLobbyChanged: if (inLobby) close()
    onPlayingChanged: if(playing)dialog.close()
    onClosed: {
        leaveConfirm.close()
        directory.closeEditor()
        if(!creating)password.clear()
        password.drafts[0]=""
    }
    Connections {target:dialog.session;function onChanged(){if(!dialog.session.joined){dialog.showSession=false;leaveConfirm.close()}}}
    ColumnLayout {
        id: form
        anchors.fill: parent; spacing:dialog.joining?16:8
        anchors.topMargin:dialog.joining?89:72;anchors.bottomMargin:dialog.joining?24:16
        anchors.leftMargin:dialog.joining?directory.width+32:22;anchors.rightMargin:dialog.joining?32:22
        Text {visible:dialog.joining;text:"连接信息";font.pixelSize:19;font.bold:true;color:Theme.text}
        Section { title: "连接信息"; visible: dialog.creating && !dialog.showSession }
        Fields {
            visible: !dialog.showSession
            columns:dialog.joining?2:4;rowSpacing:dialog.joining?15:8;columnSpacing:dialog.joining?17:12
            FieldLabel { visible: dialog.creating; text: "创建位置" }
            Segment {
                id: localHost; objectName: "roomLocation"; visible: dialog.creating; Layout.columnSpan: 3
                labels: ["本机局域网","远程服务器"]; symbols: ["local","server"]
            }
            FieldLabel { visible: dialog.creating && !dialog.localRoom; text: "服务器" }
            Field {
                id: address; objectName: "serverAddress"; visible: !dialog.localRoom
                text: directory.presets[0].host;caption:"服务器";maximumLength:255;Layout.preferredWidth:dialog.joining?272:180
                onTextEdited:{dialog.resetFeedback();if(dialog.joining)password.clear()}
            }
            FieldLabel { visible:dialog.creating;text: "端口" }
            Field {
                id: port; objectName: "roomPort"
                Layout.preferredWidth: dialog.joining?128:180; Layout.columnSpan: dialog.localRoom ? 3 : 1
                text:String(directory.presets[0].port);caption:"端口"
                onTextEdited:{dialog.resetFeedback();if(dialog.joining)password.clear()}
                validator: RegularExpressionValidator { regularExpression: /[0-9]{1,5}/ }
                property string otherPort: "7911"
                property bool local: dialog.localRoom
                onLocalChanged: {
                    const previous = text
                    text = otherPort
                    otherPort = previous
                }
            }
            FieldLabel { visible:dialog.creating;text: "昵称" }
            Field { id: nickname;caption:"昵称"; objectName: "playerNickname"; maximumLength: 19; text: "Player"; Layout.preferredWidth: 180; Layout.columnSpan: dialog.creating ? 3 : 1 }
            OptionSwitch {
                id:spectate;objectName:"spectateCheckBox";text:"以观战方式加入";visible:dialog.joining
                flush:true;Layout.topMargin:29;Layout.minimumWidth:164
            }
            FieldLabel { visible: dialog.creating; text: "房间名称" }
            Field { id: roomName; visible: dialog.creating; maximumLength: 19; text: "我的房间"; Layout.preferredWidth: 180 }
            FieldLabel {visible:dialog.creating;text:"房间密码"}
            Field {
                id: password; objectName: "roomParameter"; maximumLength: 19
                onAccepted: if (!dialog.creating && !inputMethodComposing && joinButton.visible && joinButton.enabled)
                    joinButton.click()
                caption:"入房参数";Layout.columnSpan:dialog.joining?2:1
                echoMode:(dialog.joining?directory.concealed:!revealCreate.checked)?TextInput.Password:TextInput.Normal
                rightPadding:40;placeholderText:dialog.creating?"可留空":"房间名或密码，可留空"
                IconAction {
                    id:revealCreate;symbol:"view";text:password.echoMode===TextInput.Password?"显示":"隐藏"
                    anchors.right:parent.right;anchors.rightMargin:4;anchors.verticalCenter:parent.verticalCenter
                    checkable:dialog.creating
                    onClicked:if(dialog.joining)directory.concealed=!directory.concealed
                }
                Layout.preferredWidth: 180
                // 入房参数可能包含房名和规则，不能沿用为新房间的密码。
                property var drafts: ["","",""]
                property int savedMode: 0
                readonly property int modeIndex: !dialog.creating ? 0 : dialog.localRoom ? 1 : 2
                onModeIndexChanged: {
                    drafts[savedMode] = text
                    savedMode = modeIndex
                    text = drafts[modeIndex]
                }
            }

        }
        Section { title: "房间设置"; visible: dialog.creating && !dialog.showSession }
        Fields {
            visible: dialog.creating && !dialog.showSession
            FieldLabel { text: "对战模式" }
            Segment {
                id: mode; objectName: "roomMode"; Layout.columnSpan: 3; currentIndex: 1
                labels: ["单局","三局两胜","双打 2v2"]; symbols: ["play","turn-next","join"]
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
            id:feedback;objectName: "connectionError"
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
            text: dialog.validationError || failure || (dialog.joining && !directory.readable?"无法读取常用房间":"") || (startingHost || client.engine.hosting ? client.engine.status : "")
            color: dialog.validationError || failure ? Theme.error : Theme.accent(dialog.Window.window)
            textFormat: Text.PlainText
            wrapMode: dialog.playing ? Text.NoWrap : Text.Wrap
            elide: dialog.playing ? Text.ElideRight : Text.ElideNone
            HoverHandler { id: roomMessageHover }
            ToolTip.visible: truncated && roomMessageHover.hovered
            ToolTip.text: text
        }
        Rectangle {visible:dialog.joining;Layout.fillWidth:true;implicitHeight:1;color:Theme.borderSoft}
        RowLayout {
            Layout.fillWidth:true
            IconAction {
                visible:dialog.joining && !dialog.session.active;enabled:directory.readable
                objectName:"bookmarkRoom";symbol:"save";caption:true;text:"存为常用";font.pixelSize:16
                onClicked:{
                    dialog.resetFeedback()
                    if(!address.text.trim())return dialog.invalid(address,"请输入服务器地址")
                    if(!port.acceptableInput || Number(port.text)<1 || Number(port.text)>65535)return dialog.invalid(port,"端口范围为 1–65535")
                    directory.edit(-1)
                }
            }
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
                primary:true;implicitHeight:dialog.joining?46:38;implicitWidth:dialog.joining?156:118;font.pixelSize:17;font.bold:true
                id:joinButton;objectName:"joinRoomButton";text:tabs.currentIndex===0?"加入房间":"创建房间"
                visible:!dialog.showSession;enabled:!dialog.session.active && !client.engine.busy
                onClicked:{
                    dialog.resetFeedback()
                    if (!dialog.localRoom && !address.text.trim()) return dialog.invalid(address,"请输入服务器地址")
                    if (!port.acceptableInput || Number(port.text)<1 || Number(port.text)>65535)
                        return dialog.invalid(port,"端口范围为 1–65535")
                    if (!nickname.text.trim()) return dialog.invalid(nickname,"请输入昵称")
                    dialog.attempted=true
                    if(tabs.currentIndex===0)dialog.session.join(address.text,Number(port.text),nickname.text,password.text,spectate.checked)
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
