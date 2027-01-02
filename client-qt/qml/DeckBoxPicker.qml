import QtQuick
import "Theme.js" as Theme
import "CardGeometry.js" as Geometry

// 选择态只驱动桌面相机；卡盒和卡组始终留在原来的桌面场景中。
Item {
    id:picker
    property var sourceBox
    property var projectionItem
    // 缩小开盒时的推近幅度，镜头和投影共用同一个盒身中心，给前沿留出桌面。
    property real openWidthRatio: 0.76
    readonly property real openTableScale:sourceBox?Math.min(704,width*openWidthRatio)/sourceBox.width:1
    readonly property real openCenterY:height*0.77
    function finalPoint(v){
        const b=sourceBox,q=Geometry.stackLift(v.z,b.fieldX+v.x,b.fieldY+v.y,0,b.cameraDistance)
        return Qt.point(width/2+(v.x+q.x-b.width/2)*openTableScale,
                        openCenterY+(v.y+q.y-b.height/2)*openTableScale)
    }
    readonly property point finalLightSource:sourceBox?finalPoint({x:sourceBox.width/2,y:-5,z:sourceBox.bodyHeight-6}):Qt.point(width/2,height/2)
    readonly property real finalLidTop:{
        if(!sourceBox)return height/2
        return Math.min(...sourceBox.lidProfile(1).map(p=>finalPoint(sourceBox.lidVertex(0,p,1)).y))
    }
    readonly property real projectionBottom:finalLightSource.y-Math.max(48,height*0.07,finalLightSource.y-finalLidTop+14)
    readonly property real projectionSpace:Math.max(80,projectionBottom-Math.max(18,Math.min(28,height*0.025)))
    property var files:[]
    property var currentSections:[]
    property var previewSections:currentSections
    property string previewFile:""
    property string loadedPreviewFile:""
    readonly property int boxDuration: 320
    property int closeDuration: boxDuration
    property bool targetOpen:false
    // 同一条时间线控制投影、镜头和盒盖。中途反向时从当前位置按原速返回。
    property real travel:0
    function ease(start,end){
        const t=Math.max(0,Math.min(1,(travel-start)/(end-start)))
        return t*t*(3-2*t)
    }
    readonly property real zoom:ease(0.14,0.81)
    readonly property real lid:ease(0.16,0.82)
    readonly property real projectionAmount:1-ease(0,0.29)+ease(0.64,1)
    readonly property bool opened:targetOpen && travel===1
    readonly property var contentItem:sourceBox?sourceBox.contentItem:null
    signal deckChosen(var file)
    signal newDeckRequested()
    // 仅首页敞开的选择态提供新建；房间内仍只做换组选择。
    property bool allowNewDeck:false
    objectName:"practiceDeckPicker"
    anchors.fill:parent;z:8
    visible:targetOpen || travel>0
    NumberAnimation {
        id:motion;objectName:"deckBoxMotion"
        target:picker;property:"travel"
    }
    onTargetOpenChanged:{
        motion.stop()
        motion.to=targetOpen?1:0
        motion.duration=Math.round((targetOpen ? boxDuration : closeDuration)*Math.abs(motion.to-travel))
        motion.start()
    }
    Connections {
        target: client
        function onDeckFilesReady(rows) { if (picker.targetOpen) picker.files=rows }
    }
    function open(){files=client.requestDeckFiles();previewSections=currentSections;previewFile="";loadedPreviewFile=Qt.url(client.deckEditor.file).toString();targetOpen=true}
    function close(){targetOpen=false;previewDelay.stop()}
    function preview(file){
        if(!opened || Qt.url(file).toString()===previewFile)return
        previewFile=Qt.url(file).toString()
        previewDelay.stop()
        if(previewFile!==loadedPreviewFile)previewDelay.start()
    }
    function cancelPreview(file){if(previewDelay.running && Qt.url(file).toString()===previewFile){previewDelay.stop();previewFile=""}}
    function updateProjection(){
        if(!projectionItem || !sourceBox)return
        const p=sourceBox.projectionSource
        projectionItem.lightSource=sourceBox.mapToItem(picker,p.x,p.y)
        projectionItem.refreshBeam()
    }
    Component.onCompleted:Qt.callLater(updateProjection)
    onTravelChanged:Qt.callLater(updateProjection)
    onWidthChanged:Qt.callLater(updateProjection)
    onHeightChanged:Qt.callLater(updateProjection)
    Timer {
        id:previewDelay;objectName:"deckPreviewDelay";interval:16
        onTriggered:if(picker.opened){
            picker.previewSections=client.previewDeck(picker.previewFile)
            picker.loadedPreviewFile=picker.previewFile
        }
    }
    Shortcut {sequence:"Escape";enabled:picker.targetOpen;onActivated:picker.close()}
    Rectangle {
        id:wheelHint;objectName:"deckWheelHint"
        readonly property var grid:picker.sourceBox?.grid
        readonly property int pages:Math.ceil(picker.files.length/5)
        readonly property int page:grid ? 1+Math.round((grid.contentY-grid.originY)/grid.cellHeight) : 1
        width:Math.max(50,pageNumber.implicitWidth+14);height:62;radius:10
        x:Math.min(parent.width-width-10,parent.width/2+picker.sourceBox.width*picker.openTableScale*0.57+12)
        y:picker.openCenterY+parent.height*0.02-height/2
        color:"#dc101f38";border.color:"#608fbad6"
        visible:pages>1 && opacity>0
        enabled:picker.opened
        opacity:picker.opened?1:0
        Behavior on opacity {NumberAnimation {duration:95}}
        WheelHandler {target:null;onWheel:event=>wheelHint.grid.scrollWheel(event)}
        Rectangle {
            anchors.horizontalCenter:parent.horizontalCenter;y:9
            width:17;height:25;radius:8;color:"transparent";border.width:1.5;border.color:Theme.text
            Rectangle {anchors.horizontalCenter:parent.horizontalCenter;y:4;width:3;height:8;radius:1.5;color:Theme.own}
        }
        Text {id:pageNumber;anchors.horizontalCenter:parent.horizontalCenter;y:37;text:wheelHint.page+" / "+wheelHint.pages;font.pixelSize:13;color:Theme.own;font.weight:Font.DemiBold}
    }
    IconAction {
        objectName:"deckBoxPickerClose";symbol:"close";text:"关闭卡盒";iconSize:22
        anchors.right:parent.right;anchors.rightMargin:18;anchors.bottom:parent.bottom;anchors.bottomMargin:18
        opacity:picker.zoom;onClicked:picker.close()
    }
    // 开盒后桌面左下角留给玩家的入口：新建一副空白卡组并进入组卡界面。
    // 与「关闭卡盒」共用淡入和底部基线；只在视角、盒盖都到位、卡盒可用且不在房间内时接受点击。
    IconAction {
        id:newDeckButton
        objectName:"deckBoxNewDeck"
        symbol:"new"; caption:true; text:"新建卡组"; hint:"新建空白卡组并进入组卡编辑"
        outlined:true; iconSize:17
        font.pixelSize:15; font.weight:Font.DemiBold
        implicitHeight:34
        anchors.left:parent.left;anchors.leftMargin:18;anchors.bottom:parent.bottom;anchors.bottomMargin:18
        opacity:picker.zoom
        visible:picker.allowNewDeck && opacity>0
        enabled:picker.allowNewDeck && picker.opened && !!sourceBox && sourceBox.enabled
        onClicked:picker.newDeckRequested()
    }
}
