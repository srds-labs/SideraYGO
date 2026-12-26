import QtQuick
import QtTest
import "../../qml" as App

Item {
    App.Main { id: ui; width: 1100; height: 760; avatarLookupEnabled: false }
    Component { id: projection; App.DeckProjection {} }
    TestCase {
        name: "ProjectionWork"
        when: windowShown && ui.visible
        function test_searchAfterLanding() {
            const editor=findChild(ui.contentItem,"deckEditorDialog")
            const results=findChild(editor,"deckSearchResults")
            const expand=findChild(editor,"openProjectionMotion")
            const view=createTemporaryObject(projection,ui.contentItem)
            client.deckEditor.clear()
            verify(client.deckEditor.add(89631139))
            view.sections=client.deckEditor.sections
            tryVerify(()=>!view.loading && view.mainCount===1)
            editor.openFrom(view)
            verify(expand.running && editor.pendingResults)
            compare(results.count,0)
            editor.close()
            tryCompare(editor,"visible",false)
            verify(!editor.pendingResults)
            compare(results.count,0)
            editor.openFrom(view)
            verify(editor.pendingResults)
            expand.complete()
            compare(editor.reveal,1)
            compare(results.count,0)
            tryVerify(()=>!editor.pendingResults && results.count>0)
            const count=results.count
            editor.close()
            tryCompare(editor,"visible",false)
            editor.openFrom(view)
            verify(!editor.pendingResults)
            compare(results.count,count)
            editor.visible=false
        }
        function test_retargetWhilePreparing() {
            const view=createTemporaryObject(projection,ui.contentItem)
            const cards=(n,code)=>({cards:Array(n).fill(client.cardInfo(code))})
            view.sections=[cards(1,46986414)]
            tryVerify(()=>!view.loading && view.mainCount===1)
            const first=findChild(view,"projectedDeckCard-0-0")
            const swaps=[]
            view.frontBufferChanged.connect(()=>swaps.push(view.mainCount))
            view.sections=[cards(60,14558127),cards(15,46986414),cards(15,89631139)]
            verify(view.loading)
            verify(!findChild(view,"loadingDeckCard-0-59"),"不要在换盒的这一帧创建整副卡表")
            compare(findChild(view,"projectedDeckCard-0-0"),first)
            // 前一副还在排队时，直接换成另一种长度。未完成的回调只能为最新牌表补卡位。
            view.sections=[cards(40,89631139),cards(0,0),cards(3,46986414)]
            tryVerify(()=>!view.loading && view.mainCount===40)
            compare(findChild(view,"projectedDeckCard-0-39").cardData.code,89631139)
            compare(findChild(view,"projectedDeckCard-2-2").cardData.code,46986414)
            compare(findChild(view,"projectedDeckCard-1-0"),null)
            compare(swaps.length,1)
        }
    }
}
