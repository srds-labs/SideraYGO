import QtQuick
import QtTest
import "../../qml" as App

Item {
    App.Main { id: ui; width: 1280; height: 820; avatarLookupEnabled: false }
    TestCase {
        name: "MatchSession"
        when: windowShown
        readonly property var session: client.session
        readonly property var deck: ({main: Array(40).fill(89631139), extra: [], side: []})

        function init() {
            client.enableHome()
        }
        function cleanup() {
            session.leave()
            findChild(ui, "deckEditorDialog").close()
            tryCompare(findChild(ui, "homeTransition"), "moving", false)
        }
        function finishFirstGame(watch) {
            testDriver.startSideLobby(true)
            tryCompare(session, "inLobby", true)
            verify(session.info.match)
            if (watch) {
                testDriver.roomPacket(0x13, "07")
                tryCompare(session, "observer", true)
            } else {
                verify(session.submitDeckData(deck))
            }
            testDriver.sideTransition(true)
            testDriver.roomPacket(1, watch ? "041005401f0000401f00002800000028000000"
                                           : "040005401f0000401f00002800000028000000")
            tryVerify(() => session.info.gameNumber === 1 && !findChild(ui, "homeTransition").moving)
            const hud = findChild(ui, "fieldStatusPanel")
            const flag = findChild(hud, "surrenderButton")
            tryCompare(flag, "visible", !watch)
            compare(hud.surrenderHeight, watch ? 0 : 34)
            if (!watch) verify(flag.enabled && findChild(flag, "surrenderCaption").visible)
            testDriver.roomPacket(1, "050001")
            tryCompare(session, "resultPending", true)
            testDriver.roomPacket(watch ? 8 : 7, "")
            tryCompare(session, "inDuel", false)
            const result = findChild(ui, "duelResultDialog")
            tryCompare(result, "opened", true)
            mouseClick(findChild(result.footer, "confirmDuelResult"))
            tryCompare(result, "visible", false)
            verify(session.joined)
        }
        function test_attackRollbackWhileWaiting() {
            testDriver.startSideLobby()
            tryCompare(session, "inLobby", true)
            verify(session.submitDeckData(deck))
            testDriver.sideTransition(true)
            const send = hex => testDriver.sendFixtureMessage(hex)
            send("040005401f0000401f00002800000028000000")
            send("2801")
            send("290800")
            send("32a3a95705000000000004010100000000")
            send("32aef4cc02010000000104020100000000")
            tryVerify(() => ui.scene.opponentMonsters[2]?.code === 46986414 && !findChild(ui, "homeTransition").moving)
            const arrow = findChild(ui, "attackDirection")
            const animations = findChild(ui, "duelAnimations")
            send("6e0104020100040101")
            send("03")
            tryVerify(() => session.info.waiting && arrow.visible && !animations.attackMotion)
            compare(arrow.route.to.sequence, 1)
            // 防守方只收到新怪兽入场和等待消息，看不到攻击方的回卷询问。
            send("32af23de00000000000004030100000000")
            send("03")
            tryVerify(() => ui.scene.ownMonsters[3]?.code === 14558127 && !animations.presentationBusy)
            if (captureDirectory) {
                waitForRendering(ui.contentItem)
                grabImage(ui.contentItem).save(captureDirectory + "/attack-rollback.png")
            }
            verify(session.info.waiting && !arrow.visible)
            send("6e0104020100040301")
            tryVerify(() => arrow.visible && arrow.route.to.sequence === 3 && !animations.attackMotion)
        }
        function test_closeAfterSideAccepted() {
            finishFirstGame(false)
            const editor = findChild(ui, "deckEditorDialog")
            tryCompare(editor, "opened", true)
            mouseClick(findChild(editor.contentItem, "submitSideButton"))
            tryCompare(session, "sideSubmitted", true)
            testDriver.sideTransition(true)
            tryCompare(session, "siding", false)
            tryCompare(findChild(ui, "sideWaiting"), "visible", true)
            // 不允许草稿或未保存录像替代比赛本身的退出保护。
            verify(!ui.exitDeck.hasUnsavedDraft && !session.unsavedReplayCount)
            ui.close()
            const dialog = findChild(ui, "exitDialog")
            tryCompare(dialog, "opened", true)
            mouseClick(findChild(dialog.contentItem, "exitCancelButton"))
            tryCompare(dialog, "visible", false)
            verify(ui.visible && session.joined)
            testDriver.roomPacket(4, "")
            tryVerify(() => session.request.mode === "turnOrder")
            verify(ui.unfinishedDuel)
            testDriver.roomPacket(0x16, "")
            tryCompare(ui, "unfinishedDuel", false)
        }
        function test_arenaJoinDuringSiding() {
            testDriver.startSideLobby(true,true)
            tryCompare(session,"joined",true)
            testDriver.roomPacket(0x20,"41"+"00".repeat(39)+"00")
            testDriver.roomPacket(0x20,"42"+"00".repeat(39)+"01")
            testDriver.sideTransition(true)
            testDriver.roomPacket(8,"")
            tryCompare(session,"status","等待双方换备")
            const exit=findChild(ui,"exitSpectator")
            tryVerify(()=>exit.visible && !findChild(ui,"homeTransition").moving)
            verify(!session.inLobby && !ui.preparingPractice && ui.spectating)
            compare(findChild(ui,"gameIndex").text,"VS")
            compare(findChild(ui,"playerLife-0").text,"—")
            testDriver.roomPacket(1,"041105401f0000401f00002800000028000000")
            testDriver.roomPacket(1,"2800")
            testDriver.roomPacket(0x30,"")
            tryVerify(()=>session.watchAvailable && session.watchLive)
            const rig=findChild(ui,"tabletopCameraRig")
            const upper=findChild(rig,"spectatorName-1")
            const lower=findChild(rig,"spectatorName-0")
            verify(upper && lower && upper.visible && lower.visible && upper.x>lower.x && upper.y<lower.y)
            const bar=findChild(ui,"spectatorBar")
            verify(lower.mapToItem(bar,0,lower.height).y<=0)
            compare(findChild(lower,"spectatorNickname-0").text,"A")
            compare(findChild(upper,"spectatorNickname-1").text,"B")
            compare(findChild(upper,"spectatorOrder-1").text,"先攻")
            compare(findChild(lower,"spectatorOrder-0").text,"后攻")
            testDriver.roomPacket(1,"050001")
            testDriver.roomPacket(8,"")
            tryVerify(()=>!session.inDuel && session.joined)
            verify(!findChild(ui,"duelResultDialog").visible && exit.visible)
            testDriver.roomPacket(1,"041005401f0000401f00002800000028000000")
            testDriver.roomPacket(1,"2800")
            testDriver.roomPacket(0x30,"")
            tryVerify(()=>session.info.gameNumber===2 && session.watchLive)
            compare(findChild(rig,"spectatorNickname-0").text,"A")
            compare(findChild(rig,"spectatorNickname-1").text,"B")
            compare(findChild(rig,"spectatorOrder-1").text,"后攻")
            compare(findChild(rig,"spectatorOrder-0").text,"先攻")
            verify(!findChild(ui,"duelResultDialog").visible && exit.visible)
            testDriver.roomPacket(1,"050101")
            testDriver.roomPacket(0x16,"")
            tryVerify(()=>session.finalResultPending && findChild(ui,"duelResultDialog").opened)
        }
        function test_observerCanLeave_data() {
            return [{tag: "换备中", next: false}, {tag: "第二局", next: true}]
        }
        function test_observerCanLeave(data) {
            finishFirstGame(true)
            const exit = findChild(ui, "exitSpectator")
            tryCompare(exit, "visible", true)
            // 观战席不收到换备通过包，直接收到下一局的场面。
            if (data.next) {
                testDriver.roomPacket(1, "041105401f0000401f00002800000028000000")
                tryVerify(() => session.info.gameNumber === 2)
                verify(session.inDuel && exit.visible)
            }
            mouseClick(exit)
            tryCompare(session, "active", false)
        }
        function test_practiceFailureThenEditInRoom() {
            verify(client.engine.startPractice({main: [99999999, ...deck.main.slice(1)], extra: [], side: []}))
            tryCompare(client.engine, "busy", false, 18000)
            compare(client.engine.error, "练习未能开始，请检查卡组和游戏资源。")
            verify(!session.active)
            testDriver.startSideLobby()
            tryCompare(session, "inLobby", true)
            mouseClick(findChild(ui, "homeEdit"))
            tryCompare(findChild(ui, "deckEditorDialog"), "opened", true)
            verify(session.inLobby && session.joined)
            compare(client.engine.error, "")
        }
    }
}
