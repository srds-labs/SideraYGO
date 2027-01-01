import QtQuick
import QtQuick.Controls
import "CardGeometry.js" as Geometry
import "Theme.js" as Theme

// 展开的是服务器明确公开的实例，选卡和排序仍按 DuelInteraction 的原始选项索引响应。
Item {
    id: wave
    required property var controller
    required property var locate
    required property real unit
    property var batch: null
    property var instances: []
    property var sorted: []
    property real elapsed: 0
    property real returning: 0
    property bool reading: false
    readonly property bool collecting: closing.running
    // 最后一张翻正后再计时。既不因我方开始扣时取消，也不阻塞同批牌原位选择。
    PauseAnimation { id: dwell; onFinished: wave.reading=false }
    readonly property bool active: instances.length > 0
    readonly property bool moving: opening.running || closing.running
    readonly property int player: batch?.player ?? 0
    readonly property real rate: batch?.playbackRate || 1
    readonly property var request: controller.request
    readonly property bool sorting: request.message===25
    readonly property var choices: {
        if(!active || closing.running || (!sorting && request.message!==15) || request.materialHint
            || request.requiredCards?.length || !controller.options.length)return null
        const result=new Map()
        const cards=batch.cards.filter(c=>instances.includes(c.instance))
        // SELECT_CARD 可能只传 0..n-1 的匿名编号。同卡号的候选逐一消耗，不把编号当作牌底位置。
        // SORT_CARD 则给出实际位置，必须按实例匹配。
        const anonymous=!sorting && controller.options.every((o,i)=>o.sequence===i)
        if(anonymous && controller.session.info.deckReversed)cards.push(cards.shift())
        for(const option of controller.options) {
            if(option.location!==1 || option.relativePlayer!==player || !option.code)return null
            const i=cards.findIndex(c=>c.code===option.code && (anonymous || c.instance===option.instance))
            if(i<0)return null
            result.set(cards.splice(i,1)[0].instance,option)
        }
        return result
    }
    readonly property bool matching: choices!==null
    readonly property bool choosing: matching && !controller.pileView.opened && !controller.chainExpanded
    visible: active && !controller.pileView.opened && !controller.chainExpanded && !controller.suspended
    enabled: choosing && !moving && controller.gallerySerial===request.serial
    // 联机选卡/排序到达时直接落在可读的正面，不能在扣时中等待逐张翻完。
    onChoosingChanged: {
        if(choosing && !controller.session.practiceMode && !controller.session.replayMode) {
            reading=false
            dwell.stop()
            if(opening.running)opening.complete()
        }
    }
    onRequestChanged: {
        if(!active || request.serial===undefined)return
        Qt.callLater(()=>{if(active && request.serial!==undefined && !matching)clear()})
    }
    Connections {
        target: wave.controller.session
        function onChanged() {
            if(wave.active && wave.controller.session.reconnecting)wave.clear()
        }
    }
    function clear() {
        reading=false
        dwell.stop()
        opening.stop()
        closing.stop()
        instances=[]
        batch=null
        sorted=[]
        elapsed=returning=0
    }
    function open(event) {
        clear()
        batch=event
        instances=event.cards.map(c=>c.instance)
        reading=event.readMs>0 && !choosing
        opening.start()
    }
    function collect(duration) {
        if(!active || closing.running)return
        opening.stop()
        elapsed=batch.open
        closing.duration=duration
        closing.start()
    }
    // 先按原位取完同批所有起点，再一次性收起对应实例，避免后面的牌被前一张挤到别的格子。
    function takeBatch(ids) {
        if(!active || !ids.size)return null
        const shown=new Map()
        for(let i=0;i<batch.cards.length;++i) {
            const id=batch.cards[i].instance
            if(!ids.has(id))continue
            const tile=tiles.itemAt(i)
            if(tile && tile.slot>=0)shown.set(id,{pose:tile.pose,card:tile.face})
        }
        if(!shown.size)return null
        if(shown.size===instances.length)clear()
        else instances=instances.filter(id=>!shown.has(id))
        return shown
    }
    function take(instance) {
        return active ? takeBatch(new Set([instance]))?.get(instance) : null
    }
    function smooth(t) {
        t=Math.max(0,Math.min(1,t))
        return t*t*(3-2*t)
    }
    NumberAnimation {
        id: opening
        target:wave;property:"elapsed";from:0;to:wave.batch?.open ?? 0
        duration:Math.round(to/wave.rate)
        onFinished: if(wave.reading) {
            dwell.duration=wave.batch.readMs
            dwell.start()
        }
    }
    NumberAnimation {
        id: closing
        target:wave;property:"returning";from:0;to:1
        onFinished:wave.clear()
    }
    readonly property real span:Math.min(360,40*(instances.length-1))
    readonly property bool flipBack: !!batch?.cards.some(c=>instances.includes(c.instance) && c.known && c.faceDown)
    readonly property real backTime:returning*(flipBack?490+span:260)
    readonly property real gather:smooth((backTime-(flipBack?230+span:0))/260)
    readonly property real spread:(1-Math.pow(1-Math.min(1,elapsed/240),3))*(1-gather)
    // 同批卡从同一堆顶出发。每个展开/收拢帧只算一次，完全展开后无需再投影。
    // mapToItem 不订阅祖先变换，缩放、窗口变化和镜头行程须显式刷新。
    readonly property var pilePose: {
        if (!batch || spread === 1 || width <= 0 || height <= 0 || unit <= 0) return null
        return locate({player,location:1,count:batch.count || 0})
    }
    readonly property point center:controller.presentationCenter
    readonly property real available:Math.min(controller.stage.width-24,1100*unit)
    readonly property int columns:Math.min(7,batch?.cards.length || 1)
    readonly property int rows:Math.ceil((batch?.cards.length || 1)/columns)
    readonly property real gap:14*unit
    readonly property real cardWidth:Math.max(1,Math.min(128*unit,(available-2*gap-(columns-1)*gap)/columns,
        (controller.stage.height*0.72-(rows-1)*gap)/rows*177/254))
    readonly property real cardHeight:cardWidth*254/177
    readonly property real bandHeight:rows*(cardHeight+gap)-gap+50*unit
    // 原位选牌时普通候选栏隐藏，仍沿用这次选卡的动作、进度和来源。
    readonly property string purpose: choosing ? controller.selectionPurpose : ""
    readonly property bool controls:choosing && !moving && (sorting || request.max>1 || request.min===0 || !!purpose)
    // 两侧放不下时，把动作和来源排成一行，扩大底板，不移动翻开的卡片。
    readonly property real rowWidth: Math.min(columns,instances.length)*(cardWidth+gap)-gap
    readonly property bool below: available-rowWidth < (purpose ? 240 : 190)*unit
    readonly property real headerHeight: below && purpose ? prompt.height+8*unit : 0
    Rectangle {
        x:wave.center.x-width/2;y:wave.center.y-wave.bandHeight/2-wave.headerHeight
        width:wave.available;height:wave.bandHeight+wave.headerHeight
        opacity:wave.spread*0.9
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop {position:0;color:"#00071427"}
            GradientStop {position:0.12;color:"#f0071427"}
            GradientStop {position:0.88;color:"#f0071427"}
            GradientStop {position:1;color:"#00071427"}
        }
    }
    Grid {
        id:prompt
        visible:wave.controls
        readonly property bool horizontal: wave.below && !!wave.purpose
        readonly property real sideOffset: wave.purpose
            ? Math.min(wave.rowWidth/2+88*wave.unit,(wave.available+wave.rowWidth)/4)
            : wave.available*0.415
        columns:horizontal ? 3 : 1
        horizontalItemAlignment:Grid.AlignHCenter
        verticalItemAlignment:Grid.AlignVCenter
        x:wave.center.x-width/2-(horizontal ? 0 : wave.below ? 100*wave.unit : sideOffset)
        y:horizontal ? wave.center.y-wave.bandHeight/2-height
            : wave.center.y+(wave.below ? wave.bandHeight/2 : -height/2)
        spacing:(horizontal ? 18 : wave.purpose ? 6 : 3)*wave.unit
        TextMetrics { id: actionSize; text: action.text; font: action.font }
        Text {
            id:action
            objectName:"deckRevealAction"
            width:prompt.horizontal ? Math.min(Math.ceil(actionSize.advanceWidth)+2, wave.available*0.5) : 120*wave.unit
            horizontalAlignment:Text.AlignHCenter
            text:wave.purpose || (wave.sorting?"依次点选":"已选")
            textFormat:Text.PlainText
            font.pixelSize:(wave.purpose ? 24 : 16)*wave.unit;font.bold:!!wave.purpose;color:Theme.text
            fontSizeMode:Text.HorizontalFit;minimumPixelSize:Math.max(1,14*wave.unit)
            wrapMode:Text.Wrap;maximumLineCount:2;elide:Text.ElideRight
        }
        Text {
            text:wave.controller.selected.length+" / "+(wave.request.max || 0)
            font.pixelSize:(wave.purpose ? 26 : 22)*wave.unit;font.bold:true;color:Theme.own
        }
        Text {
            objectName:"deckRevealSource"
            visible:!!text
            horizontalAlignment:Text.AlignHCenter
            text:wave.purpose ? wave.controller.gallery.selectionDetail : ""
            font.pixelSize:16*wave.unit;color:Theme.secondary
        }
    }
    UiButton {
        visible:wave.controls && (wave.sorting || wave.controller.canFinishEarly)
        x:wave.center.x+(wave.below?100*wave.unit:wave.available*0.415)-width/2
        y:wave.center.y+(wave.below?wave.bandHeight/2+height/2:0)-height/2
        text:wave.sorting?"撤回":wave.controller.selected.length?"确认选择":"不选"
        enabled:wave.sorting?wave.controller.selected.length>0:wave.controller.canConfirm
        onClicked:wave.sorting?wave.controller.cancelOrFinish():wave.controller.confirm()
    }
    Repeater {
        id:tiles
        model:wave.batch?.cards || []
        delegate:Item {
            id:tile
            required property var modelData
            required property int index
            readonly property int instance:modelData.instance
            readonly property int slot:wave.instances.indexOf(instance)
            readonly property var option:wave.choosing?wave.choices.get(instance):null
            readonly property int rank:option?wave.controller.selected.indexOf(option.index):-1
            readonly property var face:modelData.known
                ? Object.assign({},client.cardArt(modelData.code),modelData,{faceDown:false,relativePlayer:wave.player})
                : ({kind:"hidden",known:false})
            readonly property int row:Math.floor(Math.max(0,slot)/wave.columns)
            readonly property int count:Math.min(wave.columns,wave.instances.length-row*wave.columns)
            property real middle:(slot%wave.columns-(count-1)/2)*(wave.cardWidth+wave.gap)
            Behavior on middle { enabled:wave.active && wave.elapsed>0 && !wave.moving
                NumberAnimation {duration:Math.round(180/wave.rate);easing.type:Easing.InOutQuad}
            }
            readonly property real turn: !modelData.known?0:!modelData.faceDown?1:
                wave.smooth((wave.elapsed-300-index*(wave.batch?.span || 0)/Math.max(1,tiles.count-1))/180)
                -wave.smooth((wave.backTime-(wave.instances.length-1-slot)*wave.span/Math.max(1,wave.instances.length-1))/180)
            readonly property real lift:Math.sin(turn*Math.PI)
            property real hover: front.hovered && option && !wave.sorting?1:0
            Behavior on hover {NumberAnimation {duration:100}}
            readonly property var pose: {
                const pile=wave.pilePose
                const w=wave.cardWidth*(1+0.055*hover),h=w*254/177
                const x=wave.center.x+middle
                const y=wave.center.y+(row-(wave.rows-1)/2)*(wave.cardHeight+wave.gap)-wave.unit*(10*lift+13*hover)
                const flat=Geometry.rectangle(x-w/2,y-h/2,w,h,0)
                return pile?Geometry.interpolate(pile,flat,wave.spread):flat
            }
            visible:slot>=0
            width:177;height:254
            z:hover>0?tiles.count+1:tiles.count-(wave.gather && wave.sorted.length?wave.sorted.indexOf(instance):index)
            transform:Matrix4x4 {matrix:{
                if(tile.lift<0.0001)return Geometry.matrix(tile.pose.corners)
                const c=tile.pose.center
                const u=Math.max(0.008,Math.abs(Math.cos(tile.turn*Math.PI)))
                const sign=tile.turn<0.5?-1:1
                return Geometry.matrix(tile.pose.corners.map(p=>{
                    const dx=p.x-c.x
                    const k=1/(1-sign*tile.lift*dx/(wave.cardWidth*6))
                    return {x:c.x+dx*u*k,y:c.y+(p.y-c.y)*k}
                }))
            }}
            Rectangle {x:-4;y:1+tile.lift*7;width:185;height:260;color:"#90000712";radius:5}
            Rectangle {anchors.fill:parent;anchors.margins:-5;radius:4;color:"#ffdc88";opacity:tile.hover}
            CardTile {
                anchors.fill:parent;visible:tile.turn<0.5;showName:false
                cardData:({location:1,relativePlayer:wave.player,kind:"hidden",known:false,faceDown:true})
            }
            CardTile {
                id:front
                objectName:"revealedCard-"+tile.index
                anchors.fill:parent;visible:tile.turn>=0.5;showName:false
                cardData:tile.face;chosen:tile.rank>=0
                previewByCode:true
                previewContext:({player:wave.player,instance:tile.instance})
                opacity:wave.choosing && !tile.option?0.55:1
                onClicked:{
                    if(!tile.option)return
                    // 最后一下会同步提交并清空请求，先保存整叠合拢时的上下关系。
                    const selected=wave.controller.selected
                    if(wave.sorting && tile.rank<0 && selected.length+1===wave.request.max)
                        wave.sorted=selected.map(i=>wave.controller.options.find(o=>o.index===i).instance).concat(tile.instance)
                    wave.controller.toggle(tile.option.index)
                }
            }
            Rectangle {anchors.fill:parent;color:tile.turn<0.5?"#accfff":"#051329";opacity:tile.lift*0.21}
            Rectangle {
                anchors.fill:parent;opacity:tile.lift*0.58
                gradient:Gradient {
                    orientation:Gradient.Horizontal
                    GradientStop {position:0;color:"#00effaff"}
                    GradientStop {position:0.75;color:"#12effaff"}
                    GradientStop {position:1;color:"#8aeffaff"}
                }
            }
            Label {
                visible:wave.sorting && tile.rank>=0
                x:4;anchors.bottom:parent.bottom;anchors.bottomMargin:5
                text:tile.rank+1;color:Theme.primaryInk;font.bold:true;font.pixelSize:27
                padding:3;leftPadding:10;rightPadding:10
                background: Rectangle {color:Theme.selected;radius:4}
            }
        }
    }
}
