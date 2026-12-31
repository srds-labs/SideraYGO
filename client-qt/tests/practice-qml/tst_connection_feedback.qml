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
        function editRoom(dialog,i) {
            const list=findChild(dialog.contentItem,"roomList")
            tryVerify(()=>!!list.itemAtIndex(i))
            const row=list.itemAtIndex(i)
            mouseClick(row,row.width-14,row.height/2)
            verify(findChild(row,"roomRow"+i).checked)
            const bookmark=findChild(dialog.contentItem,"bookmarkRoom")
            compare(bookmark.symbol,"star-filled")
            mouseClick(bookmark)
            const editor=findChild(findChild(dialog.contentItem,"roomDirectory"),"roomBookmarkEditor")
            tryCompare(editor,"opened",true)
            compare(findChild(editor.contentItem,"roomBookmarkName").text,row.dataRow.name)
        }
        function test_roomRowHover() {
            ui.requestActivate()
            const dialog=findChild(ui,"connectionDialog")
            dialog.open();tryCompare(dialog,"opened",true)
            const field=name=>findChild(dialog.contentItem,name)
            const list=field("roomList"),search=field("roomSearch")
            tryCompare(list,"count",6)
            const row=list.itemAtIndex(1),button=findChild(row,"roomRow1")
            const highlight=findChild(row,"roomHighlight1")
            mouseClick(button)
            mouseMove(search,10,10)
            verify(button.checked && highlight.color.a>0)
            compare(highlight.width,row.width)
            compare(highlight.height,row.height)
            const selected=highlight.color.toString()
            mouseMove(row,row.width-14,row.height/2)
            tryCompare(button,"hovered",true)
            compare(highlight.color.toString(),selected)
            const other=list.itemAtIndex(2),hover=findChild(other,"roomHighlight2")
            mouseMove(other,other.width-14,other.height/2)
            tryCompare(findChild(other,"roomRow2"),"hovered",true)
            verify(hover.color.a>0 && hover.color.toString()!==selected)
            compare(hover.width,other.width)
            compare(field("roomParameter").text,"M,NC")
            const editor=findChild(field("roomDirectory"),"roomBookmarkEditor")
            mouseClick(other,other.width-14,other.height/2)
            verify(!editor.visible && !client.session.active)
            compare(field("roomParameter").text,"AI")
            compare(hover.color.toString(),selected)
            compare(highlight.color.a,0)
            mouseClick(field("bookmarkRoom"))
            tryCompare(editor,"opened",true)
            compare(findChild(editor.contentItem,"roomBookmarkName").text,"AI对局")
            editor.close();tryCompare(editor,"visible",false)
        }
        function test_defaultRoomShortcuts() {
            ui.requestActivate()
            const dialog=findChild(ui,"connectionDialog")
            dialog.open();tryCompare(dialog,"opened",true)
            const field=name=>findChild(dialog.contentItem,name)
            const list=field("roomList"),param=field("roomParameter")
            const expected=[
                ["萌卡超先行服","mygo.superpre.pro","888",""],
                ["不检查卡组","mygo.superpre.pro","888","M,NC"],
                ["AI对局","mygo.superpre.pro","888","AI"],
                ["双打","mygo.superpre.pro","888","T"],
                ["编年史","duels.link","2333",""],
                ["轮抽","2pick.moecube.com","765",""]
            ]
            tryCompare(list,"count",6)
            tryVerify(()=>list.contentHeight<=list.height)
            compare(field("bookmarkRoom").symbol,"star-filled")
            for(const i of [1,0,2,4,3,5]) {
                const button=findChild(list.itemAtIndex(i),"roomRow"+i)
                compare(button.Accessible.name,expected[i][0])
                mouseClick(button)
                if (captureDirectory && i===4) {
                    wait(250)
                    grabImage(ui.contentItem).save(captureDirectory+"/history.png")
                }
                compare(field("serverAddress").text,expected[i][1])
                compare(field("roomPort").text,expected[i][2])
                compare(param.text,expected[i][3])
                verify(button.checked)
                verify(!client.session.active && dialog.opened)
                compare(field("bookmarkRoom").symbol,"star-filled")
                compare(button.width,list.itemAtIndex(i).width)
                verify(field("bookmarkRoom").enabled)
            }
            field("roomSearch").text="M,NC"
            tryCompare(list,"count",2)
            compare(field("bookmarkRoom").symbol,"star-filled")
            mouseClick(findChild(list.itemAtIndex(1),"roomRow1"))
            compare(param.text,"M,NC")
            field("roomSearch").clear()
            tryCompare(list,"count",6)
            verify(findChild(list.itemAtIndex(1),"roomRow1").checked)
            param.text="新房间"
            compare(field("bookmarkRoom").symbol,"star")
            verify(field("bookmarkRoom").enabled)
            compare(client.roomBookmarks().rooms.length,0)
        }
        function test_legacyHistoryPreset() {
            const dialog=findChild(ui,"connectionDialog")
            const field=name=>findChild(dialog.contentItem,name)
            const directory=field("roomDirectory")
            const old={id:"history",name:"编年史",host:"duel.link",port:2333}
            try {
                verify(client.saveRoomPresets([old]))
                verify(client.saveRoomBookmarks([{name:"个人收藏",host:old.host,port:old.port}]))
                dialog.open();tryCompare(dialog,"opened",true)
                const list=field("roomList")
                tryCompare(list,"count",2)
                mouseClick(findChild(list.itemAtIndex(0),"roomRow0"))
                compare(field("serverAddress").text,"duels.link")
                compare(field("roomPort").text,"2333")
                compare(directory.rooms[0].host,old.host)
                for(const change of [{name:"自建服"},{host:"example.org"},{port:2334},{parameter:"T"}]) {
                    const edited=Object.assign({},old,change)
                    verify(client.saveRoomPresets([edited]))
                    directory.reload()
                    compare(directory.presets[0].host,edited.host)
                }
                verify(client.saveRoomPresets([]))
                directory.reload()
                compare(directory.presets.length,0)
                directory.restoreDefaults()
                compare(directory.presets.find(r=>r.id==="history").host,"duels.link")
                verify(!client.session.active)
            } finally {
                client.saveRoomPresets(directory.defaults)
                client.saveRoomBookmarks([])
            }
        }
        function test_manageDefaultRooms() {
            ui.requestActivate()
            const dialog=findChild(ui,"connectionDialog")
            const field=name=>findChild(dialog.contentItem,name)
            const directory=field("roomDirectory"),list=field("roomList")
            const editor=findChild(directory,"roomBookmarkEditor")
            const input=name=>findChild(editor.contentItem,name)
            const custom={host:"mygo.superpre.pro",port:888,name:"个人练习",parameter:"T#本机"}
            const open=()=>{dialog.open();tryCompare(dialog,"opened",true)}
            const reopen=()=>{dialog.close();tryCompare(dialog,"visible",false);open()}
            const edit=i=>editRoom(dialog,i)
            const remove=()=>{
                mouseClick(input("removeRoomBookmark"))
                tryCompare(editor,"visible",false)
            }
            try {
                verify(client.saveRoomBookmarks([custom]))
                open()
                tryCompare(list,"count",7)
                mouseClick(findChild(list.itemAtIndex(3),"roomRow3"))
                mouseClick(field("bookmarkRoom"))
                tryCompare(editor,"opened",true)
                compare(input("roomBookmarkName").text,"双打")
                remove()
                compare(field("roomParameter").text,"")
                reopen()
                tryCompare(list,"count",6)
                verify(!list.model.some(r=>r.parameter==="T"))
                verify(list.model.some(r=>r.parameter==="AI"))
                edit(2)
                input("roomBookmarkName").text="练习 AI"
                mouseClick(input("saveRoomBookmark"));tryCompare(editor,"visible",false)
                edit(0)
                compare(editor.linked.length,1)
                verify(input("linkedRoomNotice").visible)
                verify(input("linkedRoomNotice").text.includes("不检查卡组"))
                remove()
                reopen()
                tryCompare(list,"count",4)
                verify(!list.model.some(r=>r.name==="萌卡超先行服" || r.parameter==="M,NC"))
                verify(list.model.some(r=>r.name==="练习 AI"))
                verify(list.model.some(r=>r.parameter===custom.parameter))
                compare(client.roomBookmarks().rooms.length,1)
                mouseClick(field("restoreDefaultRooms"))
                tryCompare(list,"count",7)
                verify(!field("restoreDefaultRooms").visible)
                verify(list.model.some(r=>r.name==="练习 AI"))
                compare(client.roomBookmarks().rooms[0].parameter,custom.parameter)
                verify(!client.session.active)
                verify(client.saveRoomBookmarks([]))
                verify(client.saveRoomPresets([directory.defaults[5]]))
                reopen()
                tryCompare(list,"count",1)
                mouseClick(findChild(list.itemAtIndex(0),"roomRow0"))
                edit(0);remove();reopen()
                tryCompare(list,"count",0)
                compare(field("serverAddress").text,"")
                compare(field("roomPort").text,"")
                mouseClick(field("restoreDefaultRooms"))
                tryCompare(list,"count",6)
                compare(field("serverAddress").text,"mygo.superpre.pro")
                compare(field("roomPort").text,"888")
            } finally {
                editor.close()
                client.saveRoomPresets(directory.defaults)
                client.saveRoomBookmarks([])
            }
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
                compare(field("bookmarkRoom").symbol,"star-filled")
                param.text=sample
                compare(field("bookmarkRoom").symbol,"star")
                mouseClick(field("bookmarkRoom"));tryCompare(editor,"opened",true)
                input("roomBookmarkName").text="周五双打"
                verify(!input("rememberRoomParameter"))
                verify(input("savedRoomParameter").visible)
                compare(input("savedRoomParameter").text,sample)
                mouseClick(input("saveRoomBookmark"));tryCompare(editor,"visible",false)
                verify(testDriver.roomParametersProtected(sample))
                compare(field("bookmarkRoom").symbol,"star-filled")
                mouseClick(field("bookmarkRoom"));tryCompare(editor,"opened",true)
                compare(input("roomBookmarkName").text,"周五双打")
                editor.close();tryCompare(editor,"visible",false)
                dialog.close();tryCompare(dialog,"visible",false)
                dialog.open();tryCompare(dialog,"opened",true)
                tryCompare(list,"count",7)
                compare(directory.rooms[0].parameter,sample)
                if(captureDirectory)grabImage(ui.contentItem).save(captureDirectory+"/saved-rooms.png")
                mouseClick(field("savedParameterVisibility"));verify(directory.concealed)
                mouseClick(field("savedParameterVisibility"));verify(!directory.concealed)
                mouseClick(findChild(list.itemAtIndex(4),"roomRow4"))
                compare(param.text,sample)
                verify(findChild(list.itemAtIndex(4),"roomRow4").checked)
                verify(!findChild(list.itemAtIndex(0),"roomRow0").checked)
                verify(!client.session.active)
                param.text="old"
                compare(field("bookmarkRoom").symbol,"star")
                mouseClick(findChild(list.itemAtIndex(0),"roomRow0"))
                tryCompare(param,"activeFocus",true);compare(param.text,"");verify(!client.session.active)
                editRoom(dialog,4)
                input("savedRoomParameter").clear()
                mouseClick(input("saveRoomBookmark"));tryCompare(editor,"visible",false)
                verify(!client.roomBookmarks().rooms[0].parameter)
                mouseClick(findChild(list.itemAtIndex(4),"roomRow4"))
                verify(findChild(list.itemAtIndex(4),"roomRow4").checked)
                compare(param.text,"")
                compare(field("bookmarkRoom").symbol,"star-filled")
                mouseClick(findChild(list.itemAtIndex(0),"roomRow0"))
                verify(findChild(list.itemAtIndex(0),"roomRow0").checked)
                verify(!findChild(list.itemAtIndex(4),"roomRow4").checked)
                verify(!client.session.active)
                field("roomSearch").text="周五"
                tryCompare(list,"count",2)
                field("roomSearch").text="找不到"
                tryCompare(list,"count",0)
                field("roomSearch").clear();tryCompare(list,"count",7)
                editRoom(dialog,4)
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
