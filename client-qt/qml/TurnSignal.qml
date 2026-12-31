import QtQuick
import QtQuick.Controls
import "Theme.js" as Theme
import "EffectText.js" as EffectText

// 以服务器请求为准。对方回合中出现响应机会时，下沿接替上沿。
Item {
    id: signalBar
    required property var controller
    property bool waiting: false
    readonly property bool responding: controller.chainRequest
    readonly property bool dockPromptVisible: cue.docked && cue.visible
    readonly property bool chainPromptVisible: chainQuestion.visible
    readonly property real responseWidth: dockPromptVisible ? Math.ceil(cue.width*cue.scale) : 0
    readonly property bool choosing: controller.placeRequest || controller.cardRequest
    readonly property bool mine: controller.request.serial !== undefined
    readonly property bool theirs: !mine && waiting
    readonly property color ink: theirs ? "#ff97ab" : responding ? "#ffce70" : choosing ? "#9dc5ff" : "#60f6dc"
    readonly property string description: theirs ? "对方正在思考"
        : responding ? (sourceLink ? rank.text+(sourceLink.player ? "对方" : "我方")+sourceName+suffix.text+(question ? "，"+question : "") : controller.request.title || "请选择发动的卡片")
            + (controller.declineOption ? " · 右键"+declineHint.text : "")
        : controller.commandRequest ? "轮到我方行动" : (controller.request.title || "轮到我方选择")
    readonly property var request: controller.request
    readonly property bool opponentChoice: client.session.practiceMode && !client.session.takeoverMode && request.actingPlayer===1
    readonly property bool direct: controller.directSelection
    readonly property bool chain: responding && request.respondingToChain === true
    readonly property bool trigger: responding && request.triggerChoice === true
    readonly property var sourceLink: chain && !trigger ? request.responseLink || null : null
    readonly property var sourceCard: sourceLink?.code ? client.cardInfo(sourceLink.code) : null
    readonly property var shownCard: sourceLink?.shownCode ? client.cardInfo(sourceLink.shownCode) : null
    readonly property string shownName: shownCard?.name && shownCard.kind!=="unknown" ? "「"+shownCard.name+"」" : ""
    readonly property string sourceName: sourceCard?.name && sourceCard.kind!=="unknown" ? "「"+sourceCard.name+"」" : ""
    readonly property string effectNumber: {
        if(!sourceName)return ""
        const part=EffectText.linkHighlight(client,(sourceCard.text || "").replace(/\r\n?/g,"\n"),sourceLink)
        const number=part?.text.match(/^\s*([①-⑳])\s*[：:]/)
        return number ? number[1] : ""
    }
    readonly property bool mandatory: responding && !emptyResponse && !controller.declineOption
    readonly property bool emptyResponse: responding && !controller.chainOptions.length
    readonly property bool effect:request.message===12
    readonly property string timing: {
        if(theirs)return "对方思考中"
        if(controller.commandRequest)return request.message===10 ? "战斗行动" : "自由行动"
        if(chain)return "连锁响应"
        const event=request.eventContext
        if(event && event!=="描述未收录")return event.replace(/^怪兽(特殊召唤|反转召唤|召唤)成功$/, "$1成功时")
        if(trigger || request.effectDescription===221)return "诱发时点"
        if(responding)return "自由时点"
        return controller.classic ? "" : controller.phaseName
    }
    readonly property string selectionHint:direct ? (request.title || "").split("\n").slice(0,-1).join(" ") : ""
    readonly property string context:request.extraSummonName || (request.message===26 ? "" : selectionHint)
    readonly property string detail: {
        if(!direct || controller.previewing)return ""
        if(request.message===23 && request.materialHint!==512 && request.sumTarget!==undefined)
            return controller.sumProgress || "合计 "+(request.sumMode ? "≥ " : "= ")+request.sumTarget
        if(request.message===20 && request.tributeMin!==undefined)
            return "总计 "+request.tributeMin+(request.tributeMin===request.tributeMax ? "" : "–"+request.tributeMax)
        if((request.message===15 || controller.placeRequest) && request.max>1)
            return controller.selected.length+" / "+request.max
        return ""
    }
    readonly property string question: {
        if(theirs)return "对方思考中"
        if(responding) {
            if(emptyResponse)return "没有可以发动的效果"
            if(mandatory)return "发动必发效果"
            if(trigger)return opponentChoice ? "对手是否发动诱发效果？" : "是否发动诱发效果？"
            // 连锁时由发动事实本身充当标题，下面只保留操作。自由时点才需要提问。
            if(sourceLink)return ""
            if(chain)return request.eventContext && request.eventContext!=="描述未收录" ? request.eventContext : "有卡片效果发动"
            return timing+(opponentChoice ? "，对手是否发动效果？" : "，是否发动效果？")
        }
        if(direct) {
            if(controller.previewing)return "选择同调素材"
            if(request.message===26) {
                if(selectionHint)return selectionHint
                if(request.materialHint===512)return "选择同调素材"
                return controller.reselectable || request.materialHint || controller.lastPick?.material ? "选择素材" : "选择卡片"
            }
            if(controller.reselectable)return "选择素材"
            if(controller.placeRequest)return "选择区域"
            if(request.message===20 && detail)return "选择解放"
            if(request.message===23 && detail)return "选择卡片"
            const task=(request.title || "选择卡片").split("\n").pop()
            if(request.message===15 && /^选择 \d+–\d+ 张卡$/.test(task) && request.min===request.max)
                return "选择卡片"
            return task
        }
        return "我方行动"
    }
    readonly property bool decoration: Window.window?.appearance?.light ?? true
    visible: controller.showSignal && (mine || theirs)
    objectName:"turnSignal"
    Accessible.role:Accessible.StaticText
    Accessible.name:description
    Item {
        id: rail
        objectName:"activeTurnRail"
        parent: controller.edgeHost || signalBar
        visible: signalBar.visible
        width:parent.width;height:4
        y:signalBar.theirs?1:parent.height-height-1
        Repeater {
            model:3
            delegate:Rectangle {
                required property int index
                anchors.centerIn:parent;width:parent.width;height:[18,9,3][index];radius:height/2
                opacity:[0.09,0.19,0.98][index]
                gradient:Gradient {
                    orientation:Gradient.Horizontal
                    GradientStop {position:0;color:"transparent"}
                    GradientStop {position:0.14;color:signalBar.ink}
                    GradientStop {position:0.5;color:index===2?"white":signalBar.ink}
                    GradientStop {position:0.86;color:signalBar.ink}
                    GradientStop {position:1;color:"transparent"}
                }
            }
        }
        Rectangle {
            objectName:"turnRailSweep"
            visible:signalBar.decoration
            y:0;width:parent.width*0.18;height:3;radius:2
            gradient:Gradient {
                orientation:Gradient.Horizontal
                GradientStop {position:0;color:"transparent"}
                GradientStop {position:0.5;color:"#cbffffff"}
                GradientStop {position:1;color:"transparent"}
            }
            property real progress: 0
            x: progress*(rail.width-width)
            SequentialAnimation on progress {
                running:signalBar.visible && signalBar.decoration
                loops:Animation.Infinite
                NumberAnimation {from:0;to:1;duration:1800;easing.type:Easing.InOutSine}
                NumberAnimation {to:0;duration:1800;easing.type:Easing.InOutSine}
            }
        }
    }
    // 金色侧光只在等待响应期间出现。光带不接收输入，也不压住手牌和场地。
    Repeater {
        parent: controller.edgeHost || signalBar
        model: signalBar.visible && signalBar.responding && signalBar.decoration ? 2 : 0
        delegate: Rectangle {
            required property int index
            objectName: "responseEdge-"+index
            width: Math.min(65,parent.width*0.08)
            height: parent.height-3
            x: index ? parent.width-width : 0
            rotation: index ? 180 : 0
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position:0; color:"#4affbd4d" }
                GradientStop { position:0.12; color:"#24ffbd4d" }
                GradientStop { position:1; color:"transparent" }
            }
            SequentialAnimation on opacity {
                loops:Animation.Infinite
                NumberAnimation {from:0.55;to:1;duration:850;easing.type:Easing.InOutSine}
                NumberAnimation {to:0.55;duration:850;easing.type:Easing.InOutSine}
            }
        }
    }
    Column {
        id: clock
        objectName:"timingClock"
        transformOrigin: Item.Center
        scale: controller.classic ? Math.min(1,controller.sizes.clock / 100) : controller.sizes.clock / 100
        visible:signalBar.timing.length>0 && !(chainQuestion.visible && question.contextual)
        x: controller.classic ? 8 : 14
        y: controller.classic ? controller.handCenterY-height/2 : parent.height-height-13
        width:controller.clockWidth
        spacing:2
        Text {
            objectName:"timingPhase"
            visible:!controller.classic && text.length>0 && text!==signalBar.timing
            text:controller.phaseName
            width:parent.width
            color:"#d7e5ff"
            font.pixelSize:Math.round(Math.max(21,Math.min(27,controller.clockWidth*0.135)))
            fontSizeMode:Text.HorizontalFit;minimumPixelSize:18
            font.weight:Font.DemiBold
        }
        TextMetrics {
            id:minimumTimingSize
            text:timingLabel.text
            font.family:timingLabel.font.family
            font.pixelSize:timingLabel.minimumPixelSize
            font.weight:timingLabel.font.weight
        }
        Text {
            id:timingLabel
            objectName:"timingEvent"
            width:parent.width
            text:signalBar.timing
            horizontalAlignment: controller.classic ? Text.AlignHCenter : Text.AlignLeft
            color:signalBar.responding || signalBar.effect ? Theme.gold : signalBar.ink
            font.pixelSize:Math.round(Math.max(28,Math.min(36,controller.clockWidth*0.18)))
            font.weight:Font.DemiBold
            // 先判断最小字号能否排成一行，避免换行后再缩字仍保留空白的第二行。
            fontSizeMode:Text.HorizontalFit;minimumPixelSize:20
            maximumLineCount:minimumTimingSize.advanceWidth<=width ? 1 : 2
            wrapMode:maximumLineCount===1 ? Text.NoWrap : Text.WrapAnywhere
            verticalAlignment:Text.AlignBottom
            elide:Text.ElideRight
            HoverHandler {id:eventHover}
            ToolTip.visible:eventHover.hovered && truncated
            ToolTip.text:text
        }
    }
    DuelPromptGlass {
        id: chainQuestion
        objectName: "chainQuestion"
        readonly property bool belowPile: controller.questionBelowPile
        visible: controller.chainAsking && (!controller.trayOpen || belowPile)
        readonly property real limit: Math.max(1, parent.width - 24)
        readonly property bool hasSource: source.text.length > 0
        readonly property real sourceWidth: hasSource ? Math.min(364, Math.max(sourceMeasure.advanceWidth, shownMeasure.advanceWidth) + 4) : 0
        readonly property real controlsWidth: questionMeasure.advanceWidth + 18 + chainButtons.width
        readonly property bool stacked: hasSource && limit < controlsWidth + 210
        width: Math.min(limit, 40 + (stacked ? Math.max(sourceWidth, controlsWidth)
            : controlsWidth + (hasSource ? sourceWidth + 34 : 0)))
        height: Math.max(belowPile ? 60 : 78, (stacked ? source.height + 10 + controls.height
            : Math.max(source.height, controls.height)) + (belowPile ? 14 : 22))
        x: controller.cueCenter.x - width/2
        y: belowPile ? controller.trayHost.y + controller.trayHost.height + 6 : controller.cueCenter.y - height/2
        MouseArea { anchors.fill: parent }
        TextMetrics { id: sourceMeasure; font: source.font; text: source.plain }
        TextMetrics { id: shownMeasure; font: source.font; text: signalBar.shownName ? "展示"+signalBar.shownName : "" }
        TextMetrics { id: questionMeasure; font: question.font; text: question.plain }
        Text {
            id: source
            objectName: "chainQuestionSource"
            visible: chainQuestion.hasSource
            x: 20
            y: chainQuestion.stacked ? 11 : (parent.height-height)/2
            width: Math.max(1, parent.width-40-(chainQuestion.stacked ? 0 : chainQuestion.controlsWidth+34))
            readonly property string plain: signalBar.sourceName ? signalBar.sourceName+"的效果发动"
                : signalBar.chain && !signalBar.trigger && !signalBar.emptyResponse ? signalBar.question : ""
            textFormat: Text.StyledText
            function escaped(name) { return name.replace(/&/g,"&amp;").replace(/</g,"&lt;") }
            text: (signalBar.sourceName ? escaped(signalBar.sourceName)+'<font color="#e0ebf5">的效果发动</font>' : escaped(plain))
                + (signalBar.shownName ? '<br><font color="#a9c3df">展示</font><font color="#ffde99">'
                    +escaped(signalBar.shownName)+'</font>' : "")
            color: signalBar.sourceLink?.player ? Theme.opponent : Theme.own
            wrapMode: Text.Wrap
            font.pixelSize: 19; font.weight: Font.DemiBold
            lineHeight: 1.1
        }
        Rectangle {
            visible: chainQuestion.hasSource && !chainQuestion.stacked
            x: controls.x-17; y: (parent.height-height)/2
            width: 1; height: 42; color: "#45b6dafa"
        }
        Item {
            id: controls
            width: Math.min(parent.width-40, chainQuestion.controlsWidth)
            height: Math.max(question.implicitHeight,chainButtons.height)
            x: parent.width-20-width
            y: chainQuestion.stacked ? source.y+source.height+10 : (parent.height-height)/2
            Text {
                id: question
                objectName: "chainQuestionText"
                width: Math.max(1,parent.width-chainButtons.width-12)
                anchors.verticalCenter: parent.verticalCenter
                readonly property bool contextual: signalBar.responding && !signalBar.emptyResponse && !signalBar.chain && !signalBar.trigger
                readonly property string plain: signalBar.chain && !signalBar.trigger && !signalBar.emptyResponse
                    ? (signalBar.opponentChoice ? "对手是否连锁？" : "是否连锁？") : signalBar.question
                textFormat: contextual ? Text.StyledText : Text.PlainText
                text: contextual ? '<font color="#ffdb9f">' + signalBar.timing.replace(/&/g,"&amp;").replace(/</g,"&lt;")
                    + '</font>' + plain.slice(signalBar.timing.length) : plain
                wrapMode: Text.Wrap
                font.pixelSize: 21; font.weight: Font.DemiBold; color: Theme.text
            }
            Row {
                id: chainButtons
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10
                DuelPromptButton {
                    objectName: "chainYes"
                    visible: !signalBar.emptyResponse
                    text: "是"; primary: true
                    width: 76; height: 46
                    font.pixelSize: 20
                    beamInset: -3
                    property var serial
                    onPressed: serial = controller.request.serial
                    onClicked: controller.acceptChain(serial)
                }
                DuelPromptButton {
                    objectName: "chainDecline"
                    text: signalBar.emptyResponse ? "继续" : "否"
                    width: 76; height: 46
                    font.pixelSize: 20
                    beamInset: -3
                    property var serial
                    onPressed: serial = controller.request.serial
                    onClicked: if(serial === controller.request.serial) controller.declineChain()
                }
            }
        }
    }
    AbstractButton {
        id: pending
        objectName: "operationEffectsButton"
        readonly property int count: controller.mandatoryCount || controller.pendingEffects.length
        // 入口只预览前三张来源卡，完整列表仍由 openPendingEffects 按同一规则分组。
        readonly property var sources: controller.groupActions(controller.pendingEffects).slice(0,3)
        readonly property int cardWidth: 66
        readonly property int step: 30
        visible: count>0 && !controller.chainAsking && !controller.promptOpen && !controller.chainExpanded
        text: controller.mandatoryCount ? "待处理" : "适用效果"
        Accessible.name: text + " " + count + " 项"
        hoverEnabled: true
        focusPolicy: Qt.NoFocus
        // 自由行动的中央格留给阶段切换。响应时入口跟随透视后的中央格。
        width: cardWidth + Math.max(0,sources.length-1)*step + 12
        height: 108
        x: controller.commandRequest ? parent.width-width-24 : controller.cueCenter.x-width/2
        y: controller.commandRequest ? 78 : controller.cueCenter.y-height/2
        padding: 0
        property var pressedSerial
        onPressed: pressedSerial=controller.request.serial
        onClicked: if(pressedSerial===controller.request.serial)controller.openPendingEffects()
        background: null
        contentItem: Item {
            Repeater {
                model: pending.sources
                delegate: CardTile {
                    required property int index
                    required property var modelData
                    objectName: "pendingEffectCard-" + index
                    width: pending.cardWidth
                    height: Math.round(width*254/177)
                    x: (parent.width-width)/2 + (index-(pending.sources.length-1)/2)
                        * (pending.step + (pending.hovered ? 5 : 0))
                    anchors.verticalCenter: parent.verticalCenter
                    cardData: modelData.code ? client.cardInfo(modelData.code)
                        : ({code:0,kind:"hidden",name:"未公开卡片",known:false})
                    compact: true
                    showName: false
                    activatable: true
                    // 整叠是同一个入口，点到任何一张的边缘都只展开列表。
                    enabled: false
                }
            }
        }
    }
    // 外观按内容留白。只有操作按钮接收点击，面板边缘允许点到下方的卡。
    Item {
        id: cue
        objectName:"timingCue"
        // 场上保留可选卡和格子的高亮，文字和确认按钮与时点询问共用决斗盘。
        readonly property bool docked: !!controller.responseHost && !controller.classic
        parent: docked ? controller.responseHost : signalBar
        readonly property real preferredScale: controller.sizes.cue / 100
        // 极长的连锁卡名和空响应提示可能同时出现。先按目标字号排版，超高才等比收小。
        scale: docked && height>0 ? Math.min(preferredScale,Math.max(0,parent.height-12)/height) : preferredScale
        readonly property bool response:signalBar.responding
        readonly property bool yielding:!docked && (response || signalBar.direct)
            && (controller.menu.visible || !!controller.playField?.hoveredCenterCard?.visible)
        // 看卡时保留待响应的提示，但立即把鼠标交给卡片。
        readonly property bool dimmed:yielding && response
        readonly property int fadeTime:yielding ? 60 : 90
        opacity:dimmed ? 0.48 : yielding ? 0 : 1
        enabled:!yielding
        Behavior on opacity {NumberAnimation {duration:cue.fadeTime;easing.type:Easing.OutQuad}}
        readonly property bool hasActions:actions.width>0
        visible:signalBar.visible && !controller.trayOpen && !pending.count && (signalBar.direct
            || (response && (!controller.classic || signalBar.mandatory || (controller.hiddenChoices && !controller.chainAsking))))
        TextMetrics {id:questionSize;font:questionLabel.font;text:questionLabel.text}
        TextMetrics {id:contextSize;font:contextLabel.font;text:contextLabel.text}
        TextMetrics {id:detailSize;font:detailLabel.font;text:signalBar.detail}
        readonly property real detailWidth:signalBar.detail ? Math.ceil(detailSize.advanceWidth)+10 : 0
        readonly property real textWidth:Math.ceil(Math.max(questionSize.advanceWidth+detailWidth,contextSize.advanceWidth,
            signalBar.sourceLink ? sourceLine.naturalWidth : 0))
        readonly property real side:22
        readonly property real contextHeight:signalBar.sourceLink ? sourceLine.height+(signalBar.question ? 3 : 0)
            : signalBar.context ? Math.ceil(contextSize.height)+3 : 0
        // 卡名与效果分行时，优先收紧上下留白，给右键提示留足空间。
        readonly property bool stacked: docked && (signalBar.sourceLink ? sourceLine.split || !!signalBar.question : !!signalBar.context)
        readonly property real topPad:stacked ? 4 : 12
        readonly property real rowGap:response ? 8 : 5
        readonly property real bottomPad:stacked ? 4 : 10
        // 回退字体的汉字可能很窄，按按钮所需宽度保留操作空间。
        readonly property real actionInset:14
        readonly property real minActionWidth:actions.pair ? (docked ? 154 : 118) : hasActions ? 96 : 0
        readonly property real contentWidth:Math.max(textWidth+2*side,minActionWidth+2*actionInset)
        readonly property real responseLimit:Math.min(docked ? 800 : 440,Math.max(120,
            (docked ? controller.trayHost.width-(controller.chainInset ? 244 : 72) : signalBar.width-24)/preferredScale))
        width:Math.min(Math.ceil(contentWidth),docked || response ? responseLimit : 296)
        height:questionRow.height+contextHeight
            + (hasActions ? topPad+rowGap+actions.height+bottomPad : 2*topPad)
        x:(docked ? parent.width/2 : controller.cueCenter.x)-width/2
        y:(docked ? parent.height/2 : controller.cueCenter.y)-height/2
        // 标题和背景不接收点击，按钮继续按相邻卡片的实际范围避让。
        DuelPromptFrame {
            id:backdrop
            visible: !cue.docked
            objectName:"timingShadow"
            // 叠加父级的 48% 后，底色仅保留 16%。
            opacity:cue.dimmed ? 1/3 : 1
            Behavior on opacity {NumberAnimation {duration:cue.fadeTime;easing.type:Easing.OutQuad}}
            anchors.centerIn:parent
            fadeWidth:cue.response ? 48 : 24
            width:parent.width+(cue.response ? 2*fadeWidth-cue.side : 24)
            height:parent.height
            accent:cue.response ? Theme.gold : Theme.own
            // 只展开底色。重复悬停、切换菜单和倒计时刷新不重播，也不移动点击范围。
            readonly property int responseSerial:cue.response ? signalBar.request.serial ?? -1 : -1
            onResponseSerialChanged: {
                spread.stop()
                if(responseSerial>=0 && signalBar.decoration)spread.restart()
                else stretch.xScale=1
            }
            transform:Scale {id:stretch;origin.x:backdrop.width/2}
            NumberAnimation {
                id:spread;target:stretch;property:"xScale"
                from:Math.max(0.76,cue.width/backdrop.width);to:1;duration:90;easing.type:Easing.OutCubic
            }
        }
        DockAccent {
            visible: cue.docked
            anchors.centerIn: parent
            width: parent.width
            reach: controller.chainInset ? 28 : 92
            progress: stretch.xScale
            ink: cue.response ? Theme.gold : Theme.own
        }
        Column {
            x:cue.side
            width:Math.max(0,parent.width-2*x)
            spacing:3
            y:cue.hasActions ? Math.min(cue.topPad,actions.y-height-5) : (parent.height-height)/2
            Item {
                id:sourceLine
                objectName:"chainSource"
                enabled:false
                visible:!!signalBar.sourceLink
                anchors.horizontalCenter:parent.horizontalCenter
                readonly property color ink:signalBar.sourceLink?.player ? Theme.opponent : Theme.own
                // 先按整句测量，不用换行后的宽度反推布局。卡名略微缩小仍放不下时，整段效果文字另起一行。
                TextMetrics {id:nameSize;font:sourceTitle.font;text:sourceTitle.text}
                TextMetrics {id:compactName;font.pixelSize:cue.docked ? 24 : 18;font.bold:true;text:sourceTitle.text}
                readonly property real labelWidth:Math.ceil(nameSize.advanceWidth)+rank.width
                readonly property bool split:Math.ceil(compactName.advanceWidth)+rank.width+suffix.width > cue.responseLimit-2*cue.side
                readonly property real naturalWidth:split ? Math.max(labelWidth,suffix.width) : labelWidth+suffix.width
                readonly property real titleHeight:Math.max(sourceTitle.height,rank.height)
                width:Math.min(parent.width,naturalWidth)
                height:split ? titleHeight+suffix.height+1 : Math.max(titleHeight,suffix.height)
                Text {
                    id:rank
                    objectName:"chainSourceRank"
                    text:signalBar.sourceLink?.number>1 ? "C"+signalBar.sourceLink.number+"  " : ""
                    color:sourceLine.ink
                    font.pixelSize:cue.docked ? 20 : 14;font.bold:true
                    y:(sourceLine.titleHeight-height)/2
                }
                Text {
                    id:sourceTitle
                    objectName:"chainSourceName"
                    text:signalBar.sourceName;textFormat:Text.PlainText
                    x:rank.width
                    width:Math.max(0,parent.width-x-(sourceLine.split ? 0 : suffix.width))
                    fontSizeMode:Text.HorizontalFit;minimumPixelSize:14
                    maximumLineCount:1;elide:Text.ElideRight
                    horizontalAlignment:Text.AlignHCenter
                    font.pixelSize:cue.docked ? 31 : 20;font.bold:true
                    color:sourceLine.ink
                }
                Text {
                    id:suffix
                    objectName:"chainSourceEffect"
                    text:signalBar.sourceName ? "的"+signalBar.effectNumber+"效果发动" : "效果发动"
                    font.pixelSize:cue.docked ? 24 : 17;font.weight:cue.docked ? Font.Bold : Font.DemiBold
                    color:signalBar.sourceName ? Theme.gold : sourceLine.ink
                    x:sourceLine.split ? (parent.width-width)/2 : parent.width-width
                    y:sourceLine.split ? sourceLine.titleHeight+1 : (parent.height-height)/2
                }
            }
            Text {
                width:parent.width
                id:contextLabel
                objectName:"timingContext"
                visible:text.length>0 && !signalBar.sourceLink
                text:signalBar.context
                color:cue.docked ? Theme.own : "#bed6ee"
                font.pixelSize:cue.docked ? 21 : 14
                style:Text.Raised;styleColor:"#050c1a"
                horizontalAlignment:Text.AlignHCenter
                elide:Text.ElideRight
            }
            Item {
                id:questionRow
                visible:height>0
                width:parent.width
                height:signalBar.question ? Math.ceil(questionSize.height) : 0
                Text {
                    id:questionLabel
                    objectName:"timingQuestion"
                    width:Math.max(0,parent.width-cue.detailWidth)
                    x:Math.max(0,(width-questionSize.advanceWidth)/2)
                    anchors.verticalCenter:parent.verticalCenter
                    text:signalBar.question
                    font.pixelSize:cue.docked ? (signalBar.sourceLink ? 20 : 30) : cue.response ? 19 : 18
                    font.weight:cue.docked ? Font.Bold : Font.DemiBold
                    color:signalBar.mandatory ? Theme.gold : cue.response ? "#fff4db" : "#e6faff";style:Text.Raised;styleColor:"#050c1a"
                    fontSizeMode:Text.HorizontalFit;minimumPixelSize:14
                    elide:Text.ElideRight
                }
                Text {
                    id:detailLabel
                    objectName:"timingDetail"
                    anchors.baseline:questionLabel.baseline
                    x:questionLabel.x+Math.min(questionLabel.width,questionSize.advanceWidth)+10
                    text:signalBar.detail
                    font.pixelSize:cue.docked ? 24 : 15;font.weight:Font.DemiBold
                    color:Theme.own;style:Text.Raised;styleColor:"#050c1a"
                }
            }
        }
        Row {
            id:actions
            x:(parent.width-width)/2
            // 空间紧张时只收紧按钮的点击范围，文字和外框不随格子缩小。
            readonly property real available:Math.max(0,Math.min(parent.width-2*cue.actionInset,
                !cue.docked && controller.narrowCue ? (controller.cellWidth-4)/cue.scale : Infinity))
            y:Math.min(parent.height-height-cue.bottomPad, cue.docked ? Infinity : parent.height/2+controller.cellWidth*0.46/cue.scale-height)
            spacing:actions.pair && actions.available<90 ? 3 : 6
            readonly property int labelSize:cue.docked ? 18 : actions.pair && available<90 ? 12 : 14
            readonly property bool pair:signalBar.responding ? controller.hiddenChoices && !!controller.declineOption
                : controller.request.cancelable===true && controller.canConfirm
            component TimingButton: UiButton {
                id:button
                // 未收到悬停事件时，也让卡面优先接收点击。
                containmentMask:QtObject {
                    function contains(point:point):bool {
                        return point.x>=0 && point.x<button.width && point.y>=0 && point.y<button.height
                            && (cue.docked || !controller.playField?.overCenterMonster(button,point))
                    }
                }
                height:cue.docked ? 36 : 31
                width:actions.pair ? (actions.available-actions.spacing)/2 : Math.min(102,actions.available)
                font.pixelSize:actions.labelSize
                font.weight:Font.DemiBold
                leftPadding:1;rightPadding:1
                property int pressedSerial:-1
                signal accepted()
                onPressed:pressedSerial=controller.request.serial
                onClicked:if(pressedSerial===controller.request.serial)accepted()
                property bool rightClick:false
                property bool rightClickUndo:false
                TextMetrics {id:actionText;font:button.font;text:button.text}
                readonly property bool showMouse:(rightClick || rightClickUndo) && width>=Math.ceil(actionText.advanceWidth)+23
                readonly property bool lit:hovered || activeFocus
                Accessible.description:rightClickUndo ? "右键撤回上一张素材" : rightClick ? "右键"+text : ""
                background:Rectangle {
                    visible: !cue.docked
                    radius:height/2
                    color:button.down ? "#9a27415a" : button.lit ? "#503d6281" : "transparent"
                    border.color:button.activeFocus ? Theme.own : "transparent"
                }
                DockFace {
                    anchors.fill: parent; z: -1
                    visible: cue.docked
                    ink: button.primary ? Theme.own : Theme.gold
                    primary: button.primary
                }
                contentItem:DuelActionLabel {
                    text:button.text
                    font:button.font
                    showMouse:button.showMouse
                    mouseColor:button.primary ? "#95e9f4" : "#ffd47b"
                    mouseOpacity:cue.response && !button.lit ? 0.82 : 1
                    color:cue.docked && button.primary ? Theme.primaryInk : button.lit ? "#fffdf5" : button.primary ? "#a3f1ef" : cue.response ? Theme.secondary : "#f5d699"
                }
            }
            TimingButton {
                objectName:"hiddenChainChoices";text:"选卡"
                visible:signalBar.responding && controller.hiddenChoices
                primary:true
                onAccepted:controller.showChoices()
            }
            DuelActionLabel {
                id:declineHint
                objectName:"chainNo"
                enabled:false
                text:signalBar.emptyResponse ? "继续" : actions.pair ? "跳过" : signalBar.chain && !signalBar.trigger ? "不连锁" : "不发动"
                visible:signalBar.responding && !!controller.declineOption
                height:31
                width:Math.max(implicitWidth+2,actions.pair ? (actions.available-actions.spacing)/2 : Math.min(102,actions.available))
                font.pixelSize:actions.labelSize
                Accessible.name:"右键"+text
            }
            TimingButton {
                objectName:"directCancel"
                rightClick:controller.selectionShortcut==="cancel"
                rightClickUndo:!controller.request.finishable && ["draft","undo","unselect"].includes(controller.selectionShortcut)
                text:controller.request.finishable ? "完成" : "取消"
                visible:signalBar.direct && controller.request.cancelable===true
                primary:controller.request.finishable===true
                onAccepted:controller.cancelSelection()
            }
            TimingButton {
                objectName:"directConfirm"
                visible:signalBar.direct && controller.canConfirm
                text:"确认";primary:true
                onAccepted:controller.confirm()
            }
        }
    }
}
