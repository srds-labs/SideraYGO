import QtQuick

MouseArea {
    id: materials
    required property int instance
    required property int count
    required property string numberFamily
    required property real statsWidth
    required property bool hostHovered
    signal requested()

    objectName: "viewMaterials-" + instance
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    Accessible.role: enabled ? Accessible.Button : Accessible.StaticText
    Accessible.name: (enabled ? "查看超量素材 " : "超量素材 ") + count + " 张"
    Accessible.onPressAction: if (enabled) requested()
    onClicked: requested()

    // 从卡面移到按钮时短暂保留展开状态，避免穿过两者边缘时来回收放。
    readonly property bool inside: enabled && (hostHovered || containsMouse || pressed)
    onInsideChanged: {
        if (inside) collapse.stop()
        else if (expansion > 0) collapse.restart()
    }
    onInstanceChanged: collapse.stop()
    Timer { id: collapse; interval: 110 }
    readonly property bool expanded: inside || collapse.running
    property real expansion: expanded ? 1 : 0
    property real highlight: containsMouse ? 1 : 0
    Behavior on expansion {
        NumberAnimation { duration: materials.expanded ? 215 : 180; easing.type: Easing.OutCubic }
    }
    Behavior on highlight {
        NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
    }

    readonly property real fullWidth: Math.max(statsWidth, deck.width + caption.implicitWidth + 34)
    readonly property real pad: (fullWidth - deck.width - caption.implicitWidth - 21) / 2
    implicitWidth: (deck.width + (enabled ? 25 : 12)) * (1 - expansion) + fullWidth * expansion
    implicitHeight: 23

    function mix(base, lit) {
        const a = Qt.color(base), b = Qt.color(lit)
        return Qt.rgba(a.r + (b.r - a.r) * highlight, a.g + (b.g - a.g) * highlight,
                       a.b + (b.b - a.b) * highlight, a.a + (b.a - a.a) * highlight)
    }
    Rectangle {
        anchors.fill: parent; anchors.topMargin: 1.3; anchors.bottomMargin: -1.3; radius: 6; antialiasing: true
        color: "#61010614"
    }
    Rectangle {
        anchors.fill: parent; radius: 5.7; antialiasing: true
        gradient: Gradient {
            GradientStop { position: 0; color: materials.mix("#f01f2f48", "#f139465b") }
            GradientStop { position: .43; color: materials.mix("#f0111c33", "#f11f2c46") }
            GradientStop { position: .80; color: materials.mix("#f20b162c", "#f2132137") }
            GradientStop { position: 1; color: materials.mix("#f50e1a32", "#f520303f") }
        }
        border.width: .8; border.color: materials.mix("#877788aa", "#b7e3c396")
    }
    Rectangle {
        anchors.fill: parent; anchors.margins: .75; radius: 5
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: materials.mix("#1ef6ce92", "#34ffd99e") }
            GradientStop { position: .45; color: "#00193966" }
            GradientStop { position: .84; color: "#04274167" }
            GradientStop { position: 1; color: materials.mix("#066682bc", "#0fdbcbb4") }
        }
    }
    Rectangle {
        x: 4.5; width: parent.width - 9; height: .75; y: .1
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "#005689ce" }
            GradientStop { position: .12; color: "#82ffdc93" }
            GradientStop { position: .31; color: "#448ba2c0" }
            GradientStop { position: .78; color: "#1481a3df" }
            GradientStop { position: 1; color: "#005392c4" }
        }
    }
    Rectangle {
        x: 5; width: parent.width - 10; height: .85; y: parent.height - 1.1
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "#005d90db" }
            GradientStop { position: .41; color: "#176a85e3" }
            GradientStop { position: .78; color: materials.mix("#277399b8", "#92f4cc93") }
            GradientStop { position: 1; color: "#005d97ff" }
        }
    }
    Item {
        anchors.fill: parent
        Item {
            id: deck
            x: 7 + (materials.pad - 7) * materials.expansion
            width: materials.count > 9 ? 24 : 19; height: 17; anchors.verticalCenter: parent.verticalCenter
            Rectangle {
                x: 4.5; y: 1.5; width: parent.width - 6; height: 14.5; radius: 1.7; rotation: 12 + 4 * materials.highlight
                antialiasing: true; color: "#4e4151"; border.color: "#b99b77"; border.width: .9
            }
            Rectangle {
                y: .5; width: parent.width - 5.5; height: 16; radius: 2; antialiasing: true
                gradient: Gradient {
                    GradientStop { position: 0; color: materials.mix("#514337", "#fff4cc") }
                    GradientStop { position: 1; color: materials.mix("#252233", "#edbf7f") }
                }
                border.width: .9; border.color: "#eed49d"
                Text {
                    objectName: "fieldMaterials-" + materials.instance
                    Accessible.name: "超量素材 " + text
                    text: materials.count; anchors.centerIn: parent; anchors.verticalCenterOffset: .5
                    font.family: materials.numberFamily; font.pixelSize: 13; font.weight: Font.DemiBold
                    color: materials.highlight < .35 ? "#ffe1a7" : "#281c21"
                }
            }
        }

        Item {
            x: deck.x + deck.width + 4
            width: Math.max(0, parent.width - 14 - x); height: parent.height; clip: true
            opacity: Math.min(1, Math.max(0, (materials.expansion - .46) / .5))
            Text {
                id: caption
                x: 3
                text: "查看素材"; color: materials.mix("#f1f3fa", "#f5fcff")
                font.family: "Microsoft YaHei UI"; font.pixelSize: 12; font.letterSpacing: 1; font.weight: Font.Normal
                anchors.verticalCenter: parent.verticalCenter
            }
        }
        Item {
            visible: materials.enabled
            x: parent.width - 7 - (6 + (materials.pad - 6) * materials.expansion)
            width: 7; height: 12; anchors.verticalCenter: parent.verticalCenter
            Rectangle { x: 0; y: 3.2; width: 7.4; height: 1.5; radius: .75; antialiasing: true; rotation: 45; color: materials.mix("#edce94", "#fff2bf") }
            Rectangle { x: 0; y: 7.5; width: 7.4; height: 1.5; radius: .75; antialiasing: true; rotation: -45; color: materials.mix("#edce94", "#fff2bf") }
        }
    }
}
