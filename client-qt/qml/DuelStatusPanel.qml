import "Theme.js" as Theme
import QtQuick
import QtQuick.Controls

Item {
    id: status
    property var info: ({})
    property bool live: false
    property bool homeProfile: false
    property real homeScale: 1
    property real effectScale: 1
    property bool practiceMode: false
    property bool arenaSpectator: false
    property bool embedded: false
    property bool showSurrender: false
    property bool surrenderEnabled: false
    signal surrenderRequested()
    readonly property url ownAvatar: own.avatarSource
    readonly property real homeAccountWidth: own.width
    readonly property url opponentAvatar: other.avatarSource
    property var videoPortraits: []
    property bool replayMode: false
    // 候场时记分牌还在显示首页账号，聊天已需要四个座位的头像。
    property var tagNames: info.tagNames
    readonly property bool preloadTag: tagNames?.length === 4
    readonly property var replayCache: replayMode || preloadTag ? new Map() : null
    Repeater {
        id: tagAvatars
        readonly property Item panel: status
        model: status.preloadTag ? 4 : 0
        delegate: AccountAvatar {
            required property int index
            objectName: "tagAvatar-" + index
            opacity: 0
            width: 58 * tagAvatars.panel.hudScale; height: width
            cornerRadius: 12 * tagAvatars.panel.hudScale
            accountName: tagAvatars.panel.tagNames?.[index] || ""
            onAccountNameChanged: imageSource=""
            lookupEnabled: tagAvatars.panel.avatarLookupEnabled
            replayCache: tagAvatars.panel.replayCache
        }
    }
    // 聊天按发言座位取图，记分牌按上场座位取图。切换视角不会改变四席顺序。
    readonly property var portraitSources: {
        if (!preloadTag) return videoPortraits
        const sources=[]
        if (tagAvatars.count === 4)
            for (let i=0;i<4;++i) sources.push(tagAvatars.itemAt(i)?.readySource || "")
        return sources
    }
    function replayAvatar(name) {
        if (!replayMode || !name) return null
        if (preloadTag) {
            for (let i=0;i<tagAvatars.count;++i) {
                const face=tagAvatars.itemAt(i)
                if (face?.accountName===name) return face
            }
            return null
        }
        return own.accountName===name ? own.avatarItem : other.accountName===name ? other.avatarItem : null
    }
    function portraits() {
        if (!info.tag) return [own.snapshot(),other.snapshot()]
        const result=[]
        for(let i=0;i<4;++i) result.push(tagAvatars.itemAt(i)?.snapshot() || "")
        return result
    }
    readonly property real clockTop: lifeTop + 49
    readonly property real clockHeight: 31
    readonly property string uiFontFamily: "Microsoft YaHei UI"
    property var account: null
    property bool accountLoggedIn: account?.loggedIn ?? false
    property string accountUsername: account?.username ?? ""
    signal accountClicked()
    property bool avatarLookupEnabled: true
    readonly property bool match: live && !homeProfile && !practiceMode && info.match === true
    readonly property bool timed: live && !homeProfile && info.timeLimit > 0
    readonly property bool showRating: !homeProfile && !practiceMode && (arenaSpectator || account?.arenaDuel === true)
    readonly property real ratingHeight: showRating ? 21 : 0
    readonly property real lifeTop: 105 + ratingHeight
    // 玩家栏只包含对局信息。投降单独占行，不给练习、录像和观战留空位。
    readonly property real scoreHeight: lifeTop + (timed ? 99 : 57)
    readonly property real surrenderHeight: showSurrender && !homeProfile ? 34 : 0
    readonly property real designHeight: scoreHeight + surrenderHeight
    property real maximumHeight: Infinity
    readonly property real hudScale: Math.min(width / 280, maximumHeight / designHeight)
    implicitHeight: homeProfile ? 48 * homeScale : designHeight * hudScale
    height: implicitHeight
    FontLoader { id: numberFont; source: "art/Oxanium.ttf" }
    readonly property int ownLifeRead: own.reading
    readonly property int otherLifeRead: other.reading
    readonly property bool lifeBusy: own.counting || other.counting
    function playLife(event) {
        if (!live || homeProfile)return
        const target=event.player===0 ? own : other
        const otherSide=event.player===0 ? other : own
        otherSide.endSeries()
        target.playLife(event)
    }
    function endLifeSeries() {
        own.endSeries()
        other.endSeries()
    }
    function resetLife() {
        own.resetLife()
        other.resetLife()
    }

    // 记分牌、记录和聊天在同一块玻璃上，底板由右栏提供。
    Item {
        id: board
        objectName: "matchBoard"
        AstralGlass {
            visible: !status.embedded
            anchors.fill: parent
            radius: Theme.glassRadius * status.hudScale
        }
        visible: !status.homeProfile
        anchors.fill: parent
        Text {
            objectName: "gameIndex"
            anchors.horizontalCenter: parent.horizontalCenter
            y: (status.match ? 11 : 27) * status.hudScale
            text: status.match ? "G" + (status.info.gameNumber || 1) : "VS"
            color: status.match ? Theme.gold : Theme.secondary
            font.family: numberFont.name; font.weight: Font.Bold
            font.pixelSize: (status.match ? 16 : 24) * status.hudScale
            font.italic: !status.match
        }
        Text {
            id: separator
            visible: status.match
            anchors.horizontalCenter: parent.horizontalCenter
            y: 29 * status.hudScale; height: 42 * status.hudScale
            text: ":"; color: Theme.secondary
            font.family: numberFont.name; font.pixelSize: 28 * status.hudScale
            verticalAlignment: Text.AlignVCenter
        }
        Rectangle {
            y: 85 * status.hudScale; height: (14 + status.ratingHeight) * status.hudScale
            anchors.horizontalCenter: parent.horizontalCenter
            width: 0.65 * status.hudScale; color: "#458faed2"
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            y: status.lifeTop * status.hudScale; height: 39 * status.hudScale
            objectName: "lifeLabel"
            visible: !status.info.openingDeckCounts
            text: "LP"; color: "#b2c3dd"
            font.family: numberFont.name; font.weight: Font.DemiBold
            font.pixelSize: 14 * status.hudScale; verticalAlignment: Text.AlignVCenter
        }
    }
    component PlayerPanel: Item {
        id: player
        readonly property alias avatarItem: avatar
        readonly property url avatarSource: avatar.readySource
        readonly property int portraitSeat: status.info.tag
            ? (opponent ? status.info.opponentSeat : status.info.ownSeat) ?? -1 : relativePlayer
        readonly property url portraitSource: status.homeProfile ? "" : status.portraitSources[portraitSeat] || ""
        readonly property var portraitCache: status.replayCache
        function snapshot() { return avatar.snapshot() }
        property int relativePlayer: 0
        readonly property bool opponent: relativePlayer === 1
        readonly property bool loginEntry: status.homeProfile && !status.accountLoggedIn && !opponent
        readonly property string playerName: status.homeProfile ? (status.accountLoggedIn ? status.accountUsername : "点击登录 MyCard")
            : status.practiceMode && !opponent ? (status.accountLoggedIn ? status.accountUsername : "Player")
            : status.info.tag ? ((opponent ? status.info.opponentName : status.info.ownName) || "—")
                + "  /  " + ((opponent ? status.info.opponentPartner : status.info.ownPartner) || "—")
            : (opponent ? status.info.opponentName : status.info.ownName)
                || (status.arenaSpectator ? (opponent ? "上方" : "下方") : (opponent ? "对方" : "我方"))
        readonly property real fullLife: status.info.tag ? (status.info.startLP || 16000) : 8000
        readonly property real life: status.homeProfile ? 8000 : Number((opponent ? status.info.opponentLP : status.info.ownLP) || 0)
        readonly property int wins: (opponent ? status.info.opponentWins : status.info.ownWins) || 0
        readonly property bool current: status.live && status.info.started === true && status.info.turn > 0 && status.info.turnPlayer === relativePlayer
        readonly property bool first: status.live && (status.info.started === true || status.info.finished === true) && status.info.firstPlayer === relativePlayer
        readonly property color accent: opponent ? Theme.opponent : Theme.own
        readonly property real unit: status.homeProfile ? status.homeScale : status.hudScale
        readonly property string accountName: status.homeProfile || status.practiceMode && !opponent ? (status.accountLoggedIn ? status.accountUsername : "") : (opponent ? status.info.opponentName : status.info.ownName) || ""
        // 换备时进入观战也能先查双方资料。“上方”和“下方”只用来占位。
        readonly property bool avatarLookup: !(status.replayMode && status.preloadTag) && status.avatarLookupEnabled && (status.homeProfile || status.practiceMode
            ? !opponent && status.accountLoggedIn : status.live || status.arenaSpectator)
        // 只由决斗事件触发。快进定位、切换视角和首次载入直接使用当前 LP。
        property real rollingLife: 0
        property real delta: 0
        property int lifeMessage: 0
        readonly property bool counting: lifeAnimation.running
        readonly property real displayedLife: counting ? rollingLife : life
        // 变化量比血条多留 1.3 秒。独立计时，不延长 lifeBusy 或录像步骤。
        Timer { id: deltaTimer }
        // 只保护同侧读数。连续同类伤害仍即时合计，其他操作不用等血条。
        Timer { id: minimumRead; interval: 400 }
        readonly property int reading: minimumRead.running ? (series.running ? lifeMessage : -1) : 0
        Timer { id: series; interval: 350 }
        function endSeries() { series.stop() }
        function resetLife() { lifeAnimation.stop();deltaTimer.stop();series.stop();minimumRead.stop() }
        function playLife(event) {
            // 同一侧连续结算时从屏幕上的读数接续。伤害、支付与回复各自计数。
            const start=event.lifeMessage && counting ? rollingLife : event.previousLP
            const sum=series.running && event.lifeMessage===lifeMessage && roll.to===event.previousLP
                ? delta+event.delta : event.delta
            resetLife()
            delta = sum
            lifeMessage=event.lifeMessage || 0
            rollingLife = start
            roll.to = event.nextLP
            hold.duration = delta && !lifeMessage ? Math.round(event.duration * 0.36) : 0
            roll.duration = event.duration - hold.duration
            if(delta) {
                if(lifeMessage) { series.start();minimumRead.start() }
                deltaTimer.interval=event.duration+Math.round(1300/(event.playbackRate || 1))
                deltaTimer.start()
            }
            lifeAnimation.start()
        }
        SequentialAnimation {
            id: lifeAnimation
            PauseAnimation { id: hold }
            NumberAnimation {
                id: roll
                target: player; property: "rollingLife"
                easing.type: Easing.InOutQuad
            }
        }
        objectName: "playerFrame-" + relativePlayer
        width: status.homeProfile ? Math.min(status.width, 285 * unit) : status.width / 2
        height: status.homeProfile ? status.height : status.scoreHeight * unit
        // 两条进度条外侧留 10，内侧留 6，所有读数共用进度条中线。
        readonly property real columnCenter: width / 2 + (opponent ? -2 : 2) * unit
        AccountRating {
            id: rating
            objectName: "playerRating-" + player.relativePlayer
            accountName: player.accountName
            lookupEnabled: player.avatarLookup && (status.homeProfile || status.showRating)
        }
        Connections {
            target: player.opponent ? null : status.account
            function onMatchFinished() {
                if(status.accountLoggedIn && rating.accountName === status.accountUsername)
                    rating.refreshAfterMatch()
            }
        }
        Rectangle {
            visible: status.homeProfile
            anchors.fill: parent; radius: Theme.glassRadius * player.unit
            color: playerHover.hovered ? Theme.buttonHover : "transparent"
            border.color: "transparent"
        }
        Item {
            id: portrait
            objectName: "playerPortrait-" + player.relativePlayer
            // 双打视频的 PNG 已有圆角，直接显示，避免换人时 Canvas 晚一帧绘制。
            readonly property real imageRadius: status.homeProfile || status.videoPortraits.length===4 ? 0 : 12 * player.unit
            width: status.homeProfile ? (status.accountLoggedIn ? 42 : 36) * player.unit : 58 * player.unit
            height: width
            x: status.homeProfile ? 3 * player.unit : player.columnCenter - width / 2
            y: status.homeProfile ? (parent.height-height)/2 : 15 * player.unit
            Rectangle {
                visible: !status.homeProfile
                anchors.fill: parent; anchors.margins: -3 * player.unit
                radius: 15 * player.unit
                color: Qt.alpha(player.accent, player.current ? 0.22 : 0.06)
                border.width: player.current ? 2 * player.unit : 1
                border.color: Qt.alpha(player.accent, player.current ? 1 : 0.50)
            }
            Rectangle {
                visible: status.homeProfile && status.accountLoggedIn
                anchors.fill: parent
                radius: 5 * player.unit
                color: "#b0183354"; border.color: "#8c97cef6"
            }
            AccountAvatar {
                id: avatar
                objectName: "playerAvatar-" + player.relativePlayer
                anchors.fill: parent
                cornerRadius: portrait.imageRadius
                accountName: player.accountName
                sharedSource: player.loginEntry ? "art/mycard-icon.png" : player.portraitSource
                replayCache: player.portraitCache
                lookupEnabled: player.avatarLookup && (status.homeProfile || !status.preloadTag)
            }
            Rectangle {
                visible: status.homeProfile && status.accountLoggedIn
                anchors.right: parent.right; anchors.rightMargin: -player.unit
                anchors.bottom: parent.bottom
                width: 10 * player.unit; height: width; radius: width / 2
                color: "#65f6d2"; border.color: "#102340"; border.width: 2 * player.unit
            }
            Rectangle {
                visible: !status.homeProfile && player.first
                width: 21 * player.unit; height: width; radius: width / 2
                x: player.opponent ? parent.width-width/2 : -width/2
                y: parent.height-height*0.80
                color: player.accent; border.color: Theme.canvas; border.width: player.unit
                Text {
                    objectName: "firstBadge-" + player.relativePlayer
                    anchors.centerIn: parent
                    text: "先"; color: Theme.primaryInk
                    font.family: status.uiFontFamily; font.pixelSize: 13 * player.unit; font.bold: true
                }
            }
        }
        Text {
            objectName: "playerWins-" + player.relativePlayer
            visible: status.match
            width: 29 * player.unit; height: separator.height; y: separator.y
            x: player.opponent ? 4 * player.unit : parent.width-width-4 * player.unit
            text: String(player.wins); color: player.accent
            font.family: numberFont.name; font.weight: Font.Bold; font.pixelSize: 35 * player.unit
            fontSizeMode: Text.Fit; minimumPixelSize: 1
            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
        }
        Item {
            id: score
            objectName: "playerScore-" + player.relativePlayer
            visible: !status.homeProfile
            anchors.fill: parent
            readonly property real center: player.columnCenter
            TextMetrics { id: activeNameSize; font: nameLabel.font; text: nameLabel.doubles ? nameLabel.text : "" }
            TextMetrics { id: partnerNameSize; font: partnerLabel.font; text: partnerLabel.text }
            Text {
                id: nameLabel
                objectName: "playerName-" + player.relativePlayer
                y: 79 * player.unit; height: 24 * player.unit
                readonly property bool doubles: !!status.info.tag && !status.practiceMode
                readonly property real available: parent.width - 23 * player.unit
                width: doubles ? Math.min(Math.ceil(activeNameSize.advanceWidth),available*0.55) : available
                x: score.center-(width+(doubles?partnerLabel.width:0))/2
                text: doubles ? (player.accountName || "—") : player.playerName
                textFormat: Text.PlainText
                color: Theme.text; elide: Text.ElideRight
                font.family: status.uiFontFamily; font.pixelSize: 16 * player.unit; font.weight: Font.Bold
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
            }
            Text {
                id: partnerLabel
                visible: nameLabel.doubles
                x: nameLabel.x+nameLabel.width; y: nameLabel.y; height: nameLabel.height
                width: Math.min(Math.ceil(partnerNameSize.advanceWidth),nameLabel.available-nameLabel.width)
                text: visible ? "  /  "+((player.opponent ? status.info.opponentPartner : status.info.ownPartner) || "—") : ""
                textFormat: Text.PlainText; elide: Text.ElideRight; color: Theme.secondary
                font.family: status.uiFontFamily; font.pixelSize: 14 * player.unit
                verticalAlignment: Text.AlignVCenter
            }
            Text {
                visible: player.current
                objectName: "turnMarker-" + player.relativePlayer
                x: player.opponent ? portrait.x+portrait.width+7*player.unit : portrait.x-width-7*player.unit
                y: portrait.y + (portrait.height-height)/2
                text: player.opponent ? "◀" : "▶"; color: player.accent
                font.pixelSize: 13 * player.unit
            }
            Text {
                objectName: "playerRatingLabel-" + player.relativePlayer
                visible: status.showRating && rating.available
                y: 103 * player.unit; height: 21 * player.unit
                x: nameLabel.x; width: nameLabel.width
                text: rating.available ? "D.P " + Math.round(rating.points) : ""
                color: player.accent; font.family: numberFont.name; font.weight: Font.DemiBold
                font.pixelSize: 14 * player.unit; fontSizeMode: Text.Fit; minimumPixelSize: 1
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
            }
            readonly property var deckCounts: status.info.openingDeckCounts?.[player.relativePlayer]
            Column {
                objectName: "openingDeckCounts-" + player.relativePlayer
                visible: !!score.deckCounts
                y: status.lifeTop * player.unit
                width: parent.width - 24 * player.unit; x: score.center - width / 2
                Text {
                    width: parent.width; horizontalAlignment: Text.AlignHCenter
                    text: "主卡 " + (score.deckCounts?.main ?? 0)
                    color: player.accent; font.pixelSize: 17 * player.unit; font.bold: true
                }
                Text {
                    width: parent.width; horizontalAlignment: Text.AlignHCenter
                    text: "额外 " + (score.deckCounts?.extra ?? 0) + "  ·  副卡 " + (score.deckCounts?.side ?? 0)
                    color: Theme.text; font.pixelSize: 13 * player.unit; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 8
                }
            }
            Item {
                visible: !score.deckCounts
                objectName: "playerLifeArea-" + player.relativePlayer
                y: status.lifeTop * player.unit; height: 39 * player.unit
                width: parent.width - 36 * player.unit; x: score.center-width/2
                Text {
                    id: lifeValue
                    objectName: "playerLife-" + player.relativePlayer
                    width: parent.width - (change.visible ? change.width + 4 * player.unit : 0)
                    height: parent.height
                    text: status.live ? String(Math.round(player.displayedLife)) : "—"
                    color: Theme.number; font.family: numberFont.name; font.weight: Font.Bold
                    font.pixelSize: 34 * player.unit
                    fontSizeMode: Text.Fit; minimumPixelSize: 1
                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                }
                Text {
                    id: change
                    objectName: "playerLifeDelta-" + player.relativePlayer
                    visible: deltaTimer.running && status.live
                    anchors.right: parent.right
                    width: Math.min(implicitWidth, parent.width * 0.42)
                    height: parent.height
                    text: (player.delta > 0 ? "+" : "−") + Math.abs(player.delta)
                    color: player.delta > 0 ? "#70ec91" : "#ff747e"
                    font.family: numberFont.name; font.weight: Font.Bold; font.pixelSize: 17 * player.unit
                    fontSizeMode: Text.Fit; minimumPixelSize: 1
                    verticalAlignment: Text.AlignVCenter
                }
            }
            Rectangle {
                id: lifeTrack
                visible: !score.deckCounts
                x: score.center - width / 2
                y: (status.lifeTop + 40) * player.unit; width: parent.width - 16 * player.unit
                height: 5 * player.unit; color: Qt.alpha(player.accent, 0.16); radius: height/2
                Rectangle {
                    objectName: "playerLifeBar-" + player.relativePlayer
                    x: player.opponent ? 0 : parent.width-width
                    width: parent.width * Math.max(0, Math.min(1, player.displayedLife / player.fullLife))
                    height: parent.height; color: player.accent; radius: parent.radius
                }
            }
            DuelClock {
                id: timeMetric
                objectName: "playerTime-" + player.relativePlayer
                info: status.info; side: player.relativePlayer
                timed: status.timed
                x: score.center - width / 2
                width: urgent ? 72 * player.unit : lifeTrack.width
                height: status.clockHeight * player.unit; y: status.clockTop * player.unit
            }
            Rectangle {
                visible: status.timed
                x: lifeTrack.x; y: (status.lifeTop + 84) * player.unit
                width: lifeTrack.width; height: 3 * player.unit
                color: Qt.alpha(timeMetric.ink, 0.18); radius: height/2
                Rectangle {
                    objectName: "playerTimeBar-" + player.relativePlayer
                    x: player.opponent ? 0 : parent.width-width
                    width: status.timed ? parent.width * Math.min(1, timeMetric.seconds / status.info.timeLimit) : 0
                    height: parent.height; color: timeMetric.ink; radius: parent.radius
                }
            }
        }
        Column {
            visible: status.homeProfile
            anchors.left: portrait.right; anchors.leftMargin: (player.width < 240 * player.unit ? 8 : 13) * player.unit
            anchors.right: parent.right; anchors.rightMargin: 2 * player.unit
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3 * player.unit
            Row {
                spacing: 8 * player.unit
                Text {
                    objectName: "homeAccountName"
                    width: Math.min(implicitWidth, parent.parent.width - (status.accountLoggedIn ? 19 * player.unit : 0))
                    elide: Text.ElideRight
                    text: player.playerName; textFormat: Text.PlainText
                    font.family: status.uiFontFamily; font.bold: true
                    font.pixelSize: (status.accountLoggedIn ? 16 : 15) * player.unit
                    color: Theme.text
                }
                Text {
                    visible: status.accountLoggedIn
                    anchors.verticalCenter: parent.verticalCenter
                    text: "⌄"; color: "#9cbadc"
                    font.pixelSize: 14 * player.unit
                }
            }
            Row {
                id: profileMetrics
                visible: status.accountLoggedIn
                width: parent.width
                spacing: (width < 180 * player.unit ? 3 : 8) * player.unit
                Repeater {
                    model: ["D.P " + (rating.rank > 0 && rating.available ? Math.round(rating.points) : "—"),
                            "排名 " + (rating.rank > 0 ? rating.rank : "—"),
                            "胜率 " + (rating.rank > 0 && rating.winRate >= 0 ? rating.winRate.toFixed(1) + "%" : "—")]
                    delegate: Text {
                        required property string modelData
                        required property int index
                        objectName: index === 0 ? "homePoints" : "homeAccountMetric-" + (index - 1)
                        width: (profileMetrics.width - 2 * profileMetrics.spacing) * (index === 2 ? 0.36 : 0.32)
                        text: modelData; color: index === 0 ? "#8ee3ff" : "#b5cee6"
                        font.family: status.uiFontFamily; font.pixelSize: 12 * player.unit
                        fontSizeMode: Text.HorizontalFit; minimumPixelSize: 7
                    }
                }
            }
        }
        HoverHandler { id: playerHover }
        MouseArea {
            objectName:"homeAccountLogin"
            anchors.fill:parent;enabled:status.homeProfile && !player.opponent
            cursorShape:enabled?Qt.PointingHandCursor:Qt.ArrowCursor
            onClicked:status.accountClicked()
        }
        readonly property string activeHints: status.homeProfile ? "" : (opponent ? status.info.opponentHints : status.info.ownHints) || ""
        readonly property var effects: (opponent ? status.info.opponentEffects : status.info.ownEffects)
            ?? (activeHints ? activeHints.split("\n").map(line => ({text:line})) : [])
        ToolTip {
            id: playerTip
            visible: status.homeProfile && playerHover.hovered
            text: status.accountLoggedIn ? "MyCard 账号 · "+player.playerName : "登录 MyCard"
            width: Math.min(340,implicitWidth)
            contentItem: Text { text: playerTip.text; textFormat: Text.PlainText; wrapMode: Text.Wrap; color: Theme.text; font.pixelSize: 13 }
            background: Rectangle { color: Theme.panelRaised; border.color: Theme.borderSoft; radius: 4 }
        }
        PlayerEffectTip {
            id: effectTip
            objectName: "playerHints-" + player.relativePlayer
            readonly property string text: player.effects.map(row => row.text).join("\n")
            visible: !status.homeProfile && playerHover.hovered && rows.length > 0
            rows: player.effects
            accent: player.accent
            unit: status.effectScale
            railWidth: status.width
            availableHeight: Math.max(0, status.parent.height - status.height - 12)
            playerCenter: player.x + player.columnCenter
            x: status.width - player.x - width
            y: status.height + 3 * unit
        }
        WheelHandler {
            enabled: effectTip.visible && effectTip.overflow
            onWheel: event => effectTip.scroll(event.pixelDelta.y || event.angleDelta.y * effectTip.unit / 2)
        }
        Accessible.name: status.homeProfile ? playerName : playerName + (first ? "，先攻" : "") + "，LP " + Math.round(displayedLife)
            + (status.timed ? "，剩余 " + timeMetric.seconds + " 秒" : "")
            + (status.match ? "，小局 " + wins + " 胜" : "")
    }
    IconAction {
        id: flag
        objectName: "surrenderButton"
        readonly property real unit: status.hudScale
        readonly property bool highlighted: hovered || visualFocus
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.alignWhenCentered: false
        y: status.scoreHeight * unit
        width: 106 * unit
        height: status.surrenderHeight * unit
        visible: status.surrenderHeight > 0
        enabled: status.surrenderEnabled
        opacity: enabled ? 1 : 0.5
        text: "投降"; symbol: "surrenderFilled"; dangerous: true
        onClicked: status.surrenderRequested()
        ToolTip.visible: false
        background: Rectangle {
            // 保留整行点击范围，悬停和按下时只在文字后方轻微提亮。
            opacity: flag.down ? 0.24 : flag.highlighted ? 0.14 : 0
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Qt.alpha(Theme.danger, 0) }
                GradientStop { position: 0.5; color: Theme.danger }
                GradientStop { position: 1; color: Qt.alpha(Theme.danger, 0) }
            }
            Behavior on opacity { NumberAnimation { duration: 90 } }
        }
        contentItem: Item {
            ControlIcon {
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: -21.5 * flag.unit
                width: 63 * flag.unit; height: width; scale: 1/3
                kind: flag.symbol; ink: "#fff9f5"
            }
            Text {
                objectName: "surrenderCaption"
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: 14.5 * flag.unit
                anchors.verticalCenterOffset: -0.5 * flag.unit
                text: flag.text; color: flag.ink
                font.family: status.uiFontFamily; font.letterSpacing: flag.unit
                font.pixelSize: 17 * flag.unit; font.weight: Font.DemiBold
            }
        }
    }
    PlayerPanel { id: own; relativePlayer: 0; anchors.left: parent.left }
    PlayerPanel { id: other; relativePlayer: 1; anchors.right: parent.right; visible: !status.homeProfile }
}
