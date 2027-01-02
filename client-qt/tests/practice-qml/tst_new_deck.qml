import QtQuick
import QtTest
import "../../qml" as App

// 首页开盒选择卡组 →「新建卡组」→ 进入组卡界面。
// 从首页卡盒的真实点击开始，走正式客户端的界面与控制器；卡组库使用临时可写副本，不触碰玩家卡组。
Item {
    App.Main { id: ui; width: 1440; height: 940; avatarLookupEnabled: false }
    TestCase {
        name: "NewDeckFromPicker"
        when: windowShown

        function item(name) {
            const found = findChild(ui.contentItem, name) || findChild(ui, name)
            verify(found !== null, "找不到控件 " + name)
            return found
        }
        function form(dialog, name) { return findChild(dialog.contentItem, name) }
        function shot(name) {
            if (!captureDirectory) return
            waitForRendering(ui.contentItem)
            wait(220)
            grabImage(ui.contentItem).save(captureDirectory + "/" + name + ".png")
        }
        // 默认天文台书房：点底座在当前卡组旁展开列表，与正式首页同一入口。
        function openStudy() {
            const room = item("observatory"), selector = item("observatoryCase")
            tryVerify(() => room.visible && room.opacity > 0.99 && selector.visible && selector.enabled, 12000)
            wait(120)
            mouseClick(selector)
            const picker = item("observatoryDeckPicker")
            tryCompare(picker, "opened", true)
            tryVerify(() => picker.opacity > 0.99, 2000)
            return picker
        }
        function initTestCase() {
            // 本地开发/完整回归有真实卡库时加载它；CI 等没有外部资源的机器上沿用 ui_test.cpp 自带的卡库夹具
            // （applicationAvailable 已经加载），这样开盒、新建卡组和组卡编辑的界面流程仍会真实执行，而不是整组跳过。
            if (testDriver.practiceDataRoot() !== "")
                verify(client.loadData("file:///" + testDriver.practiceDataRoot().replace(/\\/g, "/")))
            client.enableHome()
            waitForRendering(ui.contentItem)
            tryVerify(() => client.deckEditor.data.main.length > 0, 8000)
        }
        function cleanupTestCase() {
            const editor = item("deckEditorDialog")
            const discard = item("discardDeckChanges")
            if (discard.opened) discard.close()
            editor.resetProjection()
            editor.visible = false
            editor.releaseGrid()
            item("practiceDeckPicker").close()
            item("observatoryDeckPicker").close()
            client.deckEditor.clear()
            waitForRendering(ui.contentItem)
            wait(100)
            // 撤销临时玩家目录，把夹具自带的只读卡组库和最初选中的卡组还回去，后续用例看到的环境与测试前一致。
            testDriver.useTemporaryDeckLibrary(false)
            const decks = client.deckFiles()
            if (decks.length && client.deckEditor.title !== decks[0].name) client.deckEditor.open(decks[0].file)
        }
        function init() {
            verify(testDriver.useTemporaryDeckLibrary(true), "准备临时卡组库")
            if (!client.homeMode) client.enableHome()
            ui.width = 1440
            ui.height = 940
            const editor = item("deckEditorDialog")
            if (editor.visible) { editor.resetProjection(); editor.visible = false }
            item("practiceDeckPicker").close()
            waitForRendering(ui.contentItem)
            // 每个用例都从干净的临时卡组库开始：只保留两副夹具副本卡组。
            for (const entry of client.deckFiles().slice()) {
                if (entry.name !== "test-0" && entry.name !== "test-1") client.deckEditor.recycleDeck(entry.file)
            }
            client.deckEditor.clear()
            client.deckEditor.open(Qt.url(client.deckDirectory).toString() + "/test-1.ydk")
        }
        function cleanup() {
            const editor = item("deckEditorDialog")
            const discard = item("discardDeckChanges")
            if (discard.opened) discard.close()
            editor.resetProjection()
            editor.visible = false
            editor.releaseGrid()
            item("practiceDeckPicker").close()
            item("observatoryDeckPicker").close()
            waitForRendering(ui.contentItem)
            wait(100)
            client.deckEditor.clear()
            testDriver.useTemporaryDeckLibrary(false)
        }

        // 默认天文台书房：展开当前卡组列表后点「新建卡组」，立即收起列表并进入空白组卡器，不覆盖当前卡组。
        function test_studyNewDeckStartsBlankWithoutTouchingCurrent() {
            const editor = item("deckEditorDialog"), ed = client.deckEditor
            const originalFile = String(ed.file), originalTitle = ed.title, originalData = JSON.stringify(ed.data)
            const before = client.deckFiles().map(d => d.name).sort()
            verify(ed.data.main.length > 0 && originalFile.length > 0, "应有当前卡组")
            const picker = openStudy()
            const button = item("studyNewDeck")
            tryVerify(() => button.visible && button.enabled, 3000)
            if (captureDirectory) { wait(120); grabImage(ui.contentItem).save(captureDirectory + "/newdeck-study-picker.png") }
            mouseClick(button)
            tryCompare(picker, "visible", false)
            tryCompare(editor, "opened", true)
            tryVerify(() => editor.enabled && !editor.fromProjection, 4000)
            compare(editor.editor, ed)
            compare(ed.title, "未命名卡组")
            compare(ed.data, {main: [], extra: [], side: []})
            compare(String(ed.file), "")
            verify(ed.dirty && ed.hasUnsavedDraft, "新卡组是未保存的草稿，关闭退出前会提醒保存")
            verify(!ed.canUndo, "新卡组从空白开始，不应撤销回上一个卡组的内容")
            // 只新建内存草稿：磁盘上的当前卡组和列表都没变，重新打开仍是原内容。
            compare(client.deckFiles().map(d => d.name).sort(), before)
            verify(client.deckEditor.open(originalFile))
            compare(ed.title, originalTitle)
            compare(JSON.stringify(ed.data), originalData)
        }

        // 旧立体牌桌（自定义背景、关闭背景时）的回退入口仍保留同一新建能力：不修改当前卡组时立即关盒并进入空白组卡器。
        function test_newDeckStartsBlankWithoutTouchingCurrent() {
            const picker = item("practiceDeckPicker"), editor = item("deckEditorDialog"), ed = client.deckEditor
            const button = item("deckBoxNewDeck")
            // 盒盖未到位时按钮随镜头淡入，不可误点。
            verify(!picker.visible && !button.visible)
            const original = JSON.stringify(ed.data), originalFile = String(ed.file)
            const originalTitle = ed.title
            verify(ed.data.main.length > 0, "应有当前卡组")
            const currentEntries = client.deckFiles().map(d => d.name).sort()
            picker.open()
            // 开盒过程中按钮随 zoom 渐显，完全到位后才可点；中途点它不会越过动画进入编辑器。
            const motion = item("deckBoxMotion")
            motion.pause()
            picker.travel = 0.5
            wait(30)
            verify(button.visible, "开盒中途按钮已淡入")
            verify(button.opacity > 0 && button.opacity < 1, "透明度跟随镜头 " + button.opacity)
            verify(!button.enabled, "镜头未到位不可新建")
            mouseClick(button)
            wait(60)
            verify(!editor.opened && picker.targetOpen, "中途点击无效，不打开组卡器")
            motion.resume()
            tryCompare(picker, "opened", true)
            verify(button.visible && button.enabled)
            compare(button.text, "新建卡组")
            compare(button.opacity, 1)
            const b = button.mapToItem(ui.contentItem, 0, 0, button.width, button.height)
            verify(b.x >= 0 && b.y >= 0 && b.right <= ui.width && b.bottom <= ui.height, "按钮须完整落在窗口内 " + JSON.stringify(b))
            // 不与关闭按钮重叠，也不遮挡卡盒里的卡组卡片。
            const close = item("deckBoxPickerClose").mapToItem(ui.contentItem, 0, 0, item("deckBoxPickerClose").width, item("deckBoxPickerClose").height)
            verify(b.right < close.left - 20)
            const firstCase = findChild(picker.contentItem, "practiceDeckChoice-0")
            const c = firstCase.mapToItem(ui.contentItem, 0, 0, firstCase.width, firstCase.height)
            const overlap = !(b.right <= c.x || c.right <= b.x || b.bottom <= c.y || c.bottom <= b.y)
            verify(!overlap, "新建卡组按钮不遮挡卡盒 " + JSON.stringify({button:b, deckCase:c}))
            if (captureDirectory) { wait(120); grabImage(ui.contentItem).save(captureDirectory + "/newdeck-picker-1440.png") }
            mouseClick(button)
            tryCompare(picker, "visible", false)
            tryCompare(editor, "opened", true)
            tryVerify(() => editor.enabled && !editor.fromProjection, 4000)
            compare(editor.editor, ed)
            compare(ed.title, "未命名卡组")
            compare(ed.data, {main: [], extra: [], side: []})
            compare(String(ed.file), "")
            verify(ed.dirty && ed.hasUnsavedDraft, "新卡组是未保存的草稿，关闭退出前会提醒保存")
            verify(!ed.canUndo, "新卡组从空白开始，不应撤销回上一个卡组的内容")
        }

        // 新建后仍可正常组卡：通过右侧检索结果点击加卡、出现保存入口、另存为新名字入库，原卡组不受影响且重启列表里能选到新卡组。
        function test_newDeckCanBeEditedSavedAndReopened() {
            const picker = item("observatoryDeckPicker"), editor = item("deckEditorDialog"), ed = client.deckEditor
            const originalFile = String(ed.file), originalTitle = ed.title, originalData = JSON.stringify(ed.data)
            const before = client.deckFiles().map(d => d.name).sort()
            const button = item("studyNewDeck")
            openStudy()
            tryVerify(() => button.visible && button.enabled)
            mouseClick(button)
            tryCompare(picker, "visible", false)
            tryCompare(editor, "opened", true)
            // 右侧检索结果出现后点击第一张卡：主卡组 1 张，属正常添加（卡组当前未保存）。
            const results = item("deckSearchResults")
            tryVerify(() => results.count > 0 && results.itemAtIndex(0) !== null, 8000)
            const first = results.itemAtIndex(0)
            mouseClick(first)
            tryVerify(() => ed.data.main.length === 1, 3000)
            compare(ed.data.extra.length, 0)
            verify(ed.dirty)
            verify(item("saveDeckButton").enabled, "新卡组有卡后保存按钮应可用")
            if (captureDirectory) { wait(250); grabImage(ui.contentItem).save(captureDirectory + "/newdeck-editing.png") }
            // 点保存 → 以新名字入库。
            mouseClick(item("saveDeckButton"))
            const popup = item("deckLibraryDialog")
            tryCompare(popup, "opened", true)
            compare(popup.deleting, false)
            compare(popup.renaming, false)
            const input = form(popup, "newDeckName")
            verify(input.visible)
            input.text = "测试新建卡组"
            mouseClick(form(popup, "confirmDeckAction"))
            tryCompare(popup, "visible", false)
            tryVerify(() => !ed.dirty)
            compare(ed.title, "测试新建卡组")
            verify(String(ed.file).length > 0)
            // 只新增了一副：库里有新名字，原有两副仍在；原卡组文件与内容没有被覆盖。
            const after = client.deckFiles().map(d => d.name).sort()
            compare(after.length, before.length + 1)
            verify(after.includes("测试新建卡组"), JSON.stringify(after))
            for (const name of before) verify(after.includes(name))
            verify(client.deckEditor.open(ed.file) && ed.title === "测试新建卡组")
            compare(ed.data.main.length, 1)
            // 打开原卡组确认未动。
            verify(client.deckEditor.open(originalFile))
            compare(ed.title, originalTitle)
            compare(JSON.stringify(ed.data), originalData)
            // 关编辑器回到书房首页：新卡组出现在星象仪底座的切换列表里，可被选中。
            editor.visible = false
            waitForRendering(ui.contentItem)
            tryVerify(() => !picker.opened && !picker.visible, 3000)
            wait(300)
            const study = openStudy()
            const names = study.files.map(d => d.name)
            verify(names.includes("测试新建卡组"), JSON.stringify(names))
            compare(names.length, after.length)
            if (captureDirectory) { wait(200); grabImage(ui.contentItem).save(captureDirectory + "/newdeck-study-picker-with-new-deck.png") }
            // 点新出现的列表项：它成为首页当前卡组（原有选择卡组的行为不变）。
            const index = names.indexOf("测试新建卡组")
            const list = item("studyDeckList")
            tryCompare(list, "count", after.length)
            list.positionViewAtIndex(index, ListView.Center)
            tryVerify(() => list.itemAtIndex(index) !== null, 3000)
            mouseClick(list.itemAtIndex(index))
            tryCompare(study, "visible", false)
            tryVerify(() => ed.title === "测试新建卡组" && ed.data.main.length === 1)
        }

        // 列表底部的「新建卡组」跟随弹层缩放：小窗、常见窗与 2K 画面都完整可见、可点，不遮挡卡组行也不挤出弹层。
        function test_newDeckButtonFitsWindow_data() {
            return [
                { tag: "min-1100x760", w: 1100, h: 760 },
                { tag: "1280x800", w: 1280, h: 800 },
                { tag: "1440x940", w: 1440, h: 940 },
                { tag: "1920x1080", w: 1920, h: 1080 },
                { tag: "2560x1440", w: 2560, h: 1440 }
            ]
        }
        function test_newDeckButtonFitsWindow(data) {
            ui.width = data.w
            ui.height = data.h
            waitForRendering(ui.contentItem)
            const picker = openStudy()
            const button = item("studyNewDeck"), list = item("studyDeckList"), search = item("studyDeckSearch")
            tryVerify(() => button.visible && button.enabled, 3000)
            compare(button.text, "新建卡组")
            compare(button.opacity, 1)
            const b = button.mapToItem(ui.contentItem, 0, 0, button.width, button.height)
            const bg = picker.background.mapToItem(ui.contentItem, 0, 0, picker.background.width, picker.background.height)
            const l = list.mapToItem(ui.contentItem, 0, 0, list.width, list.height)
            const s = search.mapToItem(ui.contentItem, 0, 0, search.width, search.height)
            verify(b.left >= 0 && b.top >= 0 && b.right <= ui.width && b.bottom <= ui.height, "按钮越出窗口 " + JSON.stringify(b))
            verify(b.left >= bg.left + 12 && b.right <= bg.right - 12 && b.top >= bg.top && b.bottom <= bg.bottom - 12,
                   "按钮应在弹层内并留出内边距 " + JSON.stringify({ button: b, popup: bg }))
            const gap = b.top - l.bottom
            verify(gap >= 5.5 * ui.uiScale && gap <= 6.5 * ui.uiScale, "按钮紧跟列表下方且不覆盖列表 " + JSON.stringify({ button: b, list: l, scale: ui.uiScale }))
            verify(l.top > s.bottom && l.height > 120, "搜索与卡组列表保留可用高度 " + JSON.stringify({ list: l, search: s }))
            // 卡组行为弹性行高，底部操作占位后仍至少完整显示三行，不把列表压没。
            const row = list.itemAtIndex(0)
            verify(row !== null && row.visible && row.height >= 40, "卡组行应完整可见")
            // 浮字与图标都在按钮内，中文不截断。
            const label = findChild(button, "studyNewDeckLabel"), icon = findChild(button, "studyNewDeckIcon")
            verify(label !== null && icon !== null && label.visible && icon.visible)
            compare(label.text, "新建卡组")
            verify(label.x + label.implicitWidth <= button.width - 12, "新建卡组文字不应被压缩或裁切")
            fuzzyCompare(button.width, list.width, 0.6)
            if (captureDirectory && data.tag !== "1440x940") { wait(120); grabImage(ui.contentItem).save(captureDirectory + "/newdeck-study-picker-" + data.tag + ".png") }
            if (captureDirectory && data.tag === "1440x940") { wait(120); grabImage(ui.contentItem).save(captureDirectory + "/newdeck-study-picker-1440.png") }
            picker.close()
            tryCompare(picker, "visible", false)
            wait(120)
        }

        // 天文台书房有未保存草稿时，从列表点新建先收列表再询问：取消保留草稿且不进入编辑器，重新打开列表仍可继续；确认后才进入空白新卡组。
        function test_studyDirtyDraftAsksBeforeDiscard() {
            const editor = item("deckEditorDialog"), ed = client.deckEditor
            const discard = item("discardDeckChanges")
            verify(ed.data.main.length > 0 && !ed.dirty)
            verify(ed.add(89631139, 0), "先产生一处未保存修改")
            verify(ed.dirty)
            const drafted = JSON.stringify(ed.data), draftFile = String(ed.file), draftTitle = ed.title
            const first = openStudy()
            mouseClick(item("studyNewDeck"))
            // 与切换卡组一致：列表先收起，再在首页上询问，确认前不进入编辑器。
            tryCompare(first, "visible", false)
            tryCompare(discard, "opened", true)
            verify(!editor.visible || editor.fromProjection === false && !editor.opened, "确认前不进入编辑器")
            verify(discard.visible && discard.confirmation)
            if (captureDirectory) { wait(200); grabImage(ui.contentItem).save(captureDirectory + "/newdeck-study-discard-confirm.png") }
            const actions = form(discard, "discardDeckActions")
            verify(actions !== null)
            const cancel = actions.children.find(c => c.text === "返回编辑")
            verify(cancel !== null)
            mouseClick(cancel)
            tryCompare(discard, "visible", false)
            // 取消：草稿完整保留，编辑器没打开；首页可再次展开列表继续操作。
            compare(JSON.stringify(ed.data), drafted)
            compare(String(ed.file), draftFile)
            compare(ed.title, draftTitle)
            verify(ed.dirty)
            verify(!editor.opened)
            const second = openStudy()
            verify(second.opened)
            // 再点新建并确认「放弃并继续」：进入空白编辑器，原卡组文件仍在。
            mouseClick(item("studyNewDeck"))
            tryCompare(discard, "opened", true)
            const confirm = actions.children.find(c => c.text === "放弃并继续")
            verify(confirm !== null)
            mouseClick(confirm)
            tryCompare(discard, "visible", false)
            tryCompare(second, "visible", false)
            tryCompare(editor, "opened", true)
            tryVerify(() => editor.enabled && !editor.fromProjection, 4000)
            compare(ed.title, "未命名卡组")
            compare(ed.data, {main: [], extra: [], side: []})
            compare(String(ed.file), "")
            verify(ed.dirty)
            verify(client.deckFiles().some(d => d.name === draftTitle))
        }

        // 旧立体牌桌的回退开盒同样在未保存时先询问：取消保留草稿并仍在开盒选择态；确认后丢弃草稿进入空白新卡组。
        function test_dirtyDraftAsksBeforeDiscard() {
            const picker = item("practiceDeckPicker"), editor = item("deckEditorDialog"), ed = client.deckEditor
            const discard = item("discardDeckChanges")
            verify(ed.data.main.length > 0 && !ed.dirty)
            verify(ed.add(89631139, 0), "先产生一处未保存修改")
            verify(ed.dirty)
            const drafted = JSON.stringify(ed.data), draftFile = String(ed.file), draftTitle = ed.title
            picker.open()
            tryCompare(picker, "opened", true)
            mouseClick(item("deckBoxNewDeck"))
            // 有未保存修改：编辑器不能直接吞掉草稿。
            tryCompare(discard, "opened", true)
            verify(!editor.visible || editor.fromProjection === false && !editor.opened, "确认前不进入编辑器")
            verify(discard.visible && discard.confirmation)
            if (captureDirectory) { wait(200); grabImage(ui.contentItem).save(captureDirectory + "/newdeck-discard-confirm.png") }
            const actions = form(discard, "discardDeckActions")
            verify(actions !== null)
            const cancel = actions.children.find(c => c.text === "返回编辑")
            verify(cancel !== null)
            mouseClick(cancel)
            tryCompare(discard, "visible", false)
            // 取消：草稿完整保留，编辑器没打开，卡盒仍是选择态可继续选别的。
            compare(JSON.stringify(ed.data), drafted)
            compare(String(ed.file), draftFile)
            compare(ed.title, draftTitle)
            verify(ed.dirty)
            verify(!editor.opened)
            verify(picker.opened)
            // 再点一次并确认「放弃并继续」：进入空白编辑器。
            mouseClick(item("deckBoxNewDeck"))
            tryCompare(discard, "opened", true)
            const confirm = actions.children.find(c => c.text === "放弃并继续")
            verify(confirm !== null)
            mouseClick(confirm)
            tryCompare(discard, "visible", false)
            tryCompare(picker, "visible", false)
            tryCompare(editor, "opened", true)
            tryVerify(() => editor.enabled && !editor.fromProjection, 4000)
            compare(ed.title, "未命名卡组")
            compare(ed.data, {main: [], extra: [], side: []})
            compare(String(ed.file), "")
            verify(ed.dirty)
            // 被放弃的只是一处未保存添加；磁盘上的原卡组仍然完好。
            verify(client.deckFiles().some(d => d.name === draftTitle))
        }

        // 非首页（联机房间内选卡组）不提供新建：只保留给房间换组服务的卡盒选择。
        function test_roomDeckPickerDoesNotOfferNewDeck() {
            const picker = item("practiceDeckPicker"), button = item("deckBoxNewDeck")
            tryVerify(() => item("homeConnect").enabled, 8000)
            testDriver.startSideLobby()
            tryCompare(client.session, "inLobby", true)
            wait(400)
            const box = item("practiceChangeDeck")
            tryVerify(() => box.visible && box.enabled, 12000)
            wait(600)
            mouseClick(box)
            tryCompare(picker, "opened", true)
            verify(picker.visible)
            compare(picker.allowNewDeck, false)
            verify(!button.visible, "房间内只做换组，不出现新建入口")
            if (captureDirectory) { wait(150); grabImage(ui.contentItem).save(captureDirectory + "/room-picker-no-new-deck.png") }
            // 关闭按钮仍在，可正常退出选择。
            mouseClick(item("deckBoxPickerClose"))
            tryCompare(picker, "visible", false)
            client.session.leave()
            tryVerify(() => !client.session.active, 5000)
        }
    }
}
