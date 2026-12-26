import QtQuick
import QtQuick.Controls
import "Theme.js" as Theme
import "CardGeometry.js" as Geometry

Item {
    id: grid
    required property var editor
    required property Item dragLayer
    property var opening: null
    property var origins: []
    property real travel: 1
    signal inspect(var card)

    readonly property bool exchanging: !!opening || editor.siding
    property bool retainSlots: false
    property int warmSlots: 0
    readonly property bool hasSlots: retainSlots || visible || warmSlots > 0
    readonly property var sections: !hasSlots ? [] : opening ? opening.sections : editor.sections
    readonly property int gap: height >= 760 ? 5 : 4
    readonly property int inset: exchanging ? 7 : 10
    readonly property int rail: exchanging ? (width < 620 ? 72 : 88) : 0
    readonly property int heading: exchanging ? 6 : height >= 700 ? 36 : 32
    readonly property int bottomInset: 6
    readonly property int zoneGap: 6
    // 预留主卡四排、额外与副卡各一排。增减卡片只调整横向步长，换备时各区不会跳动。
    readonly property int available: height - 3 * (heading + bottomInset) - 2 * zoneGap
    readonly property int maximumCard: Math.floor(Math.floor((available - 3 * gap) / 6) * 177 / 254)
    // 仅普通组卡用此值决定宽度。换备的数量栏反过来依赖宽度，退出换备时不能参与计算。
    readonly property int maximumSpan: 2 * inset + maximumCard * 10 + 9 * gap
    readonly property int tileWidth: Math.max(10, Math.min(maximumCard, Math.floor((width - rail - 2 * inset - 9 * gap) / 10)))
    readonly property int tileHeight: Math.round(tileWidth * 254 / 177)
    readonly property int rowGap: Math.max(gap, Math.min(9, Math.floor((available - 6 * tileHeight) / 3)))
    readonly property int spare: Math.max(0, available - 6 * tileHeight - 3 * rowGap)
    readonly property int shortSection: heading + tileHeight + bottomInset + Math.floor(spare / 4)

    function cardAt(zone, index) { return groups.itemAt(zone)?.tiles.itemAt(index) }

    // 点击和拖放共用落牌反馈。拖放被接收时，牌组还没校验目标区域和容量。
    function addCard(code, zone) {
        if (editor.add(code, zone)) client.playUiSound("carddrop")
    }
    function moveCard(from, index, to, before = -1) {
        if (!(opening || editor).move(from, index, to, before)) return false
        client.playUiSound("carddrop")
        return true
    }
    // 移除卡片时末位控件可能被销毁，在网格上下文里播放音效。
    function clickCard(zone, index, card, event) {
        inspect(card)
        forceActiveFocus()
        const right = event.button === Qt.RightButton
        if (event.button === Qt.MiddleButton) {
            if (editor.duplicateCard(zone, index)) client.playUiSound("cardpick")
        } else if ((exchanging && right) || (!right && (event.modifiers & Qt.ShiftModifier))) {
            const target = zone === 2 ? (Theme.extraDeckType(card) ? 1 : 0) : 2
            moveCard(zone, index, target)
        } else if (opening) {
            opening.toggle(zone, index)
        } else if (right && editor.remove(zone, index)) {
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
            color: drop.containsDrag ? Theme.chatOwn : "#26061325"
            radius: 3
            border.color: drop.containsDrag ? accent : "transparent"

            Rectangle {
                visible: grid.exchanging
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
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 3
                        Label {
                            objectName: "exchangeCount-" + section.index
                            text: section.modelData.cards.length
                            color: section.modelData.targetCount !== undefined && section.modelData.targetCount !== section.modelData.cards.length
                                   ? Theme.error : Theme.text
                            font.pixelSize: 20; font.bold: true
                        }
                        Label {
                            visible: section.modelData.targetCount !== undefined
                            anchors.verticalCenter: parent.verticalCenter
                            text: "/ " + (section.modelData.targetCount ?? "")
                            color: Theme.muted; font.pixelSize: 13
                        }
                    }
                }
            }

            Row {
                visible: !grid.exchanging
                x: grid.inset + 2
                height: grid.heading - 6
                spacing: 9
                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 3; height: 14; radius: 1; color: section.accent }
                Label { anchors.verticalCenter: parent.verticalCenter; text: section.modelData.name; color: Theme.text; font.pixelSize: 14; font.bold: true }
                Label { anchors.verticalCenter: parent.verticalCenter; text: section.modelData.cards.length; color: section.accent; font.pixelSize: 16; font.bold: true }
            }
            Row {
                visible: !grid.exchanging && section.index === 0
                anchors.right: parent.right
                anchors.rightMargin: grid.inset + 2
                height: grid.heading - 6
                spacing: 16
                Repeater {
                    model: ["怪兽", "魔法", "陷阱"]
                    delegate: Label {
                        required property int index
                        required property string modelData
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData + "  " + section.modelData.cards.filter(c => c.type & (1 << index)).length
                        color: ["#e1bd92", Theme.own, "#e5aeca"][index]
                        font.pixelSize: 12
                    }
                }
            }
            Flickable {
                id: cards
                objectName: grid.opening ? ["practiceOpeningMainGrid","practiceOpeningExtraGrid","practiceOpeningSideGrid"][section.index] : "editorZone-" + section.index
                readonly property int columns: Geometry.deckColumns(section.modelData.cards.length, section.index === 0, grid.exchanging)
                readonly property real step: Geometry.deckStep(width, grid.tileWidth, columns)
                readonly property int cellHeight: grid.tileHeight + grid.rowGap
                width: grid.tileWidth * 10 + grid.gap * 9
                height: cellHeight * (section.index === 0 ? 4 : 1) - grid.rowGap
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
                        objectName: (grid.opening ? "openingTile-" : "editorCard-") + section.index + "-" + index
                        readonly property var modelData: section.modelData?.cards[index] ?? ({empty:true,code:0,limit:3})
                        required property int index
                        x: Math.round((index % cards.columns) * cards.step)
                        y: Math.floor(index / cards.columns) * cards.cellHeight
                        readonly property bool covered: cards.step < width && (index + 1) % cards.columns !== 0 && index + 1 < section.cardCount
                        z: covered && mouse.containsMouse && !mouse.drag.active ? section.cardCount : index
                        width: grid.tileWidth
                        height: grid.tileHeight
                        Item {
                            id: proxy
                            visible: !grid.opening || grid.opening.movingId !== deckCard.modelData.practiceId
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
                                x: proxy.startRect ? proxy.startRect.x*(1-section.progress)+(section.landing.x+deckCard.x)*section.progress : 0
                                y: proxy.startRect ? proxy.startRect.y*(1-section.progress)+(section.landing.y+deckCard.y)*section.progress : 0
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
                                objectName: "deckLimit-" + section.index + "-" + deckCard.index
                                x: 1; y: 1
                                limit: grid.opening ? 3 : deckCard.modelData.limit
                            }
                        }
                        MouseArea {
                            id: mouse
                            objectName: grid.opening ? ["practiceOpeningCard-","practiceOpeningExtraCard-","practiceOpeningSideCard-"][section.index] + deckCard.index
                                                     : "editorCardMouse-" + section.index + "-" + deckCard.index
                            // 命中层始终按原来的叠放顺序排列，卡面置顶后仍能顺畅扫到右邻。
                            parent: cards.contentItem
                            anchors.fill: deckCard
                            z: section.cardCount + 1 + deckCard.index
                            preventStealing: true
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton | (grid.exchanging ? 0 : Qt.MiddleButton)
                            drag.target: (pressedButtons & Qt.MiddleButton) ? null : proxy
                            drag.smoothed: false
                            property real grabX: width/2
                            property real grabY: height/2
                            property int pressedCode: 0
                            onPressed: event => {
                                pressedCode = deckCard.modelData.code
                                grabX = event.x; grabY = event.y
                            }
                            onEntered: Window.window.previewOnHover(mouse, () => {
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
                visible: tiles.count === 0
                anchors.centerIn: cards
                text: grid.exchanging ? "可将卡片拖到这里" : "拖入卡片"
                color: Theme.muted
            }
            DropArea {
                id: drop; objectName: "editorDrop-"+section.zoneIndex; anchors.fill: parent; keys: ["deckCard","searchCard"]
                property int insertion: -1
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
                    event.acceptProposedAction()
                    insertion = -1
                }
            }
            Rectangle {
                objectName: "editorInsert-" + section.zoneIndex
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

    ToolButton {
        id: helpButton
        objectName: "deckShortcutButton"
        x: 102
        y: (grid.heading - 6 - height) / 2
        width: 30; height: Math.min(30, grid.heading - 6)
        visible: !grid.exchanging
        onVisibleChanged: if (!visible) shortcuts.close()
        Accessible.name: "组卡快捷键"
        ToolTip.visible: hovered && !shortcuts.visible
        ToolTip.text: "组卡快捷键"
        background: Rectangle {
            anchors.centerIn: parent
            width: 21; height: 21; radius: 2
            color: helpButton.hovered || shortcuts.visible ? Theme.buttonHover : Theme.button
            border.color: helpButton.hovered || helpButton.visualFocus || shortcuts.visible ? Theme.own : Theme.border
        }
        contentItem: Text {
            text: "?"
            font.pixelSize: 15; font.bold: true
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            color: Theme.own
        }
        onClicked: shortcuts.open()
    }
    Popup {
        id: shortcuts
        closePolicy: parent?.Window.window?.popupPolicy ?? (Popup.CloseOnEscape | Popup.CloseOnPressOutside)
        objectName: "deckShortcutPopup"
        x: helpButton.x
        y: grid.heading
        width: 390
        padding: 16
        focus: true
        modal: true
        dim: false
        background: AstralGlass { floating: true; tintOpacity: 0.90 }
        component Hint: Row {
            id: hint
            required property string keyText
            required property string action
            spacing: 14
            Rectangle {
                width: 104; height: 26; radius: 6
                color: Theme.button
                border.color: Theme.borderSoft
                Text { anchors.centerIn: parent; text: hint.keyText; color: Theme.own; font.pixelSize: 13; font.bold: true }
            }
            Text { anchors.verticalCenter: parent.verticalCenter; text: hint.action; color: Theme.text; font.pixelSize: 14 }
        }
        contentItem: Column {
            spacing: 8
            Item {
                width: parent.width; height: 26
                Label { anchors.verticalCenter: parent.verticalCenter; text: "组卡快捷键"; color: Theme.text; font.pixelSize: 17; font.bold: true }
                IconAction {
                    objectName: "closeDeckShortcuts"
                    anchors.right: parent.right
                    width: 26; height: 26; iconSize: 16
                    text: "关闭快捷键说明"; symbol: "close"
                    onClicked: shortcuts.close()
                }
            }
            Label { text: "卡组内"; color: Theme.gold; font.pixelSize: 13; font.bold: true }
            Hint { keyText: "中键"; action: "在原卡旁复制一张（最多三张）" }
            Hint { keyText: "右键"; action: "移除一张" }
            Hint { keyText: "Shift + 左键"; action: "主卡组或额外卡组 ↔ 副卡组" }
            Hint { keyText: "拖动"; action: "调整顺序或移动到目标区域" }
            Hint { keyText: "Ctrl + Z"; action: "撤销上一步" }
            Rectangle { width: parent.width; height: 1; color: Theme.borderSoft }
            Label { text: "检索结果"; color: Theme.gold; font.pixelSize: 13; font.bold: true }
            Hint { keyText: "左键"; action: "加入主卡组或额外卡组" }
            Hint { keyText: "右键"; action: "加入副卡组" }
            Hint { keyText: "拖动"; action: "加入目标区域" }
        }
    }
}
