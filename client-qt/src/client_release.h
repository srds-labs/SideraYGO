#pragma once
#include <QProcess>
#include <QElapsedTimer>
#include <QTemporaryDir>
#include <QTimer>
#include <memory>

namespace sidera {
class ClientRelease final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString phase READ phase NOTIFY changed)
    Q_PROPERTY(bool enabled READ enabled NOTIFY changed)
    Q_PROPERTY(QString checkResult READ checkResult NOTIFY changed)
    Q_PROPERTY(int build READ build NOTIFY changed)
    Q_PROPERTY(QString mirror READ mirror NOTIFY changed)
    Q_PROPERTY(QString notes READ notes NOTIFY changed)
    Q_PROPERTY(QString installedNotes READ installedNotes CONSTANT)
    Q_PROPERTY(bool fullInstaller MEMBER fullInstaller_ NOTIFY progressChanged)
    Q_PROPERTY(int updateStep MEMBER step_ NOTIFY progressChanged)
    Q_PROPERTY(qint64 receivedBytes MEMBER received_ NOTIFY progressChanged)
    Q_PROPERTY(qint64 totalBytes MEMBER total_ NOTIFY progressChanged)
public:
    ClientRelease();
    void check();
    bool enabled() const { return !helper_.program().isEmpty(); }
    QString checkResult() const { return checkResult_; }
    Q_INVOKABLE void checkNow();
    void checkAfterEngineFailure();
    QString phase() const { return phase_; }
    QString mirror() const { return mirror_; }
    QString notes() const { return notes_; }
    QString installedNotes() const;
    int build() const { return build_; }
    Q_INVOKABLE void install();
    Q_INVOKABLE void dismiss();
    Q_INVOKABLE void pause();
    Q_INVOKABLE void restart();
    bool restartRequested() const { return restart_; }
    bool launchUpdated() const;
signals:
    void changed();
    void progressChanged();
private:
    void run(bool checkOnly);
    void setPhase(const QString& phase);
    void completed(bool successful);
    void readOutput();
    QByteArray output_;
    int step_ = 0;
    qint64 received_ = 0, total_ = 0;
    QProcess helper_;
    QString phase_,checkResult_,notes_;
    QElapsedTimer failureCheck_;
    QTimer poll_;
    std::unique_ptr<QTemporaryDir> pauseDir_;
    QString mirror_;
    int deferred_ = 0;
    bool automatic_ = false;
    int build_ = 0;
    bool fullInstaller_ = false;
    bool restart_ = false;
};
}
