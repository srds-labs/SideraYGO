import "Theme.js" as Theme
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

AnimatedDialog {
    id: dialog
    duelPanel:true
    // 答题时命中区从第一帧起就固定，避免缩放带动按钮移动。
    enter: Transition {
        enabled: !dialog.docked
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 90 }
    }
    exit: Transition {
        enabled: !dialog.docked
        NumberAnimation { property: "opacity"; to: 0; duration: 60 }
    }
    background: DuelPromptGlass {
        visible: !dialog.docked
        openSides: dialog.counterChoice
        dense: !dialog.effectQuestion && !dialog.horizontalChoices
    }
    property bool blockOutside: false
    property Item outsideAction
    MouseArea {
        parent: dialog.parent
        anchors.fill: parent
        z: 150
        visible: dialog.blockOutside && dialog.visible
        acceptedButtons: Qt.AllButtons
        onPressed: event => {
            const action = dialog.outsideAction
            if (event.button === Qt.LeftButton && action?.visible && action.enabled
                    && action.contains(mapToItem(action, event.x, event.y))) event.accepted = false
        }
        onClicked: event => {
            if(event.button===Qt.RightButton && dialog.rightClickEnabled)dialog.rightClicked()
        }
    }
    objectName: "responseDialog"
    property var session: client.session
    property bool autoOpen: true
    property bool docked: false
    property bool covered: false
    property real coveredQuestionY: -1
    property real dockWidth: 0
    readonly property real dockHeight: docked ? parent.height-12 : 0
    leftPadding: docked ? 0 : 20
    rightPadding: leftPadding
    topPadding: docked || inlineQuestion ? 0 : 2
    bottomPadding: counterChoice ? 12 : inlineQuestion ? 10 : 18
    property var incomingRequest: session.request
    // 本地效果选择复用选项弹窗，展示顺序与服务器响应序号可能不同。
    property var submitOption: (serial, index) => session.answer(serial, [index])
    // 请求发送后仍保留本次展示，避免退出动画中途切成空请求的文字和尺寸。
    property var request: ({})
    property var selected: []
    property int requestSerial: -1
    readonly property bool effectQuestion: request.message === 12 || request.message === 13
    inlineHeading: docked || effectQuestion || maskChoice || optionChoice || counterChoice
    readonly property bool standardEffect: request.message===12
        && (request.effectDescription===0 || request.effectDescription===221) && !!request.effectName
    // 仅由实测字宽决定短问题能否同行，保留原始文案与选项顺序。
    FontMetrics { id: promptFont; font.pixelSize: 20; font.weight: Font.DemiBold }
    readonly property real shortWidth: Math.ceil(promptFont.advanceWidth(request.title || "")) + 232
    readonly property bool shortQuestion: !docked && effectQuestion && !standardEffect && optionCount===2
        && !/[\r\n]/.test(request.title || "") && shortWidth <= Math.min(560,availableSpace)
        && request.options.every(o=>promptFont.advanceWidth(o.label || "") <= 60)
    readonly property bool inlineQuestion: standardEffect || shortQuestion
    readonly property bool triggerEffect: standardEffect && request.effectDescription===221
    readonly property bool activation: request.activation===true
    readonly property bool maskChoice: request.mode === "mask"
    readonly property bool counterChoice: request.mode === "counters"
    property real counterAreaWidth: availableSpace
    readonly property bool declarationChoice: request.mode === "declareCard"
    property var declarationMatches: []
    property var counterPicks: []
    readonly property var counterAmounts: counterChoice ? (request.options || []).map((_,i)=>counterPicks.filter(n=>n===i).length) : []
    readonly property int counterTotal: counterAmounts.reduce((sum, value) => sum + value, 0)
    readonly property bool immediateChoice: request.min === 1 && request.max === 1
        && request.mode !== "tribute" && request.mode !== "sort"
    readonly property bool optionChoice: immediateChoice && [14,143].includes(request.message)
        && !request.cancelable
    readonly property bool attributes:maskChoice && request.message===141
    readonly property int optionCount:request.options?.length || 0
    // 底栏将题目与回答横排，右侧优先保证一整行属性和四行种族的空间。
    readonly property bool sideTitle: docked && !effectQuestion && !declarationChoice && !counterChoice
    readonly property int headingSpace: sideTitle ? (dockWidth<760 ? 142 : 192) : 0
    readonly property int columns: Math.max(1,Math.min(optionCount,attributes ? 7
        : docked ? Math.min(9,Math.floor((dockWidth-headingSpace-35)/76)) : 5))
    readonly property int maskHeight:attributes ? (docked ? 54 : 48) : docked ? Math.min(38,Math.floor((dockHeight-20-3*maskGap)/4)) : 40
    readonly property int maskGap:attributes ? 12 : docked ? 5 : 7
    FontMetrics {id:optionFont;font.pixelSize:dialog.docked ? 22 : 16;font.weight:dialog.docked ? Font.Bold : Font.DemiBold}
    readonly property real widest:optionChoice ? Math.ceil(Math.max(0,...(request.options || []).map(o=>optionFont.advanceWidth(o.label)))) : 0
    readonly property real optionWidth:Math.max(docked ? 140 : 106,widest+38)
    readonly property real rowWidth:optionWidth*optionCount+10*(optionCount-1)
    readonly property bool horizontalChoices:optionChoice && !activation && optionCount>0 && optionCount<=4 && rowWidth<=Math.min(docked ? 760 : 510,availableSpace-headingSpace-32)
        && !request.options.some(o=>o.description || /[\r\n]/.test(o.label))
    readonly property real availableSpace:docked ? dockWidth : (parent?.width || 800)-32
    FontMetrics { id: listFont; font.pixelSize: 17 }
    readonly property real optionListWidth: !optionChoice || horizontalChoices ? 0
        : Math.ceil(Math.max(0,...(request.options || []).map(o=>listFont.advanceWidth(o.label || "")))) + 110
    readonly property real panelWidth:maskChoice ? columns*(attributes ? maskHeight : 108)+(columns-1)*maskGap+40
        : horizontalChoices ? rowWidth+32 : Math.min(650,Math.max(activation ? 460 : 312,optionListWidth))
    readonly property string choiceTitle:request.title==="选择效果或选项" ? "选择一项" : request.title || "请选择"
    title: effectQuestion ? "效果确认" : (request.title || "等待操作")
    modal: false
    onAboutToShow: client.playUiSound(request.localOnly ? "info" : "question")
    closePolicy: Popup.NoAutoClose
    property var rightClickTarget: null
    signal rightClicked()
    // 覆盖完整弹框，包括标题和内边距；只接收右键，左键仍交给原控件。
    MouseArea {
        parent: dialog.contentItem ? dialog.contentItem.parent : null
        anchors.fill: parent; z: 10000
        enabled: dialog.visible && dialog.rightClickEnabled
        acceptedButtons: Qt.RightButton
        property var pressedTarget
        onPressed: pressedTarget = dialog.rightClickTarget ? dialog.rightClickTarget() : null
        onClicked: {
            if (!dialog.rightClickTarget || (pressedTarget !== null && pressedTarget === dialog.rightClickTarget()))
                dialog.rightClicked()
        }
    }
    // 淡出时 request 仍是旧文案，requestSerial 可能已切到下一道场地询问。
    readonly property bool currentPrompt: !covered && autoOpen && requestSerial >= 0
        && requestSerial === incomingRequest.serial && request.serial === requestSerial
    property bool rightClickEnabled: currentPrompt
        && (effectQuestion || counterPicks.length>0 || selected.length>0 || request.cancelable === true)
    onRightClicked: {
        if(requestSerial !== request.serial)return
        if(effectQuestion)session.answer(requestSerial,[1])
        else if(counterPicks.length)counterPicks=counterPicks.slice(0,-1)
        else if(selected.length)selected=selected.slice(0,-1)
        else if(request.cancelable)session.cancelRequest(requestSerial)
    }
    width: docked ? Math.min(dockWidth, headingSpace + (maskChoice ? panelWidth
        : effectQuestion ? 604
        : horizontalChoices ? panelWidth : declarationChoice ? 860 : 670))
        : shortQuestion ? Math.max(320,shortWidth)
        : maskChoice || optionChoice ? Math.min(availableSpace,Math.max(218,panelWidth,Math.min(480,optionFont.advanceWidth(choiceTitle)+60)))
        : standardEffect ? Math.min(availableSpace,Math.max(432,Math.min(600,questionText.implicitWidth+282)))
        : counterChoice ? Math.min(availableSpace, counterPicker.implicitWidth + leftPadding + rightPadding)
        : Math.min(availableSpace,580)
    height: docked ? dockHeight
        : inlineQuestion ? Math.max(78,Math.min(192,questionBody.implicitHeight+22))
        : counterChoice ? counterPicker.implicitHeight + implicitHeaderHeight + topPadding + bottomPadding
        : maskChoice || optionChoice || effectQuestion ? 40 + choiceHeading.implicitHeight
            + (choiceSubtitle.visible ? choiceSubtitle.implicitHeight+10 : 0)
            + (maskChoice ? maskGrid.implicitHeight
                : effectQuestion ? Math.min(246,Math.max(60,questionBody.implicitHeight))+58
                : horizontalChoices ? 46 : Math.min(360,Math.max(50,choices.contentHeight)))
        : immediateChoice ? Math.min(470, Math.max(220, (request.options || []).length * 64 + 120)) : 470
    function syncRequest() {
        selected = []
        coveredQuestionY=-1
        counterPicks=[]
        requestSerial = incomingRequest.serial === undefined ? -1 : incomingRequest.serial
        if(requestSerial >= 0 && autoOpen) request = incomingRequest
        if(counterChoice) counterPicker.positionViewAtBeginning()
        syncVisibility()
        if(requestSerial>=0 && optionChoice)choices.positionViewAtBeginning()
        if(requestSerial >= 0 && autoOpen && declarationChoice) {
            declarationInput.clear()
            declarationMatches=client.declarationSearch("")
            declarationInput.forceActiveFocus()
        }
    }
    // 临时查看卡堆只切换可见性，不重置已选种族、宣言输入或滚动位置。
    function syncVisibility() {
        if (currentPrompt) open()
        else close()
    }
    onCoveredChanged: {
        // 收起时布局会短暂变高，Flickable 会把末尾的阅读位置向前推。
        if(covered && visible && effectQuestion)coveredQuestionY=questionScroll.contentY
        Qt.callLater(syncVisibility)
    }
    onOpened: {
        if(coveredQuestionY>=0 && effectQuestion && !covered) {
            questionScroll.contentY=coveredQuestionY
            coveredQuestionY=-1
        }
    }
    onIncomingRequestChanged: Qt.callLater(syncRequest)
    onAutoOpenChanged: Qt.callLater(syncRequest)
    RowLayout {
        id: dockTitle
        visible: dialog.sideTitle
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: dialog.headingSpace
        spacing: 18
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6
            Text {
                objectName: "dockChoiceTitle"
                Layout.fillWidth: true
                text: dialog.choiceTitle
                color: Theme.text; font.pixelSize: 25; font.weight: Font.Bold
                textFormat: Text.PlainText; horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
                fontSizeMode: Text.HorizontalFit; minimumPixelSize: 18
                HoverHandler { id: headingHover }
                ToolTip.visible: truncated && headingHover.hovered
                ToolTip.text: text
            }
            Text {
                objectName: dialog.docked ? "maskProgress" : ""
                Layout.alignment: Qt.AlignHCenter
                visible: dialog.maskChoice && dialog.request.max>1
                text: dialog.selected.length+" / "+(dialog.request.max || 1)
                color: Theme.own; font.pixelSize: 22; font.bold: true
            }
        }
        Rectangle {
            Layout.rightMargin: 20
            width: 1; height: 82
            gradient: Gradient {
                GradientStop {position: 0; color: "transparent"}
                GradientStop {position: 0.5; color: Theme.own}
                GradientStop {position: 1; color: "transparent"}
            }
        }
    }
    ColumnLayout {
        anchors.leftMargin: dialog.headingSpace
        enabled: dialog.requestSerial >= 0 && dialog.requestSerial === dialog.incomingRequest.serial
        anchors.fill: parent
        spacing: dialog.docked ? 6 : 10
        RowLayout {
            id:choiceHeading
            visible: !dialog.docked && dialog.inlineHeading && !dialog.inlineQuestion && !dialog.counterChoice
            Layout.fillWidth:true;spacing:10
            Text {
                Layout.fillWidth:true
                objectName: "centerChoiceTitle"
                text:dialog.effectQuestion ? "效果确认" : dialog.choiceTitle
                textFormat:Text.PlainText
                maximumLineCount: dialog.docked ? 2 : 2147483647
                elide: Text.ElideRight
                font.pixelSize:20;font.weight:Font.DemiBold;color:"#eaf6ff"
                wrapMode:Text.Wrap
            }
            Text {
                objectName:dialog.docked ? "" : "maskProgress"
                visible:dialog.maskChoice && dialog.request.max>1
                text:dialog.selected.length+" / "+(dialog.request.max || 1)
                color:"#a2e5f1";font.pixelSize:15;font.weight:Font.DemiBold
                Layout.rightMargin:3
            }
        }
        Text {
            id: choiceSubtitle
            objectName: "effectChoiceSource"
            visible: dialog.activation && !!dialog.request.effectName
            Layout.fillWidth: true
            text: dialog.request.effectName || ""
            color: "#c3def4"; font.pixelSize: 16; wrapMode: Text.Wrap
            textFormat: Text.PlainText
        }
        GridLayout {
            visible: dialog.effectQuestion
            Layout.fillWidth: true
            Layout.fillHeight: true
            columns: dialog.inlineQuestion ? 2 : 1
            columnSpacing: 14; rowSpacing: 12
            Flickable {
                id: questionScroll
                objectName: "effectQuestionScroll"
                Layout.fillWidth: true; Layout.fillHeight: true
                Layout.minimumWidth: 0
                clip: true
                contentWidth: width; contentHeight: questionBody.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: SideraScrollBar {}
                Connections {
                    target: dialog
                    function onRequestSerialChanged(){questionScroll.contentY=0}
                }
                Column {
                    id: questionBody
                    width: questionScroll.width-12
                    y: Math.max(0,(questionScroll.height-height)/2)
                    spacing: 3
                    Text {
                        visible: dialog.standardEffect
                        text: [dialog.request.effectZone, dialog.triggerEffect ? "诱发效果" : "卡片效果"]
                            .filter(t=>t && t!=="描述未收录").join(" · ")
                        width: parent.width
                        color: Theme.gold; font.pixelSize: 15
                        wrapMode: Text.Wrap
                    }
                    Text {
                        id: questionText
                        objectName: "effectQuestionText"
                        text: dialog.standardEffect ? (dialog.request.effectName || "") : dialog.request.title || ""
                        width: parent.width
                        wrapMode: Text.Wrap; color: Theme.text
                        font.weight: dialog.inlineQuestion ? Font.DemiBold : Font.Normal
                        font.pixelSize: dialog.inlineQuestion ? 20 : 18
                        lineHeight: dialog.standardEffect ? 1.06 : 1.22
                        textFormat: Text.PlainText
                    }
                }
            }
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 10
                Repeater {
                    model: dialog.effectQuestion ? dialog.request.options || [] : []
                    delegate: DuelPromptButton {
                        required property var modelData
                        required property int index
                        objectName: "effectAnswer-"+index
                        beamInset: dialog.inlineQuestion ? -3 : 3
                        font.pixelSize: dialog.shortQuestion ? 20 : 18
                        Layout.preferredWidth: dialog.standardEffect ? 100 : dialog.shortQuestion ? 76 : Math.min(216,(dialog.availableWidth-10)/2)
                        Layout.preferredHeight: 46
                        primary: index===0
                        text: dialog.standardEffect ? (index===0 ? "发动效果" : "不发动") : modelData.label
                        property int pressedSerial: -1
                        onPressed: pressedSerial=dialog.requestSerial
                        onClicked: if(pressedSerial===dialog.incomingRequest.serial)
                            dialog.submitOption(pressedSerial, modelData.index ?? index)
                    }
                }
            }
        }
        Label {
            visible: !dialog.maskChoice && !dialog.effectQuestion && !dialog.immediateChoice && !dialog.counterChoice && !dialog.declarationChoice
            text: "已选 " + dialog.selected.length + " / " + (dialog.request.max || 1)
            color: Theme.own
        }
        Flickable {
            visible: dialog.maskChoice
            Layout.fillWidth:true; Layout.fillHeight:true
            Layout.maximumHeight: dialog.docked ? maskGrid.implicitHeight : Infinity
            contentWidth:width; contentHeight:maskGrid.implicitHeight
            clip:true; boundsBehavior:Flickable.StopAtBounds
            ScrollBar.vertical: SideraScrollBar {}
            Connections {
                target:dialog
                function onRequestSerialChanged(){maskViewport.contentY=0}
            }
            id:maskViewport
            GridLayout {
                id:maskGrid
                anchors.horizontalCenter: parent.horizontalCenter
                width:dialog.attributes ? implicitWidth : maskViewport.width-8
                columns:dialog.columns
                rowSpacing:dialog.maskGap;columnSpacing:dialog.maskGap
                Repeater {
                    model: dialog.maskChoice ? dialog.request.options : []
                    delegate: DuelPromptButton {
                        id:flag
                        required property var modelData
                        required property int index
                        objectName: "maskChoice-" + index
                        Layout.fillWidth:!dialog.attributes
                        Layout.preferredWidth:dialog.attributes ? dialog.maskHeight : 108
                        Layout.preferredHeight:dialog.maskHeight
                        leftPadding:2;rightPadding:2
                        text: modelData.label; highlighted: dialog.selected.indexOf(index) >= 0
                        readonly property color ink:"#98e7f6"
                        readonly property bool lit:hovered || activeFocus || highlighted
                        Accessible.name:text
                        showFace: !dialog.attributes
                        contentItem:Text {
                            visible:!dialog.attributes
                            text:flag.text;color:flag.lit ? "#ffffff" : flag.ink
                            font.pixelSize:15;font.weight:Font.DemiBold
                            fontSizeMode:Text.HorizontalFit;minimumPixelSize:12
                            horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter
                        }
                        Loader {
                            anchors.fill:parent
                            active:dialog.attributes
                            sourceComponent:AttributeBadge {
                                attribute:1 << flag.modelData.attributeIndex
                                label:flag.text
                                selected:flag.highlighted
                                hovered:flag.hovered || flag.visualFocus
                            }
                        }
                        Rectangle {
                            visible:!dialog.attributes && flag.highlighted
                            anchors.right:parent.right;anchors.bottom:parent.bottom
                            width:17;height:17;radius:9;color:flag.ink;border.color:"#102239"
                            Text {anchors.centerIn:parent;text:"✓";color:"#081a30";font.bold:true;font.pixelSize:12}
                        }
                        property int pressedSerial:-1
                        onPressed:pressedSerial=dialog.requestSerial
                        onClicked: {
                            if(pressedSerial!==dialog.requestSerial || dialog.requestSerial !== dialog.incomingRequest.serial) return
                            let values = dialog.selected.slice()
                            const at = values.indexOf(index)
                            if(at >= 0) values.splice(at, 1)
                            else if(values.length < dialog.request.max) values.push(index)
                            dialog.selected = values
                            if(values.length === dialog.request.max) dialog.session.answer(dialog.requestSerial, values)
                        }
                    }
                }
            }
        }
        CounterPicker {
            id: counterPicker
            visible: dialog.counterChoice
            Layout.fillWidth: true; Layout.fillHeight: true
            title: dialog.choiceTitle
            // 为光带两端各留出 60 像素，卡片与下方操作按整列排入牌桌。
            maximumWidth: Math.min(dialog.availableSpace, dialog.counterAreaWidth - 120) - dialog.leftPadding - dialog.rightPadding
            options: dialog.counterChoice ? dialog.request.options || [] : []
            amounts: dialog.counterAmounts
            total: dialog.counterTotal
            limit: dialog.request.counterRequired || 0
            onAdjust: (index, delta) => dialog.adjustCounter(index, delta)
            onUndo: dialog.rightClicked()
            onReset: dialog.counterPicks = []
        }
        ListView {
            id: choices
            visible: !dialog.effectQuestion && !dialog.maskChoice && !dialog.counterChoice && !dialog.declarationChoice
            Layout.fillWidth: true; Layout.fillHeight: true
            clip: true
            Layout.maximumHeight: !dialog.docked ? Infinity : dialog.horizontalChoices ? 52
                : dialog.optionChoice && contentHeight>0 ? contentHeight : Infinity
            model: dialog.request.options || []
            orientation:dialog.horizontalChoices ? ListView.Horizontal : ListView.Vertical
            spacing: dialog.horizontalChoices ? 10 : 6
            interactive:!dialog.horizontalChoices && contentHeight>height
            ScrollBar.vertical: SideraScrollBar { visible: choices.interactive }
            delegate: ItemDelegate {
                id: choice
                required property var modelData
                required property int index
                objectName: "responseOption-" + index
                width:dialog.horizontalChoices ? (choices.width-choices.spacing*(dialog.optionCount-1))/Math.max(1,dialog.optionCount) : choices.width
                height:dialog.horizontalChoices ? (dialog.docked ? 52 : 46) : Math.max(dialog.optionChoice ? 48 : 58, label.implicitHeight + 20)
                leftPadding:dialog.horizontalChoices ? 4 : dialog.optionChoice ? 48 : 14;rightPadding:dialog.horizontalChoices ? 4 : 14
                highlighted: dialog.selected.indexOf(index) >= 0
                hoverEnabled:true
                readonly property bool lit:hovered || activeFocus || highlighted
                background: Rectangle {
                    color: choice.down ? "#734d819b" : choice.lit ? "#66365778" : "transparent"
                    ActionBeam {
                        visible: dialog.horizontalChoices
                        anchors.fill: parent
                        opacity: choice.lit ? 1 : 0.55
                    }
                    Rectangle {
                        visible: !dialog.horizontalChoices
                        anchors.bottom: parent.bottom
                        width: parent.width; height: 1
                        color: choice.lit ? "#75bdeaff" : "#36afdfff"
                    }
                    Text {
                        visible: dialog.optionChoice && !dialog.horizontalChoices
                        text: String(choice.index+1).padStart(2,"0")
                        x: 14; y: 11
                        color: Theme.own; font.pixelSize: 15; font.weight: Font.DemiBold
                    }
                }
                contentItem: Text {
                    id: label
                    text: (choice.highlighted ? (dialog.request.mode === "sort" ? (dialog.selected.indexOf(choice.index) + 1) + ".  " : "✓  ") : "") + choice.modelData.label + (choice.modelData.description ? "\n" + choice.modelData.description : "")
                    color: choice.highlighted ? Theme.own : choice.lit ? "#ffffff" : "#dceeff"
                    horizontalAlignment:dialog.horizontalChoices ? Text.AlignHCenter : Text.AlignLeft
                    verticalAlignment:Text.AlignVCenter
                    wrapMode:Text.Wrap
                    font.pixelSize:dialog.horizontalChoices ? optionFont.font.pixelSize : dialog.docked ? 19 : 17
                    textFormat: Text.PlainText; lineHeight: 1.17
                    font.weight:dialog.horizontalChoices ? optionFont.font.weight : Font.Normal
                }
                property int pressedSerial:-1
                onPressed:pressedSerial=dialog.requestSerial
                onClicked: {
                    if(pressedSerial!==dialog.requestSerial || dialog.requestSerial!==dialog.incomingRequest.serial) return
                    if(dialog.immediateChoice) {
                        dialog.submitOption(dialog.requestSerial, index)
                        return
                    }
                    let values = dialog.selected.slice()
                    const at = values.indexOf(index)
                    if(at >= 0) values.splice(at, 1)
                    else if(dialog.request.max === 1) values = [index]
                    else if(values.length < dialog.request.max) values.push(index)
                    dialog.selected = values
                    if(modelData.code && [0,1].includes(modelData.relativePlayer))
                        client.inspectEffect({code:modelData.code,player:modelData.relativePlayer,instance:modelData.instance || 0})
                    else if(modelData.code) client.inspectCode(modelData.code)
                }
            }
        }
        GridLayout {
            visible: dialog.declarationChoice
            columns: dialog.docked ? 2 : 1
            Layout.fillWidth: true; Layout.fillHeight: true
            columnSpacing: 22; rowSpacing: 10
            SearchInput {
                id: declarationInput; objectName: "declarationInput"
                visible: dialog.declarationChoice; Layout.fillWidth: true
                Layout.preferredWidth: dialog.docked ? 302 : -1
                Layout.maximumWidth: dialog.docked ? 302 : Infinity
                Layout.preferredHeight: 44; font.pixelSize: 15
                placeholderText: dialog.docked ? (dialog.request.title || "宣言卡名") + "　输入卡名" : "输入卡名"
                onTextChanged: if(dialog.declarationChoice) dialog.declarationMatches=client.declarationSearch(text)
            }
            ListView {
                visible: dialog.declarationChoice; Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                Layout.maximumHeight: dialog.docked && count===1 ? 66 : Infinity
                model: dialog.declarationMatches
                Label {
                    anchors.centerIn: parent
                    visible: !parent.count; color: Theme.muted
                    text: "没有符合条件的卡片"
                }
                ScrollBar.vertical: SideraScrollBar {}
                spacing: 4
                delegate: CardSearchResult {
                    implicitHeight: dialog.docked ? 66 : 76
                    objectName: "declareCard-"+modelData.code
                    onHoveredChanged: if(hovered) Window.window.previewOnHover(this, () => client.inspectCode(modelData.code))
                    onClicked: dialog.session.declareCard(dialog.requestSerial,modelData.code)
                }
            }
        }
        RowLayout {
            visible: !dialog.effectQuestion && !dialog.maskChoice && !dialog.counterChoice && !dialog.declarationChoice && (!dialog.immediateChoice || dialog.request.cancelable === true)
            UiButton {
                objectName: "sendResponseButton"
                primary: true
                visible: !dialog.immediateChoice
                text: "确认"
                enabled: dialog.selected.length >= (dialog.request.min || 0) && dialog.selected.length <= (dialog.request.max || 1)
                onClicked: dialog.session.answer(dialog.requestSerial, dialog.selected)
            }
            UiButton {
                text: dialog.request.cancelLabel || "取消选择"
                visible: dialog.request.cancelable || false
                onClicked: dialog.session.cancelRequest(dialog.requestSerial)
            }
            Item { Layout.fillWidth: true }
        }
    }
    Label {
        parent: dialog.background
        y: dialog.docked ? -height-5 : parent.height+5
        width: parent.width
        visible: !!text; text: dialog.requestSerial === dialog.incomingRequest.serial ? dialog.session.error : ""
        color: Theme.error; padding: 6; textFormat: Text.PlainText
        wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
        background: Rectangle { color: Theme.panelRaised; radius: 6 }
        HoverHandler { id: errorHover }
        ToolTip.visible: truncated && errorHover.hovered
        ToolTip.text: text
    }
    function adjustCounter(index, delta) {
        if(requestSerial !== incomingRequest.serial) return
        const picks=counterPicks.slice()
        if(delta>0 && counterAmounts[index]<request.options[index].available)picks.push(index)
        else if(delta<0 && picks.includes(index))picks.splice(picks.lastIndexOf(index),1)
        else return
        counterPicks=picks
        if(counterTotal === request.counterRequired) session.answerCounters(requestSerial, counterAmounts)
    }
}
