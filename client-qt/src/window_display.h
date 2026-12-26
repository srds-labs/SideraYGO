#pragma once
#include <QPointer>
#include <QScreen>
#include <QWindow>

namespace sidera {
// Qt 用逻辑像素管理窗口，显示页输入和输出均为内容区的物理像素。
class WindowDisplay final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QSize usable READ usable NOTIFY metricsChanged)
    Q_PROPERTY(QSize minimum READ minimum NOTIFY metricsChanged)
    Q_PROPERTY(qreal ratio READ ratio NOTIFY metricsChanged)
    Q_PROPERTY(bool dismissOnPress READ dismissOnPress NOTIFY dismissOnPressChanged)
public:
    explicit WindowDisplay(QWindow* window);
    bool dismissOnPress() const { return dismissOnPress_; }
    QSize usable() const;
    QSize minimum() const;
    qreal ratio() const { return window_->devicePixelRatio(); }
    Q_INVOKABLE void setFullScreen(bool enabled);
    Q_INVOKABLE bool resizePixels(int width, int height);
    void restore();
signals:
    void metricsChanged();
    void dismissOnPressChanged();
private:
    void watch(QScreen* screen);
    void refresh();
    void fit(QRect target);
    bool eventFilter(QObject*, QEvent* event) override;
    QWindow* window_;
    QPointer<QScreen> screen_;
    QMargins borders_;
    QRect normal_;
    bool dismissOnPress_ = true;
    bool maximize_ = true;
    bool persist_ = false;
};
}
