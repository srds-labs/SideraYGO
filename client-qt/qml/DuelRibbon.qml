import QtQuick
import "Theme.js" as Theme

Item {
    id: notice
    property point center
    property bool docked: false
    property bool occupied: false
    property string text: ""
    property string subtitle: ""
    property color accent: Theme.own
    property bool phase: false
    property bool result: false
    property bool opening: false
    property bool light: false
    property int duration: 500
    property real rate: 1
    property real slide: 0
    property real chainOpacity: 1
    readonly property int enterTime: Math.round(phase ? duration*0.23 : Math.min(100/rate,duration/4))
    readonly property int exitTime: Math.round(phase ? duration*0.27 : resultKind ? 180 : Math.min(180/rate,duration/4))
    property int resultKind: 0
    property var pages: []
    property int page: 0
    readonly property int readTime: Math.max(0,duration-enterTime-exitTime)
    property real fade: 0
    property double fadeAfter: 0
    // 入场最后一帧可能跨过停留段的起点。从文字完全亮起的这一帧计时，
    // 只在原有淡出段内补齐差额，阶段和录像仍按原时间线播放。
    onFadeChanged: {
        if(fade===0)fadeAfter=0
        else if(fade===1 && resultKind)fadeAfter=Date.now()+readTime
    }
    property bool interruptible: false
    readonly property bool playing: timeline.running
    readonly property bool blocking: playing && !interruptible
    property real phaseUnit: 1
    x: center.x-width/2
    y: center.y-height/2
    property real maximumWidth: parent.width-24
    property real maximumHeight: parent.height
    // 选择结果先在常用行宽内缩字。到达下限后才放宽光带，仍放不下再换行。
    readonly property bool selection: !docked && !phase && !result && text.startsWith("已选择：")
    component SelectionMeasure: TextMetrics {
        text: notice.selection ? notice.text : ""
        font.weight: Font.ExtraBold
        font.letterSpacing: 1
    }
    SelectionMeasure { id: smallest; font.pixelSize: 17 }
    SelectionMeasure { id: normal; font.pixelSize: 23 }
    readonly property real selectionWidth: Math.min(Math.ceil(normal.advanceWidth),Math.max(480,Math.ceil(smallest.advanceWidth)))
    width: Math.min(maximumWidth,result ? 432 : phase ? announcement.implicitWidth
        : Math.max(300,(selection ? selectionWidth : heading.implicitWidth)+(docked ? 280 : 164)))
    height: Math.min(maximumHeight,result ? replayHeading.implicitHeight+44 : phase ? announcement.implicitHeight : Math.max(62,words.height+18))
    enabled: false
    visible: opacity>0
    opacity: fade>0 && fadeAfter && Date.now()<fadeAfter ? 1 : fade
    onOccupiedChanged: if (occupied && interruptible) clear()
    function stopText() {
        restoreChain.stop()
        timeline.stop()
        fade=0
    }
    function clear() {
        stopText()
        chainOpacity=1
    }
    function play(event) {
        stopText()
        resultKind=event.resultKind || 0
        pages=event.pages || []
        page=0
        rate=event.playbackRate || 1
        phase=event.style==="phase"
        result=event.style==="result"
        opening=!phase && !result && !!event.resetOverlays
        if (result && event.duration===0) return clear()
        interruptible=phase || event.hold===0
        light=false
        text=event.text
        subtitle=""
        accent=Theme.own
        if (phase) {
            const p=event.phase
            // 兼容直接进入战斗步骤的录像。伤害计算后回到战斗步骤不重复播报。
            if (p===16 && (event.previousPhase & 0xf8)) return clear()
            subtitle=({1:"DRAW PHASE",2:"STANDBY PHASE",4:"MAIN PHASE 1",8:"BATTLE PHASE",
                       16:"BATTLE PHASE",256:"MAIN PHASE 2",512:"END PHASE"})[p] || ""
            if (!subtitle) return clear()
            light=p===1 || p===2 || p===512
            if (p===8 || p===16) text="战斗阶段"
            announcement.code=p
            announcement.away=event.turnPlayer===1
            announcement.firstTurn=event.previousPhase===0 ? event.turn || 0 : 0
            const ms=({1:820,2:570,4:735,8:800,16:800,256:735,512:630})[p]
            duration=event.tableTiming ? event.duration : Math.round(ms/rate)
        } else {
            duration=event.duration ?? 500
            if (result) {
                replayHeading.outcome=event.winner
                replayHeading.winnerName=event.winnerName || ""
                const split=text.indexOf("\n")
                replayHeading.reason=split<0 ? "" : text.slice(split+1)
                accent=replayHeading.accent
            } else if (event.resetOverlays) accent=Theme.gold
        }
        if (occupied && interruptible) return clear()
        timeline.start()
    }
    PhaseAnnouncement {
        id: announcement
        anchors.fill: parent
        visible: notice.phase
        unit: notice.phaseUnit
        heading: notice.text
        caption: notice.subtitle
        light: notice.light
        slide: notice.slide
    }
    DockAccent {
        visible: !notice.phase && !notice.result && notice.docked
        anchors.centerIn: parent
        width: Math.max(heading.contentWidth,caption.contentWidth)+48
        ink: notice.accent
        reach: Math.max(12,(notice.width-width)/2)
        progress: 1-notice.slide*0.88
        opacity: notice.light ? 0.65 : 1
    }
    DuelPromptGlass {
        id: bannerGlass
        objectName: "duelBannerBackground"
        visible: !notice.phase && !notice.docked && !notice.result
        // 保留播报的避让宽度，渐隐只占文字外侧的留白。
        anchors.centerIn: parent
        width: Math.max(0, parent.width - 120)
        openSides: height < 120
        height: parent.height
        transform: Scale {
            origin.x: bannerGlass.width/2
            xScale: 1-Math.max(0, notice.slide)*0.14
        }
    }
    ResultFrame {
        visible: notice.result
        anchors.fill: parent
        accent: notice.accent
    }
    ResultHeading {
        id: replayHeading
        objectName: "replayResultHeading"
        visible: notice.result
        anchors.centerIn: parent
        width: Math.max(0, parent.width-48)
        outcome: -1
        reason: ""
    }
    Column {
        id: words
        visible: !notice.phase && !notice.result
        anchors.centerIn: parent
        width: Math.max(0,parent.width-(notice.docked ? 90 : 160))
        spacing: notice.docked ? 5 : 1
        Text {
            id: heading
            objectName: "duelBannerTitle"
            width: parent.width
            text: notice.result ? "" : notice.text
            textFormat: Text.PlainText
            horizontalAlignment: Text.AlignHCenter
            // 选择光带在未受限时总能放下最小字号。只比较上限，避免切换提示时从自身字宽反推字号。
            readonly property bool multiline: notice.selection && smallest.advanceWidth > notice.maximumWidth-160
            font.pixelSize: notice.docked ? (notice.light ? 34 : notice.subtitle ? 44 : 32)
                : notice.opening ? 26 : multiline ? smallest.font.pixelSize : normal.font.pixelSize
            fontSizeMode: notice.docked && !notice.subtitle ? Text.Fit
                : notice.selection && !multiline ? Text.HorizontalFit : Text.FixedSize
            minimumPixelSize: notice.selection ? smallest.font.pixelSize : 22
            font.weight: Font.ExtraBold
            font.letterSpacing: notice.opening ? 3 : 1
            color: "#f8fcff"
            style: Text.Raised
            styleColor: "#050b19"
            wrapMode: notice.selection && !multiline ? Text.NoWrap : Text.Wrap
            maximumLineCount: Math.max(1,Math.floor((notice.maximumHeight-18-(notice.subtitle ? 20 : 0))/lineMetrics.lineSpacing))
            elide: Text.ElideRight
            FontMetrics { id: lineMetrics; font: heading.font }
        }
        Text {
            width: parent.width
            id: caption
            visible: text.length>0
            text: notice.subtitle
            font.family: numbers.name
            font.pixelSize: notice.docked ? (notice.light ? 15 : 18) : notice.light ? 11 : 13
            font.letterSpacing: 3
            font.weight: Font.DemiBold
            horizontalAlignment: Text.AlignHCenter
            color: notice.accent
            FontLoader { id: numbers; source: "art/Oxanium.ttf" }
        }
    }
    SequentialAnimation {
        id: timeline
        objectName: "ribbonTimeline"
        loops: Math.max(1,notice.pages.length)
        onFinished: restoreChain.start()
        ParallelAnimation {
            NumberAnimation { target: notice; property: "chainOpacity"; to: 0; duration: Math.round(notice.enterTime*0.58) }
            SequentialAnimation {
                PauseAnimation { duration: notice.phase ? 0 : Math.round(notice.enterTime*0.4) }
                NumberAnimation { target: notice; property: "fade"; from: 0; to: 1; duration: notice.phase ? notice.enterTime : Math.round(notice.enterTime*0.6) }
            }
            NumberAnimation { target: notice; property: "slide"; from: 1; to: 0; duration: notice.enterTime; easing.type: Easing.OutCubic }
        }
        // 连续播报切换倍速时，时长和进出场的绑定分次刷新。
        PauseAnimation { duration: notice.readTime }
        ParallelAnimation {
            NumberAnimation { target: notice; property: "fade"; to: 0; duration: notice.exitTime }
            NumberAnimation { target: notice; property: "slide"; to: notice.phase ? -0.6 : 0; duration: notice.exitTime; easing.type: Easing.InQuad }
        }
        // 只在完全透明时换页，整批结束前保持播放状态。
        ScriptAction { script: {
            if(notice.page+1<notice.pages.length)notice.text=notice.pages[++notice.page]
        } }
    }
    // 下一条录像消息可能在 blocking 解除后的下一帧才送达。收尾不占用消息队列。
    SequentialAnimation {
        id: restoreChain
        PauseAnimation { duration: Math.round(100/notice.rate) }
        NumberAnimation { target: notice; property: "chainOpacity"; to: 1; duration: Math.round(80/notice.rate) }
    }
}
