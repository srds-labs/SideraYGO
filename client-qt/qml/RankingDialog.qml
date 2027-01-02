import QtQuick
import QtQuick.Controls
import "Theme.js" as Theme

AnimatedDialog {
    id: dialog
    objectName: "rankingDialog"
    required property var feed
    signal deckRequested(var entry)
    modal: true
    focus: true
    header: null
    padding: 0
    topPadding: 0
    width: Math.min(1560, (parent.width + 24) * 0.95)
    height: Math.min(840, (parent.height + 24) * 0.94)
    readonly property bool narrow: width < 1240
    readonly property real inset: width * 0.021
    readonly property real lead: height * 0.104
    readonly property real foot: height * 0.038
    readonly property real boardWidth: width * (narrow ? 0.384 : 0.36)
    readonly property color ink: "#12283e"
    readonly property color silver: "#dbeaf2"
    readonly property string status: feed.rankStatus
    readonly property string term: clean(search.text)
    property string chosen: ""
    function clean(value) { return value.toLowerCase().replace(/\s+/g, "") }
    readonly property var rows: {
        if (!term) return feed.players
        return feed.players.filter(p => "#" + p.rank === term || clean(p.player + p.deck).includes(term))
    }
    readonly property int selectedIndex: rows.length ? Math.max(0, rows.findIndex(p => p.player === chosen)) : -1
    readonly property var selected: selectedIndex < 0 ? null : rows[selectedIndex]
    onRowsChanged: glide.stop()
    onTermChanged: Qt.callLater(revealSelection)
    function selectPlayer(target) {
        if (target.index === selectedIndex) return
        const old = list.itemAtIndex(selectedIndex)
        const start = glide.running ? foil.y : old?.y
        chosen = target.entry.player
        if (start !== undefined && start + target.height > list.contentY && start < list.contentY + list.height) {
            foil.height = target.height - 2
            glide.from = start
            glide.to = target.y
            glide.restart()
        }
        if (details.item) details.item.reveal()
    }
    function revealSelection() {
        list.forceLayout()
        list.positionViewAtBeginning()
        if (selectedIndex >= 0) list.positionViewAtIndex(selectedIndex, ListView.Contain)
    }
    function start() {
        chosen = ""
        search.clear()
        open()
        Qt.callLater(revealSelection)
    }
    background: Rectangle {
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "#0a1b2e" }
            GradientStop { position: 0.38; color: "#0e1e33" }
            GradientStop { position: 0.425; color: "#11253f" }
            GradientStop { position: 1; color: "#0b162b" }
        }
    }
    FontLoader { id: numberFace; source: "art/Oxanium.ttf" }
    component Caption: Text {
        color: Theme.text
        font.family: "Microsoft YaHei UI"
        font.pixelSize: dialog.narrow ? 14 : 16
        textFormat: Text.PlainText
        verticalAlignment: Text.AlignVCenter
    }
    contentItem: Item {
        id: board
        objectName: "rankingPanel"
        IconAction {
            id: back
            objectName: "rankClose"
            x: dialog.inset
            y: (dialog.lead * 0.82 - height) / 2
            width: 40
            height: 40
            text: "返回首页"
            symbol: "back"
            iconSize: 22
            background: null
            onClicked: dialog.close()
        }
        Caption {
            objectName: "rankTitle"
            x: back.x + back.width + 13
            anchors.verticalCenter: back.verticalCenter
            text: "MyCard 天梯排行"
            font.pixelSize: dialog.narrow ? 22 : 25
            font.bold: true
        }
        SearchInput {
            id: search
            objectName: "rankSearch"
            clearName: "rankClear"
            anchors.right: parent.right
            anchors.rightMargin: dialog.inset
            anchors.verticalCenter: back.verticalCenter
            width: Math.max(232, dialog.width * 0.205)
            placeholderText: "搜索玩家或卡组"
            font.pixelSize: 15
            background: Rectangle {
                radius: 3
                color: "#091429"
                border.color: search.activeFocus ? Theme.own : "transparent"
            }
        }
        Caption {
            objectName: "rankStatus"
            visible: !!text
            text: dialog.status || (!dialog.feed.players.length ? "暂无排行" : "")
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: dialog.feed.players.length ? dialog.width * 0.11 : 0
            anchors.verticalCenterOffset: dialog.feed.players.length ? back.y + back.height / 2 - board.height / 2 : 0
            color: retry.enabled ? Theme.caution : Theme.secondary
            height: 40
            MouseArea {
                id: retry
                enabled: !!dialog.status && dialog.status.includes("重试")
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: dialog.feed.retry()
            }
        }
        Item {
            id: labels
            x: dialog.inset
            y: dialog.lead
            width: dialog.boardWidth
            height: 39
            readonly property real rankX: dialog.narrow ? 11 : 15
            readonly property real scoreX: width * 0.144
            readonly property real playerX: width * 0.253
            readonly property real deckX: width * 0.55
            Repeater {
                model: ["排名", "D.P", "玩家", "卡组"]
                delegate: Caption {
                    required property int index
                    required property string modelData
                    x: [labels.rankX, labels.scoreX, labels.playerX, labels.deckX][index]
                    height: labels.height
                    color: Theme.muted
                    font.pixelSize: dialog.narrow ? 13 : 14
                    text: modelData
                }
            }
        }
        ListView {
            id: list
            objectName: "rankList"
            x: labels.x
            y: labels.y + labels.height
            width: labels.width + 13
            height: dialog.height - dialog.foot - y
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            cacheBuffer: 0
            currentIndex: -1
            reuseItems: true
            model: dialog.rows.length
            // 银箔跟随列表的内容坐标。只移动光层，点击区域始终属于各自的玩家。
            Rectangle {
                id: foil
                parent: list.contentItem
                visible: glide.running
                x: 6; z: 2
                width: labels.width - 12
                color: Qt.alpha(dialog.silver, 0.34)
                transform: Matrix4x4 {
                    matrix: Qt.matrix4x4(1,-12/Math.max(1,foil.height),0,6, 0,1,0,1, 0,0,1,0, 0,0,0,1)
                }
                Rectangle { width: parent.width; height: 1; color: "white" }
                Rectangle { width: 3; height: parent.height; color: "white" }
                NumberAnimation on y { id: glide; running: false; duration: 216; easing.type: Easing.InOutCubic }
            }
            ScrollBar.vertical: SideraScrollBar {}
            delegate: Item {
                id: row
                required property int index
                objectName: "rankEntry" + index
                readonly property var entry: dialog.rows[index]
                readonly property bool selected: dialog.selectedIndex === index
                readonly property bool lit: selected && !glide.running
                readonly property color paper: lit ? dialog.silver : hit.containsMouse ? "#20405a" : "#11263b"
                readonly property bool inView: y + height > list.contentY && y < list.contentY + list.height
                width: labels.width
                height: Math.max(list.height / 11, player.implicitHeight + 8, deck.implicitHeight + 8)
                Rectangle {
                    id: sheet
                    readonly property real slope: row.selected ? 12 / height : 0
                    x: row.selected ? 6 : 0
                    y: 1
                    width: parent.width - 2 * x
                    height: parent.height - 2
                    color: row.paper
                    clip: row.selected
                    transform: Matrix4x4 {
                        matrix: Qt.matrix4x4(1,-sheet.slope,0,sheet.x, 0,1,0,0, 0,0,1,0, 0,0,0,1)
                    }
                    // 渐变和行底共用右边界，普通行和银箔斜口都在最后一个像素收完。
                    RankingArt {
                        objectName: "rankArt" + row.index
                        visible: row.inView && dialog.visible
                        width: row.width * 0.40
                        height: parent.height
                        anchors.right: parent.right
                        slope: sheet.slope
                        paper: row.paper
                        highlighted: row.selected || hit.containsMouse
                        candidates: row.entry?.art || []
                    }
                }
                Row {
                    x: labels.rankX
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    Caption {
                        anchors.baseline: place.baseline
                        text: "#"
                        font.family: numberFace.name
                        color: place.color
                        opacity: 0.75
                        font.pixelSize: dialog.narrow ? 11 : 13
                    }
                    Caption {
                        id: place
                        text: row.entry?.rank || ""
                        font.family: numberFace.name
                        font.bold: true
                        font.pixelSize: dialog.narrow ? 17 : 20
                        color: row.lit ? dialog.ink : Number(text) <= 3 ? Theme.gold : "#a8b6d9"
                        transform: Matrix4x4 { matrix: Qt.matrix4x4(1,-0.13,0,2, 0,1,0,0, 0,0,1,0, 0,0,0,1) }
                    }
                }
                Caption {
                    objectName: "rankUnit" + row.index
                    x: labels.scoreX
                    width: labels.playerX - x - 5
                    height: row.height
                    text: row.entry?.score ?? "—"
                    font.family: numberFace.name
                    font.bold: true
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: 11
                    color: row.lit ? "#165563" : "#8adad7"
                }
                Caption {
                    id: player
                    objectName: "rankPlayer" + row.index
                    x: labels.playerX
                    width: labels.deckX - x - 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.entry?.player || ""
                    color: row.lit ? dialog.ink : "#f6f7fc"
                    font.weight: row.selected ? Font.Bold : Font.Medium
                    font.pixelSize: dialog.narrow ? (text.length > 15 ? 12 : text.length > 7 ? 13 : 14) : (text.length > 8 ? 15 : 16)
                    wrapMode: Text.WrapAnywhere
                }
                Caption {
                    id: deck
                    objectName: "rankDeck" + row.index
                    x: labels.deckX
                    width: row.width * (text.length > 15 ? 0.275 : 0.222)
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.entry?.deck || ""
                    font.pixelSize: text.length > 15 ? (dialog.narrow ? 12 : 13) : (dialog.narrow ? 13 : 14)
                    color: row.lit ? "#26334e" : "#e1d5c1"
                    wrapMode: Text.Wrap
                    style: Text.Raised
                    styleColor: Qt.alpha(row.paper, 0.85)
                }
                MouseArea {
                    id: hit
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: dialog.selectPlayer(row)
                }
            }
        }
        Caption {
            anchors.centerIn: list
            visible: !!dialog.feed.players.length && !list.count
            text: "没有匹配的玩家或卡组"
            color: Theme.secondary
        }
        Loader {
            id: details
            x: list.x + list.width + 13
            y: dialog.lead
            width: board.width - x - dialog.inset
            height: dialog.height - dialog.foot - y
            active: dialog.visible && !!dialog.selected
            sourceComponent: RankingDeck {
                entry: dialog.selected
                onViewDeck: dialog.deckRequested(entry)
            }
        }
    }
}
