import QtQuick

UiButton {
    id: control
    property bool rack: false
    property int symbol: 0
    property bool available: true
    enabled: available
    implicitHeight: 75
    padding: 0; leftPadding: 0; rightPadding: 0
    font.family: "Microsoft YaHei UI"
    font.pixelSize: Math.round(Math.min(19, Math.max(15, width * 0.065)))
    font.bold: true

    // 上端固定在铜杆，按压或悬停只改变书签垂下的长度。
    transform: Scale {
        yScale: control.rack ? 1 : control.down ? 0.96 : control.hovered || control.visualFocus ? 1.055 : 1
        Behavior on yScale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
    }
    background: Loader {
        sourceComponent: control.rack ? playingCard : bookmark
    }
    Component {
        id: bookmark
        Image {
            source: "art/observatory/bookmark" + control.symbol + ".webp"
            opacity: control.available ? 1 : 0.55
            mipmap: true
        }
    }
    Component {
        id: playingCard
        Item {
            opacity: control.available ? 1 : 0.55
            // 把起牌的空间留在槽口上方，底边始终藏在木槽里。
            Item {
                anchors.fill: parent
                anchors.topMargin: -parent.height * 0.1
                clip: true
                Rectangle {
                    id: face
                    objectName: "actionCard" + control.symbol
                    readonly property bool raised: control.hovered || control.visualFocus
                    width: control.width; height: control.height * 145 / 129
                    y: control.height * 0.1 + height * (control.down ? 6 : raised ? -3 : 9) / 145
                    Behavior on y { NumberAnimation { duration: 155; easing.type: Easing.OutCubic } }
                    radius: width * 0.037
                    color: raised ? "#ffe2a0" : "#ab906d"
                    Image {
                        anchors.fill: parent
                        anchors.margins: parent.width / 265
                        source: "art/observatory/foil.webp"
                        sourceSize: Qt.size(476,825)
                        sourceClipRect: Qt.rect(6,[5,210,416,622][control.symbol],465,198)
                        mipmap: true
                    }
                    // 固定烫字随牌面移动，可访问名称与动作仍由原按钮提供。
                    Image {
                        anchors.fill: parent
                        source: "art/observatory/inscriptions.png"
                        sourceClipRect: Qt.rect(0,435*control.symbol,891,435)
                        mipmap: true
                    }
                }
                Rectangle {
                    anchors.bottom: parent.bottom
                    width: parent.width; height: control.height * 0.13
                    gradient: Gradient {
                        GradientStop { position: 0; color: "#00100400" }
                        GradientStop { position: 1; color: "#bd0a0402" }
                    }
                }
            }
        }
    }
    contentItem: Item {
        visible: !control.rack
        opacity: control.available ? 1 : 0.55
        Text {
            x: parent.width * 0.10
            width: parent.width * 0.635; height: parent.height * 0.765
            text: control.text.replace("MyCard竞技", "MyCard 竞技")
            font: control.font
            verticalAlignment: Text.AlignVCenter
            color: control.hovered || control.visualFocus ? "#ffffff"
                 : control.symbol === 3 ? "#ffedb8" : "#fff3d9"
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 12
            elide: Text.ElideRight
        }
    }
}
