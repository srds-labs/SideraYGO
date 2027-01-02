import QtQuick
import QtQuick.Controls
import "Theme.js" as Theme

Item {
    id: panel
    required property var entry
    signal viewDeck()
    function reveal() { lift.restart() }
    NumberAnimation {
        id: lift
        target: grid; property: "rowEntry"
        from: 0; to: 1; duration: 300
    }
    readonly property bool narrow: width < 695
    readonly property real titleHeight: Math.max(56, height * 0.1)
    readonly property bool available: !!entry?.main?.length

    Item {
        id: banner
        objectName: "rankBanner"
        width: openDeck.x - 5
        height: panel.titleHeight
        readonly property color paper: "#1a3550"
        readonly property real slope: 0.22
        Rectangle {
            x: 8
            width: parent.width - 9
            height: parent.height
            clip: true
            color: banner.paper
            transform: Matrix4x4 { matrix: Qt.matrix4x4(1,-banner.slope,0,7, 0,1,0,0, 0,0,1,0, 0,0,0,1) }
            Rectangle { width: 5; height: parent.height; color: "#baddf4" }
            Rectangle { x: 7; width: 1; height: parent.height; color: "#70bce9" }
            RankingArt {
                objectName: "rankBannerArt"
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width * 0.49
                height: parent.height
                paper: banner.paper
                headline: true
                candidates: panel.entry?.art || []
                slope: banner.slope
            }
        }
        Text {
            id: player
            x: 29
            width: Math.min(implicitWidth, banner.width * 0.39)
            height: banner.height
            text: panel.entry?.player || ""
            textFormat: Text.PlainText
            verticalAlignment: Text.AlignVCenter
            font.pixelSize: panel.narrow ? 18 : 22
            font.weight: Font.Bold
            color: Theme.text
            fontSizeMode: Text.Fit
            minimumPixelSize: 13
            wrapMode: Text.WrapAnywhere
            elide: Text.ElideRight
        }
        Text {
            x: player.x + player.width + 14
            width: banner.width * 0.74 - x
            height: banner.height
            text: panel.entry?.deck || ""
            textFormat: Text.PlainText
            color: Theme.secondary
            verticalAlignment: Text.AlignVCenter
            font.pixelSize: panel.narrow ? 15 : 18
            wrapMode: Text.WrapAnywhere
            fontSizeMode: Text.Fit
            minimumPixelSize: 13
            elide: Text.ElideRight
            style: Text.Outline
            styleColor: banner.paper
        }
        HoverHandler { id: overTitle }
        ToolTip.visible: overTitle.hovered
        ToolTip.delay: 450
        ToolTip.text: player.text + " · " + (panel.entry?.deck || "")
    }
    IconAction {
        id: openDeck
        objectName: "rankViewDeck"
        anchors.right: parent.right
        anchors.verticalCenter: banner.verticalCenter
        width: panel.narrow ? 112 : 134
        height: 40
        caption: true
        iconAfter: true
        primary: true
        text: "编辑卡组"
        symbol: "forward"
        font.pixelSize: panel.narrow ? 14 : 16
        enabled: panel.available && !!panel.entry.link
        background: Rectangle {
            x: 5
            width: openDeck.width - 10
            color: !openDeck.enabled ? Theme.buttonDisabled : openDeck.down ? Theme.primaryDown
                : openDeck.hovered ? "#edfaff" : "#c9e7f4"
            transform: Matrix4x4 { matrix: Qt.matrix4x4(1,-0.22,0,4, 0,1,0,0, 0,0,1,0, 0,0,0,1) }
        }
        onClicked: panel.viewDeck()
    }
    Text {
        objectName: "rankUnavailable"
        visible: !panel.available
        anchors.centerIn: parent
        text: "暂时没有可查看的牌表"
        color: Theme.secondary
        font.pixelSize: 16
    }
    DeckEditorGrid {
        id: grid
        objectName: "rankGrid"
        visible: panel.available
        y: panel.titleHeight + (panel.height - panel.titleHeight - height) / 2
        width: panel.width
        height: Math.min(implicitHeight, panel.height - panel.titleHeight - 8)
        editor: null
        dragLayer: null
        previewSections: {
            if (!panel.available) return []
            const banlist = client.deckEditor.banlistIndex
            return ["main", "extra", "side"].map((key, zone) => ({
                name: ["主卡组", "额外卡组", "副卡组"][zone],
                cards: (panel.entry[key] || []).map(code => {
                    const card = client.cardInfo(code)
                    return Object.assign({}, card, {code, limit: client.deckEditor.cardLimit(code, card.alias || 0)})
                })
            }))
        }
        onInspect: card => Window.window.showCardReference(panel, card.code)
    }
}
