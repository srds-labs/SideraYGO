import QtQuick

// 场内保留星海。只取书房最上方的拱窗和前沿木纹，避免把画里的卡垫带进来。
Item {
    id: room
    objectName: "duelWindow"
    required property real farEdge
    required property real nearEdge
    enabled: false
    Image {
        id: study
        source: "art/observatory/reading.webp"
        visible: false
    }
    component Strip: Canvas {
        id: strip
        required property bool arch
        width: 1720; height: arch ? 240 : 150
        transform: Scale {
            xScale: room.width / 1720
            yScale: strip.arch ? room.farEdge / 240 : (room.height - room.nearEdge) / 150
        }
        onPaint: {
            const c = getContext("2d")
            c.reset()
            if (arch) c.drawImage(study, 422, 11, 1716, 158, 0, 0, width, height)
            else c.drawImage(study, 382, 1353, 1796, 67, 0, 0, width, height)
            const fade = c.createLinearGradient(0, 0, 0, height)
            fade.addColorStop(0, arch ? "#b0ffffff" : "transparent")
            fade.addColorStop(0.35, arch ? "#a4ffffff" : "#89ffffff")
            fade.addColorStop(0.74, arch ? "#4bffffff" : "#4cffffff")
            fade.addColorStop(1, "transparent")
            c.globalCompositeOperation = "destination-in"
            c.fillStyle = fade
            c.fillRect(0, 0, width, height)
            const sides = c.createLinearGradient(0, 0, width, 0)
            sides.addColorStop(0, "transparent")
            sides.addColorStop(0.09, "white")
            sides.addColorStop(0.91, "white")
            sides.addColorStop(1, "transparent")
            c.fillStyle = sides
            c.fillRect(0, 0, width, height)
        }
    }
    Strip { arch: true }
    Strip { arch: false; y: room.nearEdge }
}
