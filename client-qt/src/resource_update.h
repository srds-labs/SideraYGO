#pragma once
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
QList<ResourcePackage> parseResourcePackages(const QByteArray& data);
QString resourceVersion(const QByteArray& catalog);
QString activeResourceRoot(const QString& home);
void validateResourceLocation(const QString& home);
QString resourceHomeForRuntime(const QString& applicationDirectory);

class ResourceUpdate : public QThread {
    Q_OBJECT
public:
    explicit ResourceUpdate(QString home, bool verifyInstalled = false, QObject* parent = nullptr);
    QString home() const { return home_; }
    QString resultRoot, error;
    bool succeeded = false;
signals:
    void progress(const QString& message, double fraction);
    void versionCheckFinished();
protected:
    void run() override;
    virtual QByteArray fetch(QNetworkAccessManager& network, const QUrl& url, qint64 limit,
                             QIODevice* output = nullptr, const QByteArray& body = {},
                             std::function<void(qint64)> onBytes = {});
private:
    QString home_;
    bool verifyInstalled_;
};
}
