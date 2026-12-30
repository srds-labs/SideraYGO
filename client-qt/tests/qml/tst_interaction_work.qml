import QtQuick
import QtTest
import "../../qml" as App

Item {
    App.Main { id: ui; width: 1440; height: 940; avatarLookupEnabled: false }
    TestCase {
        name: "InteractionWork"
        when: windowShown && ui.visible
        SignalSpy { id: details; target: client; signalName: "detailChanged" }

        function test_sameDetail() {
            // 使用真实回放中的两张同名手牌，不依赖其他用例是否已离开示例牌桌。
            verify(testDriver.startFastReplayFixture(false,2))
            try {
                client.session.seekReplay(3)
                const hand=client.scene.ownHand
                compare(hand.length,2)
                compare(hand[0].code,89631139)
                compare(hand[1].code,hand[0].code)
                verify(hand[0].instance!==hand[1].instance)
                client.hoverCard(hand[0].instance)
                compare(client.detail.instance,hand[0].instance)
                details.clear()
                client.hoverCard(hand[0].instance)
                compare(details.count,0)
                client.hoverCard(hand[1].instance)
                compare(details.count,1,"同名不同实例仍要更新")
                compare(client.detail.instance,hand[1].instance)
                client.inspectCode(89631139)
                compare(details.count,2)
                client.inspectCode(89631139)
                compare(details.count,2)
            } finally { client.session.leave() }
        }

        function test_hiddenEditor() {
            const editor=findChild(ui,"deckEditorDialog")
            const text=findChild(editor,"editorEffectText")
            verify(!editor.visible)
            const before=text.documentLayout
            client.inspectCode(46986414)
            client.inspectCode(53129443)
            verify(before===text.documentLayout,"对局看卡时不排版隐藏的组卡卡文")
            editor.open()
            tryVerify(()=>editor.visible)
            client.inspectCode(46986414)
            verify(text.getText(0,text.length).length>0)
            editor.close()
        }

        function test_extraNotHiddenChoice() {
            const control=findChild(ui,"duelInteraction")
            let reads=0
            const options=client.scene.ownExtra.map(card=>({
                location:64,relativePlayer:0,get instance(){++reads;return card.instance}
            }))
            compare(options.length,15)
            verify(!options.some(control.hiddenChoice))
            compare(reads,0,"额外卡组有独立入口，判断隐藏候选不需要逐张查场面")
            verify(control.onBoard(options[0]))
            verify(!control.onBoard({instance:9999,location:64,relativePlayer:0}))
        }

        function test_sameSizeSearch() {
            const dialog=findChild(ui,"homeCardSearch")
            dialog.open()
            tryCompare(dialog,"opened",true)
            const query=findChild(dialog.contentItem,"homeSearchInput")
            const list=findChild(dialog.contentItem,"homeSearchResults")
            query.text="89631139"
            tryVerify(()=>!!list.itemAtIndex(0))
            const first=list.itemAtIndex(0)
            query.text="46986414"
            tryCompare(list,"count",1)
            verify(first===list.itemAtIndex(0),"结果数量相同应复用可见行")
            compare(first.modelData.code,46986414)
            compare(findChild(dialog.contentItem,"homeSearchPreview").card.code,46986414)
            const pair=[client.cardDetails(89631139),client.cardDetails(46986414)]
            dialog.matches=pair
            tryCompare(list,"count",2)
            verify(first===list.itemAtIndex(0),"增加结果时只补末尾行")
            compare(first.modelData.code,89631139)
            list.currentIndex=1
            dialog.matches=[pair[1]]
            tryCompare(list,"count",1)
            verify(first===list.itemAtIndex(0),"减少结果时保留首行")
            compare(first.modelData.code,46986414)
            query.clear()
            tryCompare(list,"count",0)
            dialog.close()
        }
    }
}
