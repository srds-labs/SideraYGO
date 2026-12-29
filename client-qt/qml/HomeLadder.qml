import QtQuick
import QtQuick.Controls
import "Theme.js" as Theme
import "CardGeometry.js" as Geometry

Item {
    id: root
    objectName: "homeLadder"
    property var feed: client.mycard.ladder
    property bool canOpen: true
    property bool active: false
    required property bool inStudy
    readonly property bool rankingVisible: ranking.visible
    onRankingVisibleChanged: feed.setRankingVisible(rankingVisible)
    function openRanking() { ranking.start() }
    function resumeRanking() { ranking.open() }
    function closeRanking() { ranking.close() }
    property string problem: ""
    readonly property string notice: client.mycard.watchStatus
    onNoticeChanged: {
        if (!notice) problem=""
        else if (client.mycard.busy) { dismiss.stop(); problem=notice }
        else warn(notice)
    }
    // 账号栏与自定义背景下的观战栏共用宽度，书房里的立牌按底图定位。
    function railFor(w) { return Math.max(216, Math.min(285, w * 0.193)) }
    function insetFor(w) { return w<1320 ? 9 : 14 }
    readonly property real rail: railFor(width)
    readonly property real inset: insetFor(width)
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
            GradientStop { position:0.25; color:"#7597afbe" }
            GradientStop { position:0.75; color:"#7597afbe" }
            GradientStop { position:1; color:"#009ee0ff" }
        }
    }
    component Hit: MouseArea {
        id: hit
        anchors.fill: parent
        enabled: root.canOpen
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        property string tip: ""
        property bool pageRow: false
        ToolTip.visible: containsMouse && !!tip
        ToolTip.text: tip
        ToolTip.delay: 450
        Rectangle {
            anchors.fill: parent
            color: hit.pressed ? "#4455acff" : "#2455acff"
            visible: hit.containsMouse && !hit.pageRow
            Rectangle { width:3; height:parent.height*0.65; radius:1.5; anchors.verticalCenter:parent.verticalCenter; color:"#8cdfff" }
        }
    }
    RankingDialog {
        id: ranking
        feed: root.feed
        onDeckRequested: entry => root.deckRequested(entry)
        onClosed: root.problem = ""
    }

    component MatchPlayer: Item {
        id: side
        required property int index
        required property int gameIndex
        required property var modelData
        readonly property string suffix: gameIndex + "-" + index
        readonly property bool high: modelData.rank > 0 && modelData.rank <= 100
        readonly property color tint: index ? "#e3bcff" : "#91e4ff"
        width: parent.width * 0.46
        height: 44
        x: index ? parent.width - width : 0
        anchors.verticalCenter: parent.verticalCenter
        Caption {
            width: parent.width; height: 23
            font.pixelSize: 16; font.bold: true
            fontSizeMode: Text.HorizontalFit; minimumPixelSize: 12
            text: side.modelData.name
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 23; spacing: side.width < 120 ? 3 : 6
            NumberLabel {
                objectName: "watchRank" + side.suffix
                height: 20; font.pixelSize: side.width < 120 ? 11 : 13
                text: side.modelData.rank > 0 ? "#" + side.modelData.rank : "—"
                color: side.high ? "#ffda91" : "#9cb7d6"
            }
            NumberLabel {
                objectName: "watchScore" + side.suffix
                text: side.modelData.score ?? "—"
                font.pixelSize: 14; color: side.tint; height: 20
            }
            NumberLabel {
                objectName: "watchUnit" + side.suffix
                text: "D.P"; font.pixelSize: 10; font.bold: false
                color: Qt.alpha(side.tint, 0.8); height: 20
                visible: Number.isFinite(side.modelData.score)
            }
        }
    }
    component PagePlayer: Item {
        id: side
        required property int index
        required property int gameIndex
        required property var modelData
        readonly property string suffix: gameIndex + "-" + index
        readonly property bool high: modelData.rank > 0 && modelData.rank <= 100
        readonly property color tint: index ? "#e3bcff" : "#91e4ff"
        required property bool lit
        width:parent.width;height:22
        y:parent.height*.5 - height*.5 + (index?11.2:-11.2)
        readonly property real start:width*.237
        readonly property real end:width-46
        Caption {
            objectName:"nickname"+side.suffix
            x:side.start; y:-.75; width:side.end-x-5
            height:parent.height
            horizontalAlignment:Text.AlignLeft
            font.family:"Noto Sans SC";font.pixelSize:14;font.weight:Font.Medium
            color:side.lit?"#ffffff":"#dce6ef"
            fontSizeMode:Text.HorizontalFit;minimumPixelSize:11
            text:side.modelData.name
        }
        NumberLabel {
            objectName:"watchRank"+side.suffix
            x:4; width:side.start-x-5
            height:22
            fontSizeMode:Text.HorizontalFit;minimumPixelSize:10
            horizontalAlignment:Text.AlignLeft
            font.pixelSize:16
            text:side.modelData.rank>0?side.modelData.rank:"—"
            color:side.high?"#ffda91":"#c8dbec"
        }
        NumberLabel {
            objectName:"watchScore"+side.suffix
            x:side.end; width:side.width-x-4;height:22
            horizontalAlignment:Text.AlignRight
            font.pixelSize:17; fontSizeMode:Text.HorizontalFit;minimumPixelSize:13
            color: side.tint;text:side.modelData.score??"—"
        }
    }
    Item {
        id: watch
        objectName: "watchPanel"
        // 沿内侧金边逐列取同一比例，排版、分隔线和鼠标区域共用一个投影。
        readonly property real leftX:153.6
        readonly property real rightX:495.36
        readonly property real margin:0.066
        readonly property real pageW:root.width+24
        readonly property real pageH:root.height+24
        function edge(x,t){
            const top=123.98+.11276*x
            const bottom=708.81-.10126*x
            return (top+(bottom-top)*t)*pageH/1080
        }
        x: root.inStudy ? leftX*pageW/1920-12 : root.inset
        y: root.inStudy ? edge(leftX,margin)-12 : 84
        width: root.inStudy ? (rightX-leftX)*pageW/1920 : root.rail
        height: root.inStudy ? edge(leftX,1-margin)-edge(leftX,margin) : root.height-204
        transform:Matrix4x4{
            matrix:{
                let w=watch.width,h=watch.height,m=watch.margin
                const l=watch.edge(watch.leftX,m)
                const tr=watch.edge(watch.rightX,m)-l,br=watch.edge(watch.rightX,1-m)-l
                return root.inStudy?Geometry.matrix([Qt.point(0,0),Qt.point(w,tr),Qt.point(w,br),Qt.point(0,h)],w,h):Qt.matrix4x4()
            }
        }
        readonly property int count: 5
        readonly property int heading:root.inStudy ? 64 : 50
        readonly property real pitch: (height-heading)/count
        Rectangle {
            anchors.fill: parent; anchors.margins: -6
            visible: !root.inStudy; color: "#eb0a1930"; border.color: "#504190c2"
        }
        WatchEye { gold: root.inStudy; x: root.inStudy ? 4 : 8; y: root.inStudy ? 12 : 15 }
        Caption {
            x: root.inStudy ? 31 : 36; height: root.inStudy ? 44 : 50
            text: "天梯观战"
            color: root.inStudy ? "#ffe8bb" : Theme.text
            font.family: root.inStudy ? "Noto Serif SC" : "Microsoft YaHei UI"
            font.weight: Font.Bold
            font.letterSpacing: root.inStudy ? 2 : 0
            font.pixelSize: root.inStudy ? 19 : 18
        }
        Caption {
            anchors.right: parent.right; anchors.rightMargin: 6
            height: root.inStudy ? 44 : 50; color: root.inStudy ? "#ddc99e" : "#edd5ae"; font.pixelSize: 14
            text: "全部 " + root.feed.games.length + "  ›"
        }
        Rectangle {
            visible: root.inStudy
            x:3; y:44; width:parent.width-6; height:1
            gradient:Gradient {
                orientation:Gradient.Horizontal
                GradientStop{position:0;color:"#22edc180"}
                GradientStop{position:.12;color:"#aae3bc80"}
                GradientStop{position:.84;color:"#9ac6a468"}
                GradientStop{position:1;color:"#20dbb778"}
            }
            Rectangle {height:3.6;width:3.6;rotation:45;color:"#ceb07a";anchors.centerIn:parent}
        }
        Item {
            visible:root.inStudy
            width:parent.width;height:20;y:46
            Caption{x:4;text:"排名";color:"#d9bf96";font.pixelSize:11; height:parent.height}
            Caption{x:parent.width*.237;text:"玩家";color:"#d9bf96";font.pixelSize:11;height:parent.height}
            Caption{anchors.right:parent.right;anchors.rightMargin:5;text:"D.P";font.family:brand.name;font.weight:Font.DemiBold;color:"#d9bf96";font.pixelSize:12;objectName:"watchScoreHeading";height:parent.height}
        }
        Hair { visible: !root.inStudy; y: 49 }
        Rectangle { visible: !root.inStudy; x: 10; y: 48; width: 46; height: 2; color: "#e6c387" }
        Item { width: parent.width; height: root.inStudy ? 45 : 50; Hit { objectName: "allGames"; onClicked: root.listRequested() } }
        Repeater {
            model: root.feed.games.slice(0, watch.count)
            delegate: Item {
                id: duel
                required property var modelData
                required property int index
                width: watch.width; height: watch.pitch
                y: watch.heading + index * height
                Rectangle {
                    anchors.fill: parent
                    visible: root.inStudy && go.containsMouse
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: "#0b629aca" }
                        GradientStop { position: 0.1; color: "#48629aca" }
                        GradientStop { position: 0.9; color: "#3463a5cf" }
                        GradientStop { position: 1; color: "#095ca2bd" }
                    }
                }
                Repeater {
                    model: root.inStudy ? duel.modelData.sides : []
                    delegate: PagePlayer { gameIndex: duel.index; lit: go.containsMouse }
                }
                Repeater {
                    model: root.inStudy ? [] : duel.modelData.sides
                    delegate: MatchPlayer { gameIndex: duel.index }
                }
                Caption {
                    anchors.centerIn: parent
                    visible: !root.inStudy
                    text: go.containsMouse ? "▶" : "VS"
                    font.pixelSize: go.containsMouse ? 13 : 10
                    color: go.containsMouse ? "#9be8ff" : "#8da6be"
                }
                Hair { y: parent.height - 0.5; opacity: 0.75; visible: duel.index !== watch.count - 1 }
                Hit {
                    id: go
                    pageRow: root.inStudy
                    objectName: "watchGame" + duel.index
                    tip: duel.modelData.sides.map(s => s.name).join("  VS  ")
                    onClicked: root.watchRequested(duel.modelData)
                }
            }
        }
        Caption {
            anchors.centerIn:parent; visible:!!text && !root.feed.games.length; width:parent.width; height:40
            color:Theme.secondary; font.pixelSize:14
            text:root.feed.roomStatus
            Hit { onClicked:root.feed.retry() }
        }
        Rectangle {
            parent: ranking.visible ? ranking.contentItem : watch
            z: 2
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
