import "Theme.js" as Theme
import QtQuick
import QtQuick.Controls
import "CardGeometry.js" as Geometry

Item {
    id: field
    FontLoader { id: numberFont; source: "art/Oxanium.ttf" }
    property var scene: ({})
    property var interaction: null
    property int phase: 0
    property int gameNumber: 1
    property int turn: 0
    property bool live: false
    property bool homeMode: false
    property alias tableSurface: plane
    property var movingInstances: []
    property var fieldHints: []
    property var chainLinks: []
    // 一次发动被无效只影响该环处理期间的原卡，持续无效由场上查询状态决定。
    function isNegated(card) {
        if (!card.code || card.empty || card.known === false || card.faceDown) return false
        return (Number(card.status) & 0x4000001) !== 0
            || (!!card.instance && chainLinks.some(link => link.negated && !link.solved && link.instance === card.instance))
    }
    function hintFor(instance) {
        return fieldHints.find(hint => hint.instance === instance) || null
    }
    property var pileShuffles: []
    property var pileDepartures:[]
    property Item counterLayer:null
    property bool collectingPractice:false
    property var collectionCounts:[]
    function pendingCount(player,location){return pileDepartures.filter(f=>f.sourceLocation.player===player && f.sourceLocation.location===location && !f.departed).length}
    property double hintedZones: 0
    function presentationCenterFor(target) {
        // 场地外层都是普通布局项；逐层读取位置，建立祖先移动的绑定依赖。
        const scale = fitScale
        const origin = Qt.point(width/2, height/2)
        for(let item=field;item;item=item.parent) {origin.x+=item.x;origin.y+=item.y}
        for(let item=target;item;item=item.parent) {origin.x-=item.x;origin.y-=item.y}
        const middleY = projectedHeight*0.5/(1+perspective*0.5)
        return Qt.point(origin.x, origin.y+(middleY-projectedHeight/2)*scale)
    }
    function linkedZone(player,sequence,card) {
        const hover=client.hoveredCard, position=client.hoveredPosition
        if(!hover.code || hover.faceDown || !(Number(hover.type)&0x4000000) || position.location!==4) return 0
        function coordinate(p,s) {return s>=5 ? [p===0 ? 1+2*(s-5) : 1+2*(6-s),2] : [p===0?s:4-s,p===0?3:1]}
        function marker(dx,dy,p) {
            if(p===1){dx=-dx;dy=-dy}
            return ({"-1,1":1,"0,1":2,"1,1":4,"-1,0":8,"1,0":32,"-1,-1":64,"0,-1":128,"1,-1":256})[dx+","+dy] || 0
        }
        const from=coordinate(position.player,position.sequence), to=coordinate(player,sequence)
        const dx=to[0]-from[0],dy=to[1]-from[1]
        if(!(Number(hover.linkMarkers)&marker(dx,dy,position.player))) return 0
        return card && !card.faceDown && (Number(card.type)&0x4000000) && (Number(card.linkMarkers)&marker(-dx,-dy,player)) ? 2 : 1
    }
    function pointFor(location, target) {
        const p = location.player, l = location.location & 0x7f, s = location.sequence
        let x, y
        if(l === 4) {
            x = s >= 5 ? 308 + (p === 0 ? s - 5 : 6 - s) * 256 : 180 + (p === 0 ? s : 4 - s) * 128
            y = s >= 5 ? 296 : p === 0 ? 424 : 168
        } else if(l === 8 && s < 5) { x = 180 + (p === 0 ? s : 4 - s) * 128; y = p === 0 ? 552 : 40 }
        else if(l === 8 && s === 5) { x = p === 0 ? 52 : 820; y = p === 0 ? 424 : 168 }
        else if(l === 1) { x = p === 0 ? 820 : 52; y = p === 0 ? 552 : 40 }
        else if(l === 64) { x = p === 0 ? 52 : 820; y = p === 0 ? 552 : 40 }
        else if(l === 16) { x = p === 0 ? 820 : 52; y = p === 0 ? 424 : 168 }
        else if(l === 32) { x = p === 0 ? 820 : 52; y = 296 }
        else return null
        const isPile = [1,16,32,64].indexOf(l) >= 0
        const key = (p === 0 ? "own" : "opponent") + ({1:"Deck",16:"Grave",32:"Banished",64:"Extra"})[l]
        const depth = isPile ? Geometry.stackDepth((scene[key] || []).length, 113) : 0
        const lift = Geometry.stackLift(depth, x + 64, y + 64, tiltDegrees, cameraDistance)
        const h = (isPile ? 113 : 116) * lift.scale, w = h * (isPile ? Geometry.sleeveAspectRatio() : 177 / 254)
        const overlay = (location.location & 128) !== 0
        const offset = overlay ? 3*((location.sub === undefined ? location.position : location.sub)+1) : 0
        const cx = x + 64 + lift.x-offset, cy = y + 64 + lift.y+offset
        const angle = (p === 1 ? 180 : 0) - (l===32 || !overlay && l === 4 && (location.position & 12) ? 90 : 0)
        const flat = Geometry.rectangle(cx-w/2,cy-h/2,w,h,angle)
        return Geometry.pose(flat.corners.map(point => plane.mapToItem(target,point.x,point.y)),angle)
    }
    function phaseLabel(value) { return ({1:"DP",2:"SP",4:"M1",8:"BP",16:"BP",32:"BP",64:"BP",128:"BP",256:"M2",512:"EP"})[value] || "" }
    signal cardActivated(int instance, var anchor)
    function placeIndex(p, l, s) { return interaction ? interaction.placeOption(p, l, s) : -1 }
    property real tiltDegrees: 20
    readonly property real tiltSine: Math.cos(tiltDegrees * Math.PI / 180)
    // 原版相机到场心距离 sqrt(8²+7.8²)，场深 8；按当前场深 720 换算。
    // 固定相机距离，让远近透视随倾角变化；整体缩放仍由 Main 独立控制。
    readonly property real cameraDistance: 90 * Math.sqrt(8*8 + 7.8*7.8)
    readonly property real depthRatio: 360 * Math.sin(tiltDegrees * Math.PI / 180) / cameraDistance
    readonly property real perspective: 2 * depthRatio / (1 - depthRatio)
    readonly property real projectedHeight: 720 * tiltSine / (1 + depthRatio)
    readonly property real fitScale: Math.min(width / 1000, height / projectedHeight)
    function depthScale(y) { return 1 / (1 + perspective * (1 - y / 720)) }
    // 列表卡面保持正向，宽度采用对应场上卡堆中心处的投影比例。
    function zoneCardHeight(player, location) {
        const centerY = location === 16 ? (player === 0 ? 488 : 232) : 360
        return 113 * depthScale(centerY) * fitScale
    }

    Item {
        width: 1000 * field.fitScale
        height: field.projectedHeight * field.fitScale
        anchors.centerIn: parent
        Item {
            width: 1000; height: field.projectedHeight
            scale: field.fitScale
            transformOrigin: Item.TopLeft
            Item {
                id: plane
                objectName: "duelPlane"
                width: 1000; height: 720
                transform: Matrix4x4 {
                    matrix: Qt.matrix4x4(1, -500 * field.perspective / 720, 0, 500 * field.perspective,
                                         0, field.projectedHeight / 720, 0, 0,
                                         0, 0, 1, 0,
                                         0, -field.perspective / 720, 0, 1 + field.perspective)
                }
                Rectangle {
                    x: 7; y: 10; width: 986; height: 700
                    radius: 10; color: Theme.field; border.color: Theme.fieldBorder; border.width: 2
                }
                Item {
                    id: fieldArtwork
                    x: 7;y: 10;width: 986;height: 700;clip: true
                    visible: client.assets.drawFieldSpell !== false
                    readonly property var own: (field.scene.ownSpecialSpells || [])[0] || ({})
                    readonly property var opponent: (field.scene.opponentSpecialSpells || [])[0] || ({})
                    readonly property string ownImage: !own.faceDown && own.code ? client.fieldTexture(own.code) : ""
                    readonly property string opponentImage: !opponent.faceDown && opponent.code ? client.fieldTexture(opponent.code) : ""
                    readonly property bool split: ownImage.length>0 && opponentImage.length>0 && ownImage!==opponentImage
                    Image {width: parent.width;height: parent.split?parent.height/2:parent.height;source: parent.split?parent.opponentImage:(parent.ownImage || parent.opponentImage);fillMode: Image.Stretch;opacity: 0.65}
                    Image {visible: parent.split;y: parent.height/2;width: parent.width;height: parent.height/2;source: parent.ownImage;fillMode: Image.Stretch;opacity: 0.65}
                }
                FieldGrid { anchors.fill: parent; cellOpacity: fieldArtwork.visible && (fieldArtwork.ownImage.length>0 || fieldArtwork.opponentImage.length>0) ? 0.32 : 1 }
                Repeater {
                    model: [
                        {key: "opponentSpells", y: 40, opponent: true, location: 8},
                        {key: "opponentMonsters", y: 168, opponent: true, location: 4},
                        {key: "extraMonsters", y: 296, extra: true, location: 4},
                        {key: "ownMonsters", y: 424, location: 4},
                        {key: "ownSpells", y: 552, location: 8}
                    ]
                    delegate: Item {
                        id: zoneRow
                        required property var modelData
                        readonly property var cards: field.scene[modelData.key] || []
                        y: modelData.y
                        width: plane.width; height: 128
                        Repeater {
                            // 录像每步都生成新快照。按卡位数量复用控件，数值刷新无需重新加载卡图。
                            model: zoneRow.cards.length
                            delegate: Rectangle {
                                required property int index
                                readonly property var modelData: zoneRow.cards[index] || {empty:true}
                                readonly property int placePlayer: zoneRow.modelData.extra
                                    ? (field.placeIndex(0, 4, index + 5) >= 0 ? 0 : field.placeIndex(1,4,6-index)>=0 ? 1 : modelData.relativePlayer || 0) : (zoneRow.modelData.opponent ? 1 : 0)
                                readonly property int placeSequence: zoneRow.modelData.extra ? (placePlayer === 0 ? index + 5 : 6 - index) : index
                                readonly property int pick: field.placeIndex(placePlayer, zoneRow.modelData.location, placeSequence)
                                readonly property bool picked: !!field.interaction && field.interaction.placeChosen(placePlayer, zoneRow.modelData.location, placeSequence)
                                readonly property int linked: zoneRow.modelData.location===4 ? field.linkedZone(placePlayer,placeSequence,modelData) : 0
                                readonly property bool hinted: (field.hintedZones & ((1 << (placePlayer*16+(zoneRow.modelData.location===8?8:0)+placeSequence))
                                    | (zoneRow.modelData.extra ? (1 << ((1-placePlayer)*16+11-placeSequence)) : 0)))!==0
                                objectName: "fieldSlot-" + (zoneRow.modelData.extra ? "extra-" + index : placePlayer + "-" + zoneRow.modelData.location + "-" + index)
                                x: 180 + (zoneRow.modelData.extra ? index * 2 + 1 : zoneRow.modelData.opponent ? 4 - index : index) * 128
                                width: 128; height: 128
                                color: picked ? "#9663bca9" : linked===2 ? "#665ce5a6" : linked===1 ? "#665aaaf4" : pick >= 0 ? "#305cbaa4" : "transparent"
                                border.color: Theme.available
                                border.width: picked ? 2.5 : 0
                                antialiasing: true
                                SelectionOutline {
                                    anchors.fill: parent; visible: !parent.picked && (parent.hinted || parent.pick>=0)
                                    accent: parent.pick>=0 ? Theme.available : "#5faaff"; lineWidth: 2.5
                                }
                                HoverHandler { id: cellHover }
                                Rectangle {
                                    anchors.fill: parent; color: "#7397b2"; visible: cellHover.hovered; opacity: 0.1
                                    SequentialAnimation on opacity {
                                        running: cellHover.hovered; loops: Animation.Infinite
                                        NumberAnimation {to: 0.35;duration: 450}
                                        NumberAnimation {to: 0.06;duration: 450}
                                    }
                                }
                                Item {
                                    objectName: "disabledZone-" + parent.placePlayer + "-" + zoneRow.modelData.location + "-" + parent.placeSequence
                                    anchors.fill: parent; visible: modelData.zoneDisabled === true
                                    Rectangle {anchors.centerIn: parent; width: parent.width*1.2; height: 3; rotation: 45; color: "#9ba8b2"}
                                    Rectangle {anchors.centerIn: parent; width: parent.width*1.2; height: 3; rotation: -45; color: "#9ba8b2"}
                                }
                                Repeater {
                                    id: materialStack
                                    property bool opponent: zoneRow.modelData.opponent === true || (zoneRow.modelData.extra === true && modelData.relativePlayer === 1)
                                    model: modelData.overlayCards || []
                                    delegate: CardTile {
                                        required property var modelData
                                        required property int index
                                        height: 116;width: height*177/254
                                        x: (128-width)/2-(index+1)*3;y: (128-height)/2+(index+1)*3
                                        rotation: materialStack.opponent?180:0;compact: true
                                        cardData: Object.assign({},client.cardInfo(modelData.code),modelData)
                                        fieldHint: field.hintFor(modelData.instance)
                                        visible: field.movingInstances.indexOf(modelData.instance)<0
                                        onClicked: field.cardActivated(modelData.instance,this)
                                    }
                                }
                                CardTile {
                                    id: fieldCard
                                    anchors.centerIn: parent
                                    height: 116; width: height * 177 / 254
                                    visible: !cardData.empty && field.movingInstances.indexOf(cardData.instance) < 0
                                    cardData: modelData
                                    fieldHint: field.hintFor(cardData.instance)
                                    muted: field.isNegated(cardData)
                                    rotation: ((zoneRow.modelData.opponent || (zoneRow.modelData.extra && modelData.relativePlayer === 1)) ? 180 : 0)
                                        - (zoneRow.modelData.location === 4 && modelData.defensePosition ? 90 : 0)
                                    compact: true
                                    chosen: !!field.interaction && field.interaction.chosen(modelData.instance)
                                    selectable: !!field.interaction && field.interaction.selectable(modelData.instance)
                                    activatable: !!field.interaction && (field.interaction.activatable(modelData.instance)
                                        || zoneRow.modelData.location===8 && field.interaction.pendulumActivatable(modelData,index))
                                    onClicked: field.cardActivated(modelData.instance, this)
                                }
                                Loader {
                                    objectName: "attackAvailable-" + (modelData.instance || 0)
                                    anchors.fill: fieldCard
                                    rotation: fieldCard.rotation
                                    active: fieldCard.visible && !!field.interaction && field.interaction.attackable(modelData.instance)
                                    sourceComponent: AttackGlow {}
                                }
                                MouseArea {
                                    anchors.fill: parent; z: 3
                                    enabled: parent.pick >= 0
                                    onClicked: field.interaction.activatePlace(parent.placePlayer, zoneRow.modelData.location, parent.placeSequence)
                                }
                                CardStatus {
                                    visible: field.movingInstances.indexOf(modelData.instance) < 0
                                    anchors.fill: parent; cardData: modelData; monsterZone: zoneRow.modelData.location === 4
                                    opponent: zoneRow.modelData.opponent === true || (zoneRow.modelData.extra === true && modelData.relativePlayer === 1)
                                    pendulumSide: index === 0 ? 0 : index === 4 ? 1 : -1
                                }
                            }
                        }
                    }
                }
                Label {
                    objectName: "currentPhaseIndicator"
                    visible: field.live && text.length > 0
                    x: 180 + (128 - width) / 2; y: 296 + (128 - height) / 2
                    width: 100; height: 68; topPadding: 24
                    text: field.phaseLabel(field.phase); font.pixelSize: 22
                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    color: Theme.number; font.family: numberFont.name
                    background: Rectangle { color: Theme.badge; border.color: Theme.badgeBorder; radius: 5 }
                    Accessible.name: "第 "+field.gameNumber+" 局，第 "+field.turn+" 回合，当前阶段 " + text
                    Text {
                        objectName: "currentGameTurn"
                        anchors.top: parent.top; anchors.topMargin: 8; anchors.horizontalCenter: parent.horizontalCenter
                        text: "G"+field.gameNumber+" · T"+field.turn
                        font.pixelSize: 14; font.family: numberFont.name; color: Theme.muted
                    }
                }
                Repeater {
                    model: field.interaction ? field.interaction.phaseOptions : []
                    delegate: UiButton {
                        required property var modelData
                        objectName: "phaseAction-" + modelData.index
                        // EP 始终占右格，BP/M2 占中格；可选项数量和顺序不改变按钮位置。
                        x: (modelData.phase === 512 ? 692 : 436) + (128 - width) / 2
                        y: 296 + (128 - height) / 2; width: 100; height: 43
                        text: field.phaseLabel(modelData.phase); font.pixelSize: 22; font.family: numberFont.name
                        ToolTip.visible: hovered; ToolTip.text: modelData.label
                        onClicked: field.interaction.send(modelData.index, field.interaction.request.serial)
                    }
                }
                Repeater {
                    model: [
                        {x: 52, y: 40, player: 1, location: 1, key: "opponentDeck"},
                        {x: 820, y: 40, player: 1, location: 64, key: "opponentExtra"},
                        {x: 52, y: 552, player: 0, location: 64, key: "ownExtra"},
                        {x: 820, y: 552, player: 0, location: 1, key: "ownDeck"},
                        {x: 52, y: 168, player: 1, location: 16, key: "opponentGrave"},
                        {x: 52, y: 296, player: 1, location: 32, key: "opponentBanished"},
                        {x: 820, y: 296, player: 0, location: 32, key: "ownBanished"},
                        {x: 820, y: 424, player: 0, location: 16, key: "ownGrave"}
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        // 区域实体固定，场面快照只更新内容，不重新创建边缘画布与顶牌。
                        readonly property var cards:field.scene[modelData.key] || []
                        readonly property int pending:field.pendingCount(modelData.player,modelData.location)
                        readonly property var collection:field.collectionCounts.find(c=>c.player===modelData.player && c.location===modelData.location)
                        readonly property int displayedCount:collection?collection.count:cards.length+pending
                        readonly property real shuffleOffset:{
                            const motion=field.pileShuffles.find(s=>s.player===modelData.player && s.location===modelData.location)
                            return motion?motion.offset:0
                        }
                        transform:Translate {x:shuffleOffset}
                        x: modelData.x; y: modelData.y
                        width: 128; height: 128
                        objectName: "pile-" + modelData.player + "-" + modelData.location
                        visible: !(field.collectingPractice && modelData.player===1) && (!field.homeMode || modelData.player===0 || (modelData.location!==1 && modelData.location!==64))
                        // 飞入的卡尚未落到牌堆上，露出下面原有的顶牌，而不是隐藏整个牌面。
                        readonly property var restingCards: cards.filter(c => field.movingInstances.indexOf(c.instance)<0)
                        readonly property var topCard: restingCards.length ? restingCards[restingCards.length - 1] : pending || collection && displayedCount>0?({kind:"hidden",faceDown:true,empty:false}):({empty: true})
                        readonly property bool actionable: !!field.interaction && field.interaction.zoneSelectable(modelData.player, modelData.location)
                        readonly property bool browsable: !!field.interaction && modelData.key === "ownExtra"
                            && cards.length > 0 && !field.collectingPractice
                        color: "transparent"; border.color: Theme.own; border.width: actionable ? 2.5 : 0
                        antialiasing: true
                        HoverHandler {id: pileHover}
                        Rectangle {
                            anchors.fill: parent;color: "#7397b2";visible: pileHover.hovered;opacity: 0.1
                            SequentialAnimation on opacity {
                                running: pileHover.hovered;loops: Animation.Infinite
                                NumberAnimation {to: 0.35;duration: 450}
                                NumberAnimation {to: 0.06;duration: 450}
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            enabled: parent.actionable || parent.browsable
                            cursorShape: Qt.PointingHandCursor
                            onClicked: field.interaction.activateZone(modelData.player, modelData.location)
                        }
                        CardPile {
                            id: zonePile
                            objectName: "cardPile-" + modelData.player + "-" + modelData.location
                            anchors.centerIn: parent
                            anchors.alignWhenCentered: false
                            height: 113; width: height * Geometry.sleeveAspectRatio()
                            tiltDegrees: field.tiltDegrees; cameraDistance: field.cameraDistance
                            viewScale: field.fitScale
                            horizontal: modelData.location===32
                            fieldCenterX: modelData.x + 64; fieldCenterY: modelData.y + 64
                            count:parent.collection?parent.displayedCount:parent.restingCards.length+parent.pending
                            topCard: parent.topCard; back: (modelData.location===1 || modelData.location===64) && topCard.faceDown !== false; opponent: modelData.player === 1
                            // 牌堆只沿顶牌画框，具体对象仍在侧栏原位标出。
                            targetHint: field.fieldHints.find(h=>h.motion==="target" && h.sourceLocation.player===modelData.player
                                && h.sourceLocation.location===modelData.location) || null
                            moving: field.movingInstances.indexOf(topCard.instance) >= 0
                            activatable: !!field.interaction && field.interaction.zoneActivatable(modelData.player, modelData.location)
                            onActivated: (instance, anchor) => {
                                if(parent.actionable || parent.browsable) field.interaction.activateZone(modelData.player,modelData.location)
                                else if(instance) field.cardActivated(instance,anchor)
                            }
                        }
                        MetricBadge {
                            id:pileCounter
                            objectName: "pileCountBadge-" + modelData.player + "-" + modelData.location
                            readonly property int total: parent.displayedCount
                            readonly property int faceUp: parent.cards.filter(c => c.faceDown === false).length
                            visible: total > 0 && (!field.collectingPractice || modelData.player===0 && [1,64].indexOf(modelData.location)>=0)
                            readonly property bool floating:!!field.counterLayer
                            opacity:floating?0:1
                            animateChanges:true
                            // 数量贴在顶牌中心，随实体厚度抬升；不跟随对手牌面倒转。
                            x: zonePile.x + zonePile.width / 2 + zonePile.topLift.x - width / 2
                            y: zonePile.y + zonePile.height / 2 + zonePile.topLift.y - height / 2
                            textObjectName: "pileCount-" + modelData.player + "-" + modelData.location
                            text: String(total) + (modelData.location === 64 ? " (" + faceUp + ")" : "")
                            ink: Theme.gold; textSize: 22
                        }
                        MetricBadge {
                            // 数量属于界面层，始终位于飞行卡上方，不随顶牌被盖住。
                            objectName:"pileFloatingCount-"+modelData.player+"-"+modelData.location
                            parent:field.counterLayer || pileCounter.parent
                            z:20;visible:pileCounter.visible && pileCounter.floating
                            text:pileCounter.text;ink:Theme.gold;textSize:22;animateChanges:true
                            width:pileCounter.width;height:pileCounter.height
                            transform:Matrix4x4 {matrix:{
                                const update=[field.width,field.height,field.tiltDegrees,field.fitScale,pileCounter.x,pileCounter.y,pileCounter.width,pileCounter.height,pileCounter.parent.shuffleOffset]
                                const w=pileCounter.width,h=pileCounter.height
                                return Geometry.matrix([[0,0],[w,0],[w,h],[0,h]].map(p=>pileCounter.mapToItem(field.counterLayer || pileCounter.parent,p[0],p[1])),w,h)
                            }}
                        }
                    }
                }
                Repeater {
                    model: [
                        {x: 52, y: 424, cards: field.scene.ownSpecialSpells || [], opponent: false},
                        {x: 820, y: 168, cards: field.scene.opponentSpecialSpells || [], opponent: true}
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        x: modelData.x; y: modelData.y; width: 128; height: 128
                        readonly property int player: modelData.opponent ? 1 : 0
                        readonly property int pick: field.placeIndex(player, 8, 5)
                        readonly property bool picked: !!field.interaction && field.interaction.placeChosen(player, 8, 5)
                        readonly property var slotCard: modelData.cards.length ? modelData.cards[0] : ({empty: true})
                        objectName: "fieldSlot-" + player + "-8-5"
                        color: picked ? "#9663bca9" : pick >= 0 ? "#505cbaa4" : "transparent"; border.color: Theme.available
                        border.width: picked ? 2.5 : 0; antialiasing: true
                        SelectionOutline {
                            anchors.fill: parent; visible: !parent.picked && (parent.pick>=0 || (field.hintedZones & (1 << (parent.player*16+13)))!==0)
                            accent: parent.pick>=0 ? Theme.available : "#5faaff"; lineWidth: 2.5
                        }
                        Text {anchors.centerIn: parent;visible: parent.slotCard.zoneDisabled===true;text: "╳";color: "#9ba8b2";font.pixelSize: 100}
                        CardTile {
                            anchors.centerIn: parent; height: 116; width: height * 177 / 254
                            cardData: parent.slotCard
                            muted: field.isNegated(cardData)
                            fieldHint: field.hintFor(cardData.instance)
                            visible: !cardData.empty && field.movingInstances.indexOf(cardData.instance) < 0; compact: true
                            rotation: modelData.opponent ? 180 : 0
                            chosen: !!field.interaction && field.interaction.chosen(cardData.instance)
                            selectable: !!field.interaction && field.interaction.selectable(cardData.instance)
                            activatable: !!field.interaction && field.interaction.activatable(cardData.instance)
                            onClicked: field.cardActivated(cardData.instance, this)
                        }
                        MouseArea { anchors.fill: parent; z: 3; enabled: parent.pick >= 0; onClicked: field.interaction.activatePlace(parent.player, 8, 5) }
                    }
                }
            }
        }
    }
}
