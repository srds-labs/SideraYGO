import QtQuick
import QtTest
import "../../qml" as App

Item {
    App.Main {id:ui;width:1440;height:940;avatarLookupEnabled:false}
    TestCase {
        name:"DeckReveal"
        when:windowShown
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
    }
}
