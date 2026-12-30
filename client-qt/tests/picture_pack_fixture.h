#pragma once

#include "card_picture_pack.h"
#include <QImage>
#include <QTcpServer>
#include <QTcpSocket>
#include <QtTest>

namespace sidera {
class PicturePackFixture {
public:
    QTemporaryDir folder;
    QTcpServer server;
    CardPicturePack pack;
    QMap<int,QByteArray> images;
    QHash<QByteArray,int> hits, sources;
    QByteArray badList, hold, corrupt, redirect;
    int failures=0;

    static QByteArray image(QRgb color) {
        QImage test(20,30,QImage::Format_RGB32);
        test.fill(color);
        QByteArray result;
        QBuffer buffer(&result);
        buffer.open(QIODevice::WriteOnly);
        if(!test.save(&buffer,"WEBP")) qFatal("WebP fixture unavailable");
        return result;
    }
    QByteArray metadata() const {
        QByteArray result;
        for(auto it=images.begin();it!=images.end();++it)
            result+=QByteArray::number(it.key())+".webp:"+QByteArray::number(it.value().size())
                +",1796437059,"+QCryptographicHash::hash(it.value(),QCryptographicHash::Md5).toHex()+"\n";
        return result;
    }
    void configure(CardPicturePack& target) {
        target.endpoint_=QString("http://127.0.0.1:%1/").arg(server.serverPort());
        target.minimumRows_=3;
    }
    void init(CardPicturePack& target, bool offline=false, const QString& source="ygopro") {
        configure(target);
        target.initialize(folder.path(),offline,source);
    }
    // 冷启动 UI 测试直接准备已校验的旧缓存快照，不逐张发网络请求。
    bool installedFixture(const QString& root) const {
        if(!QDir().mkpath(root)) return false;
        QJsonArray stamps;
        for(auto it=images.begin();it!=images.end();++it) {
            QFile imageFile(root+"/"+QString::number(it.key())+".webp");
            if(!imageFile.open(QIODevice::WriteOnly) || imageFile.write(it.value())!=it.value().size()) return false;
            imageFile.close();
            stamps.append(-QFileInfo(imageFile).lastModified().toMSecsSinceEpoch());
        }
        const auto body=QJsonDocument(QJsonObject{{"source","ygopro"},
            {"metadata",QString::fromLatin1(metadata())},{"stamps",stamps}}).toJson(QJsonDocument::Compact);
        const auto bytes=QCryptographicHash::hash(body,QCryptographicHash::Sha256).toHex()+body;
        QFile snapshot(root+"/active.pack");
        return snapshot.open(QIODevice::WriteOnly) && snapshot.write(bytes)==bytes.size();
    }
    PicturePackFixture() {
        images={{0,image(0xff000000)},{11,image(0xff0000ff)},{22,image(0xff00ff00)}};
        if(!folder.isValid() || !server.listen(QHostAddress::LocalHost)) qFatal("No fixture server");
        QObject::connect(&server,&QTcpServer::newConnection,&server,[this] {
            auto socket=server.nextPendingConnection();
            QObject::connect(socket,&QTcpSocket::readyRead,socket,[this,socket] {
                if(!socket->peek(4096).contains("\r\n\r\n")) return;
                const auto path=socket->readAll().split(' ').value(1).split('/');
                ++sources[path.value(1)];
                const auto name=path.last();
                ++hits[name];
                if(name==hold) return;
                const auto isList=name=="metadata";
                auto bytes=isList ? (badList.isEmpty()?metadata():badList) : images.value(name.split('.').first().toInt());
                if(name==corrupt && failures-->0) bytes.fill('X');
                QByteArray header="HTTP/1.1 200 OK\r\n";
                if(name==redirect) header="HTTP/1.1 302 Found\r\nLocation: /jp/metadata\r\n";
                socket->write(header+"Connection: close\r\nContent-Length: "+QByteArray::number(bytes.size())
                    +"\r\nETag: \""+QCryptographicHash::hash(bytes,QCryptographicHash::Md5).toHex()+"\"\r\n\r\n"+bytes);
                socket->disconnectFromHost();
            });
        });
        init(pack);
    }
    QVariantMap state() const { return pack.states().value("ygopro").toMap(); }
    QString phase() const { return state().value("phase").toString(); }
    QString path(int code) const { return QUrl(pack.picture("ygopro",code)).toLocalFile(); }
    void write(const QString& path, const QByteArray& bytes) {
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly));
        QCOMPARE(f.write(bytes),bytes.size());
    }
};
}
