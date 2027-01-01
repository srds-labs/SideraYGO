import QtQuick

// 牌桌和中央浏览列表共享环号排布、流光相位和悬停详情。
Item {
    id: badge
    required property var markers
    required property var link
    required property var peers
    required property point center
    required property real unit
    readonly property int rank: peers.findIndex(l => l.number === link.number)
    // 第六环补在第五环右侧，避免第三、四环在换列时相互穿过。
    readonly property int columns: peers.length <= 3 ? 1 : peers.length <= 6 ? 2
        : Math.ceil(Math.sqrt(peers.length*0.8))
    readonly property int rows: Math.ceil(peers.length/columns)
    readonly property int row: Math.floor(rank/columns)
    readonly property int rowSize: Math.min(columns,peers.length-row*columns)
    // 只缓动相对卡心的排布。切换区域或缩放窗口时，卡心仍然紧跟牌桌。
    readonly property real step: Math.min(46, 82/Math.max(1,rows), 70/columns)
    property real offsetX: (rank%columns-(rowSize-1)/2)*step
    property real offsetY: (row-(rows-1)/2)*step
    property real diameter: step*0.93
    component Reflow: NumberAnimation {
        duration: 200/markers.playbackRate
        easing.type: Easing.OutCubic
    }
    Behavior on offsetX { enabled: badge.visible; Reflow {} }
    Behavior on offsetY { enabled: badge.visible; Reflow {} }
    Behavior on diameter { enabled: badge.visible; Reflow {} }

    x: center.x+offsetX*unit-width/2
    y: center.y+offsetY*unit-height/2
    width: diameter*unit; height: width
    onVisibleChanged: {
        if (visible) enter.restart()
        else clearHover()
    }
    property real entrance: 1
    property real resolving: link.resolving ? 1 : 0
    Behavior on resolving {
        NumberAnimation { duration: 180/markers.playbackRate; easing.type: Easing.InOutQuad }
    }
    ParallelAnimation {
        id: enter
        NumberAnimation { target: badge; property: "entrance"; from: 0; to: 1; duration: 380/markers.playbackRate }
        NumberAnimation { target: badge; property: "scale"; from: 0.82; to: 1; duration: 340/markers.playbackRate; easing.type: Easing.OutCubic }
        NumberAnimation { target: badge; property: "opacity"; from: 0; to: 1; duration: 150/markers.playbackRate; easing.type: Easing.InOutQuad }
    }
    ChainAurora {
        anchors.centerIn: parent
        scale: badge.width*1.6/width
        phase: visible ? markers.phase+(badge.link.number || 0)*1.56 : 0
        opponent: !!badge.link.player
        entrance: badge.entrance
        resolving: badge.resolving
    }
    Text {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: badge.width*0.03
        color: Qt.tint("#f6fbff",Qt.alpha("#ffe3a6",badge.resolving))
        text: badge.link.number || ""
        font.family: markers.digitFamily; font.weight: Font.Bold
        font.pixelSize: Math.round(parent.width*(text.length > 1 ? 0.44 : 0.67))
        style: Text.Raised; styleColor: "#99122648"
    }
    function clearHover() {
        if (markers && markers.hoveredBadge === badge) markers.hoveredBadge = null
    }
    Component.onDestruction: clearHover()
    HoverHandler {
        blocking: false
        onHoveredChanged: {
            if (hovered) {
                markers.hoveredBadge = badge
                if (badge.link.code) client.inspectEffect(badge.link)
            } else badge.clearHover()
        }
    }
}
