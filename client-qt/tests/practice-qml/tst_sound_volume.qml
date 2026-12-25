import QtQuick
import QtTest
import "../../qml" as App

Item {
    App.Main { id: ui; width: 1100; height: 760; avatarLookupEnabled: false }
    SignalSpy { id: sounds; target: client; signalName: "uiSoundRequested" }
    TestCase {
        name: "SoundSettings"
        when: windowShown
        function test_soundVolume(){
            client.enableHome()
            const settings=findChild(ui,"appearanceDialog"), previous=client.audio.soundVolume
            const openSettings=()=>{
                mouseClick(findChild(ui,"homeSettings"))
                tryCompare(settings,"opened",true)
            }
            try {
                openSettings()
                const tabs=[0,5,6,4,3,1,2].map(i=>findChild(settings.contentItem,"settingsTab-"+i))
                compare(tabs.map(tab=>tab.text),["外观","显示","音效","辅助功能","卡片显示","数据与资源","关于"])
                for(let i=1;i<tabs.length;++i) verify(tabs[i-1].x+tabs[i-1].width<=tabs[i].x)
                mouseClick(tabs[2])
                const volume=findChild(settings.contentItem,"soundVolume")
                tryVerify(()=>volume.visible && volume.width>300)
                waitForRendering(ui.contentItem)
                mouseClick(volume,1,volume.height/2)
                compare(client.audio.soundVolume,0)
                mouseClick(volume,volume.width-1,volume.height/2)
                compare(client.audio.soundVolume,100)
                mouseDrag(volume,volume.width-8,volume.height/2,8-volume.width/2,0)
                verify(Math.abs(client.audio.soundVolume-50)<=1)
                const chosen=client.audio.soundVolume
                mouseClick(tabs[0])
                tryVerify(()=>!volume.visible)
                mouseClick(tabs[2])
                tryCompare(volume,"value",chosen)
                settings.close()
                tryCompare(settings,"visible",false)
                openSettings()
                mouseClick(tabs[2])
                tryCompare(volume,"value",chosen)
            } finally {
                client.audio.soundVolume=previous
                settings.close()
                tryCompare(settings,"visible",false)
            }
        }
        function test_soundPreview(){
            client.enableHome()
            const settings=findChild(ui,"appearanceDialog"), previous=client.audio.soundVolume
            try {
                mouseClick(findChild(ui,"homeSettings"))
                tryCompare(settings,"opened",true)
                mouseClick(findChild(settings.contentItem,"settingsTab-6"))
                const icon=findChild(settings.contentItem,"soundVolumeIcon")
                tryVerify(()=>icon.visible)
                verify(icon.enabled && icon.hoverEnabled)
                verify(icon.width>=24 && icon.height>=24)
                // 热区对称包住原 19 像素图标槽位，不移动滑条与文字。
                const slider=findChild(settings.contentItem,"soundVolume")
                fuzzyCompare(icon.x+icon.width/2,9.5,0.01)
                verify(slider.mapToItem(icon.parent,0,0).x>icon.x+icon.width)
                compare(icon.Accessible.name,"试听当前音量")
                if(captureDirectory){waitForRendering(ui.contentItem);grabImage(ui.contentItem).save(captureDirectory+"/sound-preview-idle.png")}
                mouseMove(icon,icon.width/2,icon.height/2)
                tryVerify(()=>icon.hovered)
                wait(420)
                if(captureDirectory){waitForRendering(ui.contentItem);grabImage(ui.contentItem).save(captureDirectory+"/sound-preview-hover.png")}
                // 点击左侧喇叭按当前音量试听按钮音，不改变音量本身。
                client.audio.soundVolume=40
                sounds.clear()
                mouseClick(icon,icon.width/2,icon.height/2)
                tryCompare(sounds,"count",1)
                compare(sounds.signalArguments[0][0],"button")
                compare(client.audio.soundVolume,40)
                // 再次点击可重复试听，音量跟随滑块调整。
                client.audio.soundVolume=80
                mouseClick(icon,icon.width/2,icon.height/2)
                tryCompare(sounds,"count",2)
                compare(sounds.signalArguments[1][0],"button")
                compare(client.audio.soundVolume,80)
                // 其余百分比行没有试听入口，左侧图标保持纯展示。
                const fieldIcon=findChild(settings.contentItem,"fieldTransparencyIcon")
                verify(!!fieldIcon && !fieldIcon.visible)
            } finally {
                client.audio.soundVolume=previous
                settings.close()
                tryCompare(settings,"visible",false)
            }
        }
    }
}
