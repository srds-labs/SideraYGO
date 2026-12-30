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
    // 询问按最新场面判断，不能取退场动画中保留的旧牌桌。
    property var requestScene: playField?.scene || ({})
    property Item trayHost: interaction
    property real trayBaseHeight: 178
    property Item responseHost
    property Item chainMarkers
    property bool classic: false
    property var acceptedSerial: null
    readonly property bool chainAsking: classic && chainRequest && !!declineOption
        && acceptedSerial !== request.serial
    function acceptChain(serial, cardChosen = false) {
        if (!chainAsking || serial !== request.serial) return
        if (!cardChosen && readingPile) pileTray.close()
        acceptedSerial = serial
        // 已点到具体卡片时直接沿用它的操作菜单，不再弹出整组候选。
        if (!cardChosen && hiddenChoices) showChoices()
    }
    property Item edgeHost
    readonly property real responseWidth: positions.visible ? positions.width
        : replyWait.visible ? Math.ceil(replyWait.width*replyWait.scale) : turnSignal.responseWidth
    property real chainInset: 0
    property var targetHints: []
    property bool deckChoices: false
    readonly property bool trayOpen: cardGallery.opened || pileTray.opened
    readonly property bool readingPile: pileTray.visible && pileTray.newestFirst
    readonly property bool questionBelowPile: readingPile && !cardMenu.visible && !effectPicker.visible
        && (chainAsking || request.message === 12 || request.message === 13)
    readonly property bool chainPromptVisible: turnSignal.chainPromptVisible
    // 只标出眼前要回答的询问。自由行动、临时翻看卡堆和展开连锁都不催促玩家。
    readonly property bool dockNeedsInput: request.serial !== undefined && !commandRequest
        && (positions.visible || turnSignal.dockPromptVisible
            || ((deckChoices || cardGallery.visible) && gallerySerial === request.serial)
            || (pileTray.visible && pileTray.requestSerial === request.serial && chainRequest && pileTray.choices.length > 0))
    readonly property bool revealRequest: request.localOnly === true && !!request.revealedCards?.length
    required property real handCardHeight
    property bool suspended: false
    readonly property var request: suspended ? ({}) : session.request
    // 显示和点选共用同一组可行候选。保留原始 index，答复仍按服务器的完整列表编号。
    readonly property var materialSelection: request.mode==="sum" || request.mode==="tribute"
        ? session.materialSelection(request.serial,selected) : null
    readonly property var options: materialSelection?.options ?? request.options ?? []
    readonly property string sumProgress: {
        if(request.mode!=="sum" || request.materialHint===512 || !materialSelection)return ""
        const {total,upper}=materialSelection
        if(total===undefined)return "合计 = "+request.sumTarget
        const current=upper>total ? total+"–"+upper : total
        return "合计 "+current+" / "+request.sumTarget+(request.sumMode ? "+" : "")
    }
    readonly property bool commandRequest: request.message === 10 || request.message === 11
    readonly property bool chainRequest: request.message === 16
    readonly property var declineOption: chainRequest ? options.find(o => o.decline === true) : undefined
    property Item stage: interaction
    property Item playField
    property bool waiting:false
    property bool showSignal:true
    property point cueCenter:presentationCenter
    property real cellWidth:120
    property bool extraOccupied:false
    readonly property bool narrowCue:extraOccupied || (placeRequest && options.some(o=>o.location===4 && o.sequence>=5))
    property string phaseName:""
    property real clockWidth:160
    property real handCenterY: stage.height - 56
    property var sizes: Theme.duelSizes
    readonly property bool actionRequest: commandRequest || chainRequest
    function hiddenChoice(o) { return o.location!==1 && o.location!==64 && !onBoard(o) }
    readonly property bool hiddenChoices: !pendingEffects.length && chainOptions.some(hiddenChoice)
    readonly property var chainOptions: chainRequest ? options.filter(o => !o.decline) : []
    readonly property bool cardRequest: [15, 20, 23, 25, 26].indexOf(request.message) >= 0
    // 选卡标题末行是数量或合计要求，之前才是本次脚本提示。没有提示时不能从卡名或来源猜测去向。
    readonly property string selectionPurpose: {
        if (request.message !== 15 && !sumProgress) return ""
        const hint = (request.title || "").split("\n").slice(0,-1).join(" ").trim()
        return hint.replace(/^请选择要(.+)的卡片?$/, "$1")
    }
    readonly property bool placeRequest: (request.message === 18 || request.message === 24)
        && options.every(o => (o.location === 4 && o.sequence < 7) || (o.location === 8 && o.sequence < 6))
        // 共享额外区的双方索引同时出现时，保留列表以免一个格子吞掉另一种选择。
        && !options.some(o => o.location === 4 && o.sequence >= 5 && options.some(other =>
            other.location === 4 && other.relativePlayer !== o.relativePlayer && other.sequence === 11 - o.sequence))
    // 选区答复到下一次询问之间会短暂无请求，只让紧随其后的表示形式使用这次落点。
    property var lastZone: null
    readonly property bool positionRequest: request.mode==="position" && options.length>0
    readonly property var positionPreview: positions.visible && lastZone && positions.hoveredOption?.hovered
        ? positions.hoveredOption : null
    readonly property bool handlesRequest: revealRequest || commandRequest || chainRequest || cardRequest || placeRequest || positionRequest
    readonly property bool needsGallery: cardRequest && selectionNeedsGallery()
    readonly property bool directSelection: placeRequest || (cardRequest && !needsGallery)
    readonly property var phaseOptions: commandRequest ? options.filter(o => o.phase !== undefined) : []
    readonly property var shuffleOption: request.message === 11 ? options.find(o => o.shuffleHand) : undefined
    // 适用效果可能没有可点击的来源。结束阶段还要收齐本次询问中的必发和重置，
    // 不能仅凭整组不可跳过就把手里的自由时点也算成必发。
    readonly property var pendingEffects: {
        if(!actionRequest)return []
        if(!options.some(o=>o.operationEffect || (playField?.phase===512 && o.mandatoryEffect)))return []
        // 同时有叠放素材等无法从桌面选择的候选时，保留它们的入口。
        return options.filter(o=>o.operationEffect || o.mandatoryEffect || (chainRequest && !o.decline && hiddenChoice(o)))
    }
    readonly property int mandatoryCount: pendingEffects.filter(o=>o.mandatoryEffect).length
    readonly property bool canConfirm: (cardRequest || placeRequest) && request.message !== 26 && selected.length >= request.min && selected.length <= request.max
        && (!materialSelection || materialSelection.valid===true)
    // 能提前结束才显示确认。允许空选时保留放弃入口。
    readonly property bool canFinishEarly: canConfirm
        && (!selected.length || selected.length < Math.min(request.max, options.length))
    property var selected: []
    // 预选按点击顺序保存实例号，协议中的调整则由可行组合的首项确定。
    property var materialDraft: []
    readonly property bool previewing:!!request.synchroPlans
    readonly property var draftTuner:previewing ? options.find(o=>materialDraft.includes(o.instance)) : undefined
    readonly property var remainingPlans:previewing ? request.synchroPlans.filter(group=>
        materialDraft.every(id=>group.includes(id))) : []
    property var pickHistory:[]
    readonly property var lastPick:pickHistory[pickHistory.length-1]
    readonly property bool reselectable:!!request.extraSummonName && request.cancelable===true && !request.finishable
    function cancelSelection() {
        if(!request.cancelable)return
        pendingAttacker=0
        session.cancelRequest(request.serial)
    }
    function pickMaterial(instance) {
        if(materialDraft.includes(instance)) {
            materialDraft=materialDraft.filter(id=>id!==instance)
            return
        }
        const switching=draftTuner && optionsFor(instance).length>0
        const kept=switching ? materialDraft.filter(id=>id!==draftTuner.instance) : materialDraft
        const plans=switching ? request.synchroPlans.filter(group=>group[0]===instance && kept.every(id=>group.includes(id)))
            : remainingPlans.filter(group=>group.includes(instance))
        if(!plans.length) {
            // 换到无法搭配的调整时，沿用从新调整开始重新选材的行为。
            if(switching)materialDraft=[instance]
            return
        }
        const next=kept.concat(instance)
        const complete=plans.find(group=>group.length===next.length)
        if(complete) {
            const tuner=complete[0]
            session.answerSynchro(request.serial,[tuner].concat(next.filter(id=>id!==tuner)))
        } else materialDraft=next
    }
    property var menuOptions: []
    property int menuSerial: -1
    property point menuOrigin: Qt.point(0, 0)
    property Item menuAnchor
    property var menuPile: null
    readonly property bool menuSourcePresent: !menuPile || pileCards(menuPile.player,menuPile.location)
        .some(c => c.instance===menuPile.instance)
    function closeActions() {
        cardMenu.close()
        effectPicker.pending = null
    }
    onMenuSourcePresentChanged: if(!menuSourcePresent) closeActions()
    Binding {
        target:interaction.menuAnchor
        property:"actionMenuOpen"
        when:!!interaction.menuAnchor
        value:cardMenu.visible || effectPicker.visible
    }
    property var galleryOptions: []
    property var gallerySerial
    property string galleryTitle:""
    property bool pendingGallery:false
    // 展开连锁时仅隐藏列表，候选、勾选顺序、指示物分配和滚动位置都留在原处。
    property bool chainExpanded: false
    onTrayOpenChanged: if(!trayOpen) chainExpanded=false
    readonly property alias menu: cardMenu
    readonly property alias effectDialog: effectPicker
    readonly property alias gallery: cardGallery
    readonly property alias pileView: pileTray
    // 常驻的阶段切换按钮在场上，不会占用底栏。
    readonly property bool promptRequested: replyWait.visible || (request.serial !== undefined && !commandRequest)
    readonly property bool promptOpen: deckChoices || cardGallery.visible || cardMenu.visible || effectPicker.visible || pileTray.visible

    function selectionNeedsGallery() {
        if(request.message === 25) return true
        // SELECT_CARD / UNSELECT 的 0xf1 包括卡组、墓地、除外、额外和叠放素材。
        if(request.message === 15 || request.message === 26) {
            if(options.some(o => (o.location & 0xf1) !== 0 || !onBoard(o))) return true
            // 看手后选牌用中央正面大图。只看询问里确认的卡号，手牌记忆中的推测位置不能用于盲选。
            if(request.actingPlayer === 0) {
                const otherHand = options.filter(o => o.location === 2 && o.relativePlayer === 1)
                if(otherHand.length && otherHand.every(o => o.code > 0)) return true
            }
            for(const player of [0,1]) {
                const hand = requestScene[player === 0 ? "ownHand" : "opponentHand"] || []
                if(hand.length >= 10 && options.filter(o => o.location === 2 && o.relativePlayer === player).length > 1) return true
            }
            return false
        }
        // 混合区域的候选变少时仍在原来的列表中操作和撤选。
        if(request.message === 23 || request.message === 20)
            return request.options.some(o => (o.location & 0xe) === 0 || !onBoard(o))
        return options.some(o => !onBoard(o))
    }

    function onBoard(option) {
        return !!option.instance && (option.location === 2 || option.location === 4
            || (option.location === 8 && option.sequence <= 5) || option.location === 16 || option.location === 32
            || (option.location === 64 && (requestScene[option.relativePlayer === 1 ? "opponentExtra" : "ownExtra"] || [])
                .some(c => c.instance === option.instance && (canBrowseFullExtra(option.relativePlayer) || (c.faceDown === false && c.known && c.code > 0)))))
    }
    function optionsFor(instance) { return options.filter(o => o.instance === instance && instance > 0) }
    function selectable(instance) {
        if(previewing)return remainingPlans.some(group=>group.includes(instance))
            || (!!draftTuner && optionsFor(instance).length>0)
        return (commandRequest || chainRequest || cardRequest) && optionsFor(instance).length > 0
    }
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
        if(previewing)return materialDraft.includes(instance)
        return cardRequest && (optionsFor(instance).some(o => selected.indexOf(o.index) >= 0 || o.alreadySelected)
            || (request.requiredCards || []).some(o => o.instance === instance && instance > 0))
    }
    function attackable(instance) {return commandRequest && optionsFor(instance).some(o=>o.action==="攻击")}
    // 提交到宣言之间还可能询问直攻或选择对象。仅延续光丝，不延续操作权限。
    property int pendingAttacker: 0
    onSessionChanged: pendingAttacker=0
    Connections {
        target: interaction.playField
        function onAttackMotionChanged() {
            if(interaction.playField.attackMotion)interaction.pendingAttacker=0
        }
    }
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
    function send(index, serial) {
        const attack=request.message===10 && serial===request.serial
            && options.find(o=>o.index===index && o.action==="攻击")
        // answer 可能同步更新 request，先记下出手卡，避免原来的光丝被销毁。
        if(attack)pendingAttacker=attack.instance
        // 点选卡片才结束浏览。答「否」后即使服务端马上发来下一问，仍保留牌堆。
        const choseCard = readingPile && serial === request.serial && index !== declineOption?.index
        const sent=session.answer(serial,[index])
        if (sent && choseCard) pileTray.close()
        if(attack && !sent)pendingAttacker=0
        return sent
    }
    function positionCard(option) {
        return (option.position & 10) ? {kind:"hidden",known:false,faceDown:true,relativePlayer:lastZone?.player ?? 0}
            : client.cardInfo(option.code || 0)
    }
    function choosePosition(index,serial) {
        if(positionRequest && serial===request.serial && send(index,serial))lastZone=null
    }
    property Item pickedTile: null
    function toggle(index,anchor=null) {
        const option=options.find(o=>o.index===index)
        if(!option)return
        pickedTile=needsGallery ? null : anchor
        if(request.message === 26) {
            if(option.instance)
                pickHistory=option.alreadySelected ? pickHistory.filter(p=>p.instance!==option.instance)
                    : pickHistory.concat({instance:option.instance,material:!!request.materialHint || !!lastPick?.material})
            send(index, request.serial)
            return
        }
        let next = selected.slice()
        const at = next.indexOf(index)
        if(at >= 0) next.splice(at, 1)
        else if(next.length < request.max) next.push(index)
        else return
        selected = next
        if(at<0) {
            if(materialSelection) {
                if(materialSelection.complete) confirm()
            } else if(next.length === request.max || (request.message === 15 && next.length === options.length)) confirm()
        }
    }
    function confirm() {
        if(!canConfirm)return
        const zone=request.message===18 && selected.length===1 ? options.find(o=>o.index===selected[0]) : null
        if(session.answer(request.serial,selected) && zone?.location===4)
            lastZone={player:zone.relativePlayer,location:4,sequence:zone.sequence}
    }
    function activatePlace(relativePlayer, location, sequence) {
        const index = placeOption(relativePlayer, location, sequence)
        if(index >= 0) toggle(index)
    }
    function activateCard(instance, anchor) {
        if(previewing) {pickMaterial(instance);return}
        if(chainAsking && !activatable(instance)) return
        if(effectSource(instance)) activateOptions(effectActions(instance),anchor)
        else if(actionRequest || cardRequest) activateOptions(optionsFor(instance), anchor)
    }
    function effectSource(instance) {
        return instance>0 && request.message===12 && request.highlightInstance===instance
    }
    function effectActions(instance) {
        // 单卡询问只给出是/否，第一项就是底栏「发动效果」所提交的响应。
        return [{index:0,instance,action:"发动效果"}]
    }
    function spreadActions(instance) {
        if(effectSource(instance))return effectActions(instance)
        return actionRequest ? optionsFor(instance).filter(o=>!o.decline && !o.operationEffect) : []
    }
    function spreadChoice(player,location,instance) {
        if(!cardRequest || !instance)return null
        const matches=options.filter(o=>o.instance===instance && o.relativePlayer===player && o.location===location)
        return matches.length===1 ? matches[0] : null
    }
    function activateSpread(player,location,instance,anchor) {
        const choice=spreadChoice(player,location,instance)
        if(choice) {
            chainExpanded=false
            pileTray.close()
            toggle(choice.index,anchor)
            return
        }
        const actions=spreadActions(instance)
        if(actions.length) activateOptions(actions,anchor,{player,location,instance})
        else browseZone(player,location,instance)
    }
    function activateOptions(choices, anchor, pile=null, direct=false) {
        if(!choices.length) return
        if(chainAsking) acceptChain(request.serial, true)
        if(direct && choices.length===1) {
            send(choices[0].index,request.serial)
            return
        }
        if(actionRequest || request.message===12 || choices.length > 1) {
            const order={"发动效果":0,"通常召唤":1,"特殊召唤":2,"盖放怪兽":3,"盖放魔陷":4,"改变表示":5,"攻击":6}
            const rank=o => o.operationEffect ? 8 : (order[o.action] === undefined ? 7 : order[o.action])
            const ordered = choices.slice().sort((a,b)=>rank(a)-rank(b) || a.index-b.index)
            const effects=ordered.filter(o=>o.action==="发动效果")
            menuOptions = ordered.filter(o=>o.action!=="发动效果" || o===effects[0]).map(option => {
                if(option.action==="发动效果")
                    return Object.assign({},option,{description:"",effects})
                const peers=ordered.filter(other=>other.action===option.action)
                const detail=(option.description || "").trim()
                if(detail && detail===option.action)
                    return Object.assign({},option,{description:peers.length>1 ? "选项 "+(peers.indexOf(option)+1) : ""})
                return peers.length>1 && !detail
                    ? Object.assign({},option,{description:"选项 "+(peers.indexOf(option)+1)+"（描述未收录）"}) : option
            })
            menuSerial = request.serial
            menuPile = pile
            menuAnchor=anchor || null
            menuOrigin = anchor ? anchor.menuPoint(interaction) : Qt.point(width / 2, height / 2)
            if(direct && effects.length===ordered.length) effectPicker.choose(effects,false)
            else cardMenu.open()
        } else toggle(choices[0].index,anchor)
    }
    function browseMaterials(instance, player) {
        if (!instance || suspended) return
        if (pileTray.opened && pileTray.overlay && pileTray.hostInstance === instance) {
            pileTray.close()
            return
        }
        closeActions()
        chainExpanded = false
        pileTray.player = player
        pileTray.hostInstance = instance
        pileTray.location = 128
        pileTray.open(0)
    }
    function hostMaterials(instance) {
        const scene = playField?.scene
        if (!scene || !instance) return []
        for (const key of ["ownMonsters","opponentMonsters","extraMonsters","ownSpells","opponentSpells","ownSpecialSpells","opponentSpecialSpells"]) {
            const host = scene[key]?.find(c => c.instance === instance)
            if (host) return host.overlayCards || []
        }
        return []
    }
    function canBrowseFullExtra(player) {
        return player === 0 || client.session.replayMode || client.session.takeoverMode
    }
    function pileCards(player, location) {
        if (![16,32,64].includes(location)) return []
        if (!player && location === 64) return ownExtraCards
        const key = (player ? "opponent" : "own") + ({16:"Grave",32:"Banished",64:"Extra"})[location]
        const cards = playField?.scene?.[key] || []
        return location === 64 && !canBrowseFullExtra(player) ? cards.filter(c => c.faceDown === false && c.known && c.code > 0 && !c.viewLocked) : cards
    }
    readonly property bool canViewDeckOrder: client.session.replayMode || client.session.takeoverMode
    function canBrowseZone(player, location) {
        if (location === 1) return canViewDeckOrder || (player === 0 && client.canInspectDeck)
        return [16,32,64].includes(location) && (classic || pileCards(player, location).length > 0)
    }
    function browseZone(player, location, instance = 0) {
        chainExpanded=false
        if (pileTray.opened && pileTray.player === player && pileTray.location === location && !instance) {
            if (pileTray.extra || pileTray.mainDeck) pileTray.close()
            return
        }
        pileTray.player = player
        pileTray.location = location
        pileTray.open(instance)
    }
    function activateZone(relativePlayer, location) {
        const cards = pileCards(relativePlayer, location)
        // 操作请求可能带有尚未公开或不在当前快照中的实例，不能因浏览列表缺失而吞掉该操作。
        const unmatched = actionRequest && options.some(o => o.relativePlayer === relativePlayer
            && o.location === location && !o.decline && !o.operationEffect && !cards.some((c,i) =>
                o.instance > 0 ? c.instance === o.instance : (c.sequence ?? i) === o.sequence))
        // 主卡组浏览没有实例和响应序号。从卡组发动的操作优先走原有操作列表。
        if (!unmatched && !(location === 1 && zoneSelectable(relativePlayer, location))
                && canBrowseZone(relativePlayer, location)) {
            browseZone(relativePlayer, location)
            return
        }
        if(!actionRequest || chainAsking) return
        const choices=options.filter(o=>o.relativePlayer===relativePlayer && o.location===location && !o.decline)
        if(!choices.length)return
        const area=({1:"卡组",16:"墓地",32:"除外"})[location]
        openGallery(groupActions(choices),area ? (relativePlayer?"对方":"我方")+area : "")
    }
    // 场面快照中没有对应卡片时，候选列表也按卡片而非效果显示。
    function groupActions(choices) {
        const groups=new Map()
        for(const option of choices) {
            const key=option.instance || [option.code,option.relativePlayer,option.location,option.sequence ?? option.index,option.sub].join("/")
            if(!groups.has(key))groups.set(key,Object.assign({},option,{choices:[]}))
            groups.get(key).choices.push(option)
        }
        return Array.from(groups.values())
    }
    function zoneSelectable(relativePlayer, location) {
        return (commandRequest || chainRequest) && (relativePlayer === 0 || relativePlayer === 1) && location > 0
            && options.some(o => o.relativePlayer === relativePlayer && o.location === location)
    }
    // 按钮提示与右键共用同一判断。撤回素材时，右键和取消整次召唤是不同操作。
    readonly property var undoPick:request.message===26 && lastPick
        ? options.find(o=>o.alreadySelected && o.instance===lastPick.instance) : null
    readonly property string selectionShortcut:{
        if(previewing && materialDraft.length)return "draft"
        if((cardRequest || placeRequest) && selected.length)return "undo"
        if(undoPick)return "unselect"
        if(request.finishable)return ""
        if(handlesRequest && request.cancelable && (!selected.length || request.message===26))return "cancel"
        return ""
    }
    function cancelOrFinish() {
        if(effectPicker.visible) {effectPicker.reject();return}
        // 只回答列表下方可见的询问，不把右键穿透给被遮住的操作。
        if(cardMenu.visible || chainExpanded) return
        if (pileTray.visible && !questionBelowPile) {
            if (readingPile && chainRequest && declineOption && acceptedSerial === request.serial)
                acceptedSerial = null
            return
        }
        if(request.message === 12 || request.message === 13) { session.answer(request.serial, [1]); return }
        if(chainRequest) {
            if(cardGallery.visible && (pendingGallery || !declineOption))return
            if(classic && declineOption && !chainAsking) {
                acceptedSerial=null
                cardGallery.close()
                return
            }
            declineChain()
            return
        }
        if(commandRequest) {
            if(request.summonPending)cancelSelection()
            return
        }
        // 即使已达最低数量，右键仍然只退一步。完成必须点按钮。
        switch(selectionShortcut) {
        case "draft":materialDraft=materialDraft.slice(0,-1);break
        case "undo":pickedTile=null;selected=selected.slice(0,-1);break
        case "unselect":toggle(undoPick.index);break
        case "cancel":cancelSelection();break
        }
    }
    function openGallery(entries,title="",pending=false) {
        chainExpanded=false
        pendingGallery=pending
        galleryTitle=title
        galleryOptions=entries
        gallerySerial=request.serial
        pileTray.close()
        cardGallery.open()
    }
    function openPendingEffects() {
        if(!pendingEffects.length || chainAsking)return
        openGallery(groupActions(pendingEffects),"选择效果",true)
    }
    function choosePendingEffect(choices,anchor) {
        if(choices.length===1) { send(choices[0].index,request.serial);return }
        menuSerial=request.serial
        menuPile=null
        menuAnchor=anchor
        effectPicker.choose(choices,false)
    }
    function showChoices() {
        if(cardRequest || chainRequest) openGallery(chainRequest ? groupActions(chainOptions) : options)
    }
    function declineChain() {
        if(chainRequest && declineOption) send(declineOption.index, request.serial)
    }
    function syncRequest() {
        // 新指令收到后，上一帧已按新序号打开的菜单仍然有效。
        if (pileTray.opened && pileTray.requestSerial !== request.serial) {
            if (pileTray.newestFirst && (request.serial === undefined || commandRequest || chainAsking
                    || request.message === 12 || request.message === 13))
                pileTray.requestSerial = request.serial
            else pileTray.close()
        }
        if(menuSerial!==request.serial)closeActions()
        if(gallerySerial!==request.serial){cardGallery.close();galleryOptions=[]}
        selected = []
        materialDraft=[]
        if(request.serial!==undefined) {
            if(request.message!==26 || !undoPick)pickedTile=null
            // 连续选材可能只在首包给提示。只保留当前可撤回的实例，绝不沿用旧下标。
            pickHistory=request.message===26 ? pickHistory.filter(p=>
                options.some(o=>o.alreadySelected && o.instance===p.instance)) : []
        }
        // 必选卡已满足合计且无法追加时，原版直接回传必选卡。
        if(request.message === 23 && materialSelection?.complete) {
            confirm()
            return
        }
        // 逐张选材由服务端重发候选，只剩已选项且允许结束时自动完成。
        if(request.message === 26 && request.finishable && !options.some(o => !o.alreadySelected)) {
            session.cancelRequest(request.serial)
            return
        }
        if(chainRequest)client.playUiSound("question")
        if (revealRequest) openGallery(request.revealedCards, request.title)
        else if(needsGallery) showChoices()
    }
    property bool changingTakeoverView: false
    property var takeoverViewSerial: null
    onRequestChanged: {
        if(changingTakeoverView) {
            changingTakeoverView=false
            if(request.serial===takeoverViewSerial) {
                Qt.callLater(()=>{
                    if(cardGallery.opened)galleryOptions=revealRequest ? request.revealedCards
                        : pendingGallery ? groupActions(pendingEffects)
                        : chainRequest ? groupActions(chainOptions) : options
                })
                return
            }
        }
        if(request.message && ![13,15].includes(request.message))pendingAttacker=0
        if(request.restoredZone)lastZone=request.restoredZone
        else if(request.serial!==undefined && request.mode!=="position")lastZone=null
        if(request.restoredPicks)pickHistory=request.restoredPicks
        Qt.callLater(syncRequest)
    }
    Connections {
        target:interaction.session
        ignoreUnknownSignals:true
        function onTakeoverViewChanged() {
            interaction.changingTakeoverView=true
            interaction.takeoverViewSerial=interaction.request.serial
            interaction.closeActions()
            pileTray.close()
            if(interaction.lastZone)interaction.lastZone=Object.assign({},interaction.lastZone,{player:interaction.lastZone.player^1})
            interaction.pickedTile=null
        }
        function onReplayReset() {
            interaction.pendingAttacker=0
            pileTray.close()
            interaction.pickHistory=[]
            interaction.lastZone=null
        }
        function onChanged() {
            if (pileTray.mainDeck && !interaction.canBrowseZone(pileTray.player,1)) pileTray.close()
            if(!interaction.session.active || interaction.session.reconnecting || !interaction.session.joined) {
                interaction.pendingAttacker=0
                if (!interaction.session.active) pileTray.close()
                if(interaction.session.active && interaction.session.inDuel) {
                    pileTray.close()
                    cardGallery.close()
                    closeActions()
                }
                interaction.pickHistory=[]
                interaction.lastZone=null
            }
        }
    }
    Component.onCompleted: Qt.callLater(syncRequest)
    // 只拦牌桌。第一次点击收起列表，不能同时发动、选中场上的卡或跳阶段。
    MouseArea {
        id: outsideTray
        objectName: "outsideTray"
        parent: interaction.stage
        anchors.fill: parent
        z: 23
        readonly property var tray: pileTray.visible ? pileTray
            : cardGallery.visible && (interaction.pendingGallery || interaction.commandRequest || interaction.chainRequest)
                ? cardGallery : null
        visible: !!tray && !interaction.suspended && !interaction.chainExpanded
        acceptedButtons: Qt.LeftButton
        property var pressTray
        property var pressSerial
        property var pressZone
        function zoneAt(x, y) {
            return interaction.playField?.browseTarget?.(outsideTray, x, y) ?? null
        }
        onPressed: mouse => {
            if (tray.contains(tray.mapFromItem(outsideTray, mouse.x, mouse.y))) {
                mouse.accepted = false
                return
            }
            pressTray = tray
            pressSerial = interaction.request.serial
            pressZone = zoneAt(mouse.x, mouse.y)
        }
        onClicked: mouse => {
            if (!tray || tray !== pressTray || pressSerial !== interaction.request.serial
                    || tray.contains(tray.mapFromItem(outsideTray, mouse.x, mouse.y))) return
            const zone = zoneAt(mouse.x, mouse.y)
            if (zone?.key !== pressZone?.key) return
            if (zone) interaction.browseZone(zone.player, zone.location)
            else tray.close()
        }
    }
    component BottomTray: DuelTray {
        parent: interaction.trayHost
        controller: interaction
        x: interaction.chainInset
        width: parent.width - x
        anchors.bottom: parent.bottom
        height: parent === interaction ? Math.max(interaction.trayBaseHeight, layoutHeight) : parent.height
    }
    BottomTray {
        id: pileTray
        objectName: "pileTray"
        browsing: true
        visible: opened && !interaction.chainExpanded
    }
    BottomTray {
        id: cardGallery
        objectName: "cardChoiceGallery"
        visible: opened && !interaction.deckChoices && !pileTray.opened && !interaction.chainExpanded
    }
    Item {
        id: replyWait
        objectName: "duelReplyWait"
        parent: interaction.responseHost || interaction.stage
        z: 20
        readonly property int seconds: interaction.session.replyWaitSeconds ?? -1
        readonly property bool connecting: !!interaction.session.reconnecting
        readonly property bool failed: !!interaction.session.reconnectFailed
        readonly property bool offline: !!interaction.session.canReconnect && !interaction.session.joined
        visible: interaction.showSignal && !interaction.trayOpen && (seconds >= 0 || connecting || offline || failed)
            && interaction.request.serial === undefined
        scale: interaction.sizes.cue / 100
        x: (interaction.responseHost ? parent.width/2 : interaction.cueCenter.x) - width/2
        y: (interaction.responseHost ? parent.height/2 : interaction.cueCenter.y) - height/2
        readonly property string text: heading.text
        readonly property bool actions: tip.visible || reconnect.visible || exitDuel.visible
        implicitWidth: Math.max(heading.width, actions ? buttons.width : 0) + 40
        implicitHeight: heading.height + (actions ? buttons.height + 48 : 28)
        DuelPromptGlass {
            objectName: "replyWaitBackground"
            anchors.fill: parent
            openSides: true
        }
        WaitHeading {
            id: heading
            objectName: "replyWaitHeading"
            y: replyWait.actions ? 16 : 14
            anchors.horizontalCenter: parent.horizontalCenter
            title: replyWait.connecting ? "正在重连" : replyWait.failed ? "重连失败"
                : replyWait.offline ? "连接已断开" : "等待服务器响应"
            seconds: disconnected || syncing ? -1 : replyWait.seconds
            disconnected: replyWait.offline || replyWait.failed
            syncing: replyWait.connecting
        }
        component WaitAction: IconAction {
            width: 136; height: 39
            font.pixelSize: Theme.actionFont; font.weight: primary ? Font.DemiBold : Font.Normal
            iconSize: 18; caption: true
            focusPolicy: Qt.NoFocus
            idleInk: Theme.secondary
        }
        Row {
            id: buttons
            anchors.top: heading.bottom; anchors.topMargin: 15
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 14
            WaitAction {
                id: tip
                objectName: "sendTipButton"
                visible: !replyWait.connecting && replyWait.seconds >= 3 && interaction.session.active && interaction.session.joined
                symbol: sent.running ? "confirm" : "send"
                text: "发送 /tip"
                enabled: !sent.running
                onClicked: if(interaction.session.sendChat("/tip"))sent.restart()
                onVisibleChanged: if(!visible)sent.stop()
                Timer { id: sent; interval: 1500 }
            }
            WaitAction {
                id: exitDuel
                objectName: "exitDisconnectedDuel"
                visible: replyWait.offline
                symbol: "exit-practice"; text: "离开"
                onClicked: interaction.session.leave()
            }
            WaitAction {
                id: reconnect
                objectName: "reconnectDuelButton"
                visible: (replyWait.offline || replyWait.failed || replyWait.seconds>=3) && !!interaction.session.canReconnect
                primary: true
                symbol: "reset"; text: replyWait.failed ? "重新连接" : "一键重连"
                onClicked: interaction.session.reconnectDuel()
            }
        }
    }
    TurnSignal {
        id: turnSignal
        parent:interaction.stage
        anchors.fill:parent
        // 询问按钮要先于点外部收起的 MouseArea 收到左键。
        z: interaction.questionBelowPile ? 25 : 20
        controller:interaction
        waiting:interaction.waiting && !replyWait.visible
        enabled:interaction.showSignal
        opacity:enabled ? interaction.opacity : 0
    }
    UiButton {
        id: nearConfirm
        objectName: "nearConfirm"
        parent: interaction
        readonly property bool finish: interaction.request.message===26 && interaction.request.finishable===true
        readonly property Item tile: interaction.pickedTile
        readonly property var spot: {
            if(interaction.needsGallery || !tile?.visible || !tile.chosen || (!interaction.canConfirm && !finish)
                || interaction.chainExpanded || interaction.pileView.opened || interaction.menu.visible)return null
            const field=interaction.playField
            if(!field || !parent.width || !parent.height)return null
            const bounds=tile.mapToItem(parent,Qt.rect(0,0,tile.width,tile.height))
            const left=Math.max(6,Math.min(parent.width-width-6,bounds.x+(bounds.width-width)/2))
            const above=bounds.y-height-5, below=bounds.y+bounds.height+5
            // 优先向场心放，两个方向都挡住候选时使用原有底栏按钮。
            const middle=field.mapToItem(parent,field.width/2,field.height/2).y
            for(const top of bounds.y+bounds.height/2>middle ? [above,below] : [below,above]) {
                if(top<4 || top+height>parent.height-4)continue
                const obstructed=interaction.options.some(o=>{
                    if(![4,8,16,32,64].includes(o.location) || o.instance===tile.cardData.instance)return false
                    const pose=field.pointFor({player:o.relativePlayer,location:o.location,sequence:o.sequence,
                        spreadCard:{instance:o.instance}},parent)
                    if(!pose)return false
                    const xs=pose.corners.map(c=>c.x),ys=pose.corners.map(c=>c.y)
                    return Math.max(...xs)>left && Math.min(...xs)<left+width
                        && Math.max(...ys)>top && Math.min(...ys)<top+height
                })
                if(!obstructed)return Qt.point(left,top)
            }
            return null
        }
        visible: !!spot
        x: spot?.x ?? 0; y: spot?.y ?? 0; z: 25
        width: 68; height: 34
        primary: true
        text: finish ? "完成" : "确认"
        property int pressedSerial: -1
        onPressed: pressedSerial=interaction.request.serial
        onClicked: if(pressedSerial===interaction.request.serial) {
            if(finish)interaction.cancelSelection()
            else interaction.confirm()
        }
    }
    Row {
        id: positions
        objectName: "positionChoices"
        parent: interaction.responseHost || interaction
        anchors.centerIn: parent
        visible: interaction.positionRequest && !interaction.trayOpen
        z: 25
        spacing: 7
        padding: 7
        property Item hoveredOption: null
        DuelPromptGlass {
            // 背板不参加 Row 布局。
            parent: positions.parent
            visible: positions.visible
            anchors.centerIn: positions
            width: positions.width; height: positions.height
            z: positions.z - 1
        }
        Repeater {
            model: interaction.positionRequest ? interaction.options.slice().sort((a,b)=>a.position-b.position) : []
            delegate: DuelPromptButton {
                id: positionOption
                required property var modelData
                objectName: "positionChoice-"+modelData.position
                readonly property bool defense: !!(modelData.position & 12)
                readonly property bool faceDown: !!(modelData.position & 10)
                readonly property var previewCard: interaction.positionCard(modelData)
                property int pressedSerial: -1
                width: Math.min(182, (Math.max(1,interaction.stage?.width || interaction.width)-48)/Math.max(1,interaction.options.length)-7)
                height: 72
                padding: 0
                text: faceDown ? modelData.label : defense ? "守备表示" : "攻击表示"
                Accessible.name: modelData.label
                contentItem: Item {
                    CardTile {
                        objectName: "positionArt-"+positionOption.modelData.position
                        x: 39-width/2; y: (parent.height-height)/2
                        height: 56; width: height*177/254
                        compact: true; enabled: false
                        rotation: positionOption.defense ? -90 : 0
                        cardData: positionOption.previewCard
                    }
                    Text {
                        x: 74; width: parent.width-x-8; height: parent.height
                        text: positionOption.text
                        color: positionOption.hovered ? Theme.own : Theme.text
                        font.pixelSize: 17; font.weight: Font.DemiBold
                        wrapMode: Text.Wrap
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                onHoveredChanged: if(hovered)positions.hoveredOption=positionOption
                onPressed: pressedSerial=interaction.request.serial
                onClicked: interaction.choosePosition(modelData.index,pressedSerial)
            }
        }
    }
    ResponseDialog {
        id: effectPicker
        objectName: "activationEffectDialog"
        parent: interaction
        presentationCenter: interaction.presentationCenter
        session: interaction.session
        blockOutside: true
        property var pending: null
        incomingRequest: pending && pending.serial===interaction.request.serial && interaction.menuSourcePresent
            ? pending : ({})
        property bool returnToMenu: true
        function choose(effects, fromMenu = true) {
            returnToMenu = fromMenu
            const labels=effects.map(o=>(o.description || "").trim())
            const options=effects.map((o,i)=>{
                const text=labels[i], number="选项 "+(i+1)
                const label=!text ? number+"（描述未收录）"
                    : text==="发动" || text==="发动效果" ? number
                    : labels.indexOf(text)!==labels.lastIndexOf(text) ? number+" · "+text : text
                return {index:o.index,label}
            })
            const code=effects[0]?.code || interaction.menuAnchor?.cardData?.code
            pending={serial:interaction.menuSerial,message:14,min:1,max:1,title:"选择发动效果",
                     effectName:code ? client.cardInfo(code).name : "", activation:true,options}
        }
        submitOption: (serial,index)=>{
            if(!pending || serial!==interaction.request.serial || !interaction.menuSourcePresent)return
            const original=pending.options[index].index
            pending=null
            interaction.send(original,serial)
        }
        rightClickEnabled: true
        onRightClicked: reject()
        onRejected: {
            if(returnToMenu && interaction.menuSerial===interaction.request.serial && interaction.menuSourcePresent)
                cardMenu.open()
        }
        onAboutToHide: pending=null
    }
    Popup {
        id: cardMenu
        objectName: "cardActionMenu"
        parent: interaction
        padding:5
        FontMetrics {id:actionFont;font.pixelSize:16;font.weight:Font.DemiBold}
        FontMetrics {id:detailFont;font.pixelSize:13}
        width:Math.min(interaction.width-16,268,Math.max(interaction.menuOptions.length>1 ? 174 : 136,...interaction.menuOptions.map(o=>
            Math.ceil(Math.max(actionFont.advanceWidth(o.action || o.label || ""),
                               detailFont.advanceWidth(o.description || "")))+56)))
        background: DuelPromptGlass { id: menuGlass; dense: true }
        x: Math.max(8, Math.min(interaction.width-width-8, interaction.menuOrigin.x-width/2))
        y: Math.max(8, Math.min(interaction.height-implicitHeight-8, interaction.menuOrigin.y-implicitHeight-10))
        closePolicy: interaction.Window.window?.windowDisplay?.dismissOnPress === false ? Popup.NoAutoClose : Popup.CloseOnPressOutside
        enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 120 } }
        exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 80 } }
        contentItem: Column {
            spacing: 2
            Repeater {
                model: interaction.menuOptions
                delegate: ItemDelegate {
                    id: menuOption
                    required property var modelData
                    objectName: "cardAction-" + modelData.index
                    width: cardMenu.availableWidth
                    height: Math.max(43, menuLabel.implicitHeight + 14)
                    leftPadding:43;rightPadding:10;topPadding:(height-menuLabel.implicitHeight)/2;bottomPadding:topPadding
                    hoverEnabled:true
                    readonly property string actionText:modelData.action || modelData.label || ""
                    readonly property bool lit: hovered || activeFocus || down
                    readonly property bool activation: !!modelData.effects || actionText==="适用效果"
                    Accessible.name:actionText
                    Accessible.description:modelData.description || ""
                    background: Item {
                        // 只延展光带，点击范围仍是菜单项本身。
                        Rectangle {
                            id: rowLight
                            anchors.fill: parent
                            anchors.leftMargin: -cardMenu.leftPadding - (menuGlass.framed ? 0 : menuGlass.reach)
                            anchors.rightMargin: -cardMenu.rightPadding - (menuGlass.framed ? 0 : menuGlass.reach)
                            readonly property color tint: menuOption.down ? "#205477" : "#4c9bcc"
                            opacity: menuOption.down ? 0.52 : menuOption.lit ? 0.31 : 0
                            Behavior on opacity { NumberAnimation { duration: menuOption.down ? 0 : 80 } }
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: Qt.alpha(rowLight.tint, 0) }
                                GradientStop { position: 0.22; color: rowLight.tint }
                                GradientStop { position: 0.78; color: rowLight.tint }
                                GradientStop { position: 1; color: Qt.alpha(rowLight.tint, 0) }
                            }
                        }
                        Canvas {
                            x:13;anchors.verticalCenter:parent.verticalCenter
                            width:18;height:18
                            readonly property color ink: menuOption.activation
                                ? (menuOption.lit ? "#ffe9b9" : "#ffda95")
                                : (menuOption.lit ? "#dcf9ff" : "#a8e6fa")
                            onInkChanged: requestPaint()
                            onPaint:{
                                const c=getContext("2d")
                                c.reset();c.translate(9,9)
                                c.strokeStyle=ink
                                c.lineWidth=1.6;c.lineCap="round";c.lineJoin="round"
                                c.beginPath()
                                if(menuOption.activation){
                                    c.moveTo(2,-8);c.lineTo(-6,1);c.lineTo(0,1);c.lineTo(-2,8)
                                    c.lineTo(6,-1);c.lineTo(0,-1);c.closePath();c.stroke()
                                }else if(menuOption.actionText.endsWith("召唤")){
                                    c.moveTo(-6,1);c.lineTo(0,-5);c.lineTo(6,1)
                                    if(menuOption.actionText==="特殊召唤"){c.moveTo(-6,6);c.lineTo(0,0);c.lineTo(6,6)}
                                    c.stroke()
                                }else if(menuOption.actionText.startsWith("盖放")){
                                    c.roundedRect(-5,-7,10,14,2,2);c.moveTo(-2,0);c.lineTo(2,0);c.stroke()
                                }else if(menuOption.actionText==="改变表示"){
                                    c.arc(0,0,6,0,Math.PI*1.65)
                                    c.moveTo(-1,-8);c.lineTo(3,-5);c.lineTo(-1,-3);c.stroke()
                                }else{
                                    c.moveTo(-3,-5);c.lineTo(2,0);c.lineTo(-3,5);c.stroke()
                                }
                            }
                        }
                    }
                    contentItem: Column {
                        id:menuLabel
                        spacing:2
                        Text {
                            width:parent.width
                            text:menuOption.actionText
                            font:actionFont.font
                            color:menuOption.activation ? (menuOption.lit ? "#ffe9b9" : "#ffda95")
                                : (menuOption.lit ? "#ffffff" : Theme.text)
                            wrapMode:Text.Wrap
                        }
                        Text {
                            width:parent.width
                            text:menuOption.modelData.description || ""
                            visible:text.length>0
                            font:detailFont.font;color:menuOption.lit ? "#daeeff" : "#bed9ed"
                            wrapMode:Text.Wrap
                        }
                    }
                    onClicked: {
                        client.playUiSound("button")
                        if(interaction.menuSerial !== interaction.request.serial || !interaction.menuSourcePresent) return
                        cardMenu.close()
                        if(modelData.effects?.length>1) effectPicker.choose(modelData.effects)
                        else if(interaction.actionRequest || interaction.request.message===12) interaction.send(modelData.index, interaction.menuSerial)
                        else interaction.toggle(modelData.index)
                    }
                }
            }
        }
    }
}
