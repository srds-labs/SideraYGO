import QtQuick
import QtQuick.Controls
import "Theme.js" as Theme

Item {
    id: panel
    required property var codes
    required property string title
    property color accent: Theme.opponent
    property bool siding: false
    property int reservedRows: 0
    property int columns: 8
    property int maximumCardWidth: 0
    readonly property int scrollSpace: siding ? 8 : 0
    readonly property int gap: 6
    function tileWidthFor(span, count) {
        return Math.max(8, Math.floor((span - scrollSpace) / count)) - gap
    }
    function rowHeight(tileWidth) {
        return Math.round(tileWidth * 254 / 177) + gap
    }
    function requiredHeight(count, tileWidth) {
        const lines = Math.max(reservedRows, Math.ceil(codes.length / count))
        return lines ? cards.y + lines * rowHeight(tileWidth) : 0
    }
    property int selectedCode: 0
    signal seriesRequested(string name)
    visible: reservedRows > 0 || codes.length > 0
    implicitHeight: requiredHeight(columns, cards.cellWidth - gap)

    Label {
        id: heading
        text: panel.title
        color: panel.accent
        font.pixelSize: 16
        font.weight: Font.DemiBold
    }
    Rectangle {
        anchors.left: heading.right; anchors.leftMargin: 12
        anchors.right: parent.right; anchors.verticalCenter: heading.verticalCenter
        height: 1
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Qt.alpha(panel.accent,0.42) }
            GradientStop { position: 1; color: Qt.alpha(panel.accent,0.04) }
        }
    }
    GridView {
        id: cards
        y: 32
        width: panel.maximumCardWidth > 0
            ? Math.min(parent.width, columns * (panel.maximumCardWidth + panel.gap) + panel.scrollSpace) : parent.width
        anchors.horizontalCenter: parent.horizontalCenter
        height: Math.max(0,parent.height-y)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: panel.codes
        readonly property int columns: panel.columns
        cellWidth: panel.tileWidthFor(width, columns) + panel.gap
        cellHeight: panel.rowHeight(cellWidth - panel.gap)
        ScrollBar.vertical: SideraScrollBar {}
        delegate: CardTile {
            id: tile
            required property int modelData
            objectName: "publicCard-"+modelData
            width: cards.cellWidth-panel.gap
            height: cards.cellHeight-panel.gap
            compact: true
            cardData: client.cardInfo(modelData)
            previewByCode: panel.siding
            scale: hovered && !panel.siding ? 1.035 : 1
            z: hovered ? 1 : 0
            edgeColor: panel.accent
            Rectangle {
                objectName: "sideReadingFrame"
                anchors.fill: parent
                visible: panel.siding && tile.hovered
                color: "transparent"
                border.color: "#52b5ff"
                border.width: 2
                radius: 2
                z: 2
            }
            onClicked: {
                panel.selectedCode=modelData
                Window.window.showCardReference(panel,modelData)
            }
        }
    }
}
