import QtQuick
import QtTest
import "../../qml" as App

Item {
    App.Main { id: ui; width: 1440; height: 940; avatarLookupEnabled: false }
    TestCase {
        name: "TimedInput"
        when: windowShown
        function test_cardChoicePurpose() {
            client.enableHome()
            const session=client.session
            const send=hex=>testDriver.roomPacket(1,hex)
            const gallery=findChild(ui.contentItem,"cardChoiceGallery")
            const wave=findChild(ui.contentItem,"deckReveal")
            testDriver.startSideLobby()
            try {
                tryCompare(session,"joined",true)
                verify(session.submitDeckData({main:Array(40).fill(89631139),extra:[],side:[]}))
                testDriver.sideTransition(true)
                send("040005401f0000401f000028000f0028000f00")
                send("2800")
                tryVerify(()=>session.info.gameNumber===1 && !findChild(ui.contentItem,"homeTransition").moving,5000)
                testDriver.enablePracticeAnimations()
                const pick=(hint,cards,title,detail,max=1)=>{
                    if(hint)send("020300"+hint+"0000")
                    send("0f000001"+max.toString(16).padStart(2,"0")+"02"+cards)
                    tryVerify(()=>session.request.message===15 && gallery.visible && gallery.requestSerial===session.request.serial)
                    const heading=findChild(gallery,"trayTitle")
                    const source=findChild(gallery,"trayHint")
                    verify(heading.visible && !heading.truncated)
                    compare(heading.text,title)
                    compare(source.visible,!!detail)
                    if(detail) {
                        compare(source.text,detail)
                        verify(!source.truncated)
                    }
                    mouseClick(findChild(gallery,"galleryCard-1"))
                    if(max===2) {
                        compare(gallery.chosenCount,1)
                        mouseClick(findChild(gallery,"galleryCard-0"))
                    }
                    tryVerify(()=>session.request.serial===undefined)
                }
                // 再混音手选加手的那张；提示员可从单一区域或混合区域选特招。
                const grave="a3a9570500100000af23de0000100100"
                pick("fa01",grave,"加入手卡","我方墓地")
                pick("fd01","a3a9570500010000af23de0000010100","特殊召唤","我方卡组")
                pick("fd01","a3a9570500010000af23de0000100100","特殊召唤","")
                pick("fa01",grave,"加入手卡","我方墓地\n选择 1–2 张",2)
                pick("",grave,"我方墓地","选择 1 张")
                // 提示员翻开对方卡组顶两张后，在原位选一张除外。
                // 与前一段播报一起入队，仍能立即接续翻牌选卡。
                send("290400")
                send("1e0102a3a95705010127af23de00010126")
                send("020300f7010000")
                send("0f0000010102a3a9570501012700af23de0001012600")
                tryVerify(()=>wave.choosing && wave.enabled,750)
                verify(!gallery.visible)
                const action=findChild(wave,"deckRevealAction")
                verify(action.visible && !action.truncated)
                compare(action.text,"除外")
                compare(findChild(wave,"deckRevealSource").text,"对方卡组")
                compare(wave.choices.get(wave.instances[1]).index,1)
                mouseClick(findChild(wave,"revealedCard-1"))
                tryVerify(()=>session.request.serial===undefined && !action.visible)
            } finally {
                session.leave()
            }
        }
        function test_effectDisplayStaysCentered_data() {
            // MSG_HINT 的 HINT_EFFECT、HINT_CARD 和 MSG_CARD_HINT 的回合计数都能单独展示大图。
            return [{tag:"endEffect",packet:"020500a3a95705"},
                    {tag:"endCard",packet:"020a01a3a95705",next:true},
                    {tag:"turnCounter",packet:"a0000402010102000000"},
                    // 没有可原地提示的表侧来源时，召唤与入链也会走中央展示。
                    {tag:"setSpecial",packet:"3ea3a9570500040208",main:true},
                    {tag:"deck",packet:"46a3a95705000100000001000000000001",hiddenSource:true},
                    {tag:"extra",packet:"46a3a95705004000000040000000000001",hiddenSource:true},
                    {tag:"mainCard",packet:"020a00a3a95705",main:true},
                    {tag:"opponentEffect",packet:"020501a3a95705",main:true,next:true}]
        }
        function test_effectDisplayStaysCentered(data) {
            client.enableHome()
            const s=client.session, old=s.chainMode, send=h=>testDriver.roomPacket(1,h)
            const item=n=>findChild(ui.contentItem,n), layer=item("duelAnimations")
            const displays=()=>layer.flights.filter(f=>f.motion==="showCard")
            testDriver.startSideLobby()
            try {
                tryCompare(s,"joined",true)
                testDriver.roomPacket(0x12,"00".repeat(18)+"b400")
                verify(s.submitDeckData({main:Array(40).fill(89631139),extra:[],side:[]}))
                testDriver.sideTransition(true)
                send("040005401f0000401f000028000f0028000f00")
                send("2800")
                send(data.main?"290400":"290002")
                send("32a3a95705000127080004020100000000")
                send("5a0001af23de00")
                send("5a0105"+"00".repeat(20))
                tryVerify(()=>client.scene.opponentHand.length===5 && !item("homeTransition").moving,5000)
                s.chainMode=3
                testDriver.enablePracticeAnimations()
                send(data.packet)
                tryVerify(()=>displays().length===1)
                const card=displays()[0], timeline=findChild(card,"showCardTimeline")
                timeline.pause()
                card.progress=0.5
                // 里侧主卡组和额外卡组的实例继续显示卡背。
                compare(card.card.code,data.hiddenSource?0:89631139)
                if(data.hiddenSource)compare(card.card.known,false)
                const center=layer.presentationCenter
                // 让下一条消息等过标称时长，旧版此时会将大图缩到对方手牌处。
                if(!data.main)testDriver.roomPacket(0x18,"00001f00")
                if(data.hiddenSource)send("4701")
                send(data.next?"020a00af23de00":"10000101"+"00".repeat(10)+"af23de000002000000000000")
                wait(card.duration+70)
                if(!data.main)compare(s.info.timePlayer,0)
                compare(displays().length,1)
                compare(displays()[0],card)
                const p=card.mapToItem(layer,card.width/2,card.height/2)
                fuzzyCompare(p.x,center.x,1)
                fuzzyCompare(p.y,center.y,1)
                compare(card.scale,1)
                verify(s.request.serial===undefined && !item("chainQuestion").visible)
                timeline.resume()
                if(data.next)tryVerify(()=>displays().length===1 && displays()[0].card.code===14558127)
                else {
                    tryVerify(()=>item("chainDecline").visible && item("chainDecline").enabled)
                    compare(displays().length,0)
                }
            } finally {s.leave();s.chainMode=old}
        }
        function test_revealBeforeChain_data() {
            return [{tag:"我方展示时扣时",side:"00",clock:"hand"},{tag:"对方发动时扣时",side:"01",clock:"source"},
                    {tag:"我方正常展示",side:"00"},{tag:"对方正常展示",side:"01"}]
        }
        function test_revealBeforeChain(data) {
            client.enableHome()
            const s=client.session, oldMode=s.chainMode
            const send=hex=>testDriver.roomPacket(1,hex), item=name=>findChild(ui.contentItem,name)
            const le=code=>[0,8,16,24].map(n=>("0"+((code>>>n)&255).toString(16)).slice(-2)).join("")
            const layer=item("duelAnimations"), side=data.side
            testDriver.startSideLobby()
            try {
                tryCompare(s,"joined",true)
                testDriver.roomPacket(0x12,"00".repeat(18)+"b400")
                tryVerify(()=>s.info.timeLimit===180)
                verify(s.submitDeckData({main:Array(40).fill(89631139),extra:[],side:[]}))
                testDriver.sideTransition(true)
                send("040005401f0000401f000028000f0028000f00")
                send("2801");send("290400")
                send("5a0003"+le(23434538)+le(10045474)+le(14558127))
                send("5a0103"+le(0).repeat(3))
                for(let i=0;i<3;++i)
                    send("32"+le(89631139)+"0001"+(36-i).toString(16)+"0800040"+(i+1)+"01"+"00000000")
                tryVerify(()=>client.scene.opponentHand.length===3 && !item("homeTransition").moving,5000)
                s.chainMode=3
                testDriver.enablePracticeAnimations()
                send("46"+le(23434538)+side+"020000"+side+"0200"+le(23434538*16)+"01")
                tryVerify(()=>!!layer.handActivation)
                const decline=item("chainDecline"), source=item("chainQuestionSource")
                const timeline=findChild(layer.handActivation,"showCardTimeline")
                const sourceDuration=layer.handActivation.duration
                compare(sourceDuration,400)
                timeline.pause()
                send("1f000101"+le(10045474)+side+"0201")
                if(data.clock==="source")testDriver.roomPacket(0x18,"00000500")
                wait(240)
                verify(!!layer.handActivation)
                fuzzyCompare(layer.handActivation.y+layer.handActivation.height/2,layer.presentationCenter.y,1)
                verify(!layer.flights.some(f=>f.activationReveal))
                verify(!decline.visible && s.request.serial===undefined)
                timeline.resume()
                tryVerify(()=>layer.flights.some(f=>f.activationReveal))
                verify(!layer.handActivation)
                const reveal=layer.flights.find(f=>f.activationReveal)
                const travel=findChild(reveal,"cardFlightTravel")
                compare(reveal.duration,side==="00"?540:620)
                fuzzyCompare(reveal.duration*(1-2*reveal.revealTravel),400,0.1)
                tryVerify(()=>reveal.displayLift===1)
                travel.pause()
                send("5303000401000004020000040300")
                send("4701")
                if(data.clock==="hand")testDriver.roomPacket(0x18,"00000500")
                send("10000101"+"00".repeat(10)+le(14558127)+"00020200"+le(0))
                if(data.clock)tryVerify(()=>s.info.timePlayer===0)
                // 暂停到标称时长之后，确认由真正的回手帧放行。
                wait(reveal.duration+80)
                verify(reveal.showingFinal && !decline.visible && s.request.serial===undefined)
                compare(layer.targetHints.length,0)
                travel.resume()
                tryVerify(()=>layer.targetHints.length===3)
                verify(!layer.flights.some(f=>f.activationReveal))
                verify(!layer.handActivation)
                const tiles=layer.targetHints.map(h=>item("card-"+h.instance))
                for(const tile of tiles) {
                    tryVerify(()=>tile.showingTarget)
                    compare(tiles.filter(c=>c.showingTarget).length,1)
                    compare(tile.contentItem.opacity,1)
                    compare(tiles.filter(c=>findChild(c,"targetFocus").active).length,1)
                    verify(!!findChild(tile,"targetCorner-3"))
                    verify(!decline.visible && s.request.serial===undefined)
                }
                tryVerify(()=>decline.visible && decline.enabled,2000)
                compare(layer.targetHints.length,0)
                compare(s.request.responseLink.shownCode,10045474)
                compare(s.request.responseLink.player,Number(side))
                const hand=item(side==="00"?"ownHandRow":"opponentHandRow")
                const shown=findChild(hand,"card-"+s.request.responseLink.shownInstance)
                verify(shown.shown && shown.opacity===1 && shown.knownBackAmount===0)
                verify(source.visible && source.text.includes(client.cardInfo(23434538).name))
                verify(source.text.includes("展示") && source.text.includes(client.cardInfo(10045474).name))
                verify(source.mapToItem(item("chainQuestionText"),source.width,0).x<=0)
                tryCompare(layer,"presentationBusy",false)
                verify(shown.shown && source.visible)
                mouseClick(decline)
                tryVerify(()=>s.request.serial===undefined)
                verify(!shown.shown)
            } finally {
                s.leave()
                s.chainMode=oldMode
            }
        }
        function test_openingThroughDealAndFirstPhase() {
            client.enableHome()
            const s=client.session,oldMode=s.chainMode
            const send=hex=>testDriver.roomPacket(1,hex)
            const item=name=>findChild(ui.contentItem,name)
            const layer=item("duelAnimations"),banner=item("duelBanner")
            testDriver.startSideLobby()
            try {
                tryCompare(s,"joined",true)
                testDriver.roomPacket(0x12,"00".repeat(18)+"b400")
                tryVerify(()=>s.info.timeLimit===180)
                verify(s.submitDeckData({main:Array(40).fill(89631139),extra:[],side:[]}))
                testDriver.sideTransition(true)
                s.chainMode=3
                testDriver.enablePracticeAnimations()
                send("040005401f0000401f000028000f0028000f00")
                send("5a0005"+"a3a95705".repeat(5))
                send("5a0105"+"00000000".repeat(5))
                send("2800");send("290100")
                send("10000101"+"00".repeat(10)+"a3a957050002000000000000")
                tryCompare(banner,"opacity",1)
                compare(layer.tableDisplay,"opening")
                compare(banner.text,"决斗开始")
                compare(banner.readTime,400)
                tryVerify(()=>client.scene.ownHand.length===5 && client.scene.opponentHand.length===5)
                compare(layer.tableDisplay,"opening")
                verify(s.request.serial===undefined)
                tryCompare(layer,"tableDisplay","phase")
                compare(banner.text,"抽卡阶段")
                verify(s.request.serial===undefined)
                tryVerify(()=>item("chainDecline").visible && item("chainDecline").enabled)
                verify(!banner.playing)
                mouseClick(item("chainDecline"))
                tryVerify(()=>s.request.serial===undefined)
                // 随机破坏和移入墓地紧接到达，先在手牌原位亮完。
                const selected=client.scene.ownHand[1].instance
                send("51010100020100")
                send("32a3a95705000201000010000141000000")
                tryCompare(layer,"tableDisplay","random")
                const highlight=layer.flights.find(f=>f.randomSelection)
                const travel=findChild(highlight,"cardFlightTravel")
                travel.pause()
                compare(highlight.instance,selected)
                compare(highlight.duration,220)
                verify(!highlight.presentedCard.effectActive)
                verify(findChild(highlight.presentedCard,"cardFlash").active)
                wait(270)
                compare(client.scene.ownHand.length,5)
                compare(client.scene.ownGrave.length,0)
                travel.resume()
                tryVerify(()=>client.scene.ownGrave.length===1)
                compare(client.scene.ownGrave[0].instance,selected)
                verify(!layer.flights.some(f=>f.randomSelection))
            } finally {s.leave();s.chainMode=oldMode}
        }
        function test_sequentialTargetsAndResults() {
            client.enableHome()
            const s=client.session,oldMode=s.chainMode
            const send=hex=>testDriver.roomPacket(1,hex)
            const item=name=>findChild(ui.contentItem,name)
            const layer=item("duelAnimations"),banner=item("duelBanner"),decline=item("chainDecline")
            testDriver.startSideLobby()
            try {
                tryCompare(s,"joined",true)
                testDriver.roomPacket(0x12,"00".repeat(18)+"b400")
                tryVerify(()=>s.info.timeLimit===180)
                verify(s.submitDeckData({main:Array(40).fill(89631139),extra:[],side:[]}))
                testDriver.sideTransition(true)
                send("040005401f0000401f000028000f0028000f00")
                send("2801");send("290400")
                send("5a0001a3a95705")
                send("32a3a95705000126080010000100000000")
                send("32af23de00000125080020000800000000")
                tryVerify(()=>client.scene.ownBanished.length===1 && !item("homeTransition").moving,5000)
                s.chainMode=3
                testDriver.enablePracticeAnimations()
                send("53020010000000200000")
                const question="10000101"+"00".repeat(10)+"a3a957050002000000000000"
                send(question)
                const grave=item("targetSlide-0-16"),hidden=item("targetSlide-0-32")
                tryVerify(()=>grave.visible && grave.travel===1)
                compare(layer.targetHints.length,2)
                verify(!grave.concealed && !hidden.visible && !decline.visible)
                compare(grave.cardData.instance,client.scene.ownGrave[0].instance)
                verify(!layer.movingInstances.length)
                tryVerify(()=>hidden.visible && hidden.travel===1)
                verify(!grave.visible && hidden.concealed)
                verify(!hidden.cardData.code && !hidden.enabled)
                verify(!layer.movingInstances.length)
                verify(!decline.visible && s.request.serial===undefined)
                tryVerify(()=>decline.visible && decline.enabled)
                verify(!hidden.visible && !grave.visible)
                mouseClick(decline)
                tryVerify(()=>s.request.serial===undefined)
                tryCompare(layer,"activeCount",0)
                send("83010106");send("83010102");send("830103060204");send(question)
                for(const values of [[6],[2],[6,2,4]]) {
                    tryVerify(()=>layer.diceFlights.length===1 && layer.diceFlights[0].event.values.join(",")===values.join(","))
                    const roll=layer.diceFlights[0],timeline=findChild(roll,"diceTimeline")
                    compare(roll.event.duration-roll.event.settle-80,400)
                    tryVerify(()=>values.every((value,i)=>findChild(roll,"die-"+i).t===1))
                    for(let i=0;i<values.length;++i) {
                        const die=findChild(roll,"die-"+i)
                        compare(die.modelData,values[i])
                        if(i>0)verify(die.x>findChild(roll,"die-"+(i-1)).x)
                    }
                    verify(roll.settled && roll.fadeAfter>0)
                    timeline.pause()
                    wait(roll.event.duration)
                    compare(layer.diceFlights.length,1)
                    compare(layer.diceFlights[0],roll)
                    compare(roll.opacity,1)
                    verify(!decline.visible && s.request.serial===undefined)
                    timeline.resume()
                }
                tryVerify(()=>decline.visible && decline.enabled && !layer.pendingDisplayFrame)
                compare(layer.diceFlights.length,0)
                mouseClick(decline)
                tryVerify(()=>s.request.serial===undefined)
                const ribbon=findChild(banner,"ribbonTimeline")
                verify(!!ribbon)
                for(const [messages,expected,clock] of [
                    [["82010101","82010100"],["投掷硬币：正面","投掷硬币：反面"],false],
                    [["02090101000000","02090102000000"],["已选择：1","已选择：2"],true],
                    [["820103010100","8201020000"],["投掷硬币：正面 · 正面 · 反面","投掷硬币：反面 · 反面"],true]]) {
                    if(clock)testDriver.roomPacket(0x18,"00000f00")
                    for(const message of messages)send(message)
                    send(question)
                    for(const text of expected) {
                        tryCompare(banner,"text",text)
                        if(clock)compare(s.info.timePlayer,0)
                        compare(banner.duration-banner.enterTime-banner.exitTime,400)
                        tryCompare(banner,"opacity",1)
                        verify(banner.fadeAfter>0)
                        const title=findChild(banner,"duelBannerTitle")
                        compare(title.lineCount,1)
                        verify(!title.truncated)
                        ribbon.pause()
                        wait(banner.duration+30)
                        compare(banner.text,text)
                        compare(banner.opacity,1)
                        verify(!decline.visible && s.request.serial===undefined && banner.visible)
                        fuzzyCompare(banner.y+banner.height/2,layer.presentationCenter.y,1)
                        ribbon.resume()
                    }
                    tryVerify(()=>decline.visible && decline.enabled)
                    compare(banner.opacity,0)
                    verify(!banner.playing && !layer.pendingDisplayFrame)
                    mouseClick(decline)
                    tryVerify(()=>s.request.serial===undefined)
                }
                send("8509");send(question)
                tryVerify(()=>!!layer.gestureResult)
                wait(350)
                verify(!decline.visible && s.request.serial===undefined && item("openingDuel").visible)
                tryVerify(()=>decline.visible && decline.enabled)
                verify(!layer.gestureResult && !item("openingDuel").visible)
                mouseClick(decline)
                tryVerify(()=>s.request.serial===undefined)
                send("290800");send(question)
                tryVerify(()=>banner.phase && banner.playing)
                wait(215)
                verify(banner.visible && !decline.visible && s.request.serial===undefined)
                tryVerify(()=>decline.visible && decline.enabled)
                verify(!banner.playing && !layer.pendingDisplayFrame)
                mouseClick(decline)
                tryVerify(()=>s.request.serial===undefined)
            } finally {s.leave();s.chainMode=oldMode}
        }
        function test_protectedReads_data() {
            return ["ownDeck","otherDeck","unrelatedDeck","hand","faceDown","counter","zones","life","chain","negate"]
                .map(tag=>({tag:tag,kind:tag}))
        }
        function test_protectedReads(data) {
            client.enableHome()
            const s=client.session, old=s.chainMode, send=h=>testDriver.roomPacket(1,h)
            const item=n=>findChild(ui.contentItem,n), layer=item("duelAnimations"), wave=item("deckReveal")
            const events=[], record=e=>events.push(e)
            const code="a3a95705", move=(from,to)=>"32"+code+from+to+"00000000"
            const count=k=>events.filter(e=>e.kind===k).length
            const clock=()=>testDriver.roomPacket(0x18,"00001f00")
            testDriver.startSideLobby()
            try {
                tryCompare(s,"joined",true)
                testDriver.roomPacket(0x12,"00".repeat(18)+"b400")
                verify(s.submitDeckData({main:Array(40).fill(89631139),extra:[],side:[]}))
                testDriver.sideTransition(true)
                send("040005401f0000401f000028000f0028000f00")
                send("2800")
                send(move("00012708","00040201"))
                send(move("00012608","00080108"))
                send("5a0102"+"00".repeat(8))
                tryVerify(()=>client.scene.opponentHand.length===2 && !item("homeTransition").moving,5000)
                s.chainMode=3
                testDriver.enablePracticeAnimations()
                s.animationRequested.connect(record)
                if(data.kind.endsWith("Deck")) {
                    const p=data.kind==="ownDeck"?"00":"01"
                    send("1e"+p+"02"+code+p+"0125af23de00"+p+"0124")
                    tryVerify(()=>wave.active && wave.reading)
                    clock()
                    // 同区域、同卡号但位置不同，不能误判为可在原位选的公开牌。
                    const unrelated=data.kind==="unrelatedDeck"
                    send(unrelated?"0f0000010102"+code+"01011e00af23de0001011d00":"290400")
                    tryVerify(()=>wave.elapsed===wave.batch?.open)
                    compare(wave.batch.readMs,400)
                    wait(300)
                    verify(wave.visible && wave.reading && !count("banner"))
                    if(unrelated) {
                        tryVerify(()=>wave.collecting)
                        verify(!s.request.serial)
                        tryVerify(()=>s.request.message===15)
                    } else tryCompare(layer,"tableDisplay","phase")
                    verify(!wave.active)
                } else if(data.kind==="hand" || data.kind==="faceDown") {
                    const hand=data.kind==="hand"
                    send(hand?"1f000102"+code+"010200af23de00010201":"1f000101"+code+"000801")
                    clock()
                    send(move(hand?"01020000":"00080108",hand?"01100001":"00100001"))
                    tryCompare(layer,"tableDisplay","card")
                    const reveal=events.find(e=>e.kind==="reveal")
                    compare(reveal.duration-2*reveal.travel,400)
                    wait(400)
                    verify(!count("move"))
                    tryVerify(()=>count("move")>0)
                    verify(!layer.flights.some(f=>f.motion==="reveal"))
                } else if(data.kind==="counter" || data.kind==="negate") {
                    if(data.kind==="counter")send("6501000004020100")
                    else {
                        send("46"+code+"000402000004020000000001")
                        send("4701")
                        send("4b01")
                    }
                    clock()
                    // 另一格的移动照常进行，仅保护提示所在的卡。
                    send(move("00080108","00100001"))
                    send(move("00040201","00100101"))
                    tryVerify(()=>s.info.timePlayer===0)
                    tryVerify(()=>count("move")===1)
                    wait(85)
                    compare(count("move"),1)
                    tryVerify(()=>count("move")===2)
                    verify(!layer.flights.some(f=>f.motion==="highlight" || f.style==="negate"))
                } else if(data.kind==="zones") {
                    send("020b0000060000")
                    clock()
                    send("020b0000180000")
                    tryCompare(layer,"hintedZones",0x600)
                    wait(200)
                    compare(layer.hintedZones,0x600)
                    tryCompare(layer,"hintedZones",0x1800)
                    tryCompare(layer,"hintedZones",0)
                } else if(data.kind==="life") {
                    clock()
                    send("5b00e8030000")
                    send("5b00f4010000")
                    send("5c0020030000")
                    send("6400f4010000")
                    const delta=item("playerLifeDelta-0")
                    tryCompare(delta,"text","−1500")
                    wait(270)
                    compare(delta.text,"−1500")
                    tryCompare(delta,"text","+800")
                    wait(270)
                    compare(delta.text,"+800")
                    tryCompare(delta,"text","−500")
                } else {
                    send("46"+code+"000402000004020000000001")
                    send("4701")
                    send("46"+code+"000801000008010000000002")
                    send("4702")
                    clock()
                    send("4802");send("4902");send("4801");send("4901");send("4a")
                    tryCompare(layer,"tableDisplay","chain")
                    compare(count("chainSolve"),1)
                    tryVerify(()=>count("chainSolve")===2)
                    verify(layer.resolvingChain)
                    tryVerify(()=>!layer.resolvingChain && !item("chainMarkers").active.length)
                }
            } finally {
                s.animationRequested.disconnect(record)
                s.leave()
                s.chainMode=old
            }
        }
        function test_answerDuringPresentation_data() {
            return [{tag:"phases",phases:true},{tag:"dice",phases:false}]
        }
        function test_answerDuringPresentation(data) {
            client.enableHome()
            const session=client.session
            const send=hex=>testDriver.roomPacket(1,hex)
            const clock=()=>testDriver.roomPacket(0x18,"00000500")
            const animations=findChild(ui.contentItem,"duelAnimations")
            const decline=findChild(ui.contentItem,"chainDecline")
            const wave=findChild(ui.contentItem,"deckReveal")
            const oldMode=session.chainMode
            testDriver.startSideLobby()
            try {
                tryCompare(session,"joined",true)
                testDriver.roomPacket(0x12,"00".repeat(18)+"b400")
                tryVerify(()=>session.info.timeLimit===180)
                verify(session.submitDeckData({main:Array(40).fill(89631139),extra:[],side:[]}))
                testDriver.sideTransition(true)
                send("040005401f0000401f000028000f0028000f00")
                send("2800")
                tryVerify(()=>session.info.gameNumber===1 && !findChild(ui.contentItem,"homeTransition").moving,5000)
                session.chainMode=3
                testDriver.enablePracticeAnimations()
                if(data.phases) {
                    // 即使计时先到，六个阶段也要逐段播放。暂停第一段验证按实际退场放行。
                    const banner=animations.tableBanner, ribbon=findChild(banner,"ribbonTimeline")
                    const phases=["DRAW PHASE","STANDBY PHASE","MAIN PHASE 1","BATTLE PHASE","MAIN PHASE 2","END PHASE"]
                    for(const code of ["0100","0200","0400","0800","0001","0002"])send("29"+code)
                    clock()
                    send("5a0001a3a95705")
                    send("10000101"+"00".repeat(10)+"a3a957050002000000000000")
                    tryCompare(animations,"tableDisplay","phase")
                    tryCompare(banner,"opacity",1)
                    ribbon.pause()
                    animations.dismissPhase()
                    wait(430)
                    compare(session.info.timePlayer,0)
                    compare(session.info.ownTime,5)
                    compare(banner.subtitle,phases[0])
                    verify(banner.playing && banner.visible)
                    ribbon.resume()
                    for(const caption of phases) {
                        tryCompare(banner,"subtitle",caption)
                        compare(banner.duration,400)
                        verify(client.scene.ownHand.length===0 && !decline.visible)
                    }
                    tryVerify(()=>decline.visible && decline.enabled)
                    verify(!banner.playing && session.info.ownTime<5)
                    compare(client.scene.ownHand.length,1)
                    mouseClick(decline)
                    tryVerify(()=>session.request.serial===undefined)
                    compare(session.info.timePlayer,-1)
                    return
                }
                send("290400")
                tryCompare(animations,"tableDisplay","phase")
                tryVerify(()=>!animations.tableBanner.playing)
                // 单独检查掷骰开始时收到 5 秒计时，阶段内扣时由 phases 覆盖。
                send("5a0001a3a95705")
                send("830003010203")
                clock()
                send("10000101"+"00".repeat(10)+"a3a957050002000000000000")
                tryVerify(()=>animations.diceFlights.length===1,500)
                const dice=animations.diceFlights[0],timeline=findChild(dice,"diceTimeline")
                tryVerify(()=>findChild(dice,"die-2").t===1)
                timeline.pause()
                compare(session.info.ownTime,5)
                compare(session.info.timePlayer,0)
                wait(dice.event.duration)
                verify(dice.visible && dice.opacity===1 && !decline.visible && session.request.serial===undefined)
                timeline.resume()
                tryVerify(()=>decline.visible && decline.enabled)
                compare(animations.diceFlights.length,0)
                verify(!animations.pendingDisplayFrame)
                const candidate=session.request.options.find(o=>o.instance>0)
                verify(!!candidate && !animations.movingInstances.includes(candidate.instance))
                verify(!animations.phaseVisible)
                mouseClick(decline)
                tryVerify(()=>session.request.serial===undefined)
                compare(session.info.timePlayer,-1)
                // 翻两张后直接按原序号点第二张，倒计时内不等翻牌完成。
                send("1e0002a3a95705000126af23de00000125")
                clock()
                send("0f0000010102a3a9570500010000af23de0000010100")
                tryVerify(()=>wave.enabled && wave.choosing,350)
                compare(wave.elapsed,wave.batch.open)
                compare(wave.choices.get(wave.instances[1]).index,1)
                mouseClick(findChild(wave,"revealedCard-1"))
                tryVerify(()=>session.request.serial===undefined)
                compare(session.info.timePlayer,-1)
            } finally {
                session.leave()
                session.chainMode=oldMode
            }
        }
    }
}
