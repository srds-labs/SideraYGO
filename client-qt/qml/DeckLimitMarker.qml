import QtQuick
import "Theme.js" as Theme

Rectangle {
    property int limit: 3
    visible: limit < 3
    width: Math.min(21, Math.max(15, Math.round(parent.width * 0.34)))
    height: width
    radius: width / 2
    color: limit === 0 ? Theme.error : Theme.gold
    border.color: Theme.input
    Text {
        anchors.centerIn: parent
        text: parent.limit === 0 ? "⊘" : String(parent.limit)
        color: Theme.primaryInk
        font.pixelSize: Math.round(parent.width * 0.7)
        font.bold: true
    }
}
