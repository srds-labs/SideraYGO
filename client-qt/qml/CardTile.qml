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
    property bool grayscale: false
    property real grayscaleOpacity: 1
    property bool dimFaceDown: false
    readonly property real setOpacity: Window.window?.setCardOpacity ?? (Theme.defaultSetOpacityPercent / 100)
    property real faceOpacity: !concealed && (setOnField || (cardData.faceDown && dimFaceDown)) ? setOpacity : 1
    property real backOpacity: !concealed && setOnField ? (Window.window?.setBackOpacity ?? Theme.defaultSetBackPercent / 100) : 0
    function menuPoint(target) { return tile.mapToItem(target, width/2, 0) }
    readonly property bool selectingCandidate: selectable && !chosen && [15,20,23,25,26].indexOf(client.session.request.message) >= 0
    // 关系存在时常显。只有悬停卡和它的直接关联卡同步收放。
    property bool targetFlash: false
    readonly property var relationIds: [cardData.equipRelated, cardData.targetRelated, cardData.chainRelated]
    readonly property bool related: enabled && !!cardData.instance && relationIds.some(ids => ids?.length)
    readonly property bool relationFocused: related && client.hoveredInstance > 0
        && (cardData.instance === client.hoveredInstance || relationIds.some(ids => ids?.includes(client.hoveredInstance)))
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
            source: tile.concealed ? (client.assets.cover || "") : (tile.cardData.image || "")
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            // 固定解码尺寸可复用纹理缓存；窗口缩放和飞行动画不重复解码原始大图。
            sourceSize: Qt.size(354,508)
            mipmap: true
            visible: status === Image.Ready
        }
        // 大卡在出场时准备好整张灰阶图，断电时只改变透明度。
        Loader {
            anchors.fill: artwork
            opacity: tile.grayscaleOpacity
            active: tile.grayscale && tile.artworkReady && !tile.concealed
            sourceComponent: Item {
                Canvas {
                    id: gray
                    objectName: "grayscaleArtwork"
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.round(artwork.paintedWidth)
                    height: Math.round(artwork.paintedHeight)
                    y: (artwork.height-height)/2
                    // Image.Ready 时纹理可能已交给场景图，Canvas 按相同 URL 和尺寸获取像素。
                    property url imageUrl
                    readonly property real pixelRatio: Screen.devicePixelRatio
                    onPixelRatioChanged: requestPaint()
                    function refresh() {
                        if (imageUrl.toString()) unloadImage(imageUrl)
                        imageUrl = artwork.source
                        if (imageUrl.toString()) loadImage(imageUrl, artwork.sourceSize)
                        requestPaint()
                    }
                    Component.onCompleted: refresh()
                    onImageLoaded: requestPaint()
                    Connections {
                        target: artwork
                        function onSourceChanged() { gray.refresh() }
                    }
                    onPaint: {
                        if (width < 1 || height < 1) return
                        const ctx = getContext("2d")
                        ctx.reset()
                        if (!isImageLoaded(imageUrl)) return
                        // getImageData 读取物理像素，putImageData 按逻辑尺寸写回。
                        ctx.drawImage(imageUrl, 0, 0, width/pixelRatio, height/pixelRatio)
                        const pixels = ctx.getImageData(0, 0, width, height)
                        const data = pixels.data
                        for (let i = 0; i < data.length; i += 4) {
                            const value = data[i]*0.24 + data[i+1]*0.49 + data[i+2]*0.09
                            data[i] = data[i+1] = data[i+2] = value
                        }
                        ctx.putImageData(pixels, 0, 0, 0, 0, width, height)
                    }
                }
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
    // 整张卡共用一层暖色角光，发动时内收，留出蓝色流光的位置。
    Loader {
        objectName: "cardRelationOutline"
        anchors.fill: parent
        z: 2
        active: tile.related || tile.targetFlash
        visible: active
        readonly property real pulse: tile.relationFocused ? (Window.window?.relationPulse ?? 0) : 0
        // 只动边框，不改变卡图、蓝色发动流光或点击区域。
        scale: 1 - 0.10 * pulse
        opacity: tile.relationFocused || tile.targetFlash ? 1 : 0.8
        sourceComponent: Canvas {
            antialiasing: true
            readonly property real inset: (tile.effectActive || tile.chosen || tile.activatable ? 6 : 2.5) * tile.markerScale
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
                    ctx.strokeStyle = Theme.outlineShadow; ctx.lineWidth = (focused ? 8 : 6) * unit; ctx.stroke()
                    ctx.strokeStyle = Theme.relation; ctx.lineWidth = (focused ? 6 : 4) * unit; ctx.stroke()
                    ctx.strokeStyle = "#fff0da"; ctx.lineWidth = (focused ? 3 : 1.4) * unit; ctx.stroke()
                    ctx.restore()
                }
            }
        }
    }
}
