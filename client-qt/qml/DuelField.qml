import "Theme.js" as Theme
import QtQuick
import QtQuick.Controls
import "AttackEffects.js" as AttackEffects
import "CardGeometry.js" as Geometry

Item {
    id: field
    property var scene: ({})
    // 快照更换时只更新有变化的区域，避免重算其余卡位和整叠牌的显示。
    component SceneZone: QtObject {
        required property var incoming
        property var cards: []
        onIncomingChanged: {
            if (!client.sameCardRow(cards,incoming)) cards=incoming
        }
    }
    property var interaction: null
    // 使用实际透视后的牌区命中范围，浏览时允许直接切换牌堆，但不能触发牌上的操作。
    function browseTarget(item, x, y) {
        for (let i = 0; i < pileZones.count; ++i) {
            const slot = pileZones.itemAt(i)
            if (slot?.visible && slot.browsable && slot.contains(slot.mapFromItem(item, x, y)))
                return slot.modelData
        }
        return null
    }
    property int phase: 0
    readonly property alias countdown: countdown
    property int turnPlayer: 0
    property bool phaseCovered: false
    signal phasePointed()
    // 跨请求保留，第一次单击立即提交，仅拦住紧跟着落在同一格的第二击。
    property double battleClickTime: 0
    property int gameNumber: 1
    property int turn: 0
    property bool live: false
    property bool homeMode: false
    property real homePileOpacity: 1
    property bool peekPileCounts: false
    property real peekOpacity: peekPileCounts ? 1 : 0
    Behavior on peekOpacity { NumberAnimation { duration: 80; easing.type: Easing.OutQuad } }
    readonly property real countOpacity: Window.window?.appearance?.showPileCounts === false ? peekOpacity : 1
    property bool spreadHeld: false
    readonly property bool showPiles: spreadHeld && !homeMode && !collectingPractice
    property real spreadProgress: 0
    // 收放都从当前位置立即出发，短按按剩余距离缩短用时。
    onShowPilesChanged: {
        spreadMotion.stop()
        spreadMotion.to = showPiles ? 1 : 0
        spreadMotion.duration = Math.round(140 * Math.abs(spreadMotion.to-spreadProgress))
        spreadMotion.start()
    }
    NumberAnimation {
        id: spreadMotion
        objectName: "spreadMotion"
        target: field; property: "spreadProgress"
        easing.type: Easing.OutQuad
    }
    property real entryProgress: 1
    property real duelCardOpacity: 1
    // 格子填色保持底板不透明度的 2/3。反解 (1-a)(1-2a/3)，让滑条直接表示两层叠加后的透出比例。
    property real fieldTransparency: homeMode ? 0 : Theme.defaultFieldTransparency
    readonly property real matOpacity: (5 - Math.sqrt(1 + 24 * fieldTransparency / 100)) / 4
    property alias tableSurface: plane
    property var movingInstances: []
    readonly property var movingIds: new Set(movingInstances)
    property var revealedDeck: []
    property var fieldHints: []
    property var attackMotion:null
    property var activationCues:[]
    property var chainLinks: []
    property var markedLinks: []
    // 一次发动被无效只影响该环处理期间的原卡，持续无效由场上查询状态决定。
    function isNegated(card) {
        if (!card.code || card.empty || card.known === false || card.faceDown) return false
        return (Number(card.status) & 0x4000001) !== 0
            || (!!card.instance && chainLinks.some(link => link.negated && !link.solved && link.instance === card.instance))
    }
    // 按环号重放各次提牌，只移到发动当时的堆顶，后来入墓的卡留在上面。
    function graveDisplay(cards,player) {
        if (!chainLinks.length || cards.length<2) return cards
        const order=cards.slice()
        for (const link of chainLinks) {
            if (link.player!==player || link.location!==16 || !link.traceInstance
                || link.leftGrave || link.solved || link.negated) continue
            const index=order.findIndex(c=>c.instance===link.traceInstance)
            const top=link.graveTop ?? order.length-1
            if (index>=0 && index<top) order.splice(top,0,order.splice(index,1)[0])
        }
        return order
    }
    function hintFor(instance) {
        return fieldHints.find(hint => hint.instance === instance) || null
    }
    property var pileShuffles: []
    property var pileMoves:[]
    property real playbackRate: 1
    property Item counterLayer:null
    property Item strikeLayer:null
    property bool collectingPractice:false
    property var collectionCounts:[]
    readonly property bool collecting: collectionCounts.length>0
    property double hintedZones: 0
    property int impermanenceColumns: 0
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
    // 直接映射到实体卡片，沿用场地透视、守备旋转和当前缩放。空格不遮挡响应按钮。
    property Item hoveredCenterCard:null
    function overCenterMonster(item,point) {
        for(let i=0;i<zoneRows.count;++i) {
            const row=zoneRows.itemAt(i)
            if(!row || row.modelData.location!==4)continue
            const extra=row.modelData.extra
            for(let j=extra ? 0 : 2;j<(extra ? 2 : 3);++j) {
                const card=row.cells.itemAt(j)?.tile
                if(card?.visible && card.contains(card.mapFromItem(item,point)))return true
            }
        }
        return false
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
        const count = location.count ?? (scene[key] || []).length
        const depth = isPile ? Geometry.stackDepth(count, 113) : 0
        const lift = Geometry.stackLift(depth, x + 64, y + 64, tiltDegrees, cameraDistance)
        const h = (isPile ? 113 : 116) * lift.scale, w = h * (isPile ? Geometry.sleeveAspectRatio() : 177 / 254)
        const overlay = (location.location & 128) !== 0
        const offset = overlay ? 3*((location.sub === undefined ? location.position : location.sub)+1) : 0
        const cx = x + 64 + lift.x-offset, cy = y + 64 + lift.y+offset
        const angle = (p === 1 ? 180 : 0) - (l===32 || !overlay && l === 4 && (location.position & 12) ? 90 : 0)
        function project(rotation, centerX=cx, centerY=cy, width=w, height=h) {
            const flat = Geometry.rectangle(centerX-width/2,centerY-height/2,width,height,rotation)
            return Geometry.pose(flat.corners.map(point => plane.mapToItem(target,point.x,point.y)),rotation)
        }
        function cameraAt(centerX,centerY,height) {
            const tilt = tiltDegrees*Math.PI/180, scale = 254/height
            return {x:(500-centerX)*scale,y:(360+cameraDistance*Math.sin(tilt)-centerY)*scale,
                    z:cameraDistance*Math.cos(tilt)*scale}
        }
        let result = project(angle)
        // 动画层与桌面卡共用四角。移出的牌按移动前的数量和序号定位。
        if (spreadProgress>0 && !overlay && (l===16 || l===32 || (l===64 && p===1))) {
            for (let i=0;i<pileZones.count;++i) {
                const zone=pileZones.itemAt(i)
                if(!zone || !zone.matches(location))continue
                const pose=zone.spread.poseFor(location)
                if (pose) {
                    result=Geometry.pose(pose.corners.map(c=>plane.mapToItem(target,c.x,c.y)),pose.rotation)
                    result.spread=true
                }
                break
            }
        }
        if(!isPile && !overlay) {
            // 翻开时在桌面坐标里转向。相机相对卡心的位置换算到 177 × 254 的卡图单位。
            result.table = {project:project, camera:cameraAt(cx,cy,h),
                elevated:(px,py,pz)=>{
                    const a=Geometry.stackLift(pz,px,py,tiltDegrees,cameraDistance)
                    return plane.mapToItem(target,px+a.x,py+a.y)
                }}
        }
        if(!overlay) {
            // 保留桌面上的原始位置和堆高，避免在已经投影的坐标上二次抬升。
            const baseWidth=w/lift.scale, baseHeight=h/lift.scale
            result.slot={x:x+64,y:y+64,width:baseWidth,height:baseHeight,depth:depth}
            result.placement = function(to, travel, progress, turn, flip) {
                const dx=to.slot.x-(x+64), dy=to.slot.y-(y+64)
                const reach=Math.min(1,Math.hypot(dx,dy)/768)
                const arc=Math.sin(Math.PI*progress)**2
                const bend=(flip?12:4)+24*reach
                const px=x+64+dx*travel, py=y+64+dy*travel+(p===0?-1:1)*bend*arc
                const height=baseHeight+(to.slot.height-baseHeight)*travel
                const width=baseWidth+(to.slot.width-baseWidth)*travel
                const delta=((to.rotation-angle+540)%360)-180
                const pose=project(angle+delta*travel,px,py,width,height)
                pose.camera=cameraAt(px,py,height)
                // 厚卡组需要更高的抬手幅度，避免翻到侧面时下边缘划过堆顶。
                const liftHeight=(flip?62:20)+26*reach+Math.max(0,Math.max(depth,to.slot.depth)-40)*0.6
                // 相邻格转向时牌角会更早伸到堆顶上方，短距离也要先跨过两端的高差。
                const peak=Math.max(liftHeight,2*Math.abs(depth-to.slot.depth)*(1-reach))
                const centerZ=depth*(1-travel)+to.slot.depth*travel+peak*arc
                pose.clearance=Math.max(0,centerZ*254/height-177/2*Math.sin(Math.PI*turn))
                return pose
            }
        }
        return result
    }
    function phaseLabel(value) { return ({1:"DP",2:"SP",4:"M1",8:"BP",16:"BP",32:"BP",64:"BP",128:"BP",256:"M2",512:"EP"})[value] || "" }
    signal cardActivated(int instance, var anchor)
    component FieldCard: CardTile {
        id: sourceCard
        property int pressedSerial: -1
        onPressed: pressedSerial=field.interaction?.request.serial ?? -1
        onClicked: if(pressedSerial===(field.interaction?.request.serial ?? -1))
            field.cardActivated(cardData.instance,sourceCard)
    }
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
    // 抵消场心左右两格的透视斜切，保留牌桌的定位和缩放。
    function upright(offset,centerY) {
        const shear = -offset * perspective * depthScale(360) / 720
        return Qt.matrix4x4(1,shear,0,-shear*centerY, 0,1,0,0, 0,0,1,0, 0,0,0,1)
    }
    // 列表卡面保持正向，宽度采用对应场上卡堆中心处的投影比例。
    function zoneCardHeight(player, location) {
        const centerY = location === 16 ? (player === 0 ? 488 : 232) : 360
        return 113 * depthScale(centerY) * fitScale
    }

    // 与牌桌共用透视矩阵。冲刺卡临时离开牌桌层，跨过双方手牌，回位时仍是同一张卡。
    component TableOverlay: Item {
        required property Item host
        property alias surface: projected
        parent: host || field
        visible: !!host
        x: fittedField.x; y: fittedField.y
        transformOrigin: Item.TopLeft
        scale: field.fitScale
        Item {
            id: projected
            transform: Matrix4x4 {matrix: tableProjection.matrix}
        }
    }
    TableOverlay { id: counterPlane; host: field.counterLayer }
    TableOverlay { id: strikePlane; host: field.strikeLayer; z: 1; enabled: false; objectName: "strikePlane" }
    Item {
        id: fittedField
        width: 1000 * field.fitScale
        height: field.projectedHeight * field.fitScale
        // 与 presentationCenterFor 共用精确中心，避免居中锚点取整后放大偏差。
        x: (parent.width - width) / 2
        y: (parent.height - height) / 2
        Item {
            width: 1000; height: field.projectedHeight
            scale: field.fitScale
            transformOrigin: Item.TopLeft
            Item {
                id: plane
                objectName: "duelPlane"
                width: 1000; height: 720
                transform: Matrix4x4 {
                    id: tableProjection
                    matrix: Qt.matrix4x4(1, -500 * field.perspective / 720, 0, 500 * field.perspective,
                                         0, field.projectedHeight / 720, 0, 0,
                                         0, 0, 1, 0,
                                         0, -field.perspective / 720, 0, 1 + field.perspective)
                }
                MatBinding {
                    objectName: "duelMatBinding"
                    // 窄屏只收窄包边，不动场地和卡位。牌桌到中栏裁切边各留 6。
                    trim: field.fitScale > 0 ? Math.max(0, Math.ceil(511 - (field.width / 2 + 4) / field.fitScale)) : 0
                    visible: !field.homeMode
                }
                Rectangle {
                    x: 7; y: 10; width: 986; height: 700
                    objectName: "fieldBase"
                    radius: 18; color: Qt.alpha(Theme.field, field.matOpacity)
                    border.color: Theme.fieldBorder; border.width: 2
                }
                FieldCountdown {
                    id: countdown
                    x: 7; y: 10; width: 986; height: 700
                    opacity: field.duelCardOpacity
                }
                FieldGrid {
                    anchors.fill: parent
                    cornerOpacity: field.homeMode ? 0.22 : 1
                    extraMonsters: field.scene.extraMonsters || []
                    cellOpacity: field.matOpacity * 2 / 3 * (countdown.active ? 0.32 : 1)
                }
                // 与格线共用透视，置于所有卡片、操作提示和点击区域下方。
                Repeater {
                    model: 5
                    delegate: Loader {
                        required property int index
                        x: 180 + 128 * index; y: 40
                        width: 128; height: 640
                        enabled: false
                        active: !field.homeMode && !field.collecting && !field.collectingPractice
                            && Window.window?.appearance?.showImpermanenceColumns !== false
                            && (field.impermanenceColumns & (1 << index)) !== 0
                        opacity: field.duelCardOpacity
                        sourceComponent: ImpermanenceColumn {
                            columnIndex: parent.index
                            objectName: "impermanenceColumn-" + columnIndex
                            phaseTextVisible: columnIndex === 0 ? phaseIndicator.visible
                                : field.interaction?.phaseOptions?.some(option => (option.phase === 512 ? 4 : 2) === columnIndex) ?? false
                            playbackRate: field.playbackRate
                        }
                    }
                }
                Repeater {
                    id:zoneRows
                    model: [
                        {key: "opponentSpells", y: 40, opponent: true, location: 8},
                        {key: "opponentMonsters", y: 168, opponent: true, location: 4},
                        {key: "extraMonsters", y: 296, extra: true, location: 4},
                        {key: "ownMonsters", y: 424, location: 4},
                        {key: "ownSpells", y: 552, location: 8}
                    ]
                    delegate: Item {
                        id: zoneRow
                        opacity: field.duelCardOpacity
                        property alias cells:zoneCells
                        required property var modelData
                        SceneZone { id: rowZone; incoming: field.scene[zoneRow.modelData.key] || [] }
                        readonly property alias cards: rowZone.cards
                        y: modelData.y
                        width: plane.width; height: 128
                        Repeater {
                            id:zoneCells
                            // 录像每步都生成新快照。按卡位数量复用控件，数值刷新无需重新加载卡图。
                            model: zoneRow.cards.length
                            delegate: Rectangle {
                                id: slotCell
                                property alias tile:fieldCard
                                required property int index
                                readonly property var modelData: zoneRow.cards[index] || {empty:true}
                                readonly property int placePlayer: zoneRow.modelData.extra
                                    ? (field.placeIndex(0, 4, index + 5) >= 0 ? 0 : field.placeIndex(1,4,6-index)>=0 ? 1 : modelData.relativePlayer || 0) : (zoneRow.modelData.opponent ? 1 : 0)
                                readonly property int placeSequence: zoneRow.modelData.extra ? (placePlayer === 0 ? index + 5 : 6 - index) : index
                                readonly property int pick: field.placeIndex(placePlayer, zoneRow.modelData.location, placeSequence)
                                readonly property bool picked: !!field.interaction && field.interaction.placeChosen(placePlayer, zoneRow.modelData.location, placeSequence)
                                readonly property bool placing: {
                                    if(!field.interaction?.positionRequest || !field.interaction.lastZone || zoneRow.modelData.location!==4)return false
                                    const zone=field.interaction.lastZone
                                    return zoneRow.modelData.extra ? zone.sequence===(zone.player ? 6-index : index+5)
                                        : zone.player===placePlayer && zone.sequence===placeSequence
                                }
                                readonly property int linked: zoneRow.modelData.location===4 ? field.linkedZone(placePlayer,placeSequence,modelData) : 0
                                readonly property bool hinted: (field.hintedZones & ((1 << (placePlayer*16+(zoneRow.modelData.location===8?8:0)+placeSequence))
                                    | (zoneRow.modelData.extra ? (1 << ((1-placePlayer)*16+11-placeSequence)) : 0)))!==0
                                objectName: "fieldSlot-" + (zoneRow.modelData.extra ? "extra-" + index : placePlayer + "-" + zoneRow.modelData.location + "-" + index)
                                x: 180 + (zoneRow.modelData.extra ? index * 2 + 1 : zoneRow.modelData.opponent ? 4 - index : index) * 128
                                width: 128; height: 128
                                color: picked ? "#9663bca9" : linked===2 ? "#665ce5a6" : linked===1 ? "#665aaaf4" : pick >= 0 ? "#305cbaa4" : "transparent"
                                border.color: Theme.available
                                border.width: picked || placing ? 2.5 : 0
                                antialiasing: true
                                // 预览只占已选空格，和正式落牌共用透视与朝向，不参与场上交互。
                                Loader {
                                    id: placement
                                    anchors.centerIn: parent
                                    enabled: false
                                    readonly property var choice: parent.placing && parent.modelData.empty
                                        ? field.interaction.positionPreview : null
                                    active: !!choice
                                    sourceComponent: CardTile {
                                        objectName: "positionPreview"
                                        height: 116; width: height * 177 / 254
                                        compact: true
                                        opacity: 0.72
                                        cardData: placement.choice?.previewCard || ({})
                                        rotation: (field.interaction.lastZone?.player ? 180 : 0)
                                            - (placement.choice?.defense ? 90 : 0)
                                    }
                                }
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
                                        backIndex: Theme.backIndex(materialStack.opponent ? 1 : 0, 128, cardData)
                                        cardData: Object.assign({},client.cardInfo(modelData.code),modelData)
                                        fieldHint: field.hintFor(modelData.instance)
                                        visible: field.movingInstances.indexOf(modelData.instance)<0
                                        onClicked: field.cardActivated(modelData.instance,this)
                                    }
                                }
                                Item {
                                    readonly property bool floating: fieldCard.charging && !!field.strikeLayer
                                        && (fieldCard.strike.lean>0.03 || fieldCard.strike.drive>0.01)
                                    parent: floating ? strikePlane.surface : slotCell
                                    x: floating ? slotCell.x : 0
                                    y: floating ? zoneRow.y : 0
                                    width: slotCell.width; height: slotCell.height
                                    // 左上漫射光下，离桌时阴影拉开，撞击和落桌时收紧。
                                    Repeater {
                                        model: fieldCard.charging ? 3 : 0
                                        delegate: Rectangle {
                                            required property int index
                                            readonly property real lift: fieldCard.strike?.lean || 0
                                            anchors.centerIn: parent
                                            anchors.horizontalCenterOffset: fieldCard.advanceX+2+lift*5
                                            anchors.verticalCenterOffset: fieldCard.advance+3+lift*9
                                            width: fieldCard.width+index*(2+lift*3)
                                            height: fieldCard.height+index*(2+lift*3)
                                            scale: fieldCard.scale
                                            rotation: fieldCard.rotation
                                            color: "#020712"; radius: 3+index*2
                                            opacity: (0.30-index*0.09)*(1-0.42*lift)
                                        }
                                    }
                                    Canvas {
                                        readonly property var strike: fieldCard.strike
                                        readonly property real progress: fieldCard.charging ? (strike?.flow || 0) : 0
                                        readonly property real travel: Math.min(350, (strike?.distance || 0)+60)
                                        anchors.centerIn: parent
                                        anchors.horizontalCenterOffset: fieldCard.advanceX-(width*.5-122)*Math.cos(strike?.heading || 0)
                                        anchors.verticalCenterOffset: fieldCard.advance-(width*.5-122)*Math.sin(strike?.heading || 0)
                                        rotation: (strike?.heading || 0)*180/Math.PI
                                        width: visible ? travel+122 : 0
                                        height: visible ? 174 : 0
                                        visible: progress>.245 && progress<.69
                                        opacity: Math.min(1,(strike?.drive || 0)*3.6)*Math.max(0,1-(progress-.5)/.19)
                                        onProgressChanged: if(visible)requestPaint()
                                        onPaint: {
                                            const c=getContext("2d")
                                            c.reset()
                                            c.translate(width-122,height/2)
                                            if(strike && visible)AttackEffects.wake(c,travel,strike.drive,progress)
                                        }
                                    }

                                    // 残影只在去程出现，接触后迅速收干净。
                                    Repeater {
                                        model: fieldCard.charging ? 2 : 0
                                        delegate: CardTile {
                                            required property int index
                                            objectName: "strikeEcho-"+index
                                            readonly property var strike: fieldCard.strike
                                            readonly property real lag: (2-index)*Math.min(42,(strike?.distance || 0)*0.17)*Math.min(1,(strike?.drive || 0)*3)
                                            anchors.centerIn: parent
                                            width: fieldCard.width; height: fieldCard.height
                                            rotation: fieldCard.rotation; scale: fieldCard.scale
                                            cardData: fieldCard.cardData; compact: true; enabled: false
                                            opacity: strike ? (0.085+index*0.105)*Math.min(1,strike.drive*4)
                                                *Math.max(0,Math.min(1,(0.56-strike.flow)/0.07)) : 0
                                            transform: Translate {
                                                x: fieldCard.advanceX-lag*Math.cos(strike?.heading || 0)
                                                y: fieldCard.advance-lag*Math.sin(strike?.heading || 0)
                                            }
                                        }
                                    }
                                    FieldCard {
                                        id: fieldCard
                                        backIndex: Theme.backIndex(materialStack.opponent ? 1 : 0, zoneRow.modelData.location, cardData)
                                        anchors.centerIn: parent
                                        onHoveredChanged:{
                                            if(!hovered) {
                                                if(field.hoveredCenterCard===fieldCard)field.hoveredCenterCard=null
                                            } else if(zoneRow.modelData.extra || (zoneRow.modelData.location===4 && slotCell.index===2))
                                                field.hoveredCenterCard=fieldCard
                                        }
                                        readonly property var lift:field.activationCues.find(c=>c.instance===cardData.instance)
                                        readonly property var strike:field.attackMotion
                                        readonly property bool attacking:!!strike && !!cardData.instance && strike.attacker===cardData.instance
                                        readonly property bool charging:attacking && strike.collision
                                        readonly property real advance:attacking ? strike.reach*Math.sin(strike.heading) : 0
                                        readonly property real advanceX:attacking ? strike.reach*Math.cos(strike.heading) : 0
                                        readonly property real impact:strike && strike.defender===cardData.instance && strike.impact
                                            ? strike.punch : 0
                                        scale:charging ? 1+0.05*strike.drive+0.115*strike.windup+0.042*Math.sin(Math.PI*strike.drive)
                                            : lift?1+0.045*Math.sin(Math.PI*lift.progress):1
                                        transform:Translate {
                                            x:fieldCard.advanceX+(fieldCard.impact ? fieldCard.impact*Math.cos(fieldCard.strike.heading) : 0)
                                            y:fieldCard.advance+(fieldCard.impact ? fieldCard.impact*Math.sin(fieldCard.strike.heading) : 0)
                                                -(fieldCard.charging ? 0 : 60*(fieldCard.scale-1))
                                        }
                                        height: 116; width: height * 177 / 254
                                        visible: !cardData.empty && field.movingInstances.indexOf(cardData.instance) < 0
                                        cardData: slotCell.modelData
                                        fieldHint: field.hintFor(cardData.instance)
                                        muted: field.isNegated(cardData)
                                        counterHovered: fieldStatus.counterHovered
                                        rotation: ((zoneRow.modelData.opponent || (zoneRow.modelData.extra && slotCell.modelData.relativePlayer === 1)) ? 180 : 0)
                                            - (zoneRow.modelData.location === 4 && slotCell.modelData.defensePosition ? 90 : 0)
                                            + (charging ? strike.bank : attacking ? strike.turn*0.14*Math.sin(Math.PI*strike.flow) : impact*0.18)
                                        compact: true
                                        chosen: !!field.interaction && field.interaction.chosen(slotCell.modelData.instance)
                                        selectable: !!field.interaction && field.interaction.selectable(slotCell.modelData.instance)
                                        activatable: !!field.interaction && (field.interaction.activatable(slotCell.modelData.instance)
                                            || zoneRow.modelData.location===8 && field.interaction.pendulumActivatable(slotCell.modelData,slotCell.index))
                                    }
                                    Loader {
                                        id: attackLight
                                        objectName: "attackAvailable-" + (slotCell.modelData.instance || 0)
                                        anchors.fill: fieldCard
                                        anchors.leftMargin: -4
                                        anchors.rightMargin: -4
                                        rotation: fieldCard.rotation
                                        readonly property bool declaring: fieldCard.attacking && !fieldCard.charging
                                        readonly property bool ready: !field.attackMotion && !!field.interaction
                                            && (!!slotCell.modelData.instance && field.interaction.pendingAttacker===slotCell.modelData.instance
                                                || field.interaction.attackable(slotCell.modelData.instance))
                                        property real idle: ready ? 1 : 0
                                        Behavior on idle { NumberAnimation { duration: 110; easing.type: Easing.InOutSine } }
                                        property bool fromIdle: false
                                        onLoaded: fromIdle=!declaring
                                        active: fieldCard.visible && (ready || declaring || idle>0)
                                        // 本地出手延续已有光丝，对方出手和录像从暗处起光。
                                        opacity: {
                                            if(!declaring)return idle
                                            const t=fieldCard.strike.flow
                                            const fade=Math.min(1,Math.max(0,(t-.34)/.29))
                                            return (fromIdle ? 1 : Math.min(1,t/.24))*(1-fade*fade*(3-2*fade))
                                        }
                                        transform: Translate { x: fieldCard.advanceX; y: fieldCard.advance }
                                        sourceComponent: AttackGlow {
                                            launch: attackLight.declaring ? fieldCard.strike : null
                                        }
                                    }
                                }
                                MouseArea {
                                    anchors.fill: parent; z: 3
                                    enabled: parent.pick >= 0
                                    onClicked: field.interaction.activatePlace(parent.placePlayer, zoneRow.modelData.location, parent.placeSequence)
                                }
                                CardStatus {
                                    id: fieldStatus
                                    onMaterialsRequested: field.interaction?.browseMaterials(cardData.instance,opponent ? 1 : 0)
                                    opacity: fieldCard.charging ? 1-fieldCard.strike.lean : Math.max(0,1-fieldCard.impact/12)
                                    z: 1 // 冲刺卡重新挂回格子后，攻守数值仍在卡面上方。
                                    visible: field.movingInstances.indexOf(modelData.instance) < 0
                                    anchors.fill: parent; cardData: modelData; monsterZone: zoneRow.modelData.location === 4
                                    opponent: zoneRow.modelData.opponent === true || (zoneRow.modelData.extra === true && modelData.relativePlayer === 1)
                                    pendulumSide: index === 0 ? 0 : index === 4 ? 1 : -1
                                }
                            }
                        }
                    }
                }
                Item {
                    id: phaseIndicator
                    objectName: "currentPhaseIndicator"
                    readonly property alias text: phaseName.text
                    readonly property alias truncated: phaseName.truncated
                    readonly property color owner: field.turnPlayer === 1 ? "#ff9fb8" : "#96e7ff"
                    readonly property int step: ["DP","SP","M1","BP","M2","EP"].indexOf(field.phaseLabel(field.phase))
                    visible: field.live && text.length > 0
                    opacity: field.phaseCovered ? 0 : field.entryProgress
                    x: 244-width/2; y: 360-height/2
                    width: 124; height: 80
                    transform: Matrix4x4 { matrix: field.upright(-256,phaseIndicator.height/2) }
                    Accessible.name: "第 "+field.gameNumber+" 局，"+turnLine.text+"，"+(field.turnPlayer === 1 ? "对方" : "我方")+"，"+text
                    Text {
                        id: turnLine
                        objectName: "currentGameTurn"
                        y: 2; width: parent.width; height: 27
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        textFormat: Text.PlainText
                        text: "第 "+field.turn+" 回合"
                        font.pixelSize: 15
                        fontSizeMode: Text.HorizontalFit; minimumPixelSize: 11
                        color: phaseIndicator.owner
                    }
                    Text {
                        id: phaseName
                        y: 32; width: parent.width; height: 34
                        text: field.interaction?.classic ? field.interaction.phaseName : field.phaseLabel(field.phase)
                        font.pixelSize: 21; font.weight: Font.Bold
                        fontSizeMode: Text.HorizontalFit; minimumPixelSize: 15
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        color: phaseIndicator.step === 3 ? "#ffda94" : "#f1f7ff"
                        transform: Matrix4x4 { matrix: Qt.matrix4x4(1,-0.105,0,1.8, 0,1,0,0, 0,0,1,0, 0,0,0,1) }
                    }
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 74; spacing: 3
                        transform: Matrix4x4 { matrix: Qt.matrix4x4(1,-0.466,0,1, 0,1,0,0, 0,0,1,0, 0,0,0,1) }
                        Repeater {
                            model: 6
                            Rectangle {
                                required property int index
                                readonly property bool current: index === phaseIndicator.step
                                width: current ? 23 : 12; height: 3.5
                                color: current ? (phaseIndicator.step === 3 ? "#ffca79" : phaseIndicator.owner)
                                    : index < phaseIndicator.step ? Qt.alpha(phaseIndicator.owner,0.5) : "#52617fa2"
                                Rectangle {
                                    visible: parent.current
                                    anchors.centerIn: parent
                                    width: parent.width+3; height: 10; radius: 4
                                    gradient: Gradient {
                                        GradientStop { position: 0; color: "transparent" }
                                        GradientStop { position: 0.5; color: Qt.alpha(phaseIndicator.step === 3 ? "#ffca79" : phaseIndicator.owner,0.45) }
                                        GradientStop { position: 1; color: "transparent" }
                                    }
                                }
                            }
                        }
                    }
                }
                Repeater {
                    model: field.interaction ? field.interaction.phaseOptions : []
                    delegate: PhaseAction {
                        id: phaseButton
                        required property var modelData
                        objectName: "phaseAction-" + modelData.index
                        phase: modelData.phase
                        text: phase === 8 ? "战斗阶段" : phase === 256 ? "主要阶段 2" : "结束阶段"
                        Accessible.name: modelData.label
                        opacity: field.phaseCovered ? 0 : field.entryProgress
                        x: (phase === 512 ? 756 : 500) - width/2
                        y: 360-height/2
                        transform: Matrix4x4 { matrix: field.upright(phaseButton.phase === 512 ? 256 : 0,phaseButton.height/2) }
                        onPointed: field.phasePointed()
                        onClicked: {
                            // QML Timer 随渲染帧推进，掉帧时不能拖长防双击窗口。
                            const now=Date.now()
                            if (phase === 256 && now>=field.battleClickTime && now-field.battleClickTime<300) return
                            if (phase === 8) field.battleClickTime=now
                            field.interaction.send(modelData.index,field.interaction.request.serial)
                        }
                    }
                }
                Repeater {
                    id: pileZones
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
                        id: pileSlot
                        z: field.spreadProgress > 0 && modelData.location === 1 ? 31 : 0
                        // 区域实体固定，场面快照只更新内容，不重新创建边缘画布与顶牌。
                        SceneZone { id: pileZone; incoming: field.scene[pileSlot.modelData.key] || [] }
                        readonly property alias sourceCards: pileZone.cards
                        readonly property var cards: modelData.location===16
                            ? field.graveDisplay(sourceCards,modelData.player) : sourceCards
                        function matches(zone) {return zone.player===modelData.player && zone.location===modelData.location}
                        readonly property var departures:field.pileMoves.filter(f=>!f.fromReveal && matches(f.sourceLocation))
                        readonly property var arrivals:field.pileMoves.filter(f=>matches(f.destinationLocation))
                        // 一帧出发多张时只跟踪一次批次时间，不对每张的 departed 重算整叠。
                        readonly property var waiting:departures.filter(f=>f.moveClock ? f.moveClock.elapsed<f.delay : !f.departed)
                        readonly property int pending:waiting.length
                        // 场面先更新，计数按实际起落补偿。原地翻看、提示不减张数。
                        readonly property var arrivalIds: new Set(arrivals.map(f=>f.instance))
                        readonly property var countedCards:arrivalIds.size
                            ? cards.filter(c=>!arrivalIds.has(c.instance)) : cards
                        readonly property var collection:field.collectionCounts.find(c=>c.player===modelData.player && c.location===modelData.location)
                        readonly property int displayedCount:collection?collection.count:countedCards.length+pending
                            - (modelData.location===1 && field.revealedDeck.length
                                ? countedCards.filter(c=>field.revealedDeck.includes(c.instance)).length : 0)
                        readonly property var shuffleMotion:field.pileShuffles.find(s=>matches(s))
                        readonly property real shuffleOffset:shuffleMotion?shuffleMotion.offset:0
                        // 连抽从第一张起飞到最后一张离开只淡出一次。练习结束保留收牌计数。
                        readonly property bool hideCount: !field.collecting && (!!shuffleMotion
                            || departures.some(f=>f.leavingPile || (f.departed && pending>0))
                            || arrivals.some(f=>f.approachingPile))
                        transform:Translate {x:shuffleOffset}
                        x: modelData.x; y: modelData.y
                        width: 128; height: 128
                        objectName: "pile-" + modelData.player + "-" + modelData.location
                        opacity: modelData.player === 0 && (modelData.location===1 || modelData.location===64) ? field.homePileOpacity : field.duelCardOpacity
                        visible: !(field.collectingPractice && modelData.player===1) && (!field.homeMode || modelData.player===0 || (modelData.location!==1 && modelData.location!==64))
                        // 飞入的卡尚未落到牌堆上，露出下面原有的顶牌，而不是隐藏整个牌面。
                        readonly property var restingCards: field.movingIds.size
                            ? cards.filter(c => !field.movingIds.has(c.instance)) : cards
                        readonly property var topCard: restingCards.length ? restingCards[restingCards.length - 1] : pending || collection && displayedCount>0?({kind:"hidden",faceDown:true,empty:false}):({empty: true})
                        readonly property bool actionable: !!field.interaction && field.interaction.zoneSelectable(modelData.player, modelData.location)
                        readonly property bool browsable: !!field.interaction && !field.homeMode && !field.collecting
                            && field.interaction.canBrowseZone(modelData.player, modelData.location)
                        readonly property bool spreadable: modelData.location!==1 && modelData.key!=="ownExtra"
                        readonly property var exposed: !spreadable ? [] : modelData.location === 64
                            ? cards.filter(c => c.faceDown === false && c.known && c.code > 0 && !c.viewLocked)
                            : cards
                        readonly property bool spreading: field.spreadProgress > 0 && exposed.length > 0
                        readonly property int covered: cards.length - exposed.length
                        readonly property alias spread: fan
                        PileSpread {
                            id: fan
                            parent: plane
                            z: 30
                            objectName: "spread-" + modelData.player + "-" + modelData.location
                            fieldItem: field
                            player: pileSlot.modelData.player
                            location: pileSlot.modelData.location
                            originX: pileSlot.modelData.x + 64
                            originY: pileSlot.modelData.y + 64
                            cards: pileSlot.exposed
                            covered: pileSlot.covered
                        }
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
                            cut: parent.shuffleMotion?.cut ?? 0
                            cutDirection: (modelData.player===0?1:-1)*(modelData.location===1?-1:1)
                            returning: (parent.shuffleMotion?.progress ?? 0)>0.5
                            objectName: "cardPile-" + modelData.player + "-" + modelData.location
                            location: modelData.location
                            anchors.centerIn: parent
                            anchors.alignWhenCentered: false
                            height: 113; width: height * Geometry.sleeveAspectRatio()
                            tiltDegrees: field.tiltDegrees; cameraDistance: field.cameraDistance
                            viewScale: field.fitScale
                            horizontal: modelData.location===32
                            fieldCenterX: modelData.x + 64; fieldCenterY: modelData.y + 64
                            visible: !pileSlot.spreading || pileSlot.covered > 0
                            count: pileSlot.spreading ? pileSlot.covered : parent.collection?parent.displayedCount:parent.restingCards.length+parent.pending
                            topCard: pileSlot.spreading ? ({kind:"hidden", faceDown:true}) : parent.topCard
                            back: (modelData.location===1 || modelData.location===64) && topCard.faceDown !== false; opponent: modelData.player === 1
                            // 弹出的目标卡自行画框，不能同时标亮另一张堆顶卡。
                            targetHint: targetSlide.visible || pileSlot.spreading ? null : targetSlide.hint
                            topSliding: targetSlide.visible && targetSlide.targetCard?.instance === pileSlot.topCard.instance
                            cardBelow: topSliding ? pileSlot.restingCards[pileSlot.restingCards.length-2] ?? null : null
                            moving: field.movingInstances.indexOf(topCard.instance) >= 0
                            activatable: !!field.interaction && field.interaction.zoneActivatable(modelData.player, modelData.location)
                            onActivated: (instance, anchor) => {
                                if(parent.actionable || parent.browsable) field.interaction.activateZone(modelData.player,modelData.location)
                                else if(instance) field.cardActivated(instance,anchor)
                            }
                        }
                        // 只移动本次被指定的卡片，保持实际牌堆、数量和点击区域不变。
                        CardTile {
                            id: targetSlide
                            objectName: "targetSlide-"+pileSlot.modelData.player+"-"+pileSlot.modelData.location
                            readonly property var hint: field.fieldHints.find(h=>h.motion==="target"
                                && h.sourceLocation.player===pileSlot.modelData.player
                                && h.sourceLocation.location===pileSlot.modelData.location && h.departed) || null
                            readonly property var targetCard: hint ? pileSlot.cards.find(c=>c.instance===hint.instance) : null
                            // 实战单张单独计移出和收回时间，录像仍按原比例随倍速播放。
                            readonly property real travel: {
                                const p=hint?.progress ?? 0
                                const leg=hint?.travel ? hint.travel/hint.duration : 5/12
                                const t=Math.min(1,Math.min(p,1-p)/leg)
                                return t*t*(3-2*t)
                            }
                            z: zonePile.topSliding ? 0 : -1
                            visible: !pileSlot.spreading && !!hint?.departed && !!targetCard
                                && [16,32].includes(pileSlot.modelData.location)
                            enabled: false
                            width: zonePile.width; height: zonePile.height
                            x: zonePile.x+zonePile.topLift.x+(zonePile.opponent ? -1 : 1)*width*0.82*travel
                            y: zonePile.y+zonePile.topLift.y
                            rotation: zonePile.cardRotation; scale: zonePile.topLift.scale
                            compact: true; traceable: false
                            backIndex: zonePile.pileBackIndex
                            cardData: targetCard?.code && !targetCard.viewLocked && !targetCard.faceDown && !targetCard.inferred
                                ? targetCard : ({kind:"hidden",known:false,empty:false})
                            targetHint: hint
                        }
                        MetricBadge {
                            id:pileCounter
                            objectName: "pileCountBadge-" + modelData.player + "-" + modelData.location
                            readonly property int total: parent.displayedCount
                            readonly property int faceUp: modelData.location===64
                                ? parent.countedCards.filter(c=>c.faceDown===false).length
                                  + parent.waiting.filter(f=>f.initialCard.faceDown===false).length : -1
                            visible: field.countOpacity > 0
                                && !pileSlot.spreading && total > 0 && (!field.collecting || !!pileSlot.collection)
                                && !field.markedLinks.some(link => link.traceZone && pileSlot.matches(link.traceZone))
                            readonly property bool floating:!!field.counterLayer
                            property real fade: parent.hideCount ? 0 : 1
                            Behavior on fade {
                                NumberAnimation {
                                    duration: Math.round((pileCounter.parent.hideCount ? 35 : 85)/field.playbackRate)
                                    easing.type: Easing.OutQuad
                                }
                            }
                            opacity: floating ? 0 : fade * field.countOpacity
                            animateChanges:field.collecting
                            x: zonePile.x + zonePile.width / 2 + zonePile.topLift.x - width / 2
                            y: zonePile.y + zonePile.height / 2 + zonePile.topLift.y - height / 2
                            textObjectName: "pileCount-" + modelData.player + "-" + modelData.location
                            text: String(total) + (faceUpCount > 0 ? " (" + faceUpCount + ")" : "")
                            onSleeve: zonePile.stardustBack
                            faceUpCount: faceUp
                            ink: Theme.gold; textSize: 22
                        }
                        MetricBadge {
                            // 数字跟随堆顶投影，遮挡顺序由整个计数层决定。
                            objectName:"pileFloatingCount-"+modelData.player+"-"+modelData.location
                            parent:counterPlane.surface
                            z:20;visible:pileCounter.visible && pileCounter.floating
                            opacity: pileCounter.fade * field.countOpacity
                            onSleeve:pileCounter.onSleeve
                            faceUpCount:pileCounter.faceUpCount
                            text:pileCounter.text;ink:Theme.gold;textSize:22;animateChanges:field.collecting
                            width:pileCounter.width;height:pileCounter.height
                            x:pileCounter.parent.x+pileCounter.parent.shuffleOffset+pileCounter.x
                            y:pileCounter.parent.y+pileCounter.y
                        }
                    }
                }
                Repeater {
                    model: [
                        {x: 52, y: 424, key: "ownSpecialSpells", opponent: false},
                        {x: 820, y: 168, key: "opponentSpecialSpells", opponent: true}
                    ]
                    delegate: Rectangle {
                        id: spellSlot
                        required property var modelData
                        x: modelData.x; y: modelData.y; width: 128; height: 128
                        opacity: field.duelCardOpacity
                        readonly property int player: modelData.opponent ? 1 : 0
                        readonly property int pick: field.placeIndex(player, 8, 5)
                        readonly property bool picked: !!field.interaction && field.interaction.placeChosen(player, 8, 5)
                        SceneZone { id: spellZone; incoming: field.scene[spellSlot.modelData.key] || [] }
                        readonly property var slotCard: spellZone.cards[0] || {empty: true}
                        objectName: "fieldSlot-" + player + "-8-5"
                        color: picked ? "#9663bca9" : pick >= 0 ? "#505cbaa4" : "transparent"; border.color: Theme.available
                        border.width: picked ? 2.5 : 0; antialiasing: true
                        SelectionOutline {
                            anchors.fill: parent; visible: !parent.picked && (parent.pick>=0 || (field.hintedZones & (1 << (parent.player*16+13)))!==0)
                            accent: parent.pick>=0 ? Theme.available : "#5faaff"; lineWidth: 2.5
                        }
                        Text {anchors.centerIn: parent;visible: parent.slotCard.zoneDisabled===true;text: "╳";color: "#9ba8b2";font.pixelSize: 100}
                        FieldCard {
                            anchors.centerIn: parent; height: 116; width: height * 177 / 254
                            cardData: parent.slotCard
                            backIndex: Theme.backIndex(parent.player, 8, cardData)
                            muted: field.isNegated(cardData)
                            counterHovered: spellStatus.counterHovered
                            fieldHint: field.hintFor(cardData.instance)
                            visible: !cardData.empty && field.movingInstances.indexOf(cardData.instance) < 0; compact: true
                            rotation: modelData.opponent ? 180 : 0
                            chosen: !!field.interaction && field.interaction.chosen(cardData.instance)
                            selectable: !!field.interaction && field.interaction.selectable(cardData.instance)
                            activatable: !!field.interaction && field.interaction.activatable(cardData.instance)
                        }
                        CardStatus {
                            id: spellStatus
                            onMaterialsRequested: field.interaction?.browseMaterials(cardData.instance,opponent ? 1 : 0)
                            anchors.fill: parent
                            cardData: parent.slotCard
                            monsterZone: false
                            opponent: modelData.opponent
                            visible: field.movingInstances.indexOf(cardData.instance) < 0
                        }
                        MouseArea { anchors.fill: parent; z: 3; enabled: parent.pick >= 0; onClicked: field.interaction.activatePlace(parent.player, 8, 5) }
                    }
                }
            }
        }
    }
}
