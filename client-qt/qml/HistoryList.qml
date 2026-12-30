import QtQuick
import QtQuick.Controls

// 按首行和行内位置回看，贴底时才追随新消息。
ListView {
    id: list
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    ScrollBar.vertical: SideraScrollBar {
        id: bar
        // 拖动滚动条直接改变 contentY，不触发 ListView 的 movementEnded。
        onPressedChanged: {
            if (pressed || !list.bySerial) return
            list.savePosition()
            if (list.journalPending) list.syncJournal()
        }
    }
    readonly property bool scrolling: moving || (bySerial !== null && bar.pressed)
    property int readingIndex: -1
    property real readingOffset: 0
    property string readingKey: ""
    // 对局内累计淘汰的行数，即使连续内容完全一致也能跟随原行。
    property int firstSerial: 0
    property int savedSerial: 0
    property bool unread: false
    property string lastRow: ""
    // 对局记录按公开事件的序号增删。保留重叠区的行，避免整表替换时卡图重新加载。
    property var journal: []
    property bool journalPending: false
    property var bySerial: null
    property int latestSerial: 0
    property var serials: []
    ListModel { id: keys }
    model: bySerial ? keys : journal
    // 只复用按序号绑定的对局记录。聊天气泡仍按发送者分组。
    reuseItems: bySerial !== null
    onJournalChanged: syncJournal()
    function syncJournal() {
        // 拖动中改变总高度会让滚动条在松手时按新比例跳位。只保留最新快照。
        journalPending = bar.pressed && !!bySerial && !!journal[0]?.serial
        if (journalPending) return
        if (!journal[0]?.serial) {
            bySerial = null
            latestSerial = 0
            serials = []
            keys.clear()
            return
        }
        const next = {}, order = []
        let tail = 0
        for (const entry of journal) {
            const serial = entry.serial
            order.push(serial)
            next[serial] = entry
            // 逆序处理连锁时，新增结果可能只更新了前面的某一环。
            tail = Math.max(tail,entry.latestSerial || serial)
        }
        const previous = latestSerial
        latestSerial = tail
        let expired = 0
        const old = serials
        while (expired < old.length && old[expired] < order[0]) ++expired
        if (expired) keys.remove(0,expired)
        // 录像回跳、重开或过滤范围改变时，从首个不同的序号起替换。
        let shared = 0
        while (shared + expired < old.length && shared < order.length
               && old[shared + expired] === order[shared]) ++shared
        if (shared < keys.count) keys.remove(shared,keys.count-shared)
        bySerial = next
        serials = order
        // 一次定位可能补入数百条记录。整段提交，只触发一次视图更新。
        if (shared < order.length) keys.append(order.slice(shared).map(serial => ({serial})))
        const anchor = Math.max(0,readingIndex-expired)
        if (readingIndex >= 0 && anchor < shared) {
            readingIndex = anchor
            readingKey = rowKey(readingIndex)
            if (tail > previous) unread = true
        } else if (moving) {
            if (!atYEnd && tail > previous) unread = true
        } else {
            showLatest()
        }
    }
    onFirstSerialChanged: {
        if (readingIndex >= 0 && firstSerial > savedSerial && !atYEnd) unread = true
        Qt.callLater(restore)
    }

    function showLatest() {
        unread = false
        readingIndex = -1
        readingKey = ""
        positionViewAtEnd()
    }
    function rowKey(i) {
        // 结算、公开对象等会原位更新同一条记录。
        if (bySerial) return String(journal[i]?.serial)
        // 用相邻记录区分同一人连续发送的相同消息，不把界面标记写入对局。
        return JSON.stringify([model[i], i > 0 ? model[i-1] : null, i > 1 ? model[i-2] : null])
    }
    onMovementEnded: savePosition()
    function savePosition() {
        if (atYEnd) { showLatest(); return }
        readingIndex = indexAt(1,contentY)
        if (readingIndex < 0) readingIndex = indexAt(1,contentY + spacing)
        const first = itemAtIndex(readingIndex)
        if (first) {
            readingOffset = contentY - first.y
            savedSerial = firstSerial
            readingKey = rowKey(readingIndex)
        }
    }
    function restore() {
        if (scrolling) return
        if (readingIndex < 0 || readingIndex >= count) { showLatest(); return }
        // 达到条数上限后旧行从头部退出，原来的首行只会前移。
        if (firstSerial < savedSerial) { showLatest(); return }
        let index = Math.max(0,readingIndex - (firstSerial-savedSerial))
        if (firstSerial === savedSerial)
            while (index > 0 && rowKey(index) !== readingKey) --index
        savedSerial = firstSerial
        readingKey = rowKey(index)
        readingIndex = index
        positionViewAtIndex(readingIndex, ListView.Beginning)
        const first = itemAtIndex(readingIndex)
        if (first) contentY = Math.max(originY, first.y + readingOffset)
        returnToBounds()
    }
    onModelChanged: {
        const tail=model && model.length ? JSON.stringify([model.length,model[model.length-1]]) : ""
        if (readingIndex >= 0 && !atYEnd && tail!==lastRow) unread=true
        lastRow=tail
        Qt.callLater(restore)
    }
    onAtYEndChanged: if (atYEnd) unread = false
    onHeightChanged: Qt.callLater(restore)
    onContentHeightChanged: {
        if (readingIndex >= 0 || scrolling) return
        // 连锁分支在布局时才确定高度，按末行实际下沿在同一帧贴底。
        // 长列表的 contentHeight 含估算值，末行尚未创建时仍等布局完成。
        const last = bySerial && count ? itemAtIndex(count-1) : null
        if (last) contentY = Math.max(originY, last.y + last.height - height)
        Qt.callLater(restore)
    }
}
