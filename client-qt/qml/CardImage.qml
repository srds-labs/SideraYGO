import QtQuick

Image {
    id: face
    required property var record
    property string fallback: record?.image || ""
    readonly property var display: typeof client !== "undefined" ? client.cardDisplay : null
    readonly property int number: display && display.pictures !== "local" && record?.known !== false
        && record?.kind !== "hidden" ? record?.code || 0 : 0
    property int revision: 0
    readonly property string faceUrl: {
        if (!number || display.pictures === "local") return fallback
        const refresh = revision
        return (display.requestPicture ? display.requestPicture(number) : display.picture(number)) || fallback
    }
    source: faceUrl.endsWith(".webp") && faceUrl !== fallback
        ? "image://cardpicture/" + encodeURIComponent(faceUrl) : faceUrl
    retainWhileLoading: false
    // 缩略图从本地切到高清时只复用当前卡的原图，不保留上一张牌或隐藏身份。
    property bool thumbnail: false
    readonly property bool imageAvailable: status === Image.Ready || localCopy.item?.status === Image.Ready
    Loader {
        id: localCopy
        anchors.fill: parent
        active: face.thumbnail && !!face.number && !!face.fallback && face.faceUrl !== face.fallback
                && (face.status === Image.Loading || face.status === Image.Error)
        sourceComponent: Image {
            source: face.fallback
            sourceSize: face.sourceSize
            fillMode: face.fillMode
            mipmap: face.mipmap
            asynchronous: true
        }
    }
    Connections {
        target: face.number ? face.display : null
        function onPictureReady(code) { if (code === face.number) ++face.revision }
    }
}
