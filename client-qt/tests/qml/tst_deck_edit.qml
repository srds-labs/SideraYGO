import QtQuick
import QtTest
import QtQuick.Dialogs
import "../../qml" as App

Item {
    App.Main { id: ui; width: 1440; height: 940; avatarLookupEnabled: false; visible: false }
    SignalSpy { id: sounds; target: client; signalName: "uiSoundRequested" }
    TestCase {
        name: "DeckEditing"
        when: windowShown
        function initTestCase() {
            // 测试宿主初始化后再显示独立的离屏窗口，让弹层能收到键盘焦点。
            ui.visible = true
            waitForRendering(ui.contentItem)
        }
        function item(name) {
            const obj = findChild(ui.contentItem, name) || findChild(ui, name)
            verify(!!obj, name)
            return obj
        }
        function init() {
            client.deckEditor.clear()
            verify(client.deckEditor.add(46986414))
            item("deckEditorDialog").open()
            waitForRendering(ui.contentItem)
            sounds.clear()
        }
        function cleanup() {
            item("deckEditorDialog").close()
            client.deckEditor.clear()
        }
        function test_banlistPopup_data() {
            return [{tag:"wide", width:1600, height:840}, {tag:"large", width:2400, height:1280}]
        }
        function test_banlistPopup(data) {
            const list = item("editorBanlist"), dialog = item("deckEditorDialog")
            const previousWidth = ui.width, previousHeight = ui.height
            try {
                ui.width = data.width
                ui.height = data.height
                list.model = Array.from({length:40}, (_, i) => ({
                    name: (2026 - Math.floor(i / 4)) + "." + (10 - i % 4 * 3), value:i
                }))
                waitForRendering(ui.contentItem)
                mouseClick(list)
                tryCompare(list.popup, "opened", true)
                const view = list.popup.contentItem
                tryVerify(() => !!view.itemAtIndex(0))
                waitForRendering(ui.contentItem)
                if (captureDirectory) grabImage(ui.contentItem).save(captureDirectory+"/banlist-"+data.tag+".png")
                const top = view.mapToItem(list, 0, 0).y
                verify(top >= list.height - 1)
                compare(view.height, view.itemAtIndex(0).height * 9)
                const last = list.count - 1
                view.positionViewAtEnd()
                tryVerify(() => !!view.itemAtIndex(last))
                mouseClick(view.itemAtIndex(last))
                tryCompare(list.popup, "visible", false)
                compare(list.currentIndex, last)
                mouseClick(list)
                tryCompare(list.popup, "opened", true)
                view.positionViewAtBeginning()
                tryVerify(() => !!view.itemAtIndex(0))
                mouseClick(view.itemAtIndex(0))
                tryCompare(list.popup, "visible", false)
                compare(list.currentIndex, 0)
                list.model = list.model.slice(0, 2)
                mouseClick(list)
                tryCompare(list.popup, "opened", true)
                tryVerify(() => !!view.itemAtIndex(0))
                compare(view.height, view.itemAtIndex(0).height * 2)
            } finally {
                list.popup.close()
                list.model = Qt.binding(() => dialog.editor.banlists)
                ui.width = previousWidth
                ui.height = previousHeight
            }
        }
        function test_renameCurrentDeck() {
            const editor=client.deckEditor, list=item("editorDeckList")
            const popup=item("deckLibraryDialog"), rename=item("renameDeckButton")
            verify(!rename.enabled)
            compare(editor.saveAs("白龙 测试"),"")
            const original=editor.file, count=list.count
            verify(editor.add(89631139,2))
            mouseClick(rename);tryCompare(popup,"opened",true)
            const input=findChild(popup.contentItem,"newDeckName")
            const confirm=findChild(popup.contentItem,"confirmDeckAction")
            compare(input.selectedText,"白龙 测试");compare(confirm.text,"重命名")
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/deck-rename.png")
            input.text="不改名";mouseClick(findChild(popup.contentItem,"cancelDeckAction"))
            tryCompare(popup,"visible",false);compare(editor.file,original)
            mouseClick(rename);tryCompare(popup,"opened",true)
            input.text="test-0";mouseClick(confirm)
            verify(!!popup.problem);compare(editor.file,original)
            input.text="白龙 先攻 #2";keyClick(Qt.Key_Return)
            tryCompare(popup,"visible",false)
            compare(editor.title,"白龙 先攻 #2");compare(list.count,count)
            compare(list.currentValue,editor.file);verify(rename.enabled)
            compare(editor.data.side.length,1);verify(editor.dirty && editor.canUndo)
            mouseClick(item("undoDeckEdit"))
            compare(editor.data.side.length,0);verify(!editor.dirty)
            compare(editor.title,"白龙 先攻 #2")
            compare(editor.recycleDeck(editor.file),"")
        }
        function test_saveTracksChanges() {
            const editor=client.deckEditor, save=item("saveDeckButton"), notice=item("deckSavedNotice")
            verify(save.enabled && !notice.visible)
            compare(editor.saveAs("保存状态测试"),"")
            verify(!save.enabled && !notice.visible && item("saveDeckAsButton").enabled)
            verify(editor.add(89631139,2))
            verify(save.enabled)
            mouseClick(item("undoDeckEdit"))
            verify(!save.enabled && !notice.visible)
            verify(editor.add(89631139,2))
            mouseClick(save)
            verify(!save.enabled && !editor.dirty && notice.visible)
            const label=item("deckSavedText")
            compare(label.text,"保存成功")
            verify(label.font.pixelSize>=32 && !notice.enabled)
            fuzzyCompare(notice.x+notice.width/2,notice.parent.width/2,1)
            fuzzyCompare(notice.y+notice.height/2,notice.parent.height/2,1)
            if(captureDirectory) {
                wait(150)
                grabImage(ui.contentItem).save(captureDirectory+"/deck-saved.png")
            }
            tryCompare(notice,"visible",false,2500)
            verify(editor.undo())
            verify(save.enabled)
            mouseClick(save)
            verify(notice.visible && !save.enabled)
            verify(editor.add(89631139,2))
            verify(!notice.visible && save.enabled)
            verify(editor.open(editor.file))
            compare(editor.data.side.length,0)
            verify(editor.add(89631139,2))
            mouseClick(save)
            verify(notice.visible)
            mouseClick(item("editorToolbar").children.find(c=>c.text==="关闭"))
            verify(!item("deckEditorDialog").visible)
            item("deckEditorDialog").open()
            verify(!notice.visible && !save.enabled)
            compare(editor.recycleDeck(editor.file),"")
            editor.clear()
            verify(!save.enabled)
        }
        function test_saveAsAndDeleteDeck() {
            const editor=client.deckEditor, list=item("editorDeckList")
            const popup=item("deckLibraryDialog"), remove=item("deleteDeckButton")
            const initial=list.count
            verify(!remove.enabled)
            mouseClick(item("saveDeckButton"))
            tryCompare(popup,"opened",true)
            const input=findChild(popup.contentItem,"newDeckName")
            const confirm=findChild(popup.contentItem,"confirmDeckAction")
            verify(!confirm.enabled)
            input.text="test-0";mouseClick(confirm)
            verify(!!popup.problem && !item("deckSavedNotice").visible && editor.dirty)
            input.text="青眼"
            mouseClick(confirm);tryCompare(popup,"visible",false)
            verify(item("deckSavedNotice").visible && !item("saveDeckButton").enabled)
            compare(list.count,initial+1);compare(editor.title,"青眼")
            verify(remove.enabled);compare(list.currentValue,editor.file)
            const source=editor.file
            verify(editor.add(89631139,2))
            mouseClick(item("saveDeckAsButton"));tryCompare(popup,"opened",true)
            compare(input.selectedText,"青眼 - 副本")
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/deck-save-as.png")
            input.text="青眼";mouseClick(confirm)
            verify(!!popup.problem);verify(editor.dirty);compare(editor.file,source)
            input.text="青眼 先攻";keyClick(Qt.Key_Return)
            tryCompare(popup,"visible",false)
            compare(editor.title,"青眼 先攻");compare(editor.data.side.length,1)
            compare(list.count,initial+2);compare(list.currentValue,editor.file)
            verify(editor.remove(0,0))
            mouseClick(remove);tryCompare(popup,"opened",true)
            compare(popup.sourceName,"青眼 先攻")
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/deck-delete.png")
            mouseClick(findChild(popup.contentItem,"cancelDeckAction"));tryCompare(popup,"visible",false)
            verify(editor.dirty);compare(list.count,initial+2)
            mouseClick(remove);tryCompare(popup,"opened",true)
            mouseClick(confirm);tryCompare(popup,"visible",false)
            compare(list.count,initial+1);compare(list.currentValue,editor.file)
            verify(editor.open(source));compare(editor.data.side.length,0);compare(editor.data.main.length,1)
            mouseClick(remove);tryCompare(popup,"opened",true)
            mouseClick(confirm);tryCompare(popup,"visible",false)
            compare(list.count,initial)
        }
        function test_deleteLastDeck() {
            const dialog=item("deckEditorDialog"), editor=client.deckEditor
            dialog.close()
            testDriver.useTemporaryReplayLibrary(true)
            try {
                dialog.open()
                const list=item("editorDeckList")
                compare(list.count,0)
                compare(editor.saveAs("最后一组 #1"),"")
                compare(list.count,1);compare(list.currentValue,editor.file)
                const popup=item("deckLibraryDialog")
                mouseClick(item("deleteDeckButton"));tryCompare(popup,"opened",true)
                mouseClick(findChild(popup.contentItem,"confirmDeckAction"));tryCompare(popup,"visible",false)
                compare(list.count,0);compare(list.currentIndex,-1)
                verify(!item("deleteDeckButton").enabled)
                compare(editor.data,{main:[],extra:[],side:[]})
                verify(!editor.hasUnsavedDraft && !editor.canUndo)
            } finally {
                dialog.close()
                testDriver.useTemporaryReplayLibrary(false)
            }
        }
        function openTransfers() {
            mouseClick(item("deckTransferButton"))
            const menu=item("deckTransferMenu")
            tryCompare(menu,"opened",true)
            return menu
        }
        function test_copyDeckLink_data() {
            return [{width:1440,height:940,tag:"normal"},{width:960,height:540,tag:"small"}]
        }
        function test_copyDeckLink(data) {
            const oldWidth=ui.width, oldHeight=ui.height
            try {
                ui.width=data.width
                ui.height=data.height
                // 小窗用长链接，同时覆盖同名卡超过三张时的 OURYGO v0。
                if(data.tag==="small")
                    for(let i=0;i<39;++i)verify(client.deckEditor.add(89631139))
                verify(client.deckEditor.add(23995346,1))
                checkLinkExport(data.tag)
            } finally {
                ui.width=oldWidth
                ui.height=oldHeight
            }
        }
        function checkLinkExport(tag) {
            // 离屏平台的剪贴板仅在测试进程内存在。
            const query=item("deckSearchInput")
            query.text="keep"
            query.selectAll()
            query.copy()
            query.clear()
            const menu=openTransfers()
            const button=findChild(menu.contentItem,"copyDeckLink")
            verify(button.enabled)
            const expected=client.deckEditor.deckLink()
            const prefix=tag==="small" ? "v=0&main=" : "v=1&d="
            verify(expected.startsWith("http://deck.ourygo.top/?ygotype=deck&"+prefix))
            // 小窗下 Popup 要完成首帧布局，才能比较缩放后的实际位置。
            waitForRendering(menu.contentItem)
            const top=menu.contentItem.mapToItem(ui.contentItem,0,0).y
            mouseClick(button)
            const links=findChild(menu.contentItem,"deckExportLinks")
            tryCompare(links,"visible",true)
            waitForRendering(menu.contentItem)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/deck-export-"+tag+".png")
            verify(menu.opened && !button.visible && !menu.dim)
            compare(menu.contentItem.mapToItem(ui.contentItem,0,0).y,top)
            verify(menu.contentItem.mapToItem(ui.contentItem,0,0).x>=0)
            verify(menu.contentItem.mapToItem(ui.contentItem,menu.width,0).x<=ui.width)
            query.paste()
            compare(query.text,"keep")
            query.clear()
            const web=findChild(links,"copyOURYGO")
            const ydke=findChild(links,"copyYDKe")
            verify(web.visible && ydke.visible)
            verify(web.mapToItem(ui.contentItem,0,0).y < ydke.mapToItem(ui.contentItem,0,0).y)
            const second=client.deckEditor.ydkeLink()
            verify(second.startsWith("ydke://"))
            if(tag==="small")verify(second.length>200)
            for(const [action,other,link] of [[web,ydke,expected],[ydke,web,second]]) {
                mouseClick(action)
                compare(action.symbol,"confirm")
                compare(other.text,"复制")
                verify(menu.opened && links.visible)
                query.paste()
                compare(query.text,link)
                query.clear()
            }
            testDriver.pressEscape(menu.contentItem)
            tryCompare(button,"visible",true)
            verify(menu.opened && !links.visible)
            mouseClick(button)
            tryCompare(links,"visible",true)
            mouseClick(findChild(menu.contentItem,"deckTransferBack"))
            tryCompare(button,"visible",true)
            verify(menu.opened && !links.visible)
            testDriver.pressEscape(menu.contentItem)
            tryCompare(menu,"visible",false)
            verify(item("deckEditorDialog").visible)
            verify(client.deckEditor.remove(1,0))
            openTransfers()
            mouseClick(button)
            tryCompare(links,"visible",true)
            compare(ydke.text,"复制")
            mouseClick(ydke)
            query.paste()
            compare(query.text,client.deckEditor.ydkeLink())
            verify(query.text!==second)
            query.clear()
            const before=client.deckEditor.data
            mouseClick(item("editorCardMouse-0-0"),10,10)
            tryCompare(menu,"visible",false)
            compare(client.deckEditor.data,before)
            client.deckEditor.clear()
            verify(!button.enabled)
        }
        function test_transferFileDialogs() {
            const editor=client.deckEditor
            compare(editor.saveAs("File-Menu"),"")
            const source=editor.file
            for(const importing of [true,false]) {
                const picker=item(importing ? "deckImportFileDialog" : "deckExportFileDialog")
                const options=picker.options
                picker.options=FileDialog.DontUseNativeDialog
                picker.currentFolder=client.deckDirectory
                try {
                    const menu=openTransfers()
                    mouseClick(findChild(menu.contentItem,importing ? "importDeckFile" : "exportDeckFile"))
                    tryCompare(menu,"visible",false)
                    tryCompare(picker,"visible",true)
                    compare(picker.fileMode,importing ? FileDialog.OpenFile : FileDialog.SaveFile)
                    verify(picker.nameFilters[0].includes("*.ydk"))
                } finally {
                    picker.close()
                    picker.options=options
                }
                compare(editor.file,source)
                verify(!editor.dirty)
            }
            compare(editor.recycleDeck(source),"")
        }
        function test_importLink_data() {
            return [{tag:"OURYGO",title:"Link-Test"},{tag:"YDKe",title:"导入的卡组"}]
        }
        function test_importLink(data) {
            const editor=client.deckEditor, list=item("editorDeckList")
            const link=data.tag==="YDKe" ? "ydke://rvTMAg==!!!" : editor.deckLink()+"&name=Link-Test"
            verify(editor.add(89631139,2))
            const count=list.count
            const menu=openTransfers()
            const control=name=>findChild(menu.contentItem,name)
            verify(control("importDeckFile").visible && control("exportDeckFile").visible)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/deck-menu.png")
            mouseClick(control("importDeckLink"))
            const input=control("deckLinkInput"), submit=control("submitDeckLink")
            tryCompare(input,"activeFocus",true)
            verify(!submit.enabled)
            const invalid=data.tag==="YDKe" ? "ydke://rvTMAg==!invalid!!" : "invalid"
            input.text=invalid
            mouseClick(submit)
            verify(!!menu.problem)
            compare(input.text,invalid)
            compare(editor.data.side.length,1)
            const discard=item("discardDeckChanges")
            verify(!discard.visible)
            input.text=link
            compare(menu.problem,"")
            keyClick(Qt.Key_Return)
            tryCompare(discard,"opened",true)
            const actions=findChild(discard.contentItem,"discardDeckActions")
            verify(!!actions)
            mouseClick(actions.children.find(child=>child.text==="返回编辑"))
            tryCompare(discard,"visible",false)
            verify(menu.visible && editor.dirty && editor.canUndo)
            compare(input.text,link)
            compare(list.count,count)
            mouseClick(submit)
            tryCompare(discard,"opened",true)
            mouseClick(actions.children.find(child=>child.text==="放弃并继续"))
            tryCompare(discard,"visible",false)
            tryCompare(menu,"visible",false)
            compare(list.count,count+1)
            compare(list.currentValue,editor.file)
            compare(editor.title,data.title)
            compare(editor.data.main,[46986414])
            compare(editor.data.side,[])
            verify(!editor.dirty && !editor.canUndo)
            compare(editor.recycleDeck(editor.file),"")
        }
        function test_transferDismissal() {
            const menu=openTransfers()
            const control=name=>findChild(menu.contentItem,name)
            mouseClick(control("importDeckLink"))
            const field=control("deckLinkInput")
            field.text="draft"
            mouseClick(field,10,10,Qt.RightButton)
            verify(menu.entering && menu.visible)
            testDriver.pressEscape(field)
            tryCompare(menu,"entering",false)
            verify(menu.visible)
            mouseClick(control("importDeckLink"))
            compare(field.text,"draft")
            mouseClick(item("editorCardMouse-0-0"),10,10,Qt.RightButton)
            verify(menu.opened)
            mouseClick(item("editorCardMouse-0-0"),10,10)
            tryCompare(menu,"visible",false)
            compare(client.deckEditor.data.main.length,1)
            openTransfers()
            verify(!menu.entering && !field.text)
            testDriver.pressEscape(menu.contentItem)
            tryCompare(menu,"visible",false)
        }
        function test_hintLayout_data() {
            return [
                {tag:"small", width:960, height:540, columns:4},
                {tag:"compact", width:1024, height:768, columns:4},
                {tag:"portrait", width:1080, height:1920, columns:4},
                {tag:"full", width:1920, height:1080, columns:4},
                {tag:"oneMore", width:1921, height:1080, columns:4},
                {tag:"maximized", width:2560, height:1370, columns:4},
                {tag:"wide", width:2250, height:1080, columns:5},
                {tag:"ultrawide", width:3440, height:1440, columns:6}
            ]
        }
        function test_hintLayout(data) {
            const w=ui.width, h=ui.height
            try {
                ui.width=data.width; ui.height=data.height
                waitForRendering(ui.contentItem)
                const grid=item("deckCardGrid"), pane=item("deckSearchPane"), results=item("deckSearchResults")
                const guide=item("deckCardHints"), search=item("deckSearchHints")
                const hints=item("deckHintItems"), buttons=item("searchHintItems")
                const copy=item("deckCopyHint"), help=item("deckShortcutButton")
                verify(guide.visible && search.visible && copy.visible && help.visible)
                compare(copy.keyName,"中键")
                compare(copy.label,"复制一张")
                compare(copy.x,0)
                verify(!hints.children.some(c=>c.keyName==="拖动"))
                const move=hints.children.find(c=>c.keyName==="Shift + 左键")
                const undo=hints.children.find(c=>c.keyName==="Ctrl + Z")
                verify(!!move && move.visible && !!undo)
                compare(undo.label,"撤销")
                const undoX=move.x+move.width+hints.spacing
                compare(undo.visible,hints.x+undoX+undo.textWidth+12<=help.x)
                if (undo.visible) compare(undo.x,undoX)
                compare(guide.x,grid.x)
                compare(guide.width,grid.width)
                compare(search.x,pane.x)
                compare(search.width,pane.width)
                compare(results.columns,data.columns)
                verify(hints.x+hints.width<=help.x && help.x+help.width<=guide.width)
                verify(buttons.x>=0 && buttons.x+buttons.width<=search.width)
                compare(guide.mapToItem(grid,0,0).y,grid.height)
                verify(results.mapToItem(search,0,results.height).y<=0)
                verify(guide.mapToItem(ui.contentItem,0,guide.height).y<=ui.height)
                if (captureDirectory) grabImage(ui.contentItem).save(captureDirectory+"/deck-hints-"+data.tag+".png")
            } finally {
                ui.width=w; ui.height=h
                waitForRendering(ui.contentItem)
            }
        }
        function test_shortcutHelp() {
            const button = item("deckShortcutButton"), popup = item("deckShortcutPopup")
            mouseClick(button)
            tryCompare(popup, "opened", true)
            waitForRendering(ui.contentItem)
            verify(popup.contentItem.children.some(c=>c.keyText==="拖动" && c.action==="调整顺序或移动到目标区域"))
            verify(popup.contentItem.mapToItem(button,0,popup.contentItem.height).y<=0)
            verify(popup.contentItem.mapToItem(ui.contentItem,0,0).y>=0)
            if (captureDirectory) grabImage(ui.contentItem).save(captureDirectory+"/deck-shortcuts.png")
            mouseClick(findChild(popup.contentItem, "closeDeckShortcuts"))
            tryCompare(popup, "opened", false)
            mouseClick(button)
            tryCompare(popup, "opened", true)
            waitForRendering(ui.contentItem)
            tryCompare(popup, "activeFocus", true)
            testDriver.pressEscape(popup.contentItem)
            tryCompare(popup, "opened", false)
            mouseClick(button)
            tryCompare(popup, "opened", true)
            mouseClick(item("editorCardMouse-0-0"), 10, 10, Qt.RightButton)
            verify(popup.opened)
            mouseClick(item("editorCardMouse-0-0"),10,10)
            tryCompare(popup, "opened", false)
            compare(client.deckEditor.data.main.length, 1)
        }
        function soundNames() { return sounds.signalArguments.map(args => args[0]) }
        function test_practiceExchangeSounds() {
            item("deckEditorDialog").close()
            const dialog = item("practiceOpeningDialog")
            const control = name => findChild(dialog.contentItem, "practiceOpening" + name)
            try {
                dialog.open()
                tryCompare(dialog, "opened", true)
                sounds.clear()
                testDriver.dragCard(control("Card-0"), control("ExtraGrid"))
                tryCompare(dialog, "actionError", "这张卡属于主卡组")
                compare(soundNames(), ["cardpick"])
                mouseClick(control("Card-0"), 5, 5, Qt.RightButton)
                tryCompare(dialog, "movingId", "")
                compare(dialog.sideCards.length, 1)
                mouseClick(control("SideCard-0"))
                tryCompare(dialog, "movingId", "")
                compare(dialog.selected.length, 1)
                compare(soundNames(), ["cardpick", "carddrop", "carddrop"])
            } finally {
                dialog.close()
                tryCompare(dialog, "visible", false)
            }
        }
        function test_searchCardSounds() {
            const first = item("deckSearchResults").itemAtIndex(0)
            verify(!!first)
            mouseClick(first)
            compare(client.deckEditor.data.main.length, 2)
            mouseClick(first, 10, 10, Qt.RightButton)
            compare(client.deckEditor.data.side.length, 1)
            compare(soundNames(), ["carddrop", "carddrop"])
        }
        function test_shortcutsAndUndo() {
            const editor = client.deckEditor
            mouseClick(item("editorCardMouse-0-0"), 10, 10, Qt.LeftButton, Qt.ControlModifier)
            compare(editor.data.main.length, 1)
            compare(sounds.count, 0)
            mouseClick(item("editorCardMouse-0-0"), 10, 10, Qt.MiddleButton)
            compare(editor.data.main.length, 2)
            waitForRendering(ui.contentItem)
            mouseClick(item("editorCardMouse-0-0"), 10, 10, Qt.MiddleButton)
            compare(editor.data.main.length, 3)
            waitForRendering(ui.contentItem)
            mouseClick(item("editorCardMouse-0-0"), 10, 10, Qt.MiddleButton)
            compare(editor.data.main.length, 3)
            compare(soundNames(), ["cardpick", "cardpick"])
            keyClick(Qt.Key_Z, Qt.ControlModifier)
            tryVerify(() => editor.data.main.length === 2)
            mouseClick(item("undoDeckEdit"))
            compare(editor.data.main.length, 1)
            sounds.clear()
            waitForRendering(ui.contentItem)
            mouseClick(item("editorCardMouse-0-0"), 10, 10, Qt.LeftButton, Qt.ShiftModifier)
            compare(editor.data.side.length, 1)
            waitForRendering(ui.contentItem)
            mouseClick(item("editorCardMouse-2-0"), 10, 10, Qt.LeftButton, Qt.ShiftModifier)
            compare(editor.data.main.length, 1)
            waitForRendering(ui.contentItem)
            mouseClick(item("editorCardMouse-0-0"), 10, 10, Qt.RightButton)
            compare(editor.data.main.length, 0)
            compare(soundNames(), ["carddrop", "carddrop", "carddrop"])
            keyClick(Qt.Key_Z, Qt.ControlModifier)
            tryCompare(editor, "data", {main:[46986414], extra:[], side:[]})
        }
        function test_dragReordersDeck_data() {
            const rows = []
            for (let zone=0; zone<3; ++zone) {
                rows.push({tag:"zone"+zone+"-backward", zone:zone, from:2, to:0, order:[2,0,1]})
                rows.push({tag:"zone"+zone+"-forward", zone:zone, from:0, to:2, order:[1,2,0]})
            }
            return rows
        }
        function dragTo(from, to, after) {
            const start = from.mapToItem(ui.contentItem,3,3)
            const end = to.mapToItem(ui.contentItem,after ? to.width-3 : 3,3)
            mousePress(ui.contentItem,start.x,start.y)
            for (let i=1; i<=12; ++i)
                mouseMove(ui.contentItem,start.x+(end.x-start.x)*i/12,start.y+(end.y-start.y)*i/12,20,Qt.LeftButton)
            const zone=to.objectName.split("-")[1]
            verify(item("editorInsert-"+zone).visible)
            if (!client.deckEditor.siding) {
                const neighbor = item("editorCard-"+zone+"-1")
                const x = neighbor.x
                tryCompare(neighbor,"giveWay",after ? -1 : 1)
                compare(neighbor.x,x)
                compare(item("editorCardMouse-"+zone+"-1").x,x)
            }
            waitForRendering(ui.contentItem)
            if (captureDirectory) grabImage(ui.contentItem).save(captureDirectory+"/deck-insertion.png")
            mouseRelease(ui.contentItem,end.x,end.y)
        }
        function test_dragReordersDeck(data) {
            const editor = client.deckEditor
            editor.clear()
            const codes = data.zone === 1 ? [44508094,23995346,44508094] : [46986414,89631139,14558127]
            for (const code of codes) verify(editor.add(code, data.zone))
            const original = editor.data
            waitForRendering(ui.contentItem)
            dragTo(item("editorCardMouse-"+data.zone+"-"+data.from),
                   item("editorCardMouse-"+data.zone+"-"+data.to), data.from < data.to)
            const expected = {main:[],extra:[],side:[]}
            expected[["main","extra","side"][data.zone]] = data.order.map(i => codes[i])
            tryCompare(editor, "data", expected)
            tryCompare(item("editorCard-"+data.zone+"-1"), "giveWay", 0)
            verify(!item("editorInsert-"+data.zone).visible)
            mouseClick(item("undoDeckEdit"))
            compare(editor.data, original)
        }
        function test_zzSidingDragOrder() {
            item("deckEditorDialog").close()
            testDriver.startSideLobby()
            tryCompare(client.session,"joined",true)
            const deck = {main:Array(40).fill(89631139),extra:Array(15).fill(44508094),side:Array(15).fill(46986414)}
            deck.main[21]=14558127
            deck.extra[12]=23995346
            deck.side[12]=14558127
            verify(client.session.submitDeckData(deck))
            try {
                testDriver.sideTransition(true)
                testDriver.roomPacket(1,"040005401f0000401f000028000f0028000f00")
                tryVerify(()=>client.session.info.gameNumber===1)
                testDriver.sideTransition(false)
                tryCompare(client.deckEditor,"siding",true)
                tryCompare(item("deckEditorDialog"),"opened",true)
                for (const zone of [0,1,2]) {
                    waitForRendering(ui.contentItem)
                    const key=["main","extra","side"][zone]
                    const before=client.deckEditor.data[key].slice()
                    const from=zone===0 ? 21 : 12
                    const expected=before.slice()
                    expected.splice(2,0,expected.splice(from,1)[0])
                    dragTo(item("editorCardMouse-"+zone+"-"+from),item("editorCardMouse-"+zone+"-2"),false)
                    tryVerify(()=>JSON.stringify(client.deckEditor.data[key])===JSON.stringify(expected))
                    compare(client.deckEditor.data[key].length,before.length)
                }
            } finally {
                client.session.leave()
                tryCompare(client.deckEditor,"siding",false)
            }
        }
        function test_dragKeepsSectionsInPlace_data() {
            return [{tag:"fromDeck",search:false}, {tag:"fromSearch",search:true}]
        }
        function test_dragKeepsSectionsInPlace(data) {
            const main = item("editorDrop-0"), side = item("editorDrop-2")
            const from = data.search ? item("deckSearchResults").itemAtIndex(0) : item("editorCardMouse-0-0")
            verify(!!from)
            const height = main.height, y = side.mapToItem(ui.contentItem,0,0).y
            const start = from.mapToItem(ui.contentItem,from.width/2,from.height/2)
            const end = side.mapToItem(ui.contentItem,side.width/2,side.height/2)
            mousePress(from)
            try {
                for (let i=1; i<=6; ++i) {
                    mouseMove(ui.contentItem,start.x+(end.x-start.x)*i/6,start.y+(end.y-start.y)*i/6,20,Qt.LeftButton)
                    waitForRendering(ui.contentItem)
                    compare(main.height,height)
                    compare(side.mapToItem(ui.contentItem,0,0).y,y)
                }
                tryCompare(side,"containsDrag",true,1000)
                if (captureDirectory) grabImage(ui.contentItem).save(captureDirectory+"/deck-drag-"+data.tag+".png")
            } finally {
                mouseRelease(ui.contentItem,end.x,end.y)
            }
            tryVerify(() => client.deckEditor.data.side.length === 1)
            compare(soundNames(), ["cardpick", "carddrop"])
            compare(client.deckEditor.data.main.length,data.search ? 1 : 0)
            mouseClick(item("undoDeckEdit"))
            compare(client.deckEditor.data,{main:[46986414],extra:[],side:[]})
        }
    }
}
