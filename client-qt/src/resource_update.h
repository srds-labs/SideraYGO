#pragma once
#include "card_catalog.h"
#include "mycard_library.h"
#include <memory>
#include <QMap>
#include <QThread>
#include <QUrl>
#include <functional>
class QNetworkAccessManager;
class QIODevice;

namespace sidera {
struct ResourcePackage {
    QString name;
    qint64 size = 0;
    QByteArray sha256;
    QList<QUrl> urls;
};
// 协议解析和落盘边界独立于界面；只管理上游公共资源，不管理玩家数据。
bool safeResourcePath(const QString& path);
bool managedResourcePath(const QString& path);
QMap<QString, QByteArray> parseResourceChecksums(const QByteArray& data);
QMap<QString, QByteArray> resourceScriptChecksums(const QByteArray& data, bool expansion);
QList<ResourcePackage> parseResourcePackages(const QByteArray& data);
QList<QUrl> preferredResourceSources(QNetworkAccessManager& network,const ResourcePackage& package,qint64 offset);
QString resourceVersion(const QByteArray& catalog);
QString activeResourceRoot(const QString& home);
QString activeSuperPreRoot(const QString& home);
QString replayScriptRoot(const QString& home);
void validateResourceLocation(const QString& home);
QString resourceHomeForRuntime(const QString& applicationDirectory);

class ResourceUpdate : public QThread {
    Q_OBJECT
public:
    explicit ResourceUpdate(QString home, bool verifyInstalled = false, QObject* parent = nullptr);
    void setLocalLibrary(const MyCardLibrary& library) { library_=library; }
    QString home() const { return home_; }
    void startReplayCompatibility() {
        if(isRunning())return;
        compatibilityOnly_=true;
        start(QThread::LowPriority);
    }
    QString resultRoot, error;
    bool succeeded = false;
    bool checkOnly = false;
    bool deferredBaseCheck = false;
    QStringList changes;
    QStringList requestTrace;
    std::unique_ptr<LoadedResources> prepared;
public slots:
    void installPending() {
        if(isRunning())return;
        checkOnly=false;
        prepareForUse_=true;
        start(QThread::LowPriority);
    }
signals:
    void progress(const QString& message, double fraction);
    void packState(int current,int completed);
    void waitingForPackage(const QString& label);
protected:
    QUrl alternate_;
    void run() override;
    virtual QByteArray fetch(QNetworkAccessManager& network, const QUrl& url, qint64 limit,
                             QIODevice* output = nullptr, const QByteArray& body = {},
                             std::function<void(qint64)> onBytes = {});
private:
    QList<ResourcePackage> incrementalPackages(QNetworkAccessManager& network,const QString& module,
        const QString& version,const QJsonArray& changed,const QString& label,qint64 limit);
    void download(QNetworkAccessManager& network, const ResourcePackage& package, const QString& archive,
                  const QString& label, qint64 completed, qint64 total);
    QByteArray metadata(QNetworkAccessManager& network, const QUrl& url, qint64 limit,
                        const QString& label, const QUrl& mirror = {}, QList<ResourcePackage>* packages = nullptr);
    void install(QNetworkAccessManager& network, const QString& module, const QString& version,
                 const QByteArray& checksums, const QString& previous, const QString& destination,
                 const QString& label, bool scriptsOnly = false);
    QString home_;
    MyCardLibrary library_;
    QList<MyCardInstallation> installations_;
    bool verifyInstalled_;
    void installReplayProcedure();
    bool compatibilityOnly_=false;
    bool prepareForUse_=false;
};
}
