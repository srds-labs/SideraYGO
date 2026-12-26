import QtQuick

// 只调度可推迟的界面工作。规则、输入和当前帧必须出现的卡面不能依赖队列。
FrameAnimation {
    id: queue
    property bool suspended: false
    property int pending: 0
    property var jobs: new Map()
    running: pending>0 && !suspended

    // 同一对象只保留最后一次请求，换图、换局或销毁后不再执行旧请求。
    function enqueue(owner,callback) {
        if (!owner) return
        jobs.set(owner,callback)
        pending=jobs.size
    }
    function drain(limit) {
        let remaining=Math.min(limit,jobs.size)
        const start=Date.now()
        // 按首次入队顺序处理。先移除再调用，自行重新排队时最早下一帧继续。
        for (const owner of jobs.keys()) {
            if (remaining--<=0) break
            const run=jobs.get(owner)
            jobs.delete(owner)
            if (owner && Qt.isQtObject(owner)) run()
            if (Date.now()-start>=2) break
        }
        pending=jobs.size
    }
    // 前一帧已经很慢时仍推进一个小任务，避免持续动画饿死缩略图。
    onTriggered: drain(frameTime>0.022 ? 1 : 4)
}
