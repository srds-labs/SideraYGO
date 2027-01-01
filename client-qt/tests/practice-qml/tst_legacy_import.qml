import QtQuick
import QtTest
import "../../qml" as App

Item {
    App.Main { id: ui; width: 1440; height: 940; avatarLookupEnabled: false }
    TestCase {
        name: "LegacyImport"
        when: windowShown
        function test_multipleClients() {
            client.enableHome()
            const dialog=findChild(ui,"legacyImportDialog")
            testDriver.prepareMultiClientImport()
            try {
                tryCompare(dialog,"opened",true)
                compare(dialog.selectedCount,5)
                mouseClick(findChild(dialog.contentItem,"importGroup0"))
                const list=findChild(dialog.contentItem,"importList0")
                tryVerify(()=>!!list.itemAtIndex(2))
                verify(list.itemAtIndex(2).modelData.startsWith("MDPro3"))
                waitForRendering(ui.contentItem)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/multiple.png")
                mouseClick(list.itemAtIndex(2))
                compare(dialog.selectedCount,4)
                mouseClick(findChild(dialog.contentItem,"importGroup1"))
                const replays=findChild(dialog.contentItem,"importList1")
                tryVerify(()=>replays.visible && replays.height>0 && !!replays.itemAtIndex(1))
                waitForRendering(replays)
                verify(replays.itemAtIndex(1).modelData.startsWith("MDPro3"))
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/multiple-replays.png")
                mouseClick(findChild(dialog.contentItem,"skipLegacyImport"))
                tryCompare(dialog,"visible",false)
                compare(client.deckFiles().length,0)
            } finally {
                dialog.close()
                testDriver.useTemporaryReplayLibrary(false)
            }
        }
        function test_suggestAndImport() {
            client.enableHome()
            const dialog=findChild(ui,"legacyImportDialog")
            const settings=findChild(ui,"appearanceDialog")
            const transfer=client.legacyImport
            const original=String(client.deckEditor.file)
            const button=name=>findChild(dialog.contentItem,name)
            ui.resourcePhase="available"
            tryCompare(findChild(ui,"resourceNotice"),"opened",true)
            testDriver.prepareLegacyImport()
            try {
                tryCompare(transfer,"pending",true)
                verify(!dialog.visible)
                ui.resourcePhase=""
                tryCompare(dialog,"opened",true)
                compare(dialog.selectedCount,4)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/suggest.png")
                mouseClick(button("skipLegacyImport"))
                tryCompare(dialog,"visible",false)
                compare(client.deckFiles().length,0)
                compare(client.replayFiles().length,0)
                testDriver.prepareLegacyImport()
                tryCompare(dialog,"opened",true)
                compare(dialog.selectedCount,4)
                mouseClick(button("skipLegacyImport"))
                tryCompare(dialog,"visible",false)
                verify(!transfer.busy && !transfer.pending)
                mouseClick(findChild(ui,"homeSettings"))
                tryCompare(settings,"opened",true)
                mouseClick(findChild(settings.contentItem,"settingsTab-1"))
                waitForRendering(ui.contentItem)
                if(captureDirectory){wait(150);grabImage(ui.contentItem).save(captureDirectory+"/settings.png")}
                mouseClick(findChild(settings.contentItem,"importYgoPro"))
                tryCompare(dialog,"opened",true)
                tryCompare(dialog,"selectedCount",4)
                mouseClick(button("importAll1"))
                compare(dialog.selectedCount,2)
                mouseClick(button("importGroup0"))
                const list=button("importList0")
                tryVerify(()=>list.visible && list.height>0 && !!list.itemAtIndex(0))
                waitForRendering(list)
                mouseClick(list.itemAtIndex(0))
                compare(dialog.selectedCount,1)
                waitForRendering(ui.contentItem)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/choose.png")
                mouseClick(button("confirmLegacyImport"))
                tryCompare(dialog,"visible",false)
                compare(client.deckFiles().length,1)
                compare(client.replayFiles().length,0)
                if(original)compare(String(client.deckEditor.file),original)
                else verify(!!String(client.deckEditor.file))
                settings.close()
                tryCompare(settings,"visible",false)
                testDriver.prepareLegacyImport()
                tryCompare(dialog,"opened",true)
                compare(dialog.selectedCount,2)
                verify(!button("importGroup0").visible)
                verify(button("importGroup1").visible)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/replays-only.png")
            } finally {
                ui.resourcePhase=""
                dialog.close()
                settings.close()
                testDriver.useTemporaryReplayLibrary(false)
            }
        }
    }
}
