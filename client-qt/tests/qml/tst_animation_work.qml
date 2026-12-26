import QtQuick
import QtTest
import "../../qml" as App

Item {
    id: host
    Component { id: queueComponent; App.FrameWorkQueue { suspended: true } }
    Component { id: ownerComponent; Item {} }
    Component {
        id: animationComponent
        App.DuelAnimations {
            width: 800; height: 600
            compactPiles: true
            locate: location=>({x:location.location===1?200:380,y:180,width:80,rotation:0})
        }
    }
    TestCase {
        name: "AnimationWork"
        when: windowShown
        function test_queueLifetime() {
            const queue=createTemporaryObject(queueComponent,host)
            const owner=ownerComponent.createObject(host)
            const calls=[]
            queue.enqueue(host,()=>calls.push("old"))
            queue.enqueue(host,()=>{
                calls.push("first")
                queue.enqueue(host,()=>calls.push("next"))
            })
            compare(queue.pending,1)
            queue.drain(4)
            compare(calls,["first"])
            queue.enqueue(owner,()=>calls.push("gone"))
            owner.destroy()
            testDriver.processVideoFrame()
            queue.drain(1)
            compare(calls,["first","next"])
            queue.drain(4)
            compare(calls,["first","next"])
            compare(queue.pending,0)
            queue.suspended=false
            queue.enqueue(host,()=>calls.push("auto"))
            tryCompare(queue,"pending",0)
            compare(calls,["first","next","auto"])
            verify(!queue.running)
        }
        function test_compactPileProjection() {
            let calls=0
            const layer=createTemporaryObject(animationComponent,host,{locate:location=>{
                ++calls
                return {x:location.location===1?200:380,y:180,width:80,rotation:0}
            }})
            for(let i=0;i<20;++i)layer.play({
                kind:"move",moreMoves:i<19,duration:200,delay:i*4,
                from:{player:0,location:1,sequence:19-i,count:20},to:{player:0,location:16,sequence:i},
                fromCard:{code:0,known:false,faceDown:true},
                card:{instance:300+i,known:true,code:89631139,location:16}})
            compare(calls,2)
            verify(layer.flights.slice(1).every(f=>!f.presentedCard))
            layer.flights[0].moveClock.elapsed=64
            compare(calls,2)
            compare(layer.flights.filter(f=>f.presentedCard).length,17)
            layer.compactPiles=false
            verify(calls>2)
            layer.clear()
        }
        function test_coverAfterReuse() {
            const queue=createTemporaryObject(queueComponent,host)
            const layer=createTemporaryObject(animationComponent,host,{workQueue:queue})
            for(let i=0;i<12;++i) {
                queue.drain(4)
                compare(layer.spareFaces.length,i+1)
            }
            compare(queue.pending,0)
            const face=layer.spareFaces[11]
            const preview=findChild(face,"flightPreview")
            function play(i,hidden) {
                layer.play({kind:"move",duration:400,
                    from:{player:0,location:1,sequence:39-i},to:{player:0,location:hidden?32:16,sequence:i},
                    fromCard:{code:0,known:false,faceDown:true},
                    card:{instance:100+i,code:89631139,known:!hidden,faceDown:hidden,location:hidden?32:16}})
            }
            play(0,false)
            compare(layer.flights[0].presentedCard,face)
            verify(!!preview.source.toString())
            layer.flights[0].progress=0.95
            compare(face.cardData.code,89631139)
            layer.clear()
            compare(face.flight,null)
            verify(face.cardData.empty)
            compare(preview.source.toString(),"")
            play(1,true)
            compare(layer.flights[0].presentedCard,face)
            layer.flights[0].progress=0.95
            compare(face.cardData.kind,"hidden")
            compare(preview.source.toString(),"")
            compare(findChild(face,"cardArtwork").number,0)
            layer.clear()
            for(let i=0;i<40;++i)play(i,true)
            compare(layer.activeCount,40)
            layer.clear()
            testDriver.processVideoFrame()
            compare(layer.activeCount,0)
            compare(layer.spareFaces.length,32)
            verify(layer.spareFaces.every(f=>!f.flight && f.cardData.empty))
        }
    }
}
