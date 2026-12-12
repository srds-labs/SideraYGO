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
    signal cardActivated(int instance,var anchor)
    implicitHeight: 100
    Item {
        anchors.fill: parent
        Repeater {
            model: row.cards
            delegate: CardTile {
                id: handCard
                function menuPoint(target) { return row.mapToItem(target, handCard.x+handCard.width/2, handCard.y) }
                required property var modelData
                required property int index
                height: row.heightFor(row.cards.length); width: height*177/254
                x: row.firstX(row.cards.length)+index*row.stepFor(row.cards.length)
                y: (row.height-height)/2
                rotation: 0
                knownBackAmount: Theme.showsKnownBack(cardData, row.opponentHand) ? 1 : 0
                compact: true; cardData: modelData
                targetHint: row.targetHints.find(hint=>hint.instance===modelData.instance) || null
                opacity: row.movingInstances.indexOf(modelData.instance)>=0 ? 0 : 1
                chosen: row.selectedInstances.indexOf(modelData.instance)>=0 || (!!row.interaction && row.interaction.chosen(modelData.instance))
                selectable: row.selectionActive || (!!row.interaction && row.interaction.selectable(modelData.instance))
                activatable: !!row.interaction && row.interaction.activatable(modelData.instance)
                transform: Translate { y: handCard.hovered ? -7 : 0; Behavior on y { NumberAnimation { duration: 90 } } }
                z: hovered ? row.cards.length+1 : showingTarget ? row.cards.length : index
                onClicked: row.cardActivated(modelData.instance,this)
            }
        }
    }
}
