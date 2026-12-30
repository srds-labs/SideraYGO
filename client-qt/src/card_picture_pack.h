#pragma once

#include <QObject>
#include <QVariantMap>
#include <atomic>
#include <memory>

namespace sidera {

// 每个图源只有一份已发布索引，未完成的下载不参与查卡。
class CardPicturePack final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantMap states READ states NOTIFY changed)
public:
    explicit CardPicturePack(QObject* parent = nullptr);
    ~CardPicturePack() override;
    void initialize(const QString& directory, bool offline, const QString& preferredSource);
    QVariantMap states() const { return states_; }
    bool ready(const QString& source) const;
    QString picture(const QString& source, quint32 code) const;
    Q_INVOKABLE void download(const QString& source);
    Q_INVOKABLE void pause(const QString& source);
    Q_INVOKABLE void check(const QString& source);
signals:
    void changed();
    void packChanged(const QString& source);
private:
    friend class PicturePackFixture;
    enum class Action { Restore, RestoreAndCheck, Download, Check };
    void start(const QString& source, Action action);
    void stop();
    QString directory_;
    bool offline_ = true;
    QString endpoint_ = "https://cdn.233.momobako.com/ygoimg/";
    int minimumRows_ = 15251; // 含 0.webp，2026-12 四套清单均为此数。
    QVariantMap states_;
    QHash<QString,QHash<quint32,QString>> pictures_;
    QHash<QString,std::shared_ptr<std::atomic_int>> jobs_;
};

}
