import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme
import "CardGeometry.js" as Geometry
import "CardRim.js" as Rim

// 浏览和响应各保留一份滚动位置。临时看牌时不改动正在等待提交的候选和顺序。
Control {
    id: tray
    required property var controller
    property bool browsing: false
    property int player: 0
    property int location: 64
    property bool opened: false
    property var requestSerial
    readonly property var request: controller.request
    readonly property bool reveal: !browsing && controller.revealRequest
    readonly property bool selecting: !browsing && controller.cardRequest
    readonly property bool extra: browsing && location === 64 && controller.canBrowseFullExtra(player)
    readonly property bool mainDeck: browsing && opened && location === 1
    readonly property bool replayDeck: mainDeck && controller.canViewDeckOrder
    readonly property var remaining: {
        if (!mainDeck) return {}
        if (!replayDeck) return player === 0 ? client.remainingDeck : {}
        // 引擎从数组末尾抽牌。只反转展示副本，同名卡和未知卡都保留原来的位置。
        const stack = controller.playField.scene[player ? "opponentDeck" : "ownDeck"] || []
        return {size: stack.length, cards: stack.map(card => ({code: card.code})).reverse()}
    }
    readonly property bool newestFirst: browsing && (location === 16 || location === 32)
    property int hostInstance: 0
    readonly property bool overlay: browsing && location === 128
    readonly property var cards: !browsing || !opened ? [] : overlay
        ? controller.hostMaterials(hostInstance) : controller.pileCards(player, location)
    onCardsChanged: if (overlay && opened && !cards.length) Qt.callLater(() => {
        if (overlay && opened && !cards.length) close()
    })
    readonly property var choices: browsing && !overlay && !mainDeck && controller.actionRequest && !controller.gallery.opened
        ? controller.options.filter(o => !o.decline && !o.operationEffect
            && o.relativePlayer === player && o.location === location) : []
    // 本次浏览只记实例的显示位置与间距，操作和响应下标始终取最新请求。
    property var readingLayout: null
    function rememberLayout() {
        readingLayout = null
        if (opened && newestFirst && cards.length) {
            const layout = new Map()
            pileEntries.forEach((e,i) => layout.set(e.card.instance, {i, group:e.group, spaced:e.spaced}))
            readingLayout = layout
        }
    }
    readonly property var pileEntries: {
        // 同一实例可能参与多环。只认仍可追踪的来源和有效对象，最新一环优先。
        const rank = new Map()
        for (const link of controller.chainMarkers?.active || []) {
            const mark = id => { if (id) rank.set(id, Math.max(rank.get(id) || 0, link.number)) }
            mark(link.traceInstance)
            for (const id of link.targets || []) mark(id)
        }
        const up = [], down = []
        cards.forEach((card, sequence) => {
            const actions = newestFirst && controller.effectSource(card.instance) ? controller.effectActions(card.instance)
                : choices.filter(o => o.instance > 0 ? o.instance === card.instance
                    : o.sequence === (card.sequence ?? sequence))
            const list = extra && card.faceDown !== false ? down : up
            const chain = rank.get(card.instance) || 0
            const slot = readingLayout?.get(card.instance)
            list.push({card, sequence, actions, chain, group: slot?.group ?? (chain ? 0 : actions.length ? 1 : 2),
                spaced: slot?.spaced ?? (actions.length > 0), order: slot?.i ?? sequence})
        })
        // 只重排浏览列表，连锁中的可操作卡保留操作且不重复列出。同环及普通卡保持各区域原有的展示顺序。
        const list = newestFirst ? up.reverse() : up.concat(down)
        if (readingLayout) return list.sort((a,b) => a.order - b.order)
        list.forEach((entry,i) => entry.order = i)
        return list.sort((a,b) => a.group - b.group || b.chain - a.chain || a.order - b.order)
    }
    readonly property bool viewOnlyResponse: browsing && controller.chainRequest && !choices.length
    readonly property var entries: {
        if(!opened)return []
        if(mainDeck)return remaining.cards || []
        // 只读，按宿主上的素材顺序显示，不能借浏览提交当前选卡。
        if(overlay)return cards.map((card,sequence)=>({card,sequence,actions:[],group:2}))
        if(browsing)return pileEntries
        const list=controller.materialSelection?.options ?? controller.galleryOptions
        // 只折叠我方主卡组中位置明确且不重复的普通检索候选。保留每一张的原始响应序号。
        if(request.message!==15 || request.materialHint || !list.length
            || !list.every(o=>o.location===1 && o.relativePlayer===0 && o.code>0 && o.sequence>=0)
            || new Set(list.map(o=>o.sequence)).size!==list.length)return list
        const piles=new Map()
        for(const option of list) {
            if(!piles.has(option.code))piles.set(option.code,Object.assign({},option,{copies:[]}))
            piles.get(option.code).copies.push(option.index)
        }
        const codes=client.deckEditor.sortedCodes(Array.from(piles.keys()))
        return Array.from(codes,code=>piles.get(code))
    }
    readonly property bool sortRequest: selecting && request.message === 25
    readonly property bool iterative: selecting && request.message === 26
    readonly property bool materials: selecting && !sortRequest && (iterative || !!request.materialHint || !!controller.materialSelection)
    // 保留每个委托与响应索引的对应关系，仅重排显示位置。分次选材每次会收到新索引。
    readonly property var materialLayout: {
        if (!materials) return null
        const picked = [], rest = []
        entries.forEach((e, i) => {
            const order = iterative ? controller.pickHistory.findIndex(p => p.instance === e.instance)
                                    : controller.selected.indexOf(e.index)
            if (iterative ? e.alreadySelected : order >= 0) picked.push({i, order})
            else rest.push(i)
        })
        picked.sort((a,b) => a.order - b.order || a.i - b.i)
        const positions = []
        picked.map(p => p.i).concat(rest).forEach((i, position) => positions[i] = position)
        return {positions, count:picked.length}
    }
    function zoneName(location) {
        if (location & 0x80) return "叠放素材"
        return ({1:"卡组",2:"手牌",4:"场上",8:"魔陷区",16:"墓地",32:"除外",64:"额外"})[location] || ""
    }
    readonly property bool bothSides: selecting && entries.some(e => e.relativePlayer === 1)
        && entries.some(e => e.relativePlayer === 0)
    readonly property bool mixedEffects: !browsing && controller.pendingGallery && controller.mandatoryCount>0
        && controller.mandatoryCount<controller.pendingEffects.length
    readonly property bool showSources: mixedEffects || (selecting && !sortRequest && (bothSides
        || entries.some(e => e.location !== entries[0].location)))
    function sourceLabel(e) {
        if (mixedEffects) return e.choices?.some(o=>o.mandatoryEffect) ? "待处理" : "可选"
        const zone = zoneName(e.location)
        if (!zone) return ""
        return (e.relativePlayer === 1 ? "对方" : bothSides ? "我方" : "") + zone
    }
    readonly property string sourceName: {
        if (!selecting || request.message !== 15 || !entries.length) return ""
        const first = entries[0]
        const name = ({1:"卡组",2:"手牌",16:"墓地",32:"除外",64:"额外卡组"})[first.location]
        if (!name || !entries.every(e=>e.location===first.location && e.relativePlayer===first.relativePlayer))
            return ""
        return (first.relativePlayer ? "对方" : "我方") + name
    }
    readonly property string purpose: selecting && !controller.galleryTitle ? controller.selectionPurpose : ""
    readonly property string selectionDetail: {
        if (!selecting) return ""
        if (request.requiredCards?.length) return "必选 " + request.requiredCards.map(c=>c.label).join("、")
        if (controller.sumProgress) return "已选 "+chosenCount+(request.sumMode ? "" : " / "+limit)+" 张"
        if (sortRequest) return "依次点选"
        if (!purpose && !sourceName) return ""
        if (request.min === limit) return purpose ? sourceName : "选择 " + limit + " 张"
        const range = "选择 " + request.min + "–" + limit + " 张"
        return purpose && sourceName ? sourceName + "\n" + range : range
    }
    readonly property string title: browsing
        ? (player ? "对方" : "我方") + ({1:"主卡组",16:"墓地",32:"除外",128:"超量素材",64:extra ? "额外卡组" : "表侧额外"})[location]
        : controller.sumProgress ? (purpose || "选择卡片")
        : controller.galleryTitle || purpose || sourceName || request.title || (controller.actionRequest ? "选择操作" : "选择卡片")
    readonly property string identity: cards.map(c => c.instance).join("/")
    readonly property int chosenCount: iterative ? (materialLayout?.count || 0) : controller.selected.length
    readonly property int limit: request.max || 0
    readonly property color accent: browsing && player ? Theme.opponent : Theme.own
    readonly property bool pending: browsing && controller.gallery.opened
    // 纯额外候选沿用浏览网格。选材仍需把已选和未选分列，混合来源还要留出标签。
    readonly property bool extraGrid: opened && (browsing ? location === 64
        : !materials && !showSources && entries.length > 0 && entries.every(e => e.location === 64))
    readonly property int extraColumns: 10
    readonly property real waveGapRatio: 18 / 80
    readonly property int extraRows: extraGrid ? Math.ceil(entries.length / extraColumns) : 0
    readonly property int visibleExtraRows: Math.min(3, extraRows)
    readonly property real extraCardWidth: {
        if (!visibleExtraRows) return 0
        // 用最宽的波纹间距和普通卡距分别限宽，避免操作状态变化时卡图跟着缩放。
        const span = width - prompt.width - actions.width - 50 - (extraRows > visibleExtraRows ? 8 : 0)
        const room = controller.stage.height * 0.66 - 48
        return Math.max(1, Math.min(controller.handCardHeight * 177 / 254,
            (span - (extraColumns - 1) * Geometry.handGap) / extraColumns,
            span / (extraColumns + (extraColumns - 1) * waveGapRatio),
            (room - (visibleExtraRows - 1) * Geometry.handGap) / visibleExtraRows * 177/254,
            room / (visibleExtraRows * 254/177 + (visibleExtraRows - 1) * waveGapRatio)))
    }
    function extraSpacing(a, b) {
        const ratio = a && b ? waveGapRatio : a || b ? 12/80 : 0
        return Math.max(Geometry.handGap, extraCardWidth * ratio)
    }
    // 每排独立计算横向留白，末排仍然靠左。行间只为相邻两排实际存在的波纹留空。
    readonly property var extraLayout: {
        const x = [], y = []
        let widest = 0, bottom = 0, visibleBottom = 0, previousLit = false
        const h = extraCardWidth * 254/177
        for (let row = 0; row < extraRows; ++row) {
            const first = row*extraColumns, end = Math.min(first+extraColumns, entries.length)
            let edge = 0, lastLit = false, rowLit = false
            for (let i = first; i < end; ++i) {
                const lit = !!entries[i].actions?.length
                if (i > first) edge += extraSpacing(lastLit, lit)
                x.push(edge)
                edge += extraCardWidth
                lastLit = lit
                rowLit = rowLit || lit
            }
            widest = Math.max(widest, edge)
            if (row) bottom += extraSpacing(previousLit, rowLit)
            y.push(bottom)
            bottom += h
            if (row < visibleExtraRows) visibleBottom = bottom
            previousLit = rowLit
        }
        return {x, y, width:widest, height:bottom, visibleHeight:visibleBottom}
    }
    readonly property real extraHeight: extraRows ? extraLayout.visibleHeight + 48 : 0
    readonly property real labelSpace: showSources ? 24 : 0
    // 主卡组最多四排，录像逐张展示，实战和练习合并同卡号。
    readonly property int deckColumns: Math.min(Math.max(1,entries.length),Math.max(10,Math.ceil(entries.length/4)))
    readonly property int deckRows: Math.max(1,Math.ceil(entries.length/deckColumns))
    readonly property real deckGap: 5
    readonly property real deckCardHeight: Math.max(1,Math.min(132,
        Math.floor(((width-prompt.width-actions.width-30+deckGap)/deckColumns-deckGap)*254/177),
        Math.floor((controller.stage.height*0.66-32+deckGap)/deckRows-deckGap)))
    readonly property real deckHeight: deckRows*(deckCardHeight+deckGap)-deckGap+32
    readonly property real tileHeight: mainDeck ? deckCardHeight : extraGrid ? extraCardWidth * 254/177
        : grid ? grid.cardHeight : Math.min(controller.handCardHeight, height-32)
    readonly property real tileWidth: tileHeight * 177 / 254
    readonly property var splits: {
        if (extraGrid) return []
        if (!browsing) {
            const count = materialLayout?.count || 0
            return count > 0 && count < entries.length ? [count] : []
        }
        const result = []
        for (let i=1; i<entries.length; ++i)
            if (entries[i-1].group !== entries[i].group) result.push(i)
        return result
    }
    readonly property int splitAt: splits[0] || 0
    readonly property real cardGap: materials || showSources ? 14 : Geometry.handGap
    readonly property bool highlightedFirst: newestFirst && entries[0]?.group < 2
    // 可发动卡和连锁卡沿用相同的分组留白，普通卡之间不加宽。
    readonly property real waveClearance: 24
    readonly property real edgeSpace: highlightedFirst ? waveClearance + titleDivider.width - rail.anchors.leftMargin : 10
    readonly property real groupGap: highlightedFirst ? waveClearance + titleDivider.width + 15 : 30
    // 墓地和除外不叠放。连锁组内也可能有可发动卡，按相邻两张的实际状态留出波纹间距。
    readonly property var pileOffsets: {
        if (!newestFirst || !entries.length) return []
        const offsets = [0]
        for (let i=1; i<entries.length; ++i) {
            const prev = entries[i-1], next = entries[i]
            let gap = cardGap
            if (prev.group !== next.group)
                gap = next.spaced ? 2 * waveClearance + titleDivider.width : groupGap
            else if (prev.spaced && next.spaced)
                gap = Math.max(cardGap, tileWidth * waveGapRatio)
            offsets.push(offsets[i-1] + tileWidth + gap)
        }
        return offsets
    }
    // 宽高只取决于外层舞台和单排基准。换行后弹窗增高，不反过来放大卡图。
    readonly property var grid: {
        if (!entries.length || extraGrid || (browsing && !overlay)) return null
        const count = entries.length
        const base = browsing ? Math.min(controller.handCardHeight, controller.trayBaseHeight - 32)
                              : Math.max(48, controller.trayBaseHeight - 40 - labelSpace)
        const span = width - prompt.width - actions.width - 2*(rail.anchors.leftMargin + edgeSpace)
        const middle = splitAt ? groupGap - cardGap : 0
        const across = (h) => Math.floor((span - middle + cardGap) / (h * 177/254 + cardGap))
        const single = count <= Math.min(extraColumns, across(base))
        // 两排仍放不下时向下滚动，右侧给滚动条留出独立空间。
        const rowGap = 16
        const maxHeight = (controller.stage.height * 0.66 - 40 - rowGap)/2 - labelSpace
        const preferred = single ? base : Math.max(48, Math.min(base, maxHeight))
        const capacity = Math.max(splitAt ? 2 : 1, Math.min(extraColumns, across(preferred)))
        const rest = count - splitAt
        let left = splitAt
        let right = rest
        if (!single) {
            // 优先让两边各自均分成两排，长列表则按张数分配列数。
            left = Math.ceil(splitAt/2)
            right = Math.ceil(rest/2)
            if (left + right > capacity) {
                left = splitAt ? Math.max(1, Math.min(capacity-1, Math.round(capacity*splitAt/count))) : 0
                right = capacity-left
            }
        }
        const columns = left + right
        const pickedRows = left ? Math.ceil(splitAt/left) : 0
        const rows = Math.max(pickedRows, Math.ceil(rest/right))
        const room = span - middle - (rows > 2 ? 2*(verticalBar.hitSize-edgeSpace) : 0) - (columns-1)*cardGap
        const cardHeight = Math.max(1, Math.min(preferred, room/columns * 254/177))
        const step = cardHeight * 177/254 + cardGap
        const rowStep = cardHeight + labelSpace + rowGap
        return {left, right, rows, pickedRows, step, rowStep, cardHeight,
                rightX: left*step + middle, width: columns*step - cardGap + middle,
                height: Math.min(2,rows)*rowStep - rowGap + 40}
    }
    readonly property real layoutHeight: grid ? grid.height : extraHeight
    readonly property bool vertical: extraGrid || !!grid
    function gridY(index) {
        const top = (rail.height - grid.height + 40)/2
        if (index >= splitAt) return top + Math.floor((index-splitAt)/grid.right)*grid.rowStep
        // 右侧长列表滚动时，已选区只滚到自身末行，仍可直接点选撤回。
        const limit = Math.max(0, grid.pickedRows-2)*grid.rowStep
        return top + Math.floor(index/grid.left)*grid.rowStep + Math.max(0,rail.contentY-limit)
    }
    function offsetFor(index) {
        if (extraGrid) return extraLayout.x[index] || 0
        if (mainDeck) return index % deckColumns * (tileWidth + deckGap)
        if (!grid) return pileOffsets[index] || 0
        return index < splitAt ? index % grid.left * grid.step
            : grid.rightX + (index-splitAt) % grid.right * grid.step
    }
    visible: opened
    padding: 0
    background: null
    readonly property real naturalWidth: extraGrid ? extraLayout.width
        : mainDeck ? deckColumns * (tileWidth + deckGap) - deckGap : grid ? grid.width : pileOffsets.length
        ? pileOffsets[pileOffsets.length-1] + tileWidth + cardGap : 0
    readonly property real spare: mainDeck ? 0 : Math.max(0,width-prompt.width-actions.width-naturalWidth-64)
    function open(instance = 0) {
        requestSerial = request.serial
        opened = true
        Qt.callLater(position, instance)
    }
    function close() { opened = false }
    function position(instance) {
        if (!opened) return
        rail.cancelFlick()
        rail.contentY = 0
        const last = Math.max(0, rail.contentWidth - rail.width)
        const i = instance ? entries.findIndex(e => e.card?.instance === instance) : -1
        if (extraGrid && i >= 0)
            rail.contentY = Math.max(0, Math.min(rail.contentHeight-rail.height, extraLayout.y[Math.floor(i/extraColumns)] + (tileHeight-rail.height)/2))
        rail.contentX = i >= 0 ? Math.min(last, Math.max(0, offsetFor(i) + (tileWidth-rail.width)/2))
                              : 0
    }
    onIdentityChanged: if (browsing) {
        rememberLayout()
        if (opened) Qt.callLater(position, 0)
    }
    function activate(entry, anchor) {
        if (requestSerial !== request.serial || !visible || reveal || mainDeck || overlay) return
        if(entry.copies) {
            const next=entry.copies.find(i=>!controller.selected.includes(i))
            if(next!==undefined && chosenCount<limit)controller.toggle(next,anchor)
            else {
                // 已满时再点同名卡，撤回该组最后选入的一张，即使这组还有余量。
                const last=entry.copies.filter(i=>controller.selected.includes(i)).pop()
                if(last!==undefined)controller.toggle(last,anchor)
            }
            return
        }
        const actions = browsing ? entry.actions : entry.choices || [entry]
        if (newestFirst && actions.length) {
            controller.activateOptions(actions, anchor, {player, location, instance:entry.card.instance}, true)
            return
        }
        if (controller.chainAsking && !(browsing && actions.length)) return
        if (!browsing && controller.pendingGallery) {
            controller.choosePendingEffect(actions, anchor)
            return
        }
        if (actions.length > 1 || (controller.actionRequest && actions.length
                && (controller.chainRequest || actions[0].action==="发动效果"))) controller.activateOptions(actions, anchor)
        else if (controller.actionRequest && actions.length) controller.send(actions[0].index, requestSerial)
        else if (selecting) controller.toggle(entry.index,anchor)
        else if (browsing && entry.card?.instance && !extra) client.activateCard(entry.card.instance)
    }
    contentItem: Item {
        Column {
            id: prompt
            // 攻击力等多位数合计需要比等级更多的空间。
            readonly property real sumWidth: tray.selecting && tray.controller.sumProgress
                ? Math.ceil(progressFont.advanceWidth(tray.controller.sumProgress)) + 14 : 0
            width: Math.max(sumWidth, tray.extraGrid ? 114 : Math.min(178, Math.max(114, tray.width * 0.108)))
            x: tray.controller.chainInset ? 0 : tray.spare/2
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            FontMetrics { id: titleFont; font.pixelSize: 24; font.bold: true }
            FontMetrics { id: progressFont; font.pixelSize: 18; font.bold: true }
            Label {
                width: parent.width - 12; x: 6
                objectName: "trayTitle"
                text: tray.title; color: Theme.text
                readonly property bool singleLine: titleFont.advanceWidth(text) <= width * 1.5
                font.pixelSize: singleLine ? 24 : 20; font.bold: true
                fontSizeMode: singleLine ? Text.HorizontalFit : Text.FixedSize
                minimumPixelSize: 16
                wrapMode: singleLine ? Text.NoWrap : Text.Wrap
                maximumLineCount: hint.visible ? 2 : 3; elide: Text.ElideRight
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                HoverHandler { id: titleHover }
                ToolTip.visible: truncated && titleHover.hovered
                ToolTip.text: text
            }
            Label {
                width: parent.width - 2*x
                x: tray.selecting && tray.controller.sumProgress ? 6 : 0
                horizontalAlignment: Text.AlignHCenter
                text: tray.selecting && tray.controller.sumProgress ? tray.controller.sumProgress
                    : tray.iterative ? "已选 " + tray.chosenCount + " 张" : tray.selecting ? tray.chosenCount + " / " + tray.limit
                    : (tray.mainDeck ? tray.remaining.size ?? 0 : tray.entries.length) + " 张"
                color: tray.accent; font.pixelSize: 26; font.bold: true
                fontSizeMode: Text.HorizontalFit; minimumPixelSize: 18
            }
            Label {
                id: hint
                objectName: "trayHint"
                width: parent.width - 12; x: 6
                readonly property string error: tray.browsing ? "" : tray.controller.session.error || ""
                text: tray.remaining.uncertain ? "仅列可能剩余的卡" : error || (tray.pending ? "临时查看" : tray.selectionDetail)
                visible: !!text
                font.pixelSize: 16
                textFormat: Text.PlainText; color: error ? Theme.error : Theme.secondary
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                HoverHandler { id: hintHover }
                ToolTip.visible: truncated && hintHover.hovered
                ToolTip.text: text
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 4
                Repeater {
                    model: tray.selecting && !tray.request.sumMode && tray.limit > 1 && tray.limit <= 6 ? tray.limit : 0
                    Rectangle {
                        required property int index
                        width: 13; height: 3; radius: 1
                        color: index < tray.chosenCount ? tray.accent : Theme.border
                    }
                }
            }
        }
        component TrayDivider: Rectangle {
            enabled: false
            width: 1; height: tray.height*0.72
            gradient: Gradient {
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 0.5; color: tray.accent }
                GradientStop { position: 1; color: "transparent" }
            }
        }
        TrayDivider {
            id: titleDivider
            objectName: "trayTitleDivider"
            anchors.left: prompt.right
            anchors.verticalCenter: parent.verticalCenter
        }
        Flickable {
            id: rail
            objectName: "galleryGrid"
            anchors.left: prompt.right
            anchors.right: actions.left
            anchors.top: parent.top; anchors.bottom: parent.bottom
            anchors.margins: 5
            // 用满牌条上下的留白，避免拖动时按到卡面或来源文字。
            anchors.topMargin: contentWidth > width ? 0 : 5
            anchors.bottomMargin: anchors.topMargin
            contentWidth: tray.vertical || tray.mainDeck ? width : Math.max(width, 2 * tray.edgeSpace + tray.offsetFor(tray.entries.length-1) + tray.tileWidth)
            contentHeight: height + (tray.grid ? Math.max(0, tray.grid.rows-2) * tray.grid.rowStep
                : tray.extraLayout.height - tray.extraLayout.visibleHeight)
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: tray.vertical ? Flickable.VerticalFlick : Flickable.HorizontalFlick
            ScrollBar.vertical: SideraScrollBar { id: verticalBar; largeTarget: true }
            ScrollBar.horizontal: SideraScrollBar { id: cardBar; largeTarget: true }
            WheelHandler {
                target: null
                enabled: !tray.vertical
                orientation: Qt.Vertical
                onWheel: event => {
                    rail.cancelFlick()
                    rail.contentX = Math.max(0, Math.min(rail.contentWidth-rail.width, rail.contentX -
                        (event.pixelDelta.y || event.angleDelta.y*(tray.tileWidth+tray.cardGap)/120)))
                    event.accepted = true
                }
            }
            readonly property real startX: tray.highlightedFirst ? tray.edgeSpace
                : Math.max(tray.edgeSpace,(rail.width-tray.naturalWidth)/2)
            component GroupDivider: TrayDivider {
                required property int at
                visible: at > 0
                x: rail.startX + (tray.highlightedFirst
                    ? tray.offsetFor(at-1) + tray.tileWidth + tray.waveClearance
                    : tray.offsetFor(at) - (tray.groupGap + width)/2)
                y: rail.contentY + (rail.height - height)/2
            }
            GroupDivider { objectName: "trayDivider"; at: tray.splitAt }
            GroupDivider { objectName: "trayChainDivider"; at: tray.splits[1] || 0 }
            Item { id: waves; z: 1000; enabled: false; width: rail.contentWidth; height: rail.contentHeight }
            Repeater {
                model: tray.entries.length
                delegate: Loader {
                    id: slot
                    required property int index
                    readonly property var entry: tray.entries[index] || ({})
                    readonly property bool playable: !!entry.actions?.length
                    readonly property int position: tray.materialLayout?.positions[index] ?? index
                    readonly property int order: tray.controller.selected.indexOf(entry.index)
                    readonly property int picked: entry.copies?.filter(i=>tray.controller.selected.includes(i)).length || 0
                    readonly property real centeredY: (rail.height - height) / 2 - 2
                    x: rail.startX + tray.offsetFor(position)
                    y: tray.mainDeck ? (rail.height - tray.deckHeight + 32)/2 + Math.floor(position/tray.deckColumns)*(height+tray.deckGap)
                        : tray.extraGrid ? (rail.contentHeight - tray.extraLayout.height)/2
                            + (tray.extraLayout.y[Math.floor(position/tray.extraColumns)] || 0)
                        : tray.grid ? tray.gridY(position)
                        : rail.contentWidth <= rail.width ? centeredY : Math.min(centeredY,
                            rail.height - cardBar.hitSize - height)
                    width: tray.tileWidth
                    height: tray.tileHeight
                    // 长墓地和除外区只提前准备视口两端各一张。保留可响应项及按住的卡，滚动不丢本次操作。
                    property bool interacting: false
                    active: !tray.newestFirst || tray.entries.length<=12 || playable || !!entry.chain
                        || (tray.pileOffsets.length===tray.entries.length
                            && tray.pileOffsets[position]+rail.startX+2*width>=rail.contentX
                            && tray.pileOffsets[position]+rail.startX-width<=rail.contentX+rail.width)
                        || interacting
                    z: item?.hovered || item?.actionMenuOpen ? 500 : item?.related || item?.effectActive ? 200 + position : position
                    Item {
                        id: wave
                        parent: waves
                        x: slot.x; y: slot.y
                        width: slot.width; height: slot.height
                    }
                    Label {
                        objectName: "materialSource"
                        visible: tray.showSources
                        text: visible ? tray.sourceLabel(slot.entry) : ""
                        anchors.top: parent.bottom
                        anchors.topMargin: 5
                        width: slot.width
                        horizontalAlignment: Text.AlignHCenter
                        font.pixelSize: 16
                        font.weight: Font.DemiBold
                        fontSizeMode: Text.HorizontalFit
                        minimumPixelSize: 12
                        color: slot.entry.relativePlayer === 1 ? Theme.opponent : Theme.own
                    }
                    sourceComponent: CardTile {
                        id: tile
                        objectName: tray.replayDeck ? "replayDeckCard-" + slot.index
                            : tray.overlay ? "overlayCard-" + slot.entry.card.instance : tray.mainDeck ? "remainingCard-" + slot.entry.code : tray.extra ? "extraDeckCard-" + slot.entry.sequence
                            : tray.browsing ? "card-" + (cardData.instance || 0) : "galleryCard-" + (slot.entry.index ?? slot.index)
                        compact: true
                        // 场面快照会重建条目。卡号不变时保留原卡图和悬停详情。
                        readonly property int lookupCode: slot.entry.code || 0
                        cardData: tray.browsing && !tray.mainDeck ? slot.entry.card || ({empty:true})
                            : lookupCode ? client.cardInfo(lookupCode)
                            : ({code:0,kind:"hidden",name:"未公开卡片",known:false})
                        backIndex: Theme.backIndex(tray.browsing ? tray.player : slot.entry.relativePlayer,
                            tray.browsing ? tray.location : slot.entry.location, cardData)
                        knownBackAmount: tray.extra ? 0 : Theme.showsKnownBack(cardData,false) ? 1 : 0
                        chosen: tray.selecting && (slot.order >= 0 || slot.entry.alreadySelected === true)
                        activatable: slot.playable
                        waveSurface: wave
                        targetHint: tray.controller.targetHints.find(h=>h.instance===cardData.instance) || null
                        previewByCode: !tray.browsing || tray.extra || tray.mainDeck
                        // 回放洗牌时卡位不动，指针下的卡变了也要同步左栏。
                        onCardDataChanged: if (hovered && cardData.code && (tray.replayDeck || (tray.extra && client.session.replayMode)))
                            refreshHoverPreview()
                        previewContext: tray.extra || tray.mainDeck ? {player:tray.player, instance:cardData.instance || 0}
                            : !tray.browsing && [0,1].includes(slot.entry.relativePlayer)
                            ? {player:slot.entry.relativePlayer, instance:slot.entry.instance || 0} : null
                        hintText: tray.browsing ? cardData.hintText || "" : hovered && slot.entry.instance && slot.entry.code
                            ? client.instanceHints(slot.entry.instance,slot.entry.code) : ""
                        ToolTip.text: (slot.entry.description || slot.entry.label || cardData.name || "")
                            + (slot.entry.copies ? "\n可选 "+slot.entry.copies.length+" 张，已选 "+slot.picked+" 张" : "")
                        containmentMask: QtObject {
                            function contains(point: point): bool {
                                return point.x>=0 && point.y>=0 && point.y<tile.height && point.x<tile.width
                            }
                        }
                        Loader {
                            objectName: "extraFaceUp"
                            active: tray.extra && tile.cardData.faceDown === false
                            visible: active
                            enabled: false
                            anchors.fill: parent
                            z: 1
                            sourceComponent: Canvas {
                                antialiasing: true
                                onPaint: {
                                    const ctx = getContext("2d")
                                    ctx.reset()
                                    if (width <= 0 || height <= 0) return
                                    Rim.faceUpExtra(ctx, width, height)
                                }
                            }
                        }
                        onPressedChanged: slot.interacting=pressed || actionMenuOpen
                        onActionMenuOpenChanged: slot.interacting=pressed || actionMenuOpen
                        property var pressedEntry
                        onPressed: pressedEntry = slot.entry
                        onClicked: if (pressedEntry === slot.entry) tray.activate(slot.entry,tile)
                        // 只认场上仍可追踪的实例，同名卡和洗牌前的旧位置不能代替它。
                        readonly property var links: tray.browsing && cardData.instance && tray.controller.chainMarkers?.visible
                            ? tray.controller.chainMarkers.active.filter(l => l.traceInstance === cardData.instance) : []
                        Repeater {
                            model: tile.links.length
                            delegate: ChainBadge {
                                required property int index
                                markers: tray.controller.chainMarkers
                                peers: tile.links
                                link: peers[index] || ({})
                                objectName: "pileChainMarker-" + (link.number || 0)
                                visible: rank >= 0
                                center: Qt.point(tile.width/2,tile.height/2)
                                unit: tile.width / 76
                                z: 10
                            }
                        }
                        Label {
                            objectName: tray.sortRequest ? "sortOrder" : "copyCount"
                            visible: (tray.mainDeck && slot.entry.count > 1) || !!slot.entry.copies || (tray.sortRequest && slot.order >= 0)
                            x: 3; anchors.bottom: parent.bottom; anchors.bottomMargin: 4
                            text: tray.mainDeck ? (tray.remaining.uncertain ? "≤" : "×") + slot.entry.count : tray.sortRequest ? String(slot.order + 1)
                                : (slot.picked ? slot.picked+"/" : "×")+(slot.entry.copies?.length || 0)
                            color: tile.chosen ? Theme.primaryInk : Theme.text
                            font.pixelSize: 14; font.bold: true
                            padding: 2; leftPadding: 5; rightPadding: 5
                            background: Rectangle { radius: 3; color: tile.chosen ? Theme.selected : "#ed061a25" }
                        }
                    }
                }
            }
        }
        // 右侧收起区延伸至边缘，留白中仍可直接切换到另一个牌堆。
        IconAction {
            id: collapsePile
            visible: tray.newestFirst && !tray.pending
            objectName: visible ? "trayPrimary" : ""
            symbol: "chevron"; caption: true; iconAfter: true
            text: "收起"; idleInk: Theme.own
            font.pixelSize: 19; font.weight: Font.DemiBold
            anchors.left: actions.left; anchors.right: actions.right
            anchors.top: parent.top; anchors.bottom: parent.bottom
            containmentMask: QtObject {
                function contains(point: point): bool {
                    if (point.x < 0 || point.y < 0 || point.x >= collapsePile.width || point.y >= collapsePile.height)
                        return false
                    return Math.abs(point.y - collapsePile.height / 2) <= 24
                        || !tray.controller.playField?.browseTarget?.(collapsePile, point.x, point.y)
                }
            }
            background: ActionBeam {
                anchors.centerIn: parent
                width: 92; height: 42
                opacity: collapsePile.down || collapseMargin.pressed ? 0.42
                    : collapsePile.hovered || collapseMargin.containsMouse ? 1 : 0.36
            }
            onClicked: tray.close()
        }
        MouseArea {
            id: collapseMargin
            visible: collapsePile.visible
            anchors.left: collapsePile.right; anchors.right: parent.right
            anchors.top: parent.top; anchors.bottom: parent.bottom
            hoverEnabled: true
            containmentMask: QtObject {
                function contains(p: point): bool {
                    return p.x >= 0 && p.y >= 0 && p.x < collapseMargin.width && p.y < collapseMargin.height
                        && !tray.controller.playField?.browseTarget?.(collapseMargin, p.x, p.y)
                }
            }
            onClicked: tray.close()
        }
        Column {
            id: actions
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            anchors.rightMargin: tray.controller.chainInset ? tray.spare : tray.spare/2
            width: tray.reveal && tray.request.autoDismiss ? 12 : tray.browsing && tray.extraGrid && !tray.pending ? 76 : 116
            spacing: 7
            // 提前确认出现或收起时，取消和清空仍留在原位。
            topPadding: tray.selecting && !tray.iterative && tray.request.min < tray.limit && !primaryAction.visible
                ? primaryAction.height + spacing : 0
            UiButton {
                id: primaryAction
                objectName: collapsePile.visible ? "" : "trayPrimary"
                width: actions.width - 12; height: 39
                font.pixelSize: 18; font.weight: Font.DemiBold
                primary: !tray.browsing && !tray.sortRequest
                readonly property bool finish: tray.iterative && tray.request.finishable === true
                visible: (tray.browsing && !collapsePile.visible) || (tray.reveal && !tray.request.autoDismiss) || tray.sortRequest || finish
                    || (tray.selecting && tray.controller.canFinishEarly)
                enabled: tray.browsing || tray.reveal || finish || (tray.sortRequest ? !!tray.chosenCount : tray.controller.canConfirm)
                text: tray.pending ? "返回选卡" : tray.browsing ? "收起" : tray.reveal ? "确定"
                    : tray.sortRequest ? "撤回" : tray.chosenCount ? "确认选择" : "不选"
                onClicked: {
                    if (tray.browsing) tray.close()
                    else if (tray.requestSerial === tray.request.serial) {
                        if (tray.reveal) tray.controller.send(0, tray.requestSerial)
                        else if (finish) tray.controller.cancelSelection()
                        else if (tray.sortRequest) tray.controller.selected = tray.controller.selected.slice(0,-1)
                        else tray.controller.confirm()
                    }
                }
            }
            UiButton {
                width: actions.width - 12; height: 36
                font.pixelSize: 17
                visible: tray.selecting && tray.request.cancelable === true && !primaryAction.finish
                text: tray.request.cancelLabel || "取消"
                onClicked: tray.controller.cancelSelection()
            }
            IconAction {
                objectName: "trayClear"
                anchors.horizontalCenter: primaryAction.horizontalCenter
                visible: tray.selecting && tray.request.message !== 26 && tray.limit > 1
                enabled: tray.chosenCount > 0
                symbol: "reset"; text: "清空"
                onClicked: tray.controller.selected = []
            }
        }
    }
}
