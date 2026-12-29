import QtQuick
import "Theme.js" as Theme
import "CardGeometry.js" as Geometry

Item {
    id: projection
    property var sections: []
    // 两套轻量卡图交替显示：加载期间保留完整旧投影，避免局部卡图逐张闪现。
    property int frontBuffer:0
    property bool animatePreview:false
    property bool pending:false
    property real previewAmount:1
    readonly property bool loading:pending || swap.running
    readonly property var displayedSections:buffers.itemAt(frontBuffer)?buffers.itemAt(frontBuffer).cards:[]
    // 只在进出编辑器时读取当前前台卡位。开盒时相机随后会移动，不能逐帧追踪投影。
    property bool transferring: false
    readonly property var workQueue: Window.window?.frameWorkQueue
    function cardOrigins(target, sections) {
        const table = buffers.itemAt(frontBuffer)
        if (!table || loading || needsRefresh || !sectionCount) return []
        return table.positions(target, sections)
    }
    function prepare(){
        const next=buffers.itemAt(1-frontBuffer)
        if(!next)return
        // 旧卡表正在收回但尚未交换时切到第三盒，沿原进度退回，不能空收放一次。
        if (pending && swap.running) {
            swap.stop()
            recover.restart()
        }
        // Q_PROPERTY 的列表可能随编辑器原地更新，两个缓冲区分别保存提交时的区段。
        pending=true;next.cards=sections.slice()
        prepareSlots()
    }
    // 只分批补齐后台缺的卡位。重定向时复用已创建的卡位，回调始终以最新一副为准。
    function prepareSlots(){
        if(!pending)return
        const next=buffers.itemAt(1-frontBuffer)
        let available=workQueue ? 8 : Infinity, incomplete=false
        next.slotLimits=next.cards.map((section,i)=>{
            const count=section.cards.length
            const kept=Math.min(count,next.slotLimits[i] || 0)
            const add=Math.min(available,count-kept)
            available-=add
            if(kept+add<count)incomplete=true
            return kept+add
        })
        if(incomplete)workQueue.enqueue(projection,prepareSlots)
        else Qt.callLater(publishIfReady)
    }
    function publishIfReady(){
        if(!pending || swap.running)return
        const next=buffers.itemAt(1-frontBuffer)
        if(!next || !next.ready())return
        recover.stop()
        if(animatePreview)swap.start()
        else publish()
    }
    function publish(){
        frontBuffer=1-frontBuffer
        pending=false
    }
    // 新图齐备才收回。快速划过多盒时只保留最新的后台卡表，不排队播放。
    SequentialAnimation {
        id:swap;objectName:"deckPreviewSwap"
        NumberAnimation {target:projection;property:"previewAmount";to:0;duration:32;easing.type:Easing.InQuad}
        ScriptAction {script:if(projection.pending && buffers.itemAt(1-projection.frontBuffer).ready())projection.publish()}
        NumberAnimation {target:projection;property:"previewAmount";to:1;duration:48;easing.type:Easing.OutQuad}
        onFinished:projection.publishIfReady()
    }
    NumberAnimation {
        id: recover; target: projection; property: "previewAmount"
        to: 1; duration: 48; easing.type: Easing.OutQuad
    }
    onAnimatePreviewChanged:if(!animatePreview){
        recover.stop()
        swap.stop()
        previewAmount=1
        Qt.callLater(publishIfReady)
    }
    // 组卡器完全覆盖首页时合并修改，退场前只准备最终牌表，仍等卡图就绪后整体交替。
    property bool deferUpdates: false
    property bool needsRefresh: false
    onSectionsChanged: {
        if (deferUpdates) needsRefresh=true
        else prepare()
    }
    onDeferUpdatesChanged: if (!deferUpdates && needsRefresh) {
        needsRefresh=false
        prepare()
    }
    Component.onCompleted:prepare()
    property real maximumHeight: 240
    property real maximumWidth: 420
    property bool fromLens: false
    property real beamLength: 60
    property real sourceX:width/2
    property var beamOccluder:null
    function refreshBeam(){beam.requestPaint()}
    property alias emptyActions: actions.data
    signal editRequested()
    readonly property bool inspecting:pointer.containsMouse
    property real hoverLift:projection.inspecting?3:0
    Behavior on hoverLift {NumberAnimation {duration:160;easing.type:Easing.OutCubic}}
    MouseArea {id:pointer;objectName:"deckProjectionPointer";enabled:projection.sectionCount>0;anchors.fill:parent;z:5;hoverEnabled:true;cursorShape:Qt.PointingHandCursor;onClicked:projection.editRequested()}
    readonly property int mainCount: displayedSections.length ? displayedSections[0].cards.length : 0
    readonly property int sectionCount: displayedSections.filter(section=>section.cards.length>0).length
    readonly property int rows:displayedSections.reduce((n,s,i)=>n+Geometry.deckRows(s.cards.length,i===0),0)
    // 玻璃牌架的第二、三区各容纳十五张，主卡组仍按十列预算宽度。
    readonly property real glassRatio: (10 + 9 * gapRatio) / 15.45
    property real secondaryUnit: unit
    property real sectionGap: 3
    readonly property real gapRatio:0.08
    function unitForSize(widthLimit,maximum){
        return Math.max(8,Math.min((widthLimit-8)/(10+9*gapRatio),
            (maximum-14)/(Math.max(6,rows)*254/177)))
    }
    property real unit:unitForSize(maximumWidth,maximumHeight)
    width: unit*(10+9*gapRatio)+8
    function heightForUnit(cardWidth, secondaryWidth, gap) {
        const primary = Geometry.deckRows(mainCount, true)
        const total = primary * cardWidth + (rows - primary) * secondaryWidth
        return sectionCount ? total * 254/177 + gap * (sectionCount-1) + 8 : 48
    }
    height:heightForUnit(unit, secondaryUnit, sectionGap)
    Item {
    anchors.fill:parent
    objectName:"projectionFace"
    transform:Translate {y:-projection.hoverLift}
    Repeater {
        model:projection.sectionCount ? 5 : 0
        delegate:Rectangle {
            required property int index
            anchors.fill:parent;anchors.margins:-1-index*1.7
            radius:9+index*1.7;color:"transparent";border.color:"#88e4ff";border.width:1.8
            opacity:(projection.fromLens ? 0.066 : 0.105)*Math.pow(1-index/5,2)
        }
    }
    Rectangle {
        objectName:"projectionBase"
        anchors.fill:parent;radius:8;color:projection.sectionCount===0?"#18263f":projection.inspecting?"#213b59":"#152643"
        border.color:projection.inspecting?"#e0c8f6ff":projection.fromLens?"#6892caeb":"#ac92ddff"
        Behavior on color {ColorAnimation {duration:160}}
        Behavior on border.color {ColorAnimation {duration:160}}
        Rectangle {x:12;y:0;width:parent.width-24;height:1;color:Theme.own;opacity:0.55}
    }
    Repeater {
        model: projection.fromLens && projection.sectionCount ? 4 : 0
        delegate: Image {
            required property int index
            source: "art/observatory/gleam.webp"
            width: index > 1 ? 18 : 22; height: width; opacity: index > 1 ? 0.52 : 0.78
            x: (index % 2 ? parent.width : 0) - width / 2
            y: (index > 1 ? parent.height : 0) - height / 2
            mipmap: true
            z: 1
        }
    }
    Row {
        id: actions
        anchors.centerIn:parent; visible:projection.sectionCount===0
        IconAction { objectName:"emptyDeckNew";symbol:"new";text:"新建卡组";caption:true;onClicked:projection.editRequested() }
    }
    Repeater {
        id:buffers;model:2
        delegate:Column {
            id:table
            required property int index
            property var cards:[]
            property var slotLimits:[]
            readonly property bool front:index===projection.frontBuffer
            x:4;y:4;width:projection.width-8;spacing:projection.sectionGap;opacity:front?1:0
            function positions(target, sections) {
                if (groups.count !== sections.length) return []
                const result = []
                for (let zone=0; zone<groups.count; ++zone) {
                    const slots = groups.itemAt(zone)?.tiles, list = sections[zone].cards
                    if (!slots || slots.count !== list.length) return []
                    const row = []
                    for (let i=0; i<list.length; ++i) {
                        const tile = slots.itemAt(i)
                        if (!tile || tile.cardData.code !== list[i].code) return []
                        row.push(tile.mapToItem(target, 0, 0, tile.width, tile.height))
                    }
                    result.push(row)
                }
                return result
            }
            function ready(){
                if(groups.count!==cards.length)return false
                for(let g=0;g<groups.count;++g){
                    const group=groups.itemAt(g)
                    if(!group || group.tiles.count!==cards[g].cards.length)return false
                    for(let i=0;i<group.tiles.count;++i){
                        const tile=group.tiles.itemAt(i)
                        if(!tile || !tile.artworkSettled)return false
                    }
                }
                return true
            }
            Repeater {
                // 两个缓冲区各自保留已有卡位，切换卡组只增删尾部的差额。
                id:groups;model:table.cards.length
                delegate:Item {
                    id:section
                    readonly property var modelData:table.cards[index] || ({cards:[]})
                    required property int index
                    property alias tiles:tiles
                    visible:modelData.cards.length>0
                    readonly property real cardWidth: index ? projection.secondaryUnit : projection.unit
                    width:table.width;height:Math.ceil(modelData.cards.length/columns)*cardWidth*254/177
                    readonly property int columns:Geometry.deckColumns(modelData.cards.length,index===0)
                    readonly property real step:Geometry.deckStep(width,cardWidth,columns)
                    readonly property color accent:["#e1eaff","#8edff5","#c1a5f0"][index] || Theme.own
                    Rectangle {
                        visible:section.index>0
                        x:0;y:-(projection.sectionGap+1)/2;width:table.width;height:1;color:section.accent
                        opacity:projection.fromLens ? 0.65 : 1
                    }
                    Rectangle {
                        anchors.right:parent.left;anchors.rightMargin:4
                        anchors.verticalCenter:parent.verticalCenter
                        width:projection.fromLens ? 49 : Math.min(72,Math.floor((projection.parent.width-projection.width)/2)-2)
                        height:Math.min(projection.fromLens ? 44 : 25,section.height);radius:4;color:projection.fromLens ? "transparent" : "#18263f"
                        Text {
                            objectName:(table.front?"projectedSection-":"loadingSection-")+section.index
                            anchors.fill:parent;anchors.margins:1
                            horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter
                            text:["主卡组","额外","Side"][section.index]+(projection.fromLens?"\n":"  ")+section.modelData.cards.length
                            lineHeight:projection.fromLens ? 1.15 : 1
                            color:section.accent;font.pixelSize:projection.fromLens ? 14 : 13;font.weight:Font.DemiBold
                            fontSizeMode:Text.Fit;minimumPixelSize:8
                        }
                    }
                    ListModel { id: slots }
                    readonly property int cardCount: Math.min(modelData.cards.length,table.slotLimits[index] || 0)
                    onCardCountChanged: Geometry.syncDeckSlots(slots, cardCount)
                    Component.onCompleted: Geometry.syncDeckSlots(slots, cardCount)
                    Repeater {
                        id:tiles;model:slots
                        onItemAdded:Qt.callLater(projection.publishIfReady)
                        delegate:Item {
                            id:tile
                            visible: !projection.transferring
                            required property int index
                            readonly property var cardData:section.modelData.cards[index] || ({})
                            readonly property bool hovered:false
                            readonly property bool artworkReady:art.imageAvailable
                            readonly property bool artworkSettled:artworkReady || art.status!==Image.Loading
                            objectName:(table.front?"projectedDeckCard-":"loadingDeckCard-")+section.index+"-"+index
                            x:(index%section.columns)*section.step
                            y:Math.floor(index/section.columns)*height
                            z:index
                            width:section.cardWidth;height:width*254/177
                            // 叠放处只绘制露出的部分，行尾保留整张。
                            Rectangle {
                                readonly property bool hasNext:(tile.index+1)%section.columns!==0
                                    && tile.index+1<section.modelData.cards.length
                                width:hasNext?Math.min(tile.width,section.step):tile.width
                                height:tile.height
                                clip:width<tile.width
                                color:tile.artworkReady?"transparent":"#28283240"
                                CardImage {
                                    id:art;objectName:"projectedArtwork"
                                    x:0.5;y:0.5;width:tile.width-1;height:tile.height-1
                                    record:tile.cardData
                                    thumbnail:true
                                    // 与组卡和对局共用解码缓存，打开当前卡组无需再读一遍。
                                    asynchronous:true;cache:true;mipmap:true;sourceSize:Qt.size(354,508)
                                    fillMode:Image.PreserveAspectFit
                                    onStatusChanged:Qt.callLater(projection.publishIfReady)
                                    onImageAvailableChanged:Qt.callLater(projection.publishIfReady)
                                }
                                Text {anchors.fill:parent;anchors.margins:2;visible:!tile.artworkReady && (art.status===Image.Error || art.status===Image.Null);text:tile.cardData.name || "";color:Theme.secondary;font.pixelSize:8;wrapMode:Text.WrapAnywhere;elide:Text.ElideRight}
                            }
                        }
                    }
                }
            }
        }
    }
    }
    // 光束上沿连接卡表下沿，下端落在盒身镜头。
    Canvas {
        id:beam
        visible: !projection.fromLens
        y:parent.height-projection.hoverLift;width:parent.width;height:Math.max(0,projection.beamLength+projection.hoverLift)
        onWidthChanged:requestPaint()
        onHeightChanged:requestPaint()
        Connections {
            target:projection
            function onSourceXChanged(){beam.requestPaint()}
            function onXChanged(){beam.requestPaint()}
            function onYChanged(){beam.requestPaint()}
            function onBeamOccluderChanged(){beam.requestPaint()}
        }
        onPaint:{
            const c=getContext("2d");c.reset()
            const g=c.createLinearGradient(0,0,0,height)
            g.addColorStop(0,"#168cdcff");g.addColorStop(0.6,"#288cddff");g.addColorStop(1,"#60c2f7ff")
            c.fillStyle=g;c.beginPath();c.moveTo(4,0);c.lineTo(width-4,0)
            c.lineTo(projection.sourceX+2,height);c.lineTo(projection.sourceX-2,height);c.closePath();c.fill()
            // 灯体藏在盒背，只以柔和的出光点交代光束来源。
            c.fillStyle="#88d7faff";c.beginPath();c.ellipse(projection.sourceX-3,height-2,6,2);c.fill()
            c.strokeStyle="#4284daff";c.lineWidth=1
            c.beginPath();c.moveTo(4,0);c.lineTo(projection.sourceX-2,height);c.moveTo(width-4,0);c.lineTo(projection.sourceX+2,height);c.stroke()
            // 盒盖是不透明实体，折边与厚度一起遮挡光束。
            const lid=projection.beamOccluder
            if(lid) {
                const points=lid.projectedOutline?lid.projectedOutline(beam):[[0,0],[lid.width,0],[lid.width,lid.height],[0,lid.height]].map(p=>lid.mapToItem(beam,p[0],p[1]))
                c.globalCompositeOperation="destination-out";c.fillStyle="#ffffff"
                c.beginPath();c.moveTo(points[0].x,points[0].y)
                for(let i=1;i<points.length;++i)c.lineTo(points[i].x,points[i].y)
                c.closePath();c.fill();c.globalCompositeOperation="source-over"
            }
        }
    }
}
