import QtQuick

// 按场心格宽缩放，横幅只占用额外怪兽区所在的一行。
Item {
    id: band
    required property real unit
    required property string heading
    required property string caption
    required property real slide
    property int code: 0
    property bool away: false
    readonly property bool battle: code === 8 || code === 16
    readonly property int digit: code === 4 ? 1 : code === 256 ? 2 : 0
    readonly property color owner: away ? "#ff9fb8" : "#96e7ff"
    readonly property color accent: battle ? "#ffd495" : owner
    readonly property color base: battle ? "#382a2a" : away ? "#32263f" : "#0d2a49"
    readonly property color mist: battle ? "#fba746" : away ? "#eb7596" : "#5dc4fb"
    readonly property real travel: (away ? -1 : 1)*slide*34*unit
    implicitWidth: 382*unit
    implicitHeight: 61*unit

    // 光面只在切换阶段、视角或尺寸时重绘，扫过时只移动场景图节点。
    Canvas {
        id: glass
        anchors.fill: parent
        transform: Scale {
            origin.x: glass.width/2
            xScale: 1-(band.slide>0 ? 0.43 : -0.44)*band.slide
        }
        readonly property color mist: band.mist
        readonly property color owner: band.owner
        onMistChanged: requestPaint()
        onOwnerChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onVisibleChanged: if (visible) requestPaint()
        onPaint: {
            if (width<1 || height<1) return
            const ctx=getContext("2d"), w=width, h=height
            ctx.reset()
            const fill=ctx.createLinearGradient(0,0,w,0)
            for (const pos of [0,0.25,0.75,1])
                fill.addColorStop(pos,Qt.alpha(band.base,pos===0 || pos===1 ? 0 : 0.81))
            ctx.fillStyle=fill
            ctx.fillRect(0,0,w,h)
            const sheen=ctx.createLinearGradient(0,0,w,h)
            for(const pos of [0,0.23,0.4,0.6,0.77,1])
                sheen.addColorStop(pos,Qt.alpha(mist,pos===0.23 || pos===0.77 ? 0.19 : 0))
            ctx.fillStyle=sheen
            ctx.fillRect(0,0,w,h)
            for(let side=0;side<2;++side) {
                ctx.save()
                if(side) {ctx.translate(w,h);ctx.rotate(Math.PI)}
                const edge=ctx.createLinearGradient(0,0,w,0)
                edge.addColorStop(0,Qt.alpha(owner,0))
                edge.addColorStop(0.18,Qt.alpha(owner,0.54))
                edge.addColorStop(0.36,Qt.alpha(band.accent,0.92))
                edge.addColorStop(0.64,Qt.alpha(mist,0.32))
                edge.addColorStop(0.85,Qt.alpha(owner,0.53))
                edge.addColorStop(1,Qt.alpha(owner,0))
                ctx.fillStyle=edge
                ctx.fillRect(0,0,w,Math.max(1,band.unit))
                ctx.transform(1,0,-0.445,1,0.223*h,0)
                const facet=ctx.createLinearGradient(0.09*w,0,0.19*w,0)
                facet.addColorStop(0,Qt.alpha(mist,0))
                facet.addColorStop(1,Qt.alpha(mist,0.10))
                ctx.fillStyle=facet
                ctx.fillRect(0.09*w,0,0.10*w,h)
                ctx.fillStyle=Qt.alpha(mist,0.22)
                ctx.fillRect(0.23*w,0,band.unit,h)
                ctx.restore()
            }
        }
    }
    Repeater {
        model: 2
        Rectangle {
            required property int index
            width: band.width*0.25; height: Math.max(1,1.35*band.unit)
            x: band.width*(index ? 0.55 : 0.20)+band.travel*0.62
            y: index ? band.height-height : 0
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Qt.alpha(band.accent,0) }
                GradientStop { position: 0.5; color: "#f3fcff" }
                GradientStop { position: 1; color: Qt.alpha(band.accent,0) }
            }
        }
    }
    Column {
        x: (band.width-width)/2+band.travel
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2*band.unit
        Row {
            id: title
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 7*band.unit
            transform: Matrix4x4 {
                matrix: Qt.matrix4x4(1,-0.105,0,title.height*0.0525, 0,1,0,0, 0,0,1,0, 0,0,0,1)
            }
            Text {
                id: name
                objectName: "phaseTitle"
                text: band.digit ? "主要阶段" : band.heading
                font.pixelSize: Math.round(25*band.unit)
                font.weight: Font.Bold; font.letterSpacing: 1.5*band.unit
                color: "#f4faff"
                style: Text.Raised; styleColor: "#900b1c33"
            }
            Text {
                visible: band.digit>0
                anchors.verticalCenter: name.verticalCenter
                text: band.digit
                font.family: "Arial"; font.weight: Font.ExtraBold
                font.pixelSize: name.font.pixelSize
                color: band.accent
            }
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 9*band.unit
            component Rule: Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 23*band.unit; height: Math.max(1,band.unit)
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Qt.alpha(band.accent,0) }
                    GradientStop { position: 1; color: Qt.alpha(band.accent,0.82) }
                }
            }
            Rule {}
            Text {
                objectName: "phaseCaption"
                text: band.caption
                font.family: "Segoe UI"; font.pixelSize: Math.round(10*band.unit)
                font.letterSpacing: 2.4*band.unit; font.weight: Font.DemiBold
                color: band.accent
            }
            Rule { rotation: 180 }
        }
    }
}
