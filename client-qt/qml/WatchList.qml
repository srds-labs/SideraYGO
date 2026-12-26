import QtQuick
import QtQuick.Controls
import "Theme.js" as Theme

AnimatedDialog {
    id:dialog
    objectName:"ladderWatchList"
    property var feed:client.mycard.ladder
    property bool rankedOnly:false
    readonly property var games:visible?feed.games:[]
    readonly property int ranked:games.filter(g=>g.priority>0).length
    signal selected(var game)
    modal:true
    width:Math.min(820,parent.width-40)
    height:Math.min(626,parent.height-40)
    title:"天梯观战  ·  MyCard 竞技"
    onAboutToShow: client.mycard.ladder.refreshRooms()
    onClosed:{search.clear();rankedOnly=false}
    component LabelText: Text {
        color:Theme.text;textFormat:Text.PlainText;font.pixelSize:16
        verticalAlignment:Text.AlignVCenter;horizontalAlignment:Text.AlignHCenter
        elide:Text.ElideRight
    }
    contentItem:Item {
        IconAction {anchors.right:parent.right;y:-48;text:"关闭";symbol:"close";onClicked:dialog.close()}
        Row {
            spacing:12
            Repeater {
                model:2
                delegate: Item {
                    required property int index
                    readonly property bool current:dialog.rankedOnly===(index===1)
                    width:122;height:42
                    LabelText {
                        anchors.fill:parent;font.bold:parent.current;color:parent.current?Theme.own:Theme.secondary
                        text:parent.index?"前百参与  "+dialog.ranked:"全部  "+dialog.games.length
                    }
                    Rectangle {anchors.horizontalCenter:parent.horizontalCenter;y:41;width:40;height:2;color:Theme.own;visible:parent.current}
                    MouseArea {anchors.fill:parent;cursorShape:Qt.PointingHandCursor;onClicked:dialog.rankedOnly=!!parent.index}
                }
            }
        }
        SearchInput {id:search;objectName:"watchSearch";width:256;anchors.right:parent.right;placeholderText:"搜索玩家昵称"}
        ListView {
            id:list
            objectName:"watchMatches"
            anchors.fill:parent;anchors.topMargin:54;clip:true
            readonly property var filtered: {
                const keyword=search.text.toLowerCase().trim()
                return dialog.games.filter(g=>(!dialog.rankedOnly||g.priority>0)
                    && g.sides.some(s=>s.name.toLowerCase().includes(keyword)))
            }
            model:filtered.length
            ScrollBar.vertical:ScrollBar {policy:list.contentHeight>list.height?ScrollBar.AlwaysOn:ScrollBar.AlwaysOff}
            delegate: Item {
                id:game
                required property int index
                readonly property var modelData:list.filtered[index] ?? {sides:[]}
                width:list.width-12;height:70
                readonly property real mid:(width-100)/2
                Rectangle {anchors.fill:parent;radius:5;color:action.containsMouse?"#40376d9c":"transparent"}
                Rectangle {width:parent.width;height:1;color:Theme.glassLine}
                LabelText {x:game.mid-24;width:48;height:70;text:"VS";color:Theme.muted;font.bold:true}
                Repeater {
                    model:game.modelData.sides
                    delegate: Item {
                        required property int index
                        required property var modelData
                        x:index?game.mid+34:0;width:game.mid-34;height:70
                        LabelText {
                            x:parent.index?0:84;width:parent.width-84;height:70
                            horizontalAlignment:parent.index?Text.AlignLeft:Text.AlignRight
                            text:parent.modelData.name
                        }
                        LabelText {
                            x:parent.index?parent.width-80:0;width:80;height:70
                            text:parent.modelData.rank?"#"+parent.modelData.rank+"\n"+parent.modelData.score+" D.P":""
                            color:"#ffdb96";font.pixelSize:14
                        }
                    }
                }
                WatchEye {x:parent.width-77;y:25}
                LabelText {x:parent.width-52;height:70;text:"观战";color:Theme.own}
                MouseArea {
                    id:action;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor
                    property var chosen
                    onPressed: chosen=game.modelData
                    onClicked: {
                        // 刷新时列表可能换行，只允许进入按下时看见的对局。
                        if(!chosen || chosen.id!==game.modelData.id)return
                        const selected=chosen
                        dialog.close()
                        dialog.selected(selected)
                    }
                }
            }
            LabelText {anchors.centerIn:parent;visible:!list.count;text:dialog.feed.roomStatus||"没有符合条件的对局";color:Theme.secondary}
        }
    }
}
