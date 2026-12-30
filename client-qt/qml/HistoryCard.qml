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
    property ListView viewport
    // 卡名和命中区先就位。补图不改变行高，也不影响悬停、点击或回看锚点。
    readonly property string title: code ? client.cardName(code) || "未知卡片" : "未公开"
    readonly property var workQueue: Window.window?.videoRendering ? null : Window.window?.frameWorkQueue
    property int preparedCode: -1
    readonly property int imageCode: !Window.window ? -1 : !workQueue || preparedCode===code ? code : -1
    readonly property var card: imageCode>0 ? client.cardArt(imageCode) : null
    // 一行可能包含数十张牌或多个连锁分支。只让当前可见的缩图占用队列。
    function inViewport() {
        if (!viewport) return true
        let top=(height-size)/2-viewport.contentY
        let node=thumb
        while (node && node!==viewport.contentItem) {
            top+=node.y
            node=node.parent
        }
        return !!node && top<viewport.height && top+size>0
    }
    readonly property var pending: workQueue && imageCode<0 && visible
        && Window.window?.visibility!==Window.Minimized && inViewport() ? workQueue : null
    onPendingChanged: {
        const queue=pending
        // 结算更新或录像回跳可原位改写卡号。队列只保留该槽位，执行时取最新内容。
        if (queue) queue.enqueue(thumb,()=>{
            if (thumb.pending===queue) thumb.preparedCode=thumb.code
        })
    }
    objectName: "historyCard-"+code
    width: size + (nameWidth ? 7 + label.width : 0)
    height: Math.max(size,nameWidth ? label.implicitHeight : 0)
    enabled: !!code
    hoverEnabled: true
    focusPolicy: Qt.NoFocus
    Accessible.name: title
    onHoveredChanged: {
        Window.window?.trackReading(thumb,hovered)
        // 详情比悬停晚 50 毫秒。只预热指针下这张已公开卡片的标准尺寸。
        if (hovered && code && art.item?.faceUrl && art.item.faceUrl !== art.item.fallback)
            Window.window?.cardImageCache?.keep(art.item.source)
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
            opacity: thumb.code && (!art.item || art.item.preparing) ? 0 : 1
            Item {
                anchors.fill: parent; anchors.margins: 1; clip: true
                Loader {
                    id: art
                    active: thumb.imageCode>=0
                    visible: !!item?.imageAvailable
                    // 截取卡面中部的插画，避开卡名、星级与效果框。
                    width: parent.width / 0.74
                    height: width * 1.44
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: -height * 0.18
                    sourceComponent: CardImage {
                        record: thumb.card
                        fallback: thumb.imageCode===0 && thumb.visible
                            ? Theme.backSource(thumb.Window.window?.appearance?.cardBacks?.sourceFor(0) || "")
                            : thumb.card?.image || ""
                        sourceSize.width: 144
                        asynchronous: true
                    }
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
