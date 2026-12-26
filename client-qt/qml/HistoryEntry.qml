import QtQuick
import QtQuick.Controls
import "Theme.js" as Theme

Item {
    id: row
    required property var modelData
    property bool expanded: false
    // 有序号的列表只把序号交给委托，结算或公开卡片时原位读取新内容。
    readonly property var event: typeof modelData === "number" ? ListView.view?.bySerial?.[modelData] || ({})
        : typeof modelData === "string" ? {label:modelData} : modelData
    readonly property string kind: event.kind || ""
    readonly property bool turn: kind==="turn"
    readonly property bool phase: kind==="phase"
    readonly property bool chain: kind==="chain"
    readonly property bool tight: width<186
    readonly property int gap: tight ? 4 : expanded ? 8 : 6
    readonly property int size: expanded ? 36 : width<143 ? 24 : tight ? 28 : 32
    readonly property color ink: event.side===0 ? Theme.own : event.side===1 ? Theme.opponent : Theme.muted
    property bool spectating: false
    readonly property string who: event.side===0 || event.side===1 ? sideName(event.side) : ""
    function sideName(side) {
        return spectating ? (side ? "上方" : "下方") : (side ? "对方" : "我方")
    }
    readonly property bool effectDraw: kind==="draw" && !!event.source
    readonly property bool source: chain || kind==="attack" || kind==="miss" || kind==="negate" || effectDraw
    readonly property bool leadCard: !expanded && !source && event.cards?.length===1
    readonly property bool grouped: !expanded && (chain || leadCard || effectDraw || (source && !event.cards?.length))
    readonly property var cards: grouped ? [] : event.cards || []
    readonly property var branches: !grouped ? [] : effectDraw && event.cards?.length
        ? [{cards:event.cards,cardRefs:event.cardRefs}] : event.branches || []
    readonly property bool hasFrom: expanded && (kind==="move" || kind==="summon" || kind==="set") && !!zoneName(event.from)
    readonly property bool life: event.lp!==undefined
    readonly property int prefix: expanded ? 76 : 19
    readonly property string verb: {
        if(grouped && event.invalid)return event.result || "无效"
        if(grouped && chain)return ([2,16,32,64].includes(event.from) && !tight ? zoneName(event.from) : "")+"发动"
        if(tight && kind==="attack")return cards.length ? "" : "直攻"
        if(chain && !cards.length && event.from===2 && !tight)return "手卡发动"
        if(kind==="move" && event.why)return event.why+(expanded ? "·" : "")+event.label
        if(kind==="summon" && event.pending)return event.label+"中"
        return event.label || ""
    }
    function zoneName(n) {
        if(n&128)return "素材"
        return ({1:"卡组",2:"手卡",4:"场上",8:"场上",16:"墓地",32:"除外",64:"额外"})[n] || ""
    }
    function symbol() {
        if(kind==="swap")return "swap"
        if(kind==="attack")return "history-attack"
        if(kind==="summon")return "history-summon"
        if(kind==="draw" || event.to===2)return "history-hand"
        if(event.to===32)return "history-ban"
        if(event.to===16)return "history-grave"
        if(life)return "history-life"
        return "history-card"
    }
    width: Math.max(0,ListView.view.width-12)
    readonly property bool damageBelow: life && kind==="attack" && !expanded
        && result.x < origin.x+size+gap+verbText.implicitWidth+(grouped ? 76 : verbText.after+gap)
    readonly property real rightEdge: damageBelow ? width : result.x-(life && grouped ? gap : 0)
    // 窄栏把动作移到卡名下方，避免长名称只剩一两个字的列宽。
    readonly property real nameSpace: rightEdge-origin.x-size-7
    readonly property bool verbBelow: grouped && nameSpace-verbText.implicitWidth-5<60
    readonly property real verbHeight: verbBelow ? verbText.implicitHeight+2 : 0
    readonly property bool chainStart: !expanded && !!event.chainStart
    readonly property int heading: chainStart ? 24 : 0
    readonly property real bodyHeight: Math.max(origin.height+verbHeight+(branches.length ? 9 : 14),actions.height+10,verbText.implicitHeight+8)
    height: turn ? 37 : phase ? 31 : heading+bodyHeight+(damageBelow ? result.height : 0)
            +(branches.length ? tree.height+6 : 0)
    Rectangle {
        anchors.fill: parent; anchors.topMargin: row.turn ? 3 : 0; anchors.bottomMargin: row.turn ? 3 : 0
        radius: 5
        color: row.turn ? Qt.alpha(row.ink,0.12) : hover.hovered ? Theme.buttonHover
             : row.expanded && row.chain ? Qt.alpha(Theme.canvas,0.35) : "transparent"
    }
    HoverHandler {id:hover}
    Rectangle {
        width: parent.width; height: 1; y: row.expanded ? parent.height-1 : 0
        color: Theme.borderSoft; opacity: 0.6
        visible: !row.turn && !row.phase && (!row.chain || (!row.expanded && !row.chainStart && row.event.number===1))
    }
    Text {
        anchors.right: parent.right; anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        visible: row.turn && !row.expanded && x>turnTitle.x+turnTitle.width+6
        text: row.event.phaseName || ""; font.pixelSize: 12; color: Theme.secondary
    }
    Text {
        id: turnTitle
        visible: row.turn
        x: 7; anchors.verticalCenter: parent.verticalCenter
        text: row.turn ? (row.expanded || row.event.game>1 ? "第 "+row.event.game+" 局  " : "")
              +"第 "+row.event.turn+" 回合  "+row.who : ""
        font.pixelSize: row.tight ? 12 : 14; font.weight: Font.DemiBold
        color: row.ink
    }
    Item {
        width: parent.width; height: row.phase ? parent.height : row.heading
        visible: row.phase || row.chainStart
        Text {
            id: phaseName; anchors.centerIn: parent
            text: row.phase ? row.verb : "连锁"
            font.pixelSize: 13; font.weight: Font.DemiBold
            color: text==="战斗阶段" ? Theme.gold : Theme.secondary
        }
        Rectangle { x: 4; y: parent.height/2; height: 1; width: Math.max(0,phaseName.x-14);color:Qt.alpha(phaseName.color,0.32) }
        Rectangle { anchors.right:parent.right;anchors.rightMargin:4;y:parent.height/2;height:1;width:Math.max(0,phaseName.x-14);color:Qt.alpha(phaseName.color,0.32) }
    }
    Item {
        y: row.heading
        width: parent.width; height: row.bodyHeight; visible: !row.turn && !row.phase
        Text {
            visible: row.expanded
            x: 3; anchors.verticalCenter: parent.verticalCenter
            text: row.who
            color: row.ink; font.pixelSize: 13
        }
        Item {
            x: row.expanded ? 39 : 0
            width: row.expanded ? 24 : row.prefix; height: parent.height
            readonly property bool numbered: row.chain || (row.expanded && !!row.event.number)
            Rectangle {
                visible: parent.numbered
                anchors.centerIn: parent
                width: row.expanded ? 22 : 19; height: width; radius: width/2
                color: Theme.panelRaised
                border.color: row.event.resolving ? Theme.gold : row.ink
                Text {
                    anchors.centerIn: parent
                    text: row.event.number || ""
                    font.pixelSize: 13; font.bold: true; color: row.ink
                }
            }
            Rectangle {
                anchors.centerIn: parent
                visible: !parent.numbered && !row.expanded
                width: 6; height: 6; radius: 3; color: row.ink
            }
            ControlIcon {
                anchors.centerIn: parent
                width: 19; height: 19; visible: !parent.numbered && row.expanded
                ink: row.ink; kind: row.symbol()
            }
        }
        HistoryCard {
            id: origin
            viewport: row.ListView.view
            x: row.prefix+row.gap; anchors.verticalCenter: parent.verticalCenter
            visible: row.source || row.leadCard
            code: row.leadCard ? row.event.cards?.[0] || 0 : row.event.source || 0
            previewContext: row.leadCard ? row.event.cardRefs?.[0] || null
                : row.event.sourceRef || (row.effectDraw ? null : {player:row.event.side,instance:row.event.instance})
            size: row.size
            anchors.verticalCenterOffset: -row.verbHeight/2
            nameWidth: row.grouped ? Math.max(0,row.nameSpace-(row.verbBelow ? 0 : verbText.implicitWidth+5))
                : row.expanded && row.source && !row.cards.length ? 176 : 0
            opacity: row.event.invalid ? 0.68 : 1
        }
        Text {
            id: fromZone
            x: row.expanded ? origin.x : origin.x+origin.width+row.gap
            anchors.verticalCenter: parent.verticalCenter
            visible: row.hasFrom
            text: row.zoneName(row.event.from); font.pixelSize: 13; color: Theme.muted
        }
        ControlIcon {
            id: arrow
            visible: row.hasFrom || (row.source && !!row.cards.length && (!row.tight || !row.verb))
            x: row.hasFrom ? fromZone.x+fromZone.width+5 : verbText.x+verbText.width+4
            anchors.verticalCenter: parent.verticalCenter
            width: 16; height: 14; kind: "forward"; ink: Theme.muted
        }
        Text {
            id: verbText
            readonly property real start: row.hasFrom ? fromZone.x+fromZone.width+arrow.width+10
                : row.source ? origin.x+origin.width+row.gap : origin.x
            x: row.verbBelow ? origin.x+origin.size+7 : row.grouped ? row.rightEdge-implicitWidth : start
            anchors.verticalCenterOffset: row.verbBelow ? (origin.height+2)/2 : 0
            anchors.verticalCenter: parent.verticalCenter
            readonly property int after: row.cards.length ? row.size+row.gap+(row.source && arrow.visible ? arrow.width+4 : 0) : 0
            width: row.verbBelow ? Math.max(1,row.nameSpace) : row.grouped ? implicitWidth : Math.max(0,Math.min(implicitWidth, row.rightEdge-start-after))
            text: row.turn || row.phase ? "" : row.verb
            textFormat: Text.PlainText
            color: row.event.resolving ? Theme.gold : row.kind==="negate" || (row.grouped && row.event.invalid) ? Theme.opponent
                   : row.grouped ? row.ink : Theme.text
            wrapMode: Text.WrapAnywhere
            font.pixelSize: row.tight || row.grouped ? 12 : 14
        }
        Flow {
            id: actions
            x: (row.source && arrow.visible ? arrow.x+arrow.width : verbText.x+verbText.width)+row.gap
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(1,row.rightEdge-x)
            spacing: row.tight ? 3 : 5
            Repeater {
                model: row.cards.length
                delegate: HistoryCard {
                    required property int index
                    viewport: row.ListView.view
                    code: row.cards[index] || 0
                    previewContext: row.event.cardRefs?.[index] || null
                    size: row.size
                    nameWidth: !row.source && row.cards.length===1 && code ? Math.max(0,actions.width-row.size-7) : 0
                }
            }
        }
        Row {
            id: result
            anchors.right: parent.right; anchors.rightMargin: row.grouped ? 0 : row.tight ? 1 : 3
            y: row.damageBelow ? parent.height-4 : (parent.height-height)/2
            spacing: 3
            ControlIcon {
                anchors.verticalCenter: parent.verticalCenter
                visible: !!row.event.invalid || !!row.event.done
                width: row.grouped ? 19 : 17; height: 17; ink: row.event.invalid ? Theme.opponent : Theme.increased
                kind: row.event.invalid ? "close" : "history-ok"
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: !!row.event.invalid && row.expanded
                text: row.expanded && row.event.result ? row.event.result : "无效"
                color: Theme.opponent; font.pixelSize: 13
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: row.life
                text: !row.life ? "" : (row.expanded && row.kind==="attack" ? row.sideName(row.event.recipient)+" " : "")
                     + (row.event.amount ? (row.event.amount>0 ? "+" : "−")+Math.abs(row.event.amount) : row.event.lp)
                     + (row.expanded && row.event.amount ? "  →  "+row.event.lp : "")
                color: row.event.amount>0 ? Theme.increased : row.event.amount<0 ? Theme.opponent : Theme.text
                font.pixelSize: row.tight ? 13 : 16; font.weight: Font.DemiBold
            }
        }
    }
    HistoryBranches {
        id: tree
        viewport: row.ListView.view
        x: row.tight ? 13 : 19
        y: row.heading+row.bodyHeight
        width: row.width-x
        branches: row.branches
    }
}
