import QtQuick
import QtTest
import "../../qml" as App

Item {
    App.Main { id: ui; width: 1440; height: 940; avatarLookupEnabled: false }
    TestCase {
        name: "ConnectionFeedback"
        when: windowShown

        function initTestCase() { testDriver.isolateRoomSettings() }
        function init() {
            client.enableHome()
        }
        function cleanup() {
            findChild(ui, "deckEditorDialog").close()
            const dialog = findChild(ui, "connectionDialog")
            dialog.close()
            tryCompare(dialog, "visible", false)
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
        function test_savedRoomParameters() {
            ui.requestActivate()
            const dialog=findChild(ui,"connectionDialog")
            dialog.open();tryCompare(dialog,"opened",true)
            const form=dialog.contentItem,field=name=>findChild(form,name)
            const directory=field("roomDirectory"),editor=findChild(directory,"roomBookmarkEditor")
            const param=field("roomParameter"),list=field("roomList")
            verify(directory.readable)
            const input=name=>findChild(editor.contentItem,name)
            const sample="T#星夜练习"
            try {
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/server-list.png")
                mouseClick(findChild(list.itemAtIndex(0),"roomRow0"))
                compare(field("serverAddress").text,directory.presets[0].host)
                compare(field("roomPort").text,String(directory.presets[0].port))
                compare(field("bookmarkRoom").symbol,"star")
                param.text=sample
                mouseClick(field("bookmarkRoom"));tryCompare(editor,"opened",true)
                input("roomBookmarkName").text="周五双打"
                verify(!input("rememberRoomParameter").checked)
                mouseClick(input("rememberRoomParameter"))
                compare(input("savedRoomParameter").text,sample)
                mouseClick(input("saveRoomBookmark"));tryCompare(editor,"visible",false)
                verify(testDriver.roomParametersProtected(sample))
                compare(field("bookmarkRoom").symbol,"star-filled")
                mouseClick(field("bookmarkRoom"));tryCompare(editor,"opened",true)
                compare(input("roomBookmarkName").text,"周五双打")
                editor.close();tryCompare(editor,"visible",false)
                dialog.close();tryCompare(dialog,"visible",false)
                dialog.open();tryCompare(dialog,"opened",true)
                tryCompare(list,"count",2)
                compare(directory.rooms[0].parameter,sample)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/saved-rooms.png")
                mouseClick(field("savedParameterVisibility"));verify(directory.concealed)
                mouseClick(field("savedParameterVisibility"));verify(!directory.concealed)
                mouseClick(findChild(list.itemAtIndex(1),"roomRow1"))
                compare(param.text,sample)
                verify(findChild(list.itemAtIndex(1),"roomRow1").checked)
                verify(!findChild(list.itemAtIndex(0),"roomRow0").checked)
                verify(!client.session.active)
                param.text="old"
                compare(field("bookmarkRoom").symbol,"star")
                mouseClick(findChild(list.itemAtIndex(0),"roomRow0"))
                tryCompare(param,"activeFocus",true);compare(param.text,"");verify(!client.session.active)
                mouseClick(findChild(list.itemAtIndex(1),"roomEdit1"));tryCompare(editor,"opened",true)
                mouseClick(input("rememberRoomParameter"))
                mouseClick(input("saveRoomBookmark"));tryCompare(editor,"visible",false)
                verify(!client.roomBookmarks().rooms[0].parameter)
                mouseClick(findChild(list.itemAtIndex(1),"roomRow1"))
                verify(findChild(list.itemAtIndex(1),"roomRow1").checked)
                compare(param.text,"")
                compare(field("bookmarkRoom").symbol,"star-filled")
                mouseClick(findChild(list.itemAtIndex(0),"roomRow0"))
                verify(findChild(list.itemAtIndex(0),"roomRow0").checked)
                verify(!findChild(list.itemAtIndex(1),"roomRow1").checked)
                verify(!client.session.active)
                field("roomSearch").text="周五"
                tryCompare(list,"count",2)
                field("roomSearch").text="找不到"
                tryCompare(list,"count",0)
                field("roomSearch").clear();tryCompare(list,"count",2)
                mouseClick(findChild(list.itemAtIndex(1),"roomEdit1"));tryCompare(editor,"opened",true)
                mouseClick(input("removeRoomBookmark"));tryCompare(editor,"visible",false)
                compare(client.roomBookmarks().rooms.length,0)
            } finally {
                editor.close()
                client.saveRoomBookmarks([])
            }
        }
        function test_fourPlayerLobby() {
            ui.requestActivate()
            tryCompare(ui,"active",true)
            const port=testDriver.listenSideLobby(false,false,true)
            const sample="T#本机双打"
            const dialog=findChild(ui,"connectionDialog")
            const list=findChild(dialog.contentItem,"roomList")
            verify(client.saveRoomBookmarks([{host:"127.0.0.1",port:port,name:"本机练习",parameter:sample}]))
            try {
                dialog.open();tryCompare(dialog,"opened",true)
                const index=list.count-1
                mouseClick(findChild(list.itemAtIndex(index),"roomRow"+index))
                compare(findChild(dialog.contentItem,"roomParameter").text,sample)
                verify(!client.session.active && dialog.opened)
                tryCompare(findChild(dialog.contentItem,"roomParameter"),"activeFocus",true)
                keyClick(Qt.Key_Return)
                verify(!client.session.active && dialog.opened)
                mouseClick(findChild(dialog.contentItem,"joinRoomButton"))
                tryCompare(client.session,"inLobby",true)
                tryVerify(()=>testDriver.receivedTagParameter(sample))
                tryCompare(dialog,"visible",false)
            } finally {
                client.saveRoomBookmarks([])
            }
            testDriver.showTagSeats()
            const bar=findChild(ui,"roomLobbyControls")
            tryVerify(()=>bar.full && bar.visible && bar.tag)
            verify(!bar.canStart)
            verify(!findChild(bar,"tagChangeSeat"))
            verify(!findChild(bar,"pickTagSeat3").visible)
            for(let i=0;i<4;++i)verify(findChild(bar,"tagSeat"+i).visible)
            testDriver.roomPacket(0x13,"10")
            testDriver.roomPacket(0x21,"09")
            tryVerify(()=>bar.canStart)
            testDriver.roomPacket(0x21,"3a")
            tryVerify(()=>!bar.canStart)
            wait(250)
            if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/tag-lobby.png")
            testDriver.roomPacket(0x21,"3b")
            const empty=findChild(bar,"pickTagSeat3")
            tryCompare(empty,"visible",true)
            verify(!empty.enabled)
            testDriver.roomPacket(0x21,"0a")
            tryCompare(empty,"enabled",true)
            mouseClick(empty)
            tryCompare(client.session,"tagSeatTarget",3)
            verify(!empty.enabled)
            testDriver.roomPacket(0x21,"03")
            testDriver.roomPacket(0x13,"13")
            tryVerify(()=>bar.seats[3].self && client.session.tagSeatTarget===-1)
            verify(findChild(bar,"pickTagSeat0").enabled)
        }
        function test_roomDraftsStayWithLocation() {
            const dialog=findChild(ui,"connectionDialog")
            dialog.open();tryCompare(dialog,"opened",true)
            const field=name=>findChild(dialog.contentItem,name)
            const tabs=field("roomTabs")
            const port=field("roomPort"), param=field("roomParameter")
            try {
                port.text="9876";param.text="入房参数"
                tabs.currentIndex=1
                compare(port.text,"7911")
                compare(param.text,"")
                port.text="7912";param.text="本机测试"
                verify(!field("roomLocation"))
                verify(!field("serverAddress").visible)
                compare(field("roomMode").labels.length,3)
                tabs.currentIndex=0
                compare(param.text,"入房参数")
                compare(port.text,"9876")
                tabs.currentIndex=1
                compare(port.text,"7912")
                compare(param.text,"本机测试")
            } finally {
                tabs.currentIndex=0
            }
        }
    }
}
