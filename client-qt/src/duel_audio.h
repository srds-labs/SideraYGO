#pragma once
#include <QObject>
#include <QTimer>
#include <memory>

namespace sidera {
// 复用仓库已使用的 miniaudio；资源只读，音频设备不可用时不影响决斗。
class DuelAudio final : public QObject {
public:
    explicit DuelAudio(QObject* parent=nullptr);
    ~DuelAudio() override;
    void setRoot(const QString& root);
    void play(const QString& name, float rate=1);
    void setScene(const QString& scene);
private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
    QString root_,scene_,currentTrack_;
    QTimer timer_;
    bool enabled_=true,musicEnabled_=true;
    float soundVolume_=1,musicVolume_=1;
    bool initialize();
    void refresh();
};
}
