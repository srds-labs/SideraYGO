import QtQuick
import QtTest
import "../../qml" as App

Item {
    App.Main { id: ui; width: 1440; height: 940; avatarLookupEnabled: false }
    TestCase {
        name: "ConnectionFeedback"
        when: windowShown

        function init() {
            client.enableHome()
        }
        function cleanup() {
            findChild(ui, "deckEditorDialog").close()
            const dialog = findChild(ui, "connectionDialog")
            dialog.close()
            tryCompare(dialog, "visible", false)
            // 新增用例会切换页签/位置，这里恢复默认，避免影响后续用例对初始端口/草稿的假设。
            const form = dialog.contentItem
            const tabs = findChild(form, "roomTabs"), location = findChild(form, "roomLocation")
            if (tabs) tabs.currentIndex = 0
            if (location) location.currentIndex = 0
            // 草稿只属于本次会话的输入；不清理会污染后续用例对初始草稿的假设。
            const param = findChild(form, "roomParameter")
            if (param) {
                param.drafts = ["", "", ""]
                if (param.savedMode === 0) param.text = ""
            }
            // 测试写入的入房历史/昵称只在本次用例有效，不留给后续用例。
            if (client.connectionHistory) client.connectionHistory.clearAll()
            client.session.leave()
        }
        function test_roomDisconnectDoesNotFollowIntoEditor() {
            const editor = findChild(ui, "deckEditorDialog")
            testDriver.startSideLobby()
            tryCompare(client.session, "inLobby", true)
            testDriver.disconnectFixture()
            tryCompare(client.session, "active", false)
            editor.open()
            tryCompare(editor, "visible", true)
            if (captureDirectory) grabImage(ui.contentItem).save(captureDirectory + "/editor.png")
            verify(!client.session.error, client.session.error)
            verify(!findChild(editor, "deckEditError").visible)
            compare(findChild(ui, "duelStatusText").text, "")
        }
        function test_roomValidationStaysInRoom() {
            testDriver.startSideLobby()
            tryCompare(client.session, "inLobby", true)
            testDriver.roomPacket(0x02, "0200000001000000")
            const warning = findChild(ui, "roomError")
            tryCompare(warning, "visible", true)
            compare(warning.text, "请检查卡组是否符合房间规则。")
            const editor = findChild(ui, "deckEditorDialog")
            editor.open()
            verify(!findChild(editor, "deckEditError").visible)
            testDriver.disconnectFixture()
            tryCompare(client.session, "active", false)
            compare(client.session.error, "")
        }
        function test_joinFeedbackOnlyForCurrentAttempt() {
            ui.requestActivate()
            tryCompare(ui,"active",true)
            const dialog = findChild(ui, "connectionDialog")
            dialog.open()
            tryCompare(dialog, "opened", true)
            const form = dialog.contentItem
            const address = findChild(form, "serverAddress")
            address.text = ""
            mouseClick(findChild(form, "joinRoomButton"))
            const warning = findChild(form, "connectionError")
            verify(warning.visible && warning.text.includes("地址"))
            tryCompare(address,"activeFocus",true)
            keyClick(Qt.Key_A)
            tryCompare(warning,"visible",false)
            address.clear()
            mouseClick(findChild(form,"joinRoomButton"))
            verify(warning.visible)
            dialog.close()
            tryCompare(dialog, "visible", false)
            dialog.open()
            tryCompare(dialog, "opened", true)
            verify(!warning.visible)
            compare(warning.text, "")
            if (captureDirectory) grabImage(ui.contentItem).save(captureDirectory + "/reopen.png")
        }
        function test_roomDraftsStayWithLocation() {
            const dialog=findChild(ui,"connectionDialog")
            dialog.open();tryCompare(dialog,"opened",true)
            const field=name=>findChild(dialog.contentItem,name)
            const tabs=field("roomTabs"), location=field("roomLocation")
            const port=field("roomPort"), param=field("roomParameter")
            try {
                port.text="9876";param.text="入房参数"
                tabs.currentIndex=1
                compare(port.text,"7911")
                compare(param.text,"")
                port.text="7912";param.text="本机测试"
                location.currentIndex=1
                compare(port.text,"9876")
                compare(param.text,"")
                param.text="远程测试"
                tabs.currentIndex=0
                compare(param.text,"入房参数")
                tabs.currentIndex=1
                compare(param.text,"远程测试")
                location.currentIndex=0
                compare(port.text,"7912")
                compare(param.text,"本机测试")
            } finally {
                location.currentIndex=0;tabs.currentIndex=0
            }
        }

        // ---------- 自定义联机本地记忆（入房历史/最近昵称） ----------
        function openConnection() {
            const dialog = findChild(ui, "connectionDialog")
            dialog.open(); tryCompare(dialog, "opened", true)
            return dialog
        }
        function field(dialog, name) { return findChild(dialog.contentItem, name) }
        function test_emptyHistoryShowsDefaults() {
            client.connectionHistory.clearAll()
            const dialog = findChild(ui, "connectionDialog")
            // 清除记忆并清空输入框，等价于全新档案首次打开。
            field(dialog, "playerNickname").text = ""
            dialog.open(); tryCompare(dialog, "opened", true)
            compare(field(dialog, "serverAddress").text, "mygo.superpre.pro")
            compare(field(dialog, "roomPort").text, "888")
            compare(field(dialog, "roomParameter").text, "")
            // 新档案没有保存过昵称：未登录时回退 Player。
            compare(field(dialog, "playerNickname").text, "Player")
            mouseClick(field(dialog, "roomParameterHistoryButton"))
            const popup = dialog.historyPopupItem
            tryCompare(popup, "opened", true)
            // 空历史：显示空态文案，不显示「清除历史」按钮。
            const clear = findChild(popup.contentItem, "roomParameterHistoryClear")
            compare(clear === null || !clear.visible, true)
            dialog.close(); tryCompare(dialog, "visible", false)
        }
        function test_failedJoinDoesNotRecord() {
            client.connectionHistory.clearAll()
            const dialog = openConnection()
            const address = field(dialog, "serverAddress"), port = field(dialog, "roomPort")
            const nick = field(dialog, "playerNickname"), param = field(dialog, "roomParameter")
            // 地址为空：本地校验失败，绝不记录。
            address.text = ""; nick.text = "失败昵称"; param.text = "不会记录"
            mouseClick(field(dialog, "joinRoomButton"))
            compare(client.connectionHistory.entries.length, 0)
            compare(client.connectionHistory.lastNickname, "")
            // 127.0.0.1:1 立即被拒绝：连接失败，绝不记录。
            address.text = "127.0.0.1"; port.text = "1"; param.text = "失败参数"
            mouseClick(field(dialog, "joinRoomButton"))
            tryVerify(() => !client.session.active && !!client.session.error, 15000)
            compare(client.connectionHistory.entries.length, 0)
            compare(client.connectionHistory.lastNickname, "")
            // 取消等待中的连接同样不记录（用不可达的文档保留地址段，随后立即取消）。
            address.text = "192.0.2.1"; port.text = String(testDriver.sidePort() || 888); param.text = "取消参数"
            mouseClick(field(dialog, "joinRoomButton"))
            tryVerify(() => client.session.active, 3000)
            if (client.session.active) client.session.leave()
            tryVerify(() => !client.session.active, 5000)
            compare(client.connectionHistory.entries.length, 0)
            compare(client.connectionHistory.lastNickname, "")
            dialog.close(); tryCompare(dialog, "visible", false)
        }
        function test_successfulJoinSavesAndReopensWithSavedFields() {
            client.connectionHistory.clearAll()
            testDriver.listenSideFixture()
            let dialog = openConnection()
            const portText = String(testDriver.sidePort())
            field(dialog, "serverAddress").text = "127.0.0.1"
            field(dialog, "roomPort").text = portText
            field(dialog, "playerNickname").text = "神人都市泞子"
            field(dialog, "roomParameter").text = "time0,M#1231"
            mouseClick(field(dialog, "joinRoomButton"))
            tryVerify(() => client.session.joined, 5000)
            tryCompare(client.connectionHistory.entries, "length", 1)
            compare(client.connectionHistory.entries[0].address, "127.0.0.1")
            compare(client.connectionHistory.entries[0].password, "time0,M#1231")
            compare(client.connectionHistory.entries[0].port, testDriver.sidePort())
            compare(client.connectionHistory.lastNickname, "神人都市泞子")
            tryCompare(dialog, "visible", false)
            client.session.leave()
            tryVerify(() => !client.session.active, 5000)
            // 模拟重启后再打开：地址/端口/入房参数/昵称来自刚保存的历史。
            dialog = openConnection()
            compare(field(dialog, "serverAddress").text, "127.0.0.1")
            compare(field(dialog, "roomPort").text, portText)
            compare(field(dialog, "roomParameter").text, "time0,M#1231")
            compare(field(dialog, "playerNickname").text, "神人都市泞子")
            if (captureDirectory) { waitForRendering(ui.contentItem); grabImage(ui.contentItem).save(captureDirectory + "/connection-restored.png") }
            dialog.close(); tryCompare(dialog, "visible", false)
        }
        function test_createModeDoesNotSavePasswordToHistory() {
            client.connectionHistory.clearAll()
            client.connectionHistory.rememberJoined("old.example", 777, "旧昵称", "oldparam")
            testDriver.listenSideFixture()
            const dialog = openConnection()
            field(dialog, "roomTabs").currentIndex = 1
            compare(dialog.historyPopupItem.opened, false)
            compare(field(dialog, "roomParameterHistoryButton").visible, false)
            field(dialog, "roomLocation").currentIndex = 1
            field(dialog, "serverAddress").text = "127.0.0.1"
            field(dialog, "roomPort").text = String(testDriver.sidePort())
            field(dialog, "playerNickname").text = "房主昵称"
            field(dialog, "roomName").text = "测试房"
            field(dialog, "roomParameter").text = "房主房间密码"
            mouseClick(field(dialog, "joinRoomButton"))
            tryVerify(() => client.session.joined, 5000)
            tryCompare(client.connectionHistory, "lastNickname", "房主昵称")
            // 建房成功不写入入房参数：历史仍是旧的 777 那条，新房间密码不出现在其中。
            compare(client.connectionHistory.entries.length, 1)
            compare(client.connectionHistory.entries[0].address, "old.example")
            compare(client.connectionHistory.entries[0].password, "oldparam")
            client.session.leave()
            tryVerify(() => !client.session.active, 5000)
            dialog.close(); tryCompare(dialog, "visible", false)
        }
        function test_dropdownRestoresAllThreeFields() {
            // 预置两条历史（模拟之前两次成功进房），验证自动回填最近一条、点选另一条、清除。
            client.connectionHistory.clearAll()
            client.connectionHistory.rememberJoined("a.example", 888, "条一", "time0,M#1231")
            client.connectionHistory.rememberJoined("b.example", 999, "条二", "NS,time0,M#1231")
            const dialog = openConnection()
            const address = field(dialog, "serverAddress"), port = field(dialog, "roomPort")
            const param = field(dialog, "roomParameter"), tabs = field(dialog, "roomTabs")
            // 最近成功的一条（b.example）在最前并自动回填。
            compare(address.text, "b.example"); compare(port.text, "999"); compare(param.text, "NS,time0,M#1231")
            mouseClick(field(dialog, "roomParameterHistoryButton"))
            const popup = dialog.historyPopupItem
            tryCompare(popup, "opened", true)
            if (captureDirectory) { wait(150); grabImage(ui.contentItem).save(captureDirectory + "/connection-history-popup.png") }
            const first = findChild(popup.contentItem, "roomParameterHistoryItem-0")
            const second = findChild(popup.contentItem, "roomParameterHistoryItem-1")
            verify(first !== null && second !== null)
            // 点第二条：地址、端口、入房参数三项同时回填。
            mouseClick(second)
            tryCompare(popup, "opened", false)
            compare(address.text, "a.example"); compare(port.text, "888"); compare(param.text, "time0,M#1231")
            // 回填后的入房参数成为加入页草稿，切到创建房间页不会带到房主密码里。
            tabs.currentIndex = 1
            compare(param.text, "")
            tabs.currentIndex = 0
            compare(param.text, "time0,M#1231")
            // 关闭再打开：回填最近成功的一条 b.example（而非刚才临时点选的 a.example）。
            dialog.close(); tryCompare(dialog, "visible", false)
            dialog.open(); tryCompare(dialog, "opened", true)
            compare(field(dialog, "serverAddress").text, "b.example")
            compare(field(dialog, "roomPort").text, "999")
            compare(field(dialog, "roomParameter").text, "NS,time0,M#1231")
            // 新开的弹层点第一行，同样三项一起回填。
            mouseClick(field(dialog, "roomParameterHistoryButton"))
            tryCompare(popup, "opened", true)
            wait(120)
            mouseClick(findChild(popup.contentItem, "roomParameterHistoryItem-0"))
            tryCompare(popup, "opened", false)
            compare(field(dialog, "serverAddress").text, "b.example"); compare(field(dialog, "roomPort").text, "999"); compare(field(dialog, "roomParameter").text, "NS,time0,M#1231")
            dialog.close(); tryCompare(dialog, "visible", false)
        }
        function test_historyClearButtonAndManualEditSticks() {
            client.connectionHistory.clearAll()
            client.connectionHistory.rememberJoined("a.example", 888, "n", "p")
            client.connectionHistory.rememberJoined("b.example", 999, "n", "q")
            let dialog = openConnection()
            const form = dialog.contentItem
            compare(field(dialog, "serverAddress").text, "b.example")
            // 手动输入后关闭再打开：下一次打开重新回填最近成功的那条，丢弃未提交的输入。
            field(dialog, "serverAddress").text = "candidate.invalid"
            dialog.close(); tryCompare(dialog, "visible", false)
            dialog = openConnection()
            compare(field(dialog, "serverAddress").text, "b.example")
            // 打开下拉点「清除历史」：列表清空，下次打开恢复默认地址、端口、密码为空。
            mouseClick(field(dialog, "roomParameterHistoryButton"))
            const popup = dialog.historyPopupItem
            tryCompare(popup, "opened", true)
            verify(findChild(popup.contentItem, "roomParameterHistoryItem-1") !== null)
            mouseClick(findChild(popup.contentItem, "roomParameterHistoryClear"))
            tryCompare(popup, "opened", false)
            compare(client.connectionHistory.entries.length, 0)
            dialog.close(); tryCompare(dialog, "visible", false)
            dialog = openConnection()
            compare(field(dialog, "serverAddress").text, "mygo.superpre.pro")
            compare(field(dialog, "roomPort").text, "888")
            compare(field(dialog, "roomParameter").text, "")
            dialog.close(); tryCompare(dialog, "visible", false)
        }

        function test_manyEntriesPopupStaysOnScreen() {
            client.connectionHistory.clearAll()
            for (let i = 0; i < 25; i++) client.connectionHistory.rememberJoined("mygo.superpre.pro", 888, "n", "entry-" + ("0" + i).slice(-2))
            compare(client.connectionHistory.entries.length, 20)
            const dialog = openConnection()
            compare(field(dialog, "roomParameter").text, "entry-24")
            mouseClick(field(dialog, "roomParameterHistoryButton"))
            const popup = dialog.historyPopupItem
            tryCompare(popup, "opened", true)
            if (captureDirectory) { wait(150); grabImage(ui.contentItem).save(captureDirectory + "/connection-history-many.png") }
            verify(findChild(popup.contentItem, "roomParameterHistoryItem-0") !== null)
            verify(findChild(popup.contentItem, "roomParameterHistoryItem-19") !== null)
            verify(findChild(popup.contentItem, "roomParameterHistoryItem-20") === null)
            // 列表能滚动到底部查看最早的条目，仍可回到顶部点最新一条。
            const scroll = findChild(popup.contentItem, "roomParameterHistoryScroll")
            verify(scroll !== null)
            tryVerify(() => scroll.contentItem.height > 0 && scroll.contentItem.contentHeight > scroll.contentItem.height, 2000)
            scroll.contentItem.contentY = scroll.contentItem.contentHeight
            // 真实滚动会立即改变位置；这里轮询避免依赖离屏渲染的固定帧时序。
            tryVerify(() => scroll.contentItem.contentY > 0, 2000)
            scroll.contentItem.contentY = 0
            tryCompare(scroll.contentItem, "contentY", 0)
            mouseClick(findChild(popup.contentItem, "roomParameterHistoryItem-0"))
            tryCompare(popup, "opened", false)
            compare(field(dialog, "roomParameter").text, "entry-24")
            dialog.close(); tryCompare(dialog, "visible", false)
        }
    }
}
