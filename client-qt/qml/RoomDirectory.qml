import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme

Rectangle {
    id: root
    objectName: "roomDirectory"
    required property string host
    required property string port
    required property string parameter
    required property point presentationCenter
    signal picked(string host, string port, string parameter)
    signal edited()
    property var presets: [{name:"萌卡联机",host:"mygo.superpre.pro",port:888}]
    property var rooms: []
    property int pickedIndex: -1
    function matches(r) {
        return r && host.trim()===r.host && Number(port)===r.port && parameter===(r.parameter||"")
    }
    readonly property int savedIndex: matches(rooms[pickedIndex]) ? pickedIndex : rooms.findIndex(matches)
    // 无参收藏和预设可能使用同一地址。星标按内容匹配，高亮保留玩家点中的行。
    readonly property int selectedIndex: pickedIndex<0 && !parameter ? -1 : savedIndex
    property bool concealed: false
    property bool readable: true
    readonly property bool hasParameters: rooms.some(r=>!!r.parameter)
    readonly property bool compact: presets.length+rooms.length<=4
    color: "#44020b21"
    function reload() {
        const data=client.roomBookmarks()
        readable=!!data.rooms
        pickedIndex=-1
        rooms=data.rooms || []
        search.text=""
        list.positionViewAtBeginning()
    }
    function closeEditor() {editor.close()}
    function groups() {
        const map=new Map(), q=search.text.trim().toLowerCase()
        function add(r,index) {
            const address=r.host+":"+r.port
            let g=map.get(address)
            if(!g) {
                g={host:r.host,port:r.port,address:address,name:"",index:-1,children:[]}
                map.set(address,g)
            }
            if(index<0)g.name=r.name
            else g.children.push({entry:r,index:index})
        }
        for(const r of presets)add(r,-1)
        rooms.forEach(add)
        const out=[]
        for(const g of map.values()) {
            // 自建服务器的第一条无参收藏可直接作为分组标题。
            if(!g.name) {
                const head=g.children.find(c=>!c.entry.parameter)
                if(head){g.name=head.entry.name;g.index=head.index}
            }
            const all=(g.name+" "+g.address).toLowerCase().includes(q)
            const children=g.children.filter(c=>c.index!==g.index && (all ||
                (c.entry.name+" "+(concealed?"":c.entry.parameter||"")).toLowerCase().includes(q)))
            if(!all && !children.length)continue
            out.push({server:true,name:g.name,host:g.host,port:g.port,address:g.address,index:g.index})
            for(const c of children)out.push({server:false,name:c.entry.name,host:g.host,port:g.port,
                    address:g.address,index:c.index,parameter:c.entry.parameter||""})
        }
        return out
    }
    function edit(index) {
        const r=index<0?{name:"",host:host,port:port,parameter:parameter}:rooms[index]
        editor.index=index
        mark.text=r.name
        address.text=r.host
        number.text=String(r.port)
        value.text=r.parameter || ""
        keep.checked=index>=0 && !!r.parameter
        editor.hidden=concealed
        editor.error=""
        editor.open()
    }
    function store(remove) {
        const next=rooms.slice()
        if(remove)next.splice(editor.index,1)
        else {
            if(!address.text.trim() || !number.acceptableInput || Number(number.text)<1 || Number(number.text)>65535) {
                editor.error="请检查服务器和端口";return
            }
            if(keep.checked && !value.text) {editor.error="请填写入房参数";value.forceActiveFocus();return}
            const r={host:address.text.trim(),port:Number(number.text),name:mark.text.trim()||address.text.trim().slice(0,64)}
            if(keep.checked)r.parameter=value.text
            if(editor.index<0)next.push(r)
            else next[editor.index]=r
        }
        if(!client.saveRoomBookmarks(next)){editor.error="无法保存常用房间";return}
        search.text=""
        const editedCurrent=editor.index>=0 && editor.index===savedIndex
        const saved=editor.index<0?next.length-1:editor.index
        pickedIndex=remove?-1:saved
        rooms=next
        if(editedCurrent && !remove) {
            const row=next[saved]
            root.picked(row.host,String(row.port),row.parameter||"")
        }
        editor.close()
        root.edited()
        if(!remove)Qt.callLater(()=>{
            const i=list.model.findIndex(r=>r.index===saved)
            if(i>=0)list.positionViewAtIndex(i,ListView.Contain)
        })
    }
    RowLayout {
        x:23;y:13;width:parent.width-45;height:34;spacing:6
        Label {text:"服务器";font.pixelSize:17;font.bold:true;color:Theme.text}
        IconAction {
            objectName:"savedParameterVisibility";symbol:"view";visible:root.hasParameters
            text:root.concealed?"显示入房参数":"隐藏入房参数";checked:root.concealed
            onClicked:{root.concealed=!root.concealed;search.clear()}
        }
        Item {Layout.fillWidth:true}
        TextField {
            id:search;objectName:"roomSearch";placeholderText:"搜索";color:Theme.text
            placeholderTextColor:Theme.muted;leftPadding:30;font.pixelSize:14;selectByMouse:true
            Layout.preferredWidth:138;implicitHeight:32
            background:Rectangle {radius:16;color:Theme.input;border.color:search.activeFocus?Theme.own:Theme.border}
            ControlIcon {kind:"search";ink:Theme.muted;x:9;anchors.verticalCenter:parent.verticalCenter;width:16;height:16}
        }
    }
    ListView {
        id:list;objectName:"roomList";clip:true;boundsBehavior:Flickable.StopAtBounds
        x:17;y:56;width:parent.width-24;height:parent.height-y-12
        model:root.groups()
        ScrollBar.vertical:SideraScrollBar {}
        delegate:Item {
            id:row
            required property var modelData
            required property int index
            readonly property var dataRow:modelData
            readonly property bool server:dataRow.server
            readonly property bool current:root.selectedIndex>=0 ? dataRow.index===root.selectedIndex
                : server && root.host.trim()===dataRow.host && Number(root.port)===dataRow.port
            readonly property bool wrap:!!param.text && nameText.implicitWidth+param.implicitWidth+46>area.width
            width:list.width-10
            height:server?(root.compact?75:59):wrap?32+param.implicitHeight:40
            Rectangle {
                width:parent.width;height:1;visible:row.server && row.index>0 && !row.current;color:Theme.borderSoft
            }
            AbstractButton {
                id:area
                objectName:"roomRow"+row.index
                width:parent.width-(more.visible?32:0);height:parent.height;hoverEnabled:true
                Accessible.name:row.dataRow.name||row.dataRow.address
                ToolTip.visible:hovered && (nameText.truncated || hostText.truncated)
                ToolTip.text:(row.dataRow.name+" "+row.dataRow.address).trim()
                checked:row.current
                onClicked:{
                    root.pickedIndex=row.dataRow.index
                    root.picked(row.dataRow.host,String(row.dataRow.port),row.dataRow.parameter||"")
                }
                background:Rectangle {
                    radius:7;color:row.current?"#a826587b":area.hovered?"#254ea4db":"transparent"
                    Rectangle {visible:row.current;width:3;radius:2;height:parent.height-4;y:2;color:Theme.own}
                }
                Text {x:11;anchors.verticalCenter:parent.verticalCenter;text:row.server?"✦":"└";color:row.server?Theme.own:Theme.muted;font.pixelSize:row.server?19:13}
                Text {
                    id:nameText;x:row.server?37:31
                    y:row.server && hostText.visible?(parent.height-height-hostText.height-2)/2:row.wrap?4:(parent.height-height)/2
                    width:Math.max(0,parent.width-x-8-(row.wrap?0:param.width+6))
                    text:row.dataRow.name||row.dataRow.address;textFormat:Text.PlainText;elide:Text.ElideRight
                    font.pixelSize:row.server?18:16;font.bold:row.server;color:row.current?Theme.own:Theme.text
                }
                Text {
                    id:hostText;visible:row.server && !!row.dataRow.name
                    x:nameText.x;y:nameText.y+nameText.height+2;width:nameText.width
                    text:row.dataRow.address;textFormat:Text.PlainText;elide:Text.ElideRight
                    color:row.current?Theme.secondary:Theme.muted;font.family:"Segoe UI";font.pixelSize:15
                }
                Text {
                    id:param
                    text:row.dataRow.parameter?(root.concealed?"••••••":row.dataRow.parameter):""
                    textFormat:Text.PlainText;font.pixelSize:16;color:"#ffdc96";wrapMode:Text.WrapAnywhere
                    width:Math.min(implicitWidth,area.width-40);x:row.wrap?31:area.width-width-6
                    y:row.wrap?nameText.y+nameText.height+2:(parent.height-height)/2
                }
            }
            AbstractButton {
                id:more;visible:row.dataRow.index>=0;objectName:"roomEdit"+row.index
                width:32;height:parent.height;anchors.right:parent.right;hoverEnabled:true
                Accessible.name:"编辑常用房间";onClicked:root.edit(row.dataRow.index)
                contentItem:Text {text:"···";font.bold:true;color:more.hovered?"white":Theme.secondary;font.pixelSize:19;horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter}
            }
        }
        Label {visible:list.count===0;anchors.centerIn:parent;text:"没有匹配的房间";color:Theme.muted}
    }
    component Input: TextField {
        Layout.fillWidth:true;Layout.minimumWidth:0;implicitHeight:44;font.pixelSize:16
        color:Theme.text;placeholderTextColor:Theme.muted;selectByMouse:true;leftPadding:12
        background:Rectangle {radius:8;color:Theme.input;border.color:parent.activeFocus?Theme.own:Theme.border}
        onTextEdited:editor.error=""
        onAccepted:if(!inputMethodComposing)root.store(false)
    }
    AnimatedDialog {
        id:editor;objectName:"roomBookmarkEditor";parent:Overlay.overlay
        presentationCenter:root.presentationCenter
        modal:true;focus:true;width:500;height:fields.implicitHeight+header.implicitHeight+topPadding+bottomPadding
        property int index:-1
        property bool hidden:false
        property string error:""
        title:index<0?"存为常用":"编辑常用房间"
        onOpened:mark.forceActiveFocus()
        onClosed:value.clear()
        IconAction {parent:editor.header;anchors.right:parent.right;anchors.rightMargin:8;y:6;text:"关闭";symbol:"close";onClicked:editor.close()}
        ColumnLayout {
            id:fields;anchors.fill:parent;spacing:12
            Label {text:"备注名";color:Theme.secondary}
            Input {id:mark;objectName:"roomBookmarkName";maximumLength:64;placeholderText:"例如，周五双打"}
            RowLayout {
                Layout.fillWidth:true;spacing:14
                ColumnLayout {
                    Label {text:"服务器";color:Theme.secondary}
                    Input {id:address;objectName:"bookmarkAddress";maximumLength:255;Layout.preferredWidth:305;onTextEdited:{editor.error="";keep.checked=false}}
                }
                ColumnLayout {
                    Label {text:"端口";color:Theme.secondary}
                    Input {id:number;objectName:"bookmarkPort";Layout.preferredWidth:104;onTextEdited:{editor.error="";keep.checked=false}
                        validator:RegularExpressionValidator {regularExpression:/[0-9]{1,5}/}}
                }
            }
            OptionSwitch {id:keep;objectName:"rememberRoomParameter";text:"保存入房参数";flush:true;onToggled:editor.error=""}
            Input {
                id:value;objectName:"savedRoomParameter";visible:keep.checked;maximumLength:19;rightPadding:46
                echoMode:editor.hidden?TextInput.Password:TextInput.Normal;placeholderText:"房间名或密码"
                IconAction {anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter;text:editor.hidden?"显示":"隐藏";symbol:"view";onClicked:editor.hidden=!editor.hidden}
            }
            RowLayout {
                Layout.fillWidth:true
                IconAction {visible:editor.index>=0;objectName:"removeRoomBookmark";dangerous:true;caption:true;symbol:"delete";text:"移除";onClicked:root.store(true)}
                Label {Layout.fillWidth:true;wrapMode:Text.Wrap;text:editor.error;color:Theme.danger}
                UiButton {objectName:"saveRoomBookmark";text:"保存";primary:true;implicitWidth:110;implicitHeight:44;onClicked:root.store(false)}
            }
        }
    }
}
