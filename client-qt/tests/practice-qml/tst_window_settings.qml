import QtQuick
import QtTest
import "../../qml" as App

Item {
    App.Main { id: ui; width: 1280; height: 800; avatarLookupEnabled: false }
    TestCase {
        name: "DisplayModes"
        when: windowShown
        function test_windowAndFullScreen() {
            client.enableHome()
            const dialog = findChild(ui,"appearanceDialog")
            const item = name => findChild(dialog.contentItem,name)
            mouseClick(findChild(ui,"homeSettings"))
            tryCompare(dialog,"opened",true)
            const tab = item("settingsTab-5")
            compare(tab.text,"显示")
            mouseClick(tab)
            const page = item("windowSettings")
            tryCompare(page,"visible",true)
            verify(item("displayWindowed").checked)
            verify(page.presets.length > 0 && page.presets.length <= 5)
            for (const size of page.presets) verify(page.fits(size.w,size.h))
            const size = page.presets[0]
            mouseClick(item("displaySize-0"))
            tryCompare(ui,"width",Math.round(size.w/page.ratio))
            tryCompare(ui,"height",Math.round(size.h/page.ratio))
            tryCompare(item("displaySize-0"),"checked",true)
            mouseClick(item("displayCustom"))
            const apply = item("applyDisplaySize")
            tryCompare(apply,"visible",true)
            item("displayWidth").text = "99999"
            verify(!apply.enabled)
            item("displayWidth").text = String(Math.round(ui.windowDisplay.minimum.width*page.ratio))
            item("displayHeight").text = String(Math.round(ui.windowDisplay.minimum.height*page.ratio))
            verify(apply.enabled)
            mouseClick(apply)
            tryCompare(ui,"width",ui.windowDisplay.minimum.width)
            tryCompare(ui,"height",ui.windowDisplay.minimum.height)
            tryCompare(apply,"visible",false)
            waitForRendering(ui.contentItem)
            verify(dialog.y>=0 && dialog.y+dialog.height<=dialog.parent.height)
            const normal = [ui.width,ui.height]
            mouseClick(item("displayFullScreen"))
            tryCompare(ui,"visibility",Window.FullScreen)
            verify(item("displayFullScreen").checked && !item("displayCustom").visible)
            mouseClick(item("displayWindowed"))
            tryCompare(ui,"visibility",Window.Windowed)
            compare([ui.width,ui.height],normal)
            ui.showMaximized()
            tryCompare(ui,"visibility",Window.Maximized)
            testDriver.pressF11(ui.contentItem)
            tryCompare(ui,"visibility",Window.FullScreen)
            testDriver.pressF11(ui.contentItem)
            tryCompare(ui,"visibility",Window.Maximized)
            verify(dialog.visible)
            dialog.close()
            tryCompare(dialog,"visible",false)
            testDriver.pressF11(ui.contentItem)
            tryCompare(ui,"visibility",Window.FullScreen)
            const power=findChild(ui,"homeExit"), exit=findChild(ui,"exitDialog")
            tryVerify(()=>power.visible && power.enabled)
            waitForRendering(ui.contentItem)
            mouseClick(power)
            tryCompare(exit,"opened",true)
            compare(ui.visibility,Window.FullScreen)
            const back=findChild(exit.contentItem,"exitCancelButton")
            mouseClick(back.parent.children.find(button=>button.text==="退出"))
            tryCompare(ui,"visible",false)
        }
    }
}
