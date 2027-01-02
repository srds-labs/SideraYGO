import QtQuick
import QtQuick.Controls
import QtTest
import "../../qml" as App
import "../../qml/CardTypes.js" as CardTypes
import "../../qml/Theme.js" as Theme

Item {
    App.Main { id: ui; width: 1920; height: 1080; avatarLookupEnabled: false }
    Component {
        id: samplePanel
        App.DuelHistory { x: 460; y: 90; width: 258; height: 650; messages: [] }
    }
    TestCase {
        name: "DuelJournal"
        when: windowShown
        function item(name) {
            const result=findChild(ui.contentItem,name) || findChild(ui,name)
            verify(!!result,name)
            return result
        }
        function cleanup() {
            item("cardReferenceDialog").close()
            item("duelLogDialog").close()
            client.session.leave()
        }
        function test_cardFrames() {
            // 精简卡库没有仪式和灵摆，仍要区分仪式魔法、仪式怪兽和灵摆上半部的原卡框。
            for(const [type,color] of [[0x82,"#37c6a3"],[0xa1,"#8dcefb"],[0x1000011,"#f6d05a"],
                    [0x1000021,"#ed924f"],[0x1800021,"#111421"],[0x61,"#bb80eb"]])
                compare(CardTypes.historyFrameColor(type),color,type.toString(16))
            if(testDriver.practiceDataRoot())
                verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            const panel=createTemporaryObject(samplePanel,ui.contentItem,{width:320})
            const view=findChild(panel,"historyEntries")
            panel.messages=[{serial:1,kind:"chain",number:1,source:53129443,
                branches:[{label:"公开",cards:[10045474,14558127,44508094,29301450,45627618,0]}]}]
            tryVerify(()=>!!view.itemAtIndex(0))
            waitForRendering(panel)
            function checkFrame(code,color) {
                const card=findChild(view.itemAtIndex(0),"historyCard-"+code)
                verify(!!card && card.visible)
                const frame=findChild(card,"historyFrame")
                compare(frame.border.color,Qt.color(color),String(code))
                compare(frame.width,card.size)
                return card
            }
            const spell=checkFrame(53129443,"#37c6a3")
            checkFrame(10045474,"#ef78ae")
            checkFrame(14558127,"#ed924f")
            checkFrame(44508094,"#f5f8ff")
            checkFrame(29301450,"#367bea")
            const hidden=checkFrame(0,Theme.borderSoft)
            verify(!hidden.enabled && !findChild(hidden,"historyFrameOutline").visible)
            if(testDriver.practiceDataRoot()) {
                const xyz=checkFrame(45627618,"#111421")
                verify(findChild(xyz,"historyPendulumFrame").visible)
                verify(findChild(xyz,"historyFrameOutline").visible)
            }
            const outline=findChild(spell,"historyFrameOutline")
            mouseMove(spell,12,12)
            tryCompare(outline,"visible",true)
            compare(outline.border.color,Qt.color(Theme.gold))
            checkFrame(53129443,"#37c6a3")
            mouseMove(ui.contentItem,5,5)
            tryCompare(outline,"visible",false)

            // 回放跳转复用同一行时，旧卡的颜色不能带到卡背或下一张卡。
            panel.messages=[{serial:1,kind:"chain",number:1,source:0}]
            tryCompare(spell,"code",0)
            checkFrame(0,Theme.borderSoft)
            panel.messages=[{serial:1,kind:"chain",number:1,source:10045474}]
            tryCompare(spell,"code",10045474)
            checkFrame(10045474,"#ef78ae")
        }
        function test_cardNamesFollowRowCount() {
            if(testDriver.practiceDataRoot())
                verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            const panel=createTemporaryObject(samplePanel,ui.contentItem,{width:320})
            const view=findChild(panel,"historyEntries")
            const stars=[31425736,31603289]
            const rows=[
                {serial:1,kind:"chain",number:1,source:29369059,label:"发动",done:true,
                 branches:[{label:"手卡特召",cards:[stars[0]]},{label:"墓地特召",cards:[stars[1]]}]},
                {serial:2,kind:"chain",number:1,source:92731385,label:"发动",done:true,
                 branches:[{label:"卡组加手",cards:[74078255]},{label:"素材",cards:stars}]},
                {serial:3,kind:"move",label:"送墓",cards:stars},
                {serial:4,kind:"summon",label:"通常召唤",cards:[1225009]},
                {serial:5,kind:"attack",label:"直接攻击",source:68810435,amount:-1000,lp:7000}
            ]
            panel.messages=rows
            function checkName(i,code,single) {
                const card=findChild(view.itemAtIndex(i),"historyCard-"+code)
                verify(!!card && card.visible)
                const label=findChild(card,"historyCardName")
                compare(label.visible,single)
                compare(label.text,single ? client.cardInfo(code).name : "")
                verify(!label.truncated && label.implicitHeight<=card.height)
                if(single)verify(label.paintedWidth<=label.width+1)
                verify(card.height<=view.itemAtIndex(i).height)
            }
            for(const w of [320,228,166]) {
                panel.width=w
                tryVerify(()=>!!view.itemAtIndex(4))
                waitForRendering(panel)
                if(captureDirectory) {
                    panel.height=Math.ceil(view.contentHeight+76)
                    wait(160)
                }
                checkName(0,29369059,true)
                checkName(1,92731385,true)
                checkName(1,74078255,true)
                checkName(3,1225009,true)
                checkName(4,68810435,true)
                for(const code of stars) {
                    checkName(0,code,true)
                    checkName(1,code,false)
                    checkName(2,code,false)
                }
                if(captureDirectory) {
                    let saved=false
                    verify(panel.grabToImage(image=>{saved=image.saveToFile(captureDirectory+"/history-names-"+w+".png")}))
                    tryVerify(()=>saved)
                }
            }
        }
        function test_delayedDrawShowsEffectCard() {
            if(testDriver.practiceDataRoot())
                verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const s=client.session
            testDriver.startSideLobby()
            tryCompare(s,"inLobby",true)
            testDriver.sideTransition(true)
            const send=hex=>testDriver.roomPacket(1,hex)
            const u32=n=>[0,8,16,24].map(b=>((n>>b)&255).toString(16).padStart(2,"0")).join("")
            send("040005401f0000401f000028000f0028000f00")
            tryCompare(s,"inDuel",true)
            tryVerify(()=>!item("homeTransition").moving)
            send("5a0001"+u32(23434538))
            send("5a0001"+u32(42141493))
            send("2801");send("290400")
            send("46"+u32(23434538)+"00020000000200"+u32(23434538*16)+"01")
            send("32"+u32(23434538)+"000200000010000180000000")
            send("4701");send("4801");send("4901");send("4a")
            send("46"+u32(42141493)+"00020000000200"+u32(42141493*16)+"01")
            send("32"+u32(42141493)+"000200000010010180400000")
            send("4701");send("4801");send("4901");send("4a")
            send("32"+u32(29301450)+"014000000104020100080000")
            send("3e"+u32(29301450)+"01040201");send("3f")
            send("5a0001"+u32(89631139))
            send("5a0001"+u32(14558127))
            const view=item("historyEntries")
            const panel=item("duelHistory")
            tryVerify(()=>panel.messages.filter(r=>r.kind==="draw").length===2
                      && panel.messages[panel.messages.length-1].source===42141493,10000)
            compare(panel.messages.slice(-2).map(r=>r.source),[23434538,42141493])
            compare(s.duelHistory.slice(-2).map(r=>r.source),[23434538,42141493])
            tryVerify(()=>view.atYEnd && !!view.itemAtIndex(view.count-1))
            const row=view.itemAtIndex(view.count-2)
            const card=findChild(row,"historyCard-23434538")
            verify(!!card && card.visible && card.nameWidth>0)
            compare(row.verb,"抽卡 × 1")
            verify(findChild(row,"historyCard-89631139").visible)
            wait(200)
            if(captureDirectory) {
                let saved=false
                verify(panel.grabToImage(image=>{saved=image.saveToFile(captureDirectory+"/history-draw.png")}))
                tryVerify(()=>saved)
            }
            mouseMove(card,12,12)
            tryVerify(()=>client.detail.code===23434538)
            mouseMove(ui.contentItem,5,5)
            mouseClick(item("duelLogButton"))
            const dialog=item("duelLogDialog")
            tryCompare(dialog,"opened",true)
            const all=findChild(dialog.contentItem,"duelLogList")
            tryVerify(()=>all.atYEnd && !!all.itemAtIndex(all.count-1))
            const bird=findChild(all.itemAtIndex(all.count-1),"historyCard-42141493")
            // 展开记录把来源和抽到的卡放在同一行，两张都只显示卡图。
            verify(!!bird && bird.visible)
            compare(bird.nameWidth,0)
            const drawn=findChild(all.itemAtIndex(all.count-1),"historyCard-14558127")
            verify(drawn.visible)
            compare(drawn.nameWidth,0)
            if(captureDirectory) {
                let saved=false
                verify(all.grabToImage(image=>{saved=image.saveToFile(captureDirectory+"/history-draw-full.png")}))
                tryVerify(()=>saved)
            }
        }
        function test_costSelectionIsNotTarget() {
            if(testDriver.practiceDataRoot())
                verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            testDriver.startSideLobby()
            tryCompare(client.session,"inLobby",true)
            testDriver.sideTransition(true)
            const send=hex=>testDriver.roomPacket(1,hex)
            const u32=n=>[0,8,16,24].map(b=>((n>>b)&255).toString(16).padStart(2,"0")).join("")
            const trap=24749710, cost=70405001, summoned=44001993
            send("040005401f0000401f000028000f0028000f00")
            tryCompare(client.session,"inDuel",true)
            tryVerify(()=>!item("homeTransition").moving)
            send("5a010100000000")
            send("32"+u32(trap)+"000000000108000100000000")
            send("32"+u32(cost)+"000000000104000100000000")
            send("2800");send("290400")
            // 两颗心灵②：对方选中场上的怪兽支付费用，回手帧不再公开卡号。
            send("46"+u32(trap)+"01080000010800"+u32(trap*16+1)+"03")
            send("530101040001")
            send("3200000000010400010102010880000000")
            send("4703");send("4803")
            send("32"+u32(summoned)+"010200080104000100080000")
            send("3e"+u32(summoned)+"01040001");send("3f");send("4903")
            const panel=item("duelHistory"),view=item("historyEntries")
            tryVerify(()=>panel.messages.some(r=>r.source===trap && r.done),10000)
            tryVerify(()=>view.atYEnd && !!view.itemAtIndex(view.count-1))
            const row=view.itemAtIndex(view.count-1)
            compare(row.event.source,trap)
            if(captureDirectory) {
                wait(250)
                let saved=false
                verify(row.grabToImage(image=>{saved=image.saveToFile(captureDirectory+"/cost-selection.png")},
                                       Qt.size(Math.round(row.width*2),Math.round(row.height*2))))
                tryVerify(()=>saved)
            }
            compare(row.branches.length,2)
            compare(row.branches[0].why,"费用")
            compare(row.branches[0].cards[0],cost)
            compare(row.branches[1].label,"手卡特召")
            compare(row.branches[1].cards[0],summoned)
            const expanded=client.session.duelHistory.find(r=>r.source===trap)
            compare(expanded.label,"发动")
            verify(!expanded.cards)
        }
        function test_resolutionShowsAffectedMonster() {
            if(testDriver.practiceDataRoot())
                verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            testDriver.startSideLobby()
            tryCompare(client.session,"joined",true)
            testDriver.sideTransition(true)
            const u32=n=>[0,8,16,24].map(b=>((n>>>b)&255).toString(16).padStart(2,"0")).join("")
            const crown=98829635,monster=63977008
            for(const frame of ["040005401f0000401f000028000f0028000f00","2800","2801","290800","291000",
                "32"+u32(31425736)+"000000000004010100000000","32"+u32(monster)+"000000000104030100000000",
                "6e0104030100040101","32"+u32(crown)+"000000000008010100000000",
                "46"+u32(crown)+"00080101000801"+u32(crown*16)+"01","4701","4801",
                "530101040301","a00104030106"+u32(crown*16+1),"4901","4a"])
                testDriver.sendFixtureMessage(frame)
            const list=item("historyEntries")
            tryVerify(()=>list.itemAtIndex(list.count-1)?.event.source===crown && list.itemAtIndex(list.count-1).event.done,10000)
            const row=list.itemAtIndex(list.count-1)
            compare(row.branches.length,1)
            compare(row.branches[0].label,"效果适用")
            compare(row.branches[0].cards,[monster])
            // 结算数据先到，首次进入牌桌时分支委托可能要到下一帧才完成布局。
            tryVerify(()=>{
                const card=findChild(row,"historyCard-"+monster)
                return !!card && card.visible && card.nameWidth>0
            })
            const thumb=findChild(row,"historyCard-"+monster)
            compare(thumb.previewContext.player,1)
            compare(thumb.previewContext.instance,ui.scene.opponentMonsters[3].instance)
            verify(!row.event.targets)
            const history=client.session.duelHistory
            compare(history[history.length-1].label,"效果适用")
        }
        function test_returnHandBeforeRedraw() {
            if(testDriver.practiceDataRoot())
                verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const s=client.session
            testDriver.startSideLobby()
            tryCompare(s,"inLobby",true)
            testDriver.sideTransition(true)
            const send=hex=>testDriver.roomPacket(1,hex)
            const u32=n=>[0,8,16,24].map(b=>((n>>b)&255).toString(16).padStart(2,"0")).join("")
            send("040005401f0000401f000028000f0028000f00")
            tryCompare(s,"inDuel",true)
            tryVerify(()=>!item("homeTransition").moving)
            const hand=[14558127,89631139,46986414]
            send("5a0003"+hand.map(u32).join(""))
            send("2800")
            send("32"+u32(22589918)+"000000000008000100000000")
            send("46"+u32(22589918)+"000800000008000000000001")
            send("4701");send("4801")
            for(const slot of ["25","26","27"])
                send("32000000000002000a0001"+slot+"0840000000")
            const drawn=[10045474,53129443,83764718]
            send("2000");send("5a0003"+drawn.map(u32).join(""))
            send("4901");send("4a")
            const panel=item("duelHistory"),view=item("historyEntries")
            tryVerify(()=>panel.messages.some(r=>r.kind==="chain" && r.done),10000)
            tryVerify(()=>view.atYEnd && !!view.itemAtIndex(view.count-1))
            const row=view.itemAtIndex(view.count-1)
            compare(row.branches[0].cards.join(","),hand.join(","))
            compare(row.branches[1].label,"抽卡 × 3")
            compare(row.branches[1].cards.join(","),drawn.join(","))
            for(const code of drawn)verify(findChild(row,"historyCard-"+code).visible)
            for(const code of hand)verify(findChild(row,"historyCard-"+code).visible)
            mouseMove(findChild(row,"historyCard-"+hand[1]),8,8)
            tryVerify(()=>client.detail.code===hand[1])
            function capture(target,name) {
                if(!captureDirectory)return
                let saved=false
                verify(target.grabToImage(image=>{saved=image.saveToFile(captureDirectory+"/"+name+".png")}))
                tryVerify(()=>saved)
            }
            capture(panel,"history-return")
            mouseClick(item("duelLogButton"))
            const dialog=item("duelLogDialog")
            tryCompare(dialog,"opened",true)
            const all=findChild(dialog.contentItem,"duelLogList")
            tryVerify(()=>all.atYEnd && !!all.itemAtIndex(all.count-2))
            const moved=all.itemAtIndex(all.count-2)
            compare(moved.verb,"回卡组")
            for(const code of hand)verify(findChild(moved,"historyCard-"+code).visible)
            for(const code of drawn)verify(findChild(all.itemAtIndex(all.count-1),"historyCard-"+code).visible)
            capture(all,"history-return-full")
        }
        function test_chainFollowsOnFirstFrame() {
            const panel=createTemporaryObject(samplePanel,ui.contentItem)
            const view=findChild(panel,"historyEntries")
            const rows=Array.from({length:24},(_,i)=>({serial:i+1,kind:"summon",label:"通常召唤",cards:[14558127]}))
            const chain={serial:25,kind:"chain",number:1,source:14558127,label:"发动"}
            panel.messages=rows.concat([chain])
            tryVerify(()=>view.atYEnd && !!view.itemAtIndex(24))
            waitForRendering(panel)
            // 只检查最终位置会漏掉分支已经长高、列表下一帧才贴底的闪动。
            let worst=0,frames=0
            function checkFrame() {
                const last=view.itemAtIndex(24)
                worst=last ? Math.max(worst,Math.abs(last.y+last.height-view.contentY-view.height)) : Infinity
                ++frames
            }
            ui.frameSwapped.connect(checkFrame)
            try {
                const branches=[]
                for(const label of ["对象","送墓","加手"]) {
                    branches.push({label:label,cards:[53129443]})
                    const before=frames
                    panel.messages=rows.concat([Object.assign({},chain,{branches:branches.slice()})])
                    tryVerify(()=>frames>before)
                }
            } finally {
                ui.frameSwapped.disconnect(checkFrame)
            }
            fuzzyCompare(worst,0,0.5)
            verify(view.atYEnd && !view.unread)
        }
        function test_scrollBarReadingDuringAppend() {
            tryCompare(item("duelLogDialog"),"visible",false)
            const panel=createTemporaryObject(samplePanel,ui.contentItem)
            const view=findChild(panel,"historyEntries")
            const bar=view.ScrollBar.vertical
            panel.messages=Array.from({length:48},(_,i)=>({serial:i+1,kind:"summon",label:"通常召唤",cards:[14558127]}))
            tryVerify(()=>view.atYEnd && bar.size<0.5)
            waitForRendering(panel)
            mousePress(bar,bar.width/2,bar.height-14)
            mouseMove(bar,bar.width/2,bar.height/2,30)
            tryVerify(()=>bar.pressed && !view.atYEnd)
            const index=view.indexAt(1,view.contentY+1)
            const row=view.itemAtIndex(index)
            const top=row.y-view.contentY
            function checkPosition() {
                compare(view.itemAtIndex(index),row)
                fuzzyCompare(row.y-view.contentY,top,0.5)
            }
            panel.messages=panel.messages.concat([{serial:49,kind:"draw",label:"抽卡 × 1"}])
            waitForRendering(panel)
            checkPosition()
            mouseRelease(bar,bar.width/2,bar.height/2)
            tryCompare(view,"count",49)
            checkPosition()
            verify(view.unread)
            panel.messages=panel.messages.concat([{serial:50,kind:"draw",label:"抽卡 × 1"}])
            waitForRendering(panel)
            checkPosition()
            verify(view.unread)
            view.showLatest()
            tryVerify(()=>view.atYEnd && !view.unread)
        }
        function test_readingDuringAppend() {
            if(testDriver.practiceDataRoot())
                verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            const panel=createTemporaryObject(samplePanel,ui.contentItem)
            const view=findChild(panel,"historyEntries")
            const events=[
                {kind:"turn",side:1,game:1,turn:2,phaseName:"主要阶段 1"},
                {kind:"summon",from:2,label:"通常召唤",cards:[14558127]},
                {kind:"move",from:4,to:16,why:"素材",label:"送墓",cards:[14558127]},
                {kind:"summon",from:64,label:"特召",cards:[89631139]},
                {kind:"chain",number:1,source:14558127,label:"发动",done:true,
                 branches:[{label:"加手",cards:[53129443]}]},
                {kind:"move",from:1,to:2,label:"加手",cards:[53129443]},
                {kind:"position",side:0,label:"翻开",cards:[10045474]},
                {kind:"chain",side:0,number:1,source:10045474,label:"对象",cards:[53129443],done:true},
                {kind:"selection",side:0,label:"已选择：破坏"},
                {kind:"move",from:4,to:16,why:"破坏",label:"送墓",cards:[53129443]},
                {kind:"move",from:16,to:64,label:"回额外",cards:[0]},
                {kind:"reveal",label:"公开",cards:[14558127,89631139,53129443,10045474]}
            ]
            const rows=Array.from({length:60},(_,i)=>Object.assign({serial:i+1,side:1},events[i%events.length]))
            panel.messages=rows
            tryVerify(()=>view.count===rows.length && view.atYEnd)
            view.positionViewAtIndex(12,ListView.Beginning)
            view.contentY+=5
            view.savePosition()
            wait(180)
            const row=view.itemAtIndex(13)
            const card=findChild(row,"historyCard-14558127")
            verify(!!card)
            for(const index of [14,15,16,17,18,19]) {
                const entry=view.itemAtIndex(index)
                const other=findChild(entry,"historyCard-"+(entry.event.source || entry.event.cards[0]))
                compare(other.x,card.x)
            }
            const top=row.y-view.contentY
            panel.messages=rows.concat([{serial:61,kind:"draw",side:1,label:"抽卡 × 1"}])
            compare(view.itemAtIndex(13),row,"新记录到达时不重建正在回看的行")
            fuzzyCompare(row.y-view.contentY,top,0.5)
            waitForRendering(panel)
            compare(findChild(view.itemAtIndex(13),"historyCard-14558127"),card)
            fuzzyCompare(row.y-view.contentY,top,0.5)
            verify(view.unread)
            if(captureDirectory)grabImage(panel).save(captureDirectory+"/history-reading.png")
            const link=view.itemAtIndex(16)
            const child=findChild(link,"historyCard-53129443")
            verify(!!child)
            const updated=panel.messages.slice()
            view.unread=false
            updated[16]=Object.assign({},updated[16],{invalid:true,latestSerial:62})
            panel.messages=updated
            tryCompare(link.event,"invalid",true)
            compare(view.itemAtIndex(16),link)
            compare(findChild(link,"historyCard-53129443"),child)
            verify(view.unread)
            const attack={serial:62,kind:"attack",side:0,label:"攻击",source:14558127,cards:[89631139],amount:-3000,lp:5000}
            panel.messages=updated.slice(2).concat([attack])
            tryCompare(view,"count",60)
            waitForRendering(panel)
            compare(view.itemAtIndex(11),row)
            fuzzyCompare(row.y-view.contentY,top,0.5)
            compare(view.readingIndex,10)
            panel.width=158
            view.showLatest()
            tryVerify(()=>view.atYEnd && !view.unread)
            wait(150)
            const last=view.itemAtIndex(59)
            verify(last.damageBelow)
            if(captureDirectory)grabImage(panel).save(captureDirectory+"/history-narrow.png")
            // 录像回跳到当前阅读位置之前时，旧锚点已不存在，应恢复跟随。
            view.positionViewAtIndex(24,ListView.Beginning)
            view.savePosition()
            wait(100)
            verify(view.readingIndex>10)
            panel.messages=panel.messages.slice(0,6)
            tryCompare(view,"count",6)
            waitForRendering(panel)
            compare(view.readingIndex,-1)
            verify(view.atYEnd && !view.unread)
        }
        function test_cardFlow() {
            if(testDriver.practiceDataRoot())
                verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            const s=client.session
            testDriver.startSideLobby()
            tryCompare(s,"inLobby",true)
            testDriver.sideTransition(true)
            const send=hex=>testDriver.roomPacket(1,hex)
            const u32=n=>[0,8,16,24].map(b=>((n>>b)&255).toString(16).padStart(2,"0")).join("")
            const move=(code,from,to,reason)=>send("32"+u32(code)+from+to+u32(reason||0))
            const link=(code,at,index)=>send("46"+u32(code)+at+"00"+at+"000000000"+index)
            send("040005401f0000401f000028000f0028000f00")
            tryCompare(s,"inDuel",true)
            tryVerify(()=>!item("homeTransition").moving)
            send("5a010100000000")
            send("2801");send("2800");send("290100");send("5a0001"+u32(71039903));send("290400")
            move(48800175,"00000000","00080001")
            link(48800175,"000800",1)
            move(71039903,"00020000","00100001",0x4080);send("4701")
            link(14558127,"010200",2)
            move(14558127,"01020000","01100001",0x4080);send("4702")
            move(24224830,"00000000","00080101")
            link(24224830,"000801",3)
            send("530101100000");send("4703");send("4803")
            move(14558127,"01100000","01200001",64)
            send("4903");send("4c02");send("4902");send("4801")
            move(89631139,"00012600","00020008",64)
            move(38517737,"00012500","00020108",64)
            send("1f010002"+u32(89631139)+"000200"+u32(38517737)+"000201")
            send("4901");send("4a")
            move(38517737,"00020100","00040201",0x800)
            send("3e"+u32(38517737)+"00040201");send("3f")
            send("291000");send("6e0004020100000000");send("71");send("5b01b80b0000");send("72")
            tryVerify(()=>s.info.opponentLP===5000,15000)
            const view=item("historyEntries"),panel=item("duelHistory")
            tryVerify(()=>view.atYEnd && view.count>5)
            const links=panel.messages.filter(r=>r.kind==="chain")
            compare(links.length,3)
            verify(links[0].chainStart)
            compare(links[0].branches[0].why,"费用")
            compare(links[0].branches[1].cards.join(","),"89631139,38517737")
            verify(links[1].invalid)
            compare(links[2].cards[0],14558127)
            compare(links[2].branches[0].label,"对象")
            compare(links[2].branches[1].label,"除外")
            verify(!panel.messages.some(r=>r.kind==="move" && r.linkSerial))
            const draws=panel.messages.filter(r=>r.kind==="draw" && r.side===0)
            compare(draws.length,1)
            compare(draws[0].cards.join(","),"71039903")
            compare(panel.messages[panel.messages.length-1].amount,-3000)
            waitForRendering(ui.contentItem)
            wait(240)
            const last=view.itemAtIndex(view.count-1)
            const card=findChild(last,"historyCard-38517737")
            verify(!!card)
            mouseMove(card,12,12)
            tryVerify(()=>client.detail.code===38517737)
            mouseClick(card)
            const detail=item("cardReferenceDialog")
            tryCompare(detail,"opened",true)
            compare(detail.targetCode,38517737)
            detail.close()
            tryCompare(detail,"visible",false)
            mouseMove(ui.contentItem,5,5)
            for(const w of [1100,2560]){
                ui.width=w;ui.height=w===1100?760:1377
                waitForRendering(ui.contentItem)
                view.showLatest()
                wait(240)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/history-flow-"+w+".png")
            }
            mouseClick(item("duelLogButton"))
            const dialog=item("duelLogDialog")
            tryCompare(dialog,"opened",true)
            const all=findChild(dialog.contentItem,"duelLogList")
            compare(all.count,s.duelHistory.length)
            verify(all.count>view.count)
            const picker=findChild(dialog.contentItem,"logTurnPicker")
            tryCompare(picker,"count",2)
            wait(200)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/history-full.png")
            picker.activated(1)
            tryVerify(()=>all.indexAt(1,all.contentY+1)===picker.model[1].index)
            const index=picker.model[1].index
            const heading=all.itemAtIndex(index)
            const offset=heading.y-all.contentY
            const count=all.count
            send("2801")
            tryCompare(all,"count",count+1)
            waitForRendering(dialog.contentItem)
            compare(all.itemAtIndex(index),heading)
            fuzzyCompare(heading.y-all.contentY,offset,0.5)
            compare(picker.selected,1)
        }
    }
}
