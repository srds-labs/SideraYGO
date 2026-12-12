import "Theme.js" as Theme
import "CardGeometry.js" as Geometry
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: panel
    FontLoader {id:zoneDigits;source:"art/Oxanium.ttf"}
    property string title: ""
    property var cards: []
    property real cardHeight: 100
    readonly property real cardWidth: cardHeight * 177 / 254
    readonly property int columns: compact ? Geometry.sideColumns : Math.max(1, Math.floor((width - cardGap) / (cardWidth + cardGap)))
    readonly property real distributedGap: compact ? Math.max(0, (width - Geometry.sideRowSpan * cardWidth) / 2)
        : Math.max(0, (width - columns * cardWidth) / (columns + 1))
    readonly property real cardStep: columns > 1 ? (cardsView.width - cardWidth) / (columns - 1) : 0
    property int visibleRows: 0
    property bool compact: false
    // 从第二排起就按固定比例叠放，增减卡片时已显示的行距不变。
    readonly property real rowStep: compact ? cardHeight * Geometry.sideStep : cardHeight + cardGap
    readonly property real headerHeight: compact ? 30 : 41
    property bool dimFaceDown: false
    readonly property real cardGap: 2
    readonly property real horizontalPadding: Geometry.sidePadding
    readonly property real verticalPadding: 5
    implicitHeight: visibleRows <= 0 ? 200 : compact
        ? Math.ceil(headerHeight + 10 + cardHeight + (visibleRows - 1) * rowStep)
        : 54 + visibleRows * (cardHeight + cardGap)
    property var interaction: null
    property var movingInstances: []
    property var targetInstances: []
    // 与场上牌堆一致：飞行中的卡尚未入列，不能隐藏卡面却留下空格。
    readonly property var restingCards: cards.filter(c => movingInstances.indexOf(c.instance) < 0)
    readonly property bool locked: cards.some(c=>c.viewLocked)
    signal cardActivated(int instance, var anchor)
    color: Theme.panel
    radius: 10
    border.color: Theme.border; border.width: 1
    readonly property color zoneAccent: title.indexOf("对方")===0 ? Theme.opponent : title.indexOf("额外")>=0 ? Theme.gold : Theme.own
    Rectangle { x: 1; y: 1; width: parent.width-2; height: panel.headerHeight-1; radius: 9; color: Theme.header }
    Rectangle { x: 1; y: panel.headerHeight-10; width: parent.width-2; height: 10; color: Theme.header }
    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: panel.horizontalPadding; anchors.rightMargin: panel.horizontalPadding
        anchors.topMargin: panel.verticalPadding; anchors.bottomMargin: panel.verticalPadding
        spacing: 4
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: panel.headerHeight - 9
            Rectangle { Layout.preferredWidth: panel.compact ? 20 : 25; Layout.preferredHeight: Layout.preferredWidth; radius: 6; color: Theme.button
                Text { anchors.centerIn: parent; text: panel.title.indexOf("额外")>=0?"◇":panel.title.indexOf("除外")>=0?"↗":"≋"; color: panel.zoneAccent; font.pixelSize: panel.compact ? 16 : 20 }
            }
            Label { Layout.fillWidth: true; text: panel.title; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text; elide: Text.ElideRight }
            Item { Layout.fillWidth: true }
            Rectangle { Layout.preferredWidth: 34; Layout.preferredHeight: panel.compact ? 20 : 23; radius: 5; color: Theme.panel
                Text { anchors.centerIn: parent; text: panel.cards.length; color: panel.zoneAccent; font.pixelSize: 14; font.family: zoneDigits.name; font.weight: Font.Medium }
            }
        }
        // 让视口外的选框和发动流光使用原有留白，不改变网格尺寸或卡片点击范围。
        Item {
            readonly property real bleed: Math.min(4, panel.distributedGap)
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.leftMargin: panel.distributedGap - panel.horizontalPadding - bleed
            Layout.rightMargin: panel.distributedGap - panel.horizontalPadding - bleed
            Layout.topMargin: (panel.compact ? 5 : 8) - bleed
            Layout.bottomMargin: -bleed
            clip: true
            GridView {
                id: cardsView
                objectName: "zoneCardsView"
                anchors.fill: parent
                anchors.margins: parent.bleed
                // 网格负责换行，实际卡面按 cardStep 错开放置。
                cellWidth: width / panel.columns
                cellHeight: panel.rowStep
                // GridView 以步长计算内容高度，最后一行还需留出卡片下半截。
                footer: Item { width: cardsView.width; height: Math.max(0, panel.cardHeight - cardsView.cellHeight) }
                boundsBehavior: Flickable.StopAtBounds
                model: panel.locked ? [] : panel.restingCards.slice().reverse()
                ScrollBar.vertical: ScrollBar {}
                delegate: CardTile {
                    required property var modelData
                    required property int index
                    width: panel.cardWidth
                    height: panel.cardHeight
                    // 只提升绘制层级，不改变卡片所在的格子或列表顺序。
                    targetFlash: panel.targetInstances.includes(modelData.instance)
                    z: index + 1 + cardsView.count * (relationFocused ? (hovered ? 3 : 2) : targetFlash ? 2 : related ? 1 : 0)
                    // 后一张压住前一张，绘制和点击都遵循同一顺序。
                    transform: Translate { x: (index % panel.columns) * (panel.cardStep - cardsView.cellWidth) }
                    compact: true
                    chosen: !!panel.interaction && panel.interaction.chosen(modelData.instance)
                    selectable: !!panel.interaction && panel.interaction.selectable(modelData.instance)
                    activatable: !!panel.interaction && panel.interaction.activatable(modelData.instance)
                    cardData: modelData
                    dimFaceDown: panel.dimFaceDown
                    onClicked: panel.cardActivated(modelData.instance, this)
                }
            }
        }
        Label {visible: panel.locked;text: "当前不能查看墓地";color: Theme.muted;Layout.alignment: Qt.AlignHCenter}
    }
}
