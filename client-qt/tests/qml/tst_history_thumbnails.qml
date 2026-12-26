import QtQuick
import QtTest
import "../../qml" as App

Item {
    // 手动交付下一帧的工作，避免依赖测试机的渲染速度。
    App.FrameWorkQueue { id: queue; suspended: true }
    Window {
        id: host
        visible: true
        width: 320; height: 240
        property var frameWorkQueue: queue
        property bool videoRendering: false
        function trackReading() {}
        function previewOnHover() {}
    }
    Component {
        id: sampleCard
        App.HistoryCard { x: 30; y: 40; size: 32; nameWidth: 180; code: 89631139 }
    }
    Component {
        id: sampleList
        App.HistoryList {
            x: 30; y: 40; width: 196; height: 100
            delegate: App.HistoryEntry {}
        }
    }
    TestCase {
        name: "HistoryThumbnails"
        when: windowShown
        function flush() {
            const count=queue.pending
            for(let i=0; i<count && queue.pending; ++i) queue.drain(1)
            compare(queue.pending,0)
        }
        function cleanup() {
            host.videoRendering=false
            host.frameWorkQueue=queue
            flush()
        }
        function test_queueAndReuse() {
            const thumb=createTemporaryObject(sampleCard,host.contentItem)
            compare(thumb.title,client.cardInfo(thumb.code).name)
            verify(thumb.enabled && thumb.visible)
            compare(thumb.imageCode,-1)
            thumb.code=14558127
            thumb.code=53129443
            compare(queue.pending,1)
            const geometry=[thumb.width,thumb.height]
            flush()
            compare(thumb.imageCode,53129443)
            compare(thumb.card.code,53129443)
            compare([thumb.width,thumb.height],geometry)
            thumb.code=14558127
            compare(thumb.card,null)
            thumb.code=0
            flush()
            compare(thumb.imageCode,0)
            compare(thumb.card,null)
            verify(!thumb.enabled)
            // 导出和没有帧队列的窗口不能依赖下一次交帧。
            host.videoRendering=true
            thumb.code=89631139
            compare(thumb.imageCode,89631139)
            host.frameWorkQueue=null
            host.videoRendering=false
            thumb.code=14558127
            compare(thumb.imageCode,14558127)
            compare(queue.pending,0)
        }
        function test_viewport() {
            const list=createTemporaryObject(sampleList,host.contentItem)
            const cards=Array.from({length:40},(_,i)=>10001+i)
            list.journal=[{serial:1,kind:"chain",number:1,source:89631139,
                           branches:[{label:"送墓",cards:cards}]}]
            tryVerify(()=>list.itemAtIndex(0)?.height>list.height*2)
            waitForRendering(list)
            const row=list.itemAtIndex(0)
            const first=findChild(row,"historyCard-89631139")
            const last=findChild(row,"historyCard-10040")
            verify(!!first && !!last)
            list.positionViewAtBeginning()
            verify(!!first.pending)
            // 在队列消费前滚动。原先可见的卡不再加载，分支末尾的卡按需补齐。
            list.positionViewAtEnd()
            const top=list.contentY,height=row.height
            flush()
            compare(first.imageCode,-1)
            compare(last.imageCode,10040)
            compare(list.contentY,top)
            compare(row.height,height)
            list.positionViewAtBeginning()
            flush()
            compare(first.imageCode,89631139)
            compare(row.height,height)
        }
    }
}
