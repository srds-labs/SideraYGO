import "Theme.js" as Theme
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

FocusScope {
    id: dialog
    objectName: "deckEditorDialog"
    property var editor: client.deckEditor
    property var session: client.session
    property var matches: []
    property var preview: ({})
    onPreviewChanged: if(preview.code)client.inspectCode(preview.code)
    property var files: []
    property string listedFile: ""
    property var pendingAction: null
    property Item searchHost: null
    property Item libraryHost: null
    component LimitMarker: Rectangle {
        property int limit: 3
        visible: limit<3; width: 21; height: 21; radius: 5
        color: limit===0 ? Theme.error : Theme.gold
        border.color: Theme.input; border.width: 1
        Text { anchors.centerIn: parent; text: parent.limit===0 ? "⊘" : String(parent.limit); color: Theme.primaryInk; font.pixelSize: 13; font.bold: true }
    }
    property string title: editor.title + (editor.dirty ? " *" : "")
    readonly property bool opened: visible
    property alias contentItem: editorContent
    signal closed()
    visible:false;z:30
    width: parent.width; height: parent.height
    property bool fromProjection:false
    property real reveal:1
    property real sourceScale:1
    property point sourceOffset:Qt.point(0,0)
    transformOrigin:Item.TopLeft
    scale:fromProjection?sourceScale+(1-sourceScale)*reveal:1
    x:fromProjection?sourceOffset.x*(1-reveal):0
    y:fromProjection?sourceOffset.y*(1-reveal):0
    opacity:fromProjection?reveal:1
    enabled:!projectionExpand.running && !projectionCollapse.running
    function open(){projectionCollapse.stop();projectionExpand.stop();fromProjection=false;reveal=1;visible=true;forceActiveFocus()}
    function openFrom(source){
        if(visible)return
        const center=source.mapToItem(parent,source.width/2,source.height/2)
        sourceScale=Math.min(source.width/width,source.height/height)
        sourceOffset=Qt.point(center.x-width*sourceScale/2,center.y-height*sourceScale/2)
        fromProjection=true;reveal=0;visible=true;forceActiveFocus();projectionExpand.start()
    }
    function close(){
        if(fromProjection && visible){projectionExpand.stop();projectionCollapse.start()}
        else visible=false
    }
    NumberAnimation {id:projectionExpand;target:dialog;property:"reveal";to:1;duration:280;easing.type:Easing.OutCubic}
    NumberAnimation {id:projectionCollapse;target:dialog;property:"reveal";to:0;duration:200;easing.type:Easing.InCubic;onFinished:{dialog.visible=false;dialog.fromProjection=false;dialog.reveal=1}}
    Rectangle {anchors.fill:parent;color:Theme.panelRaised;radius:8;border.color:Theme.border}
    Rectangle {
        width:parent.width;height:44;color:Theme.header;radius:8
        Rectangle {x:16;y:14;width:3;height:17;radius:1;color:Theme.own}
        Label {x:30;y:12;width:parent.width-45;text:dialog.title;color:Theme.text;elide:Text.ElideRight;font.pixelSize:15}
    }
    function refreshSearch() {
        const filters={type:typeFilter.currentValue || 0,attribute:attributeFilter.currentValue || 0,race:raceFilter.currentValue || 0,level:levelFilter.value,scale:scaleFilter.value,effects:effects.checked}
        for(const pair of [["attackMin",attackMin],["attackMax",attackMax],["defenseMin",defenseMin],["defenseMax",defenseMax]]) {
            const text=pair[1].text.trim()
            if(text==="?")filters[pair[0].startsWith("attack")?"attackUnknown":"defenseUnknown"]=true
            else if(text.length && pair[1].acceptableInput)filters[pair[0]]=Number(text)
        }
        matches=client.deckSearch(query.text,filters)
    }
    function syncDeckSelection() {
        deckList.currentIndex=files.findIndex(d=>String(d.file)===String(editor.file))
        listedFile=String(editor.file)+":"+String(editor.fileTimes.modifiedAt || 0)
    }
    Connections {
        target: dialog.editor
        function onChanged() {
            const key=String(dialog.editor.file)+":"+String(dialog.editor.fileTimes.modifiedAt || 0)
            if(dialog.visible && !dialog.editor.siding && key!==dialog.listedFile){dialog.files=client.deckFiles();dialog.syncDeckSelection()}
        }
    }
    function withSavedDraft(action) {
        if(editor.dirty && !editor.siding) {pendingAction=action;discardDialog.open()}
        else action()
    }
    onVisibleChanged: {
        if(!visible){closed();return}
        files=client.deckFiles();syncDeckSelection();refreshSearch()
        preview=editor.sections[0].cards[0] || matches[0] || ({})
    }
    Connections {
        target: dialog.session
        function onSideStarted() {dialog.open()}
        function onChanged() {if(dialog.visible && dialog.session.inDuel)dialog.close()}
    }
    ColumnLayout {
        id: editorContent
        anchors.fill: parent; anchors.margins:16;anchors.topMargin:56;spacing:8
        ColumnLayout {
            id: libraryControls; parent: dialog.libraryHost || dialog.contentItem
            visible: dialog.visible && !dialog.editor.siding
            anchors.fill: dialog.libraryHost ? parent : undefined
            spacing:12
        ColumnLayout {
            Layout.fillWidth: true
            ComboBox { id: deckList; objectName: "editorDeckList"; Layout.fillWidth: true; model: dialog.files; textRole: "displayName"; displayText: dialog.editor.title+"  ·  "+(dialog.editor.fileTimes.modified || "未保存")
                popup.width: Math.min(420,dialog.width)
                delegate: ItemDelegate {
                    required property var modelData
                    required property int index
                    objectName: "deckChoice-"+index
                    width: deckList.popup.width; height: 48
                    highlighted: deckList.highlightedIndex===index
                    contentItem: Column {
                        spacing: 3
                        Text {width:parent.width;text:modelData.name;color:Theme.text;elide:Text.ElideRight;font.pixelSize:13}
                        Text {text:modelData.modified;color:Theme.muted;font.pixelSize:11}
                    }
                }
                onActivated: {const file=dialog.files[currentIndex].file;dialog.withSavedDraft(()=>dialog.editor.open(file))}
            }
            Flow { Layout.fillWidth:true;spacing:5
            UiButton { text: "打开…"; onClicked: dialog.withSavedDraft(()=>openFile.open()) }
            UiButton { text: "新建"; onClicked: dialog.withSavedDraft(()=>dialog.editor.clear()) }
            UiButton { objectName: "saveDeckButton"; text: "保存"; onClicked: {if(String(dialog.editor.file).length)dialog.editor.save(dialog.editor.file);else saveFile.open()} }
            UiButton { text: "另存为…"; onClicked: saveFile.open() }
            }
        }
        Label {
            visible: !dialog.editor.siding && !!dialog.editor.fileTimes.modified
            Layout.fillWidth:true; font.pixelSize:11; color:Theme.muted; wrapMode:Text.Wrap
            text: (dialog.editor.fileTimes.created ? "创建 "+dialog.editor.fileTimes.created+"\n" : "")+"修改 "+(dialog.editor.fileTimes.modified || "")
        }
        ColumnLayout {
            Layout.fillWidth: true
            Label { text: "禁限表"; color: Theme.secondary }
            ComboBox {
                objectName: "editorBanlist"; Layout.fillWidth: true; model: dialog.editor.banlists; textRole: "name"
                currentIndex: dialog.editor.banlistIndex; onActivated: dialog.editor.banlistIndex=currentIndex
            }

        }
            Item {Layout.fillHeight:true}
        }
        Label {
            Layout.fillWidth: true; visible: dialog.editor.siding && (dialog.session.sideSubmitted || !!dialog.editor.sideHint)
            text: dialog.session.sideSubmitted ? dialog.session.status : dialog.editor.sideHint
            color: dialog.editor.sideValid ? Theme.selected : Theme.error; wrapMode: Text.Wrap
        }
        RowLayout {
            id: editorBody; Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumHeight: 0; spacing: 12
            ColumnLayout {
                id: deckAreas; Layout.fillWidth: true; Layout.minimumWidth: 300; Layout.preferredWidth: 600; Layout.fillHeight: true; Layout.minimumHeight: 0; spacing: 8
                readonly property int mainRows: Math.max(1,Math.min(6,Math.ceil(dialog.editor.sections[0].cards.length/10)))
                readonly property real cardWidth: Math.max(10,Math.min((width-16)/10-3,((height-132)/(mainRows+2)-4)*177/254))
                enabled: !dialog.session.sideSubmitted
                Repeater {
                    model: dialog.editor.sections
                    delegate: Rectangle {
                        id: section
                        required property var modelData
                        required property int index
                        readonly property int zoneIndex: index
                        readonly property int columns: index===0 ? 10 : 15
                        readonly property int rows: index===0 ? deckAreas.mainRows : 1
                        readonly property real tileWidth: deckAreas.cardWidth
                        Layout.fillWidth: true
                        Layout.preferredHeight: rows*(tileWidth*254/177+4)+40
                        Layout.minimumHeight: Layout.preferredHeight; Layout.maximumHeight: Layout.preferredHeight
                        color: drop.containsDrag ? "#3b5750" : Theme.panel; radius: 6; border.color: Theme.border
                        Rectangle { x: 1; y: 1; width: parent.width-2; height: 27; radius: 5; color: Theme.header }
                        Label { x: 8; y: 6; text: section.modelData.name; color: Theme.text; font.bold: true }
                        MetricBadge {
                            anchors.right: parent.right; anchors.rightMargin: 8; y: 4
                            text: String(section.modelData.cards.length); textSize: 13; verticalPadding: 1
                            ink: section.zoneIndex===1 ? Theme.gold : Theme.own
                        }
                        GridView {
                            id: cards; objectName: "editorZone-"+section.zoneIndex
                            anchors.fill: parent; anchors.margins: 8; anchors.topMargin: 32
                            clip: true; cellWidth: width/section.columns; cellHeight: section.tileWidth*254/177+4
                            model: section.modelData.cards
                            ScrollBar.vertical: ScrollBar {}
                            delegate: Item {
                                id: deckCard
                                required property var modelData
                                required property int index
                                width: cards.cellWidth; height: cards.cellHeight
                                Item {
                                    id: proxy; x: section.columns===15 ? -(section.tileWidth-cards.cellWidth)*deckCard.index/14 : 0; width: section.tileWidth; height: width*254/177
                                    z: 1000
                                    property int fromZone: section.zoneIndex
                                    property int fromIndex: deckCard.index
                                    property int code: deckCard.modelData.code
                                    Drag.active: mouse.drag.active; Drag.source: proxy; Drag.keys: ["deckCard"]
                                    Drag.hotSpot.x: width/2; Drag.hotSpot.y: height/2
                                    states: State { when: mouse.drag.active; ParentChange { target: proxy; parent: dialog.contentItem } }
                                    CardTile { anchors.fill: parent; compact: true; cardData: deckCard.modelData }
                                    LimitMarker { objectName: "deckLimit-"+section.zoneIndex+"-"+deckCard.index; x: 1; y: 1; limit: deckCard.modelData.limit }
                                }
                                MouseArea {
                                    id: mouse; objectName: "editorCardMouse-"+section.zoneIndex+"-"+deckCard.index; preventStealing: true; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton|Qt.RightButton
                                    z: 1001
                                    drag.target: proxy
                                    onEntered: dialog.preview=deckCard.modelData
                                    onReleased: {if(drag.active)proxy.Drag.drop();proxy.x=section.columns===15 ? -(section.tileWidth-cards.cellWidth)*deckCard.index/14 : 0;proxy.y=0}
                                    onClicked: event=>{
                                        dialog.preview=deckCard.modelData
                                        if(event.button===Qt.RightButton) {
                                            if(dialog.editor.siding)dialog.editor.move(section.zoneIndex,deckCard.index,section.zoneIndex===2 ? ((Number(deckCard.modelData.type)&(0x40|0x2000|0x800000|0x4000000))?1:0) : 2)
                                            else dialog.editor.remove(section.zoneIndex,deckCard.index)
                                        }
                                    }
                                }
                            }
                        }
                        DropArea {
                            id: drop; objectName: "editorDrop-"+section.zoneIndex; anchors.fill: parent; keys: ["deckCard","searchCard"]
                            onDropped: event=>{
                                if(dialog.session.sideSubmitted)return
                                const source=event.source
                                // 延后修改模型，避免在正在处理拖放的委托中销毁它自身。
                                const from=source.fromZone,at=source.fromIndex,code=source.code,to=section.zoneIndex
                                Qt.callLater(()=>{if(from>=0)dialog.editor.move(from,at,to);else dialog.editor.add(code,to)})
                                event.acceptProposedAction()
                            }
                        }
                    }
                }
            }
            ColumnLayout {
                id: searchPane; parent: dialog.searchHost || editorBody
                visible: dialog.visible && !dialog.editor.siding
                anchors.fill: dialog.searchHost ? parent : undefined
                Layout.preferredWidth: Math.max(195,dialog.width*0.26); Layout.maximumWidth: Layout.preferredWidth; Layout.fillHeight: true
                TextField { id: query; objectName: "deckSearchInput"; Layout.fillWidth: true; placeholderText: "卡名或卡号"; onTextChanged: searchDelay.restart() }
                ComboBox {
                    id: typeFilter; Layout.fillWidth: true; textRole: "name"; valueRole: "value"
                    model: [{name:"所有卡片",value:0},{name:"怪兽",value:1},{name:"魔法",value:2},{name:"陷阱",value:4},{name:"通常怪兽",value:0x10},{name:"效果怪兽",value:0x20},{name:"融合",value:0x40},{name:"仪式",value:0x80},{name:"同调",value:0x2000},{name:"超量",value:0x800000},{name:"灵摆",value:0x1000000},{name:"连接",value:0x4000000}]
                    onActivated: dialog.refreshSearch()
                }
                RowLayout {
                    Layout.fillWidth: true
                    ComboBox { id: attributeFilter; Layout.fillWidth: true; model: client.declarationFlags(false); textRole:"name"; valueRole:"value"; onActivated: dialog.refreshSearch() }
                    ComboBox { id: raceFilter; Layout.fillWidth: true; model: client.declarationFlags(true); textRole:"name"; valueRole:"value"; onActivated: dialog.refreshSearch() }
                }
                RowLayout {
                    Label { text: "等级／阶级" }
                    SpinBox { id: levelFilter; from:-1; to:99; value:-1; textFromValue:(value)=>value<0?"全部":String(value); onValueModified: dialog.refreshSearch() }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Label { text: "ATK"; Layout.preferredWidth: 32 }
                    TextField { id: attackMin; objectName: "attackMinFilter"; Layout.fillWidth: true; Layout.preferredWidth: 65; placeholderText: "下限"; validator: RegularExpressionValidator {regularExpression: /\?|\d{0,7}/} onTextChanged: searchDelay.restart() }
                    Label { text: "—" }
                    TextField { id: attackMax; Layout.fillWidth: true; Layout.preferredWidth: 65; placeholderText: "上限"; validator: RegularExpressionValidator {regularExpression: /\?|\d{0,7}/} onTextChanged: searchDelay.restart() }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Label { text: "DEF"; Layout.preferredWidth: 32 }
                    TextField { id: defenseMin; Layout.fillWidth: true; Layout.preferredWidth: 65; placeholderText: "下限"; validator: RegularExpressionValidator {regularExpression: /\?|\d{0,7}/} onTextChanged: searchDelay.restart() }
                    Label { text: "—" }
                    TextField { id: defenseMax; Layout.fillWidth: true; Layout.preferredWidth: 65; placeholderText: "上限"; validator: RegularExpressionValidator {regularExpression: /\?|\d{0,7}/} onTextChanged: searchDelay.restart() }
                }
                RowLayout {
                    Label { text: "灵摆刻度" }
                    SpinBox { id: scaleFilter; from:-1; to:255; value:-1; textFromValue:(value)=>value<0?"全部":String(value); onValueModified: dialog.refreshSearch() }
                }
                CheckBox {id: effects; text:"同时搜索效果文本"; onToggled: dialog.refreshSearch()}
                ListView {
                    objectName: "deckSearchResults"
                    Layout.fillWidth:true;Layout.fillHeight:true;clip:true;model:dialog.matches;spacing:4
                    ScrollBar.vertical: ScrollBar {}
                    delegate: Rectangle {
                        id: result;required property var modelData
                        width:ListView.view.width;height:86;color:Theme.panelRaised;radius:5
                        Item {
                            id: searchProxy; width:54;height:78;x:4;y:4
                            z: 1000
                            property int fromZone:-1
                            property int fromIndex:-1
                            property int code:result.modelData.code
                            Drag.active: searchMouse.drag.active;Drag.source:searchProxy;Drag.keys:["searchCard"]
                            Drag.hotSpot.x:width/2;Drag.hotSpot.y:height/2
                            states: State { when: searchMouse.drag.active; ParentChange { target: searchProxy; parent: dialog.contentItem } }
                            Image {anchors.fill:parent;source:result.modelData.image;fillMode:Image.PreserveAspectFit;asynchronous:true}
                            LimitMarker { objectName: "searchLimit-"+result.modelData.code; limit: {const selected=dialog.editor.banlistIndex; return dialog.editor.cardLimit(result.modelData.code)} }
                        }
                        Text {x:66;y:8;width:parent.width-74;text:result.modelData.name+"\n"+result.modelData.typeLabel+"\n"+result.modelData.stats;color:Theme.text;font.pixelSize:12;wrapMode:Text.Wrap}
                        MouseArea {
                            id:searchMouse;anchors.fill:parent;hoverEnabled:true;acceptedButtons:Qt.LeftButton|Qt.RightButton;drag.target:searchProxy
                            onEntered:dialog.preview=result.modelData
                            onReleased:{if(drag.active)searchProxy.Drag.drop();searchProxy.x=4;searchProxy.y=4}
                            onClicked:event=>dialog.editor.add(result.modelData.code,event.button===Qt.RightButton?2:-1)
                        }
                    }
                }
                Label {text:dialog.matches.length+" 个结果（最多显示 200 个）";color:Theme.muted;font.pixelSize:12}
            }
        }
        Label {visible:!!dialog.editor.error || !!dialog.session.error;text:dialog.editor.error || dialog.session.error;Layout.fillWidth:true;wrapMode:Text.Wrap;color:Theme.error}
        RowLayout {
            UiButton {text:"排序";enabled:!dialog.session.sideSubmitted;onClicked:dialog.editor.sort()}
            UiButton {text:"恢复换备前";visible:dialog.editor.siding;enabled:!dialog.session.sideSubmitted;onClicked:dialog.editor.resetSide()}
            Item {Layout.fillWidth:true}
            UiButton {primary:true;objectName:"submitSideButton";text:dialog.session.sideSubmitted?"等待确认…":"换备完成";visible:dialog.editor.siding;enabled:dialog.editor.sideValid && !dialog.session.sideSubmitted;onClicked:dialog.session.submitDeckData(dialog.editor.data)}
            UiButton {text:"使用此卡组";visible:!dialog.editor.siding && dialog.session.joined && !dialog.session.inDuel && !dialog.session.observer;enabled:!dialog.session.ready;onClicked:if(dialog.session.submitDeckData(dialog.editor.data))dialog.close()}
            UiButton {text:dialog.editor.siding?"查看场地":"关闭";onClicked:dialog.close()}
        }
    }
    Timer {id:searchDelay;interval:180;onTriggered:dialog.refreshSearch()}
    FileDialog {id:openFile;title:"打开卡组";nameFilters:["YGOPro 卡组 (*.ydk)"];onAccepted:dialog.editor.open(selectedFile)}
    FileDialog {id:saveFile;title:"保存卡组";currentFolder:client.deckDirectory;fileMode:FileDialog.SaveFile;defaultSuffix:"ydk";nameFilters:["YGOPro 卡组 (*.ydk)"];onAccepted:{if(dialog.editor.save(selectedFile))dialog.files=client.deckFiles()}}
    AnimatedDialog {
        id:discardDialog;anchors.centerIn:parent;width:340;modal:true;title:"当前卡组尚未保存"
        ColumnLayout {
            Label {text:"继续会放弃当前编辑内容。"}
            RowLayout {
                UiButton {text:"返回编辑";onClicked:discardDialog.close()}
                UiButton {text:"放弃并继续";onClicked:{discardDialog.close();if(dialog.pendingAction)dialog.pendingAction()}}
            }
        }
    }
}
