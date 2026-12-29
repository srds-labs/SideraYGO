import QtQuick
import QtTest
import "../../qml" as App

Item {
    App.Main { id: ui; width: 1100; height: 760; avatarLookupEnabled: false }
    Item {
        id: capture
        parent: ui.contentItem
        width: ui.width * ui.screen.devicePixelRatio
        height: ui.height * ui.screen.devicePixelRatio
    }
    TestCase {
        name: "CustomBackground"
        when: windowShown
        function checkFraming(item, name) {
            waitForRendering(item, 200)
            const image = grabImage(capture)
            if (captureDirectory) image.save(captureDirectory + "/" + name + ".png")
            function sample(x) {
                // 首页在居中字标下方取样，避开字标和顶栏渐变。
                const y = item === ui.appearance ? 0.14 : 0.035
                const p = item.mapToItem(ui.contentItem, item.width * x, item.height * y)
                const scale = ui.screen.devicePixelRatio
                return image.pixel(Math.round(p.x * scale), Math.round(p.y * scale))
            }
            const left = sample(0.34), middle = sample(0.55)
            verify(left.r > left.g + 0.4 && middle.g > middle.r + 0.4, name + " " + left + " " + middle)
        }
        function test_cropBackground() {
            client.enableHome()
            const sky = ui.appearance
            const settings = findChild(ui, "appearanceDialog")
            const local = client.assets.cover.replace("textures/cover.jpg", encodeURIComponent("卡背 #1.png"))
            mouseClick(findChild(ui.contentItem, "homeSettings"))
            tryCompare(settings, "opened", true)
            sky.editBackground(local)
            const dialog = findChild(sky, "backgroundCropDialog")
            tryCompare(dialog, "opened", true)
            const control = name => findChild(dialog.contentItem, "backgroundCrop" + name)
            tryCompare(control("Apply"), "enabled", true)
            const area = control("Area")
            fuzzyCompare(area.width / area.height, sky.width / sky.height, 0.003)
            mouseWheel(area, area.width / 2, area.height / 2, 0, 360)
            const zoom = control("Zoom").value
            verify(zoom > 1)
            mouseDrag(area, area.width / 2, area.height / 2, area.width / 4, 0)
            checkFraming(area, "editor")
            verify(!sky.customBackground)
            mouseClick(control("Apply"))
            tryCompare(dialog, "visible", false)
            tryCompare(sky, "customBackground", true)
            const button = findChild(settings.contentItem, "chooseBackground")
            const preview = findChild(settings.contentItem, "backgroundPreview-0")
            tryCompare(preview, "status", Image.Ready)
            checkFraming(preview, "theme")
            mouseClick(button)
            tryCompare(dialog, "opened", true)
            tryCompare(control("Apply"), "enabled", true)
            fuzzyCompare(control("Zoom").value, zoom, 0.001)
            checkFraming(area, "reopened")
            ui.width = 1440
            ui.height = 810
            tryVerify(() => Math.abs(area.width / area.height - 16 / 9) < 0.003)
            checkFraming(area, "wide-editor")
            mouseClick(control("Reset"))
            compare(control("Zoom").value, 1)
            mouseClick(control("Cancel"))
            tryCompare(dialog, "visible", false)
            settings.close()
            tryCompare(settings, "visible", false)
            checkFraming(sky, "wide-home")
            ui.width = 1100
            ui.height = 760
            tryCompare(sky, "width", 1100)
            checkFraming(sky, "home")
            compare(sky.backgroundFile, local)
            sky.chooseBackground("")
            verify(!sky.customBackground)
        }
        function test_cancelReplacement() {
            const sky = ui.appearance
            const settings = findChild(ui, "appearanceDialog")
            const local = client.assets.cover.replace("cover.jpg", "hd.webp")
            sky.chooseBackground(local)
            tryCompare(sky, "customBackground", true)
            sky.configure()
            tryCompare(settings, "opened", true)
            mouseClick(findChild(settings.contentItem, "chooseBackground"))
            const dialog = findChild(sky, "backgroundCropDialog")
            tryCompare(dialog, "opened", true)
            const control = name => findChild(dialog.contentItem, "backgroundCrop" + name)
            tryCompare(control("Apply"), "enabled", true)
            sky.editBackground(local + ".missing")
            tryCompare(control("Error"), "visible", true)
            verify(!control("Apply").enabled)
            mouseClick(control("Cancel"))
            tryCompare(dialog, "visible", false)
            compare(sky.backgroundFile, local)
            verify(sky.customBackground)
            sky.chooseBackground("")
            settings.close()
            tryCompare(settings, "visible", false)
        }
        function test_backgroundSelection() {
            client.enableHome()
            const sky = ui.appearance
            const dialog = findChild(ui, "appearanceDialog")
            function checkDesk(active) {
                compare(findChild(ui.contentItem, "observatory").active, active)
                compare(findChild(ui.contentItem, "homeLadder").inStudy, active)
                compare(findChild(ui.contentItem, "practiceRandomStart").rack, active)
                compare(findChild(ui.contentItem, "homeDeckProjection").fromLens, active)
            }
            checkDesk(true)
            const control = name => findChild(dialog.contentItem, name)
            const field = findChild(sky, "defaultStarfield")
            const photo = findChild(sky, "customWallpaper")
            const local = client.assets.cover.replace("textures/cover.jpg", encodeURIComponent("卡背 #1.png"))
            mouseClick(findChild(ui.contentItem, "homeSettings"))
            tryCompare(dialog, "opened", true)
            verify(dialog.y >= 0 && dialog.y + dialog.height <= dialog.parent.height)
            verify(control("chooseBackground").visible && !control("restoreStarfield").visible)
            const toggle = control("showBackground")
            const slider = control("fieldTransparency")
            const reset = control("resetFieldTransparency")
            const base = findChild(ui.contentItem, "fieldBase")
            const grid = findChild(ui.contentItem, "fieldGrid")
            function checkTransparency(percent) {
                compare(sky.fieldTransparency, percent)
                compare(slider.value, percent)
                fuzzyCompare((1 - base.color.a) * (1 - grid.cellOpacity), percent / 100, 0.003)
            }
            checkTransparency(50)
            verify(!reset.enabled && !control("appearanceReset").enabled)
            mouseClick(slider, 1, slider.height / 2)
            checkTransparency(0)
            verify(reset.enabled && control("appearanceReset").enabled)
            mouseClick(slider, slider.width - 1, slider.height / 2)
            checkTransparency(100)
            mouseClick(reset)
            checkTransparency(50)
            compare(toggle.parent, control("chooseBackground").parent)
            compare(toggle.parent, control("restoreStarfield").parent)
            mouseClick(control("showBackground"))
            verify(!sky.stars)
            checkDesk(false)
            sky.chooseBackground(local)
            tryCompare(photo, "status", Image.Ready)
            verify(sky.stars && !field.visible && control("restoreStarfield").visible)
            checkDesk(false)
            compare(photo.fillMode, Image.PreserveAspectCrop)
            compare(photo.width, sky.width)
            compare(photo.height, sky.height)
            mouseClick(control("themeChoice-2"))
            mouseClick(slider, (slider.width + slider.handle.width) / 4, slider.height / 2)
            checkTransparency(25)
            compare(decodeURIComponent(photo.source.toString()), decodeURIComponent(local))
            mouseClick(control("showBackground"))
            tryCompare(photo, "opacity", 0)
            compare(sky.backgroundFile, local)
            mouseClick(control("showBackground"))
            tryVerify(() => photo.opacity > 0)
            verify(sky.customBackground && !field.visible)
            checkTransparency(25)
            mouseClick(reset)
            checkTransparency(50)
            verify(sky.customBackground && sky.variant === 2)
            verify(toggle.x + toggle.width <= control("restoreStarfield").x)
            if (captureDirectory) {
                wait(250)
                grabImage(ui.contentItem).save(captureDirectory + "/custom-background.png")
            }
            mouseClick(control("restoreStarfield"))
            verify(field.visible && sky.stars && !sky.backgroundFile)
            compare(sky.variant, 2)
            sky.chooseBackground(local + ".missing")
            mouseClick(slider, (slider.width + slider.handle.width) / 4, slider.height / 2)
            tryCompare(photo, "status", Image.Error)
            verify(field.visible && !sky.customBackground)
            mouseClick(control("appearanceReset"))
            checkTransparency(50)
            compare(sky.backgroundFile, "")
            compare(sky.variant, 0)
            verify(!control("appearanceReset").enabled)
            dialog.close()
            tryCompare(dialog, "visible", false)
            checkDesk(true)
        }
    }
}
