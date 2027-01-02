import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import QtCore
import "Theme.js" as Theme
import "ImageCrop.js" as Crop

Item {
    id: sky
    required property bool home
    required property bool editing
    property int runningBuild: 0
    readonly property string buildLabel: {
        if (runningBuild <= 0) return "开发版"
        const fix = /^【(Build [0-9]+ Fix[0-9]+)】/.exec(clientUpdater?.installedNotes || "")
        return (fix ? fix[1] + "  ·  " : "") + "Build " + runningBuild
    }
    property var clientUpdater: null
    required property bool canReviewClientUpdate
    property int variant: 0
    property bool stars: true
    property string backgroundKey: ""
    readonly property var backgroundView: Crop.parse(backgroundKey)
    readonly property string backgroundFile: backgroundView.path
    readonly property real backgroundAspect: width > 0 && height > 0 ? width / height : 16 / 9
    readonly property real backgroundOpacity: editing ? 0.31 : (home ? 0.94 : 0.44) * (variant === 0 ? 1 : 0.64)
    property int fieldTransparency: Theme.defaultFieldTransparency
    property int sidebarTransparency: Theme.defaultSidebarTransparency
    readonly property real sidebarOpacity: 1 - sidebarTransparency / 100
    readonly property bool customBackground: wallpaper.status === Image.Ready
    function chooseBackground(file) {
        backgroundKey = file.toString()
        stars = true
    }
    function editBackground(file) { backgroundCrop.edit(file.toString(), backgroundKey) }
    property bool glass: true
    property bool light: true
    property bool showPileCounts: true
    property bool showKnownArt: true
    property bool showImpermanenceColumns: true
    readonly property var styles: [
        {name:"星海", title:"ASTRAL", accent:"#9deafa", panel:"#16223e", tint:"#070e22", studyTint:"#00103b5e"},
        {name:"静夜", title:"NOCTURNE", accent:"#a4e6cb", panel:"#142f34", tint:"#052124", studyTint:"#501a5a4a"},
        {name:"脉冲", title:"PULSAR", accent:"#63ffdf", panel:"#0d2a3a", tint:"#012332", studyTint:"#43087079"},
        {name:"鎏金", title:"AUREUS", accent:"#ffd59a", panel:"#322635", tint:"#211323", studyTint:"#47803429"}
    ]
    readonly property var current: styles[variant] || styles[0]
    readonly property color surface: Qt.alpha(current.panel,glass ? 0.88 : 1)
    readonly property color accent: current.accent
    readonly property alias cardBacks: backs
    property string updateState:""
    property string updateStatus:""
    property real updateProgress:-1
    signal updateRequested()
    signal resourceFolderRequested()
    signal importRequested()
    readonly property bool settingsOpen: settings.visible
    readonly property bool previewingField: settingsOpen && pages.currentIndex === 0
    function configureResources() { pages.currentIndex=1;settings.open() }
    function configure() { pages.currentIndex=0; settings.open() }
    function configureDuel() { pages.currentIndex=4; settings.open() }
    function closeSettings() { settings.close() }

    AnimatedDialog {
        id: installedLog
        parent: Overlay.overlay
        objectName: "installedLog"
        title: "更新日志  ·  " + sky.buildLabel
        width: 548
        modal: true
        focus: true
        contentItem: ColumnLayout {
            spacing: 18
            ReleaseNotes {
                Layout.fillWidth: true
                notes: sky.clientUpdater?.installedNotes ?? ""
            }
            UiButton {
                Layout.alignment: Qt.AlignHCenter
                text: "关闭"
                onClicked: installedLog.close()
            }
        }
    }

    // 只在常规启动时读写外观偏好，界面测试和运行包自检不接触玩家设置。
    Loader {
        id: storage
        active: Qt.application.name === "SideraYGO" && Qt.application.organization === "SRDS"
        sourceComponent: Settings {
            category: "appearance"
            property int theme: 0
            property bool stars: true
            property string backgroundFile: ""
            property int fieldTransparency: Theme.defaultFieldTransparency
            property int sidebarTransparency: Theme.defaultSidebarTransparency
            property bool glass: true
            property bool light: true
            property bool showPileCounts: true
            property bool showKnownArt: true
            property bool showImpermanenceColumns: true
            property string ownMain: "stardust"
            property string ownExtra: "stardust"
            property string opponentMain: "stardust"
            property string opponentExtra: "stardust"
        }
        onLoaded: {
            sky.variant=item.theme;sky.stars=item.stars;sky.glass=item.glass;sky.light=item.light
            sky.backgroundKey=item.backgroundFile
            sky.fieldTransparency=Math.max(0, Math.min(100, item.fieldTransparency))
            sky.sidebarTransparency=Math.max(0, Math.min(100, item.sidebarTransparency))
            sky.showPileCounts=item.showPileCounts;sky.showKnownArt=item.showKnownArt
            sky.showImpermanenceColumns=item.showImpermanenceColumns
            backs.choices=[item.ownMain,item.ownExtra,item.opponentMain,item.opponentExtra]
        }
    }
    Rectangle {anchors.fill:parent;color:sky.current.tint}
    CroppedImage {
        id: wallpaper
        objectName: "customWallpaper"
        anchors.fill: parent
        source: sky.backgroundFile.startsWith("file:") ? sky.backgroundFile : ""
        view: sky.backgroundView
        opacity: field.opacity
    }
    Image {
        id: field
        objectName: "defaultStarfield"
        visible: !sky.customBackground
        anchors.fill:parent;source:"art/astral.jpg";fillMode:Image.PreserveAspectCrop
        opacity: sky.stars ? sky.backgroundOpacity : 0
        Behavior on opacity {NumberAnimation {duration:220}}
        // 坐标取自原图的亮星，随居中裁切一起缩放。
        readonly property real unit: Math.max(width / 1600, height / 960)
        Repeater {
            model: sky.home && sky.stars && !sky.customBackground ? [
                [298,257], [1486,354], [46,684], [890,209], [1333,601], [57,402],
                [1149,144], [364,618], [1524,552], [454,152], [1088,324], [243,354]
            ] : []
            delegate: Canvas {
                required property var modelData
                required property int index
                objectName: "homeTwinkle-" + index
                visible: !sky.editing
                width: 48; height: 48
                x: field.width / 2 + (modelData[0] + 0.5 - 800) * field.unit - width / 2
                y: field.height / 2 + (modelData[1] + 0.5 - 480) * field.unit - height / 2
                scale: field.unit * 1.08
                opacity: 0
                // 光晕只绘制一次，闪烁只调整透明度。
                onPaint: {
                    const ctx = getContext("2d")
                    const glow = ctx.createRadialGradient(24,24,0,24,24,24)
                    glow.addColorStop(0, "#effaff")
                    glow.addColorStop(0.22, "#7582caff")
                    glow.addColorStop(1, "#0082caff")
                    ctx.fillStyle = glow
                    ctx.fillRect(0,0,48,48)
                    ctx.fillStyle = "#e2faff"
                    ctx.beginPath()
                    ctx.moveTo(24,7)
                    ctx.bezierCurveTo(25,23,25,23,37,24)
                    ctx.bezierCurveTo(25,25,25,25,24,41)
                    ctx.bezierCurveTo(23,25,23,25,11,24)
                    ctx.bezierCurveTo(23,23,23,23,24,7)
                    ctx.fill()
                }
                SequentialAnimation on opacity {
                    // 组卡期间保留光晕纹理，回到首页从原来的闪烁进度继续。
                    paused: sky.editing
                    loops: Animation.Infinite
                    PauseAnimation { duration: index * 390 }
                    NumberAnimation { to: 0.60; duration: 760 + index % 3 * 130; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 0; duration: 1260 + index % 4 * 110; easing.type: Easing.InOutSine }
                    PauseAnimation { duration: 5100 - index * 330 }
                }
            }
        }
    }
    FileDialog {
        id: backgroundDialog
        title: "选择背景图片"
        nameFilters: ["图片 (*.jpg *.jpeg *.png *.webp)"]
        onAccepted: sky.editBackground(selectedFile)
    }
    ImageCropDialog {
        id: backgroundCrop
        title: "调整背景"
        prefix: "backgroundCrop"
        aspectRatio: sky.backgroundAspect
        maxFrameWidth: Math.min(800, (parent?.width ?? 1100) - 64)
        previewColor: sky.current.tint
        previewOpacity: sky.backgroundOpacity
        onChangeFile: backgroundDialog.open()
        onAccepted: sky.chooseBackground(resultPath())
    }
    component PercentRow: RowLayout {
        id: row
        required property string title
        required property string sliderName
        property string resetName: ""
        property string icon: ""
        property bool previewable: false
        property bool previewing: false
        property string previewName: ""
        signal preview()
        required property int percent
        property int defaultPercent: 100
        property bool canReset: percent !== defaultPercent
        required property color accent
        signal edited(int percent)
        Layout.fillWidth: true
        spacing: 10
        opacity: enabled ? 1 : 0.45
        AbstractButton {
            id: iconButton
            visible: row.icon !== ""
            objectName: row.sliderName + "Icon"
            Accessible.name: row.previewable ? (row.previewName !== "" ? row.previewName : "试听" + row.title) : ""
            Accessible.description: row.previewable ? "按当前音量播放一次按钮音效" : ""
            enabled: row.enabled && row.previewable
            hoverEnabled: true
            implicitWidth: row.previewable ? 26 : 19
            implicitHeight: row.previewable ? 26 : 19
            Layout.preferredWidth: implicitWidth
            Layout.preferredHeight: implicitHeight
            // 试听按钮的圆形热区比原图标略大，用对称负边距保持行内元素位置不变。
            Layout.leftMargin: row.previewable ? -3.5 : 0
            Layout.rightMargin: row.previewable ? -3.5 : 0
            onClicked: row.preview()
            background: Rectangle {
                radius: width / 2
                color: iconButton.pressed ? Qt.alpha(row.accent, 0.26)
                     : iconButton.hovered || iconButton.visualFocus ? Qt.alpha(row.accent, 0.14)
                     : iconButton.down ? Qt.alpha(row.accent, 0.2) : "transparent"
                Behavior on color { ColorAnimation { duration: 90 } }
                ControlIcon {
                    anchors.centerIn: parent
                    width: 19; height: width
                    kind: row.icon
                    ink: iconButton.enabled && (iconButton.hovered || iconButton.visualFocus || iconButton.pressed || row.previewing)
                        ? row.accent : Theme.secondary
                }
            }
            ToolTip.visible: hovered && row.previewable
            ToolTip.delay: 320
            ToolTip.text: row.title + " " + row.percent + "% · 点击试听"
        }
        Label { text: row.title; font.pixelSize: 15; Layout.preferredWidth: row.icon ? implicitWidth : 136 }
        Slider {
            id: slider
            objectName: row.sliderName
            Accessible.name: row.title
            Layout.fillWidth: true; Layout.preferredHeight: 30
            from: 0; to: 100; stepSize: 1; snapMode: Slider.SnapAlways
            padding: 0; hoverEnabled: true
            value: row.percent
            onMoved: row.edited(Math.round(value))
            background: Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: slider.width; height: 3; radius: 1.5
                color: Theme.border
                Rectangle {
                    width: slider.visualPosition * parent.width
                    height: parent.height; radius: parent.radius; color: row.accent
                }
            }
            handle: Rectangle {
                x: slider.visualPosition * (slider.width - width)
                anchors.verticalCenter: parent.verticalCenter
                width: 14; height: 14; radius: 7
                color: slider.hovered || slider.pressed ? Theme.text : row.accent
                border.width: 3; border.color: Qt.tint(row.accent, "#80ffffff")
            }
        }
        Label {
            Layout.preferredWidth: 46; horizontalAlignment: Text.AlignRight
            text: row.percent + "%"; font.pixelSize: 15; font.weight: Font.DemiBold; color: row.accent
        }
        IconAction {
            objectName: row.resetName
            visible: row.resetName !== ""
            symbol: "reset"; text: "恢复" + row.title + "（" + row.defaultPercent + "%）"
            enabled: row.canReset
            onClicked: row.edited(row.defaultPercent)
        }
    }
    component SettingsSwitch: OptionSwitch {
        flush: true
        followTrack: true
        accent: settings.highlight
    }
    component SectionTitle: RowLayout {
        property alias text: label.text
        Layout.fillWidth: true
        spacing: 12
        Label {
            id: label
            font.pixelSize: 17; font.weight: Font.DemiBold; font.letterSpacing: 0.5
            color: "#eef6ff"
        }
        Rectangle {
            implicitHeight: 1
            Layout.fillWidth: true
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#4a8eaac8" }
                GradientStop { position: 0.9; color: "#208eaac8" }
                GradientStop { position: 1; color: "#008eaac8" }
            }
        }
    }
    AnimatedDialog {
        id: settings
        objectName: "appearanceDialog"
        title: sky.home ? "设置" : "对局设置"
        readonly property color highlight: sky.variant === 0 ? "#94e6f6" : sky.accent
        readonly property int railWidth: 186
        focus: true
        parent: Overlay.overlay
        modal: true
        header: null
        padding: 0
        topPadding: 0
        width: 896
        height: Math.max(522, pages.implicitHeight + 52)
        Overlay.modal: Rectangle { color: "#99040b1d" }
        background: Rectangle {
            radius: 12
            border.color: "#567aa9c9"
            gradient: Gradient {
                GradientStop { position: 0; color: "#142842" }
                GradientStop { position: 0.45; color: "#0c1a31" }
                GradientStop { position: 1; color: "#101931" }
            }
            Rectangle {
                x: 1; y: 1; width: settings.railWidth; height: parent.height - 2
                radius: 12
                gradient: Gradient {
                    GradientStop { position: 0; color: "#21405a" }
                    GradientStop { position: 0.52; color: "#142742" }
                    GradientStop { position: 1; color: "#161d3c" }
                }
                Image {
                    x: 1; y: parent.height * 0.6
                    width: parent.width - 2; height: parent.height - y - 10
                    source: field.source; opacity: 0.73
                    fillMode: Image.PreserveAspectCrop
                    horizontalAlignment: Image.AlignRight
                    Rectangle {
                        anchors.fill: parent
                        gradient: Gradient {
                            GradientStop { position: 0; color: "#162943" }
                            GradientStop { position: 0.58; color: "#391a2547" }
                            GradientStop { position: 0.9; color: "#5f161d3c" }
                            GradientStop { position: 1; color: "#161d3c" }
                        }
                    }
                }
            }
            Rectangle {
                x: settings.railWidth; y: 4; width: 1; height: parent.height - 8
                color: Qt.alpha(settings.highlight, 0.13)
            }
            Rectangle {
                x: 16; width: parent.width - 32; height: 1
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: 0.22; color: Qt.alpha(settings.highlight, 0.65) }
                    GradientStop { position: 0.56; color: "#405692dd" }
                    GradientStop { position: 1; color: "transparent" }
                }
            }
        }
        function save() {
            if(!storage.item)return
            storage.item.theme=sky.variant;storage.item.stars=sky.stars
            storage.item.backgroundFile=sky.backgroundKey
            storage.item.fieldTransparency=sky.fieldTransparency
            storage.item.sidebarTransparency=sky.sidebarTransparency
            storage.item.glass=sky.glass;storage.item.light=sky.light
            storage.item.showPileCounts=sky.showPileCounts;storage.item.showKnownArt=sky.showKnownArt
            storage.item.showImpermanenceColumns=sky.showImpermanenceColumns
            storage.item.ownMain=backs.choices[0];storage.item.ownExtra=backs.choices[1]
            storage.item.opponentMain=backs.choices[2];storage.item.opponentExtra=backs.choices[3]
        }
        onAboutToHide: {
            installedLog.close()
            if (backgroundCrop.visible) backgroundCrop.reject()
        }
        onClosed:save()
        contentItem: Item {
            Label {
                x: 28; y: 23
                text: settings.title; color: "#f1f7ff"
                font.pixelSize: 25; font.weight: Font.DemiBold; font.letterSpacing: 1
            }
            ColumnLayout {
                id: navigation
                x: 12; y: 87; width: settings.railWidth - 24; spacing: 5
                property real offset: 0
                function select(button) {
                    if (button.checked) return
                    for (let i = 0; i < tabs.count; ++i) {
                        const old = tabs.itemAt(i)
                        if (old.checked) {
                            offset += old.y - button.y
                            break
                        }
                    }
                    pages.currentIndex = button.page
                    slide.restart()
                    reveal.restart()
                }
                NumberAnimation {
                    id: slide
                    target: navigation; property: "offset"; to: 0
                    duration: 195; easing.type: Easing.InOutCubic
                }
                Repeater {
                    id: tabs
                    model: [
                        { title: "外观", icon: "spark", page: 0 },
                        { title: "显示", icon: "screen", page: 5 },
                        { title: "音效", icon: "speaker", page: 6 },
                        { title: "辅助功能", icon: "filter", page: 4 },
                        { title: "卡片显示", icon: "search", page: 3 },
                        { title: "数据与资源", icon: "folder", page: 1, homeOnly: true },
                        { title: "关于", icon: "info", page: 2, homeOnly: true }
                    ]
                    delegate: AbstractButton {
                        id: section
                        required property var modelData
                        readonly property int page: modelData.page
                        readonly property color ink: checked ? settings.highlight : hovered || visualFocus ? "white" : "#c2cee5"
                        objectName: "settingsTab-" + page
                        Layout.fillWidth: true
                        implicitHeight: 48
                        visible: sky.home || !modelData.homeOnly
                        text: modelData.title
                        hoverEnabled: true
                        checked: pages.currentIndex === page
                        Accessible.checkable: true
                        onClicked: navigation.select(section)
                        background: Rectangle {
                            radius: 10
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: Qt.alpha(settings.highlight, section.checked ? 0.18 : section.hovered ? 0.1 : 0) }
                                GradientStop { position: 1; color: Qt.alpha(settings.highlight, section.checked ? 0.035 : section.hovered ? 0.025 : 0) }
                            }
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: section.checked
                                transform: Translate { y: navigation.offset }
                                width: 3; height: 18; radius: 1.5; color: section.ink
                            }
                        }
                        contentItem: Item {
                            Row {
                                x: 18; anchors.verticalCenter: parent.verticalCenter; spacing: 13
                                ControlIcon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 19; height: width; kind: section.modelData.icon; ink: section.ink
                                }
                                Label {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: section.text; color: section.ink
                                    font.pixelSize: 16; font.weight: section.checked ? Font.DemiBold : Font.Normal
                                }
                            }
                        }
                    }
                }
            }
            IconAction {
                objectName: "settingsClose"
                anchors.right: parent.right; anchors.rightMargin: 13; y: 21
                symbol: "close"; text: "关闭"; iconSize: 17; idleInk: "#c2d4ea"
                onClicked: settings.close()
            }
            StackLayout {
                id: pages
                property real entry: 1
                transform: Translate { x: 12 * (1 - pages.entry) }
                opacity: 0.7 + 0.3 * entry
                NumberAnimation {
                    id: reveal
                    target: pages; property: "entry"; from: 0; to: 1
                    duration: 300; easing.type: Easing.OutCubic
                }
                x: settings.railWidth + 30; y: 26
                width: parent.width - x - 30; height: parent.height - 52
                ColumnLayout {
                    spacing: 14
                    SectionTitle { text: "主题配色"; Layout.preferredHeight: 26; Layout.rightMargin: 34 }
                    RowLayout {
                        Layout.fillWidth:true;spacing:10
                        Repeater {
                            model:sky.styles
                            delegate:AbstractButton {
                                id:choice
                                required property var modelData
                                required property int index
                                objectName:"themeChoice-"+index
                                Layout.fillWidth:true;Layout.preferredWidth:1;implicitHeight:98;hoverEnabled:true
                                checked:choice.index===sky.variant
                                Accessible.name:modelData.name
                                Accessible.checkable:true
                                onClicked:sky.variant=index
                                background:Rectangle {
                                    radius: 9; color: choice.modelData.tint
                                    border.color: choice.hovered || choice.checked ? settings.highlight : "#386b89af"
                                    CroppedImage {
                                        objectName: "backgroundPreview-" + choice.index
                                        anchors.centerIn: parent
                                        width: sky.customBackground ? Math.min(parent.width - 10, (parent.height - 10) * sky.backgroundAspect) : parent.width - 10
                                        height: sky.customBackground ? width / sky.backgroundAspect : parent.height - 10
                                        source: sky.customBackground ? wallpaper.source : "art/observatory/reading.webp"
                                        view: sky.customBackground ? sky.backgroundView : null
                                        opacity: sky.stars ? 0.94 : 0
                                        Rectangle {
                                            anchors.fill: parent
                                            color: choice.modelData.studyTint
                                        }
                                    }
                                    Rectangle {
                                        anchors.fill:parent;anchors.margins:5
                                        gradient: Gradient {
                                            GradientStop {position:0;color:"transparent"}
                                            GradientStop {position:0.32;color:"transparent"}
                                            GradientStop {position:0.82;color:choice.modelData.panel}
                                        }
                                    }
                                    Row {
                                        x:14; y:parent.height-height-14; spacing:7
                                        Rectangle { width: 12; height: width; radius: 6; color: choice.modelData.accent; anchors.verticalCenter: parent.verticalCenter }
                                        Label { text: choice.modelData.name; font.pixelSize:15; font.bold:true; color: Theme.text }
                                    }
                                    ControlIcon {
                                        anchors.right:parent.right;anchors.rightMargin:13;anchors.bottom:parent.bottom;anchors.bottomMargin:15
                                        kind:"confirm";ink:settings.highlight;visible:choice.checked;width:18;height:width
                                    }
                                }
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        SettingsSwitch {
                            objectName: "showBackground"
                            Layout.fillWidth: false; Layout.preferredWidth: 136
                            leftPadding: 0
                            text: "显示背景"
                            checked: sky.stars
                            onToggled: sky.stars = checked
                        }
                        Label {
                            Layout.fillWidth: true; Layout.minimumWidth: 0
                            color: Theme.secondary; font.pixelSize: 13
                            textFormat: Text.PlainText; elide: Text.ElideMiddle
                            text: !sky.backgroundFile ? "默认星空"
                                : wallpaper.status === Image.Loading ? "正在加载…"
                                : sky.customBackground ? decodeURIComponent(sky.backgroundFile.split("/").pop())
                                : "图片不可用，已使用默认星空"
                        }
                        IconAction {
                            objectName: "restoreStarfield"
                            visible: !!sky.backgroundFile
                            symbol: "reset"; caption: true; text: "恢复星空"
                            onClicked: sky.chooseBackground("")
                        }
                        IconAction {
                            objectName: "chooseBackground"
                            symbol: "import"; caption: true; text: "自定义背景"
                            onClicked: sky.customBackground ? sky.editBackground(sky.backgroundFile) : backgroundDialog.open()
                        }
                    }
                    PercentRow {
                        title: "对局场地透明度"; accent: settings.highlight
                        sliderName: "fieldTransparency"; resetName: "resetFieldTransparency"
                        percent: sky.fieldTransparency; defaultPercent: Theme.defaultFieldTransparency
                        onEdited: percent => sky.fieldTransparency = percent
                    }
                    PercentRow {
                        title: "侧栏透明度"; accent: settings.highlight
                        sliderName: "sidebarTransparency"; resetName: "resetSidebarTransparency"
                        percent: sky.sidebarTransparency; defaultPercent: Theme.defaultSidebarTransparency
                        // 旧版可关闭面板透明。保留原值和外观，主动调节或复位时才重新启用。
                        canReset: !sky.glass || percent !== defaultPercent
                        onEdited: percent => {
                            sky.sidebarTransparency = percent
                            sky.glass = true
                        }
                    }
                    CardBackPicker { id: backs; Layout.fillWidth: true; accent: settings.highlight }
                    Item { Layout.fillHeight: true }
                }
                ColumnLayout {
                    objectName: "settingsData"
                    spacing: 14
                    RowLayout {
                        Layout.rightMargin: 34
                        Label { text: "本地数据"; font.pixelSize: 16; font.bold: true }
                        Item { Layout.fillWidth: true }
                        IconAction {
                            objectName: "importYgoPro"; symbol: "import"; caption: true
                            visible: client.legacyImport.available
                            enabled: !client.session.active && !client.engine.busy && !client.mycard.busy && !client.mycard.matching
                            text: "从其他客户端导入"
                            onClicked: { settings.close(); sky.importRequested() }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Repeater {
                            model: ["卡组目录", "录像目录", "本地数据目录"]
                            delegate: IconAction {
                                required property string modelData
                                required property int index
                                symbol: "folder"; caption: true; text: modelData; Layout.fillWidth: true
                                onClicked: Qt.openUrlExternally([client.deckDirectory,client.replayDirectory,client.playerDirectory][index])
                            }
                        }
                    }
                    SettingsSwitch {
                        objectName: "autoSaveReplays"
                        text: "自动保存录像"
                        checked: client.autoSaveReplays
                        onToggled: client.autoSaveReplays=checked
                    }
                    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.border }
                    RowLayout {
                        Label { text: "游戏资源"; font.pixelSize: 16; font.bold: true }
                        Item { Layout.fillWidth: true }
                        Label {
                            objectName:"settingsResourceProgress"
                            Layout.fillWidth:true;Layout.minimumWidth:0;horizontalAlignment:Text.AlignRight
                            elide:Text.ElideRight
                            text:sky.updateState==="installing" ? (sky.updateStatus + (sky.updateProgress<0?"":"  "+Math.round(sky.updateProgress*100)+"%"))
                                : sky.updateState==="pending" ? "回到首页生效"
                                : sky.updateState==="engine" ? "决斗引擎已就绪" : client.cardCount + " 张卡片"
                            color:sky.accent
                        }
                        UiButton {
                            objectName:"settingsInstallResource"
                            visible:sky.updateState==="failed" || sky.updateState==="available" || sky.updateState==="engine"
                            text:sky.updateState==="engine"?"立即生效":sky.updateState==="failed"?"重试更新":"下载并安装"
                            onClicked:sky.updateRequested()
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 12
                        Repeater {
                            model: ["正式版卡库", "超先行卡包"]
                            delegate: Rectangle {
                                id: versionCard
                                required property string modelData
                                required property int index
                                Layout.fillWidth: true; Layout.preferredWidth: 1; implicitHeight: 90
                                radius: 3; color: "#45101f35"
                                Column {
                                    x: 16; width: parent.width - 32; anchors.verticalCenter: parent.verticalCenter; spacing: 7
                                    Label { text: versionCard.modelData; color: Theme.secondary; font.pixelSize: 14 }
                                    Label {
                                        objectName: "resourceVersion-" + versionCard.index
                                        text: (versionCard.index ? client.resourceVersions.superPre : client.resourceVersions.base) || "版本未知"
                                        textFormat: Text.PlainText; color: sky.accent; font.bold: true
                                        font.pixelSize: 17; width: parent.width; elide: Text.ElideMiddle
                                        HoverHandler { id: versionHover }
                                        ToolTip.visible: truncated && versionHover.hovered; ToolTip.text: text
                                    }
                                }
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 12
                        ColumnLayout {
                            Layout.fillWidth: true
                            Label { text: "资源目录"; color: Theme.text; font.bold: true }
                            Label {
                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                text: client.dataRoot; textFormat: Text.PlainText; elide: Text.ElideMiddle
                                color: Theme.secondary; font.pixelSize: 13
                                HoverHandler { id: pathHover }
                                ToolTip.visible: truncated && pathHover.hovered; ToolTip.text: text
                            }
                        }
                        IconAction {
                            objectName: "chooseResourceFolder"; symbol: "swap"; caption: true
                            text: "更换目录"; hint: "选择资源目录"
                            enabled: !client.session.active && !client.engine.busy && !client.mycard.busy
                            onClicked: sky.resourceFolderRequested()
                        }
                    }
                    Item { Layout.fillHeight: true }
                }
                Column {
                    objectName: "settingsAbout"
                    spacing: 14
                    topPadding: Math.max(0,(height-212)/2)
                    Image {
                        anchors.horizontalCenter: parent.horizontalCenter
                        source: "art/sidera-wordmark.png"
                        width: 280; height: 80; mipmap: true
                        fillMode: Image.PreserveAspectFit
                    }
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        objectName: "runningVersion"
                        text: (Qt.application.version ? "v" + Qt.application.version + "  ·  " : "")
                            + sky.buildLabel
                        color: sky.accent
                    }
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "SRDS Labs  ·  GNU GPL v2"; color: Theme.secondary
                    }
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 12
                        ClientUpdateCheck {
                            objectName: "settingsCheckUpdate"
                            updater: sky.clientUpdater
                            sourceActive: visible && settings.opened && settings.activeFocus && !installedLog.visible
                            canReview: sky.canReviewClientUpdate
                            onReview: settings.close()
                        }
                        UiButton {
                            objectName: "installedNotesButton"
                            visible: sky.runningBuild > 0 && !!sky.clientUpdater?.installedNotes
                            text: "更新日志"
                            onClicked: installedLog.open()
                        }
                        UiButton {
                            text: "项目主页"; onClicked: Qt.openUrlExternally("https://github.com/srds-labs/SideraYGO")
                        }
                    }
                }
                CardDisplaySettings {}
                ColumnLayout {
                    spacing: 12
                    SectionTitle { objectName: "assistanceTitle"; text: "辅助功能"; Layout.rightMargin: 34 }
                    SettingsSwitch {
                        id: pileCounts
                        objectName: "showPileCounts"
                        text: "始终显示牌堆张数"
                        checked: sky.showPileCounts
                        onToggled: sky.showPileCounts = checked
                        implicitHeight: 58
                        Accessible.description: "关闭后，可按住 Tab 临时查看牌堆张数。"
                        contentItem: Column {
                            spacing: 4
                            Label { text: pileCounts.text; color: Theme.text; font.pixelSize: 15 }
                            Row {
                                spacing: 4
                                Label {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "关闭后，可按住"; color: Theme.secondary; font.pixelSize: 13
                                }
                                Rectangle {
                                    width: tabLabel.implicitWidth + 12; height: 20; radius: 4
                                    color: Theme.input; border.color: Theme.border
                                    Label {
                                        id: tabLabel
                                        objectName: "pileCountTabKey"
                                        anchors.centerIn: parent
                                        text: "Tab"; color: Theme.secondary; font.pixelSize: 12
                                    }
                                }
                                Label {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "临时查看牌堆张数。"; color: Theme.secondary; font.pixelSize: 13
                                }
                            }
                        }
                    }
                    SettingsSwitch {
                        objectName: "handMemory"
                        text: "明牌记录"
                        checked: client.session.handMemory
                        onToggled: client.session.handMemory = checked
                        ToolTip.visible: hovered
                        ToolTip.delay: 320
                        ToolTip.text: "洗牌后记录对方已知手牌，位置为推测"
                    }
                    SettingsSwitch {
                        objectName: "showKnownArt"
                        text: "已知牌透视"
                        checked: sky.showKnownArt
                        onToggled: sky.showKnownArt = checked
                        ToolTip.visible: hovered
                        ToolTip.delay: 320
                        ToolTip.text: "透过卡背显示已知牌的插画，关闭后仍可悬停查看详情"
                    }
                    SettingsSwitch {
                        objectName: "showImpermanenceColumns"
                        text: "高亮显示「无限泡影」作用列"
                        checked: sky.showImpermanenceColumns
                        onToggled: sky.showImpermanenceColumns = checked
                    }
                    SettingsSwitch {
                        objectName: "pauseOnEmptySummon"
                        text: "召唤无效时点也停顿"
                        checked: client.session.pauseOnEmptySummon
                        onToggled: client.session.pauseOnEmptySummon = checked
                        Label {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.right: parent.indicator.left
                            anchors.rightMargin: 16
                            text: "仅限「全部」时点，没有可发动的效果时生效"
                            color: Theme.secondary
                            font.pixelSize: 13
                        }
                    }
                    SettingsSwitch {
                        objectName: "autoRps"
                        text: "自动猜拳"
                        checked: client.autoRps
                        onToggled: client.autoRps = checked
                        ToolTip.visible: hovered
                        ToolTip.delay: 320
                        ToolTip.text: "开局和卡片效果猜拳时随机出拳"
                    }
                    SettingsSwitch {
                        objectName: "localMcpSwitch"
                        visible: typeof localMcp !== "undefined" && localMcp.available
                        text: "允许本地 AI 助手连接"
                        checked: visible && !!localMcp.enabled
                        onToggled: localMcp.requested = checked
                        ToolTip.visible: hovered
                        ToolTip.text: "允许本机助手读取卡组、控制单人练习。关闭后立即断开，保留当前练习。"
                        Label {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.right: parent.indicator.left
                            anchors.rightMargin: 16
                            text: !parent.visible ? "" : localMcp.failed ? "连接服务启动失败"
                                : localMcp.connected ? "已连接" : localMcp.enabled ? "等待连接" : ""
                            color: Theme.secondary
                            font.pixelSize: 13
                        }
                    }
                    SettingsSwitch {
                        objectName: "networkMcpSwitch"
                        visible: typeof localMcp !== "undefined" && localMcp.available && !!localMcp.enabled
                        text: "允许 AI 操作自定义联机房间（仅本次运行）"
                        checked: visible && !!localMcp.network
                        onToggled: localMcp.network = checked
                        ToolTip.visible: hovered
                        ToolTip.text: "可连接服务器、提交卡组并代为出牌。关闭后保留房间并交还控制权。"
                    }
                    Item { Layout.fillHeight: true }
                }
                WindowSettings {
                    host: sky.Window.window
                }
                ColumnLayout {
                    id: audioPage
                    spacing: 12
                    property bool previewing: false
                    SectionTitle { text: "音效"; Layout.rightMargin: 34 }
                    PercentRow {
                        title: "音效音量"; icon: "speaker"; accent: sky.accent
                        sliderName: "soundVolume"
                        previewable: true
                        previewName: "试听当前音量"
                        previewing: audioPage.previewing
                        percent: client.audio.soundVolume
                        onEdited: percent => client.audio.soundVolume = percent
                        onPreview: {
                            audioPage.previewing = true
                            previewTimer.restart()
                            client.playUiSound("button")
                        }
                    }
                    Item { Layout.fillHeight: true }
                    // 按钮音效约 0.26 秒，用短时高亮提示已经试听。
                    Timer {
                        id: previewTimer
                        interval: 260
                        onTriggered: audioPage.previewing = false
                    }
                }
            }
            Row {
                x: 20; anchors.bottom: parent.bottom; anchors.bottomMargin: 24
                IconAction {
                    symbol:"reset";caption:true;objectName:"appearanceReset";visible:pages.currentIndex===0
                    text:"恢复默认"
                    enabled: sky.variant!==0 || !!sky.backgroundFile || !sky.stars || !sky.glass || !sky.light || backs.selected!=="stardust"
                             || sky.fieldTransparency !== Theme.defaultFieldTransparency
                             || sky.sidebarTransparency !== Theme.defaultSidebarTransparency
                    onClicked: {
                        sky.variant=0; sky.chooseBackground(""); sky.glass=true; sky.light=true
                        sky.fieldTransparency=Theme.defaultFieldTransparency
                        sky.sidebarTransparency=Theme.defaultSidebarTransparency; backs.choices=backs.defaults
                    }
                }
                IconAction {
                    symbol: "reset"; caption: true; objectName: "assistanceReset"; visible: pages.currentIndex === 4
                    text: "恢复默认"; hint: "恢复辅助功能默认值"
                    enabled: client.autoRps || !sky.showPileCounts || client.session.handMemory || !sky.showKnownArt || client.session.pauseOnEmptySummon
                             || !sky.showImpermanenceColumns
                    onClicked: {
                        client.autoRps = false
                        sky.showPileCounts = true; client.session.handMemory = false; sky.showKnownArt = true
                        sky.showImpermanenceColumns = true
                        client.session.pauseOnEmptySummon = false
                    }
                }
            }
        }
    }
}
