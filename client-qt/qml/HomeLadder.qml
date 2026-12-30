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
        width: parent.width
        height: parent.height * 0.36
        y: parent.height * (index ? 0.52 : 0.16)
        Caption {
            objectName: "nickname" + side.suffix
            x: parent.width * 0.26
            width: parent.width * 0.48
            height: parent.height
            font.family: "Microsoft YaHei UI"
            font.pixelSize: Math.max(13, Math.round(20 * watch.unit))
            font.weight: Font.Medium
            color: side.lit ? "white" : "#e3ebf1"
            text: side.modelData.name
        }
        Caption {
            id: rank
            objectName: "watchRank" + side.suffix
            x: parent.width * 0.058
            width: parent.width * 0.19
            height: parent.height
            font.family: "Cambria"
            font.bold: true
            font.pixelSize: Math.round((side.modelData.rank > 9999 ? 23 : 28) * watch.unit)
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 10
            text: side.modelData.rank > 0 ? side.modelData.rank : "—"
            color: side.high ? "#ffda91" : "#c8dbec"
            Caption {
                objectName: "watchHash" + side.suffix
                visible: side.modelData.rank > 0
                x: (rank.width - rank.contentWidth) / 2 - width - 2
                height: parent.height
                font.family: rank.font.family
                font.bold: true
                font.pixelSize: Math.max(10, Math.round(14 * watch.unit))
                text: "#"
                color: rank.color
            }
        }
        Caption {
            objectName: "watchScore" + side.suffix
            x: parent.width * 0.75
            width: parent.width * 0.20
            height: parent.height
            font.family: "Cambria"
            font.pixelSize: Math.round(28 * watch.unit)
            font.bold: true
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 13
            color: side.tint
            text: side.modelData.score ?? "—"
        }
    }
    Item {
        id: watch
        objectName: "watchPanel"
        // 胡桃木板的两条竖边保持竖直，远端缩至 94.1%。先按当前窗口布局文字，
        // 再做透视，避免不同比例的窗口把字压扁。整场点击区域也在同一平面。
        readonly property real sx: (root.width + 24) / 1920
        readonly property real sy: (root.height + 24) / 1080
        readonly property real unit: Math.min(sx, sy * 1.05)
        readonly property real depth: 1 / 0.941 - 1
        function corner(u, v) {
            const scale = 1 / (1 + depth * u / 464)
            return Qt.point((39 + u * (1 + depth) * scale) * sx - 12,
                            (395 + (183 + v - 395) * scale) * sy - 12)
        }
        readonly property point origin: corner(19,17)
        x: root.inStudy ? origin.x : root.inset
        y: root.inStudy ? origin.y : 84
        width: root.inStudy ? 426 * sx : root.rail
        height: root.inStudy ? 509 * sy : root.height - 204
        transform: Matrix4x4 {
            matrix: {
                if (!root.inStudy) return Qt.matrix4x4()
                const local = (u,v) => {
                    const p = watch.corner(u,v)
                    return Qt.point(p.x-watch.x, p.y-watch.y)
                }
                return Geometry.matrix([local(19,17),local(445,17),local(445,526),local(19,526)],
                                       watch.width,watch.height)
            }
        }
        readonly property int count: 5
        readonly property real heading: root.inStudy ? 79 * sy : 50
        readonly property real pitch: (height-heading)/count
        Rectangle {
            anchors.fill: parent; anchors.margins: -6
            visible: !root.inStudy; color: "#eb0a1930"; border.color: "#504190c2"
        }
        WatchEye { visible: !root.inStudy; x: 8; y: 15 }
        Caption {
            x: root.inStudy ? 30 * watch.sx : 36
            height: watch.heading
            text: "天梯观战"
            color: root.inStudy ? "#ffe8bb" : Theme.text
            font.family: root.inStudy ? "Noto Serif SC" : "Microsoft YaHei UI"
            font.weight: Font.Bold
            font.letterSpacing: root.inStudy ? 2 : 0
            font.pixelSize: root.inStudy ? Math.round(30 * watch.unit) : 18
        }
        Caption {
            anchors.right: parent.right
            anchors.rightMargin: root.inStudy ? 29 * watch.sx : 6
            height: watch.heading
            color: root.inStudy ? "#e2c89f" : "#edd5ae"
            font.pixelSize: root.inStudy ? Math.max(13, Math.round(19 * watch.unit)) : 14
            text: "全部 " + root.feed.games.length + "  ›"
        }
        Rectangle {
            visible: root.inStudy
            x: 24 * watch.sx; y: watch.heading; width: watch.width - 2 * x; height: 1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#aa8142" }
                GradientStop { position: 0.32; color: "#eacb91" }
                GradientStop { position: 0.78; color: "#527c5c36" }
                GradientStop { position: 1; color: "#e2b071" }
            }
            Caption {
                objectName: "watchScoreHeading"
                x: watch.width * 0.85 - parent.x - width/2
                anchors.verticalCenter: parent.verticalCenter
                text: "D.P"
                font.family: "Cambria"; font.bold: true
                font.pixelSize: Math.max(10, Math.round(14 * watch.unit))
                color: "#dec69c"
                Rectangle { z:-1; anchors.fill: parent; anchors.leftMargin:-4; anchors.rightMargin:-4; color:"#0f2431" }
            }
        }
        Hair { visible: !root.inStudy; y: 49 }
        Rectangle { visible: !root.inStudy; x: 10; y: 48; width: 46; height: 2; color: "#e6c387" }
        Item { width: parent.width; height: watch.heading; Hit { objectName: "allGames"; onClicked: root.listRequested() } }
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
                Hair {
                    x: root.inStudy ? 19 * watch.sx : 0
                    width: parent.width - 2 * x
                    y: parent.height - 0.5
                    opacity: 0.75
                    visible: duel.index !== watch.count - 1
                }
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
