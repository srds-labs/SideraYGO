import "Theme.js" as Theme
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

AnimatedDialog {
    id: dialog
    objectName: "connectionDialog"
    title: session.joined ? "房间" : "联机"
    modal: true; closePolicy: Popup.NoAutoClose
    width: 720; height: Math.min(!session.joined && tabs.currentIndex===0 ? 455 : 650,parent.height-32)
    property var session: client.session
    property var decks: []
    property var lists: []
    property int kickSeat: -1
    readonly property bool localRoom: tabs.currentIndex===1 && localHost.checked
    readonly property bool playing: session.inDuel || session.siding
    readonly property bool lobbyEditable: session.joined && !playing && !(session.info.gameNumber>0)
    readonly property bool needsLeaveConfirmation: !session.observer && (session.siding || (session.inDuel && !session.info.finished))
    signal editDeckRequested()
    onOpened: {decks=client.deckFiles();lists=client.banlists()}
    onPlayingChanged: if(playing)dialog.close()
    onClosed: {leaveConfirm.close();kickConfirm.close()}
    Connections {target:dialog.session;function onChanged(){if(!dialog.session.joined)leaveConfirm.close()}}
    ColumnLayout {
        anchors.fill: parent; spacing: 10
        TabBar {
            id: tabs; objectName: "roomTabs"; visible: !dialog.session.joined; Layout.fillWidth:true
            TabButton {text:"加入房间"}
            TabButton {text:"创建房间"}
        }
        GridLayout {
            visible: !dialog.session.joined; enabled: !dialog.session.active && !client.engine.busy
            columns: 4; Layout.fillWidth:true
            Label {text:"服务器"}
            TextField {id:address;objectName:"serverAddress";Layout.fillWidth:true;text:"mygo.superpre.pro";enabled:!dialog.localRoom}
            Label {text:"端口"}
            TextField {id:port;Layout.preferredWidth:80;text:dialog.localRoom?"7911":"888";validator:IntValidator{bottom:1;top:65535}}
            Label {text:"昵称"}
            TextField {id:nickname;objectName:"playerNickname";Layout.fillWidth:true;maximumLength:19;text:"Player"}
            Label {text:"房间密码"}
            TextField {id:password;Layout.fillWidth:true;echoMode:TextInput.Normal;maximumLength:19;placeholderText:tabs.currentIndex===0?"房间名或入房参数":"可留空"}
        }
        CheckBox {id:spectate;objectName:"spectateCheckBox";visible:!dialog.session.joined && tabs.currentIndex===0;text:"以观战方式加入";checked:false;enabled:!dialog.session.active}
        CheckBox {id:localHost;objectName:"localHostCheckBox";visible:!dialog.session.joined && tabs.currentIndex===1;text:"在本机创建房间（局域网）";checked:true;enabled:!dialog.session.active && !client.engine.busy}
        GridLayout {
            visible: !dialog.session.joined && tabs.currentIndex===1;enabled:!dialog.session.active;Layout.fillWidth:true;columns:4
            Label {text:"房间名称"}
            TextField {id:roomName;Layout.fillWidth:true;maximumLength:19;text:"我的房间"}
            Label {text:"对战模式"}
            ComboBox {id:mode;model:["单局","比赛（三局两胜）"];Layout.fillWidth:true}
            Label {text:"禁限卡表"}
            ComboBox {id:banlist;Layout.fillWidth:true;Layout.columnSpan:3;model:dialog.lists;textRole:"name"}
            Label {text:"卡片范围"}
            ComboBox {id:rule;model:["OCG","TCG","先行卡","自定义","OCG / TCG","全部"];currentIndex:4;Layout.fillWidth:true}
            Label {text:"初始 LP"}
            SpinBox {id:life;from:1;to:999999;value:8000;editable:true}
            Label {text:"起始手牌"}
            SpinBox {id:hand;from:0;to:60;value:5;editable:true}
            Label {text:"每回合抽卡"}
            SpinBox {id:draw;from:0;to:60;value:1;editable:true}
            Label {text:"时限（秒）"}
            SpinBox {id:time;from:0;to:9999;value:180;editable:true}
            CheckBox {id:noCheck;text:"不检查卡组"}
            CheckBox {id:noShuffle;text:"不洗切卡组"}
        }
        RowLayout {
            Layout.fillWidth:true
            UiButton {
                primary: true
                objectName:"joinRoomButton";text:tabs.currentIndex===0?"加入房间":"创建房间"
                visible:!dialog.session.joined;enabled:!dialog.session.active && !client.engine.busy
                onClicked:{
                    if(tabs.currentIndex===0)dialog.session.join(address.text,Number(port.text),nickname.text,password.text,spectate.checked)
                    else {
                        const settings={mode:mode.currentIndex,rule:rule.currentIndex,lp:life.value,hand:hand.value,draw:draw.value,time:time.value,
                            banlist:banlist.currentIndex>=0?dialog.lists[banlist.currentIndex].hash:0,noCheck:noCheck.checked,noShuffle:noShuffle.checked}
                        if(dialog.localRoom)client.engine.hostRoom(Number(port.text),nickname.text,roomName.text,password.text,settings)
                        else dialog.session.createRoom(address.text,Number(port.text),nickname.text,roomName.text,password.text,settings)
                    }
                }
            }
            UiButton {
                objectName:"leaveRoomButton";text:dialog.session.joined?"离开房间":"取消连接";visible:dialog.session.active
                onClicked:{if(dialog.needsLeaveConfirmation)leaveConfirm.open();else dialog.session.leave()}
            }
            Label {text:dialog.session.status;color:Theme.own;Layout.fillWidth:true;wrapMode:Text.Wrap}
            Label {visible:dialog.session.joined;text:"观战 "+(dialog.session.info.watchers || 0);color:Theme.muted}
        }
        RowLayout {
            visible:dialog.session.joined;Layout.fillWidth:true;spacing:12
            Repeater {
                model:dialog.session.joined?dialog.session.players:[]
                delegate:Rectangle {
                    required property var modelData
                    Layout.fillWidth:true;Layout.preferredHeight:94;radius:7;color:modelData.ready?"#3b5750":Theme.input;border.color:modelData.self?Theme.own:Theme.borderSoft
                    ColumnLayout {
                        anchors.fill:parent;anchors.margins:10
                        Label {text:(modelData.name || "等待玩家加入")+(modelData.self?"（我）":"");font.bold:true;Layout.fillWidth:true;elide:Text.ElideRight}
                        RowLayout {
                            Label {visible:dialog.lobbyEditable;text:modelData.ready?"已准备":"未准备";color:modelData.ready?Theme.selected:Theme.muted;Layout.fillWidth:true}
                            UiButton {text:"移出";visible:dialog.lobbyEditable && dialog.session.host && !modelData.self && !!modelData.name;onClicked:{dialog.kickSeat=modelData.seat;kickConfirm.open()}}
                        }
                    }
                }
            }
        }
        RowLayout {
            objectName:"roomDeckControls";visible:dialog.lobbyEditable;Layout.fillWidth:true
            ComboBox {id:deck;objectName:"roomDeckList";Layout.fillWidth:true;model:dialog.decks;textRole:"name";enabled:!dialog.session.observer && !dialog.session.ready;onActivated:dialog.session.submitDeck(dialog.decks[currentIndex].file)}
            UiButton {text:"使用卡组";enabled:deck.currentIndex>=0 && !dialog.session.observer && !dialog.session.ready;onClicked:dialog.session.submitDeck(dialog.decks[deck.currentIndex].file)}
            UiButton {text:"浏览…";enabled:!dialog.session.observer && !dialog.session.ready;onClicked:deckFile.open()}
            UiButton {text:"编辑卡组";enabled:!dialog.session.ready;onClicked:dialog.editDeckRequested()}
        }
        RowLayout {
            objectName:"roomLobbyControls";visible:dialog.lobbyEditable;Layout.fillWidth:true
            UiButton {text:dialog.session.observer?"成为决斗者":"转为观战";onClicked:dialog.session.setObserver(!dialog.session.observer)}
            UiButton {text:dialog.session.ready?"取消准备":"准备";enabled:!dialog.session.observer;onClicked:dialog.session.setReady(!dialog.session.ready)}
            UiButton {text:"开始对战";visible:dialog.session.host;enabled:dialog.session.players.length>=2 && dialog.session.players.every(p=>p.ready);onClicked:dialog.session.startDuel()}
        }
        Label {visible:!!dialog.session.error;text:dialog.session.error;color:Theme.error;wrapMode:Text.Wrap;Layout.fillWidth:true}
        Label {visible:client.engine.busy || client.engine.hosting || !!client.engine.error;text:client.engine.error || client.engine.status;color:client.engine.error?Theme.error:Theme.own;wrapMode:Text.Wrap;Layout.fillWidth:true}
        ScrollView {
            Layout.fillWidth:true;Layout.fillHeight:true;clip:true
            TextArea {text:dialog.session.messages.join("\n");readOnly:true;activeFocusOnPress:false;cursorVisible:false;cursorDelegate:Item{} wrapMode:TextEdit.Wrap;color:Theme.secondary;font.pixelSize:12;background:null}
        }
        UiButton {text:"返回场地";onClicked:dialog.close()}
    }
    FileDialog {id:deckFile;title:"选择本局卡组";nameFilters:["YGOPro 卡组 (*.ydk)"];onAccepted:dialog.session.submitDeck(selectedFile)}
    Connections {
        target:client
        function onRoomDeckStored(file) {
            if(!dialog.visible)return
            dialog.decks=client.deckFiles()
            deck.currentIndex=dialog.decks.findIndex(d=>String(d.file)===String(file))
        }
    }
    AnimatedDialog {
        id:kickConfirm;width:320;modal:true;title:"移出这位玩家？"
        parent: dialog.parent
        presentationCenter: dialog.presentationCenter
        RowLayout {UiButton {text:"取消";onClicked:kickConfirm.close()} UiButton {text:"移出房间";onClicked:{dialog.session.kickPlayer(dialog.kickSeat);kickConfirm.close()}}}
    }
    AnimatedDialog {
        id:leaveConfirm;objectName:"leaveRoomConfirm";width:360;modal:true;title:"离开当前对战？"
        parent: dialog.parent
        presentationCenter: dialog.presentationCenter
        closePolicy:Popup.NoAutoClose;rightClickEnabled:true;onRightClicked:close()
        ColumnLayout {
            anchors.fill:parent
            Label {text:"离开会断开当前对战连接。";Layout.fillWidth:true;wrapMode:Text.Wrap}
            RowLayout {
                UiButton {objectName:"leaveRoomCancel";text:"返回";onClicked:leaveConfirm.close()}
                UiButton {text:"离开房间";onClicked:{leaveConfirm.close();dialog.session.leave()}}
            }
        }
    }
}
