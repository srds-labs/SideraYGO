import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme
import "CardTypes.js" as CardTypes

Popup {
    id: picker
    objectName: "practiceHandPicker"
    required property bool available
    readonly property var presets: [
        [14558127,84192580,42141493,23434538],
        [10045474,97268402,27204311,59438930],
        [73642296,34267821,40366667,47605577]
    ]
    readonly property var shortNames: ({
        84192580:"水母", 42141493:"山雀", 27204311:"尼比鲁", 34267821:"圣枪", 40366667:"灵王", 47605577:"斯奎兹"
    })
    readonly property string term: query.text.trim()
    readonly property var rows: visible && term ? CardTypes.groupPrints(client.search(term).filter(
        c => c.type && !(c.type & (0x4000|0x40|0x2000|0x800000|0x4000000)))) : []
    property string problem: ""
    function add(code) {
        if(!available)return
        problem=client.engine.addOpponentHand(code) ? "" : "暂时无法添加这张卡"
    }
    padding: 16
    focus: true
    modal: true
    dim: false
    closePolicy: parent?.Window.window?.popupPolicy ?? (Popup.CloseOnEscape | Popup.CloseOnPressOutside)
    onOpened: { presetsGrid.forceLayout(); query.forceActiveFocus() }
    onClosed: {query.clear(); problem=""}
    background: AstralGlass { floating: true; tintOpacity: 0.97; border.color: Theme.glassGlint }
    contentItem: ColumnLayout {
        spacing: 10
        RowLayout {
            Label { text: "添加卡片"; color: Theme.text; font.pixelSize: 19; font.bold: true; Layout.fillWidth: true }
            IconAction { text:"关闭"; symbol:"close"; iconSize:17; onClicked: picker.close() }
        }
        SearchInput {
            id: query
            objectName: "practiceHandSearch"
            Layout.fillWidth: true
            placeholderText: "输入卡名或效果文本"
            onTextChanged: {picker.problem=""; results.positionViewAtBeginning()}
            onAccepted: if(picker.rows.length===1)picker.add(picker.rows[0].code)
        }
        Label {
            text: picker.problem || (picker.term ? (picker.rows.length ? "搜索结果  ·  "+picker.rows.length : "没有可加入手牌的卡片") : "常用手坑")
            font.pixelSize: 16; font.bold: true; color: picker.problem ? Theme.danger : Theme.own
        }
        Column {
            id: presetsGrid
            visible: !picker.term
            spacing: 10
            Layout.alignment: Qt.AlignHCenter
            Repeater {
                model: picker.visible ? picker.presets : []
                delegate: Row {
                    id: presetRow
                    required property var modelData
                    anchors.horizontalCenter: parent.horizontalCenter
                    Repeater {
                        // 卡库尚未更新时，不显示无法添加的先行卡。
                        model: presetRow.modelData.filter(code=>!!client.cardInfo(code).type)
                        delegate: Item {
                            required property int modelData
                            width: Math.floor(picker.availableWidth/4); height: 116
                            CardTile {
                                id: tile
                                objectName: "handPreset-"+modelData
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 62; height: width*254/177
                                cardData: client.cardInfo(modelData)
                                compact: true; showName: false; previewByCode: true
                                enabled: picker.available
                                onClicked: picker.add(modelData)
                                Rectangle {
                                    visible: tile.hovered
                                    anchors.fill: parent; anchors.margins: -2; radius: 3
                                    color: "transparent"; border.color: Theme.own
                                }
                            }
                            Label {
                                y: tile.height+4; width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                text: picker.shortNames[modelData] || tile.cardData.name; color: tile.hovered ? Theme.own : Theme.text
                                font.pixelSize: 14; minimumPixelSize: 11; fontSizeMode: Text.HorizontalFit
                            }
                        }
                    }
                }
            }
        }
        ListView {
            id: results
            objectName: "practiceHandResults"
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(376,contentHeight)
            visible: !!picker.term && count>0
            clip: true
            model: picker.rows
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: SideraScrollBar {}
            delegate: CardSearchResult {
                required property int index
                objectName: "handResult-"+index
                rightPadding: 32
                enabled: picker.available
                onHoveredChanged: if(hovered)Window.window.previewOnHover(this,()=>client.inspectCode(modelData.code))
                onClicked: picker.add(modelData.code)
                Label {
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    text: "＋"; color: Theme.own; font.pixelSize: 24
                }
            }
        }
    }
}
