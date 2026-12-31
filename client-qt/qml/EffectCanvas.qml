import QtQuick

// 后台画布未画好时，直接合成可能闪出一帧黑块。保持绘制和动画计时，
// 只在首帧完成前隐藏输出。静态卡边和逐帧视频导出仍然同步显示。
Canvas {
    id: effect
    property bool threaded: true
    property real effectOpacity: 1
    property bool firstFrameReady: false
    // Qt 创建上下文后不能切换绘制模式。导出窗口在创建时就指定 videoRendering。
    Binding on renderStrategy {
        when: !effect.context
        value: effect.threaded && !effect.Window.window?.videoRendering ? Canvas.Threaded : Canvas.Immediate
        restoreMode: Binding.RestoreNone
    }
    opacity: renderStrategy === Canvas.Immediate || firstFrameReady ? effectOpacity : 0
    onPainted: firstFrameReady = true
    onAvailableChanged: if (!available) firstFrameReady = false
}
