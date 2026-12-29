import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme

Rectangle {
    id: room
    objectName: "roomLobbyControls"
    required property var session
    required property bool choosingDeck
    readonly property alias chatArea: chatHost
    readonly property var seats: session.players
    readonly property bool tag: seats.length===4
    readonly property bool canStart: session.host && (tag || seats.length===2) && seats.every(p => p.name && p.ready)
    readonly property bool full: seats.every(p => p.name)
    readonly property color warm: "#ffda95"
    readonly property bool glass: Window.window?.appearance?.glass ?? true
    radius: 12
    border.color: "#589cc4ed"
    gradient: Gradient {
        GradientStop { position: 0; color: room.glass ? "#d42a355b" : "#2a355b" }
        GradientStop { position: 0.23; color: room.glass ? "#e411223d" : "#11223d" }
        GradientStop { position: 0.45; color: room.glass ? "#ed0c1c36" : "#0c1c36" }
        GradientStop { position: 1; color: room.glass ? "#c913203d" : "#13203d" }
    }
    FontLoader { id: digits; source: "art/Oxanium.ttf" }
    Rectangle {
        x: 12; width: parent.width - 24; height: 1.5
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: 0.24; color: room.warm }
            GradientStop { position: 1; color: "transparent" }
        }
    }
    RowLayout {
        x: 21; y: 14; height: 42; width: parent.width - 38; spacing: 10
        HomeIcon { glyph: 2; ink: room.warm; Layout.preferredWidth: 35; Layout.preferredHeight: 35 }
        Text { text: "联机房间"; font.pixelSize: 24; font.bold: true; color: room.warm }
        Text {
            visible: room.session.observer
            text: room.session.host ? "房主 · 观战中" : "观战中"
            font.pixelSize: 13; color: room.warm
        }
        Item { Layout.fillWidth: true }
        IconAction {
            symbol: "exit-practice"
            objectName: "roomLeave"; caption: true; text: "离开"; hint: "离开房间"
            implicitHeight: 38; font.pixelSize: 15
            onClicked: room.session.leave()
        }
    }
    Text {
        x: 25; y: 63; font.pixelSize: 15; color: "#dae4f6"
        text: (room.tag ? "双打 2v2" : room.session.info.match ? "三局两胜" : "单局") + "   ·   "
              + (room.session.info.timeLimit ? room.session.info.timeLimit + " 秒" : "不限时")
              + "   ·   观战 " + room.session.info.watchers
    }
    component Seat: Item {
        id: seat
        required property var player
        readonly property bool empty: !player.name
        readonly property bool second: player.seat === 1
        readonly property bool blue: room.session.observer ? !second : player.self
        readonly property color ink: empty ? "#a5b2cc" : blue ? "#95e6ff" : "#ffb9d5"
        readonly property color tint: empty ? "#362e3951" : blue ? "#c31b5e82" : "#b970345f"
        x: second ? parent.width - width : 0
        width: (parent.width - 50) / 2; height: parent.height
        Rectangle {
            width: parent.width; height: 1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: seat.second ? "transparent" : seat.ink }
                GradientStop { position: 1; color: seat.second ? seat.ink : "transparent" }
            }
        }
        Column {
            anchors.centerIn: parent; spacing: 5
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: !seat.empty
                text: room.session.observer ? "玩家 " + (seat.player.seat + 1)
                      : !seat.player.self ? "对方" : room.session.host ? "我方  ·  房主" : "我方"
                color: seat.ink; font.pixelSize: 13
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 5
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, Math.max(0, seat.width - 10 - (removePlayer.visible ? 27 : 0)))
                    text: seat.player.name || "等待加入"
                    textFormat: Text.PlainText; elide: Text.ElideRight
                    font.pixelSize: seat.empty ? 17 : 22; font.weight: Font.DemiBold
                    fontSizeMode: Text.HorizontalFit; minimumPixelSize: 14
                    color: seat.empty ? seat.ink : "white"
                    HoverHandler { id: nameHover }
                    ToolTip.visible: truncated && nameHover.hovered
                    ToolTip.text: text
                }
                IconAction {
                    id: removePlayer
                    anchors.verticalCenter: parent.verticalCenter
                    symbol: "remove-player"; iconSize: 15; dangerous: true
                    implicitWidth: 22; implicitHeight: 25; idleInk: "#d5c6df"
                    visible: !seat.empty && room.session.host && !seat.player.self
                    text: "移出"
                    onClicked: {
                        kickConfirm.seat = seat.player.seat
                        kickConfirm.playerName = seat.player.name
                        kickConfirm.open()
                    }
                }
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: !seat.empty; spacing: 7
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 7; height: 7; radius: 4
                    color: seat.player.ready ? "#86ffca" : "#c4cfeb"
                }
                Text {
                    text: seat.player.ready ? "已准备" : "未准备"
                    color: seat.player.ready ? "#91ffd4" : "#dae4f8"; font.pixelSize: 14
                }
            }
        }
    }
    Rectangle {
        visible:!room.tag
        x: 11; y: 104; width: parent.width - 22; height: 103; radius: 5
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: first.tint }
            GradientStop { position: 0.49; color: "#122641" }
            GradientStop { position: 0.51; color: "#1e203d" }
            GradientStop { position: 1; color: secondSeat.tint }
        }
        Seat { id: first; player: room.seats[0] }
        Seat { id: secondSeat; player: room.seats[1] }
        Text {
            anchors.centerIn: parent; text: "VS"; font.family: digits.name
            font.pixelSize: 28; font.bold: true; font.italic: true; color: room.warm
        }
    }
    Item {
        x:15;y:98;width:parent.width-30;height:178;visible:room.tag
        Repeater {
            model:room.tag?2:0
            delegate:Item {
                id:team
                required property int index
                readonly property bool own:room.session.observer?index===0:room.seats.slice(index*2,index*2+2).some(p=>p.self)
                readonly property color tone:own?Theme.own:Theme.opponent
                width:(parent.width-12)/2;height:parent.height;x:index*(width+12)
                Text {
                    anchors.horizontalCenter:parent.horizontalCenter;color:team.tone;font.pixelSize:16
                    text:room.session.observer?(team.index?"红队":"蓝队"):(team.own?"我方":"对方")
                }
                Repeater {
                    model:2
                    delegate:Rectangle {
                        id:slot
                        required property int index
                        readonly property var occupant:room.seats[team.index*2+index]||({})
                        objectName:"tagSeat"+(team.index*2+index)
                        x:0;y:30+index*71;width:parent.width;height:64;radius:6
                        readonly property bool pending: room.session.tagSeatTarget===occupant.seat
                        color:Qt.alpha(team.tone,occupant.name?0.13:pick.hovered||pending?0.19:0.035)
                        AbstractButton {
                            id:pick;objectName:"pickTagSeat"+slot.occupant.seat
                            anchors.fill:parent;visible:!slot.occupant.name
                            enabled:visible && !room.choosingDeck && !room.session.ready
                                && !room.session.readyPending && room.session.tagSeatTarget<0
                            hoverEnabled:true
                            Accessible.name:"入座 "+(slot.occupant.seat+1)
                            onClicked:room.session.changeTagSeat(slot.occupant.seat)
                            contentItem:Text {
                                text:slot.pending?"换座中…":pick.hovered?"入座":"＋  空位"
                                color:pick.enabled||slot.pending?team.tone:Theme.muted
                                font.pixelSize:16;horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter
                            }
                        }
                        Rectangle {width:2;height:parent.height;color:team.tone;opacity:slot.occupant.name?1:0.25}
                        Text {
                            id:seatName;x:12;y:8;visible:!!slot.occupant.name
                            width:parent.width-x-(kick.visible?32:8);elide:Text.ElideRight;textFormat:Text.PlainText
                            text:slot.occupant.name||"";font.pixelSize:16;font.bold:!!slot.occupant.name
                            color:slot.occupant.name?team.tone:Theme.muted
                            HoverHandler {id:over}
                            ToolTip.visible:truncated&&over.hovered;ToolTip.text:text
                        }
                        Text {
                            x:12;y:36;font.pixelSize:14;visible:!!slot.occupant.name
                            color:slot.occupant.ready?"#91ffd4":Theme.secondary
                            text:(slot.occupant.self?(room.session.host?"房主 · ":"我 · "):"")+(slot.occupant.ready?"✓ 已准备":"未准备")
                        }
                        IconAction {
                            id:kick;anchors.right:parent.right;y:3;symbol:"remove-player";dangerous:true;text:"移出"
                            implicitWidth:30;visible:!!slot.occupant.name&&room.session.host&&!slot.occupant.self
                            onClicked:{
                                kickConfirm.seat=slot.occupant.seat
                                kickConfirm.playerName=slot.occupant.name
                                kickConfirm.open()
                            }
                        }
                    }
                }
            }
        }
    }
    component RoomButton: UiButton {
        id: action
        Layout.fillWidth: true; Layout.preferredWidth: 120; Layout.preferredHeight: 45
        font.pixelSize: 17; font.weight: Font.DemiBold
        background: GlassAction { control: action; primary: action.primary; tone: room.warm }
    }
    RowLayout {
        x: 17; y: room.tag?282:230; height: 46; width: parent.width - 34; spacing: 10
        enabled: !room.choosingDeck && (!room.tag || room.session.tagSeatTarget<0)
        IconAction {
            symbol: room.session.observer ? "swap" : "view"; caption: true
            objectName: "roomRole"
            text: !room.session.observer ? "转为观战" : room.full ? "座位已满" : "成为决斗者"
            primary: room.session.observer && !room.session.host; implicitHeight: 44; font.pixelSize: 15
            Layout.preferredWidth: room.session.observer ? implicitWidth : Math.min(110, room.width * 0.28)
            Layout.alignment: Qt.AlignHCenter
            enabled: !room.session.readyPending && !(room.session.observer && room.full)
            onClicked: room.session.setObserver(!room.session.observer)
        }

        RoomButton {
            objectName: "roomReady"
            visible: !room.session.observer
            enabled: !room.session.readyPending
            primary: !room.session.ready
            text: room.session.readyPending ? "确认中…" : room.session.ready ? "取消准备" : "准备"
            onClicked: {
                if (room.session.ready) room.session.setReady(false)
                else if (room.session.submitDeckData(client.deckEditor.data)) room.session.setReady(true)
            }
        }
        RoomButton {
            objectName: "roomStart"; text: "开始对战"; primary: true
            visible: room.session.host
            enabled: visible && room.canStart && !room.session.readyPending
            onClicked: room.session.startDuel()
        }
    }
    Label {
        id: errorLabel; objectName: "roomError"
        x: 16; y: room.tag?333:281; width: room.width - 32
        visible: !!text; text: room.session.inLobby ? room.session.error : ""; textFormat: Text.PlainText
        wrapMode: Text.Wrap; color: Theme.error; font.pixelSize: 14
        horizontalAlignment: Text.AlignHCenter
    }
    Item {
        id: chatHost
        x: 10; y: Math.max(room.tag?352:300, errorLabel.visible ? errorLabel.y + errorLabel.height + 7 : 0)
        width: parent.width - 20; height: Math.max(0, parent.height - y - 11)
    }
    AnimatedDialog {
        confirmation: true
        id: kickConfirm
        property int seat: -1
        property string playerName
        parent: Overlay.overlay
        width: 320; modal: true; title: "移出这位玩家？"
        ColumnLayout {
            anchors.fill: parent; spacing: 16
            Label {
                horizontalAlignment: Text.AlignHCenter
                text: kickConfirm.playerName; textFormat: Text.PlainText; elide: Text.ElideRight
                Layout.fillWidth: true; color: Theme.secondary; font.pixelSize: 15
            }
            ConfirmationActions {
                cancelText: "取消"
                confirmText: "移出房间"; confirmIcon: "remove-player"
                onCanceled: kickConfirm.close()
                onConfirmed: { room.session.kickPlayer(kickConfirm.seat); kickConfirm.close() }
            }
        }
    }
    onVisibleChanged: if (!visible) kickConfirm.close()
    onSeatsChanged: if (kickConfirm.visible && seats[kickConfirm.seat]?.name !== kickConfirm.playerName) kickConfirm.close()
}
