import QtQuick

// 原书房只有一张完整画面。先铺窗景，在原画上盖住旧垫，最后按轮廓放回前景。
Item {
    id: desk
    required property bool customWindow
    required property color tone
    enabled: false
    readonly property real sx: width / 1920
    readonly property real sy: height / 1080

    Image {
        id: study
        source: "art/observatory/reading.webp"
        anchors.fill: parent
        mipmap: true
        visible: !desk.customWindow
    }
    // 自选图由 AstralBackdrop 按保存的取景显示。只保留室内物件，窗外不再叠原星空。
    Canvas {
        objectName: "studyWindow"
        visible: desk.customWindow
        width: 2560; height: 1440
        transform: Scale { xScale: desk.width / 2560; yScale: desk.height / 1440 }
        onVisibleChanged: if (visible) requestPaint()
        onPaint: {
            const c = getContext("2d")
            c.reset()
            c.scale(width / 1920, height / 1080)
            function fill(path) { c.path = path; c.fill() }
            function stroke(path, weight) { c.path = path; c.lineWidth = weight; c.stroke() }
            function ellipse(x, y, rx, ry) {
                c.beginPath()
                c.ellipse(x - rx, y - ry, 2 * rx, 2 * ry)
                c.fill()
            }
            c.lineCap = "round"
            // 房间、左窗立柱与窗台
            fill("M0 0H157L131 95L530 134V155L0 100Z M0 91H38V503H0Z M106 98H138L128 505H96Z M329 120H361L352 505H319Z M488 139H529V505H488Z M0 501H530V505H1920V1080H0Z")
            // 拱窗竖肋、横梁与细分格
            fill("M327 115Q336 43 357 0H388Q361 46 356 150H325Z M513 167Q521 66 579 0H620Q535 72 534 198V521H523V174Z M1408 514V250Q1408 82 1326 0H1379Q1441 73 1441 246V514Z M1522 0Q1557 75 1559 317V509H1576V286Q1575 67 1547 0Z M1687 0Q1713 83 1720 262L1741 286Q1733 69 1707 0Z M1892 0Q1911 49 1916 96L1920 160V0Z")
            fill("M131 95L329 114V128L133 108Z M350 117L520 135V146L349 130Z M535 138L627 150V159L535 149Z M1287 158L1402 146V157L1287 169Z M1429 146L1557 134V146L1430 157Z M1567 132L1716 117V129L1568 145Z M1729 116L1918 90V101L1729 129Z M529 311Q995 323 1423 303V312Q995 333 529 321Z M1420 303L1566 293V302L1420 312Z M1563 293L1787 284V293L1563 302Z")
            fill("M585 506V266L623 153Q640 69 711 15L697 0H706L714 9L729 0H749Q660 51 637 160L604 264V506Z M1173 0Q1254 49 1277 158L1305 260V506H1325V250L1294 156Q1282 84 1226 24L1254 0H1242L1222 18L1201 0Z M747 320H755V506H747Z M880 322H887V506H880Z M1014 322H1021V506H1014Z M1194 320H1202V506H1194Z")
            // 台灯、灯臂及底座
            fill("M1760 315Q1780 279 1820 267L1827 263L1828 254Q1823 244 1835 244Q1837 236 1850 233L1848 226Q1843 213 1856 204Q1870 195 1887 205Q1908 214 1920 245V287Q1908 226 1872 217L1866 233Q1876 236 1881 244Q1892 246 1885 255L1885 264L1891 270Q1908 277 1920 292V361Q1907 372 1876 364Q1850 377 1829 363Q1800 368 1774 358Z")
            fill("M1913 364Q1905 388 1891 401H1879L1871 409L1874 421Q1870 434 1849 439L1830 449L1825 464L1777 469Q1766 470 1767 512H1920V439Q1904 438 1899 422L1901 411Q1913 401 1920 386V362Z")
            // 星象仪球体、镜头、弓架与环带
            ellipse(1622, 402.5, 92, 88)
            fill("M1521 378C1513 355 1541 314 1568 302Q1586 296 1599 305Q1614 302 1614 322C1614 350 1578 389 1544 397Q1525 399 1521 378Z")
            ellipse(1685, 228, 12.9, 12.9)
            fill("M1676 235L1674 240Q1657 236 1661 245L1665 246L1660 261Q1655 263 1659 267C1788 320 1768 488 1633 513H1715C1819 425 1788 287 1695 249L1693 245L1686 243L1687 237Z")
            stroke("M1587 300C1651 250 1696 299 1698 355M1669 264L1651 320M1533 396Q1510 460 1540 489Q1571 517 1617 504M1526 390L1527 413M1704 422L1744 434", 4)
            stroke("M1522 380C1450 430 1484 455 1557 441M1667 332C1748 317 1764 353 1684 395", 5)
            ellipse(1539, 489, 9, 9)
            ellipse(1664, 286, 5, 5)
            ellipse(1728, 430, 5, 5)
            fill("M1611 488H1635V513H1610Z")
            // 玻璃上沿和侧框保留高光，板内仍可看到自选图。
            stroke("M554 506V180Q554 162 572 162H1349Q1366 162 1366 180V506", 9)
            c.globalCompositeOperation = "source-in"
            c.drawImage(study, 0, 0, 1920, 1080)
            c.globalCompositeOperation = "source-over"
            c.fillStyle = "#87102b48"
            c.fillRect(558, 166, 804, 339)
            const shade = c.createLinearGradient(0, 0, 0, 120)
            shade.addColorStop(0, "#96031122")
            shade.addColorStop(1, "transparent")
            c.fillStyle = shade
            c.fillRect(0, 0, 1920, 120)
        }
    }
    Rectangle { anchors.fill: parent; color: desk.tone }

    Item {
        id: plane
        objectName: "studyPlane"
        width: 1000; height: 720
        // 以包边四角确定单个平面投影。远、近边以窗心为轴，纵线共用消失点。
        readonly property real depth: 1776 / 1110 - 1
        readonly property real horizontal: desk.sx * 1776 / 1020
        readonly property real vertical: desk.sy * 375 / 736
        x: 960 * desk.sx
        y: 639 * desk.sy
        transform: Matrix4x4 {
            matrix: Qt.matrix4x4(plane.horizontal, 0, 0, -500 * plane.horizontal,
                                 0, plane.vertical, 0, 8 * plane.vertical,
                                 0, 0, 1, 0,
                                 0, -plane.depth / 736, 0, 1 + 728 * plane.depth / 736)
        }
        // Canvas 首次上传纹理可能晚于第一帧。直接用场景图遮住原画旧垫，避免首帧或进场渐变时透出歪格。
        Rectangle {
            objectName: "studyUnderlay"
            x: -9; y: -7; width: 1018; height: 734
            radius: 18
            color: "#092839"
            border.color: "#b89b63"
            border.width: 2
        }
        MatBinding { solid: true }
        FieldGrid {
            objectName: "studyGrid"
            anchors.fill: parent
            cellOpacity: 0.11
            cornerOpacity: 0.84
        }
    }
    Image {
        objectName: "walnutSlate"
        source: "art/observatory/walnut.webp"
        y: 168 * desk.sy
        width: 560 * desk.sx
        height: 648 * desk.sy
        mipmap: true
    }
    // 玻璃支架和抽屉随室内物件复位，不裁掉其间露出的桌面。
    Canvas {
        objectName: "studyFeet"
        width: 2560; height: 300
        y: 626 * desk.sy
        transform: Scale { xScale: desk.width / 2560; yScale: desk.height / 1440 }
        onPaint: {
            const c = getContext("2d")
            c.reset()
            c.scale(width / 1920, width / 1920)
            c.translate(0, -626)
            const feet = "M551 626H1369V715Q1384 718 1376 749L1379 763L1393 770V782Q1352 790 1310 781V769H610V781Q570 790 528 781V768L544 763L547 748Q538 721 551 715Z"
                + " M1488 626H1798L1809 772L1797 775H1448Q1430 771 1436 749L1444 736V684Q1425 657 1488 626Z"
            // 接触阴影压在卡垫之上，近处窄而深，向外逐渐散开。
            function shadow(x,y,w,h,strength) {
                c.save()
                c.translate(x,y)
                c.scale(w,h)
                const fade = c.createRadialGradient(0,0,0,0,0,1)
                fade.addColorStop(0, "#020209")
                fade.addColorStop(0.51, "#9f030414")
                fade.addColorStop(1, "#00030414")
                c.globalAlpha = strength
                c.fillStyle = fade
                c.fillRect(-1,-1,2,2)
                c.restore()
            }
            shadow(960,774,528,36,0.65)
            shadow(960,771,492,13,0.88)
            for (const x of [565,1352]) {
                shadow(x-6,784,75,16,0.88)
                shadow(x,782,50,7,1)
            }
            shadow(1612,776,267,43,0.86)
            shadow(1620,774,228,14,0.98)
            c.path = feet
            c.clip()
            c.drawImage(study, 0, 0, 1920, 1080)
            c.fillStyle = tone
            c.fillRect(0, 626, 1920, 168)
        }
        readonly property color tone: desk.tone
        onToneChanged: requestPaint()
    }
}
