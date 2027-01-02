import QtQuick
import QtTest
import "../../qml" as App

Item {
    width: 1100; height: 760
    QtObject {
        id: mockSession
        property var info: ({match:false,finished:false})
        property bool resultPending: false
        property bool finalResultPending: false
        property bool practiceMode: false
        property bool observer: false
        property int confirmations: 0
        function confirmResult() { ++confirmations; resultPending=false }
    }
    App.DuelResultDialog { id: result; session: mockSession; matchRating: ({}); parent: host }
    Item { id: host; width: 1100; height: 760 }
    App.WaitHeading { id: waiting; title: "等待对手更换备牌"; cards: true }
    App.DuelRibbon { id: ribbon; anchors.centerIn: parent }
    TestCase {
        name: "DuelResult"
        when: windowShown
        function init() {
            mockSession.resultPending=false
            mockSession.finalResultPending=false
            mockSession.practiceMode=false
            mockSession.observer=false
            mockSession.confirmations=0
            mockSession.info={finished:true,winner:0,match:true,gameNumber:3,ownWins:2,opponentWins:1,
                ownName:"玩家一",opponentName:"玩家二",winReason:1}
            result.matchRating={}
        }
        function cleanup() { result.close(); mockSession.resultPending=false }
        function test_serverConfirmsFinalWhileOpen() {
            compare(typeof client.session.finalResultPending,"boolean")
            mockSession.resultPending=true
            tryCompare(result,"opened",true)
            verify(result.roundOnly,"两胜仍不能提前当作整场结束")
            verify(!result.celebrating)
            compare(result.background.spread,1)
            compare(result.title,"本局胜利")
            result.matchRating={delta:12.5}
            verify(!result.rated,"未确认整场结束不显示积分")
            const roundHeight=result.height
            mockSession.finalResultPending=true
            tryCompare(result,"roundOnly",false)
            compare(result.title,"比赛胜利")
            verify(result.celebrating)
            verify(result.rated)
            compare(findChild(result.contentItem,"duelResultDelta").text,"+12.50")
            tryCompare(result.background,"spread",1)
            tryVerify(()=>result.height>roundHeight)
            verify(result.width<=host.width && result.height<=host.height)
            mouseClick(findChild(result.footer,"confirmDuelResult"))
            compare(mockSession.confirmations,1)
            tryCompare(result,"visible",false)
        }
        function test_finalUsesMatchScore() {
            mockSession.info=Object.assign({},mockSession.info,{winner:2,ownWins:0,opponentWins:1,draws:2})
            mockSession.resultPending=true
            mockSession.finalResultPending=true
            tryCompare(result,"opened",true)
            compare(result.title,"比赛败北")
            compare(result.outcome,1)
            mockSession.observer=true
            compare(result.title,"玩家二 获胜")
            mockSession.info=Object.assign({},mockSession.info,{winner:0,ownWins:1,draws:1})
            compare(result.title,"比赛平局")
            // 第二局特殊胜利可在 1:1 时直接结束比赛。
            mockSession.info=Object.assign({},mockSession.info,{gameNumber:2,draws:0})
            compare(result.title,"玩家一 获胜")
            mockSession.info=Object.assign({},mockSession.info,{finished:false})
            compare(result.title,"对局结束")
        }
        function test_roundDefeat() {
            mockSession.info=Object.assign({},mockSession.info,{winner:1,gameNumber:1,ownWins:0,opponentWins:1})
            mockSession.resultPending=true
            tryCompare(result,"opened",true)
            compare(result.title,"本局败北")
        }
        function test_singleAndPractice() {
            mockSession.info=Object.assign({},mockSession.info,{match:false,winner:2})
            mockSession.resultPending=true
            tryCompare(result,"opened",true)
            verify(!result.roundOnly && !result.showScore)
            compare(result.title,"平局")
            mockSession.practiceMode=true
            mockSession.resultPending=false
            verify(result.pending)
            verify(!result.modal)
        }
        function test_replayBannerAndLiveDismissal() {
            mockSession.info=Object.assign({},mockSession.info,{match:false,winner:1})
            mockSession.resultPending=true
            tryCompare(result,"opened",true)
            ribbon.play({style:"result",winner:1,text:"败北\n基本分变成0",duration:750,playbackRate:2})
            tryVerify(()=>ribbon.visible && ribbon.blocking)
            compare(ribbon.duration,750)
            compare(ribbon.text,"败北\n基本分变成0")
            const heading=findChild(ribbon,"replayResultHeading")
            verify(heading.visible)
            compare(heading.title,"我方败北")
            compare(heading.reason,"基本分变成0")
            compare(ribbon.width,result.width)
            compare(heading.title,result.title)
            compare(heading.accent,result.accent)
            compare(findChild(heading,"duelResultTitle").font.pixelSize,
                    findChild(result.contentItem,"duelResultTitle").font.pixelSize)
            verify(!findChild(ribbon,"duelBannerTitle").visible)
            ribbon.play({style:"result",winner:1,winnerName:"星河",text:"败北\n投降",duration:750})
            compare(heading.title,"星河 获胜")
            compare(heading.reason,"投降")
            ribbon.play({style:"result",winner:2,text:"平局",duration:750})
            compare(heading.title,"平局")
            compare(heading.reason,"")
            compare(ribbon.accent,heading.accent)
            ribbon.play({style:"result",winner:0,text:"胜利",duration:0})
            verify(!ribbon.visible && !ribbon.blocking)
            compare(ribbon.chainOpacity,1)
        }
        function test_transientBanners() {
            const background=findChild(ribbon,"duelBannerBackground")
            const title=findChild(ribbon,"duelBannerTitle")
            try {
                for(const event of [{text:"决斗开始",resetOverlays:true},{text:"投掷硬币：正面 · 反面"},
                                    {text:"投掷骰子：3 · 6 · 1"},{text:"已选择：特殊召唤"}]) {
                    ribbon.play(event)
                    tryCompare(ribbon,"opacity",1)
                    verify(background.visible && !background.framed && background.openSides)
                    verify(!title.truncated && title.contentWidth<=background.width)
                    verify(background.width+2*background.reach<=ribbon.width)
                    compare(title.text,event.text)
                }
                compare(title.fontInfo.pixelSize,23)
                const text="已选择：从卡组把一张同名卡加入手卡，然后洗切卡组"
                ribbon.play({text,duration:3000})
                tryCompare(ribbon,"opacity",1)
                for (const w of [620,340,920]) {
                    ribbon.maximumWidth=w
                    tryVerify(()=>w === 340 ? title.lineCount>1 : title.lineCount===1)
                    verify(!title.truncated && title.contentWidth<=title.width)
                    verify(background.openSides && !background.framed)
                    if (w === 340) compare(title.fontInfo.pixelSize,17)
                    else verify(title.fontInfo.pixelSize>=17 && title.fontInfo.pixelSize<23)
                }
                ribbon.maximumWidth=1200
                ribbon.play({text:text+"。那之后，从自己墓地选择一只怪兽特殊召唤。"})
                tryCompare(ribbon,"opacity",1)
                compare(title.fontInfo.pixelSize,17)
                verify(title.lineCount===1 && !title.truncated)
                ribbon.maximumWidth=340
                tryVerify(()=>title.lineCount>1 && !title.truncated)
                tryVerify(()=>background.framed && !background.openSides)
                ribbon.play({style:"phase",phase:4,text:"主要阶段 1"})
                tryCompare(ribbon,"opacity",1)
                verify(!background.visible)
            } finally {
                ribbon.maximumWidth=Qt.binding(()=>ribbon.parent.width-24)
                ribbon.clear()
            }
        }
        function test_waitBeamFollowsTitleWidth() {
            const beam=findChild(waiting,"waitHeadingBeam")
            waiting.visible=false
            try {
                // 固定行程，模拟相同一帧内换成更短的重连标题。
                for (const progress of [0,0.5,1]) {
                    beam.progress=progress
                    for (const title of ["等待对手更换备牌","正在重连"]) {
                        waiting.title=title
                        tryVerify(()=>waiting.width>0 && Math.abs(beam.parent.width-waiting.width)<1)
                        const left=beam.mapToItem(waiting,0,0).x
                        verify(left>=-0.5 && left+beam.width<=waiting.width+0.5)
                        fuzzyCompare(left,progress*(waiting.width-beam.width),0.5)
                    }
                }
            } finally {
                waiting.title="等待对手更换备牌"
                waiting.visible=true
            }
        }
        function test_waitingUsesSingleLineBackground() {
            const bg=findChild(waiting,"waitHeadingBackground")
            verify(bg.visible)
            verify(!bg.framed)
            verify(bg.width>waiting.width && bg.height>waiting.height)
            waiting.cards=false
            verify(!bg.visible,"已有网络等待面板不再叠加背景")
            waiting.cards=true
        }
    }
}
