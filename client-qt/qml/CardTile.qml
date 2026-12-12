import "Theme.js" as Theme
import QtQuick
import QtQuick.Controls

AbstractButton {
    id: tile
    objectName: "card-" + (cardData.instance || 0)
    property var cardData: ({})
    property bool compact: false
    property bool showName: true
    property bool chosen: false
    property bool selectable: false
    property bool activatable: false
    property bool dimFaceDown: false
    readonly property real setOpacity: Window.window?.setCardOpacity ?? (Theme.defaultSetOpacityPercent / 100)
    property real faceOpacity: !concealed && setOnField ? setOpacity : !concealed && cardData.faceDown && dimFaceDown ? 0.32 : 1
    function menuPoint(target) { return tile.mapToItem(target, width/2, 0) }
    readonly property bool selectingCandidate: selectable && !chosen && [15,20,23,25,26].indexOf(client.session.request.message) >= 0
    // 只标记悬停卡与直接相连的卡，避免多段关系沿链扩散。
    property bool targetFlash: false
    property real relationWidth: width
    property real relationHeight: height
    readonly property bool related: enabled && !!cardData.instance && client.hoveredInstance > 0
        && [cardData.equipRelated, cardData.targetRelated, cardData.chainRelated].some(ids =>
            ids && ids.length && (cardData.instance === client.hoveredInstance || ids.includes(client.hoveredInstance)))
    readonly property bool effectQuestion: !!cardData.instance && client.session.request.highlightInstance === cardData.instance
    property bool effectActive: cardData.effectActive === true && client.session.active
    property color edgeColor: "#354254"
    readonly property real markerScale: Math.min(width/80, height/(80*254/177))
    readonly property color operableColor: Theme.operable
    readonly property bool artworkReady: artwork.status === Image.Ready
    readonly property bool emptySlot: cardData.empty === true
    readonly property bool concealed: cardData.kind === "hidden"
    readonly property bool setOnField: cardData.faceDown === true
        && (cardData.location === undefined || cardData.location === 4 || cardData.location === 8)
    readonly property color cardColor: {
        switch (cardData.kind) {
        case "spell": return "#4da99b"
        case "trap": return "#be87b7"
        case "fusion": return "#a78ed0"
        case "synchro": return "#c8d2d6"
        case "xyz": return "#8992a0"
        case "link": return "#729bd8"
        default: return "#c6a376"
        }
    }
    implicitWidth: 70
    implicitHeight: implicitWidth * 254 / 177
    padding: 0
    enabled: !emptySlot
    hoverEnabled: true
    onHoveredChanged: {
        if(hovered && cardData.instance && !emptySlot) {client.hoveredInstance=cardData.instance;client.hoverCard(cardData.instance)}
        else if(!hovered && client.hoveredInstance === cardData.instance) client.hoveredInstance=0
    }
    focusPolicy: Qt.NoFocus
    Accessible.name: cardData.name || "空卡位"
    Accessible.description: concealed ? "身份未公开" : (setOnField ? "盖放，身份已知" : "")
    readonly property alias hoverTip: cardTip
    ToolTip.text: (cardData.name || "")
        + (!concealed && cardData.stats ? "\n" + cardData.stats : "")
        + (!concealed && cardData.race ? "\n" + cardData.race + " / " + (cardData.attribute || "") : "")
        + (!concealed && cardData.changesText ? "\n" + cardData.changesText : "")
        + (!concealed && cardData.counterText ? "\n" + cardData.counterText : "")
    ToolTip {
        id: cardTip
        parent: Overlay.overlay
        visible: tile.hovered && !tile.emptySlot && !tile.cardData.viewLocked && text.trim().length>0
        delay: 450
        text: tile.ToolTip.text
        width: Math.min(320,implicitWidth,parent ? parent.width-16 : 320)
        contentItem: Text {text: cardTip.text;wrapMode: Text.Wrap;color: Theme.text;font.pixelSize: 13}
        background: Rectangle {color: Theme.panelRaised;border.color: Theme.borderSoft;radius: 4}
        onAboutToShow: {
            if(!parent)return
            // 在弹层坐标中取四角包围盒，避开 180° 旋转和场地矩阵对默认提示定位的影响。
            const points=[[0,0],[tile.width,0],[tile.width,tile.height],[0,tile.height]].map(p=>tile.mapToItem(parent,p[0],p[1]))
            const left=Math.min(...points.map(p=>p.x)),right=Math.max(...points.map(p=>p.x)),top=Math.min(...points.map(p=>p.y))
            x=Math.max(8,Math.min(parent.width-width-8,right+8+width<=parent.width-8 ? right+8 : left-width-8))
            y=Math.max(8,Math.min(parent.height-height-8,top))
        }
    }
    background: Rectangle {
        radius: 2
        color: tile.emptySlot ? "#151e29" : (tile.concealed ? "#202c3a" : "#283240")
        border.width: tile.chosen ? 3.2*tile.markerScale : 1
        border.color: tile.chosen ? Theme.selected
                    : tile.selectable && !tile.activatable ? tile.operableColor : tile.hovered ? "#8b9db1" : tile.edgeColor
    }
    contentItem: Item {
        clip: true
        opacity: tile.faceOpacity
        Rectangle {
            visible: !tile.emptySlot && !tile.concealed && !tile.artworkReady
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 4 }
            height: 3
            radius: 1
            color: tile.cardColor
        }
        Image {
            id: artwork
            anchors.fill: parent
            anchors.margins: 1
            source: tile.concealed ? (client.assets.cover || "") : (tile.cardData.image || "")
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            // 固定解码尺寸可复用纹理缓存；窗口缩放和飞行动画不重复解码原始大图。
            sourceSize: Qt.size(354,508)
            mipmap: true
            visible: status === Image.Ready
        }
        Column {
            visible: !tile.emptySlot && artwork.status !== Image.Ready
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 6 }
            anchors.verticalCenterOffset: tile.cardData.faceDown === true && !tile.concealed ? -5 : 0
            spacing: 5
            Text {
                visible: tile.concealed || !tile.compact || tile.height >= 60
                width: parent.width
                text: tile.concealed ? "?" : (tile.cardData.typeLabel || "卡片")
                color: tile.concealed ? "#687b92" : tile.cardColor
                font.pixelSize: tile.compact ? 11 : 13
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
            }
            Text {
                visible: !tile.concealed && tile.showName
                width: parent.width
                text: tile.cardData.name || ""
                color: Theme.text
                font.pixelSize: tile.compact ? 11 : 12
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                maximumLineCount: tile.compact ? (tile.height < 60 ? 2 : 3) : 4
                elide: Text.ElideRight
            }
        }
        Text {
            visible: tile.emptySlot
            anchors.centerIn: parent
            text: "+"
            color: "#334252"
            font.pixelSize: 18
        }
    }
    Rectangle {
        objectName: "cardSelectionOutline"
        anchors.fill: parent; color: "transparent"; radius: 2
        visible: tile.chosen || (tile.selectable && !tile.activatable && !tile.selectingCandidate)
        border.width: tile.chosen ? 3.2*tile.markerScale : 1.6*tile.markerScale
        border.color: tile.chosen ? Theme.selected : tile.operableColor
    }
    SelectionOutline { anchors.fill: parent; visible: tile.selectingCandidate; accent: Theme.available; lineWidth: 2.8*tile.markerScale }
    Rectangle {
        anchors.fill: parent; color: "transparent"; radius: 2
        visible: tile.effectQuestion
        border.color: Theme.active; border.width: 3.5*tile.markerScale
    }
    Loader {
        objectName: "cardActivityLoader"
        anchors.fill: parent
        active: tile.visible && (tile.effectActive || (tile.activatable && !tile.chosen))
        sourceComponent: CardActivity { effectActive: tile.effectActive }
    }
    // 粉色四角内收，给正在发动的蓝色边光留出独立位置。
    Loader {
        objectName: "cardRelationOutline"
        width: tile.relationWidth; height: tile.relationHeight
        active: tile.related || tile.targetFlash
        visible: active
        sourceComponent: Rectangle {
            color: Qt.alpha(Theme.relation, 0.17)
            readonly property real inset: 6 * tile.markerScale
            Repeater {
                model: 4
                delegate: Item {
                    required property int index
                    width: Math.min(20 * tile.markerScale, parent.width * 0.29); height: width
                    x: index % 2 ? parent.width - width - parent.inset : parent.inset
                    y: index >= 2 ? parent.height - height - parent.inset : parent.inset
                    rotation: [0, 90, 270, 180][index]
                    Rectangle {
                        width: parent.width; height: 5 * tile.markerScale
                        color: Theme.relation; border.color: "#582039"; border.width: tile.markerScale
                    }
                    Rectangle {
                        height: parent.height; width: 5 * tile.markerScale
                        color: Theme.relation; border.color: "#582039"; border.width: tile.markerScale
                    }
                }
            }
        }
    }
}
