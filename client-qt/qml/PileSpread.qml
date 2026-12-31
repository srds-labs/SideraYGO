import QtQuick
import "CardGeometry.js" as Geometry
import "PileLayout.js" as Layout

Item {
    id: spread
    required property var fieldItem
    required property int player
    required property int location
    required property real originX
    required property real originY
    required property var cards
    required property int covered
    readonly property var plan: visible ? Layout.layout(fieldItem,player,location,cards.length,covered,originX,originY) : null
    // 同一批飞牌先预留各自的终点，原有卡片只按实例平移到新位置。
    readonly property var order: cards.map(c=>c.instance)
    property var lastOrder: []
    property var previous: []
    property var departures: []
    property real amount: 1
    NumberAnimation { id: settle; target: spread; property: "amount"; from: 0; to: 1; duration: Math.round(100 / spread.fieldItem.playbackRate); easing.type: Easing.OutQuad }
    onOrderChanged: {
        if (!fieldItem || !order || order.join("/")===lastOrder.join("/"))return
        const open=fieldItem.spreadProgress===1 && lastOrder.length>0
        const before=open ? Layout.layout(fieldItem,player,location,lastOrder.length,covered,originX,originY) : null
        const slots=open ? Layout.frame(before,1,previous,amount) : []
        // 发动卡临时在堆顶，离墓时协议序号仍是原位。保留移出前的展示位置。
        if (location===16 && order.length<lastOrder.length) {
            departures=lastOrder.map((id,i)=>({id,index:i,count:lastOrder.length,pose:slots[i]}))
                .filter(d=>!order.includes(d.id))
        }
        if (open && order.length) {
            previous=order.map(id=>slots[lastOrder.indexOf(id)])
            settle.restart()
        } else previous=[]
        lastOrder=order
    }
    readonly property var poses: visible && plan ? Layout.frame(plan,fieldItem.spreadProgress,
        fieldItem.spreadProgress===1 ? previous : null,amount) : []
    function poseFor(spot) {
        const card=spot.spreadCard
        const index=card?.instance ? cards.findIndex(c=>c.instance===card.instance) : -1
        if(index>=0)return poses[index]
        const left=departures.find(d=>d.id===card?.instance)
        if (left) {
            if (left.pose && fieldItem.spreadProgress===1) return left.pose
            const old=Layout.layout(fieldItem,player,location,left.count,covered,originX,originY)
            return Layout.frame(old,fieldItem.spreadProgress)[left.index]
        }
        if(location===64 && (card?.faceDown || card?.viewLocked || !card?.known))return null
        const count=(spot.count ?? cards.length+covered)-covered
        const seq=(spot.sequence ?? count+covered-1)-covered
        if(seq<0 || seq>=count)return null
        if(count===cards.length)return poses[seq]
        const before=Layout.layout(fieldItem,player,location,count,covered,originX,originY)
        return Layout.frame(before,fieldItem.spreadProgress)[seq]
    }
    visible: cards.length > 0 && fieldItem.spreadProgress > 0
    readonly property var controller: fieldItem.interaction
    Repeater {
        // 收拢时仍保留顺序和定位数据，不为每张被盖住的牌创建控件和纹理。
        model: spread.visible ? spread.cards.length : 0
        delegate: Item {
            id: layer
            required property int index
            readonly property var card: spread.cards[index] || ({empty:true})
            readonly property var pose: spread.poses[index]
            width: height * 177 / 254; height: 113
            z: tile.detailHovered ? 500 : tile.related || tile.effectActive ? 200 + index : index
            visible: !!pose && !spread.fieldItem.movingInstances.includes(card.instance)
            transform: Matrix4x4 {
                id: projection
                matrix: layer.pose ? Geometry.matrix(layer.pose.corners,layer.width,layer.height) : Qt.matrix4x4()
            }
            Rectangle {
                width: parent.width; height: parent.height
                x: -1.2; y: 1.4; radius: 2; color: "#81000714"
            }
            Rectangle {
                width: parent.width; height: parent.height
                x: spread.player ? .5 : -.5; y: spread.player ? -.7 : .7
                radius: 2; color: "#9da9b9"
            }
            CardTile {
                id: tile
                objectName: "spreadCard-" + (layer.card.instance || 0)
                anchors.fill: parent
                compact: true
                cardData: layer.card
                edgeColor: "#a4adba"
                hoverEnabled: false
                detailHovered: hit.containsMouse
                fieldHint: spread.fieldItem.hintFor(layer.card.instance)
                chosen: !!spread.controller?.chosen(layer.card.instance)
                selectable: !!spread.controller?.spreadChoice(spread.player,spread.location,layer.card.instance)
                activatable: !!spread.controller && spread.controller.spreadActions(layer.card.instance).length>0
                Rectangle {
                    anchors.fill: parent; radius: 2
                    opacity: layer.pose ? Math.min(.16,Math.abs(layer.pose.a)*1.65+Math.abs(layer.pose.b)) : 0
                    gradient: Gradient {
                        GradientStop { position: 0; color: "white" }
                        GradientStop { position: 0.38; color: "transparent" }
                    }
                }
            }
            // 命中顺序始终按原有叠放次序，悬停置顶的卡不能抢走邻牌的露出区域。
            MouseArea {
                id: hit
                parent: spread
                z: 1000 + layer.index
                width: layer.width; height: layer.height
                transform: Matrix4x4 { matrix: projection.matrix }
                enabled: layer.visible && !!spread.controller && spread.fieldItem.spreadProgress === 1
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onContainsMouseChanged: {
                    const instance=layer.card.instance
                    if (containsMouse && instance) {
                        client.hoveredInstance=instance
                        Window.window.previewOnHover(hit,()=>client.hoverCard(instance))
                    } else if (client.hoveredInstance===instance) client.hoveredInstance=0
                }
                // 重排会复用同一层。按下到松开之间换卡或换请求时不能操作新实例。
                property int pressedInstance: 0
                property var pressedSerial
                onPressed: {
                    pressedInstance=layer.card.instance
                    pressedSerial=spread.controller.request.serial
                }
                onClicked: if(pressedInstance===layer.card.instance && pressedSerial===spread.controller.request.serial)
                    spread.controller.activateSpread(spread.player,spread.location,pressedInstance,tile)
            }
        }
    }
}
