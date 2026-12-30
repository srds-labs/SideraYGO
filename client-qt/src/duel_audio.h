#pragma once
#include <QObject>
#include <QTimer>
#include <memory>
#include <QThreadPool>
#include <functional>
#include <atomic>

namespace sidera {
// 复用仓库已使用的 miniaudio；资源只读，音频设备不可用时不影响决斗。
class DuelAudio final : public QObject {
    Q_OBJECT
    Q_PROPERTY(int soundVolume READ soundVolume WRITE setSoundVolume NOTIFY soundVolumeChanged)
public:
    explicit DuelAudio(QObject* parent=nullptr);
    ~DuelAudio() override;
    void setRoot(const QString& root);
    int soundVolume() const { return soundVolume_; }
    void setSoundVolume(int percent);
    void play(const QStringList& paths);
    bool startOffline();
    QByteArray mixFrames(int frames);
    void setScene(const QString& scene);
signals:
    void soundVolumeChanged();
private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
    QThreadPool queue_;
    std::atomic<int> pendingEffects_{0};
    bool offline_=false,workerStarted_=false;
    void stopWorker();
    QString root_,scene_;
    QTimer timer_;
    int soundVolume_=100;
    void applySoundVolume(int percent);
    void dispatch(std::function<void(Impl&)> command);
};
}
