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
        deckList.currentIndex=deckList.model.findIndex(d=>String(d.file)===String(editor.file))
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
    function resetFilters() {
        query.clear()
        typeFilter.currentIndex = attributeFilter.currentIndex = raceFilter.currentIndex = 0
        attackMin.clear()
        attackMax.clear()
        defenseMin.clear()
        defenseMax.clear()
        levelFilter.value = scaleFilter.value = -1
        effects.checked = false
        searchDelay.stop()
        refreshSearch()
    }

    component Choice: ComboBox {
        id: choice
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.preferredWidth: 100
        Layout.preferredHeight: 32
        textRole: "name"
        valueRole: "value"
        leftPadding: 10
        rightPadding: 26
        background: Rectangle {
            radius: 5
            color: choice.hovered ? Theme.button : Theme.panelRaised
            border.color: choice.activeFocus ? Theme.own : Theme.borderSoft
        }
        contentItem: Text {
            text: choice.displayText
            color: Theme.text
            font: choice.font
            elide: Text.ElideRight
            verticalAlignment: Text.AlignVCenter
        }
        indicator: Item {
            x: choice.width - 21; y: (choice.height - height) / 2
            width: 12; height: 8
            Rectangle { x: 0; y: 3; width: 7; height: 2; rotation: 40; color: Theme.secondary }
            Rectangle { x: 5; y: 3; width: 7; height: 2; rotation: -40; color: Theme.secondary }
        }
    }
    component SearchField: TextField {
        id: field
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.preferredWidth: 70
        Layout.preferredHeight: 32
        leftPadding: 10
        background: Rectangle {
            radius: 5
            color: Theme.canvas
            border.color: field.activeFocus ? Theme.own : Theme.borderSoft
        }
        onTextChanged: searchDelay.restart()
    }
    component StatField: SearchField {
        validator: RegularExpressionValidator { regularExpression: /\?|\d{0,7}/ }
    }
    component NumberFilter: SpinBox {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.preferredWidth: 100
        Layout.preferredHeight: 32
        from: -1
        value: -1
        // 窄栏中给“全部”和三位数保留足够的显示宽度。
        Component.onCompleted: {
            up.indicator.width = 30
            down.indicator.width = 30
        }
        textFromValue: value => value < 0 ? "全部" : String(value)
        onValueModified: dialog.refreshSearch()
    }

    Rectangle { anchors.fill: parent; color: Theme.canvas }
    ColumnLayout {
        id: editorContent
        anchors.fill: parent
        anchors.margins: dialog.editor.siding ? 8 : 12
        spacing: 10

        RowLayout {
            visible: !dialog.editor.siding
            Layout.fillWidth: true
            spacing: 8
            Label { text: "卡组"; color: Theme.secondary; font.bold: true; Layout.leftMargin: 4 }
            Choice {
                id: deckList
                objectName: "editorDeckList"
                Layout.preferredWidth: 300
                readonly property string keyword: deckFilter.text.trim().toLowerCase()
                model: keyword ? dialog.files.filter(d => d.name.toLowerCase().includes(keyword)) : dialog.files
                textRole: "displayName"
                valueRole: "file"
                displayText: dialog.title
                font.bold: true
                ToolTip.visible: hovered && !!dialog.editor.fileTimes.modified
                ToolTip.text: (dialog.editor.fileTimes.created ? "创建 " + dialog.editor.fileTimes.created + "\n" : "")
                            + "修改 " + (dialog.editor.fileTimes.modified || "")
                popup: Popup {
                    y: deckList.height + 4
                    width: Math.max(420, deckList.width)
                    height: 52 + 48 * Math.max(1, Math.min(9, deckList.count))
                    padding: 6
                    background: Rectangle { color: Theme.input; border.color: Theme.border; radius: 6 }
                    onOpened: deckFilter.forceActiveFocus()
                    onClosed: {
                        deckFilter.clear()
                        dialog.syncDeckSelection()
                    }
                    contentItem: ColumnLayout {
                        spacing: 8
                        TextField {
                            id: deckFilter
                            objectName: "editorDeckFilter"
                            Layout.fillWidth: true
                            Layout.preferredHeight: 32
                            placeholderText: "按卡组名称或文件夹筛选"
                            onAccepted: if (deckList.count === 1) {
                                deckList.chooseFile(0)
                                deckList.popup.close()
                            }
                        }
                        ListView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            model: deckList.delegateModel
                            currentIndex: deckList.highlightedIndex
                            ScrollBar.vertical: ScrollBar {}
                            Label { anchors.centerIn: parent; visible: !deckList.count; text: "没有匹配的卡组"; color: Theme.muted }
                        }
                    }
                }
                delegate: ItemDelegate {
                    required property var modelData
                    required property int index
                    objectName: "deckChoice-"+index
                    width: deckList.popup.availableWidth; height: 48
                    highlighted: deckList.highlightedIndex===index
                    contentItem: Column {
                        spacing: 3
                        Text {width:parent.width;text:modelData.name;color:Theme.text;elide:Text.ElideRight;font.pixelSize:13}
                        Text {text:modelData.modified;color:Theme.muted;font.pixelSize:11}
                    }
                }
                function chooseFile(index) {
                    const file = model[index].file
                    dialog.withSavedDraft(() => dialog.editor.open(file))
                }
                onActivated: index => chooseFile(index)
            }
            Label { text: "禁限表"; color: Theme.secondary; font.bold: true; Layout.leftMargin: 10 }
            Choice {
                objectName: "editorBanlist"
                Layout.preferredWidth: 180
                model: dialog.editor.banlists
                currentIndex: dialog.editor.banlistIndex
                onActivated: dialog.editor.banlistIndex = currentIndex
            }
            UiButton { text: "排序"; Layout.leftMargin: 8; onClicked: dialog.editor.sort() }
            UiButton { text: "新建"; onClicked: dialog.withSavedDraft(() => dialog.editor.clear()) }
            UiButton { text: "导入…"; onClicked: dialog.withSavedDraft(() => openFile.open()) }
            UiButton { text: "另存为…"; onClicked: saveFile.open() }
            UiButton {
                objectName: "saveDeckButton"
                text: "保存"
                primary: true
                Layout.preferredWidth: 80
                onClicked: if (String(dialog.editor.file).length) dialog.editor.save(dialog.editor.file); else saveFile.open()
            }
            UiButton {
                text: "使用此卡组"
                visible: dialog.session.joined && !dialog.session.inDuel && !dialog.session.observer
                enabled: !dialog.session.ready
                onClicked: if (dialog.session.submitDeckData(dialog.editor.data)) dialog.close()
            }
            UiButton { text: "关闭"; onClicked: dialog.close() }
        }
        Label {
            Layout.fillWidth: true
            visible: dialog.editor.siding && (dialog.session.sideSubmitted || !!dialog.editor.sideHint)
            text: dialog.session.sideSubmitted ? dialog.session.status : dialog.editor.sideHint
            color: dialog.editor.sideValid ? Theme.selected : Theme.error
            wrapMode: Text.Wrap
        }
        Item {
            id: editorBody
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 0
            readonly property int spacing: 10
            readonly property int searchWidth: Math.max(238, Math.round(width * 0.21))

            CardInformationPanel {
                id: previewPane
                visible: !dialog.editor.siding
                card: client.detail
                height: parent.height
                width: Math.round(Math.min(parent.width * 0.19, height * 0.41))
            }
            DeckEditorGrid {
                id: deckAreas
                x: dialog.editor.siding ? 0 : previewPane.width + editorBody.spacing
                height: parent.height
                width: dialog.editor.siding ? parent.width : Math.max(360, Math.min(Math.floor(maximumSpan),
                    parent.width - x - editorBody.searchWidth - editorBody.spacing))
                editor: dialog.editor
                dragLayer: editorContent
                enabled: !dialog.session.sideSubmitted
                onInspect: card => dialog.preview = card
            }
            Rectangle {
                id: searchPane
                visible: !dialog.editor.siding
                x: deckAreas.x + deckAreas.width + editorBody.spacing
                width: Math.max(0, parent.width - x)
                height: parent.height
                radius: 8
                color: Theme.input
                border.color: "#404b55"
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 7
                    RowLayout {
                        Layout.fillWidth: true
                        Label { text: "卡片检索"; font.bold: true; font.pixelSize: 15 }
                        Label {
                            Layout.fillWidth: true
                            text: dialog.matches.length === 200 ? "前 200 张" : dialog.matches.length + " 张"
                            color: Theme.muted
                            font.pixelSize: 12
                        }
                        UiButton {
                            objectName: "resetDeckFilters"
                            Layout.preferredHeight: 26
                            text: "重置"
                            onClicked: dialog.resetFilters()
                        }
                    }
                    SearchField { id: query; objectName: "deckSearchInput"; placeholderText: "输入卡名或卡号" }
                    RowLayout {
                        Layout.fillWidth: true
                        Choice {
                            id: typeFilter
                            model: [{name:"所有卡片",value:0},{name:"怪兽",value:1},{name:"魔法",value:2},{name:"陷阱",value:4},{name:"通常怪兽",value:0x10},{name:"效果怪兽",value:0x20},{name:"融合",value:0x40},{name:"仪式",value:0x80},{name:"同调",value:0x2000},{name:"超量",value:0x800000},{name:"灵摆",value:0x1000000},{name:"连接",value:0x4000000}]
                            onActivated: dialog.refreshSearch()
                        }
                        UiButton {
                            id: advanced
                            objectName: "advancedDeckFilters"
                            checkable: true
                            readonly property bool filtered: levelFilter.value >= 0 || scaleFilter.value >= 0
                                || !!attackMin.text || !!attackMax.text || !!defenseMin.text || !!defenseMax.text || effects.checked
                            text: checked ? "收起筛选" : filtered ? "进阶筛选 •" : "进阶筛选"
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Choice { id: attributeFilter; model: client.declarationFlags(false); onActivated: dialog.refreshSearch() }
                        Choice { id: raceFilter; model: client.declarationFlags(true); onActivated: dialog.refreshSearch() }
                    }
                    GridLayout {
                        visible: advanced.checked
                        Layout.fillWidth: true
                        columns: 2
                        Label { text: "等级 / 阶级"; color: Theme.muted; font.pixelSize: 12 }
                        Label { text: "灵摆刻度"; color: Theme.muted; font.pixelSize: 12 }
                        NumberFilter { id: levelFilter; to: 99 }
                        NumberFilter { id: scaleFilter; to: 255 }
                    }
                    GridLayout {
                        visible: advanced.checked
                        Layout.fillWidth: true
                        columns: 4
                        Label { text: "ATK"; color: Theme.secondary }
                        StatField { id: attackMin; objectName: "attackMinFilter"; placeholderText: "下限" }
                        Label { text: "–"; color: Theme.muted }
                        StatField { id: attackMax; placeholderText: "上限" }
                        Label { text: "DEF"; color: Theme.secondary }
                        StatField { id: defenseMin; placeholderText: "下限" }
                        Label { text: "–"; color: Theme.muted }
                        StatField { id: defenseMax; placeholderText: "上限" }
                    }
                    CheckBox {
                        id: effects
                        visible: advanced.checked
                        text: "同时搜索效果文本"
                        onToggled: dialog.refreshSearch()
                    }
                    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderSoft }
                    GridView {
                        id: results
                        objectName: "deckSearchResults"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 0
                        clip: true
                        model: dialog.matches
                        readonly property int columns: Math.max(2, Math.floor(width / 92))
                        cellWidth: Math.floor(width / columns)
                        cellHeight: Math.round((cellWidth - 8) * 254 / 177) + 26
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: ScrollBar {}
                        Label { anchors.centerIn: parent; visible: !results.count; text: "没有符合条件的卡片"; color: Theme.muted }
                        delegate: Rectangle {
                            id: result
                            required property var modelData
                            width: results.cellWidth
                            height: results.cellHeight
                            color: searchMouse.containsMouse ? Theme.button : "transparent"
                            radius: 5
                            Item {
                                id: searchProxy
                                width: results.cellWidth - 8
                                height: results.cellHeight - 26
                                x: 4; y: 4; z: 1000
                                property int fromZone: -1
                                property int fromIndex: -1
                                property int code: result.modelData.code
                                Drag.active: searchMouse.drag.active
                                Drag.source: searchProxy
                                Drag.keys: ["searchCard"]
                                Drag.hotSpot.x: width / 2
                                Drag.hotSpot.y: height / 2
                                states: State { when: searchMouse.drag.active; ParentChange { target: searchProxy; parent: editorContent } }
                                CardTile { anchors.fill: parent; compact: true; cardData: result.modelData }
                                DeckLimitMarker {
                                    objectName: "searchLimit-" + result.modelData.code
                                    limit: { const selected = dialog.editor.banlistIndex; return dialog.editor.cardLimit(result.modelData.code) }
                                }
                            }
                            Text {
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 4
                                x: 3
                                width: parent.width - 6
                                text: result.modelData.name
                                color: searchMouse.containsMouse ? Theme.own : Theme.secondary
                                elide: Text.ElideRight
                                horizontalAlignment: Text.AlignHCenter
                                font.pixelSize: 12
                            }
                            MouseArea {
                                id: searchMouse
                                anchors.fill: parent
                                z: 1001
                                hoverEnabled: true
                                preventStealing: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                drag.target: searchProxy
                                onEntered: dialog.preview = result.modelData
                                onReleased: { if (drag.active) searchProxy.Drag.drop(); searchProxy.x = 4; searchProxy.y = 4 }
                                onClicked: event => dialog.editor.add(result.modelData.code, event.button === Qt.RightButton ? 2 : -1)
                            }
                        }
                    }
                }
            }
        }
        Label {
            visible: !!dialog.editor.error || !!dialog.session.error
            text: dialog.editor.error || dialog.session.error
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            color: Theme.error
        }
        RowLayout {
            visible: dialog.editor.siding
            Label { text: "换备"; font.bold: true; color: Theme.own }
            UiButton { text: "排序"; enabled: !dialog.session.sideSubmitted; onClicked: dialog.editor.sort() }
            UiButton { text: "恢复换备前"; enabled: !dialog.session.sideSubmitted; onClicked: dialog.editor.resetSide() }
            Item { Layout.fillWidth: true }
            UiButton {
                primary: true
                objectName: "submitSideButton"
                text: dialog.session.sideSubmitted ? "等待确认…" : "换备完成"
                enabled: dialog.editor.sideValid && !dialog.session.sideSubmitted
                onClicked: dialog.session.submitDeckData(dialog.editor.data)
            }
            UiButton { text: "查看场地"; onClicked: dialog.close() }
        }
    }
    Timer {id:searchDelay;interval:180;onTriggered:dialog.refreshSearch()}
    FileDialog {id:openFile;title:"导入卡组到本地";nameFilters:["YGOPro 卡组 (*.ydk)"];onAccepted:dialog.editor.open(selectedFile)}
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
