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
    property bool muted: false
    property bool grayscale: false
    property real grayscaleOpacity: 1
    // 两层共用同一进度，移动时可以在正常卡图和已知里侧之间过渡。
    property real knownBackAmount: Theme.showsKnownBack(cardData, false) ? 1 : 0
    readonly property real faceOpacity: concealed || !knownBackAmount ? 1
        : 1 - knownBackAmount * (1 - Theme.setFaceOpacity)
    readonly property real backOpacity: concealed || !knownBackAmount ? 0
        : knownBackAmount * Theme.setBackOpacity
    function menuPoint(target) { return tile.mapToItem(target, width/2, 0) }
    readonly property bool selectingCandidate: selectable && !chosen && [15,20,23,25,26].indexOf(client.session.request.message) >= 0
    property var fieldHint: null
    property var targetHint: fieldHint?.motion === "target" ? fieldHint : null
    readonly property bool showingTarget: targetHint?.departed === true
    // 目标常显，来源只在悬停其目标时显示。兼任来源和目标的卡不向下传递高亮。
    readonly property bool isRelationTarget: enabled && !!cardData.instance && !!cardData.targetSources?.length
    readonly property bool relationFocused: enabled && !!cardData.instance && client.hoveredInstance > 0
        && (cardData.instance === client.hoveredInstance ? isRelationTarget
            : !!Window.window?.hoveredTargetSources?.includes(cardData.instance))
    readonly property bool related: isRelationTarget || relationFocused
    readonly property bool effectQuestion: !!cardData.instance && client.session.request.highlightInstance === cardData.instance
    property bool effectActive: fieldHint?.motion === "highlight" || (cardData.effectActive === true && client.session.active)
    property color edgeColor: "#354254"
    readonly property real markerScale: Math.min(width/80, height/(80*254/177))
    readonly property color operableColor: Theme.operable
    readonly property bool artworkReady: artwork.status === Image.Ready
    readonly property bool emptySlot: cardData.empty === true
    readonly property bool concealed: cardData.kind === "hidden"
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
    Accessible.description: concealed ? "身份未公开" : (knownBackAmount ? "里侧，身份已知" : "")
    readonly property alias hoverTip: cardTip
    ToolTip.text: (cardData.name || "")
        + (!concealed && cardData.stats ? "\n" + cardData.stats : "")
        + (!concealed && cardData.race ? "\n" + cardData.race + " / " + (cardData.attribute || "") : "")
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
        border.width: 1
        border.color: tile.hovered ? "#8b9db1" : tile.edgeColor
        Image {
            objectName: "setCardBack"
            anchors.fill: parent; anchors.margins: 1
            opacity: tile.backOpacity
            source: opacity > 0 ? client.assets.cover : ""
            fillMode: Image.PreserveAspectFit
            sourceSize: Qt.size(354,508)
            asynchronous: true; mipmap: true
        }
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
            source: tile.concealed ? (client.assets.cover || "")
                : tile.muted && tile.cardData.image ? "image://cardtone/15/" + encodeURIComponent(tile.cardData.image)
                : (tile.cardData.image || "")
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            // 固定解码尺寸可复用纹理缓存；窗口缩放和飞行动画不重复解码原始大图。
            sourceSize: Qt.size(354,508)
            mipmap: true
            visible: status === Image.Ready
        }
        // 中央大卡在放电前预载灰阶终帧，场上无效卡只加载一张低饱和度卡图。
        Loader {
            anchors.fill: artwork
            opacity: tile.grayscaleOpacity
            active: tile.grayscale && !tile.concealed && !!tile.cardData.image
            sourceComponent: Image {
                objectName: "grayscaleArtwork"
                source: "image://cardtone/power/" + encodeURIComponent(tile.cardData.image)
                sourceSize: artwork.sourceSize
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                mipmap: true
            }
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
    // 抵消守备和对方卡的旋转。标志留在画面右上方，避开等级、攻守和取对象框。
    Loader {
        objectName: "negationBadge"
        active: tile.muted && tile.visible && !tile.concealed && !tile.emptySlot
        enabled: false
        anchors.centerIn: parent
        readonly property bool sideways: Math.abs(tile.rotation % 180) === 90
        width: Math.max(0, (sideways ? tile.height : tile.width) - 2)
        height: Math.max(0, (sideways ? tile.width : tile.height) - 2)
        rotation: -tile.rotation
        sourceComponent: Item {
            Rectangle {
                id: mark
                objectName: "negationCross"
                readonly property real unit: Math.min(parent.width, parent.height) / 80
                anchors.right: parent.right; anchors.rightMargin: 6 * unit
                y: 18 * unit
                width: 26 * unit; height: width; radius: 6 * unit
                color: Theme.hud; border.color: Theme.opponent
                border.width: Math.max(1, 1.2 * unit); antialiasing: true
                Repeater {
                    model: 2
                    Rectangle {
                        required property int index
                        anchors.centerIn: parent
                        width: 18 * mark.unit; height: 3.8 * mark.unit; radius: height / 2
                        color: "#ff8686"; rotation: index ? 45 : -45; antialiasing: true
                    }
                }
            }
        }
    }
    Rectangle {
        objectName: "cardSelectionOutline"
        anchors.fill: parent; color: "transparent"; radius: 2
        anchors.margins: -border.width - 0.6*tile.markerScale
        visible: tile.chosen || (tile.selectable && !tile.activatable && !tile.selectingCandidate)
        border.width: tile.chosen ? 3.2*tile.markerScale : 1.6*tile.markerScale
        border.color: tile.chosen ? Theme.selected : tile.operableColor
    }
    SelectionOutline {
        objectName: "cardCandidateOutline"
        anchors.fill: parent; anchors.margins: -lineWidth - 0.8*tile.markerScale
        visible: tile.selectingCandidate; accent: Theme.available; lineWidth: 2.8*tile.markerScale
    }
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
    // 蓝色流光和选择框都在卡外。洋红色角光始终贴着同一条内缘，只有主动悬停才收放。
    Loader {
        objectName: "cardRelationOutline"
        anchors.fill: parent
        z: 2
        active: tile.related || tile.showingTarget
        visible: active
        readonly property real pulse: tile.relationFocused ? (Window.window?.relationPulse ?? 0) : 0
        // 只动边框，不改变卡图、蓝色发动流光或点击区域。
        scale: 1 - 0.10 * pulse
        // 等待分批取对象时不提前亮框，只在自己的提示时段闪烁。
        opacity: tile.targetHint ? (tile.showingTarget ? tile.targetHint.pulse : 0) : 1
        sourceComponent: Canvas {
            antialiasing: true
            readonly property real inset: 2.5 * tile.markerScale
            readonly property bool focused: tile.relationFocused
            onFocusedChanged: requestPaint()
            onInsetChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d"), unit = tile.markerScale
                const w = width - 2 * inset, h = height - 2 * inset
                ctx.reset()
                if(w <= 0 || h <= 0) return
                ctx.translate(inset, inset)
                ctx.lineCap = "round"; ctx.lineJoin = "round"
                ctx.strokeStyle = Qt.alpha(Theme.relation, focused ? 0.95 : 0.55)
                ctx.lineWidth = (focused ? 2.4 : 1.4) * unit
                ctx.strokeRect(0, 0, w, h)
                for(let i = 0; i < 4; ++i) {
                    ctx.save()
                    ctx.translate(i % 2 ? w : 0, i >= 2 ? h : 0)
                    ctx.scale(i % 2 ? -1 : 1, i >= 2 ? -1 : 1)
                    ctx.beginPath()
                    ctx.moveTo(0, 21 * unit); ctx.lineTo(0, 4 * unit)
                    ctx.quadraticCurveTo(0, 0, 4 * unit, 0); ctx.lineTo(18 * unit, 0)
                    if (focused) {
                        ctx.strokeStyle = Qt.alpha(Theme.relation, 0.45); ctx.lineWidth = 11 * unit; ctx.stroke()
                    }
                    ctx.strokeStyle = Theme.relationShadow; ctx.lineWidth = 8 * unit; ctx.stroke()
                    ctx.strokeStyle = Theme.relation; ctx.lineWidth = (focused ? 6 : 5.6) * unit; ctx.stroke()
                    ctx.strokeStyle = Theme.relationHighlight; ctx.lineWidth = (focused ? 3 : 1.9) * unit; ctx.stroke()
                    ctx.restore()
                }
            }
        }
    }
}
