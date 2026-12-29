import QtQuick

Item {
    id: avatar
    property string accountName: ""
    property bool lookupEnabled: true
    property string endpoint: "https://api.moecube.com/accounts/users/"
    property url imageSource: ""
    // 入口标志或聊天复用的记分牌头像，优先于账号查询结果。
    property url sharedSource: ""
    property var replayCache: null
    property real cornerRadius: 0
    property int generation: 0
    property var pendingRequest: null
    property int attempts: 0
    property int retryDelay: 1000
    readonly property int status: picture.status
    readonly property bool lookupPending: refreshTimer.running || !!pendingRequest || retry.running || status === Image.Loading
    readonly property url readySource: picture.status === Image.Ready ? picture.source : ""
    // 只截取当前账号已经画好的头像，换人或切视角时不能沿用上一张画面。
    function snapshot() {
        if (refreshTimer.running || !roundedPicture.visible || roundedPicture.paintedSource !== readySource) return ""
        return roundedPicture.toDataURL("image/png")
    }
    function refresh() {
        ++generation
        timeout.stop()
        retry.stop()
        if(pendingRequest) pendingRequest.abort()
        pendingRequest = null
        attempts = 0
        imageSource = lookupEnabled && replayCache?.get(accountName) || ""
        if (!String(imageSource)) lookup()
    }
    function retryLater() {
        if(lookupEnabled && accountName.trim().length && attempts < 3 && !retry.running) {
            retry.interval = retryDelay * Math.max(1, attempts)
            retry.start()
        }
    }
    function lookup() {
        if(!lookupEnabled || !accountName.trim().length) return
        const ticket = ++generation
        ++attempts
        if(picture.status === Image.Error) imageSource = ""
        const request = new XMLHttpRequest()
        pendingRequest = request
        request.onreadystatechange = function() {
            if(request.readyState !== XMLHttpRequest.DONE || ticket !== generation) return
            pendingRequest = null
            timeout.stop()
            if(request.status !== 200) {
                // 只重试网络中断、限流和服务临时故障，404 等确定失败不重复请求。
                if(request.status === 0 || request.status === 408 || request.status === 429 || request.status >= 500) retryLater()
                return
            }
            const address = request.responseText.trim()
            // 账号接口返回图片 URL，不能把错误页或本地路径交给 Image。
            if(/^https:\/\/[^\s]+$/i.test(address)) imageSource = address
        }
        request.open("GET", endpoint + encodeURIComponent(accountName.trim()) + ".avatar")
        request.send()
        timeout.restart()
    }
    Timer { id: retry; onTriggered: avatar.lookup() }
    Timer {
        id: timeout; interval: 12000
        onTriggered: {
            ++avatar.generation
            if(avatar.pendingRequest) avatar.pendingRequest.abort()
            avatar.pendingRequest = null
            avatar.retryLater()
        }
    }
    // 聊天列表快速回收委托时，由组件一并销毁待执行的刷新。
    Timer { id: refreshTimer; interval: 0; onTriggered: avatar.refresh() }
    onAccountNameChanged: refreshTimer.restart()
    onLookupEnabledChanged: refreshTimer.restart()
    onEndpointChanged: refreshTimer.restart()
    Component.onCompleted: if (lookupEnabled) refreshTimer.restart()
    Component.onDestruction: {
        ++generation
        timeout.stop()
        retry.stop()
        if(pendingRequest) pendingRequest.abort()
    }
    Image {
        objectName: "avatarFallback"
        anchors.fill: parent
        source: "art/sidera.ico"
        // ICO 按尺寸从小到大排列，用高清帧生成缩略图。
        currentFrame: Math.max(0, frameCount - 1)
        fillMode: Image.PreserveAspectFit
        mipmap: true
        visible: picture.status !== Image.Ready
    }
    Image {
        id: picture; anchors.fill: parent; source: String(avatar.sharedSource) ? avatar.sharedSource : avatar.imageSource
        asynchronous: !String(source).startsWith("data:image/png;base64,"); cache: avatar.cornerRadius > 0
        fillMode: Image.PreserveAspectFit
        visible: status === Image.Ready && avatar.cornerRadius <= 0
        onSourceChanged: if(roundedPicture.visible) roundedPicture.requestPaint()
        onStatusChanged: {
            if(status === Image.Error) avatar.retryLater()
            else if(status === Image.Ready) {
                retry.stop()
                if (avatar.replayCache && avatar.accountName && !refreshTimer.running
                    && !String(avatar.sharedSource) && String(avatar.imageSource))
                    avatar.replayCache.set(avatar.accountName,avatar.imageSource)
            }
        }
    }
    Canvas {
        id: roundedPicture
        // 按屏幕像素绘制，避免高 DPI 下头像被二次放大。
        width: avatar.width*Screen.devicePixelRatio; height: avatar.height*Screen.devicePixelRatio
        transformOrigin: Item.TopLeft
        scale: 1/Screen.devicePixelRatio
        antialiasing: true
        visible: picture.status === Image.Ready && avatar.cornerRadius > 0
        onVisibleChanged: if(visible) requestPaint()
        onImageLoaded: requestPaint()
        property url paintedSource: ""
        onPaint: {
            if(!visible || !width || !height) return
            if(paintedSource!==picture.source) {
                if(String(paintedSource)) unloadImage(paintedSource)
                paintedSource=picture.source
            }
            const ctx=getContext("2d"),r=avatar.cornerRadius*Screen.devicePixelRatio
            ctx.reset()
            ctx.beginPath()
            ctx.moveTo(0,r)
            ctx.arc(r,r,r,Math.PI,1.5*Math.PI)
            ctx.arc(width-r,r,r,1.5*Math.PI,2*Math.PI)
            ctx.arc(width-r,height-r,r,0,0.5*Math.PI)
            ctx.arc(r,height-r,r,0.5*Math.PI,Math.PI)
            ctx.closePath();ctx.clip()
            const w=picture.paintedWidth*Screen.devicePixelRatio,h=picture.paintedHeight*Screen.devicePixelRatio
            ctx.drawImage(picture,(width-w)/2,(height-h)/2,w,h)
        }
    }
}
