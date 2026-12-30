import QtQuick

Image {
    id: face
    required property var record
    property string fallback: record?.known === false || record?.kind === "hidden" ? "" : record?.image || ""
    readonly property var display: typeof client !== "undefined" ? client.cardDisplay : null
    readonly property string pictureSet: display?.pictures || ""
    readonly property int number: display && pictureSet !== "local" && record?.known !== false
        && record?.kind !== "hidden" ? record?.code || 0 : 0
    property int revision: 0
    readonly property string faceUrl: {
        if (!number || pictureSet === "local") return fallback
        const refresh = revision
        return (display.requestPicture ? display.requestPicture(number) : display.picture(number)) || fallback
    }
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
            Window.window?.cardImageCache?.keep(source)
    }
    readonly property bool imageAvailable: status === Image.Ready || retained.status === Image.Ready
    readonly property bool loading: status === Image.Loading || retained.status === Image.Loading
    readonly property url displayedSource: status === Image.Ready ? source : retained.source
    Image {
        id: retained
        anchors.fill: parent
        // 同尺寸同地址只增持 Qt 缓存引用，不做第二次解码。失败时继续显示最后一次成功的图。
        source: {
            if (!face.number) return ""
            if (face.decoded?.number === face.number) return face.decoded.source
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
        function onPictureReady(code) { if (code === face.number) ++face.revision }
    }
}
