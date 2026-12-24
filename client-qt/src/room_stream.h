#pragma once
#include <QThread>
#include <QJsonObject>
#include <QMutex>
namespace sidera {
// WinHTTP handles the TLS upgrade, fragmentation and ping/pong on a worker thread.
class RoomStream final : public QThread {
    Q_OBJECT
public:
    void stop();
signals:
    void eventReceived(const QJsonObject& message);
private:
    void run() override;
    QMutex mutex_;
    void* socket_=nullptr;
};
}
