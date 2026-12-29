import QtQuick
import QtTest
import "../../qml" as App

Item {
    App.Main { id: ui; width: 1100; height: 760; avatarLookupEnabled: false }
    ListModel { id: records; dynamicRoles: true }
    TestCase {
        name: "ReplayDeck"
        when: windowShown && ui.visible
        function test_freeScroll() {
            const library=findChild(ui,"replayLibrary")
            const list=findChild(library.contentItem,"localReplayList")
            library.open()
            tryCompare(library,"opened",true)
            tryCompare(library.catalog,"busy",false)
            const record=library.catalog.get(0)
            for(let i=0;i<24;++i)records.append({record:record})
            list.model=records
            try {
                list.forceLayout()
                list.positionViewAtIndex(8,ListView.Beginning)
                waitForRendering(ui.contentItem)
                const start=list.contentY
                const y=Math.round(list.height/2)
                // 短拖后停住再松手，排除快速甩动产生的惯性。
                mousePress(list,80,y)
                for(let step=1;step<=5;++step)mouseMove(list,80,y-8*step,25,Qt.LeftButton)
                waitForRendering(ui.contentItem)
                const held=list.contentY
                mouseRelease(list,80,y-40,Qt.LeftButton,Qt.NoModifier,250)
                tryCompare(list,"moving",false)
                verify(held>start && held<start+45)
                fuzzyCompare(list.contentY,held,1)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/replay-scroll.png")
                mouseWheel(list,80,y,0,-120)
                tryVerify(()=>list.contentY>held+1)
                tryCompare(list,"moving",false)
                const down=list.contentY
                mouseWheel(list,80,y,0,120)
                tryVerify(()=>list.contentY<down-1)
                tryCompare(list,"moving",false)
            } finally {
                list.model=Qt.binding(()=>library.catalog)
                records.clear()
                library.close()
                tryCompare(library,"visible",false)
            }
        }
        function test_legacyMatchTabs() {
            const library=findChild(ui,"replayLibrary")
            const list=findChild(library.contentItem,"localReplayList")
            testDriver.useMatchReplayLibrary(true,true)
            try {
                library.open()
                tryCompare(library,"opened",true)
                tryCompare(library.catalog,"busy",false)
                tryVerify(()=>!!list.itemAtIndex(0))
                if(captureDirectory) {
                    wait(250)
                    grabImage(ui.contentItem).save(captureDirectory+"/legacy-library.png")
                }
                compare(library.catalog.scanned,3)
                compare(list.count,1)
                const row=list.itemAtIndex(0)
                compare(row.record.game,1)
                const note=findChild(row,"replayRename")
                const label=findChild(row,"replayNote")
                mouseMove(row,40,20)
                tryCompare(row,"hovered",true)
                if(captureDirectory) {
                    wait(150)
                    grabImage(ui.contentItem).save(captureDirectory+"/replay-row-hover.png")
                }
                compare(label.text,"备注")
                mouseMove(note,27,note.height/2)
                tryCompare(label,"text","添加备注")
                if(captureDirectory) {
                    wait(150)
                    grabImage(ui.contentItem).save(captureDirectory+"/replay-note-hover.png")
                }
                mouseMove(row,40,20)
                tryCompare(label,"text","备注")
                verify(row.hovered)
                mouseClick(findChild(row,"replayGame-2"))
                tryCompare(row.record,"game",2)
                compare(row.record.first.name,"Vega")
                mouseClick(findChild(row,"replayGame-3"))
                compare(row.record.game,3)
                verify(library.opened && !library.loading)
            } finally {
                library.close()
                tryCompare(library,"visible",false)
                testDriver.useMatchReplayLibrary(false)
            }
        }
        function test_spectatorFilter() {
            const library=findChild(ui,"replayLibrary")
            const list=findChild(library.contentItem,"localReplayList")
            testDriver.useMatchReplayLibrary(true,false,true)
            try {
                library.open()
                tryCompare(library,"opened",true)
                tryCompare(library.catalog,"busy",false)
                tryCompare(list,"count",2)
                const tab=findChild(library.contentItem,"replayOrigin-5")
                verify(tab.visible && tab.text==="观战录像")
                mouseClick(tab)
                tryCompare(list,"count",1)
                tryVerify(()=>!!list.itemAtIndex(0))
                const row=list.itemAtIndex(0)
                compare(row.record.game,2)
                compare(row.record.games,[2,3])
                const badge=findChild(row,"replaySpectator")
                verify(badge.visible)
                verify(badge.x+badge.width < findChild(row,"replayStamp").x)
                compare(findChild(row,"replayType").text,"竞技")
                mouseClick(findChild(row,"replayGame-3"))
                tryCompare(row.record,"game",3)
                verify(badge.visible && library.opened)
                mouseClick(findChild(library.contentItem,"replayOrigin-3"))
                tryCompare(list,"count",2)
                tryVerify(()=>!!list.itemAtIndex(0) && !!list.itemAtIndex(1))
                for(let i=0;i<2;++i) {
                    const item=list.itemAtIndex(i)
                    compare(findChild(item,"replaySpectator").visible,item.record.game===3)
                    verify(item.record.game===1 || item.record.game===3)
                }
            } finally {
                library.sourceFilter=""
                library.close()
                tryCompare(library,"visible",false)
                testDriver.useMatchReplayLibrary(false)
            }
        }
        function test_matchTabs() {
            const library=findChild(ui,"replayLibrary")
            const list=findChild(library.contentItem,"localReplayList")
            testDriver.useMatchReplayLibrary(true)
            try {
                library.open()
                tryCompare(library,"opened",true)
                tryCompare(library.catalog,"busy",false)
                tryCompare(list,"count",1)
                tryVerify(()=>!!list.itemAtIndex(0))
                const row=list.itemAtIndex(0)
                compare(row.record.game,1)
                compare(row.record.first.name,"Sirius")
                const left=findChild(row,"replayCrown-0"), right=findChild(row,"replayCrown-1")
                verify(left.visible && !right.visible)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/replay-first.png")
                const second=findChild(row,"replayGame-2")
                verify(second && second.visible)
                mouseClick(second)
                tryCompare(row.record,"game",2)
                compare(row.record.first.name,"Vega")
                compare(row.record.first.opening[0],89631139)
                compare(row.record.name,"note-2")
                verify(!left.visible && right.visible)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/replay-second.png")
                const type=findChild(row,"replayType")
                const stamp=findChild(row,"replayStamp")
                const clock=findChild(row,"replayClock")
                compare(type.text,"其他")
                compare(findChild(row,"replayNote").text,"note-2")
                compare(clock.text,row.record.started.slice(11))
                verify(!clock.truncated)
                verify(type.mapToItem(row,type.width,0).x < stamp.x)
                verify(clock.mapToItem(row,clock.width,0).x < library.timeWidth)
                verify(stamp.y >= 0 && stamp.y + stamp.height <= row.height)
                verify(!library.loading)
                mouseClick(findChild(row,"replayGame-3"))
                compare(row.record.game,3)
                compare(row.record.name,"note-3")
                verify(!left.visible && !right.visible)
                verify(library.opened && !library.loading)
            } finally {
                library.close()
                tryCompare(library,"visible",false)
                testDriver.useMatchReplayLibrary(false)
            }
        }
        function test_tagReplay() {
            const library=findChild(ui,"replayLibrary")
            const list=findChild(library.contentItem,"localReplayList")
            const editor=findChild(ui,"deckEditorDialog")
            testDriver.useTagReplayLibrary(true)
            try {
                library.open()
                tryCompare(library,"opened",true)
                tryCompare(library.catalog,"busy",false)
                tryCompare(list,"count",1)
                tryVerify(()=>!!list.itemAtIndex(0))
                const row=list.itemAtIndex(0)
                compare(findChild(row,"replayType").text,"双打")
                const members=[row.record.first,row.record.second,row.record.firstPartner,row.record.secondPartner]
                const names=["Sirius","Luna","Vega","Atlas"]
                const codes=[53129443,23434538,89631139,10045474]
                for(let i=0;i<4;i++){
                    compare(members[i].name,names[i])
                    compare(members[i].opening,[codes[i],codes[i],14558127,codes[i],codes[i]])
                    compare(findChild(row,"replayCrown-"+i).visible,i%2===1)
                    const button=findChild(row,"replayDeck-"+i)
                    verify(button.visible && button.enabled)
                    verify(button.mapToItem(row,0,button.height).y<=row.height)
                }
                if(captureDirectory){
                    wait(200)
                    grabImage(ui.contentItem).save(captureDirectory+"/tag-library.png")
                }
                mouseClick(findChild(row,"replayDeck-3"))
                tryCompare(editor,"opened",true)
                verify(editor.title.includes("Atlas"))
                compare(editor.editor.data.main,[10045474,10045474,10045474,10045474,14558127])
                mouseClick(findChild(editor,"returnToReplayLibrary"))
                tryCompare(library,"opened",true)
            } finally {
                library.close()
                tryCompare(library,"visible",false)
                testDriver.useTagReplayLibrary(false)
            }
        }
        function test_openBothPlayersAndReturn() {
            const library=findChild(ui,"replayLibrary")
            const editor=findChild(ui,"deckEditorDialog")
            const draft=client.deckEditor
            const before=JSON.stringify(draft.data)
            const file=String(draft.file)
            const count=client.deckFiles().length
            verify(draft.add(89631139))
            const modified=JSON.stringify(draft.data)
            try {
                library.open()
                tryCompare(library,"opened",true)
                const search=findChild(library.contentItem,"replayFilter")
                const list=findChild(library.contentItem,"localReplayList")
                tryCompare(list.model,"busy",false)
                search.text="Sirius"
                tryCompare(list,"count",1)
                for(const seat of [0,1]) {
                    tryVerify(()=>!!list.itemAtIndex(0))
                    const button=findChild(list.itemAtIndex(0),"replayDeck-"+seat)
                    verify(button.visible && button.enabled)
                    mouseMove(button)
                    if(captureDirectory && !seat){
                        wait(200)
                        grabImage(ui.contentItem).save(captureDirectory+"/replay-deck-link.png")
                    }
                    mouseClick(button)
                    tryCompare(editor,"opened",true)
                    verify(!library.visible && !client.engine.busy && !library.loading)
                    const copy=editor.editor
                    verify(copy!==draft && !copy.dirty && !copy.canUndo)
                    compare(String(copy.file),"")
                    verify(editor.title.includes(seat ? "Sirius" : "辰星"))
                    compare(copy.data.main.slice().sort(),seat
                        ? [23434538,23434538,23434538,23434538,83764718]
                        : [14558127,53129443,53129443,53129443,53129443,89631139])
                    compare(copy.data.extra,seat ? [] : [46986414])
                    compare(copy.data.side,[])
                    const transfer=findChild(editor,"deckTransferButton")
                    compare(transfer.text,"导出")
                    mouseClick(transfer)
                    const menu=findChild(editor,"deckTransferMenu")
                    tryCompare(menu,"opened",true)
                    for(const name of ["importDeckFile","importDeckLink"])
                        verify(!findChild(menu.contentItem,name).visible)
                    for(const name of ["exportDeckFile","copyDeckLink"])
                        verify(findChild(menu.contentItem,name).visible)
                    mouseClick(findChild(menu.contentItem,"copyDeckLink"))
                    const links=findChild(menu.contentItem,"deckExportLinks")
                    tryCompare(links,"visible",true)
                    verify(menu.opened)
                    mouseClick(findChild(links,"copyYDKe"))
                    const query=findChild(editor,"deckSearchInput")
                    query.clear()
                    query.paste()
                    compare(query.text,copy.ydkeLink())
                    query.clear()
                    menu.close()
                    tryCompare(menu,"visible",false)
                    if(captureDirectory && !seat){
                        wait(200)
                        grabImage(ui.contentItem).save(captureDirectory+"/replay-deck-editor.png")
                    }
                    verify(copy.remove(0,0))
                    const back=findChild(editor,"returnToReplayLibrary")
                    mouseClick(back)
                    const confirm=findChild(editor,"discardDeckChanges")
                    tryCompare(confirm,"opened",true)
                    confirm.close()
                    tryCompare(confirm,"visible",false)
                    verify(copy.undo())
                    verify(!copy.dirty)
                    mouseClick(back)
                    tryCompare(library,"opened",true)
                    compare(editor.editor,draft)
                    compare(search.text,"Sirius")
                    compare(list.count,1)
                    compare(String(draft.file),file)
                    compare(JSON.stringify(draft.data),modified)
                    verify(draft.dirty && draft.canUndo)
                    compare(client.deckFiles().length,count)
                }
                library.close()
                tryCompare(library,"visible",false)
                compare(list.model.scanned,0)
            } finally {
                verify(draft.undo())
                compare(JSON.stringify(draft.data),before)
            }
        }
    }
}
