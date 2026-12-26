import QtQuick
import QtTest
import "../../qml" as App
import "../../qml/Theme.js" as Theme

Item {
    App.Main { id: ui; width: 1440; height: 940; avatarLookupEnabled: false }
    SignalSpy { id: installs; target: ui; signalName: "installResources" }
    SignalSpy { id: switches; target: client; signalName: "catalogChanged" }
    QtObject {
        id: updater
        property string phase: ""
        property int build: 3
        property string notes: ""
        property string mirror: ""
        function pause() { phase = "pausing" }
        property string installedNotes: ""
        property bool fullInstaller: false
        property int updateStep: 0
        property real receivedBytes: 0
        property real totalBytes: 0
        property bool enabled: true
        property string checkResult: ""
        property int checks: 0
        function checkNow() { checks++; checkResult=""; phase="checking" }
        property int downloads: 0
        property int restarts: 0
        function dismiss() { phase = "" }
        function install() {
            downloads++
            updateStep = 0
            receivedBytes = totalBytes = 0
            phase = "installing"
        }
        function restart() { restarts++; phase = "" }
    }
    TestCase {
        name: "ResourcePrompt"
        when: windowShown
        function test_autoInstallerWhileBusy() {
            client.enableHome()
            const dialog = findChild(ui,"clientUpdateNotice")
            const initial = updater.restarts
            ui.clientUpdater=updater
            try {
                updater.phase="installing"
                updater.receivedBytes=24800000
                updater.totalBytes=40000000
                tryCompare(dialog,"opened",true)
                verify(!findChild(ui,"homeExit").enabled)
                wait(200)
                if (captureDirectory) grabImage(ui.contentItem).save(captureDirectory+"/component.png")
                updater.fullInstaller=true
                updater.receivedBytes=12000000
                updater.totalBytes=46612389
                tryCompare(dialog,"title","正在使用完整安装包更新")
                compare(findChild(dialog.contentItem,"clientUpdatePercent").text,"25%")
                wait(200)
                if (captureDirectory) grabImage(ui.contentItem).save(captureDirectory+"/automatic.png")
                verify(testDriver.startFastReplayFixture())
                updater.phase="ready"
                wait(120)
                compare(updater.restarts,initial)
                client.session.leave()
                tryCompare(updater,"restarts",initial+1)
                tryCompare(dialog,"visible",false)
            } finally {
                updater.fullInstaller=false
                updater.phase=""
                updater.restarts=initial
                updater.receivedBytes=updater.totalBytes=0
                ui.clientUpdater=null
            }
        }
        function test_manualClientUpdate() {
            client.enableHome()
            ui.clientUpdater=updater
            const settings=findChild(ui,"appearanceDialog")
            try {
                ui.appearance.configure()
                tryCompare(settings,"opened",true)
                mouseClick(findChild(settings.contentItem,"settingsTab-2"))
                const check=findChild(settings.contentItem,"settingsCheckUpdate")
                tryCompare(check,"visible",true)
                waitForRendering(ui.contentItem)
                compare(check.text,"检查更新")
                mouseClick(check)
                compare(updater.phase,"checking")
                verify(!check.enabled)
                updater.checkResult="error";updater.phase=""
                compare(check.text,"检查失败，重试")
                compare(check.labelInk,Qt.color(Theme.error))
                mouseClick(check)
                updater.checkResult="current";updater.phase=""
                compare(check.text,"已是最新")
                verify(!Qt.colorEqual(check.labelInk,Theme.error))
                mouseClick(check)
                updater.phase="available"
                compare(check.text,"查看更新")
                const downloads=updater.downloads
                mouseClick(check)
                tryCompare(findChild(ui,"clientUpdateNotice"),"visible",true)
                compare(updater.downloads,downloads)
                updater.dismiss()
                const library=findChild(ui,"replayLibrary")
                library.open()
                tryCompare(library,"opened",true)
                const failure=findChild(ui,"replayFailure")
                failure.show("attempt to call a nil value (method 'IsCardType')","")
                tryCompare(failure,"opened",true)
                const retry=findChild(failure.contentItem,"replayCheckUpdate")
                verify(retry.visible)
                mouseClick(retry)
                compare(updater.phase,"checking")
                updater.phase="available"
                mouseClick(retry)
                tryCompare(findChild(ui,"clientUpdateNotice"),"visible",true)
                compare(updater.downloads,downloads)
                compare(updater.checks,4)
            } finally {
                settings.close()
                findChild(ui,"replayLibrary").close()
                updater.phase="";updater.checkResult=""
                ui.clientUpdater=null
            }
        }
        function test_updateNotes() {
            client.enableHome()
            const dialog = findChild(ui, "clientUpdateNotice")
            const list = findChild(dialog.contentItem, "updateNotesList")
            const settings = findChild(ui,"appearanceDialog")
            const history = findChild(ui, "installedLog")
            const downloads = updater.downloads
            ui.clientUpdater = updater
            ui.runningBuild = 2
            try {
                updater.installedNotes = "【已安装】\n• 修复选卡问题。"
                compare(ui.appearance.buildLabel,"Build 2")
                updater.installedNotes = "【Build 1 Fix1】\n• 修复选卡问题。"
                compare(ui.appearance.buildLabel,"Build 1 Fix1  ·  Build 2")
                ui.appearance.configure()
                tryCompare(settings, "opened", true)
                mouseClick(findChild(settings.contentItem, "settingsTab-2"))
                const view = findChild(settings.contentItem, "installedNotesButton")
                tryCompare(view, "visible", true)
                waitForRendering(ui.contentItem)
                mouseClick(view)
                tryCompare(history, "opened", true)
                compare(findChild(history.contentItem, "updateNotesList").notes, updater.installedNotes)
                if (captureDirectory) grabImage(ui.contentItem).save(captureDirectory+"/installed.png")
                history.close()
                settings.close()
                tryCompare(settings, "visible", false)
                updater.notes = "【对局】\n" + "• 多选选满后自动确认。\n".repeat(40).trim()
                updater.phase = "available"
                tryCompare(dialog, "opened", true)
                verify(list.visible && list.contentHeight > list.height)
                list.contentY = 100
                updater.notes = "【组卡】\n• 点击卡名检索。"
                tryCompare(list, "contentY", 0)
                tryVerify(() => list.contentHeight <= list.height)
                updater.notes = ""
                verify(!list.visible)
                mouseClick(findChild(dialog.contentItem, "deferClientUpdate"))
                tryCompare(dialog, "visible", false)
                compare(updater.downloads, downloads)
            } finally {
                history.close()
                settings.close()
                updater.phase = updater.notes = updater.installedNotes = ""
                ui.runningBuild = 0
                ui.clientUpdater = null
            }
        }
        function test_manualFallbackDuringDownload() {
            client.enableHome()
            const dialog = findChild(ui, "clientUpdateNotice")
            const button = name => findChild(dialog.contentItem, name)
            const initial = updater.downloads
            ui.clientUpdater = updater
            try {
                updater.phase = "available"
                tryCompare(dialog,"opened",true)
                mouseClick(button("installClientUpdate"))
                updater.totalBytes = 40000000
                updater.receivedBytes = 24800000
                const progress = button("clientUpdateProgress")
                progress.speed = 56000
                verify(button("clientUpdateSpeed").text.includes("56 KB/s"))
                verify(button("clientUpdateSpeed").text.includes("分钟"))
                if (captureDirectory) {
                    wait(200)
                    grabImage(ui.contentItem).save(captureDirectory+"/downloading.png")
                }
                mouseClick(button("manualClientUpdate"))
                compare(updater.phase, "pausing")
                verify(!button("githubInstaller").visible)
                updater.phase = "paused"
                tryCompare(button("githubInstaller"), "visible", true)
                verify(!button("giteeInstaller").visible)
                updater.mirror = "demo/SideraYGO"
                verify(button("giteeInstaller").visible)
                compare(button("clientUpdatePercent").text, "62%")
                verify(!button("clientUpdateSpeed").visible)
                compare(button("installClientUpdate").text,"继续下载")
                if (captureDirectory) {
                    wait(200)
                    grabImage(ui.contentItem).save(captureDirectory+"/manual.png")
                }
                mouseClick(button("installClientUpdate"))
                compare(updater.phase, "installing")
                compare(updater.downloads, initial+2)
                updater.updateStep = 1
                verify(!button("manualClientUpdate").visible)
                updater.phase = "failed"
                mouseClick(button("manualClientUpdate"))
                verify(button("githubInstaller").visible)
                mouseClick(button("deferClientUpdate"))
                tryCompare(dialog, "visible", false)
            } finally {
                updater.mirror = updater.phase = ""
                updater.updateStep = updater.receivedBytes = updater.totalBytes = 0
                updater.downloads = initial
                ui.clientUpdater = null
            }
        }
        function test_clientUpdateWithConsent() {
            client.enableHome()
            ui.clientUpdater = updater
            const dialog = findChild(ui,"clientUpdateNotice")
            const confirm = findChild(dialog.contentItem,"installClientUpdate")
            const later = findChild(dialog.contentItem,"deferClientUpdate")
            const resources = findChild(ui,"resourceNotice")
            const editor = findChild(ui,"deckEditorDialog")
            try {
                updater.phase = "checking"
                verify(!dialog.visible)
                editor.open()
                updater.phase = "available"
                ui.resourcePhase = "available"
                verify(!dialog.visible)
                editor.close()
                tryCompare(dialog,"opened",true)
                verify(!resources.visible)
                if (captureDirectory) grabImage(ui.contentItem).save(captureDirectory+"/client-update.png")
                mouseClick(later)
                compare(updater.downloads,0)
                tryCompare(resources,"opened",true)
                ui.resourcePhase = ""
                tryCompare(resources,"visible",false)
                updater.phase = "available"
                tryCompare(dialog,"opened",true)
                mouseClick(confirm)
                compare(updater.downloads,1)
                verify(!confirm.visible && !later.visible)
                const progress = findChild(dialog.contentItem,"clientUpdateProgress")
                const percent = findChild(dialog.contentItem,"clientUpdatePercent")
                const status = findChild(dialog.contentItem,"clientUpdateStatus")
                verify(progress.visible && !percent.visible)
                updater.totalBytes = 40000000
                updater.receivedBytes = 24800000
                compare(percent.text,"62%")
                compare(status.text,"24.8 / 40.0 MB")
                verify(percent.visible)
                for (let step = 1; step <= 3; ++step) {
                    updater.updateStep = step
                    compare(progress.step,step)
                    verify(!percent.visible)
                    verify(status.text.includes(["","校验","启动","应用"][step]))
                }
                updater.phase = "failed"
                verify(!progress.visible)
                compare(confirm.text,"重试")
                compare(updater.restarts,0)
                mouseClick(confirm)
                compare(updater.downloads,2)
                compare(progress.step,0)
                verify(!percent.visible)
                verify(testDriver.startFastReplayFixture())
                updater.phase = "ready"
                wait(150)
                compare(updater.restarts,0)
                client.session.leave()
                tryCompare(updater,"restarts",1)
                tryCompare(dialog,"visible",false)
            } finally {
                ui.resourcePhase = ""
                ui.clientUpdater = null
            }
        }
        function test_engineSwitchAfterReplay() {
            client.enableHome()
            verify(testDriver.startFastReplayFixture())
            const initial=testDriver.enginePath()
            const updated=testDriver.stageEngineUpdate()
            verify(updated && updated!==initial)
            tryCompare(client.engine,"engineUpdateReady",true)
            const dialog=findChild(ui,"resourceNotice")
            verify(!dialog.visible)
            verify(!client.engine.applyEngineUpdate())
            compare(testDriver.enginePath(),initial)
            client.session.leave()
            tryCompare(dialog,"opened",true)
            const install=findChild(dialog.contentItem,"installResourceUpdate")
            compare(install.text,"立即生效")
            if(captureDirectory) grabImage(ui.contentItem).save(captureDirectory+"/engine-ready.png")
            ui.resourceItems=["正式版卡库  1.036.2"]
            ui.resourcePhase="available"
            tryCompare(install,"text","下载并安装")
            wait(120)
            if(captureDirectory) grabImage(ui.contentItem).save(captureDirectory+"/engine-and-resources.png")
            ui.resourcePhase=""
            tryCompare(install,"text","立即生效")
            compare(testDriver.enginePath(),initial)
            mouseClick(install)
            tryCompare(client.engine,"engineUpdateReady",false)
            tryCompare(dialog,"visible",false)
            compare(testDriver.enginePath(),updated)
            compare(installs.count,0)
        }
        function test_waitForEditorAndReplay() {
            client.enableHome()
            const editor = findChild(ui,"deckEditorDialog")
            editor.open()
            verify(testDriver.queueResourceFixture())
            switches.clear()
            ui.resourcePhase = "pending"
            wait(100)
            compare(switches.count,0)
            editor.close()
            tryCompare(ui,"resourcePhase","")
            compare(switches.count,1)
            tryCompare(findChild(ui,"resourceNotice"),"visible",false)
            verify(testDriver.startFastReplayFixture())
            verify(testDriver.queueResourceFixture())
            ui.resourcePhase = "pending"
            wait(100)
            compare(switches.count,1)
            verify(!client.applyResourceUpdate())
            client.session.leave()
            tryCompare(ui,"resourcePhase","")
            compare(switches.count,2)
            verify(!findChild(ui,"resourceNotice").visible)
        }
        function test_promptAndProgress() {
            client.enableHome()
            const dialog = findChild(ui,"resourceNotice")
            verify(dialog)
            ui.startupAnimation = true
            const movie = findChild(ui,"startupLogo")
            const homeLogo = findChild(ui,"homeLogo")
            tryCompare(movie,"status",Image.Ready)
            ui.resourceItems = ["超先行卡包  30.10"]
            ui.resourcePhase = "available"
            tryVerify(() => movie.currentFrame > 0)
            verify(!dialog.visible)
            verify(!homeLogo.visible)
            const moving = findChild(ui,"startupWordmark")
            tryVerify(() => moving.parent.travel > 0.1)
            verify(homeLogo.parent.visible)
            verify(!homeLogo.visible && !dialog.visible)
            tryCompare(ui,"startupAnimation",false,5000)
            verify(homeLogo.visible)
            tryCompare(dialog,"opened",true)
            if (captureDirectory) grabImage(ui.contentItem).save(captureDirectory+"/resource-available.png")
            const later = findChild(dialog.contentItem,"dismissResourceUpdate")
            const install = findChild(dialog.contentItem,"installResourceUpdate")
            mouseClick(later)
            tryCompare(dialog,"visible",false)
            compare(installs.count,0)
            ui.resourcePhase = "available"
            tryCompare(dialog,"opened",true)
            mouseClick(install)
            compare(installs.count,1)
            ui.resourceStatus = "正在下载超先行卡包  8.7 / 19.1 MB"
            ui.resourceProgress = 0.455
            wait(200)
            if (captureDirectory) grabImage(ui.contentItem).save(captureDirectory+"/resource-progress.png")
            verify(!install.visible)
            mouseClick(later)
            tryCompare(dialog,"visible",false)
            compare(ui.updateState,"installing")
            ui.appearance.configureResources()
            const progress=findChild(ui,"settingsResourceProgress")
            tryVerify(()=>progress.visible && progress.text.includes("46%"))
            compare(installs.count,1)
            if(captureDirectory){wait(180);grabImage(ui.contentItem).save(captureDirectory+"/resource-settings.png")}
            ui.appearance.closeSettings()
            ui.resourcePhase = "failed"
            tryCompare(dialog,"opened",true)
            mouseClick(install)
            compare(installs.count,2)
            verify(testDriver.queueResourceFixture())
            switches.clear()
            ui.resourcePhase = "pending"
            tryCompare(ui,"resourcePhase","")
            compare(switches.count,1)
            tryCompare(dialog,"visible",false)
        }
    }
}
