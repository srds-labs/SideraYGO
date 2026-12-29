import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme

Rectangle {
    id: panel
    required property var session
    property var exporter: null
    property var scoreboard: null
    property var chatPanel: null
    property var engine: null
    readonly property bool availableChat: !!session.hasReplayChat
    onAvailableChatChanged: withChat.checked=false
    property int firstStep: 1
    property int lastStep: 0
    readonly property int endStep: lastStep || session.replayLength
    readonly property bool clipped: firstStep>1 || endStep<session.replayLength
    readonly property bool exporting: !!exporter && exporter.busy
    readonly property bool loadingPortraits: exporting && !!exporter.pendingPortraits?.length
    readonly property bool hasVideo: !!exporter && !!String(exporter.folder)
    readonly property string savedPath: exporter?.savedPath || ""
    property bool showingSaved: false
    onSavedPathChanged: showingSaved = visible && savedPath.length > 0
    function atClipBoundary(source, x, y) {
        return !showingSaved && clipped && (startMark.contains(startMark.mapFromItem(source,x,y))
            || endMark.contains(endMark.mapFromItem(source,x,y)))
    }
    function resetRange() {
        firstStep=1
        lastStep=0
    }
    onVisibleChanged: if(!visible) {
        showingSaved=false
        if(exporter)exporter.clearError()
    }
    ToolTip.visible: visible && !!exporter?.error
    ToolTip.text: exporter?.error || ""
    ToolTip.timeout: 6000
    Connections {
        target: panel.session
        function onChanged() {
            if(!panel.session.replayMode && (panel.firstStep!==1 || panel.lastStep))panel.resetRange()
        }
    }
    readonly property color accent: Theme.accent(Window.window)
    readonly property var turns: session.replayTurnStarts || []
    readonly property int previewTurn: slider.pressed
        ? turns.filter(step=>step<=Math.round(slider.value)).length : session.info.turn || 0
    readonly property bool playing: session.replayPlaying
    readonly property bool atEnd: session.replayLength > 0 && session.replayPosition >= session.replayLength
    color: "transparent"
    // 小窗按比例缩放后，线段上下沿可能落在同一个像素上。
    readonly property real dividerHeight: Math.max(1, 1 / (Window.window?.uiScale || 1))
    readonly property bool narrow: width<260
    readonly property color frost: "#cfdef2"
    readonly property color mist: "#9eafcc"
    readonly property color cool: "#a6ecff"
    readonly property real margin: Math.min(18,width*0.055)
    gradient: Gradient {
        GradientStop {position:0;color:"#c31a2e48"}
        GradientStop {position:0.53;color:"#c10e1c33"}
        GradientStop {position:1;color:"#ce0c172e"}
    }
    Rectangle {
        width:parent.width; height:panel.dividerHeight
        gradient:Gradient {
            orientation:Gradient.Horizontal
            GradientStop {position:0;color:"#32619abb"}
            GradientStop {position:0.5;color:"#805fa8c8"}
            GradientStop {position:1;color:"#32619abb"}
        }
    }

    component PlayerIcon:Canvas {
        id: art
        required property string shape
        property color ink:panel.frost
        property real size:18
        width:size*3;height:width;scale:1/3
        anchors.centerIn:parent
        onShapeChanged:requestPaint()
        onInkChanged:requestPaint()
        onWidthChanged:requestPaint()
        onPaint:{
            const p=getContext("2d")
            p.reset();p.clearRect(0,0,width,height);p.scale(width/24,height/24)
            p.lineCap="round";p.lineJoin="round";p.lineWidth=1.8
            p.strokeStyle=ink;p.fillStyle=ink
            function line(...a) {p.beginPath();p.moveTo(a[0],a[1]);for(let i=2;i<a.length;i+=2)p.lineTo(a[i],a[i+1]);p.stroke()}
            function circle(x,y,r){p.beginPath();p.arc(x,y,r,0,Math.PI*2);p.stroke()}
            switch(shape){
            case "play":
                p.beginPath();p.moveTo(6.7,5);p.quadraticCurveTo(6.7,2,9.1,3.5);p.lineTo(21,10.4)
                p.quadraticCurveTo(23.4,12,21,13.6);p.lineTo(9.1,20.5);p.quadraticCurveTo(6.7,22,6.7,19);p.closePath();p.fill();break
            case "pause":p.lineWidth=4.5;line(7.5,5.6,7.5,18.4);line(16.5,5.6,16.5,18.4);break
            case "reset":p.lineWidth=2.2;p.beginPath();p.arc(12,12,8.1,-2.4,2.76);p.stroke();line(6,1.8,6,6.6,10.8,6.6);break
            case "previous":case "next":case "turn-prev":case "turn-next":
                if(shape==="previous" || shape==="turn-prev"){p.translate(24,0);p.scale(-1,1)}
                if(shape.startsWith("turn")) {p.lineWidth=2;line(4,5,11,12,4,19);line(13,5,20,12,13,19)}
                else {p.lineWidth=2.25;line(9,5,16,12,9,19)}
                break
            case "trim":circle(5,5.7,3);circle(5,18.3,3);line(7.5,7.4,21,20.4);line(7.4,16.3,21,3.6);break
            case "export":line(12,15,12,2.6);line(7.4,7.3,12,2.6,16.6,7.3);p.beginPath();p.moveTo(4,11);p.lineTo(4,18);p.quadraticCurveTo(4,21,7,21);p.lineTo(17,21);p.quadraticCurveTo(20,21,20,18);p.lineTo(20,11);p.stroke();break
            case "take":
                p.beginPath();p.moveTo(8,5);p.lineTo(16,5);p.bezierCurveTo(21,5,21,10,22,16);p.bezierCurveTo(23,22,19,21,16,17);p.lineTo(8,17);p.bezierCurveTo(5,21,1,22,2,16);p.bezierCurveTo(3,10,3,5,8,5);p.stroke()
                line(6,11,10,11);line(8,9,8,13);line(16,12,16.2,12);line(18.1,9.8,18.3,9.8);break
            case "swap":
                line(3,7.5,21,7.5);line(16.5,3,21,7.5,16.5,12)
                line(21,16.5,3,16.5);line(7.5,12,3,16.5,7.5,21);break
            case "exit":
                p.beginPath();p.moveTo(11,3);p.lineTo(5,3);p.quadraticCurveTo(3,3,3,5);p.lineTo(3,19);p.quadraticCurveTo(3,21,5,21);p.lineTo(11,21);p.stroke()
                line(10,12,21,12);line(16.5,7.5,21,12,16.5,16.5);break
            }
        }
    }
    component PlayerAction: AbstractButton {
        id: act
        required property string symbol
        property bool turn:false
        property bool transport:false
        property bool main:false
        property color tone:panel.frost
        property real artSize:18
        readonly property bool lit:hovered || visualFocus
        readonly property color ink: !enabled ? "#788ca9":lit ? "white":tone
        Layout.fillWidth:true;Layout.preferredWidth:1;Layout.minimumWidth:0;Layout.fillHeight:true
        padding:0;hoverEnabled:true
        Accessible.name:text
        ToolTip.visible: hovered && transport && !turn
        ToolTip.text:text;ToolTip.delay:400
        background:Rectangle {
            radius:7;color:!act.enabled || act.main ? "transparent":act.down?Qt.alpha(panel.accent,0.15):act.lit?Qt.alpha(panel.accent,0.075):"transparent"
            Behavior on color {ColorAnimation{duration:85}}
        }
        contentItem:Item {
            opacity:act.enabled?1:0.65
            scale:act.down?0.94:1
            Behavior on scale{NumberAnimation{duration:85}}
            Item {
                anchors.centerIn:parent;visible:act.transport
                width:act.main?46:act.artSize;height:width
                anchors.verticalCenterOffset:act.turn?-8:0
                Canvas {
                    anchors.centerIn:parent;visible:act.main
                    width:200;height:width;scale:0.38
                    property bool glow:act.lit
                    onGlowChanged:requestPaint()
                    onPaint:{
                        const c=getContext("2d")
                        c.reset();c.clearRect(0,0,200,200)
                        const aura=c.createRadialGradient(100,100,42,100,100,100)
                        aura.addColorStop(0,glow?"#8056dafa":"#4d4daee9");aura.addColorStop(1,"#0052aafc")
                        c.fillStyle=aura;c.fillRect(0,0,200,200)
                        const gradient=c.createLinearGradient(80,39,114,160)
                        gradient.addColorStop(0,glow?"#f4feff":"#c8f6ff");gradient.addColorStop(1,glow?"#adf6ff":"#7ddaf8")
                        c.fillStyle=gradient;c.beginPath();c.arc(100,100,59,0,Math.PI*2);c.fill()
                        c.lineWidth=1.8;c.strokeStyle="#99edfcff";c.stroke()
                    }
                }
                PlayerIcon {shape:act.symbol;size:act.artSize;ink:act.main?"#0c2134":act.ink}
            }
            Text {
                objectName:"turnCaption";visible:act.turn
                anchors.centerIn:parent;anchors.verticalCenterOffset:12
                color:act.lit?"white":panel.mist;font.pixelSize:12;text:act.text
            }
            Row{
                anchors.centerIn:parent;visible:!act.transport;spacing:panel.narrow?5:7
                Item{
                    width:act.artSize;height:width;anchors.verticalCenter:parent.verticalCenter
                    PlayerIcon { shape:act.symbol;ink:act.enabled?panel.cool:act.ink;size:act.artSize }
                }
                Text {text:act.text;anchors.verticalCenter:parent.verticalCenter;color:act.ink;font.pixelSize:panel.narrow?13:14}
            }
        }
    }
    component Marker:AbstractButton{
        id:mark
        required property bool start
        required property int step
        readonly property string label:start?"起点":"终点"
        readonly property bool marked: start?step>1:step<panel.session.replayLength
        readonly property color ink:marked?Theme.gold:panel.frost
        text:marked?label+" "+step:"设"+label
        hoverEnabled:true; padding:0
        Layout.preferredWidth:Math.min(88,panel.width*0.306);Layout.fillHeight:true
        Accessible.name:"设置片段"+label+"，第 "+step+" 步"
        ToolTip.visible:hovered;ToolTip.delay:300
        ToolTip.text:"将当前步设为片段"+label+(panel.clipped?"，右键恢复整局":"")
        background:Rectangle{radius:5;color:mark.down?"#2873ebff":mark.hovered?"#1473ebff":"transparent"}
        contentItem:Item {
            Row {
                anchors.centerIn:parent;layoutDirection:mark.start?Qt.LeftToRight:Qt.RightToLeft
                spacing:6
                Item {
                    anchors.verticalCenter:parent.verticalCenter;width:6;height:13
                    readonly property color stroke:mark.marked?Theme.gold:panel.cool
                    Rectangle {width:2;height:parent.height;x:mark.start?0:4;color:parent.stroke;radius:1}
                    Rectangle {width:6;height:2;color:parent.stroke;radius:1}
                    Rectangle {width:6;height:2;y:11;color:parent.stroke;radius:1}
                }
                Text {text:mark.text;font.pixelSize:13;anchors.verticalCenter:parent.verticalCenter;color:mark.hovered?"white":mark.ink;width:Math.min(implicitWidth,mark.width-14);fontSizeMode:Text.HorizontalFit;minimumPixelSize:10}
            }
        }
    }

    ColumnLayout {
        anchors.fill:parent;anchors.topMargin:10;anchors.bottomMargin:4
        anchors.leftMargin:panel.margin;anchors.rightMargin:panel.margin
        spacing:0
        RowLayout{
            Layout.fillWidth:true;Layout.preferredHeight:24;Layout.fillHeight:false;spacing:7
            Row {
                spacing:2.5
                Repeater {
                    model:[6,14,10,16,8]
                    Rectangle{required property int modelData;width:2.5;height:modelData;y:(16-height)/2;radius:1.25;color:panel.cool}
                }
            }
            Text {
                text: panel.previewTurn>0?"第 "+panel.previewTurn+" 回合":"开局"
                color:Theme.text;font.pixelSize:15;font.weight:Font.DemiBold
            }
            Item {Layout.fillWidth:true}
            Text {
                objectName:"replayProgress"
                text:Math.round(slider.value)+" / "+panel.session.replayLength+" 步"
                font.pixelSize:13;color:slider.pressed?panel.accent:panel.frost
            }
        }
        Slider {
            id: slider
            objectName: "replaySlider"
            Accessible.name: "录像进度"
            Layout.fillWidth: true
            Layout.preferredHeight: 26;Layout.leftMargin:-7;Layout.rightMargin:-7
            padding: 0
            from: 1; to: Math.max(1,panel.session.replayLength); stepSize: 1
            value: panel.session.replayPosition
            // 轨道、游标和选段使用同一坐标，分段只改变绘制，不改变拖动步距。
            function offset(step) {
                return (step-from)*(availableWidth-handle.width)/Math.max(1,to-from)
            }
            background: Item {
                id: track
                objectName: "replayTrack"
                x: slider.handle.width/2
                y: (slider.height-height)/2
                width: slider.availableWidth-slider.handle.width
                height: 5
                readonly property real cursor: slider.visualPosition*width
                readonly property var edges: {
                    const edges=[0]
                    // 长局相邻刻度太近时合并显示，保留各回合原有的跳转位置。
                    for(const step of panel.turns) {
                        const x=slider.offset(step)
                        if(x-edges[edges.length-1]>=7 && width-x>=7)edges.push(x)
                    }
                    edges.push(width)
                    return edges
                }
                Repeater {
                    model: track.edges.length-1
                    Rectangle {
                        required property int index
                        readonly property real end: track.edges[index+1]
                        x: track.edges[index]
                        width: Math.max(0,end-x-(index<track.edges.length-2 ? 3 : 0))
                        height: track.height; radius: 2
                        color: Qt.alpha(Theme.secondary,0.23)
                        Rectangle {
                            width: Math.max(0,Math.min(parent.width,track.cursor-parent.x))
                            height: parent.height; radius: 2
                            color: track.cursor<parent.end ? panel.accent : Qt.alpha(panel.accent,0.80)
                        }
                    }
                }
                Rectangle {
                    visible: panel.clipped
                    x: Math.min(track.width-2,slider.offset(panel.firstStep))
                    width: Math.max(2,slider.offset(panel.endStep)-x)
                    height: 2; y: track.height+4; radius: 1; color: Theme.gold
                    Rectangle { width: 2; height: 14; anchors.bottom: parent.bottom; color: Theme.gold }
                    Rectangle { anchors.right: parent.right; anchors.bottom: parent.bottom; width: 2; height: 14; color: Theme.gold }
                }
            }
            handle: Item {
                x: slider.visualPosition * (slider.availableWidth-width)
                y: (slider.height-height)/2
                width: 16; height: slider.height
                Rectangle {
                    anchors.centerIn: parent
                    width: slider.pressed || slider.hovered ? 6 : 4; height: 14; radius: 2
                    color: Theme.text; border.color: panel.accent
                }
            }
            // 拖动只预览步数，松开时重建一次场面。
            function commitPosition() {
                const step = Math.round(value)
                if(step !== panel.session.replayPosition) panel.session.seekReplay(step)
            }
            onPressedChanged: {
                if(!pressed) commitPosition()
                else if(panel.playing) panel.session.playReplay(false)
            }
            onMoved: if(!pressed) commitPosition()
        }
        Item { Layout.preferredHeight:5;Layout.fillHeight:true }
        RowLayout {
            Layout.fillWidth:true;Layout.preferredHeight:54;Layout.fillHeight:false
            Layout.leftMargin:-5; Layout.rightMargin:-5
            spacing:0
            PlayerAction {
                objectName:"replayPreviousTurn";text:"上一回合";symbol:"turn-prev"
                transport:true;turn:true;artSize:20;Layout.preferredWidth:54;Layout.fillWidth:false
                enabled:panel.session.info.turn>1
                onClicked:panel.session.seekReplayTurn(panel.session.info.turn-1)
            }
            PlayerAction {
                objectName:"replayPrevious";text:"上一步";symbol:"previous";artSize:23
                transport:true;enabled:panel.session.replayPosition>1
                onClicked:panel.session.seekReplay(panel.session.replayPosition-1)
            }
            PlayerAction {
                objectName:"replayPlay"
                text:panel.playing?"暂停":panel.atEnd?"重新播放":"播放"
                symbol:panel.playing?"pause":panel.atEnd?"reset":"play"
                Layout.preferredWidth:54;Layout.fillWidth:false
                transport:true;main:true;artSize:22
                onClicked:panel.session.playReplay(!panel.playing)
            }
            PlayerAction {
                objectName:"replayNext";text:"下一步";symbol:"next";artSize:23
                transport:true;enabled:panel.session.replayPosition<panel.session.replayLength
                onClicked:{panel.session.playReplay(false);panel.session.stepReplay()}
            }
            PlayerAction {
                objectName:"replayNextTurn";text:"下一回合";symbol:"turn-next"
                transport:true;turn:true;artSize:20;Layout.preferredWidth:54;Layout.fillWidth:false
                enabled:panel.session.info.turn<panel.session.replayTurnCount
                onClicked:panel.session.seekReplayTurn(panel.session.info.turn+1)
            }
        }
        Item { Layout.fillHeight:true;Layout.preferredHeight:10 }
        TabBar {
            id:speed;objectName:"replaySpeed"
            Accessible.name:"播放倍速"
            Layout.fillWidth:true;Layout.preferredHeight:32;Layout.fillHeight:false
            readonly property var rates:[0.5,1,1.5,2,4]
            readonly property string currentText:currentItem?currentItem.text:""
            currentIndex:rates.indexOf(panel.session.replaySpeed)
            onCurrentIndexChanged:if(visible && currentIndex>=0 && rates[currentIndex]!==panel.session.replaySpeed)panel.session.replaySpeed=rates[currentIndex]
            padding:3;spacing:2
            background:Rectangle{radius:9;color:"#79051023"}
            Repeater{
                model:speed.rates
                TabButton{
                    id:rate;required property real modelData
                    objectName:"replayRate-"+modelData;text:modelData+"×"
                    height:speed.availableHeight
                    background:Rectangle{
                        color:rate.checked?Qt.alpha(panel.accent,0.18):rate.hovered?"#18bce5ff":"transparent";radius:6
                        border.color:rate.checked?Qt.alpha(panel.accent,0.25):"transparent"
                    }
                    contentItem:Text{text:rate.text;font.pixelSize:panel.narrow?13:14;font.bold:rate.checked;color:rate.checked?panel.cool:panel.mist;horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter}
                }
            }
        }
        Item { Layout.fillHeight:true;Layout.preferredHeight:10 }
        Rectangle {
            objectName:"videoExportArea"
            Layout.preferredHeight:82;Layout.fillWidth:true
            // 提示随悬停显示，不用弹窗遮住起止点或拦截下一次点击。
            Rectangle {
                visible: exportButton.visible && exportButton.hovered
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.top
                anchors.bottomMargin: 3
                width: exportHint.implicitWidth + 20
                height: exportHint.implicitHeight + 10
                color: "#10243a"
                border.color: "#526e92af"
                radius: 6
                Text {
                    id: exportHint
                    objectName: "exportHint"
                    anchors.centerIn: parent
                    text: exportButton.hint
                    font.pixelSize: 13
                    color: panel.frost
                }
            }
            radius:10;color:"#111a2e";border.color:"#335683a4"
            gradient:Gradient{
                GradientStop{position:0;color:"#192e48"}
                GradientStop{position:1;color:"#151f38"}
            }
            ColumnLayout {
                visible:!panel.showingSaved
                anchors.fill:parent;anchors.margins:4;spacing:0
                RowLayout {
                    Layout.fillWidth:true;Layout.preferredHeight:35;Layout.fillHeight:false;spacing:1
                    Marker {
                        id:startMark;objectName:"clipStart";start:true;step:panel.firstStep
                        onClicked:{panel.firstStep=panel.session.replayPosition;if(panel.endStep<panel.firstStep)panel.lastStep=0}
                    }
                    Item {
                        Layout.fillWidth:true;Layout.fillHeight:true
                        Rectangle{
                            anchors.verticalCenter:parent.verticalCenter
                            width:parent.width/2-13;height:panel.dividerHeight
                            gradient:Gradient{orientation:Gradient.Horizontal;GradientStop{position:0;color:"transparent"}GradientStop{position:1;color:"#657b9dbd"}}
                        }
                        PlayerIcon{shape:"trim";ink:panel.clipped?Theme.gold:panel.mist;size:16}
                        Rectangle{
                            anchors.verticalCenter:parent.verticalCenter;anchors.right:parent.right
                            width:parent.width/2-13;height:panel.dividerHeight
                            gradient:Gradient{orientation:Gradient.Horizontal;GradientStop{position:0;color:"#657b9dbd"}GradientStop{position:1;color:"transparent"}}
                        }
                    }
                    Marker {
                        id:endMark;objectName:"clipEnd";start:false;step:panel.endStep
                        onClicked:{panel.lastStep=panel.session.replayPosition;if(panel.firstStep>panel.lastStep)panel.firstStep=1}
                    }
                }
                Rectangle{Layout.fillWidth:true;Layout.preferredHeight:panel.dividerHeight;Layout.leftMargin:8;Layout.rightMargin:8;color:"#306f91ae"}
                RowLayout{
                    Layout.fillWidth:true;Layout.fillHeight:true;Layout.preferredHeight:38;spacing:0
                    PlayerAction {
                        id: exportButton
                        objectName:"exportVideo"
                        visible:!panel.exporting
                        text:"导出为视频";symbol:"export";artSize:17;tone:panel.cool
                        readonly property string hint: "可在上方选择导出片段"
                        Accessible.description: hint
                        onClicked: {
                            if (!panel.exporter) return
                            const chat=panel.availableChat && withChat.checked
                            panel.exporter.start(panel.firstStep,panel.endStep,panel.session.replaySpeed,chat,
                                panel.scoreboard?.portraits() || [],chat ? panel.chatPanel?.observerPortraits() || {} : {},true)
                        }
                    }
                    Rectangle{visible:videoFolder.visible;Layout.preferredWidth:panel.dividerHeight;Layout.preferredHeight:16;color:"#426e92af"}
                    IconAction {
                        id:videoFolder;objectName:"openVideoFolder"
                        visible:panel.hasVideo && !panel.exporting
                        Layout.preferredWidth:panel.narrow?30:37;Layout.fillHeight:true
                        text:"打开视频目录";symbol:"folder";iconSize:18;idleInk:panel.cool
                        onClicked:Qt.openUrlExternally(panel.exporter.folder)
                    }
                    Rectangle{visible:!panel.exporting;Layout.preferredWidth:panel.dividerHeight;Layout.preferredHeight:16;color:"#426e92af"}
                    AbstractButton{
                        id:withChat;objectName:"videoWithChat";text:"附带聊天"
                        checkable:true;hoverEnabled:true;enabled:panel.availableChat
                        visible:!panel.exporting;opacity:enabled?1:0.38
                        Layout.fillWidth:true;Layout.preferredWidth:1;Layout.minimumWidth:0;Layout.fillHeight:true
                        background:Rectangle{radius:6;color:withChat.hovered?"#1773ebff":"transparent"}
                        contentItem:Item{
                            Row {
                                anchors.centerIn:parent;spacing:panel.narrow?5:9
                                Text{text:withChat.text;anchors.verticalCenter:parent.verticalCenter;font.pixelSize:panel.narrow?13:14;color:panel.frost}
                                Rectangle{
                                    anchors.verticalCenter:parent.verticalCenter
                                    width:28;height:16;radius:8
                                    color:withChat.checked?panel.accent:"#435670"
                                    Rectangle{y:3;x:withChat.checked?15:3;width:10;height:10;radius:5;color:withChat.checked?"#10243a":Theme.text;Behavior on x{NumberAnimation{duration:100}}}
                                }
                            }
                        }
                    }
                    Item {
                        visible:panel.exporting;Layout.fillHeight:true;Layout.fillWidth:true;Layout.leftMargin:10
                        Text {
                            objectName:"exportProgress"
                            text:panel.loadingPortraits ? "正在加载头像" : panel.exporting ? "正在导出  "+panel.exporter.progress+"%" : ""
                            color:panel.cool;font.pixelSize:13;y:panel.loadingPortraits?(parent.height-height)/2:5
                        }
                        Rectangle{visible:!panel.loadingPortraits;y:27;height:3;radius:2;width:parent.width;color:"#526884";Rectangle{height:3;radius:2;width:panel.exporting?parent.width*panel.exporter.progress/100:0;color:panel.accent}}
                    }
                    UiButton {objectName:"cancelVideoExport";visible:panel.exporting;text:"取消导出";onClicked:panel.exporter.cancel()}
                }
            }
            // 只替换这两行的内容，保留选段和聊天开关的状态。
            Item {
                objectName:"videoSaved"
                anchors.fill:parent
                visible:panel.showingSaved
                Row {
                    x:12;y:6;height:32;spacing:6
                    ControlIcon {
                        anchors.verticalCenter:parent.verticalCenter
                        width:18;height:18;kind:"confirm";ink:panel.cool
                    }
                    Text {
                        anchors.verticalCenter:parent.verticalCenter
                        text:"视频已保存";color:Theme.text;font.pixelSize:16;font.weight:Font.DemiBold
                    }
                }
                IconAction {
                    objectName:"dismissVideoSaved"
                    anchors.right:parent.right;anchors.rightMargin:4;y:4
                    symbol:"close";text:"关闭";iconSize:16
                    onClicked:panel.showingSaved=false
                }
                RowLayout {
                    anchors.left:parent.left;anchors.right:parent.right
                    anchors.leftMargin:13;anchors.rightMargin:7;y:40;height:34;spacing:8
                    Text {
                        Layout.fillWidth:true;Layout.minimumWidth:0
                        text:panel.savedPath.split(/[\\/]/).slice(-3,-1).join(" / ")
                        textFormat:Text.PlainText;elide:Text.ElideLeft
                        color:panel.frost;font.pixelSize:panel.narrow?12:13
                        HoverHandler {id:pathHover}
                        ToolTip.visible:pathHover.hovered;ToolTip.text:panel.savedPath;ToolTip.delay:250
                    }
                    IconAction {
                        objectName:"revealVideo"
                        symbol:"folder";text:"打开位置";hint:panel.savedPath
                        caption:true;compactCaption:true;iconSize:16
                        idleInk:panel.cool
                        onClicked:panel.exporter.revealVideo()
                    }
                }
            }
        }
        Item {Layout.fillHeight:true;Layout.preferredHeight:5}
        Label {
            Layout.fillWidth:true;visible:!!panel.engine?.error
            text:panel.engine?.error||"";color:Theme.error;wrapMode:Text.Wrap
        }
        RowLayout {
            objectName:"playerActions";Layout.fillWidth:true;Layout.preferredHeight:35;Layout.fillHeight:false
            Layout.leftMargin:-6;Layout.rightMargin:-6;spacing:0
            PlayerAction{
                id:take;objectName:"replayTakeover";text:panel.engine?.busy?"接管中":"接管";symbol:"take";artSize:19
                visible:!!panel.engine;enabled:!!panel.engine?.canTakeOverReplay
                onClicked:panel.engine.takeOverReplay()
            }
            Rectangle{visible:take.visible;Layout.preferredWidth:panel.dividerHeight;Layout.preferredHeight:13;color:"#406887ab"}
            PlayerAction{
                objectName:"replaySwap";text:"视角";symbol:"swap"
                Accessible.name:"切换视角"
                ToolTip.text:"切换视角";ToolTip.visible:hovered
                onClicked:panel.session.swapReplayView()
            }
            Rectangle{Layout.preferredWidth:panel.dividerHeight;Layout.preferredHeight:13;color:"#406887ab"}
            PlayerAction{objectName:"replayExit";text:"退出";symbol:"exit";onClicked:if(panel.engine?.busy)panel.engine.cancel();else panel.session.leave()}
        }
    }
}
