import QtQuick
import QtQuick.Controls
import "Theme.js" as Theme

Item {
    id: root
    objectName: "homeLadder"
    property var feed: client.mycard.ladder
    property bool canOpen: true
    property bool active: false
    property int page: 0
    property string problem: ""
    readonly property string notice: client.mycard.watchStatus
    onNoticeChanged: {
        if (!notice) problem=""
        else if (client.mycard.busy) { dismiss.stop(); problem=notice }
        else warn(notice)
    }
    // 16:9 全屏比同屏最大化时的设计宽度更小。两栏随可用宽度缩放，保留完整信息。
    function railFor(w) { return Math.max(216, Math.min(285, w * 0.193)) }
    function insetFor(w) { return w<1320 ? 9 : 14 }
    readonly property real rail: railFor(width)
    readonly property real inset: insetFor(width)
    readonly property real rowHeight: (board.height - 59) / 10
    signal deckRequested(var entry)
    signal watchRequested(var game)
    signal listRequested()
    onActiveChanged: {
        if (active) startFeed.restart()
        else {
            startFeed.stop()
            feed.setActive(false)
            problem=""
        }
    }
    Timer { id: startFeed; interval: 200; onTriggered: if(root.active)root.feed.setActive(true) }
    Timer { id: dismiss; interval: 4000; onTriggered: root.problem="" }
    function warn(message) { problem=message; dismiss.restart() }
    FontLoader { id: brand; source: "art/Oxanium.ttf" }
    component Caption: Text {
        color: Theme.text
        font.family: "Microsoft YaHei UI"
        font.pixelSize: 15
        textFormat: Text.PlainText
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
    }
    component NumberLabel: Caption { font.family:brand.name; font.bold:true }
    component Hair: Rectangle {
        height: 1; width: parent.width
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position:0; color:"#009ee0ff" }
            GradientStop { position:0.25; color:"#399ee0ff" }
            GradientStop { position:0.75; color:"#399ee0ff" }
            GradientStop { position:1; color:"#009ee0ff" }
        }
    }
    component Glass: Rectangle {
        id: sheet
        required property color tint
        width: root.rail
        y: 78
        height: root.height - y - 14
        radius: 1
        border.color: "#304190c2"
        gradient: Gradient {
            GradientStop { position:0; color:"#d00d2647" }
            GradientStop { position:0.25; color:"#b60a1831" }
            GradientStop { position:1; color:"#c606132b" }
        }
        Rectangle {
            x:1; y:1; width:parent.width-2; height:49; radius:sheet.radius
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position:0; color:Qt.alpha(sheet.tint,0.1) }
                GradientStop { position:1; color:"#03266692" }
            }
        }
        Repeater {
            model: 2
            delegate: Item {
                required property int index
                y: index ? sheet.height : 0
                width: sheet.width
                Rectangle {
                    width:parent.width; height:1
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position:0; color:"transparent" }
                        GradientStop { position:0.5; color:"#a69cdbf6" }
                        GradientStop { position:1; color:"transparent" }
                    }
                }
                Rectangle { anchors.centerIn:parent; height:5; width:5; rotation:45; color:"#b3deff" }
            }
        }
        Hair { y:50 }
    }
    component Hit: MouseArea {
        id: hit
        anchors.fill: parent
        enabled: root.canOpen
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        property string tip: ""
        ToolTip.visible: containsMouse && !!tip
        ToolTip.text: tip
        ToolTip.delay: 450
        Rectangle {
            anchors.fill: parent
            color: hit.pressed ? "#4455acff" : "#2455acff"
            visible: hit.containsMouse
            Rectangle { width:3; height:parent.height*0.65; radius:1.5; anchors.verticalCenter:parent.verticalCenter; color:"#8cdfff" }
        }
    }
    Glass {
        id:board
        objectName:"rankingPanel"
        x:root.inset
        tint:"#ffda91"
        readonly property bool narrow: width<225
        readonly property var rows: root.feed.players.slice(root.page*10,root.page*10+10)
        readonly property bool stale: rows.length > 0 && !!root.feed.rankStatus
        HomeIcon { objectName:"rankingTrophy";visible:!board.stale;glyph:3;ink:"#ffda91";width:board.narrow?19:22;x:board.narrow?9:12;y:(51-height)/2 }
        Caption {
            visible:!board.stale
            x:board.narrow?34:40; height:51; text:"天梯排行"
            font.bold:true; font.pixelSize:board.narrow?16:18; font.letterSpacing:board.narrow?0:1
        }
        Caption {
            visible:board.stale
            width:pages.x; height:50; text:"更新失败，重试"
            font.pixelSize:14; color:Theme.secondary
            Hit { tip:root.feed.rankStatus; onClicked:root.feed.retry() }
        }
        Row {
            id:pages
            anchors.right:parent.right; anchors.rightMargin:7; spacing:1
            Repeater {
                model:2
                delegate: Item {
                    required property int index
                    width:board.narrow?49:55; height:50
                    readonly property bool current:root.page===index
                    Caption {
                        anchors.fill:parent;text:parent.index===0?"1–10":"11–20"
                        font.pixelSize:14;font.bold:parent.current;color:parent.current?"#a3ecff":"#abc1db"
                    }
                    Rectangle { visible:parent.current;anchors.horizontalCenter:parent.horizontalCenter;y:46;width:27;height:2;radius:1;color:"#8ce6ff" }
                    Hit { objectName:"rankPage"+parent.index;onClicked:root.page=parent.index }
                }
            }
        }
        WheelHandler {
            onWheel: event=>{
                if(event.angleDelta.y)root.page=event.angleDelta.y<0?1:0
                event.accepted=true
            }
        }
        Repeater {
            model:board.rows
            delegate: Item {
                id:row
                required property int index
                required property var modelData
                readonly property int place:modelData.rank
                readonly property color hue:place===1?"#ffd891":place===2?"#d6e9ff":place===3?"#ffb685":"#a6bcd7"
                readonly property real leftInset: thumbnail.x+thumbnail.width+(board.narrow?7:11)
                y:54+index*height;width:board.width;height:root.rowHeight
                Rectangle {
                    visible:row.place<=3;x:1;width:parent.width-2;height:parent.height-1
                    gradient:Gradient {
                        orientation:Gradient.Horizontal
                        GradientStop { position:0;color:Qt.alpha(row.hue,row.place===1?0.13:0.065) }
                        GradientStop { position:0.75;color:Qt.alpha(row.hue,0.02) }
                        GradientStop { position:1;color:"transparent" }
                    }
                }
                Rectangle {
                    visible:row.place<=3; x:1; width:2; height:31
                    anchors.verticalCenter:parent.verticalCenter; color:row.hue
                }
                NumberLabel {
                    x:board.narrow?0:3; width:board.narrow?28:30
                    anchors.verticalCenter:parent.verticalCenter; anchors.verticalCenterOffset:row.place<4?0:1
                    text:row.place; color:row.hue; font.pixelSize:row.place<=3?21:16
                }
                Item {
                    id:thumbnail
                    x:board.narrow?28:35;y:(parent.height-height)/2
                    width:board.narrow?30:34;height:width;clip:true
                    CardImage {
                        id:art
                        objectName:"rankArt"+row.index
                        record: {
                            const count=client.cardCount
                            let first=null
                            if(count)for(const code of row.modelData.art){
                                const card=client.cardInfo(code)
                                if(card.image)return card
                                if(!first)first=card
                            }
                            return first
                        }
                        asynchronous:true;mipmap:true;smooth:true
                        width:parent.width*45/35;height:width*1.45
                        anchors.horizontalCenter:parent.horizontalCenter;y:-parent.height*0.32
                    }
                    Caption {visible:!art.imageAvailable;anchors.fill:parent;color:Theme.secondary;font.pixelSize:13;text:row.modelData.deck.replace(/^60/,"").substring(0,2)}
                    Rectangle {anchors.fill:parent;color:"transparent";border.color:"#58c2dafa";radius:2}
                }
                Caption {
                    x:row.leftInset;y:parent.height/2-23;width:points.x-x-8;height:23;text:row.modelData.player
                    font.pixelSize:board.narrow?14:15;fontSizeMode:Text.HorizontalFit;minimumPixelSize:12
                    font.weight:row.place<=3?Font.DemiBold:Font.Medium
                    horizontalAlignment:Text.AlignLeft;color:row.place===1?row.hue:"#edf5ff"
                }
                Caption {
                    x:row.leftInset;y:parent.height/2+1;width:row.width-x-10;height:20
                    text:row.modelData.deck;font.pixelSize:13;fontSizeMode:Text.HorizontalFit;minimumPixelSize:12;horizontalAlignment:Text.AlignLeft;color:"#98badb"
                }
                NumberLabel {
                    id: points
                    objectName:"rankUnit"+row.index
                    anchors.right:parent.right;anchors.rightMargin:13;y:parent.height/2-22;height:23;font.pixelSize:16
                    text:row.modelData.score;color:row.place<=3?row.hue:"#b1d0ee"
                }
                Hair {visible:row.index<9;y:parent.height-0.5;opacity:0.52}
                Hit {
                    objectName:"rankEntry"+row.index
                    tip:row.modelData.player+" · "+row.modelData.deck
                    onClicked: if(row.modelData.link)root.deckRequested(row.modelData)
                               else root.warn("暂时没有可查看的牌表")
                }
            }
        }
        Caption {
            anchors.centerIn: parent
            visible: !board.rows.length && !!text
            width:parent.width; height:38
            text:root.feed.rankStatus; color:Theme.secondary; font.pixelSize:14
            Hit { onClicked:root.feed.retry() }
        }
    }
    component Versus: Item {
        width:24; height:20
        Canvas {
            width:192; height:120; scale:parent.width/width
            anchors.centerIn:parent
            onPaint: {
                const c = getContext("2d")
                c.reset()
                c.scale(6, 6)
                const grad = c.createLinearGradient(6, 2, 14, 18)
                grad.addColorStop(0, "#c7f7ff")
                grad.addColorStop(0.4, "#b6dfff")
                grad.addColorStop(0.53, "#f0f7ff")
                grad.addColorStop(1, "#b49cec")
                function poly(pts) {
                    c.beginPath()
                    c.moveTo(pts[0], pts[1])
                    for (let i=2; i<pts.length; i+=2) c.lineTo(pts[i], pts[i+1])
                    c.closePath()
                    c.lineJoin="round"
                    c.strokeStyle="#9209172e"
                    c.lineWidth=2
                    c.stroke()
                    c.fillStyle=grad
                    c.fill()
                }
                poly([1,3,6,3,8,13,15,3,20,3,9.5,17,5.5,17])
                poly([22,3,32,3,29,6.8,22.6,6.8,21,8.5,27.2,8.5,28.8,10.5,24.2,17,
                      12.3,17,15.3,13.4,22.5,13.4,23.8,11.6,17,11.6,16,10.2])
            }
        }
    }
    component MatchPlayer: Item {
        id: side
        required property int index
        required property int gameIndex
        required property var modelData
        readonly property string suffix: gameIndex + "-" + index
        readonly property bool high: modelData.rank > 0 && modelData.rank <= 100
        readonly property color tint: index ? "#e3bcff" : "#91e4ff"
        readonly property bool wide: parent.width > 228
        width: parent.width * 0.443
        height: 96
        x: (index ? 0.774 : 0.226) * parent.width - width/2
        anchors.verticalCenter: parent.verticalCenter

        NumberLabel {
            id: rank
            objectName: "watchRank" + side.suffix
            anchors.horizontalCenter:parent.horizontalCenter
            height:20
            font.pixelSize:side.high ? 15 : 14
            font.letterSpacing:0.4
            text:side.modelData.rank > 0 ? "#" + side.modelData.rank : "—"
            color:side.high ? "#ffda91" : "#9cb7d6"
        }
        Repeater {
            model: side.high ? 2 : 0
            delegate: Rectangle {
                required property int index
                height:1; y:rank.y+10
                width:Math.min(15,(parent.width-rank.width-18)/2)
                x:index ? rank.x+rank.width+4 : rank.x-width-4
                rotation:index ? 180 : 0
                gradient:Gradient {
                    orientation:Gradient.Horizontal
                    GradientStop { position:0; color:"transparent" }
                    GradientStop { position:1; color:"#ccf4c887" }
                }
            }
        }
        Caption {
            anchors.horizontalCenter:parent.horizontalCenter
            width:parent.width-8; y:21; height:23
            font.pixelSize:side.wide ? 16 : 15
            color:"#f0f7ff"; font.weight:Font.DemiBold
            fontSizeMode:Text.HorizontalFit; minimumPixelSize:12
            text:side.modelData.name
        }
        Row {
            anchors.horizontalCenter:parent.horizontalCenter
            y:46; spacing:4
            NumberLabel {
                objectName:"watchScore"+side.suffix
                text:side.modelData.rank > 0 ? (side.modelData.score ?? "—") : "—"
                font.pixelSize:side.wide ? 17 : 16; color:side.tint; height:23
            }
            NumberLabel {
                objectName:"watchUnit"+side.suffix
                text:"D.P"; font.pixelSize:11; font.bold:false
                color:Qt.alpha(side.tint,0.76); height:23
                visible:side.modelData.rank > 0 && Number.isFinite(side.modelData.score)
            }
        }
        Caption {
            objectName:"watchRate"+side.suffix
            anchors.horizontalCenter:parent.horizontalCenter
            y:71; height:20
            color:"#abc4df"; font.pixelSize:13
            text:side.modelData.rank > 0 && Number.isFinite(side.modelData.wr) ? "胜率 "+side.modelData.wr.toFixed(1)+"%" : "胜率 —"
        }
    }
    component Game: Item {
        id: duel
        required property var modelData
        required property int index
        Rectangle {
            x:1; y:2; width:parent.width-2; height:parent.height-4
            gradient:Gradient {
                orientation:Gradient.Horizontal
                GradientStop { position:0; color:go.containsMouse ? "#533896cf" : "#1d3dabc1" }
                GradientStop { position:0.5; color:go.containsMouse ? "#431588bd" : "#00132643" }
                GradientStop { position:1; color:go.containsMouse ? "#544f6fec" : "#214d7ccb" }
            }
        }
        Repeater {
            model:duel.modelData.sides
            delegate: MatchPlayer { gameIndex:duel.index }
        }
        Item {
            anchors.centerIn:parent
            height:parent.height; width:32
            Repeater {
                model:2
                delegate:Item {
                    required property int index
                    anchors.fill:parent
                    rotation:index ? 198 : 18
                    Rectangle {
                        anchors.horizontalCenter:parent.horizontalCenter
                        height:parent.height/2-21; y:6; width:1.5
                        gradient:Gradient {
                            GradientStop { position:0; color:"transparent" }
                            GradientStop { position:1; color:index ? "#adb092df" : "#ad77cce5" }
                        }
                    }
                    Rectangle {
                        anchors.horizontalCenter:parent.horizontalCenter
                        y:parent.height/2-18
                        width:4; height:4; rotation:45; color:index ? "#c3abff" : "#85dbed"
                    }
                }
            }
            Versus {
                anchors.centerIn:parent
                opacity:0.9; visible:!go.containsMouse
            }
            Rectangle {
                anchors.centerIn:parent
                width:duel.width>228 ? 29 : 24; height:width; radius:width/2
                visible:go.containsMouse; color:"#9be8ff"
                Canvas {
                    width:36; height:36; scale:0.35; anchors.centerIn:parent
                    onPaint: {
                        const c=getContext("2d")
                        c.fillStyle="#173352"
                        c.beginPath()
                        c.moveTo(6,2)
                        c.lineTo(34,18)
                        c.lineTo(6,34)
                        c.fill()
                    }
                }
            }
        }
        Hair { y:parent.height-0.5; opacity:0.86; visible:duel.index!==watch.count-1 }
        Hit {
            id:go
            objectName:"watchGame"+duel.index
            tip:duel.modelData.sides.map(s=>s.name).join("  VS  ")
            onClicked:root.watchRequested(duel.modelData)
        }
    }

    Glass {
        id:watch
        objectName:"watchPanel"
        anchors.right:parent.right; anchors.rightMargin:root.inset
        tint:"#6bf8ce"
        readonly property int count:5
        readonly property real pitch:(height-58)/count
        Row {
            x:14; y:15; width:20; height:20; spacing:2
            Repeater {
                model:[6,13,18,10,6]
                delegate:Rectangle {
                    required property int modelData
                    width:2.4; height:modelData; radius:1.2
                    color:root.feed.games.length ? "#71f0ce" : Theme.muted
                    anchors.verticalCenter:parent.verticalCenter
                }
            }
        }
        Caption { x:42; height:50; text:"天梯观战"; font.bold:true; font.pixelSize:board.narrow?16:18 }
        Caption {
            anchors.right:parent.right; anchors.rightMargin:14
            height:50; color:"#b4d9fa"; font.pixelSize:14
            text:"全部 "+root.feed.games.length+"  ›"
        }
        Item { width:parent.width; height:50; Hit { objectName:"allGames"; onClicked:root.listRequested() } }
        Repeater {
            model:root.feed.games.slice(0,watch.count)
            delegate:Game {
                width:watch.width; height:watch.pitch
                y:53+index*height
            }
        }
        Caption {
            anchors.centerIn:parent; visible:!!text; width:parent.width; height:40
            color:Theme.secondary; font.pixelSize:14
            text:root.feed.roomStatus
            Hit { onClicked:root.feed.retry() }
        }
        Rectangle {
            visible:!!root.problem
            anchors.centerIn:parent
            width:parent.width-2; height:Math.max(42,warning.implicitHeight+16)
            color:"#f00b1831"
            MouseArea { anchors.fill:parent; onClicked:root.problem="" }
            Caption {
                id:warning
                anchors.centerIn:parent; width:parent.width-18
                text:root.problem; font.pixelSize:14; wrapMode:Text.Wrap
            }
        }
    }
}
