import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme
import "CardTypes.js" as CardTypes

ColumnLayout {
    id: filters
    required property int resultCount
    signal searchRequested(string text, var options)
    spacing: 7

    property var currentType: types[0]
    property string series: ""
    property int referenceCode: 0
    readonly property bool scoped: !!series || !!referenceCode
    readonly property int category: currentType.value
    property var subtypes: []
    property int requiredTraits: 0
    property int linkMarkers: 0
    property int limitMask: 0
    readonly property bool pendulum: category === 1 && subtypes.includes(0x1000000)
    readonly property bool link: category === 1 && subtypes.includes(0x4000000)
    readonly property var directions: ["左上","上","右上","左","","右","左下","下","右下"]
    readonly property var markers: [64,128,256,8,0,32,1,2,4]
    property int minLevel: -1
    property int maxLevel: -1
    property int minScale: -1
    property int maxScale: -1
    property int attribute: 0
    property int race: 0
    function rangeProblem(low, high) {
        if (!low || !high) return ""
        if (low === "?" || high === "?") return low === high ? "" : "不能同时填数字和 ?"
        return Number(low) > Number(high) ? "下限不能大于上限" : ""
    }
    readonly property string attackError: rangeProblem(attackMin.text,attackMax.text)
    readonly property string defenseError: rangeProblem(defenseMin.text,defenseMax.text)
    readonly property string rangeError: attackError ? "ATK " + attackError : defenseError ? "DEF " + defenseError : ""
    readonly property var attributes: client.cardCount ? client.declarationFlags(false).slice(1) : []
    readonly property var races: client.cardCount ? client.declarationFlags(true).slice(1) : []
    readonly property var types: CardTypes.types
    readonly property var traits: CardTypes.traits
    function selectLevels(first, last) {
        minLevel = first
        maxLevel = last
        search()
    }
    function chooseSubtype(value) {
        subtypes = subtypes.includes(value) ? subtypes.filter(bit => bit !== value) : subtypes.concat([value])
        if (value === 0x1000000 && !pendulum) minScale = maxScale = -1
        if (!link) linkMarkers = 0
        search()
    }
    function search() {
        delay.stop()
        const options = {type: category, subtypes, requiredTraits, attribute, race, series, referenceCode,
                         levelMin: minLevel, levelMax: maxLevel,
                         scaleMin: minScale, scaleMax: maxScale, effects: true, linkMarkers, limitMask}
        for (const [key, field] of [["attackMin", attackMin], ["attackMax", attackMax],
                                    ["defenseMin", defenseMin], ["defenseMax", defenseMax]]) {
            if (field.text === "?") options[key.startsWith("attack") ? "attackUnknown" : "defenseUnknown"] = true
            else if (field.text && field.acceptableInput) options[key] = Number(field.text)
        }
        searchRequested(query.text, options)
    }
    function clearMonster() {
        attribute = race = linkMarkers = 0
        minLevel = maxLevel = minScale = maxScale = -1
        for (const field of [attackMin, attackMax, defenseMin, defenseMax]) field.clear()
    }
    function chooseType(type) {
        if (type.value === category) return
        currentType = type
        subtypes = []
        requiredTraits = 0
        if (category !== 1) clearMonster()
        search()
    }
    function reset(name = "", code = 0) {
        limitMask = 0
        series = name
        referenceCode = code
        query.clear()
        currentType = types[0]
        subtypes = []
        requiredTraits = 0
        clearMonster()
        search()
    }
    Timer { id: delay; interval: 180; onTriggered: filters.search() }

    component Option: AbstractButton {
        id: option
        property color accent: Theme.own
        property bool heading: false
        property bool selected: false
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.preferredWidth: 1
        Layout.preferredHeight: 28
        hoverEnabled: true
        padding: 0
        Accessible.checkable: true
        Accessible.checked: selected
        background: Rectangle {
            radius: 3
            color: option.down || option.hovered ? Theme.buttonHover
                : option.selected && !option.heading ? Qt.alpha(option.accent, 0.15) : "transparent"
            Rectangle {
                visible: option.selected
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width * 0.64; height: 2
                color: option.accent
            }
        }
        contentItem: Text {
            text: option.text
            font.pixelSize: option.heading ? 15 : 13
            font.bold: option.heading || option.selected
            color: option.selected || option.heading ? option.accent : Theme.text
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
    component SpellTrapBadge: Rectangle {
        id: badge
        required property int subtype
        required property color ink
        objectName: "spellTrapBadge"
        width: 20; height: width; radius: width / 2
        color: Theme.canvas
        border.color: ink
        // 用同一套 24 格轮廓绘制两类卡的标志，永续魔法和永续陷阱共用字形。
        readonly property string glyph: {
            switch (subtype) {
            case 0x10000: // 速攻
                return "M13 2 L6 13 H11 L9 22 L18 10 H13 L17 2 Z"
            case 0x20000: // 永续
                return "M7 7.5 C1.5 7.5 1.5 16.5 7 16.5 C10.5 16.5 13.5 7.5 17 7.5 "
                     + "C22.5 7.5 22.5 16.5 17 16.5 C13.5 16.5 10.5 7.5 7 7.5 Z"
            case 0x40000: // 装备
                return "M10 3 H14 V10 H21 V14 H14 V21 H10 V14 H3 V10 H10 Z"
            case 0x80000: // 场地
                return "M12 1 L14.6 9.4 L23 12 L14.6 14.6 L12 23 L9.4 14.6 L1 12 L9.4 9.4 Z "
                     + "M12 9 L9 12 L12 15 L15 12 Z"
            case 0x80: // 仪式
                return "M11 2 C16 5 17 9 16 12 Q19 10 18 7 C24 15 17 21 13 21 Q16 17 12 13 "
                     + "Q12 16 10 17 Q9 19 11 21 C4 20 3 13 6 9 Q6 12 8 13 C7 8 13 7 11 2 Z"
            case 0x100000: // 反击
                return "M2 11 L11 4 V8 Q22 7 20 15 Q19 20 9 19 Q18 16 16 13 Q15 11 11 12 V16 Z"
            default: return ""
            }
        }
        visible: glyph !== ""
        Canvas {
            anchors.centerIn: parent
            width: 3 * (badge.width - 2); height: width
            scale: 1 / 3
            smooth: true
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                ctx.scale(width / 24, height / 24)
                ctx.path = badge.glyph
                if (badge.subtype === 0x20000) {
                    ctx.strokeStyle = badge.ink
                    ctx.lineWidth = 2.5
                    ctx.stroke()
                } else {
                    ctx.fillStyle = badge.ink
                    ctx.fill()
                }
            }
        }
    }
    component StatField: TextField {
        id: field
        required property string problem
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.preferredWidth: 70
        Layout.preferredHeight: 32
        leftPadding: 10
        background: GlassInput { invalid: !!field.problem }
        onAccepted: filters.search()
        validator: RegularExpressionValidator { regularExpression: /\?|\d{0,7}/ }
        onTextChanged: delay.restart()
    }
    component Caption: Label {
        color: Theme.secondary
        font.pixelSize: 13
    }

    RowLayout {
        Layout.fillWidth: true
        Label { text: "卡片检索"; color: Theme.text; font.bold: true; font.pixelSize: 16 }
        Label {
            Layout.fillWidth: true
            Layout.leftMargin: 5
            text: !filters.scoped && filters.resultCount === 200 ? "前 200 张" : filters.resultCount + " 张"
            color: Theme.muted
            font.pixelSize: 12
        }
        IconAction {
            symbol: "filter"; caption: true; iconSize: 16; implicitWidth: 65
            id: advanced
            objectName: "advancedDeckFilters"
            checkable: true
            Layout.preferredHeight: 27
            readonly property bool filtered: !!filters.limitMask || filters.minScale >= 0 || !!filters.linkMarkers
                || !!attackMin.text || !!attackMax.text || !!defenseMin.text || !!defenseMax.text
            text: checked ? "收起" : "进阶"
            hint: checked ? "收起筛选" : "进阶筛选"
            Rectangle { visible: !advanced.checked && advanced.filtered; width: 6; height: 6; radius: 3; color: Theme.gold; x: parent.width - 7; y: 2 }
        }
        IconAction {
            symbol: "reset"; caption: true; iconSize: 16; implicitWidth: 65
            objectName: "resetDeckFilters"
            Layout.preferredHeight: 27
            text: "重置"
            onClicked: filters.reset()
        }
    }
    IconAction {
        id: clearScope
        objectName: filters.referenceCode ? "deckReferenceFilter" : "deckSeriesFilter"
        visible: filters.scoped
        readonly property string targetName: filters.referenceCode ? client.cardInfo(filters.referenceCode).name : filters.series
        Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.minimumWidth: 0; Layout.preferredHeight: 28
        TextMetrics {
            id: scopeName
            text: "「" + clearScope.targetName + "」" + (filters.referenceCode ? "及记述此卡名的卡" : "")
            font: clearScope.font
            elide: Text.ElideMiddle; elideWidth: Math.max(1,clearScope.width - 42)
        }
        text: scopeName.elidedText
        symbol: "close"; caption: true; iconAfter: true; iconSize: 15
        hint: (filters.referenceCode ? "移除卡名筛选 " : "移除系列筛选 ") + targetName
        Accessible.name: hint
        onClicked: { filters.series = ""; filters.referenceCode = 0; filters.search() }
    }
    SearchInput {
        id: query
        objectName: "deckSearchInput"
        clearName: "clearDeckQuery"
        Layout.fillWidth: true
        Layout.preferredHeight: 32
        placeholderText: "卡名或卡文 · 空格分词，- 排除"
        onTextChanged: delay.restart()
        onCleared: filters.search()
        onAccepted: filters.search()
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 5
        Repeater {
            model: filters.types
            delegate: Option {
                required property var modelData
                objectName: "deckType-" + modelData.value
                Layout.preferredHeight: 36
                text: modelData.name
                accent: modelData.accent
                heading: true
                selected: filters.category === modelData.value
                onClicked: filters.chooseType(modelData)
            }
        }
    }
    GridLayout {
        objectName: "deckSubtypes"
        visible: filters.category !== 0
        Layout.fillWidth: true
        columns: filters.currentType.columns
        rowSpacing: 5
        columnSpacing: 5
        Repeater {
            model: filters.currentType.options
            delegate: Option {
                required property var modelData
                id: frame
                objectName: "deckSubtype-" + filters.category + "-" + modelData[1]
                Layout.preferredHeight: 32
                text: modelData[0]
                Accessible.name: text + filters.currentType.name
                accent: modelData[2] || filters.currentType.accent
                selected: filters.subtypes.includes(modelData[1])
                readonly property bool monster: filters.category === 1
                readonly property bool xyz: monster && modelData[1] === 0x800000
                ToolTip.visible: hovered && monster && modelData[1] === 0x20
                ToolTip.delay: 500
                ToolTip.text: "主卡组效果怪兽，不含灵摆和仪式"
                background: Rectangle {
                    radius: 4
                    color: frame.selected ? frame.accent : frame.hovered ? Theme.buttonHover :
                           frame.xyz ? "#090e1c" : Qt.tint("#101d36", Qt.alpha(frame.accent, 0.1))
                    border.color: frame.visualFocus || frame.hovered ? frame.accent : Qt.alpha(frame.accent, 0.24)
                }
                contentItem: Item {
                    Row {
                        anchors.centerIn: parent
                        spacing: 7
                        Rectangle {
                            visible: frame.monster
                            anchors.verticalCenter: parent.verticalCenter
                            width: 13; height: 18; radius: 2
                            color: frame.xyz ? "#202332" : frame.modelData[1] === 0x1000000 ? "#ffad6e" : frame.accent
                            border.color: frame.selected ? Theme.primaryInk : frame.xyz ? "#c3ccde" : "#50ffffff"
                            Rectangle {
                                x: 3; y: 4; width: 7; height: 7; radius: 1
                                color: frame.xyz ? "#818aa4" : "#af0c1930"
                            }
                            Rectangle {
                                x: 2; y: 12; width: 9; height: 4; radius: 1
                                color: frame.modelData[1] === 0x1000000 ? "#1db785" : "#88ffffff"
                            }
                        }
                        SpellTrapBadge {
                            anchors.verticalCenter: parent.verticalCenter
                            subtype: frame.monster ? 0 : frame.modelData[1]
                            ink: frame.accent
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: frame.text
                            color: frame.selected ? Theme.primaryInk : frame.accent
                            font.pixelSize: 14; font.weight: Font.DemiBold
                        }
                    }
                }
                onClicked: filters.chooseSubtype(modelData[1])
            }
        }
    }
    RowLayout {
        visible: filters.category === 1
        Layout.fillWidth: true
        spacing: 4
        Repeater {
            model: filters.traits
            delegate: Option {
                required property var modelData
                objectName: "deckSubtype-1-" + modelData[1]
                text: modelData[0]
                accent: filters.currentType.accent
                selected: !!(filters.requiredTraits & modelData[1])
                ToolTip.visible: hovered
                ToolTip.delay: 500
                ToolTip.text: "已选特性需同时满足"
                onClicked: { filters.requiredTraits ^= modelData[1]; filters.search() }
            }
        }
    }
    Rectangle { visible: filters.category === 1; Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderSoft }
    RowLayout {
        id: raceRow
        visible: filters.category === 1 && (filters.attributes.length > 0 || filters.races.length > 0)
        Layout.fillWidth: true
        spacing: 10
        RowLayout {
            visible: filters.attributes.length > 0
            Layout.fillWidth: true
            spacing: 3
            Caption { text: "属性"; Layout.rightMargin: 6 }
            Repeater {
                model: filters.attributes
                delegate: Option {
                    id: orb
                    required property var modelData
                    objectName: "deckAttribute-" + modelData.value
                    Layout.preferredHeight: 36
                    text: modelData.name
                    selected: !!(filters.attribute & modelData.value)
                    background: null
                    contentItem: AttributeBadge {
                        attribute: orb.modelData.value
                        label: orb.text
                        selected: orb.selected
                        hovered: orb.hovered || orb.visualFocus
                    }
                    onClicked: { filters.attribute ^= modelData.value; filters.search() }
                }
            }
        }
        RowLayout {
            id: raceControls
            Layout.fillWidth: false
            visible: filters.races.length > 0
            Layout.preferredWidth: filters.width >= 360 ? 106 : 92
            spacing: 0
            Option {
                id: raceButton
                objectName: "deckRacePicker"
                Layout.preferredHeight: 32
                readonly property var names: filters.races.filter(r => filters.race & r.value).map(r => r.name)
                text: names.length > 1 ? names.length + " 种" : names[0] || "全部种族"
                ToolTip.visible: hovered && selected
                ToolTip.delay: 350
                ToolTip.text: names.join("、")
                selected: filters.race !== 0
                contentItem: Text {
                    text: raceButton.text
                    leftPadding: 4; rightPadding: raceButton.selected ? 4 : 21
                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                    color: raceButton.selected ? raceButton.accent : Theme.secondary
                    font.pixelSize: 13
                    ControlIcon {
                        visible: !raceButton.selected
                        anchors.right: parent.right; anchors.rightMargin: 4; anchors.verticalCenter: parent.verticalCenter
                        width: 16; height: 16; ink: parent.color; kind: "chevron"
                        rotation: racePopup.visible ? 180 : 0
                    }
                }
                onClicked: racePopup.open()
            }
            IconAction {
                objectName: "clearDeckRace"
                visible: filters.race !== 0
                Layout.fillWidth: false
                Layout.preferredWidth: 24
                Layout.preferredHeight: 32
                text: "清除种族"; symbol: "close"; iconSize: 15
                onClicked: { filters.race = 0; filters.search() }
            }
        }
    }
    DeckLevelRange {
        visible: filters.category === 1
        Layout.fillWidth: true
        caption: filters.subtypes.length === 1 && filters.subtypes[0] === 0x4000000 ? "LINK"
               : filters.subtypes.length === 1 && filters.subtypes[0] === 0x800000 ? "阶级" : "等级"
        lower: minLevel
        upper: maxLevel
        onChosen: (first, last) => filters.selectLevels(first, last)
    }
    DeckLevelRange {
        objectName: "scaleFilter"
        visible: advanced.checked && filters.category === 1
        Layout.fillWidth: true
        field: "Scale"
        caption: "灵摆刻度"
        captionColor: filters.minScale >= 0 || filters.pendulum ? "#77e3be" : Theme.secondary
        showHint: false
        minimum: 0
        lower: filters.minScale
        upper: filters.maxScale
        onChosen: (first, last) => {
            filters.minScale = first
            filters.maxScale = last
            filters.search()
        }
    }
    Popup {
        closePolicy: parent?.Window.window?.popupPolicy ?? (Popup.CloseOnEscape | Popup.CloseOnPressOutside)
        id: racePopup
        objectName: "deckRacePopup"
        y: raceRow.y + raceRow.height + 5
        width: filters.width
        padding: 8
        focus: true
        modal: true
        dim: false
        background: AstralGlass { floating: true; tintOpacity: 0.90 }
        contentItem: GridLayout {
            columns: 4
            uniformCellWidths: true
            columnSpacing: 4
            rowSpacing: 4
            Option {
                objectName: "deckRace-0"
                Layout.columnSpan: 2
                text: "全部种族"
                selected: filters.race === 0
                onClicked: { filters.race = 0; filters.search() }
            }
            Repeater {
                model: filters.races
                delegate: Option {
                    required property var modelData
                    objectName: "deckRace-" + modelData.value
                    text: modelData.name
                    selected: !!(filters.race & modelData.value)
                    onClicked: { filters.race ^= modelData.value; filters.search() }
                }
            }
            UiButton {
                objectName: "finishDeckRaces"
                primary: true
                Layout.columnSpan: 4
                Layout.fillWidth: true
                text: raceButton.names.length ? "完成  ·  已选 " + raceButton.names.length + " 种" : "完成"
                onClicked: racePopup.close()
            }
        }
    }
    RowLayout {
        visible: advanced.checked
        Layout.fillWidth: true
        spacing: 6
        Caption { text: "禁限"; Layout.rightMargin: 4 }
        Repeater {
            model: ["禁止","限制","准限制","无限制"]
            delegate: Option {
                id: restriction
                required property int index
                required property string modelData
                objectName: "deckLimitFilter-" + index
                text: modelData
                Layout.preferredWidth: index === 2 ? 1.2 : 1
                selected: !!(filters.limitMask & (1 << index))
                contentItem: Item {
                    Row {
                        anchors.centerIn: parent
                        spacing: 5
                        DeckLimitMarker {
                            limit: restriction.index
                            width: 17
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Text {
                            text: restriction.text
                            font.pixelSize: 13
                            color: restriction.selected ? restriction.accent : Theme.text
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }
                onClicked: { filters.limitMask ^= 1 << index; filters.search() }
            }
        }
    }
    RowLayout {
        visible: advanced.checked && filters.category <= 1
        Layout.fillWidth: true
        spacing: 14
        GridLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            rowSpacing: 8
            columns: 4
            Label { text: "ATK"; color: Theme.secondary }
            StatField { id: attackMin; objectName: "attackMinFilter"; placeholderText: "下限"; problem: filters.attackError }
            Label { text: "–"; color: Theme.muted }
            StatField { id: attackMax; objectName: "attackMaxFilter"; placeholderText: "上限"; problem: filters.attackError }
            Label { text: "DEF"; color: Theme.secondary }
            StatField { id: defenseMin; objectName: "defenseMinFilter"; placeholderText: "下限"; problem: filters.defenseError }
            Label { text: "–"; color: Theme.muted }
            StatField { id: defenseMax; objectName: "defenseMaxFilter"; placeholderText: "上限"; problem: filters.defenseError }
        }
        Item {
            id: compass
            objectName: "deckLinkPicker"
            visible: filters.category === 1
            implicitWidth: 78; implicitHeight: implicitWidth
            Layout.rightMargin: (raceControls.Layout.preferredWidth - implicitWidth) / 2
            property int hoveredBit: 0
            Canvas {
                anchors.centerIn: parent
                width: compass.width * 3; height: width; scale: 1 / 3
                readonly property int markers: filters.linkMarkers
                readonly property int hovered: compass.hoveredBit
                onMarkersChanged: requestPaint()
                onHoveredChanged: requestPaint()
                onVisibleChanged: if (visible) requestPaint()
                onPaint: CardTypes.drawLinkMarkers(getContext("2d"), width, markers, hovered)
            }
            // 每个方向占一个完整的点击格，中间留给清除。
            Repeater {
                model: filters.markers
                delegate: AbstractButton {
                    required property int modelData
                    required property int index
                    objectName: "deckLinkMarker-" + modelData
                    readonly property bool selected: !!(filters.linkMarkers & modelData)
                    visible: modelData !== 0
                    width: compass.width / 3; height: width
                    x: (index % 3) * width
                    y: Math.floor(index / 3) * height
                    hoverEnabled: true
                    Accessible.name: filters.directions[index] + "连接箭头"
                    ToolTip.visible: hovered
                    ToolTip.delay: 500
                    ToolTip.text: Accessible.name
                    Accessible.checkable: true; Accessible.checked: selected
                    background: null
                    contentItem: Item {}
                    onHoveredChanged: {
                        if (hovered) compass.hoveredBit = modelData
                        else if (compass.hoveredBit === modelData) compass.hoveredBit = 0
                    }
                    onClicked: { filters.linkMarkers ^= modelData; filters.search() }
                }
            }
            IconAction {
                objectName: "clearLinkMarkers"
                anchors.centerIn: parent
                visible: !!filters.linkMarkers
                width: compass.width / 3; height: width
                text: "清除连接箭头"; symbol: "close"; iconSize: 14
                onClicked: { filters.linkMarkers = 0; filters.search() }
            }
        }
    }
    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderSoft }
}
