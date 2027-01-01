import QtQuick

Item {
    id: rating
    property string accountName: ""
    property bool lookupEnabled: true
    property string endpoint: "https://sapi.moecube.com:444/ygopro/arena/user?username="
    property real points: -1
    property int rank: -1
    property real winRate: -1
    readonly property bool available: points >= 0
    property int generation: 0
    property var pendingRequest: null
    visible: false
    function refresh() {
        points = -1
        rank = -1
        winRate = -1
        lookup(0)
    }
    function refreshAfterMatch() {
        // 计分可能晚于房间关闭。等待期间保留同一账号已有的分数。
        lookup(1)
    }
    function retryLater(attempt) {
        if(attempt < 1 || attempt >= 3) return
        retry.attempt = attempt + 1
        retry.interval = attempt === 1 ? 1500 : 4000
        retry.restart()
    }
    function lookup(attempt) {
        const ticket = ++generation
        retry.stop()
        timeout.stop()
        if(pendingRequest) pendingRequest.abort()
        pendingRequest = null
        if(!lookupEnabled || !accountName.trim().length) return
        const request = new XMLHttpRequest()
        pendingRequest = request
        request.onreadystatechange = function() {
            if(request.readyState !== XMLHttpRequest.DONE || ticket !== generation) return
            timeout.stop()
            pendingRequest = null
            if(request.status !== 200) {
                if(request.status === 0 || request.status === 408 || request.status >= 500)
                    retryLater(attempt)
                return
            }
            try {
                const data = JSON.parse(request.responseText)
                // 未上榜时沿用月初计分规则。查询失败或资料无效时不补分。
                const unscored = data?.arena_rank === 0 && (data.pt == null || data.pt === 0)
                const score = unscored ? 1000 : data?.pt
                if(Number.isFinite(score) && score >= 0 && score <= 100000) {
                    const previous = points
                    points = score
                    rank = Number.isInteger(data.arena_rank) && data.arena_rank > 0 ? data.arena_rank : -1
                    const counts=[data.athletic_win,data.athletic_lose,data.athletic_draw]
                    let rate = -1
                    if(counts.every(n=>typeof n==="number" && isFinite(n) && n>=0)) {
                        const total=counts[0]+counts[1]+counts[2]
                        if(total>0)rate=100*counts[0]/total
                    }
                    winRate = rate
                    if(previous >= 0 && previous !== points) return
                }
            } catch(error) { /* 查询失败不打断对局。 */ }
            retryLater(attempt)
        }
        request.open("GET", endpoint + encodeURIComponent(accountName.trim()))
        request.send()
        timeout.attempt = attempt
        timeout.restart()
    }
    Timer {
        id: retry
        property int attempt: 0
        onTriggered: rating.lookup(attempt)
    }
    Timer {
        id: timeout; interval: 10000
        property int attempt: 0
        onTriggered: {
            ++rating.generation
            if(rating.pendingRequest) rating.pendingRequest.abort()
            rating.pendingRequest = null
            rating.retryLater(attempt)
        }
    }
    onAccountNameChanged: Qt.callLater(refresh)
    onLookupEnabledChanged: Qt.callLater(refresh)
    onEndpointChanged: Qt.callLater(refresh)
    Component.onCompleted: Qt.callLater(refresh)
    Component.onDestruction: {
        ++generation
        if(pendingRequest) pendingRequest.abort()
    }
}
