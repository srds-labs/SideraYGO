import QtQuick

Image {
    id: face
    required property var record
    property string fallback: record?.known === false || record?.kind === "hidden" ? "" : record?.image || ""
    readonly property var display: typeof client !== "undefined" ? client.cardDisplay : null
    readonly property string pictureSet: display?.pictureTarget || display?.pictures || ""
    readonly property int number: display && pictureSet !== "local" && record?.known !== false
        && record?.kind !== "hidden" ? record?.code || 0 : 0
    property int revision: 0
    // 逐帧导出不能等异步回调。图源未启用时也沿用原本地显示路径。
    readonly property bool direct: !!number && !!display.picturePending && !Window.window?.videoRendering
    readonly property var target: {
        if (!number || pictureSet === "local") return fallback
        // 同源增量包完整切换时重新查索引，未变更的路径复用原有解码。
        const refresh = revision + (display.pictureRevision || 0)
        const url = display.requestPicture ? display.requestPicture(number) : display.picture(number)
        // null 只表示尚未查明，空字符串表示两种图都没有。
        return url || (direct && display.picturePending(number) ? null : fallback)
    }
    readonly property string faceUrl: target || ""
    readonly property bool preparing: direct && !imageAvailable && (target === null || faceUrl !== fallback)
    source: faceUrl.endsWith(".webp") && faceUrl !== fallback
        ? "image://cardpicture/" + encodeURIComponent(faceUrl) : faceUrl
    retainWhileLoading: false
    // 同卡换源期间复用上一张已解码的纹理。不能全局开启 retainWhileLoading，
    // 因为列表、飞牌和详情都会把同一个组件复用给不同卡片或暗牌。
    property var decoded: null
    onPictureSetChanged: if (decoded && decoded.pictures !== pictureSet) decoded = null
    onNumberChanged: if (decoded && decoded.number !== number) decoded = null
    onRecordChanged: if (decoded && decoded.local !== record?.image) decoded = null
    onStatusChanged: {
        if (status !== Image.Ready || !number) return
        decoded = {number, local:record?.image, pictures:pictureSet, source}
        if (faceUrl !== fallback && fillMode === Image.PreserveAspectFit
            && sourceSize.width === 354 && sourceSize.height === 508)
            Window.window?.cardImageCache?.keep(source, number, faceUrl)
    }
    readonly property bool imageAvailable: status === Image.Ready || retained.status === Image.Ready
    readonly property bool loading: target === null || status === Image.Loading || retained.status === Image.Loading
    readonly property url displayedSource: status === Image.Ready ? source : retained.source
    Image {
        id: retained
        anchors.fill: parent
        // 同尺寸同地址只增持 Qt 缓存引用，不做第二次解码。失败时继续显示最后一次成功的图。
        source: {
            if (!face.number) return ""
            if (face.decoded?.number === face.number && face.decoded.local === face.record?.image
                && face.decoded.pictures === face.pictureSet) return face.decoded.source
            if (face.direct && face.status !== Image.Error) return ""
            return face.status === Image.Ready || face.faceUrl === face.fallback ? "" : face.fallback
        }
        visible: face.status !== Image.Ready && status === Image.Ready
        sourceSize: face.sourceSize
        fillMode: face.fillMode
        mipmap: face.mipmap
        asynchronous: true
    }
    Connections {
        target: face.number ? face.display : null
        ignoreUnknownSignals: true
        function onPictureReady(code) {
            // 已确认缺图时本地图就是本次展示的最终图，迟到通知不替换它。
            if (code === face.number && !(face.direct && face.target === face.fallback)) ++face.revision
        }
        function onPictureFailed(code) { if (code === face.number) ++face.revision }
    }
}
