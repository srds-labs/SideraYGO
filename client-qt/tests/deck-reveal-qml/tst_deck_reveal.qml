import QtQuick
import QtTest
import "../../qml" as App

Item {
    App.Main {id:ui;width:1440;height:940;avatarLookupEnabled:false}
    TestCase {
        name:"DeckReveal"
        when:windowShown
        function test_sharedPile_data() { return [5,20,40].map(count=>({tag:String(count),count})) }
        function test_sharedPile(data) {
            const wave=findChild(ui.contentItem,"deckReveal")
            const surface=findChild(ui.contentItem,"duelAnimations")
            const cards=Array.from({length:data.count},(_,i)=>({instance:900+i,known:false,faceDown:true}))
            const initialWidth=ui.width
            let calls=0
            wave.locate=spot=>{++calls;return surface.locate(spot)}
            try {
                wave.open({cards,player:0,count:40,open:2500})
                const first=findChild(wave,"revealedCard-0").parent
                const last=findChild(wave,"revealedCard-"+(data.count-1)).parent
                calls=0
                wave.elapsed=100
                verify(first.pose.center.x<last.pose.center.x || first.pose.center.y<last.pose.center.y)
                compare(calls,1,"同一批同一帧只定位一次")
                wave.elapsed=290
                verify(first.pose && last.pose)
                compare(calls,1,"完全摊开无需重复投影")
                wave.returning=0.5
                verify(first.pose && last.pose)
                compare(calls,2,"回收时恢复共享堆顶")
                const oldWidth=wave.width
                ui.width=initialWidth-120
                tryVerify(()=>wave.width!==oldWidth && calls>2,3000,"更新实际内容区后须重新定位堆顶")
                waitForRendering(ui.contentItem)
                const expected=surface.locate({player:0,location:1,count:40})
                fuzzyCompare(wave.pilePose.center.x,expected.center.x,0.1)
                fuzzyCompare(wave.pilePose.center.y,expected.center.y,0.1)
            } finally {
                wave.clear()
                ui.width=initialWidth
                wave.locate=Qt.binding(()=>surface.locate)
            }
        }
        function test_excavate_data() {
            return [{tag:"six",count:6,reversed:false},{tag:"reversed",count:3,reversed:true},
                {tag:"duality",count:3,reversed:false,shuffle:true}]
        }
        function test_excavate(data) {
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            testDriver.enablePracticeAnimations()
            const session=client.session, wave=findChild(ui.contentItem,"deckReveal")
            const control=findChild(ui.contentItem,"duelInteraction")
            const pot=data.shuffle?98645731:84211599
            const cards=[pot,89631139,89631139,89631139,data.reversed?62966332:89631139]
            const rest=Array.from({length:35},(_,i)=>data.reversed?89631139:[89631139,46986414,53129443,83764718][i%4])
            const deck={main:cards.concat(rest),extra:Array(data.count).fill(23995346),side:[]}
            const spells=data.reversed?[62966332,pot]:[pot]
            const events=[]
            const observe=e=>{
                events.push(e)
                if(e.kind==="deckReveal") {
                    verify(wave.active)
                    verify(!findChild(ui.contentItem,"duelField").counterLayer)
                }
            }
            session.animationRequested.connect(observe)
            try {
                verify(client.engine.startCustomPractice(deck,cards))
                for(let step=0;step<20;++step){
                    tryVerify(()=>!client.engine.busy && session.request.serial!==undefined,12000)
                    const r=session.request
                    if(r.message===15 && r.options[0].location===1)break
                    let options=r.options.slice(0,r.min)
                    if(r.message===11){
                        const code=spells.shift()
                        const effect=r.options.find(o=>o.code===code && o.action==="发动效果")
                        verify(!!effect,JSON.stringify(r))
                        options=[effect]
                    }else if(r.message===16)options=[r.options.find(o=>o.decline)]
                    else if(r.message===14)options=[r.options[r.options.length-1]]
                    verify(session.answer(r.serial,options.map(o=>o.index)))
                }
                compare(session.request.message,15)
                tryCompare(wave,"enabled",true,1000)
                compare(wave.instances.length,data.count)
                compare(wave.batch.open,data.reversed?240:480+(data.count-1)*40)
                verify(wave.batch.cards.every(c=>c.faceDown!==data.reversed))
                verify(!control.gallery.visible)
                const action=findChild(wave,"deckRevealAction")
                verify(action.visible && !action.truncated)
                compare(action.text,"加入手卡")
                compare(findChild(wave,"deckRevealSource").text,"我方卡组")
                compare(findChild(ui.contentItem,"cardPile-0-1").count,35-data.count)
                const click=i=>mouseClick(findChild(wave,"revealedCard-"+i))
                const chosen=wave.instances[1]
                const code=wave.batch.cards[1].code
                for(const card of wave.batch.cards)compare(wave.choices.get(card.instance).code,card.code)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/wave-"+data.tag+".png")
                click(1)
                if(data.shuffle) {
                    tryVerify(()=>session.request.message===11,10000)
                    verify(!wave.active)
                    const collect=events.findIndex(e=>e.kind==="deckReturn")
                    verify(collect>0 && events.slice(collect+1).some(e=>e.kind==="shuffle" && e.delay===events[collect].duration))
                    return
                }
                tryVerify(()=>session.request.message===25 && wave.enabled,10000)
                compare(action.text,"依次点选")
                verify(!findChild(wave,"deckRevealSource").visible)
                verify(events.some(e=>e.kind==="move" && e.fromCard.instance===chosen && e.to.location===2 && e.card.code===code))
                verify(!wave.instances.includes(chosen))
                compare(wave.instances.length,data.count-1)
                const order=data.count===6?[2,0,5,4,3]:[2,0]
                const option=i=>session.request.options.find(o=>o.instance===wave.batch.cards[i].instance).index
                click(order[0])
                compare(control.selected,[option(order[0])])
                mouseClick(findChild(wave,"revealedCard-0"),5,5,Qt.RightButton)
                compare(control.selected.length,0)
                for(const [n,i] of order.entries()){
                    click(i)
                    if(n<order.length-1)compare(control.selected,order.slice(0,n+1).map(option))
                    if(n===1 && captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/sorting-"+data.tag+".png")
                }
                tryVerify(()=>session.request.message===11,10000)
                tryCompare(wave,"active",false)
                compare(events.filter(e=>e.kind==="deckReveal").length,1)
                compare(events.filter(e=>e.kind==="deckReturn").length,1)
                compare(events.filter(e=>e.kind==="peek" && e.from.location===1).length,0)
                compare(client.scene.ownDeck.length,34)
            } finally {
                session.animationRequested.disconnect(observe)
                client.engine.stopPractice()
            }
        }
        function test_revealedBatchToGrave_data() {
            return [{tag:"distinct",repeat:false},{tag:"sameName",repeat:true}]
        }
        function test_revealedBatchToGrave(data) {
            if(!testDriver.practiceDataRoot()){skip("需要本地引擎资源");return}
            verify(client.loadData("file:///"+testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            testDriver.enablePracticeAnimations()
            const item=name=>findChild(ui.contentItem,name) || findChild(ui,name)
            const session=client.session,layer=item("duelAnimations"),wave=item("deckReveal")
            const hexByte=n=>("0"+(n&255).toString(16)).slice(-2)
            const le=c=>[0,8,16,24].map(n=>hexByte(c>>>n)).join("")
            const send=hex=>testDriver.sendFixtureMessage(hex)
            const spell=58577036,count=40
            const codes=[10000000,10000010,10000020,10000030,10000040,10000080,10000090,10002346,
                10004783,10012614,10019086,10024317,10026986,10028593,1003028,10032958,
                10035717,1003840,10040267,10045474,1005587,10060427,1006081,10065487,
                10069180,10071151,10080320,10097168,10110717,10113611,10117149,10118318,
                10125011,10131855,10132124,10136446,10140443,10158145,10163855,10178757]
            if(data.repeat)codes.fill(codes[0])
            const mill=(code,source,target)=>send("32"+le(code)+"0001"+hexByte(source)+"080010"+hexByte(target)+"0140000000")
            let tiles=[],origins=[],updates=0,starts=[],deckCount,graveCount,afterMill
            const changed=()=>++updates
            const observe=e=>{
                if(e.kind==="deckReveal")
                    tiles=wave.instances.map((id,i)=>findChild(wave,"revealedCard-"+i).parent)
                if(e.kind!=="move" || e.from.location!==1)return
                // 第一条移动还在排队，按实例记录整组的真实展示位置。
                if(!origins.length) {
                    origins=wave.instances.map((id,i)=>({id,center:tiles[i].pose.center}))
                    wave.instancesChanged.connect(changed)
                }
                if(e.moreMoves)return
                starts=layer.pileMoves.map(f=>({id:f.instance,center:f.from.center,delay:f.delay,
                    visible:f.visible && !!f.presentedCard,code:f.initialCard.code}))
                deckCount=item("cardPile-0-1").count
                graveCount=item("cardPile-0-16").count
                afterMill=client.scene.ownGrave.length
            }
            testDriver.startSideLobby()
            try {
                tryCompare(session,"joined",true)
                testDriver.sideTransition(true)
                send("040005"+le(8000)+le(8000)+"3a000f0028000f00")
                send("2800");send("290400")
                send("5a0005"+le(spell)+le(89631139).repeat(4))
                tryVerify(()=>client.scene.ownHand.length===5 && !layer.presentationBusy)
                for(let i=0;i<8;++i)mill(codes[i],52-i,i)
                send("32"+le(spell)+"000200000008020101000000")
                send("46"+le(spell)+"00080201000802"+le(spell*16)+"01")
                send("4701");send("4801")
                const markers=item("chainMarkers")
                tryVerify(()=>markers.links[0]?.resolving && !layer.presentationBusy && !layer.activeCount)
                compare(client.scene.ownDeck.length,45)
                compare(client.scene.ownGrave.length,8)
                session.animationRequested.connect(observe)
                // 名推理先公开卡组顶，再把这批牌送墓，最后魔法卡自身入墓。
                send("1e00"+hexByte(count)+codes.map((c,i)=>le(c)+"0001"+hexByte(44-i)).join(""))
                for(let i=0;i<count;++i)mill(codes[i],44-i,8+i)
                send("4901");send("4a")
                send("32"+le(spell)+"000802010010"+hexByte(48)+"0100000000")
                tryVerify(()=>client.scene.ownGrave.length===49 && !layer.presentationBusy)
                compare(origins.length,count)
                compare(starts.length,count)
                compare(starts.map(s=>s.id),origins.map(o=>o.id))
                compare(starts.filter((s,i)=>Math.hypot(s.center.x-origins[i].center.x,
                    s.center.y-origins[i].center.y)>0.5).length,0,"偏离原位的飞牌数")
                compare(starts.map(s=>s.code),codes)
                verify(starts.every(s=>s.visible))
                verify(starts[count-1].delay>starts[0].delay)
                compare(updates,1)
                compare(deckCount,5)
                compare(graveCount,8)
                compare(afterMill,48)
                compare(item("cardPile-0-1").count,5)
                compare(item("cardPile-0-16").count,49)
                compare(client.scene.ownGrave.slice(8,48).map(c=>c.instance),origins.map(o=>o.id))
                compare(client.scene.ownGrave.slice(8).map(c=>c.code),codes.concat(spell))
            } finally {
                wave.instancesChanged.disconnect(changed)
                session.animationRequested.disconnect(observe)
                session.leave()
            }
        }
    }
}
