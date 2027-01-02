import QtQuick
import QtQuick.Controls
import "Theme.js" as Theme
import "CardGeometry.js" as Geometry

Item {
    id: grid
    required property var editor
    required property Item dragLayer
    // 排行只提供牌区数据，不接入可写草稿或拖动层。
    property var previewSections: null
    readonly property bool readOnly: previewSections !== null
    property var opening: null
    property var origins: []
    property real travel: 1
    property real rowEntry: 1
    readonly property bool editing: !readOnly && !exchanging && travel === 1
    signal inspect(var card)

    readonly property bool exchanging: !!opening || !!editor?.siding
    property bool retainSlots: false
    property int warmSlots: 0
    readonly property bool hasSlots: retainSlots || visible || warmSlots > 0
    readonly property var sections: !hasSlots ? [] : readOnly ? previewSections : opening ? opening.sections : editor.sections
    readonly property int gap: opening && height >= 760 ? 5 : 4
    readonly property int inset: 7
    function sideRail(w) {
        return Math.round(Math.max(72, Math.min(88, 72 + (w - 600) * 0.1)))
    }
    readonly property int rail: {
        if (opening) return width < 620 ? 72 : 88
        if (editor?.siding) return sideRail(width)
        return Math.round(Math.max(64, Math.min(88, 64 + (width - 688) * 0.075)))
    }
    readonly property int heading: 6
    readonly property int bottomInset: 6
    readonly property int zoneGap: 6

    // 先扣掉统计栏和分区留白，再比较每种排法能完整显示的卡宽。
    // 用标准的 40 / 15 / 15 预留行数，移卡时只改变区内步长。
    readonly property int sectionInsets: 3 * (heading + bottomInset) + 2 * zoneGap
    readonly property int available: height - sectionInsets
    function widthFor(columns, span) {
        return Math.floor((span - 2 * inset - (columns - 1) * gap) / columns)
    }
    function heightLimitFor(rows, room) {
        return Math.floor(Math.floor((room - (rows - 3) * gap) / rows) * 177 / 254)
    }
    function adaptiveLayout(span, room) {
        let best = { columns: 10, other: 1, tile: 10 }
        // 40 张主卡不叠放。额外和副卡各 15 张时，至少露出约三分之二的卡面。
        for (const columns of [10, 8, 7, 6, 5, 4]) {
            const main = Math.ceil(40 / columns)
            const other = columns === 10 ? 1 : columns >= 6 ? 2 : 3
            const size = Math.min(widthFor(columns, span), heightLimitFor(main + 2 * other, room))
            if (size <= best.tile) continue
            // 卡宽不变就尽量多排一行，避免副卡相互遮挡。
            const spread = Math.ceil(15 / columns)
            best = { columns, tile: size, other: heightLimitFor(main + 2 * spread, room) >= size ? spread : other }
        }
        return best
    }
    function sideTileWidth(w, h) {
        return adaptiveLayout(w - sideRail(w), h - sectionInsets).tile
    }
    // 排行按十列宽度计算自身高度，自定义起手也沿用固定的四行。
    readonly property var layoutPlan: readOnly || opening
        ? { columns: 10, other: 1 }
        : adaptiveLayout(width - rail, available)
    readonly property int spanCount: layoutPlan.columns
    readonly property int mainRows: Math.ceil(40 / spanCount)
    readonly property int otherRows: layoutPlan.other
    readonly property int totalRows: mainRows + 2 * otherRows
    readonly property int rowGaps: totalRows - 3
    readonly property int tileWidth: layoutPlan.tile ?? Math.max(10,
        Math.min(heightLimitFor(totalRows, available), widthFor(spanCount, width - rail)))
    implicitHeight: readOnly ? totalRows * Math.ceil(widthFor(10, width - rail) * 254 / 177) + rowGaps * gap + sectionInsets : 0
    readonly property int tileHeight: Math.round(tileWidth * 254 / 177)
    readonly property int rowGap: Math.max(gap, Math.min(opening ? 9 : 14,
        Math.floor((available - totalRows * tileHeight) / rowGaps)))
    readonly property int spare: Math.max(0, available - totalRows * tileHeight - rowGaps * rowGap)
    readonly property int shortSection: heading + otherRows * tileHeight + (otherRows - 1) * rowGap
        + bottomInset + Math.floor(spare / 4)

    function cardAt(zone, index) { return groups.itemAt(zone)?.tiles.itemAt(index) }

    // 点击和拖放共用落牌反馈。拖放被接收时，牌组还没校验目标区域和容量。
    function addCard(code, zone, source = null) {
        const counts = source ? sections.map(s => s.cards.length) : []
        if (!editor.add(code, zone)) return
        client.playUiSound("carddrop")
        if (!source || !editing) return
        const dest = sections.findIndex((s,i) => s.cards.length > counts[i])
        const tile = cardAt(dest, counts[dest])
        if (!tile) return
        flight.start = source.mapToItem(dragLayer, source.width / 2, source.height / 2)
        flight.end = tile.mapToItem(dragLayer, tile.width / 2, tile.height / 2)
        flight.targetTile = tile
        fly.restart()
    }
    // 搜索添加沿弧线飞到实际入组的位置，结束后直接交还原卡面。
    Loader {
        id: flight
        parent: grid.dragLayer
        property Item targetTile
        property point start
        property point end
        property real progress: 1
        active: !!targetTile && grid.visible && grid.editing && progress < 1
        visible: active
        z: 900
        width: grid.tileWidth; height: grid.tileHeight
        x: start.x + (end.x - start.x) * progress - width / 2
        y: start.y + (end.y - start.y) * progress - height / 2 - 70 * Math.sin(Math.PI * progress)
        scale: 1 + 0.09 * Math.sin(Math.PI * progress)
        sourceComponent: DeckThumbnail { cardData: flight.targetTile?.modelData ?? ({empty:true}) }
        NumberAnimation on progress {
            id: fly
            running: false; from: 0; to: 1; duration: 370; easing.type: Easing.OutCubic
        }
    }
    onSectionsChanged: if (flight) flight.targetTile = null
    function moveCard(from, index, to, before = -1) {
        if (!(opening || editor).move(from, index, to, before)) return false
        client.playUiSound("carddrop")
        return true
    }
    // 移除卡片时末位控件可能被销毁，在网格上下文里播放音效。
    function clickCard(zone, index, card, event) {
        inspect(card)
        if (readOnly) return
        forceActiveFocus()
        const right = event.button === Qt.RightButton
        if (event.button === Qt.MiddleButton) {
            if (editor.duplicateCard(zone, index)) client.playUiSound("cardpick")
        } else if ((exchanging && right) || (!right && (event.modifiers & Qt.ShiftModifier))) {
            const target = zone === 2 ? (Theme.extraDeckType(card) ? 1 : 0) : 2
            moveCard(zone, index, target)
        } else if (opening) {
            opening.toggle(zone, index)
        } else if (right) {
            const section = groups.itemAt(zone)
            const layout = section.currentLayout()
            if (!editor.remove(zone, index)) return
            if (editing) section.fillGap(index, layout)
            client.playUiSound("carddrop")
        }
    }

    Repeater {
        id: groups
        model: grid.sections.length
        delegate: Rectangle {
            id: section
            required property int index
            readonly property var modelData: grid.sections[index]
            property alias tiles: tiles
            property int removedIndex: -1
            property var previousLayout
            property real refill: 1
            function currentLayout() { return {columns: cards.columns, step: cards.step} }
            function fillGap(at, layout) {
                previousLayout = layout
                removedIndex = at
                closeGap.restart()
            }
            onModelDataChanged: removedIndex = -1
            NumberAnimation on refill {
                id: closeGap
                running: false; from: 0; to: 1; duration: 225; easing.type: Easing.OutCubic
            }
            readonly property int draggedIndex: grid.editing && drop.insertion >= 0
                && drop.drag.source?.fromZone === index ? drop.drag.source.fromIndex : -1
            // 卡位与卡片数据分离。拖动换位只更新各位置的内容，增删只影响末尾。
            ListModel { id: slots }
            readonly property int cardCount: {
                const count = modelData?.cards.length ?? 0
                if (grid.retainSlots || grid.visible) return count
                // 用户提前打开时立即补齐，已准备好的卡位继续复用。
                let remaining = grid.warmSlots
                for (let i=0; i<index; ++i) remaining -= grid.sections[i]?.cards.length ?? 0
                return Math.min(count, Math.max(0, remaining))
            }
            function syncSlots() { Geometry.syncDeckSlots(slots, cardCount) }
            onCardCountChanged: syncSlots()
            Component.onCompleted: syncSlots()
            readonly property int zoneIndex: index
            // Side 先让出位置，额外和主卡组分别延后 26、52 ms，三个区在同一时间线上完成。
            readonly property real progress: {
                if (grid.travel===1) return 1
                const t=Math.min(1,Math.max(0,(grid.travel-(2-index)*0.13)/0.74))
                return t*t*(3-2*t)
            }
            readonly property var startRects: grid.origins[index]
            readonly property bool moving: grid.travel<1 && !!startRects
            // 同一区所有投影卡面等大、同步起落。每帧只算一次缩放和角标淡入，保留各卡自己的位移。
            readonly property real flightScaleX: moving && startRects.length
                ? 1+(startRects[0].width/grid.tileWidth-1)*(1-progress) : 1
            readonly property real flightScaleY: moving && startRects.length
                ? 1+(startRects[0].height/grid.tileHeight-1)*(1-progress) : 1
            readonly property real markerOpacity: Math.max(0,(progress-0.72)/0.28)
            readonly property point landing: moving && progress>0 ? cards.contentItem.mapToItem(grid.dragLayer,0,0) : Qt.point(0,0)
            readonly property color accent: [Theme.own, Theme.gold, Theme.link][index]
            width: grid.width
            height: index === 0 ? grid.height - 2 * (grid.shortSection + grid.zoneGap) : grid.shortSection
            y: index === 0 ? 0 : grid.height - height - (2 - index) * (height + grid.zoneGap)
            color: drop.containsDrag ? Theme.chatOwn : grid.opening ? "#26061325" : "transparent"
            radius: 3
            border.color: drop.containsDrag ? accent : "transparent"

            Loader {
                anchors.fill: parent
                sourceComponent: grid.opening ? practiceBand : editorBand
            }
            Component {
                id: editorBand
                DeckZoneBand {
                    countName: (grid.readOnly ? "rankZoneCount" : "exchangeCount-") + section.index
                    zone: section.modelData
                    zoneIndex: section.index
                    zoneColor: section.accent
                    railWidth: grid.rail
                    railEnd: cards.x
                }
            }
            Component {
                id: practiceBand
                Item {
                    Rectangle {
                        x: 1; y: 1; height: parent.height - 2; width: grid.rail
                        radius: 2
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Qt.alpha(section.accent, 0.15) }
                            GradientStop { position: 1; color: "transparent" }
                        }
                        Column {
                            anchors.centerIn: parent
                            spacing: 3
                            Label {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: section.modelData.name
                                color: section.accent; font.pixelSize: 13; font.bold: true
                            }
                            Label {
                                anchors.horizontalCenter: parent.horizontalCenter
                                objectName: "exchangeCount-" + section.index
                                text: section.modelData.cards.length
                                color: Theme.text; font.pixelSize: 20; font.bold: true
                            }
                        }
                    }
                }
            }
            Flickable {
                id: cards
                objectName: grid.opening ? ["practiceOpeningMainGrid","practiceOpeningExtraGrid","practiceOpeningSideGrid"][section.index] : (grid.readOnly ? "rankZone-" : "editorZone-") + section.index
                readonly property int rows: section.index === 0 ? grid.mainRows : grid.otherRows
                readonly property int columns: Math.max(grid.spanCount, Math.ceil(section.modelData.cards.length / rows))
                readonly property real step: Geometry.deckStep(width, grid.tileWidth, columns)
                readonly property int cellHeight: grid.tileHeight + grid.rowGap
                width: grid.tileWidth * grid.spanCount + grid.gap * (grid.spanCount - 1)
                height: cellHeight * rows - grid.rowGap
                x: Math.round((parent.width + grid.rail - width) / 2)
                y: grid.heading + Math.max(0, Math.floor((parent.height - grid.heading - grid.bottomInset - height) / 2))
                // 自定义起手的主卡始终排在四行内，选中框可伸入四周留白。
                clip: !grid.opening || section.index !== 0
                contentWidth: width
                contentHeight: Math.max(0, Math.ceil(tiles.count / columns) * cellHeight - grid.rowGap)
                boundsBehavior: Flickable.StopAtBounds
                onVisibleChanged: if (!visible && grid.retainSlots) { cancelFlick(); contentY = 0 }
                ScrollBar.vertical: ScrollBar {}
                Repeater {
                    id: tiles
                    model: slots
                    delegate: Item {
                        id: deckCard
                        objectName: (grid.opening ? "openingTile-" : grid.readOnly ? "rankTile-" : "editorCard-") + section.index + "-" + index
                        readonly property var modelData: section.modelData?.cards[index] ?? ({empty:true,code:0,limit:3})
                        required property int index
                        x: Math.round((index % cards.columns) * cards.step)
                        y: Math.floor(index / cards.columns) * cards.cellHeight
                        readonly property bool covered: cards.step < width && (index + 1) % cards.columns !== 0 && index + 1 < section.cardCount
                        z: covered && mouse.containsMouse && !mouse.drag.active ? section.cardCount : index
                        width: grid.tileWidth
                        height: grid.tileHeight
                        // 卡位和鼠标命中不动。只移动被越过的卡面，跨行时从行端短距离淡入。
                        property real giveWay: {
                            const from = section.draggedIndex
                            if (from < 0) return 0
                            if (from < index && index < drop.insertion) return -1
                            if (drop.insertion <= index && index < from) return 1
                            return 0
                        }
                        Behavior on giveWay {
                            enabled: !drop.committing
                            NumberAnimation { duration: 118; easing.type: Easing.OutCubic }
                        }
                        readonly property int rowNumber: Math.floor(index / cards.columns)
                        readonly property bool wrap: (giveWay < 0 && index % cards.columns === 0)
                            || (giveWay > 0 && (index + 1) % cards.columns === 0)
                        readonly property bool crossed: wrap && Math.abs(giveWay) > 0.5
                        readonly property real gap: section.removedIndex < 0 || index < section.removedIndex
                            ? 0 : 1 - section.refill
                        readonly property bool newRow: gap > 0 && rowNumber !== Math.floor((index + 1) / section.previousLayout.columns)
                        readonly property real offset: gap > 0
                            ? gap * (newRow ? 25 : Math.round(((index + 1) % section.previousLayout.columns) * section.previousLayout.step) - x)
                            : !wrap ? giveWay * cards.step : !crossed ? giveWay * 50
                            : Math.sign(giveWay) * ((Math.abs(giveWay) - 1) * 50 - (cards.columns - 1) * cards.step)
                        readonly property real lift: {
                            if (grid.rowEntry === 1) return 0
                            const line = rowNumber + (section.index === 0 ? 0 : grid.mainRows + section.index - 1)
                            return Math.max(0, 1 - Math.max(0, grid.rowEntry - line * 0.058) / 0.69) ** 3
                        }
                        Item {
                            id: proxy
                            visible: (!grid.opening || grid.opening.movingId !== deckCard.modelData.practiceId)
                                && !(flight.active && flight.targetTile === deckCard)
                            opacity: (1 - deckCard.lift) * (deckCard.newRow ? 1 - deckCard.gap : deckCard.wrap ? Math.abs(1 - 2 * Math.abs(deckCard.giveWay)) : 1)
                            // 暂借拖动层越过分区裁剪，落位后仍是同一张卡。拖动自身的 x/y 保持独立。
                            readonly property var startRect: section.moving ? section.startRects[deckCard.index] : null
                            parent: startRect ? grid.dragLayer : deckCard
                            width: grid.tileWidth
                            height: grid.tileHeight
                            z: startRect ? 100*section.index+deckCard.index : 1000
                            // 固定卡面布局，动画只更新变换，避免每帧重排缩略图和边框。
                            transform: [Scale {
                                xScale: section.flightScaleX
                                yScale: section.flightScaleY
                            }, Translate {
                                x: proxy.startRect ? proxy.startRect.x*(1-section.progress)+(section.landing.x+deckCard.x)*section.progress : deckCard.offset
                                y: proxy.startRect ? proxy.startRect.y*(1-section.progress)+(section.landing.y+deckCard.y)*section.progress : deckCard.crossed ? Math.sign(deckCard.giveWay) * cards.cellHeight : 12 * deckCard.lift
                            }]
                            property int fromZone: section.zoneIndex
                            property int fromIndex: deckCard.index
                            property int code: deckCard.modelData.code
                            Drag.active: mouse.drag.active; Drag.source: proxy; Drag.keys: ["deckCard"]
                            Drag.onActiveChanged: if(Drag.active)client.playUiSound("cardpick")
                            Drag.hotSpot.x: mouse.grabX; Drag.hotSpot.y: mouse.grabY
                            states: State { when: mouse.drag.active; ParentChange { target: proxy; parent: grid.dragLayer } }
                            DeckThumbnail {
                                anchors.fill: parent
                                cardData: deckCard.modelData
                                chosen: !!grid.opening && grid.opening.selected.includes(deckCard.modelData.practiceId)
                                opacity: grid.opening && !chosen && grid.opening.selected.length >= grid.opening.maxOpening ? 0.55 : 1
                                edgeColor: mouse.containsMouse ? section.accent : Theme.input
                            }
                            DeckLimitMarker {
                                opacity: section.markerOpacity
                                objectName: (grid.readOnly ? "rankLimit-" : "deckLimit-") + section.index + "-" + deckCard.index
                                x: 1; y: 1
                                limit: grid.opening ? 3 : deckCard.modelData.limit
                            }
                        }
                        MouseArea {
                            id: mouse
                            objectName: grid.opening ? ["practiceOpeningCard-","practiceOpeningExtraCard-","practiceOpeningSideCard-"][section.index] + deckCard.index
                                                     : (grid.readOnly ? "rankCard-" : "editorCardMouse-") + section.index + "-" + deckCard.index
                            // 命中层始终按原来的叠放顺序排列，卡面置顶后仍能顺畅扫到右邻。
                            parent: cards.contentItem
                            anchors.fill: deckCard
                            z: section.cardCount + 1 + deckCard.index
                            preventStealing: true
                            hoverEnabled: true
                            cursorShape: grid.readOnly ? Qt.PointingHandCursor : Qt.ArrowCursor
                            acceptedButtons: grid.readOnly ? Qt.LeftButton
                                : Qt.LeftButton | Qt.RightButton | (grid.exchanging ? 0 : Qt.MiddleButton)
                            drag.target: grid.readOnly || (pressedButtons & Qt.MiddleButton) ? null : proxy
                            drag.smoothed: false
                            property real grabX: width/2
                            property real grabY: height/2
                            property int pressedCode: 0
                            onPressed: event => {
                                pressedCode = deckCard.modelData.code
                                grabX = event.x; grabY = event.y
                            }
                            onPositionChanged: event => {
                                if (grid.readOnly && pressed && Math.hypot(event.x - grabX, event.y - grabY) > Qt.styleHints.startDragDistance)
                                    pressedCode = 0
                            }
                            onEntered: if (!grid.readOnly) Window.window.previewOnHover(mouse, () => {
                                // 换备和重置会在悬停计时结束前替换卡片。
                                if (grid && deckCard && deckCard.visible) grid.inspect(deckCard.modelData)
                            })
                            onReleased: { if (drag.active) proxy.Drag.drop(); proxy.x = 0; proxy.y = 0 }
                            onClicked: event => {
                                if (pressedCode === deckCard.modelData.code)
                                    grid.clickCard(section.index, deckCard.index, deckCard.modelData, event)
                            }
                        }
                    }
                }
            }
            Label {
                visible: !grid.readOnly && tiles.count === 0
                anchors.centerIn: cards
                text: grid.exchanging ? "可将卡片拖到这里" : "拖入卡片"
                color: Theme.muted
            }
            DropArea {
                id: drop
                enabled: !grid.readOnly
                objectName: grid.readOnly ? "" : "editorDrop-"+section.zoneIndex
                anchors.fill: parent
                keys: ["deckCard","searchCard"]
                property int insertion: -1
                property bool committing: false
                function indexAt(x, y) {
                    const point = drop.mapToItem(cards.contentItem, x, y)
                    const row = Math.max(0, Math.floor(point.y/cards.cellHeight))
                    const column = Math.max(0, Math.min(cards.columns-1, Math.floor(point.x/cards.step)))
                    const index = row*cards.columns + column
                    const last = column === cards.columns-1 || index === tiles.count-1
                    const span = last ? grid.tileWidth : Math.min(cards.step, grid.tileWidth)
                    const after = point.x-column*cards.step >= span/2
                    return Math.min(tiles.count, index + (after ? 1 : 0))
                }
                onEntered: event => insertion = indexAt(event.x, event.y)
                onPositionChanged: event => insertion = indexAt(event.x, event.y)
                onExited: insertion = -1
                onDropped: event=>{
                    if(!grid.enabled)return
                    const source=event.source
                    // 延后修改模型，避免在正在处理拖放的委托中销毁它自身。
                    const from=source.fromZone,at=source.fromIndex,code=source.code,to=section.zoneIndex
                    grid.forceActiveFocus()
                    const target = indexAt(event.x, event.y)
                    Qt.callLater(()=>{
                        if (!grid.enabled || !grid.visible) return
                        if (from<0) grid.addCard(code,to)
                        else grid.moveCard(from,at,to,target)
                    })
                    committing = true
                    insertion = -1
                    event.acceptProposedAction()
                    committing = false
                }
            }
            Rectangle {
                objectName: grid.readOnly ? "" : "editorInsert-" + section.zoneIndex
                visible: drop.containsDrag && drop.insertion >= 0 && drop.drag.source?.fromZone >= 0
                readonly property bool atEnd: drop.insertion >= tiles.count && tiles.count > 0
                readonly property int slot: atEnd ? tiles.count-1 : Math.max(0, drop.insertion)
                x: cards.x + (slot % cards.columns)*cards.step + (atEnd ? grid.tileWidth : 0) - width/2
                y: cards.y + Math.floor(slot/cards.columns)*cards.cellHeight - cards.contentY
                width: 3; height: grid.tileHeight; radius: 1.5
                color: section.accent
                z: 2000
            }
        }
    }
}
