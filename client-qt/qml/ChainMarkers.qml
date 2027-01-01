import QtQuick

Item {
    id: chainLayer
    required property var links
    required property Item field
    required property Item hand
    required property Item otherHand
    property real playbackRate: 1
    property Item hoveredBadge
    readonly property int hoveredNumber: hoveredBadge?.link.number || 0
    readonly property string digitFamily: digits.name
    property int hoveredInstance: 0
    FontLoader { id: digits; source: "art/Oxanium.ttf" }
    onHoveredNumberChanged: {
        if (hoveredInstance && client.hoveredInstance === hoveredInstance) client.hoveredInstance = 0
        hoveredInstance = links.find(l => l.number === hoveredNumber)?.traceInstance || 0
        if (hoveredInstance) client.hoveredInstance = hoveredInstance
    }
    readonly property var active: links.filter(l => !l.solved && !l.negated)
    // 共用相位，追加和移除环号都不重播已有环的流光。
    property real phase: 0
    FrameAnimation {
        running: chainLayer.visible && chainLayer.active.length > 0
        onTriggered: chainLayer.phase += frameTime * 1.95 * chainLayer.playbackRate
    }
    readonly property var previewLink: active.find(l => l.number === hoveredNumber)
        || active.find(l => l.resolving) || active[active.length-1] || null
    onActiveChanged: if (!active.some(l => l.number === hoveredNumber)) hoveredBadge = null

    function poseFor(zone) {
        if (!zone) return null
        if (zone.location === 2) return {center:(zone.player ? otherHand : hand).markerCenter(zone.sequence,chainLayer)}
        return field.pointFor(zone,chainLayer)
    }
    // 同一牌堆的环号共用堆顶，按环号错开。
    function groupKey(link) {
        const z = link.traceZone
        if (!z) return ""
        const shared = [16,32,64].includes(z.location)
        return [z.player,z.location,shared ? -1 : z.sequence].join("/")
    }
    // 追加一环只创建一个新标记，避免原有环号重新入场或丢失悬停。
    ListModel { id: markerRows }
    function syncSlots() {
        while (markerRows.count < links.length) markerRows.append({slotIndex:markerRows.count})
        if (markerRows.count > links.length) markerRows.remove(links.length,markerRows.count-links.length)
    }
    onLinksChanged: syncSlots()
    Component.onCompleted: syncSlots()
    Repeater {
        model: markerRows
        delegate: ChainBadge {
            required property int index
            markers: chainLayer
            link: chainLayer.links[index] || ({})
            readonly property var pose: {
                const layout = [chainLayer.width,chainLayer.height,chainLayer.field.fitScale,
                                chainLayer.hand.width,chainLayer.hand.height,chainLayer.hand.cards.length,chainLayer.otherHand.cards.length]
                return chainLayer.poseFor(link.traceZone)
            }
            readonly property string key: chainLayer.groupKey(link)
            peers: chainLayer.active.filter(l => chainLayer.groupKey(l) === key)
            objectName: "chainMarker-"+(link.number || 0)
            visible: !!pose && rank >= 0
            center: pose ? Qt.point(pose.center.x,pose.center.y) : Qt.point(0,0)
            unit: chainLayer.field.fitScale
        }
    }
}
