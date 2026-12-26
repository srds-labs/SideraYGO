import QtQuick
import QtQuick.Controls
import "Theme.js" as Theme
import "CardTypes.js" as CardTypes

AbstractButton {
    id: thumb
    required property int code
    required property int size
    // 只看记录中已知的卡号，卡图尚未就绪时也能立即显示正确的边框。
    readonly property int printedType: code ? client.cardType(code) : 0
    property var previewContext: null
    property real nameWidth: 0
    readonly property var card: code ? client.cardInfo(code) : ({})
    readonly property string title: code ? card.name || "未知卡片" : "未公开"
    objectName: "historyCard-"+code
    width: size + (nameWidth ? 7 + label.width : 0)
    height: Math.max(size,nameWidth ? label.implicitHeight : 0)
    enabled: !!code
    hoverEnabled: true
    focusPolicy: Qt.NoFocus
    Accessible.name: title
    onHoveredChanged: {
        Window.window?.trackReading(thumb,hovered)
        if (hovered) Window.window.previewOnHover(thumb,()=>{
            if (previewContext && [0,1].includes(previewContext.player))
                client.inspectEffect({code,player:previewContext.player,instance:previewContext.instance || 0})
            else client.inspectCode(code)
        })
    }
    onClicked: Window.window.showCardReference(thumb,code)
    ToolTip.text: title
    ToolTip.visible: hovered && !nameWidth
    ToolTip.delay: 380
    background: null
    contentItem: Item {
        Rectangle {
            width: thumb.size; height: width
            anchors.verticalCenter: parent.verticalCenter
            radius: 4; color: Theme.canvas
            Item {
                anchors.fill: parent; anchors.margins: 1; clip: true
                CardImage {
                    id: art
                    record: thumb.card
                    // 截取卡面中部的插画，避开卡名、星级与效果框。
                    width: parent.width / 0.74
                    height: width * 1.44
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: -height * 0.18
                    fallback: thumb.code ? thumb.card.image || "" :
                        thumb.visible ? Theme.backSource(thumb.Window.window?.appearance?.cardBacks?.sourceFor(0) || "") : ""
                    sourceSize.width: 144
                    asynchronous: true
                    thumbnail: true
                    visible: imageAvailable
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: Math.round(parent.width*0.53); height: Math.round(parent.height*0.76)
                    visible: !art.visible && !!thumb.code
                    color: "transparent"; border.color: Theme.muted; radius: 1
                    Rectangle { x: 2; y: 3; width: parent.width-4; height: width; color: Theme.borderSoft }
                }
                Text {
                    anchors.centerIn: parent
                    visible: !art.visible && !thumb.code
                    text: "？"; font.pixelSize: 18; color: Theme.secondary
                }
            }
            Rectangle {
                id: frame
                objectName: "historyFrame"
                anchors.fill: parent; radius: thumb.printedType ? 3 : 4; color: "transparent"
                border.pixelAligned: false
                border.width: !thumb.printedType ? 1 : thumb.size < 26 ? 1.6 : 1.8
                border.color: CardTypes.historyFrameColor(thumb.printedType)
            }
            // 灵摆下段沿用魔法卡色，上段保留怪兽原本的卡框。
            Item {
                objectName: "historyPendulumFrame"
                visible: !!(thumb.printedType & 0x1000000)
                anchors.bottom: parent.bottom
                width: frame.width; height: Math.round(frame.height * 0.38)
                clip: visible
                Rectangle {
                    width: frame.width; height: frame.height
                    anchors.bottom: parent.bottom
                    radius: frame.radius; color: "transparent"
                    border.pixelAligned: false
                    border.width: frame.border.width
                    border.color: CardTypes.historyFrameColor(2)
                }
            }
            // 深色背景上描出超量黑框。悬停只提亮外沿，不遮住卡种色。
            Rectangle {
                objectName: "historyFrameOutline"
                visible: thumb.hovered || !!(thumb.printedType & 0x800000)
                anchors.fill: parent; anchors.margins: thumb.hovered ? -1 : -0.4
                color: "transparent"; radius: 3.5
                border.pixelAligned: false
                border.width: thumb.hovered ? 1.1 : 0.6
                border.color: thumb.hovered ? Theme.gold : "#b1bbcf"
            }
        }
        Text {
            id: label
            objectName: "historyCardName"
            x: thumb.size + 7; width: Math.min(implicitWidth,thumb.nameWidth)
            anchors.verticalCenter: parent.verticalCenter
            visible: width > 0
            text: thumb.nameWidth ? thumb.title : ""
            textFormat: Text.PlainText; wrapMode: Text.Wrap
            font.pixelSize: thumb.size<30 ? 13 : 14
            color: thumb.hovered ? Theme.gold : Theme.text
        }
    }
}
