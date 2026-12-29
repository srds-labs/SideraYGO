import QtQuick
Item {
    property bool gold: false
    width:20;height:20
    Canvas {
        anchors.centerIn:parent;width:80;height:80;scale:0.25
        property bool warm: parent.gold
        onWarmChanged: requestPaint()
        onPaint:{
            const c=getContext("2d")
            c.reset();c.scale(4,4);c.lineWidth=1.45;c.strokeStyle=warm?"#f1cc8e":"#a0e4ff"
            c.beginPath();c.moveTo(1,10);c.bezierCurveTo(5,2,15,2,19,10)
            c.bezierCurveTo(15,18,5,18,1,10);c.stroke()
            c.beginPath();c.arc(10,10,3.1,0,Math.PI*2);c.stroke()
        }
    }
}
