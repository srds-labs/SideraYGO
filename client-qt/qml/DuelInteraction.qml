import "Theme.js" as Theme
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// 展示层只保存服务器选项索引；卡名、位置与视觉排列不能替代响应索引。
Item {
    id: interaction
    property point presentationCenter: Qt.point(width / 2, height / 2)
    property var session: client.session
    property var ownExtraCards: []
    required property real handCardHeight
    readonly property var request: session.request
    readonly property var options: request.options || []
    readonly property bool commandRequest: request.message === 10 || request.message === 11
    readonly property bool chainRequest: request.message === 16
    readonly property var declineOption: chainRequest ? options.find(o => o.decline === true) : undefined
    property int acceptedChainSerial: -1
    readonly property bool chainChoosing: chainRequest && (!declineOption || acceptedChainSerial === request.serial)
    readonly property bool actionRequest: commandRequest || chainChoosing
    readonly property var chainOptions: chainRequest ? options.filter(o => !o.decline) : []
    readonly property bool cardRequest: [15, 20, 23, 25, 26].indexOf(request.message) >= 0
    readonly property bool placeRequest: (request.message === 18 || request.message === 24)
        && options.every(o => (o.location === 4 && o.sequence < 7) || (o.location === 8 && o.sequence < 6))
        // 共享额外区的双方索引同时出现时，保留列表以免一个格子吞掉另一种选择。
        && !options.some(o => o.location === 4 && o.sequence >= 5 && options.some(other =>
            other.location === 4 && other.relativePlayer !== o.relativePlayer && other.sequence === 11 - o.sequence))
    readonly property bool handlesRequest: commandRequest || chainRequest || cardRequest || placeRequest
    readonly property bool needsGallery: cardRequest && selectionNeedsGallery()
    readonly property var phaseOptions: commandRequest ? options.filter(o => o.phase !== undefined) : []
    readonly property var utilityOptions: commandRequest ? options.filter(o => !o.location && o.phase === undefined) : []
    readonly property var operationOptions: (commandRequest || chainRequest) ? options.filter(o=>o.operationEffect) : []
    readonly property bool canConfirm: (cardRequest || placeRequest) && request.message !== 26 && selected.length >= request.min && selected.length <= request.max
        && (request.message !== 23 || session.sumSelectionValid(request.serial, selected))
        && (request.message !== 20 || session.tributeSelectionValid(request.serial, selected))
    property var selected: []
    property var menuOptions: []
    property int menuSerial: -1
    property point menuOrigin: Qt.point(0, 0)
    property var galleryOptions: []
    property int gallerySerial: -1
    readonly property alias menu: cardMenu
    readonly property alias gallery: cardGallery
    readonly property alias extraDeck: extraDeckDialog
    readonly property bool promptOpen: cardGallery.visible || cardMenu.visible || chainQuestion.visible || extraDeckDialog.visible

    function selectionNeedsGallery() {
        if(request.message === 25) return true
        // 侧栏能直接点击，不代表选卡请求可以省略原版的候选面板。
        // SELECT_CARD / UNSELECT 的 0xf1 包括卡组、墓地、除外、额外和叠放素材。
        if(request.message === 15 || request.message === 26) {
            if(options.some(o => (o.location & 0xf1) !== 0 || !onBoard(o))) return true
            for(const player of [0,1]) {
                const hand = client.scene[player === 0 ? "ownHand" : "opponentHand"] || []
                if(hand.length >= 10 && options.filter(o => o.location === 2 && o.relativePlayer === player).length > 1) return true
            }
            return false
        }
        if(request.message === 23) return options.some(o => (o.location & 0xe) === 0 || !onBoard(o))
        return options.some(o => !onBoard(o))
    }

    function onBoard(option) {
        return !!option.instance && (option.location === 2 || option.location === 4
            || (option.location === 8 && option.sequence <= 5) || option.location === 16 || option.location === 32
            || (option.location === 64 && (client.scene[option.relativePlayer === 1 ? "opponentExtra" : "ownExtra"] || [])
                .some(c => c.instance === option.instance && (option.relativePlayer === 0 || (c.faceDown === false && c.known && c.code > 0)))))
    }
    function optionsFor(instance) { return options.filter(o => o.instance === instance && instance > 0) }
    function selectable(instance) { return (commandRequest || chainRequest || cardRequest) && optionsFor(instance).length > 0 }
    // 原版只有连锁选择将手牌/场上候选标为 is_selectable；普通指令只设置 cmdFlag。
    function activatable(instance) {
        return chainRequest && optionsFor(instance).some(o => !o.operationEffect && !o.decline
            && [2,4,8].indexOf(o.location) >= 0)
    }
    function zoneActivatable(player, location) {
        // 卡堆按区域提示，候选卡不必位于最上层；普通阶段的特殊召唤也会点亮区域。
        return (commandRequest || chainRequest) && [1,16,32,64].indexOf(location) >= 0
            && options.some(o => o.relativePlayer === player && o.location === location && !o.operationEffect && !o.decline
                && (chainRequest || o.action === "特殊召唤" || (location !== 1 && o.action === "发动效果")))
    }
    function chosen(instance) {
        return cardRequest && (optionsFor(instance).some(o => selected.indexOf(o.index) >= 0 || o.alreadySelected)
            || (request.requiredCards || []).some(o => o.instance === instance && instance > 0))
    }
    function attackable(instance) {return commandRequest && optionsFor(instance).some(o=>o.action==="攻击")}
    function pendulumActivatable(card,sequence) {
        return commandRequest && (Number(card.type)&0x1000000)!==0 && !card.equipped
            && sequence===(client.session.info.rule>=4?0:6) && optionsFor(card.instance).some(o=>o.action==="特殊召唤")
    }
    function placeOption(relativePlayer, location, sequence) {
        if(!placeRequest) return -1
        const match = options.find(o => o.relativePlayer === relativePlayer && o.location === location && o.sequence === sequence)
        return match ? match.index : -1
    }
    function placeChosen(relativePlayer, location, sequence) {
        return selected.indexOf(placeOption(relativePlayer, location, sequence)) >= 0
    }
    function send(index, serial) { return session.answer(serial, [index]) }
    function toggle(index) {
        if(!options.some(o => o.index === index)) return
        if(request.message === 26) { send(index, request.serial); return }
        let next = selected.slice()
        const at = next.indexOf(index)
        if(at >= 0) next.splice(at, 1)
        else if(next.length < request.max) next.push(index)
        selected = next
        if(at<0) {
            if(request.message === 20 || request.message === 23) {
                if(session.materialSelectionComplete(request.serial,next)) confirm()
            } else if(next.length === request.max || (request.message === 15 && next.length === options.length)) confirm()
        }
    }
    function confirm() { if(canConfirm) session.answer(request.serial, selected) }
    function activatePlace(relativePlayer, location, sequence) {
        const index = placeOption(relativePlayer, location, sequence)
        if(index >= 0) toggle(index)
    }
    function activateCard(instance, anchor) {
        if(!actionRequest && !cardRequest) return
        activateOptions(optionsFor(instance), anchor)
    }
    function activateOptions(choices, anchor) {
        if(!choices.length) return
        if(actionRequest || choices.length > 1) {
            const order={"发动效果":0,"通常召唤":1,"特殊召唤":2,"盖放怪兽":3,"盖放魔陷":4,"改变表示":5,"攻击":6}
            const rank=o => o.operationEffect ? 8 : (order[o.action] === undefined ? 7 : order[o.action])
            const ordered = choices.slice().sort((a,b)=>rank(a)-rank(b) || a.index-b.index)
            menuOptions = ordered.map(option => {
                const peers=ordered.filter(other=>other.action===option.action)
                return peers.length>1 && !option.description
                    ? Object.assign({},option,{description:"选项 "+(peers.indexOf(option)+1)+"（描述未收录）"}) : option
            })
            menuSerial = request.serial
            menuOrigin = anchor ? anchor.menuPoint(interaction) : Qt.point(width / 2, height / 2)
            cardMenu.open()
        } else toggle(choices[0].index)
    }
    function activateZone(relativePlayer, location) {
        if(relativePlayer === 0 && location === 64 && ownExtraCards.length) {
            extraDeckDialog.requestSerial = request.serial
            extraDeckDialog.open()
            return
        }
        if(!actionRequest) return
        const choices = options.filter(o => o.relativePlayer === relativePlayer && o.location === location)
        if(!choices.length) return
        galleryOptions = choices
        gallerySerial = request.serial
        cardGallery.open()
    }
    function zoneSelectable(relativePlayer, location) {
        return (commandRequest || chainRequest) && (relativePlayer === 0 || relativePlayer === 1) && location > 0
            && options.some(o => o.relativePlayer === relativePlayer && o.location === location)
    }
    function cancelOrFinish() {
        if(extraDeckDialog.visible) { extraDeckDialog.close(); return }
        if(request.message === 12 || request.message === 13) { session.answer(request.serial, [1]); return }
        if(cardMenu.visible) { cardMenu.close(); return }
        if(chainRequest) {
            if(cardGallery.visible) { cardGallery.close(); return }
            if(declineOption) {
                // 淡出期间 visible 仍为 true；按选择状态判断，避免右键误发“不连锁”。
                if(chainChoosing) askChain()
                else declineChain()
            }
            return
        }
        if(commandRequest) { cardGallery.close(); return }
        if(cardRequest && request.message !== 26 && selected.length && canConfirm) { confirm(); return }
        if(handlesRequest && request.cancelable && (!selected.length || request.message === 26)) session.cancelRequest(request.serial)
    }
    function showChoices() {
        if(cardRequest || chainChoosing) {
            galleryOptions = chainChoosing ? chainOptions : options
            gallerySerial = request.serial
            cardGallery.open()
        }
    }
    function askChain() {
        if(!chainRequest || !declineOption) return
        acceptedChainSerial = -1
        cardMenu.close(); cardGallery.close()
        chainQuestion.requestSerial = request.serial
        chainQuestion.questionText = request.title || "是否要进行连锁？"
        chainQuestion.open()
    }
    function acceptChain() {
        if(!chainRequest || chainQuestion.requestSerial !== request.serial) return
        acceptedChainSerial = request.serial
        chainQuestion.close()
        // 叠放素材等不能直接点到的卡片沿用原版的卡图选卡面板。
        if(chainOptions.some(o => !onBoard(o) && o.location !== 1 && o.location !== 64)) showChoices()
    }
    function declineChain() {
        if(chainRequest && declineOption) send(declineOption.index, request.serial)
    }
    function syncRequest() {
        extraDeckDialog.close()
        selected = []
        acceptedChainSerial = -1
        chainQuestion.close()
        cardMenu.close()
        cardGallery.close()
        galleryOptions = []
        if(request.message === 26 && request.finishable && !options.some(o => !o.alreadySelected)) {
            session.cancelRequest(request.serial)
            return
        }
        if(chainRequest) {
            if(declineOption) askChain()
            else if(chainOptions.some(o => !onBoard(o) && o.location !== 1 && o.location !== 64)) showChoices()
        }
        if(needsGallery) showChoices()
    }
    onRequestChanged: Qt.callLater(syncRequest)
    Component.onCompleted: Qt.callLater(syncRequest)
    ExtraDeckDialog {
        id: extraDeckDialog
        parent: interaction
        presentationCenter: interaction.presentationCenter
        cards: interaction.ownExtraCards
        tileHeight: interaction.handCardHeight
        choices: interaction.actionRequest || interaction.cardRequest
            ? interaction.options.filter(o => o.relativePlayer === 0 && o.location === 64 && !o.decline) : []
        onChosen: (options, anchor) => {
            if(requestSerial !== interaction.request.serial || !opened) return
            if(options.length > 1) {
                interaction.activateOptions(options, anchor)
            } else if(interaction.actionRequest) {
                interaction.send(options[0].index, requestSerial)
            } else if(interaction.cardRequest) {
                interaction.toggle(options[0].index)
                close()
            }
        }
    }
    UiButton {
        objectName: "operationEffectsButton"
        anchors.right: parent.right;anchors.top: parent.top;anchors.rightMargin: 24;anchors.topMargin: 78
        visible: interaction.operationOptions.length>0
        enabled: interaction.actionRequest
        text: "适用效果 · " + interaction.operationOptions.length
        onClicked: {interaction.galleryOptions=interaction.operationOptions;interaction.gallerySerial=interaction.request.serial;cardGallery.open()}
        SelectionOutline {anchors.fill: parent;accent: Theme.available}
    }

    AnimatedDialog {
        id: chainQuestion
        objectName: "chainQuestion"
        property int requestSerial: -1
        property string questionText: ""
        parent: interaction
        presentationCenter: interaction.presentationCenter
        width: Math.min(440, interaction.width - 24)
        title: "连锁确认"
        onOpened: client.playUiSound("question")
        modal: false
        closePolicy: Popup.NoAutoClose
        ColumnLayout {
            width: parent.width
            Label { objectName: "chainQuestionText"; Layout.fillWidth: true; text: chainQuestion.questionText; wrapMode: Text.Wrap }
            RowLayout {
                UiButton { objectName: "chainYes"; primary: true; text: "是"; onClicked: interaction.acceptChain() }
                UiButton {
                    objectName: "chainNo"; text: "否"
                    onClicked: if(chainQuestion.requestSerial === interaction.request.serial) interaction.declineChain()
                }
            }
        }
        rightClickEnabled: true
        onRightClicked: if(requestSerial === interaction.request.serial)interaction.cancelOrFinish()
    }
    Popup {
        id: cardMenu
        objectName: "cardActionMenu"
        parent: interaction
        width: 240
        padding: 5
        background: Rectangle { radius: 8; color: Theme.panelRaised; border.color: Theme.border }
        x: Math.max(8, Math.min(interaction.width-width-8, interaction.menuOrigin.x-width/2))
        y: Math.max(8, Math.min(interaction.height-implicitHeight-8, interaction.menuOrigin.y-implicitHeight))
        closePolicy: Popup.CloseOnPressOutside
        enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 120 } }
        exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 80 } }
        MouseArea {
            parent: cardMenu.contentItem.parent; anchors.fill: parent; z: 10000
            acceptedButtons: Qt.RightButton
            onClicked: cardMenu.close()
        }
        contentItem: Column {
            spacing: 2
            Repeater {
                model: interaction.menuOptions
                delegate: ItemDelegate {
                    id: menuOption
                    required property var modelData
                    background: Rectangle { radius: 5; color: menuOption.down ? Theme.buttonDown : menuOption.hovered ? Theme.buttonHover : "transparent" }
                    objectName: "cardAction-" + modelData.index
                    width: cardMenu.availableWidth
                    height: Math.max(36, menuLabel.implicitHeight + 16)
                    contentItem: Text {
                        id: menuLabel
                        text: (modelData.action || modelData.label) + (modelData.description ? " · " + modelData.description : "")
                        color: Theme.text; wrapMode: Text.Wrap; font.pixelSize: 14
                    }
                    onClicked: {
                        client.playUiSound("button")
                        if(interaction.menuSerial !== interaction.request.serial) return
                        cardMenu.close()
                        if(interaction.actionRequest) interaction.send(modelData.index, interaction.menuSerial)
                        else interaction.toggle(modelData.index)
                    }
                }
            }
        }
    }
    AnimatedDialog {
        id: cardGallery
        objectName: "cardChoiceGallery"
        parent: interaction
        presentationCenter: interaction.presentationCenter
        width: Math.min(760, interaction.width - 24)
        height: Math.min(470, interaction.height - 24)
        title: interaction.actionRequest ? "选择要操作的卡片" : (interaction.request.title || "选择卡片")
        modal: false
        closePolicy: Popup.NoAutoClose
        ColumnLayout {
            anchors.fill: parent
            Label { visible: !interaction.actionRequest; text: "已选 " + interaction.selected.length + " / " + (interaction.request.max || 0); color: Theme.own }
            Label {
                Layout.fillWidth: true; wrapMode: Text.Wrap
                visible: (interaction.request.requiredCards || []).length > 0
                text: "必选：" + (interaction.request.requiredCards || []).map(c => c.label).join("、")
                color: Theme.secondary
            }
            GridView {
                id: galleryGrid
                Layout.fillWidth: true; Layout.fillHeight: true
                clip: true; cellWidth: 136; cellHeight: 206
                model: interaction.galleryOptions
                ScrollBar.vertical: ScrollBar {}
                delegate: Column {
                    id: galleryCard
                    required property var modelData
                    width: 128; spacing: 6; topPadding: 6
                    CardTile {
                        objectName: "galleryCard-" + galleryCard.modelData.index
                        width: 112; height: width * 254 / 177
                        anchors.horizontalCenter: parent.horizontalCenter
                        cardData: galleryCard.modelData.code ? client.cardInfo(galleryCard.modelData.code)
                            : ({code: 0, kind: "hidden", name: "未公开卡片", known: false, empty: false})
                        chosen: interaction.selected.indexOf(galleryCard.modelData.index) >= 0 || galleryCard.modelData.alreadySelected === true
                        selectable: true; compact: true
                        ToolTip.text: galleryCard.modelData.description || galleryCard.modelData.label || ""
                        onHoveredChanged: if(hovered && galleryCard.modelData.code) client.inspectCode(galleryCard.modelData.code)
                        onClicked: {
                            if(interaction.gallerySerial !== interaction.request.serial) return
                            if(interaction.actionRequest) interaction.send(galleryCard.modelData.index, interaction.gallerySerial)
                            else interaction.toggle(galleryCard.modelData.index)
                        }
                    }
                    Label {
                        width: parent.width; horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight; font.pixelSize: 12
                        text: (interaction.request.message === 25 && interaction.selected.indexOf(galleryCard.modelData.index) >= 0
                            ? (interaction.selected.indexOf(galleryCard.modelData.index) + 1) + ". " : "")
                            + (galleryCard.modelData.action || galleryCard.modelData.label)
                    }
                }
            }
            Label { Layout.fillWidth: true; text: interaction.session.error || ""; visible: text.length > 0; color: Theme.error; wrapMode: Text.Wrap }
            RowLayout {
                UiButton { primary: true; text: "确认选择"; visible: !interaction.actionRequest; enabled: interaction.canConfirm; onClicked: interaction.confirm() }
                UiButton { text: interaction.request.cancelLabel || "取消"; visible: interaction.request.cancelable === true; onClicked: interaction.session.cancelRequest(interaction.request.serial) }
                Item { Layout.fillWidth: true }
                UiButton { text: "返回场地"; onClicked: cardGallery.close() }
            }
        }
        rightClickEnabled: true
        onRightClicked: if(interaction.gallerySerial === interaction.request.serial)interaction.cancelOrFinish()
    }
}
