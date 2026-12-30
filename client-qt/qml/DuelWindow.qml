import QtQuick

// 使用书房的拱窗和独立木桌纹理。卡垫包边内挖空，场内仍按原有透明度透出星海。
Item {
    id: room
    objectName: "duelWindow"
    required property real farEdge
    required property real nearEdge
    required property real center
    required property real flank
    required property real upperWidth
    required property real lowerWidth
    enabled: false
    readonly property real sill: Math.max(0, farEdge - height * 0.033)
    Image {
        source: "art/observatory/reading.webp"
        sourceClipRect: Qt.rect(422, 10, 1716, 156)
        width: parent.width
        height: room.sill + 1
        opacity: 0.46
        mipmap: true
    }
    // 四块裁切共用一张木纹。裁切边随相机倾斜，内部纹理反向抵消，
    // 木纹始终连续。窗口与镜头变化都不重新绘制整幅高分辨率画布。
    component Plank: Item {
        id: slice
        property real shear: 0
        clip: true
        width: room.width
        transform: Matrix4x4 {
            matrix: Qt.matrix4x4(1,slice.shear,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1)
        }
        Image {
            source: "art/observatory/wood.webp"
            x: -slice.x - slice.shear * y
            y: room.sill - slice.y
            width: room.width
            height: room.height-room.sill
            mipmap: true
            transform: Matrix4x4 {
                matrix: Qt.matrix4x4(1,-slice.shear,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1)
            }
        }
    }
    Plank { y: room.sill; height: room.farEdge - y }
    Plank {
        y: room.nearEdge
        height: Math.max(0, room.height - y)
        Rectangle {
            x: room.center - width/2
            width: room.lowerWidth + 24
            height: room.lowerWidth * 0.039
            gradient: Gradient {
                GradientStop { position: 0; color: "#f0010312" }
                GradientStop { position: 0.56; color: "#6a010312" }
                GradientStop { position: 1; color: "#00010312" }
            }
        }
    }
    Repeater {
        model: 2
        Plank {
            required property int index
            y: room.farEdge
            height: room.nearEdge - y
            shear: (index ? 1 : -1) * (room.lowerWidth - room.upperWidth) / (2 * Math.max(1,height))
            x: room.center + (index ? room.upperWidth / 2 : -room.upperWidth / 2 - width)
            Rectangle {
                x: index ? 0 : parent.width-width
                width: room.lowerWidth * 0.034
                height: parent.height
                rotation: index ? 0 : 180
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "#ec020310" }
                    GradientStop { position: 0.46; color: "#68020310" }
                    GradientStop { position: 1; color: "#00020310" }
                }
            }
        }
    }
    Repeater {
        model: 2
        Rectangle {
            required property int index
            width: room.flank + 22
            height: room.height
            x: index ? room.width - width : 0
            rotation: index ? 180 : 0
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#c4081426" }
                GradientStop { position: 0.87; color: "#bd091527" }
                GradientStop { position: 1; color: "#00091527" }
            }
        }
    }
}
