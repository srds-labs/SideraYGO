import QtQuick
import QtTest
import "../../qml" as App

Item {
    App.Main { id: ui; width: 1920; height: 1080; avatarLookupEnabled: false }

    TestCase {
        name: "XyzSummon"
        when: windowShown
        SignalSpy { id: animations; target: client.session; signalName: "animationRequested" }

        function test_materialsLand_data() {
            return [{tag:"normal"}, {tag:"refresh", refresh:true}, {tag:"restored", refresh:true, restored:true}]
        }
        function test_materialsLand(data) {
            if (captureDirectory && testDriver.practiceDataRoot())
                verify(client.loadData("file:///" + testDriver.practiceDataRoot().replace(/\\/g,"/")))
            client.enableHome()
            testDriver.enablePracticeAnimations()
            const session=client.session, motion=findChild(ui.contentItem,"duelAnimations")
            const send=hex=>testDriver.sendFixtureMessage(hex)
            const word=n=>[0,8,16,24].map(i=>((n>>>i)&255).toString(16).padStart(2,"0")).join("")
            const move=(code,spots,reason)=>send("32"+word(code)+spots+word(reason))
            const gazelle=26889158, spinny=52277807, stallio=87327776
            const materials="140000000000010002000000"+word(gazelle)+word(spinny)
            const host=()=>ui.scene.ownMonsters[2]
            const holds=()=>motion.flights.filter(f=>f.motion==="overlayHold")
            testDriver.startSideLobby()
            try {
                tryCompare(session,"joined",true)
                testDriver.showRoomSeats()
                testDriver.sideTransition(true)
                send("040005401f0000401f000028000f0028000f00")
                tryVerify(()=>session.inDuel && session.info.started && !findChild(ui.contentItem,"homeTransition").entering)
                send("2800")
                send("290400")
                move(gazelle,"0000000000040204",0)
                move(spinny,"0000000000040301",0)
                tryVerify(()=>ui.scene.ownMonsters[3].code===spinny)
                // 羚羊守备、犰狳蜥攻击。先挂在额外第 8 张，选好位置后才知道要叠到原羚羊的位置。
                move(gazelle,"0004020400c00700",0x200008)
                move(spinny,"0004030100c00701",0x200008)
                if (data.refresh) send("070040070c0000000000010000000000")
                send("120001e0ffffff")
                tryVerify(()=>session.request.message===18)
                compare(holds().length,2)
                verify(session.answer(session.request.serial,[2]))
                send("1300"+word(stallio)+"05")
                tryVerify(()=>session.request.message===19)
                compare(holds().length,2)
                verify(session.answer(session.request.serial,[0]))
                if (data.restored) send("07004007"+materials)
                animations.clear()
                move(stallio,"0040070800040201",0x800)
                // 场上刷新确认两张素材。额外区曾报零张时，这里会重新分配素材实例。
                send("07000402"+materials)
                send("3e"+word(stallio)+"00040201")
                send("3f")
                tryVerify(()=>host().overlayCount===2)
                tryCompare(motion,"transitionBusy",false)
                compare(holds().length,0)
                const moves=animations.signalArguments.map(args=>args[0]).filter(e=>e.kind==="move")
                compare(moves.length,3)
                compare(moves[0].card.code,stallio)
                for (const e of moves.slice(1)) {
                    compare(e.to.location,132)
                    compare(e.to.sequence,2)
                    compare(e.to.sub,e.card.code===gazelle ? 0 : 1)
                    if (!data.refresh || data.restored)
                        compare(e.card.instance,host().overlayCards[e.to.sub].instance,"飞行时隐藏对应的实体素材")
                    verify(e.duration<=moves[0].delay)
                }
                compare(host().overlayCards.map(c=>c.code),[gazelle,spinny])
                move(spinny,"0084020100100001",0x80)
                send("020300"+word(51339637))
                send("120001ffe0ffff")
                tryVerify(()=>session.request.message===18 && host().overlayCount===1)
                tryCompare(motion,"presentationBusy",false)
                compare(motion.movingInstances.length,0)
                compare(host().code,stallio)
                compare(host().overlayCards[0].code,gazelle)
                verify(ui.scene.ownMonsters[3].empty)
                compare(ui.scene.ownGrave[0].code,spinny)
                if (captureDirectory) {
                    waitForRendering(ui.contentItem)
                    grabImage(ui.contentItem).save(captureDirectory+"/xyz-"+data.tag+".png")
                }
                const serial=session.request.serial
                const badge=findChild(ui.contentItem,"viewMaterials-"+host().instance)
                verify(badge && badge.visible)
                waitForRendering(badge)
                mouseClick(badge)
                const tray=findChild(ui.contentItem,"pileTray")
                tryCompare(tray,"opened",true)
                compare(tray.entries.length,1)
                compare(tray.entries[0].card.code,gazelle)
                compare(session.request.serial,serial)
            } finally { session.leave() }
        }
    }
}
