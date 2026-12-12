import QtQuick
import "CardGeometry.js" as Geometry

Item {
    id: pile
    property int count: 0
    property var topCard: ({empty: true})
    property bool back: false
    property bool opponent: false
    property bool horizontal: false
    readonly property real cardRotation: (opponent ? 180 : 0) - (horizontal ? 90 : 0)
    property bool moving: false
    property bool activatable: false
    property var targetHint: null
    readonly property color edgeColor: "#354254"
    property real fieldCenterX: 500
    property real fieldCenterY: 360
    property real tiltDegrees: 30
    property real cameraDistance: 90 * Math.sqrt(8*8 + 7.8*7.8)
    property real viewScale: 1
    readonly property real stackDepth: Geometry.stackDepth(count, height)
    readonly property var topLift: Geometry.stackLift(stackDepth, fieldCenterX, fieldCenterY, tiltDegrees, cameraDistance)
    readonly property int layerCount: Math.min(60, Math.max(0, count - 1))
    signal activated(int instance, var anchor)
    Canvas {
        id: stackSides
        objectName: "cardStackSides"
        readonly property real margin: pile.stackDepth*2+4
        x: -margin;y: -margin;width: pile.width+margin*2;height: pile.height+margin*2
        visible: pile.count>1
        antialiasing: true
        Connections {
            target: pile
            function onCountChanged() {stackSides.requestPaint()}
            function onWidthChanged() {stackSides.requestPaint()}
            function onHeightChanged() {stackSides.requestPaint()}
            function onCardRotationChanged() {stackSides.requestPaint()}
            function onFieldCenterXChanged() {stackSides.requestPaint()}
            function onFieldCenterYChanged() {stackSides.requestPaint()}
            function onTiltDegreesChanged() {stackSides.requestPaint()}
            function onCameraDistanceChanged() {stackSides.requestPaint()}
            function onViewScaleChanged() {stackSides.requestPaint()}
        }
        onPaint: {
            const ctx=getContext("2d");ctx.reset();ctx.clearRect(0,0,width,height);ctx.translate(margin,margin)
            const base=Geometry.rectangle(0,0,pile.width,pile.height,pile.cardRotation).corners
            function layer(fraction) {
                const lift=Geometry.stackLift(pile.stackDepth*fraction,pile.fieldCenterX,pile.fieldCenterY,pile.tiltDegrees,pile.cameraDistance)
                return base.map(p=>({x:pile.width/2+(p.x-pile.width/2)*lift.scale+lift.x,y:pile.height/2+(p.y-pile.height/2)*lift.scale+lift.y}))
            }
            const top=layer(1)
            // 分层只画在原侧面内部，总厚度始终由实测尺寸决定。
            for(let i=0;i<4;++i) {
                const j=(i+1)%4,a=base[i],b=base[j],ta=top[i],tb=top[j]
                if((b.y-a.y)*(ta.x+tb.x-a.x-b.x)-(b.x-a.x)*(ta.y+tb.y-a.y-b.y)>=0)continue
                ctx.beginPath();ctx.moveTo(a.x,a.y);ctx.lineTo(b.x,b.y);ctx.lineTo(tb.x,tb.y);ctx.lineTo(ta.x,ta.y);ctx.closePath()
                ctx.save();ctx.clip()
                ctx.fillStyle=pile.edgeColor;ctx.fill()
                const sa=pile.mapToItem(null,a.x,a.y),sb=pile.mapToItem(null,b.x,b.y)
                const st=pile.mapToItem(null,(ta.x+tb.x)/2,(ta.y+tb.y)/2)
                const span=Math.abs((sb.x-sa.x)*(st.y-sa.y)-(sb.y-sa.y)*(st.x-sa.x))/Math.max(1,Math.hypot(sb.x-sa.x,sb.y-sa.y))
                // 小尺寸下合并不足一个像素的卡层，避免细线被采样成整块灰色。
                const stride=Math.max(1,Math.ceil(pile.count*1.6/Math.max(1,span)))
                const front=Math.abs(b.x-a.x)>Math.abs(b.y-a.y)
                for(let n=0;n<pile.count;n+=stride) {
                    const lower=layer(n/pile.count),upper=layer(Math.min(n+stride,pile.count)/pile.count)
                    const la=lower[i],lb=lower[j],ua=upper[i],ub=upper[j]
                    const mx=(la.x+lb.x)/2,my=(la.y+lb.y)/2,ex=lb.x-la.x,ey=lb.y-la.y
                    const thickness=(-ey*((ua.x+ub.x)/2-mx)+ex*((ua.y+ub.y)/2-my))/Math.max(1,ex*ex+ey*ey)
                    const shade=ctx.createLinearGradient(mx,my,mx-ey*thickness,my+ex*thickness)
                    shade.addColorStop(0,front?"#1d2632":"#18212c")
                    shade.addColorStop(0.28,front?"#394655":"#303b4a")
                    shade.addColorStop(0.76,front?"#697684":"#556270")
                    shade.addColorStop(1,front?"#263240":"#202a37")
                    ctx.fillStyle=shade
                    ctx.beginPath();ctx.moveTo(la.x,la.y);ctx.lineTo(lb.x,lb.y);ctx.lineTo(ub.x,ub.y);ctx.lineTo(ua.x,ua.y);ctx.closePath();ctx.fill()
                }
                ctx.restore()
            }
        }
    }
    CardTile {
        edgeColor: pile.edgeColor
        width: pile.width; height: pile.height
        x: pile.topLift.x; y: pile.topLift.y; scale: pile.topLift.scale
        visible: pile.count > 0 && !pile.moving
        cardData: pile.back ? ({code: 0, kind: "hidden", known: false, empty: false}) : pile.topCard
        rotation: pile.cardRotation
        compact: true
        activatable: pile.activatable
        targetHint: pile.targetHint
        onClicked: pile.activated(cardData.instance || 0, this)
    }
}
