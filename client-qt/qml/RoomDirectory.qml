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
    readonly property var defaults: [
        {id:"mygo",name:"萌卡超先行服",host:"mygo.superpre.pro",port:888},
        {id:"mygo-nc",group:"mygo",name:"不检查卡组",host:"mygo.superpre.pro",port:888,parameter:"M,NC"},
        {id:"mygo-ai",group:"mygo",name:"AI对局",host:"mygo.superpre.pro",port:888,parameter:"AI"},
        {id:"mygo-tag",group:"mygo",name:"双打",host:"mygo.superpre.pro",port:888,parameter:"T"},
        {id:"history",name:"编年史",host:"duel.link",port:2333},
        {id:"draft",name:"轮抽",host:"2pick.moecube.com",port:765}
    ]
    property var presets: defaults
    property var rooms: []
    readonly property var entries: presets.slice().concat(rooms.slice())
    readonly property bool canRestore: defaults.some(d=>!presets.some(p=>p.id===d.id))
    property string saveError:""
    property int pickedIndex: -1
    function matches(r) {
        return r && host.trim()===r.host && Number(port)===r.port && parameter===(r.parameter||"")
    }
    // 星标匹配完整目录，搜索只过滤视图。相同组合优先高亮点选的行。
    readonly property var rows: groups()
    readonly property var matchingRow: rows.find(r=>r.index===pickedIndex && matches(r)) || rows.find(matches)
    readonly property int savedIndex: matchingRow?.index ?? -1
    property bool concealed: false
    property bool readable: true
    readonly property bool hasParameters: rows.some(r=>!!r.parameter)
    readonly property bool compact: rows.reduce((height,r)=>height+(r.server?75:40),0)<=350
    color: "#44020b21"
    function reload() {
        const data=client.roomBookmarks()
        readable=!!data.rooms
        pickedIndex=-1
        presets=data.presets ?? defaults
        rooms=data.rooms || []
        saveError=""
        search.text=""
        list.positionViewAtBeginning()
    }
    function closeEditor() {editor.close()}
    function groups() {
        const map=new Map()
        entries.forEach((r,index)=>{
            const address=r.host+":"+r.port
            if(!map.has(address))map.set(address,[])
            map.get(address).push({name:r.name,host:r.host,port:r.port,address:address,
                                   index:index,parameter:r.parameter||""})
        })
        const out=[]
        for(const group of map.values()) {
            // 没有独立服务器收藏时，第一间房同时显示地址，避免产生不能移除的虚拟行。
            const head=group.find(r=>!r.parameter) || group[0]
            head.server=true
            out.push(head)
            for(const r of group)if(r!==head){r.server=false;out.push(r)}
        }
        return out
    }
    function filteredRows() {
        const q=search.text.trim().toLowerCase()
        if(!q)return rows
        const out=[]
        let server,wholeGroup=false
        for(const row of rows) {
            if(row.server) {
                server=row
                wholeGroup=(row.name+" "+row.address+" "+(concealed?"":row.parameter)).toLowerCase().includes(q)
                if(wholeGroup)out.push(server)
            } else if(wholeGroup || (row.name+" "+(concealed?"":row.parameter)).toLowerCase().includes(q)) {
                if(!wholeGroup && server) {out.push(server);server=null}
                out.push(row)
            }
        }
        return out
    }
    function restoreDefaults() {
        const next=defaults.map(d=>{
            const existing=presets.find(p=>p.id===d.id)
            if(existing)return existing
            const parentPreset=presets.find(p=>p.id===d.group)
            return parentPreset?Object.assign({},d,{host:parentPreset.host,port:parentPreset.port}):d
        })
        if(!client.saveRoomPresets(next)){saveError="无法恢复默认房间";return}
        const previous=matchingRow
        const wasEmpty=!rows.length
        reload()
        if(previous)pickedIndex=rows.find(r=>matches(r) && r.name===previous.name)?.index ?? -1
        if(wasEmpty && !host)root.picked(rows[0].host,String(rows[0].port),"")
        root.edited()
    }
    function edit(index) {
        const r=index<0?{name:"",host:host,port:port,parameter:parameter}:entries[index]
        editor.linked=index>=0 && index<presets.length ? presets.filter(p=>p.group===r.id).map(p=>p.name) : []
        editor.index=index
        mark.text=r.name
        address.text=r.host
        number.text=String(r.port)
        value.text=r.parameter || ""
        editor.hidden=concealed
        editor.error=""
        editor.open()
    }
    function store(remove) {
        const creating=editor.index<0
        const preset=!creating && editor.index<presets.length
        const before=entries[editor.index]
        const active=matchingRow
        let next=(preset?presets:rooms).slice()
        const index=creating?next.length:preset?editor.index:editor.index-presets.length
        if(remove) {
            if(creating)return
            next.splice(index,1)
            if(preset)next=next.filter(p=>p.group!==before.id)
        } else {
            if(!address.text.trim() || !number.acceptableInput || Number(number.text)<1 || Number(number.text)>65535) {
                editor.error="请检查服务器和端口";return
            }
            const r={host:address.text.trim(),port:Number(number.text),name:mark.text.trim()||address.text.trim().slice(0,64)}
            if(value.text.length)r.parameter=value.text
            if(preset) {
                // 修改过的子项成为独立条目，移除原服务器不会连带删除。
                r.id=before.id
                next=next.map(p=>p.group===before.id?Object.assign({},p,{host:r.host,port:r.port}):p)
            }
            next[index]=r
        }
        if(!(preset?client.saveRoomPresets(next):client.saveRoomBookmarks(next))) {
            editor.error="无法保存常用房间";return
        }
        const affected=active && (active.index===editor.index ||
            (preset && active.index<presets.length && entries[active.index].group===before.id))
        const previous=active?entries[active.index]:null
        search.clear()
        saveError=""
        if(preset)presets=next
        else rooms=next
        const saved=preset?index:presets.length+index
        if(remove && affected) {
            const first=rows.find(row=>!row.parameter)
            pickedIndex=first?.index ?? -1
            root.picked(first?.host||"",first?String(first.port):"","")
        } else if(!remove && (creating || affected)) {
            pickedIndex=affected && active.index!==editor.index ? active.index : saved
            const row=entries[pickedIndex]
            root.picked(row.host,String(row.port),row.parameter||"")
        } else pickedIndex=previous?entries.findIndex(r=>matches(r) && r.name===previous.name):-1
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
        IconAction {
            objectName:"restoreDefaultRooms";visible:root.canRestore;enabled:root.readable
            symbol:"undo";text:"恢复已移除的默认房间";onClicked:root.restoreDefaults()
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
        model:root.filteredRows()
        ScrollBar.vertical:SideraScrollBar {}
        delegate:Item {
            id:row
            required property var modelData
            required property int index
            readonly property var dataRow:modelData
            readonly property bool server:dataRow.server
            readonly property bool current:root.matchingRow ? dataRow.index===root.savedIndex && root.matches(dataRow)
                : server && root.host.trim()===dataRow.host && Number(root.port)===dataRow.port
            readonly property bool wrap:!!param.text && nameText.implicitWidth+param.implicitWidth+50>area.width
            width:list.width-10
            height:server?Math.max(root.compact?75:59,wrap?53+param.implicitHeight:0):wrap?32+param.implicitHeight:40
            Rectangle {
                width:parent.width;height:1;visible:row.server && row.index>0 && !row.current;color:Theme.borderSoft
            }
            HoverHandler { id:rowHover }
            Rectangle {
                objectName:"roomHighlight"+row.index
                anchors.fill:parent
                radius:7;color:row.current?"#a826587b":rowHover.hovered?"#254ea4db":"transparent"
                Rectangle {visible:row.current;width:3;radius:2;height:parent.height-4;y:2;color:Theme.own}
            }
            AbstractButton {
                id:area
                objectName:"roomRow"+row.index
                width:parent.width-more.width;height:parent.height;hoverEnabled:true
                Accessible.name:row.dataRow.name||row.dataRow.address
                ToolTip.visible:hovered && (nameText.truncated || hostText.truncated)
                ToolTip.text:(row.dataRow.name+" "+row.dataRow.address).trim()
                checked:row.current
                onClicked:{
                    root.pickedIndex=row.dataRow.index
                    root.picked(row.dataRow.host,String(row.dataRow.port),row.dataRow.parameter||"")
                }
                background:null
                Text {x:11;anchors.verticalCenter:parent.verticalCenter;text:row.server?"✦":"└";color:row.server?Theme.own:Theme.muted;font.pixelSize:row.server?19:13}
                Text {
                    id:nameText;x:row.server?37:31
                    y:row.wrap?4:row.server?(parent.height-height-hostText.height-2)/2:(parent.height-height)/2
                    width:Math.max(0,parent.width-x-8-(row.wrap?0:param.width+6))
                    text:row.dataRow.name||row.dataRow.address;textFormat:Text.PlainText;elide:Text.ElideRight
                    font.pixelSize:row.server?18:16;font.bold:row.server;color:row.current?Theme.own:Theme.text
                }
                Text {
                    id:hostText;visible:row.server && !!row.dataRow.name
                    x:nameText.x;y:nameText.y+nameText.height+2;width:parent.width-x-8
                    text:row.dataRow.address;textFormat:Text.PlainText;elide:Text.ElideRight
                    color:row.current?Theme.secondary:Theme.muted;font.family:"Segoe UI";font.pixelSize:15
                }
                Text {
                    id:param
                    text:row.dataRow.parameter?(root.concealed?"••••••":row.dataRow.parameter):""
                    textFormat:Text.PlainText;font.pixelSize:16;color:"#ffdc96";wrapMode:Text.WrapAnywhere
                    width:Math.min(implicitWidth,area.width-nameText.x-8);x:row.wrap?nameText.x:area.width-width-6
                    y:row.wrap?(row.server?hostText.y+hostText.height:nameText.y+nameText.height)+2
                        :row.server?nameText.y+(nameText.height-height)/2:(parent.height-height)/2
                }
            }
            AbstractButton {
                id:more;enabled:root.readable;objectName:"roomEdit"+row.index
                visible:rowHover.hovered;background:null
                width:32;height:parent.height;anchors.right:parent.right;hoverEnabled:true
                Accessible.name:"编辑常用房间";onClicked:root.edit(row.dataRow.index)
                contentItem:Text {text:"···";font.bold:true;color:more.hovered?"white":Theme.secondary;font.pixelSize:19;horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter}
            }
        }
        Label {visible:list.count===0;anchors.centerIn:parent;text:root.rows.length?"没有匹配的房间":"暂无常用房间";color:Theme.muted}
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
        property var linked:[]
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
                    Input {id:address;objectName:"bookmarkAddress";maximumLength:255;Layout.preferredWidth:305}
                }
                ColumnLayout {
                    Label {text:"端口";color:Theme.secondary}
                    Input {id:number;objectName:"bookmarkPort";Layout.preferredWidth:104
                        validator:RegularExpressionValidator {regularExpression:/[0-9]{1,5}/}}
                }
            }
            Label {text:"入房参数";color:Theme.secondary}
            Input {
                id:value;objectName:"savedRoomParameter";maximumLength:19;rightPadding:46
                echoMode:editor.hidden?TextInput.Password:TextInput.Normal;placeholderText:"房间名或密码，可留空"
                IconAction {anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter;text:editor.hidden?"显示":"隐藏";symbol:"view";onClicked:editor.hidden=!editor.hidden}
            }
            Label {
                objectName:"linkedRoomNotice";visible:editor.linked.length>0;Layout.fillWidth:true
                text:"移除服务器会一并移除"+editor.linked.map(n=>"「"+n+"」").join("、")
                textFormat:Text.PlainText;wrapMode:Text.Wrap;color:Theme.secondary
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
