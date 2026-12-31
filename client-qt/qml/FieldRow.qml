import QtQuick
import "Theme.js" as Theme
import "CardGeometry.js" as Geometry

Item {
    id: row
    property var cards: []
    property var selectedInstances: []
    property bool selectionActive: false
    property real maximumCardHeight: Infinity
    property bool opponentHand: false
    property real leftInset: 0
    property real rightInset: 0
    property var interaction: null
    property var movingInstances: []
    property var targetHints: []
    property var handCues: []
    property var activation:null
    readonly property var responseLink: interaction?.request?.responseLink
    // 多张手牌通过重叠排列容纳，不再因张数增加而缩小卡面。
    function heightFor(count) { return Math.min(maximumCardHeight,height,width*254/177) }
    function stepFor(count) {
        const w=heightFor(count)*177/254
        return count>1 ? Math.min(w+Geometry.handGap,Math.max(0,(width-leftInset-rightInset-w)/(count-1))) : 0
    }
    function firstX(count) { return Math.max(leftInset,(width+leftInset-rightInset-heightFor(count)*177/254-Math.max(0,count-1)*stepFor(count))/2) }
    function pointFor(sequence,target,count) {
        count = count || cards.length || 1
        const h=heightFor(count), w=h*177/254
        const step=stepFor(count), x=firstX(count)+Math.min(sequence,count-1)*step, y=(height-h)/2
        const pose=Geometry.rectangle(x,y,w,h,0)
        return Geometry.pose(pose.corners.map(p => row.mapToItem(target,p.x,p.y)),pose.rotation)
    }
    function markerCenter(sequence, target) {
        const tile=handTiles.itemAt(sequence)
        if (!tile) return pointFor(sequence,target).center
        const face=tile.waveSurface
        return mapToItem(target,face.x+face.width/2,face.y+face.height*(1-face.scale/2))
    }
    // 只认此次发动明确公开的实例。洗手后的同名记忆不能用来定位。
    function activationPoint(instance,layer,announcedCode) {
        if(!visible || !instance || movingInstances.includes(instance))return null
        const index=cards.findIndex(c=>c.instance===instance)
        if(index<0 || cards[index].inferred)return null
        if(opponentHand && !cards[index].publicHand && (!announcedCode || cards[index].code!==announcedCode))return null
        const tile=handTiles.itemAt(index)
        if(!tile || tile.cardData.instance!==instance || !tile.opacity)return null
        return tile.mapToItem(layer,tile.width/2,tile.height)
    }
    // 按实体实例增删和换位。只改攻击力等数据时不重建整排，也不按卡号合并同名卡。
    ListModel { id: handSlots }
    property var records: ({})
    function syncHand() {
        const next = {}, ids = []
        for (let i=0; i<cards.length; ++i) {
            const key = cards[i].instance || -1-i
            next[key] = cards[i]
            ids.push(key)
        }
        for (let i=handSlots.count-1; i>=0; --i)
            if (!next[handSlots.get(i).keyId]) handSlots.remove(i)
        records = next
        for (let i=0; i<ids.length; ++i) {
            let j=i
            while (j<handSlots.count && handSlots.get(j).keyId!==ids[i]) ++j
            if (j===handSlots.count) handSlots.insert(i,{keyId:ids[i]})
            else if (j!==i) handSlots.move(j,i,1)
        }
    }
    onCardsChanged: syncHand()
    Component.onCompleted: syncHand()
    signal cardActivated(int instance,var anchor)
    implicitHeight: 100
    Item {
        id: handLayer
        anchors.fill: parent
        Repeater {
            id:handTiles
            model: handSlots
            delegate: CardTile {
                id: handCard
                readonly property real hoverDistance: row.opponentHand ? 7 : Math.round(height * 0.16)
                function menuPoint(target) { return row.mapToItem(target, x+width/2, y-hoverDistance) }
                required property int keyId
                readonly property var modelData: row.records[keyId] || ({empty:true})
                required property int index
                height: row.heightFor(row.cards.length); width: height*177/254
                x: row.firstX(row.cards.length)+index*row.stepFor(row.cards.length)
                y: (row.height-height)/2
                rotation: 0
                readonly property var reveal:row.handCues.find(c=>c.instance===modelData.instance)
                readonly property bool shown: !!row.responseLink?.shownInstance && !modelData.inferred
                    && row.responseLink.player===(row.opponentHand ? 1 : 0)
                    && row.responseLink.shownInstance===modelData.instance && row.responseLink.shownCode===modelData.code
                readonly property bool announcing:!!row.activation && !modelData.inferred
                    && row.activation.card.instance===modelData.instance && row.activation.card.code===modelData.code
                readonly property real lift:announcing ? row.activation.entrance*(1-row.activation.departure) : 0
                readonly property real gleam:reveal ? Math.sin(Math.PI*reveal.progress) : 0
                transformOrigin:Item.Bottom
                // 从下沿抬牌，让星光出发时仍与实体卡边相接。
                scale:1+0.065*gleam+0.09*lift
                Rectangle {
                    anchors.fill:parent;anchors.margins:-2;radius:5
                    color:"transparent";border.color:"#ffe2a0";border.width:2
                    opacity:handCard.shown ? 1 : handCard.gleam
                }
                knownBackAmount: !shown && Theme.showsKnownBack(cardData, row.opponentHand, (client.session.replayMode || client.session.practiceMode)) ? 1-lift : 0
                backIndex: Theme.backIndex(row.opponentHand ? 1 : 0, 2, cardData)
                compact: true; cardData: modelData
                targetHint: row.targetHints.find(hint=>hint.instance===modelData.instance) || null
                opacity: row.movingInstances.indexOf(modelData.instance)>=0 ? 0 : 1
                chosen: row.selectedInstances.indexOf(modelData.instance)>=0 || (!!row.interaction && row.interaction.chosen(modelData.instance))
                selectable: row.selectionActive || (!!row.interaction && row.interaction.selectable(modelData.instance))
                activatable: !!row.interaction && row.interaction.activatable(modelData.instance)
                // 环号跟随卡面移动。指针从卡面转到本卡环号时仍保持抬起、白边和置顶。
                markerHovered: !!modelData.instance
                    && row.interaction?.chainMarkers?.hoveredBadge?.link.traceInstance===modelData.instance
                transform: Translate {
                    id: hoverLift
                    y: handCard.detailHovered ? -handCard.hoverDistance : 0
                    Behavior on y { NumberAnimation { duration: 80; easing.type: Easing.OutQuad } }
                }
                // 连同原位下沿一起响应，鼠标从底边移入时不会反复抬起、落下。
                containmentMask: QtObject {
                    function contains(point: point): bool {
                        return point.x >= 0 && point.x < handCard.width
                            && point.y >= 0 && point.y < handCard.height - hoverLift.y
                    }
                }
                // 波纹独立置顶，始终跟随卡面抬起，点击仍由原来的卡片接收。
                waveSurface: handWave
                Item {
                    id: handWave
                    parent: handLayer
                    enabled: false; z: row.cards.length + 2
                    x: handCard.x; y: handCard.y + hoverLift.y
                    width: handCard.width; height: handCard.height
                    transformOrigin: Item.Bottom
                    scale: handCard.scale; opacity: handCard.opacity
                }
                z: detailHovered ? row.cards.length+1 : shown || announcing || showingTarget || gleam>0 || (effectActive && (!row.opponentHand || modelData.publicHand)) ? row.cards.length : index
                onClicked: row.cardActivated(modelData.instance,this)
            }
        }
    }
}
