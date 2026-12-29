import QtQuick

// 统一使用 24 单位画布，缩放时保持图标线条和轮廓一致。
Canvas {
    id: icon
    property string kind: "available"
    property color ink: "white"
    antialiasing: true
    onKindChanged: requestPaint()
    onInkChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    onPaint: {
        const ctx=getContext("2d")
        ctx.reset();ctx.clearRect(0,0,width,height);ctx.scale(width/24,height/24)
        ctx.strokeStyle=ink;ctx.fillStyle=ink;ctx.lineWidth=1.7
        ctx.lineCap="round";ctx.lineJoin="round"
        function stroke(...points) {
            ctx.beginPath()
            ctx.moveTo(points[0],points[1])
            for(let i=2;i<points.length;i+=2)ctx.lineTo(points[i],points[i+1])
            ctx.stroke()
        }
        function circle(x,y,r) {
            ctx.beginPath();ctx.arc(x,y,r,0,2*Math.PI);ctx.stroke()
        }
        if(kind==="star" || kind==="star-filled") {
            ctx.beginPath()
            ctx.moveTo(12,2)
            for(const [x,y] of [[15.1,8.3],[22,9.3],[17,14.2],[18.2,21.1],[12,17.8],
                                [5.8,21.1],[7,14.2],[2,9.3],[8.9,8.3]])ctx.lineTo(x,y)
            ctx.closePath()
            if(kind==="star-filled")ctx.fill()
            ctx.stroke()
        } else if(kind==="speaker") {
            stroke(3,9,7,9,12,5,12,19,7,15,3,15,3,9)
            for(const r of [5,9]) {
                ctx.beginPath();ctx.arc(12,12,r,-0.74,0.74);ctx.stroke()
            }
        } else if(kind==="screen") {
            ctx.strokeRect(2,4,20,13)
            stroke(12,17,12,21);stroke(8,21,16,21)
        } else if(kind==="close") {
            stroke(5,5,19,19);stroke(19,5,5,19)
        } else if(kind==="back" || kind==="forward") {
            if(kind==="forward"){ctx.translate(24,0);ctx.scale(-1,1)}
            stroke(11,4,3,12,11,20);stroke(4,12,21,12)
        } else if(kind==="download") {
            stroke(12,3,12,15);stroke(7,10,12,15,17,10);stroke(3,15,3,20,21,20,21,15)
        } else if(kind==="copy") {
            ctx.strokeRect(8,8,12,13)
            stroke(4,16,4,3,16,3)
        } else if(kind==="external") {
            stroke(5,19,18,6);stroke(7,6,18,6,18,17)
        } else if(kind==="chevron") {
            stroke(5,9,12,16,19,9)
        } else if(kind==="smile") {
            circle(12,12,9)
            stroke(9,9,9,10);stroke(15,9,15,10)
            ctx.beginPath();ctx.arc(12,12,5,Math.PI*0.18,Math.PI*0.82);ctx.stroke()
        } else if(kind==="latest") {
            stroke(5,5,12,12,19,5);stroke(5,12,12,19,19,12)
        } else if(kind==="pin") {
            ctx.translate(12,12);ctx.rotate(Math.PI/5)
            stroke(-5,-9,5,-9,4,-8,4,-2,7,2,-7,2,-4,-2,-4,-8,-5,-9)
            stroke(0,2,0,10)
        } else if(kind==="search") {
            circle(10,10,7);stroke(15,15,21,21)
        } else if(kind==="filter") {
            for(let i=0;i<3;i++) {
                const y=5+i*7,x=i===1?8:16
                stroke(2,y,x-2.2,y);circle(x,y,2.2);stroke(x+2.2,y,22,y)
            }
        } else if(kind==="new") {
            stroke(11,21,4,21,4,3,15,3,19,7,19,11)
            stroke(13,17,22,17);stroke(17.5,12.5,17.5,21.5)
        } else if(kind==="save") {
            stroke(3,3,17,3,21,7,21,21,3,21,3,3)
            stroke(8,3,8,9,16,9,16,3);stroke(7,21,7,14,17,14,17,21)
        } else if(kind==="edit" || kind==="save-as") {
            if(kind==="save-as")stroke(10,21,3,21,3,3,14,3,14,6)
            else stroke(13,21,21,21)
            stroke(6,18,7,13,17,3,21,7,11,17,6,18);stroke(14,6,18,10)
        } else if(kind==="link") {
            ctx.translate(12,12);ctx.rotate(-Math.PI/4)
            stroke(-5,0,5,0)
            for(let i=0;i<2;i++){
                ctx.beginPath();ctx.moveTo(2,-4);ctx.lineTo(7,-4)
                ctx.arc(7,0,4,-Math.PI/2,Math.PI/2);ctx.lineTo(2,4);ctx.stroke()
                ctx.rotate(Math.PI)
            }
        } else if(kind==="folder" || kind==="import" || kind==="export") {
            stroke(3,19,3,5,10,5,12,8,21,8,21,19,3,19)
            if(kind==="import"){stroke(12,10,12,16);stroke(9,13,12,16,15,13)}
            if(kind==="export"){stroke(12,16,12,10);stroke(9,13,12,10,15,13)}
        } else if(kind==="delete") {
            stroke(3,6,21,6);stroke(9,6,9,3,15,3,15,6)
            stroke(6,6,7,21,17,21,18,6);stroke(10,10,10,17);stroke(14,10,14,17)
        } else if(kind==="history-expand") {
            stroke(4,10,4,4,10,4);stroke(14,4,20,4,20,10)
            stroke(4,14,4,20,10,20);stroke(14,20,20,20,20,14)
        } else if(kind==="history-ok") {
            ctx.lineWidth=2.4;stroke(4,12,10,18,20,6)
        } else if(kind==="history-attack") {
            stroke(5,19,9,15);stroke(4,12,12,20)
            stroke(7,15,18,3,22,2,20,7,10,17);stroke(3,18,6,21)
        } else if(kind==="history-ban") {
            circle(12,12,9);stroke(5.7,5.7,18.3,18.3)
        } else if(kind==="history-hand") {
            ctx.strokeRect(9,3,6,11);stroke(6,5,2,7,6,17)
            stroke(18,5,22,7,18,17);stroke(5,21,7,18,17,18,19,21)
        } else if(kind==="history-summon") {
            stroke(4,20,20,20);stroke(7,16,7,10,3,10,12,2,21,10,17,10,17,16,7,16)
        } else if(kind==="history-grave") {
            stroke(4,20,20,20);stroke(7,20,6,7,9,4,15,4,18,7,17,20);stroke(10,9,14,9)
        } else if(kind==="history-life") {
            stroke(2,13,7,13,10,4,14,20,17,11,22,11)
        } else if(kind==="history-card") {
            ctx.strokeRect(5,3,14,18);stroke(9,12,15,12);stroke(12,9,12,15)
        } else if(kind==="log") {
            stroke(5,3,19,3,19,21,5,21,5,3)
            for(let y=8;y<=16;y+=4)stroke(9,y,y===16?12:15,y)
        } else if(kind==="send") {
            stroke(2,10,22,2,14,22,10,14,2,10);stroke(10,14,22,2)
        } else if(kind==="local") {
            ctx.strokeRect(2,4,20,13);stroke(12,17,12,21);stroke(7,21,17,21)
        } else if(kind==="server") {
            for(let i of [4,14]){ctx.strokeRect(3,i,18,6);stroke(6,i+3,7,i+3)}
        } else if(kind==="join") {
            stroke(13,3,20,3,20,21,13,21);stroke(2,12,15,12);stroke(10,7,15,12,10,17)
        } else if(kind==="turn-prev" || kind==="turn-next") {
            if(kind==="turn-prev"){ctx.translate(24,0);ctx.scale(-1,1)}
            stroke(4,5,11,12,4,19);stroke(13,5,20,12,13,19)
        } else if(kind==="swap") {
            stroke(3,8,20,8,15,3);stroke(21,16,4,16,9,21)
        } else if(kind==="info") {
            circle(12,12,9);stroke(12,11,12,17);stroke(12,7,12,7.4)
        } else if(kind==="spark") {
            stroke(10,3,12.5,10,20,13,12.5,15.5,10,22,7.5,15.5,1,13,7.5,10,10,3)
            stroke(19,2,19,8);stroke(16,5,22,5)
        } else if(kind==="remove-player") {
            circle(9,7,4);ctx.beginPath();ctx.arc(9,21,7,Math.PI,2*Math.PI);ctx.stroke()
            stroke(16,11,22,11)
        } else if(kind==="undo") {
            ctx.beginPath();ctx.moveTo(9,4);ctx.lineTo(4,9);ctx.lineTo(9,14)
            ctx.moveTo(4,9);ctx.lineTo(14,9);ctx.bezierCurveTo(22,9,22,20,14,20);ctx.lineTo(10,20);ctx.stroke()
        } else if(kind==="sort") {
            ctx.beginPath()
            for(let i=0;i<3;++i){ctx.moveTo(3,5+i*6);ctx.lineTo(14-3*i,5+i*6)}
            ctx.moveTo(18,4);ctx.lineTo(18,20)
            ctx.moveTo(14,16);ctx.lineTo(18,20);ctx.lineTo(22,16);ctx.stroke()
        } else if(kind==="reset") {
            ctx.beginPath();ctx.arc(12,12,8.5,-Math.PI*0.85,Math.PI*0.87);ctx.stroke()
            ctx.beginPath();ctx.moveTo(3.5,3);ctx.lineTo(3.5,9);ctx.lineTo(9.5,9);ctx.stroke()
        } else if(kind==="view") {
            ctx.beginPath();ctx.moveTo(1.5,12);ctx.bezierCurveTo(7,2.5,17,2.5,22.5,12)
            ctx.bezierCurveTo(17,21.5,7,21.5,1.5,12);ctx.closePath();ctx.stroke()
            ctx.beginPath();ctx.arc(12,12,3.2,0,2*Math.PI);ctx.stroke()
        } else if(kind==="confirm") {
            ctx.lineWidth=2.4;ctx.beginPath();ctx.moveTo(4,12);ctx.lineTo(9.5,17.5);ctx.lineTo(20,6.5);ctx.stroke()
        } else if(kind==="waiting") {
            ctx.beginPath();ctx.arc(12,12,9,0,2*Math.PI);ctx.stroke()
            ctx.beginPath();ctx.moveTo(12,6.5);ctx.lineTo(12,12);ctx.lineTo(16,14.5);ctx.stroke()
        } else if(kind==="pause") {
            ctx.fillRect(5,4,5,16);ctx.fillRect(14,4,5,16)
        } else if(kind==="play" || kind==="previous" || kind==="next") {
            if(kind==="previous"){ctx.translate(24,0);ctx.scale(-1,1)}
            if(kind!=="play")ctx.fillRect(18,4,2.5,16)
            ctx.beginPath()
            ctx.moveTo(kind==="play"?6:4,3);ctx.lineTo(kind==="play"?21:17,12)
            ctx.lineTo(kind==="play"?6:4,21);ctx.closePath();ctx.fill()
        } else if(kind==="film") {
            ctx.strokeRect(2,4,20,16)
            for(let x=5;x<22;x+=5){ctx.fillRect(x-1,6,2,2);ctx.fillRect(x-1,16,2,2)}
            ctx.beginPath();ctx.moveTo(10,8);ctx.lineTo(16,12);ctx.lineTo(10,16);ctx.closePath();ctx.fill()
        } else if(kind==="replay-save") {
            ctx.strokeRect(3,3,18,16)
            for(let x=6;x<=18;x+=6){ctx.beginPath();ctx.moveTo(x,3);ctx.lineTo(x,6);ctx.stroke()}
            ctx.beginPath();ctx.moveTo(12,9);ctx.lineTo(12,16);ctx.moveTo(8,12);ctx.lineTo(12,16);ctx.lineTo(16,12);ctx.stroke()
        } else if(kind==="exit-practice") {
            ctx.beginPath();ctx.moveTo(10,3);ctx.lineTo(4,3);ctx.lineTo(4,21);ctx.lineTo(10,21)
            ctx.moveTo(10,12);ctx.lineTo(21,12);ctx.moveTo(16,7);ctx.lineTo(21,12);ctx.lineTo(16,17);ctx.stroke()
        } else if(kind==="surrenderFilled") {
            ctx.lineWidth=2.1
            stroke(4.5,22,4.5,2.8)
            ctx.beginPath();ctx.moveTo(4.5,3.2);ctx.bezierCurveTo(10,-0.3,15,7,20,3.1)
            ctx.lineTo(20,14.4);ctx.bezierCurveTo(15,18,10,11.5,4.5,14.5)
            ctx.closePath();ctx.fill();ctx.stroke()
        } else if(kind==="surrender") {
            ctx.beginPath();ctx.moveTo(6,21);ctx.lineTo(6,3);ctx.stroke()
            ctx.beginPath();ctx.moveTo(6,4);ctx.bezierCurveTo(11,1,14,7,20,4)
            ctx.lineTo(20,14);ctx.bezierCurveTo(14,17,11,11,6,14);ctx.closePath();ctx.stroke()
        } else if(kind==="spread") {
            // 三张横向铺开的卡，保留每张被压住的外轮廓。
            stroke(6,5,2,5,2,19,6,19)
            stroke(11,5,7,5,7,19,11,19)
            ctx.strokeRect(12,5,10,14)
        } else if(kind==="shuffle") {
            ctx.lineWidth=1.42
            ctx.fillStyle="#0d1c35"
            for (const [x,y,angle] of [[6.5,8.65,-0.42],[17.5,8.65,0.42],[12,6.4,0]]) {
                ctx.save()
                ctx.translate(x,y); ctx.rotate(angle)
                ctx.beginPath(); ctx.roundedRect(-3.9,-5.6,7.8,11.2,1,1)
                ctx.fill(); ctx.stroke(); ctx.restore()
            }
            ctx.beginPath(); ctx.moveTo(4.7,19.1)
            ctx.bezierCurveTo(8.3,22.8,15.7,22.8,19.3,19.1)
            ctx.stroke()
            stroke(15.65,18.85,19.3,19.1,18.7,22.7)
        } else if(kind==="available") {
            ctx.beginPath();ctx.moveTo(14,3);ctx.lineTo(5,14);ctx.lineTo(11,14)
            ctx.lineTo(10,21);ctx.lineTo(19,10);ctx.lineTo(13,10);ctx.closePath();ctx.fill()
        } else {
            ctx.beginPath();ctx.moveTo(6,16);ctx.lineTo(7.5,13);ctx.lineTo(7.5,10)
            ctx.bezierCurveTo(7.5,4,16.5,4,16.5,10);ctx.lineTo(16.5,13);ctx.lineTo(18,16)
            ctx.closePath();ctx.stroke()
            ctx.beginPath();ctx.arc(12,17,2,0,Math.PI);ctx.stroke()
            ctx.beginPath();ctx.moveTo(12,3.5);ctx.lineTo(12,5.5);ctx.stroke()
            if(kind==="ignore") {
                ctx.beginPath();ctx.moveTo(3,3);ctx.lineTo(21,21);ctx.stroke()
            } else {
                ctx.beginPath();ctx.moveTo(4,6);ctx.quadraticCurveTo(1,10,4,13)
                ctx.moveTo(20,6);ctx.quadraticCurveTo(23,10,20,13);ctx.stroke()
            }
        }
    }
}
