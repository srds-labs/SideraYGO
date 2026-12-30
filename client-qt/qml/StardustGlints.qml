import QtQuick

// 飞行高度只影响亮度。角度相近的卡共享反光纹理，离开全部星点的受光区后只保留底光。
Image {
    required property real angle
    required property real lift
    readonly property int lightAngle: Math.abs(angle) > 0.73 ? 74 : Math.round(angle * 100)
    opacity: lift
    source: "image://cardtone/glints/" + lightAngle
}
