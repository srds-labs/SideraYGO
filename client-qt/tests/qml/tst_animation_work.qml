import QtQuick
import QtTest
import "../../qml" as App

Item {
    id: host
    Component { id: glintComponent; App.StardustGlints {width:175; height:252; angle:0; lift:0.1} }
    Component { id: queueComponent; App.FrameWorkQueue { suspended: true } }
    Component { id: ownerComponent; Item {} }
    Component { id: historyComponent; App.HistoryList {width:240; height:360; delegate: Item {width:240; height:24}} }
    Component { id: matComponent; App.MatBinding {} }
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
        function test_sharedFlightLight() {
            const first=createTemporaryObject(glintComponent,host)
            const second=createTemporaryObject(glintComponent,host)
            verify(first instanceof Image)
            tryCompare(first,"status",Image.Ready)
            const start=first.source.toString()
            first.lift=0.8
            compare(first.source.toString(),start)
            compare(first.opacity,0.8)
            first.angle=0.3
            verify(first.source.toString()!==start)
            second.angle=0.301
            compare(second.source,first.source)
            first.angle=0.9
            second.angle=2.8
            compare(second.source,first.source)
            compare(first.status,Image.Ready)
        }
        function test_historyPublishesOneBatch() {
            const view=createTemporaryObject(historyComponent,host)
            const rows=Array.from({length:500},(_,i)=>({serial:i+1,label:"记录"+i}))
            view.journal=rows.slice(0,10)
            let changes=0
            view.model.countChanged.connect(()=>++changes)
            view.journal=rows
            compare(changes,1,"定位或补齐一批记录只应插入一次")
            compare(view.count,500)
            view.journal=rows.slice(250).concat([{serial:501,label:"下一条"}])
            compare(view.count,251)
            compare(view.model.get(0).serial,251)
            compare(view.model.get(250).serial,501)
            view.journal=[rows[0],rows[2],rows[4]]
            compare(view.model.get(1).serial,3)
            view.journal=[rows[0],rows[3],rows[4]]
            compare(view.model.get(1).serial,4)
            compare(view.latestSerial,5)
        }
        function test_trimmedMatSkipsTransparentCenter() {
            const mat=createTemporaryObject(matComponent,host)
            function layersAt(x,y) {
                return mat.children.filter(item=>item instanceof Image && item.visible
                    && x>=item.x && x<item.x+item.width && y>=item.y && y<item.y+item.height).length
            }
            const x=mat.width/2,y=mat.height/2
            for(const trim of [0,12]) {
                mat.trim=trim
                compare(layersAt(x,y),0,"包边不绘制卡垫中心的透明区域")
                for(const [px,py] of [[trim+2,y],[mat.width-trim-2,y],[x,12],[x,mat.height-12]])
                    compare(layersAt(px,py),1)
            }
            mat.solid=true
            compare(layersAt(x,y),1,"首页的实心卡垫仍铺满")
        }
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
        function test_projectCoincidentMoves() {
            let calls=0
            const layer=createTemporaryObject(animationComponent,host,{locate:zone=>{
                const point={x:120,y:120}
                const pose={slot:{},center:point,corners:[point,point,point,point],rotation:0}
                pose.placement=(to,travel,progress)=>{
                    ++calls
                    return {corners:pose.corners,rotation:0,camera:{x:0,y:0,z:1024},clearance:10}
                }
                return pose
            }})
            for(let i=0;i<10;++i)layer.play({kind:"move",moreMoves:i<9,duration:220,
                from:{player:0,location:1,count:40},to:{player:0,location:16,count:10},
                fromCard:{code:0,known:false,faceDown:true},
                card:{instance:10+i,code:89631139,known:true,location:16}})
            calls=0
            layer.flights[0].moveClock.elapsed=55
            compare(calls,1)
            compare(layer.flights[0].pose,layer.flights[9].pose)
            layer.flights[9].progress=0.4
            compare(calls,2)
            layer.clear()
        }
        function test_deliverSelectableBatchOnce() {
            const layer=createTemporaryObject(animationComponent,host)
            const options=[]
            for(let i=0;i<20;++i) {
                const instance=60+i
                if(i<18)options.push({instance})
                layer.play({kind:"move",moreMoves:i<19,duration:300,delay:i*4,
                    from:{player:0,location:1,sequence:39-i,count:40},to:{player:0,location:16,sequence:i},
                    fromCard:{code:0,known:false,faceDown:true},
                    card:{instance,known:true,code:89631139,location:16}})
            }
            let updates=0
            layer.movingInstancesChanged.connect(()=>++updates)
            layer.prepareInput(options)
            compare(updates,1)
            compare(layer.movingInstances,[78,79])
            layer.clear()
        }
        function test_resizeWhileMoving_data() {
            return [{tag:"cold",warm:false},{tag:"warm",warm:true}]
        }
        function test_resizeWhileMoving(data) {
            const queue=createTemporaryObject(queueComponent,host)
            const layer=createTemporaryObject(animationComponent,host,{workQueue:queue,atTable:true})
            if (data.warm) {
                for (let i=0;i<40;++i)queue.drain(4)
                compare(queue.pending,0)
                compare(layer.activeCount,0)
                compare(layer.spareFlights.length,40)
                compare(layer.spareFaces.length,32)
                verify(layer.spareFlights.every(f=>f.parked && !f.presentedCard && !f.visible))
            }
            layer.locate=zone=>({x:layer.width*(zone.location===2 ? 0.3 : 0.65),y:layer.height/3,width:80})
            const from={location:2,player:0,sequence:0}, to={location:4,player:0,sequence:0}
            const card={code:89631139,instance:1}
            layer.play({kind:"move",from,to,fromCard:card,card,duration:600})
            layer.play({kind:"attack",from:to,to:from,duration:600})
            compare(layer.activeCount,2)
            compare(layer.spareFlights.length,data.warm ? 39 : 0)
            verify(layer.flights[0].departed && !!layer.flights[0].presentedCard)
            layer.width=1200
            layer.height=820
            tryVerify(()=>layer.flights[0].to.center.x===820)
            compare(layer.flights[0].from.center.x,400)
            compare(layer.attackMotion.from.center.x,820)
            compare(layer.attackMotion.to.center.x,400)
            fuzzyCompare(layer.attackMotion.to.center.y,820/3+40*254/177,0.1)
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
            compare(preview.sourceSize,findChild(face,"cardArtwork").sourceSize)
            compare(preview.mipmap,findChild(face,"cardArtwork").mipmap)
            layer.flights[0].progress=0.95
            compare(face.cardData.code,89631139)
            compare(preview.fillMode,findChild(face,"cardArtwork").fillMode)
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
