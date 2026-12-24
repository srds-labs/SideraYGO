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
    function railFor(w) { return Math.max(212, Math.min(252, w * 0.175)) }
    function insetFor(w) { return w<1320 ? 10 : 24 }
    readonly property real rail: railFor(width)
    readonly property real inset: insetFor(width)
    readonly property real rowHeight: Math.min(49.5, (height - board.y - 59 - 112)/10)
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
        radius: 10; border.color:"#416fa9e1"
        gradient: Gradient {
            GradientStop { position:0; color:"#e2192f52" }
            GradientStop { position:0.5; color:"#da112040" }
            GradientStop { position:1; color:"#df0a1832" }
        }
        Hair {}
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
        width:root.rail; x:root.inset; y:74
        height:59+10*root.rowHeight
        readonly property bool narrow: width<225
        readonly property var rows: root.feed.players.slice(root.page*10,root.page*10+10)
        HomeIcon { objectName:"rankingTrophy";glyph:3;ink:"#ffda91";width:board.narrow?19:22;x:board.narrow?9:12;y:(51-height)/2 }
        Caption { x:board.narrow?34:40; height:51;text:"天梯排行";font.bold:true;font.pixelSize:board.narrow?15:17 }
        Row {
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
                    Rectangle { visible:parent.current;anchors.horizontalCenter:parent.horizontalCenter;y:45;width:27;height:2;radius:1;color:"#89defc" }
                    Hit { objectName:"rankPage"+parent.index;onClicked:root.page=parent.index }
                }
            }
        }
        Hair { y:50 }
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
                readonly property real leftInset: thumbnail.x+thumbnail.width+(board.narrow?6:9)
                y:54+index*height;width:board.width;height:root.rowHeight
                Rectangle {
                    visible:row.place<=3;x:1;width:parent.width-2;height:parent.height-1
                    gradient:Gradient {
                        orientation:Gradient.Horizontal
                        GradientStop { position:0;color:Qt.alpha(row.hue,row.place===1?0.16:0.09) }
                        GradientStop { position:0.75;color:Qt.alpha(row.hue,0.02) }
                        GradientStop { position:1;color:"transparent" }
                    }
                }
                NumberLabel { x:board.narrow?1:4;y:1;width:26;height:parent.height;text:row.place;color:row.hue }
                Item {
                    id:thumbnail
                    x:board.narrow?28:32;y:(parent.height-height)/2
                    width:board.narrow?29:35;height:width;clip:true
                    CardImage {
                        id:art
                        objectName:"rankArt"+row.index
                        thumbnail:true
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
                    x:row.leftInset;y:2;width:points.x-x-6;height:parent.height/2;text:row.modelData.player
                    font.pixelSize:board.narrow?14:15;fontSizeMode:Text.HorizontalFit;minimumPixelSize:12
                    font.weight:row.place<=3?Font.DemiBold:Font.Medium
                    horizontalAlignment:Text.AlignLeft;color:row.place===1?row.hue:Theme.text
                }
                Caption {
                    x:row.leftInset;y:parent.height/2;width:row.width-x-8;height:parent.height/2-2
                    text:row.modelData.deck;font.pixelSize:13;fontSizeMode:Text.HorizontalFit;minimumPixelSize:12;horizontalAlignment:Text.AlignLeft;color:"#abc8e6"
                }
                NumberLabel {
                    id: points
                    anchors.right:rankUnit.left;anchors.rightMargin:5;y:3;height:parent.height/2
                    text:row.modelData.score;color:row.place<=3?row.hue:"#b6dfff"
                }
                NumberLabel {id:rankUnit;objectName:"rankUnit"+row.index;anchors.right:parent.right;anchors.rightMargin:board.narrow?8:11;y:4;height:parent.height/2;text:"D.P";font.pixelSize:11;font.bold:false;color:"#a4bdd8"}
                Hair {visible:row.index<9;y:parent.height-0.5;opacity:0.57}
                Hit {
                    objectName:"rankEntry"+row.index
                    tip:row.modelData.player+" · "+row.modelData.deck
                    onClicked: if(row.modelData.link)root.deckRequested(row.modelData)
                               else root.warn("暂时没有可查看的牌表")
                }
            }
        }
        Caption {
            width:parent.width;visible:!!text;height:38
            y:board.rows.length?parent.height:parent.height/2
            text:root.feed.rankStatus; color:Theme.secondary;font.pixelSize:14
            Hit {onClicked:root.feed.retry()}
        }
    }
    Glass {
        id:watch
        objectName:"watchPanel"
        width:root.rail;anchors.right:parent.right;anchors.rightMargin:root.inset
        y:165
        readonly property real pitch: 106
        height:57+pitch*3
        Rectangle {
            x:15;y:18;width:16;height:16;radius:8;color:"#256df5df"
            Rectangle {anchors.centerIn:parent;width:7;height:7;radius:4;color:root.feed.games.length?"#76f4d5":Theme.muted}
        }
        Caption {x:37;height:52;text:"天梯观战";font.bold:true;font.pixelSize:board.narrow?15:17}
        Caption {anchors.right:parent.right;anchors.rightMargin:14;height:52;color:"#b4d9fa";font.pixelSize:14;text:"全部 "+root.feed.games.length+"  ›"}
        Item {width:parent.width;height:52;Hit {objectName:"allGames";onClicked:root.listRequested()}}
        Hair {y:51}
        Repeater {
            model:root.feed.games.slice(0,3)
            delegate: Item {
                id:duo
                required property int index
                required property var modelData
                y:52+index*height;width:watch.width;height:watch.pitch
                Repeater {
                    model:duo.modelData.sides
                    delegate: Item {
                        id:side
                        required property int index
                        required property var modelData
                        x:13;y:duo.height/2-14+(index-0.5)*36;width:duo.width-26;height:28
                        Rectangle {x:1;y:8;width:3;height:12;radius:1.5;color:side.index?"#d7aeff":"#8addff"}
                        Caption {x:12;height:28;width:parent.width-42-(rating.visible?rating.width+6:0);text:side.modelData.name;fontSizeMode:Text.HorizontalFit;minimumPixelSize:12;font.weight:Font.Medium;horizontalAlignment:Text.AlignLeft}
                        Row {
                            id:rating
                            anchors.right:parent.right;anchors.rightMargin:31;height:28;spacing:4
                            visible:side.modelData.score!==undefined
                            NumberLabel {height:30;text:side.modelData.score??"";color:"#ffdb96"}
                            NumberLabel {objectName:"watchUnit"+duo.index+"-"+side.index;height:30;text:"D.P";color:"#ccbd9e";font.pixelSize:11;font.bold:false}
                        }
                    }
                }
                WatchEye {x:parent.width-33;anchors.verticalCenter:parent.verticalCenter}
                Hair {y:height-1}
                Hit {
                    objectName:"watchGame"+duo.index
                    tip:duo.modelData.sides.map(s=>s.name).join("  VS  ")
                    onClicked:root.watchRequested(duo.modelData)
                }
            }
        }
        Caption {
            anchors.centerIn:parent;visible:!!text;width:parent.width;height:40;color:Theme.secondary;font.pixelSize:14
            text:root.feed.roomStatus
            Hit {onClicked:root.feed.retry()}
        }
        Caption {
            width:parent.width;height:42;y:parent.height+5;visible:!!text
            text:root.problem;font.pixelSize:14;wrapMode:Text.Wrap
        }
    }
}
