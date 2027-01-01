import "Theme.js" as Theme
import "CardRim.js" as Rim
import QtQuick
import QtQuick.Controls

AbstractButton {
    id: tile
    objectName: "card-" + (cardData.instance || 0)
    property var cardData: ({})
    property bool compact: false
    // 静态编辑器仍可即时显示本地小图。牌桌和回放不在动画帧里同步解码。
    property bool asyncPreview: !Window.window?.videoRendering
        && (!!Window.window?.session?.inDuel || !!Window.window?.session?.replayMode)
    property bool showName: true
    property bool chosen: false
    property bool selectable: false
    property bool activatable: false
    property Item waveSurface: null
    property bool muted: false
    property bool counterHovered: false
    property bool grayscale: false
    property real grayscaleOpacity: 1
    // 翻转和移动只调整卡背覆盖程度，卡面始终不透明。
    property real knownBackAmount: Theme.showsKnownBack(cardData, false) ? 1 : 0
    readonly property real backOpacity: concealed ? 0 : knownBackAmount
    property int backIndex: Theme.backIndex(cardData.relativePlayer, cardData.location, cardData)
    readonly property string backPath: (concealed || backOpacity > 0)
        ? (Window.window?.appearance?.cardBacks?.sourceFor(backIndex) || "") : ""
    readonly property bool stardustBack: concealed && backPath === Window.window?.appearance?.cardBacks?.stardustFor(backIndex)
    function menuPoint(target) { return tile.mapToItem(target, width/2, 0) }
    readonly property bool selectingCandidate: selectable && !chosen && [15,20,23,25,26].indexOf(client.session.request.message) >= 0
    property var fieldHint: null
    property var targetHint: fieldHint?.motion === "target" ? fieldHint : null
    readonly property bool showingTarget: targetHint?.departed === true
    readonly property bool fieldTarget: showingTarget && [4, 8].includes(targetHint?.sourceLocation?.location)
    // 目标常显，来源只在悬停其目标时显示。兼任来源和目标的卡不向下传递高亮。
    readonly property bool isRelationTarget: enabled && !!cardData.instance && !!cardData.targetSources?.length
    readonly property bool relationFocused: enabled && !!cardData.instance && client.hoveredInstance > 0
        && (cardData.instance === client.hoveredInstance ? isRelationTarget
            : !!Window.window?.hoveredTargetSources?.includes(cardData.instance))
    readonly property var trace: enabled && cardData.instance ? tile.Window.window?.tracedLink : null
    readonly property bool tracedTarget: trace?.targets?.includes(cardData.instance) ?? false
    readonly property bool related: isRelationTarget || relationFocused || tracedTarget
    readonly property bool effectQuestion: !!cardData.instance && client.session.request.highlightInstance === cardData.instance
    property bool traceable: true
    property bool effectActive: trace ? traceable && trace.traceInstance===cardData.instance
        : cardData.effectActive === true && client.session.active
    property real flashProgress: fieldHint?.motion==="highlight" ? (fieldHint.progress ?? 0) : -1
    property color edgeColor: "#354254"
    readonly property real markerScale: Math.min(width/80, height/(80*254/177))
    readonly property bool operable: selectable && !chosen && !activatable && !selectingCandidate
    readonly property bool hoverRim: detailHovered && !emptySlot && (!!cardData.instance || !!waveSurface)
    readonly property bool artworkReady: surface.artworkReady
    readonly property bool emptySlot: cardData.empty === true
    readonly property bool concealed: cardData.known === false || Theme.opaqueBack(cardData, knownBackAmount, Window.window)
    implicitWidth: 70
    implicitHeight: implicitWidth * 254 / 177
    padding: 0
    enabled: !emptySlot
    hoverEnabled: true
    // 选卡预览可能只有卡号，不能只用场上实例判断玩家是否正在读卡。
    property bool markerHovered: false
    property bool detailHovered: hovered || markerHovered
    property bool previewByCode: false
    property var previewContext: null
    readonly property bool readingDetail: visible && detailHovered && !emptySlot
        && !!cardData.code && !cardData.viewLocked && cardData.known !== false
    onReadingDetailChanged: Window.window?.trackReading?.(tile,readingDetail)
    onHoveredChanged: {
        if (hovered) tipLoader.active=true
        refreshHoverPreview()
    }
    onCounterHoveredChanged: if (counterHovered) tipLoader.active=true
    function refreshHoverPreview() {
        if(hovered && previewByCode && cardData.code && !emptySlot) {
            // 选卡时同名卡也要查询这一方已用的次数，单卡次数仍按实例区分。
            Window.window.previewOnHover(tile, () => {
                if (previewContext && !cardData.inferred)
                    client.inspectEffect({code:cardData.code, player:previewContext.player, instance:previewContext.instance})
                else client.inspectCode(cardData.code)
            })
        } else if(hovered && cardData.instance && !emptySlot) {
            client.hoveredInstance=cardData.instance
            Window.window.previewOnHover(tile, () => client.hoverCard(cardData.instance))
        }
        else if(!hovered && !markerHovered && client.hoveredInstance === cardData.instance) client.hoveredInstance=0
    }
    focusPolicy: Qt.NoFocus
    Accessible.name: cardData.name || "空卡位"
    Accessible.description: cardData.inferred ? "位置为推测" : cardData.kind === "hidden" ? "身份未公开" : (knownBackAmount ? "里侧，身份已知" : "")
    property bool actionMenuOpen:false
    readonly property var hoverTip: tipLoader.item || tile.ToolTip
    // 按目标实例反查每一环。来源可能已因费用离开原区域，使用发动时公开的卡名和地点。
    readonly property string targetText: {
        if (!hovered || cardData.viewLocked || cardData.inferred) return ""
        const id = cardData.instance || previewContext?.instance
        if (!id) return ""
        const lines = []
        for (const link of tile.Window.window?.activeChainLinks || []) {
            if (!link.targets?.includes(id)) continue
            const side = link.player ? "对方" : "我方"
            const zone = ({1:"卡组",2:"手牌",4:"场上",8:"场上",16:"墓地",32:"除外区",64:"额外卡组"})[link.location] || ""
            const name = link.code ? client.cardInfo(link.code).name : ""
            lines.push("被 C" + link.number + " " + side + zone + (name ? "的「" + name + "」" : "的效果") + "取为对象")
        }
        return lines.join("\n")
    }
    property string hintText: cardData.hintText || ""
    ToolTip.text: (!concealed && cardData.changedName
        ? "现名：" + cardData.changedName + "\n原名：" + cardData.name : (cardData.name || ""))
        + (!concealed && cardData.stats ? "\n" + cardData.stats : "")
        + (!concealed && cardData.race ? "\n" + cardData.race + " / " + (cardData.attribute || "") : "")
        + (muted && !concealed ? "\n已无效" : "")
        + (!concealed && cardData.overlayCount ? "\n超量素材：" + cardData.overlayCount : "")
        + (!concealed && cardData.counterText ? "\n" + cardData.counterText : "")
        + (cardData.inferred ? "\n位置为推测" : "")
    // 首次悬停才需要弹层和文字测量，未悬停的卡片只保留提示文本。
    Loader {
        id: tipLoader
        active: false
        sourceComponent: ToolTip {
            id: cardTip
            parent: Overlay.overlay
            visible: (tile.hovered || tile.counterHovered) && !tile.actionMenuOpen && !tile.emptySlot && !tile.cardData.viewLocked && text.trim().length>0
            delay: tile.counterHovered || tile.targetText ? 100 : 450
            text: tile.counterHovered && !tile.concealed ? tile.cardData.counterText || ""
                : [tile.ToolTip.text, tile.concealed ? "" : tile.hintText, tile.targetText].filter(Boolean).join("\n")
            width: Math.min(320,implicitWidth,parent ? parent.width-16 : 320)
            contentItem: Text {text: cardTip.text; textFormat: Text.PlainText; wrapMode: Text.Wrap; color: Theme.text; font.pixelSize: 13}
            background: Rectangle {color: Theme.panelRaised;border.color: Theme.borderSoft;radius: 4}
            onAboutToShow: placeTip()
            onHeightChanged: if (visible && tile.targetText) placeTip()
            function placeTip() {
                if(!parent)return
                // 在弹层坐标中取四角包围盒，避开 180° 旋转和场地矩阵对默认提示定位的影响。
                const points=[[0,0],[tile.width,0],[tile.width,tile.height],[0,tile.height]].map(p=>tile.mapToItem(parent,p[0],p[1]))
                const left=Math.min(...points.map(p=>p.x)),right=Math.max(...points.map(p=>p.x)),top=Math.min(...points.map(p=>p.y))
                // 对象提示优先放在卡图上方，避免挡住同排的来源卡和环号。
                if (tile.targetText && !tile.counterHovered && top >= height+20) {
                    x=Math.max(8,Math.min(parent.width-width-8,(left+right-width)/2))
                    y=top-height-12
                    return
                }
                x=Math.max(8,Math.min(parent.width-width-8,right+8+width<=parent.width-8 ? right+8 : left-width-8))
                y=Math.max(8,Math.min(parent.height-height-8,top))
            }
        }
    }
    background: Rectangle {
        opacity: surface.image.preparing ? 0 : 1
        radius: tile.stardustBack ? width * 0.04 : 2
        color: tile.emptySlot ? "#151e29" : (tile.concealed ? "#202c3a" : "#283240")
        border.width: 1
        border.color: tile.hovered && !tile.hoverRim ? "#8b9db1" : tile.stardustBack ? "#484854" : tile.edgeColor
    }
    contentItem: CardFace {
        id: surface
        asyncPreview: tile.asyncPreview
        cardData: tile.cardData
        compact: tile.compact
        showName: tile.showName
        concealed: tile.concealed
        backPath: tile.backPath
        Image {
            objectName: "setCardBack"
            antialiasing: true
            anchors.fill: surface.image
            opacity: tile.backOpacity
            source: opacity > 0 ? Theme.backSource(tile.backPath, true) : ""
            sourceSize: surface.image.sourceSize
            asynchronous: true; mipmap: true
        }
        // 只处理卡图，外层选框、发动流光和取对象角光保持原色。
        Loader {
            objectName: "negationFilter"
            anchors.fill: surface.image
            active: tile.muted && tile.visible && !tile.concealed && !tile.emptySlot
            enabled: false
            sourceComponent: Image {
                Accessible.name: "已无效"
                source: surface.image.faceUrl ? "image://cardtone/negated/" + encodeURIComponent(surface.image.faceUrl) : ""
                sourceSize: surface.image.sourceSize
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                mipmap: true
                // 缺图或仍在异步加载时也要能分辨无效状态。
                Rectangle {
                    anchors.fill: parent
                    visible: parent.status !== Image.Ready
                    color: "transparent"
                    border.color: Theme.negationEdge
                    border.width: Math.max(1, 3 * tile.markerScale)
                }
            }
        }
        // 中央大卡单独预载放电后的灰阶终帧。
        Loader {
            anchors.fill: surface.image
            opacity: tile.grayscaleOpacity
            active: tile.grayscale && !tile.concealed && !!surface.image.faceUrl
            sourceComponent: Image {
                objectName: "grayscaleArtwork"
                source: "image://cardtone/power/" + encodeURIComponent(surface.image.faceUrl)
                sourceSize: surface.image.sourceSize
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                mipmap: true
            }
        }
    }
    Rectangle {
        objectName: "cardSelectionOutline"
        anchors.fill: parent; color: "transparent"; radius: 2
        anchors.margins: -border.width - 0.6*tile.markerScale
        visible: tile.chosen
        border.width: 3.2*tile.markerScale
        border.color: Theme.selected
    }
    SelectionOutline {
        objectName: "cardCandidateOutline"
        anchors.fill: parent; anchors.margins: -lineWidth - 0.8*tile.markerScale
        visible: tile.selectingCandidate; accent: Theme.available; lineWidth: 2.8*tile.markerScale
    }
    Loader {
        objectName: "cardRimLoader"
        anchors.fill: parent
        anchors.margins: -7 * tile.markerScale
        enabled: false
        z: 1
        active: tile.visible && (tile.hoverRim || tile.operable || tile.effectQuestion)
        sourceComponent: Canvas {
            id: rimCanvas
            antialiasing: true
            // 同一张卡切换询问、可操作和悬停状态时刷新一次，不逐帧重画静态框。
            readonly property bool inset: tile.operable || tile.activatable || tile.effectActive
                || tile.effectQuestion || tile.chosen || tile.selectingCandidate || tile.related
            onInsetChanged: requestPaint()
            Connections {
                target: tile
                function onHoverRimChanged() { rimCanvas.requestPaint() }
                function onOperableChanged() { rimCanvas.requestPaint() }
                function onEffectQuestionChanged() { rimCanvas.requestPaint() }
            }
            onPaint: {
                const ctx = getContext("2d"), unit = tile.markerScale
                ctx.reset()
                if (unit <= 0) return
                ctx.scale(unit, unit)
                ctx.translate(7, 7)
                ctx.lineJoin = "round"
                ctx.lineCap = "round"
                const w = tile.width / unit, h = tile.height / unit
                if (tile.effectQuestion) Rim.question(ctx, w, h)
                else if (tile.operable) Rim.operable(ctx, w, h, Theme.operable)
                if (tile.hoverRim) Rim.hover(ctx, w, h, inset ? 2.5 : 0)
            }
        }
    }
    // 随机选中与指示物只亮一次，跟随消息自身的进度，不复用连锁流光。
    Loader {
        objectName: "cardFlash"
        anchors.fill: parent
        active: tile.flashProgress>=0
        enabled: false
        z: 2
        sourceComponent: Rectangle {
            readonly property real t: tile.flashProgress
            opacity: Math.max(0,Math.min(1,t/0.18,(1-t)/0.62))
            color: "transparent"
            border.color: "#a7efff"
            border.width: Math.max(1,3*tile.markerScale)
            radius: 3*tile.markerScale
            Rectangle {
                objectName: "cardFlashOuterRim"
                anchors.fill: parent
                anchors.margins: -3*tile.markerScale
                color: "transparent"
                border.color: Theme.own
                border.width: Math.max(1,1.5*tile.markerScale)
                radius: 5*tile.markerScale
            }
        }
    }
    Loader {
        objectName: "cardActivityLoader"
        anchors.fill: parent
        active: tile.visible && (tile.effectActive || (tile.activatable && !tile.chosen))
        sourceComponent: CardActivity { effectActive: tile.effectActive; waveSurface: tile.waveSurface }
    }
    // 只在轮到的场上卡片上加载。框和四角各自绘制一次，随后只移动四角并淡出。
    Loader {
        objectName: "targetFocus"
        anchors.fill: parent
        z: 3
        enabled: false
        active: tile.fieldTarget
        sourceComponent: Item {
            id: fx
            readonly property real u: tile.markerScale
            readonly property real progress: tile.targetHint?.progress ?? 1
            readonly property real reach: (9*Math.pow(Math.max(0,1-progress/0.47),2.4)+3)*u
            readonly property real fade: Math.min(1,(1-progress)/0.34)
            Canvas {
                id: rim
                anchors.fill: parent
                anchors.margins: -14*fx.u
                antialiasing: true
                opacity: fx.fade
                onPaint: {
                    const c=getContext("2d")
                    c.reset()
                    if(fx.u<=0)return
                    c.scale(fx.u,fx.u)
                    c.translate(14,14)
                    const w=fx.width/fx.u, h=fx.height/fx.u
                    c.lineJoin="round";c.lineCap="round"
                    function line(color,alpha,thick) {
                        c.lineWidth=thick;c.strokeStyle=Qt.alpha(color,alpha);c.stroke()
                    }
                    c.beginPath()
                    c.roundedRect(1,1,w-2,h-2,4,4)
                    line(Theme.relation,0.13,14)
                    line(Theme.relation,0.29,9)
                    line(Theme.relation,0.92,5.2)
                    line("#fff5fc",0.98,2.1)
                }
            }
            Repeater {
                model: 4
                delegate: Canvas {
                    required property int index
                    width: 49*fx.u;height:51*fx.u
                    objectName: "targetCorner-"+index
                    x: index%2 ? fx.width-width+13*fx.u+fx.reach : -13*fx.u-fx.reach
                    y: index>=2 ? fx.height-height+13*fx.u+fx.reach : -13*fx.u-fx.reach
                    antialiasing:true
                    opacity:fx.fade
                    onPaint: {
                        const c=getContext("2d")
                        c.reset()
                        if(fx.u<=0)return
                        c.scale(fx.u,fx.u)
                        c.translate(index%2?36:13,index>=2?38:13)
                        c.scale(index%2?-1:1,index>=2?-1:1)
                        c.lineJoin="round";c.lineCap="round"
                        c.beginPath()
                        c.moveTo(0,26);c.lineTo(0,4);c.quadraticCurveTo(0,0,4,0);c.lineTo(22,0)
                        function stroke(color,alpha,size) {
                            c.lineWidth=size;c.strokeStyle=Qt.alpha(color,alpha);c.stroke()
                        }
                        stroke(Theme.relationShadow,0.8,11)
                        stroke(Theme.relation,0.23,17)
                        stroke(Theme.relation,1,8)
                        stroke("#fff9fe",1,3.5)
                    }
                }
            }
        }
    }
    // 收拢结束后保留静态关系框，只有主动悬停才收放。
    Loader {
        objectName: "cardRelationOutline"
        anchors.fill: parent
        z: 2
        active: tile.related || tile.showingTarget
        visible: active
        readonly property real pulse: tile.relationFocused ? (Window.window?.relationPulse ?? 0) : 0
        // 只动边框，不改变卡图、蓝色发动流光或点击区域。
        scale: 1 - 0.10 * pulse
        opacity: tile.fieldTarget ? 1 : tile.targetHint ? (tile.showingTarget ? tile.targetHint.pulse : 0)
            : tile.trace && !tile.tracedTarget ? 0.28 : 1
        sourceComponent: Canvas {
            antialiasing: true
            readonly property real inset: 2.5 * tile.markerScale
            readonly property bool focused: tile.relationFocused || tile.tracedTarget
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
