#include "window_display.h"
#include <QCoreApplication>
#include <QKeyEvent>
#include <QMouseEvent>
#include <QSettings>
#include <QTimer>

namespace sidera {
WindowDisplay::WindowDisplay(QWindow* window) : QObject(window), window_(window) {
    // 先于 Qt Quick Overlay 的窗口过滤器更新外部点击策略，不吞掉对局或组卡的按键。
    QCoreApplication::instance()->installEventFilter(this);
    connect(window, &QWindow::screenChanged, this, &WindowDisplay::watch);
    watch(window->screen());
}

void WindowDisplay::watch(QScreen* screen) {
    if (screen_) disconnect(screen_, nullptr, this, nullptr);
    screen_ = screen;
    if (screen) {
        connect(screen, &QScreen::availableGeometryChanged, this, &WindowDisplay::refresh);
        connect(screen, &QScreen::geometryChanged, this, &WindowDisplay::refresh);
        connect(screen, &QScreen::logicalDotsPerInchChanged, this, &WindowDisplay::refresh);
    }
    refresh();
}

void WindowDisplay::refresh() {
    // 等待系统完成跨屏缩放和窗口边框的变更。
    QTimer::singleShot(0, this, [this] {
        if (!screen_) return;
        if (window_->visibility() != QWindow::FullScreen) borders_ = window_->frameMargins();
        emit metricsChanged();
        if (persist_ && window_->visibility() == QWindow::Windowed)
            fit(window_->geometry());
    });
}

QSize WindowDisplay::usable() const {
    if (!screen_) return window_->size();
    return screen_->availableGeometry().marginsRemoved(borders_).size().expandedTo(QSize(1,1));
}

QSize WindowDisplay::minimum() const {
    // 保留约 16:9 的常用小窗；高缩放或低分屏上同时受实际工作区限制。
    const QSize limit = usable();
    return QSize(960, 540).boundedTo(limit * 0.92).expandedTo(QSize(1,1));
}

void WindowDisplay::fit(QRect target) {
    if (!screen_) return;
    auto area = screen_->availableGeometry().marginsRemoved(borders_);
    target.setSize(target.size().expandedTo(minimum()).boundedTo(usable()));
    if (target.left() < area.left()) target.moveLeft(area.left());
    if (target.top() < area.top()) target.moveTop(area.top());
    if (target.right() > area.right()) target.moveRight(area.right());
    if (target.bottom() > area.bottom()) target.moveBottom(area.bottom());
    if (target != window_->geometry()) window_->setGeometry(target);
}

bool WindowDisplay::resizePixels(int width, int height) {
    if (!screen_ || width <= 0 || height <= 0) return false;
    const auto size = QSize(width,height) / ratio();
    if (size != size.boundedTo(usable()).expandedTo(minimum())) return false;
    const auto center = screen_->availableGeometry().center();
    window_->showNormal();
    borders_ = window_->frameMargins();
    QRect target(QPoint(), size);
    target.moveCenter(center);
    fit(target);
    if (persist_) {
        QSettings settings;
        settings.setValue("display/fullScreen", false);
        settings.setValue("display/windowPixels", size * ratio());
    }
    return true;
}

void WindowDisplay::setFullScreen(bool enabled) {
    if (enabled == (window_->visibility() == QWindow::FullScreen)) return;
    if (enabled) {
        maximize_ = window_->visibility() == QWindow::Maximized;
        if (!maximize_) normal_ = window_->geometry();
        window_->showFullScreen();
    } else if (maximize_) {
        window_->showMaximized();
    } else {
        window_->showNormal();
        borders_ = window_->frameMargins();
        fit(normal_);
    }
    if (persist_) {
        QSettings settings;
        settings.setValue("display/fullScreen", enabled);
        if (maximize_) settings.remove("display/windowPixels");
        else settings.setValue("display/windowPixels", normal_.size() * ratio());
    }
}

void WindowDisplay::restore() {
    persist_ = true;
    QSettings settings;
    const auto pixels = settings.value("display/windowPixels").toSize();
    if (pixels.isValid() && screen_) {
        borders_ = window_->frameMargins();
        const auto size = (pixels / ratio()).expandedTo(minimum()).boundedTo(usable());
        normal_ = QRect(QPoint(),size);
        normal_.moveCenter(screen_->availableGeometry().center());
        maximize_ = false;
        if (window_->visibility() != QWindow::FullScreen) {
            window_->showNormal();
            fit(normal_);
        }
    }
}

bool WindowDisplay::eventFilter(QObject* receiver, QEvent* event) {
    if (receiver != window_) return false;
    if (event->type() == QEvent::MouseButtonPress || event->type() == QEvent::MouseButtonDblClick
            || event->type() == QEvent::TouchBegin) {
        const bool dismiss = event->type() == QEvent::TouchBegin
            || static_cast<QMouseEvent*>(event)->button() == Qt::LeftButton;
        if (dismissOnPress_ != dismiss) {
            dismissOnPress_ = dismiss;
            emit dismissOnPressChanged();
        }
    }
    if (event->type() == QEvent::DevicePixelRatioChange) refresh();
    if (event->type() != QEvent::KeyPress) return false;
    const auto* key = static_cast<QKeyEvent*>(event);
    if (key->key() != Qt::Key_F11 || key->modifiers() != Qt::NoModifier) return false;
    if (!key->isAutoRepeat()) setFullScreen(window_->visibility() != QWindow::FullScreen);
    return true;
}
}
