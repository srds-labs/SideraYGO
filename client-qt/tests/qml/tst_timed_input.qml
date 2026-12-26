import QtQuick
import QtTest
import "../../qml" as App

Item {
    App.Main { id: ui; width: 1440; height: 940; avatarLookupEnabled: false }
    TestCase {
        name: "TimedInput"
        when: windowShown
        function test_answerDuringPresentation() {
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
                // 刚抽到的手牌可直接响应。骰子仍显示，但询问和候选卡都不能被遮住。
                send("290400")
                send("5a0001a3a95705")
                send("830003010203")
                clock()
                send("10000101"+"00".repeat(10)+"a3a957050002000000000000")
                tryVerify(()=>decline.visible && decline.enabled,500)
                const candidate=session.request.options.find(o=>o.instance>0)
                verify(!!candidate && !animations.movingInstances.includes(candidate.instance))
                verify(!animations.phaseVisible)
                const dice=animations.flights.find(f=>f.motion==="dice")
                verify(!!dice && dice.visible && dice.raised)
                compare(session.info.ownTime,5)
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
