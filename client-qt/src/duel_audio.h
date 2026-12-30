#pragma once
#include <QObject>
#include <QTimer>
#include <memory>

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
    QString root_,scene_,currentTrack_;
    QTimer timer_;
    bool musicEnabled_=true;
    int soundVolume_=100;
    float musicVolume_=1;
    void applySoundVolume(int percent);
    bool initialize();
    void refresh();
};
}
