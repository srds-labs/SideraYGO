import QtQuick
import QtTest
import QtQuick.Dialogs
import "../../qml" as App

Item {
    App.Main { id: ui; width: 1440; height: 940; avatarLookupEnabled: false }
    TestCase {
        name: "LegacyImport"
        when: windowShown
        function test_emptyHomeImport() {
            client.enableHome()
            const editor=client.deckEditor, original=editor.file
            const menu=findChild(ui,"homeImportMenu"), projection=findChild(ui,"homeDeckProjection")
            const picker=findChild(ui,"deckImportFileDialog"), options=picker.options
            const entry=name=>findChild(menu.contentItem,name)
            testDriver.useTemporaryReplayLibrary(true)
            try {
                editor.clear()
                tryVerify(()=>!projection.loading && !projection.sectionCount && projection.enabled)
                const button=findChild(ui,"emptyDeckImport")
                waitForRendering(ui.contentItem)
                mouseClick(button)
                tryCompare(menu,"opened",true)
                verify(entry("importLegacyLibrary").visible && !entry("exportDeckFile").visible && !entry("copyDeckLink").visible)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/home-import-menu.png")
                const discard=findChild(ui,"discardDeckChanges")
                const answer=text=>mouseClick(findChild(discard.contentItem,"discardDeckActions").children.find(a=>a.text===text))
                picker.options=FileDialog.DontUseNativeDialog
                mouseClick(entry("importDeckFile"))
                tryCompare(discard,"opened",true)
                answer("放弃并继续")
                tryCompare(picker,"visible",true)
                picker.close()
                tryCompare(picker,"visible",false)
                tryCompare(discard,"visible",false)
                ui.requestActivate()
                tryCompare(ui,"active",true)
                mouseClick(button)
                tryCompare(menu,"opened",true)
                waitForRendering(menu.contentItem)
                mouseClick(entry("importDeckLink"))
                tryCompare(menu,"entering",true)
                const field=entry("deckLinkInput")
                tryCompare(field,"activeFocus",true)
                const link="ydke://rvTMAg==!!!"
                field.text=link
                mouseClick(entry("submitDeckLink"))
                tryCompare(discard,"opened",true)
                answer("返回编辑")
                tryCompare(discard,"visible",false)
                compare(field.text,link)
                verify(menu.opened && editor.dirty)
                mouseClick(entry("submitDeckLink"))
                tryCompare(discard,"opened",true)
                answer("放弃并继续")
                tryCompare(menu,"visible",false)
                tryCompare(projection,"mainCount",1)
                compare(editor.data.main,[46986414])
                verify(!editor.dirty && !findChild(ui,"deckEditorDialog").visible)
            } finally {
                picker.close()
                picker.options=options
                menu.close()
                testDriver.useTemporaryReplayLibrary(false)
                if(String(original))verify(editor.open(original))
            }
        }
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
