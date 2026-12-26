import QtQuick
import "Theme.js" as Theme

Column {
    id: tree
    required property var branches
    required property ListView viewport
    readonly property bool tight: width<160
    readonly property int size: tight ? 20 : 23
    function zone(n) {
        if(n&128)return "素材"
        return ({1:"卡组",2:"手卡",4:"场上",8:"场上",16:"墓地",32:"除外",64:"额外"})[n] || ""
    }
    Repeater {
        model: tree.branches.length
        delegate: Item {
            id: line
            required property int index
            readonly property var entry: tree.branches[index] || ({})
            readonly property var cards: entry.cards || []
            readonly property bool hiddenCards: cards.length>0 && !cards.some(c=>!!c)
            readonly property bool route: !!tree.zone(entry.from) && !!tree.zone(entry.to)
                && (entry.why==="费用" || (hiddenCards && cards.length===1 && (entry.to!==2 || !!entry.why)))
            readonly property string action: entry.kind==="selection" ? (entry.label || "").replace(/^已选择：/,"")
                : entry.why || (route ? "结果" : entry.label || "")
            readonly property bool stacked: cards.length===1 && !!cards[0] && !!action
                && width-verb.x-verb.width-tree.size-14<52
            width: tree.width
            height: (stacked ? verb.height+arts.height+2 : Math.max(tree.size,arts.height,verb.height))+4
            Rectangle {
                width: 1; y: -3
                height: (line.index===tree.branches.length-1 ? Math.round(line.height/2) : line.height)+3
                color: Theme.borderSoft
            }
            Rectangle {
                y: Math.round(parent.height/2); height: 1
                width: tree.tight ? 7 : 11; color: Theme.borderSoft
            }
            Text {
                id: verb
                x: tree.tight ? 10 : 16
                y: line.stacked ? 2 : (line.height-height)/2
                width: line.cards.length ? Math.min(implicitWidth,48) : parent.width-x
                text: line.action; textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere
                color: Theme.secondary; font.pixelSize: 12
            }
            Flow {
                id: arts
                x: line.stacked || !line.action ? verb.x : verb.x+verb.width+(tree.tight ? 4 : 9)
                width: Math.max(1,line.width-x)
                y: line.stacked ? verb.y+verb.height+2 : (line.height-height)/2
                spacing: 4
                Repeater {
                    model: line.cards.length
                    delegate: HistoryCard {
                        required property int index
                        viewport: tree.viewport
                        size: tree.size
                        code: line.cards[index] || 0
                        previewContext: line.entry.cardRefs?.[index] || null
                        nameWidth: code && line.cards.length===1 ? Math.max(0,arts.width-size-7) : 0
                    }
                }
                Text {
                    visible: !!text
                    text: line.route ? tree.zone(line.entry.from)+" → "+tree.zone(line.entry.to) : ""
                    height: tree.size; verticalAlignment: Text.AlignVCenter
                    color: Theme.secondary; font.pixelSize: 12
                }
            }
        }
    }
}
