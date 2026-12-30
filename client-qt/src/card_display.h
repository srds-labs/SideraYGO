#pragma once

#include <QJsonArray>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include "card_picture_pack.h"
#include <functional>

namespace sidera {

// 译名、卡文和卡图只用于显示，不覆盖 MyCard 资源或引擎输入。
class CardDisplay : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString language READ language WRITE setLanguage NOTIFY changed)
    Q_PROPERTY(QString pictures READ pictures WRITE setPictures NOTIFY picturesChanged)
    Q_PROPERTY(QObject* picturePack READ picturePack CONSTANT)
    Q_PROPERTY(bool pictureDownloads READ pictureDownloads NOTIFY picturesChanged)
    Q_PROPERTY(QString pictureTarget READ pictureTarget NOTIFY picturesChanged)
    Q_PROPERTY(int pictureRevision READ pictureRevision NOTIFY picturesChanged)
    Q_PROPERTY(QString status READ status NOTIFY statusChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY statusChanged)
public:
    CardDisplay();
    void initialize(const QString& directory, bool offline);
    QString language() const { return language_; }
    QString pictures() const { return pictures_; }
    CardPicturePack* picturePack() { return &pack_; }
    bool pictureDownloads() const { return !offline_ && !directory_.isEmpty(); }
    QString pictureTarget() const { return restoring_.isEmpty() ? pictures_ : restoring_; }
    int pictureRevision() const { return pictureRevision_; }
    QString status() const { return status_; }
    bool busy() const { return busy_; }
    const QJsonObject& names() const { return names_; }
    const QJsonObject& effects() const { return effects_; }
    void setLanguage(const QString& value);
    void setPictures(const QString& value);
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void checkPictures();
    Q_INVOKABLE void downloadPictures(const QString& source);
    Q_INVOKABLE QString picture(quint32 code) const { return pack_.picture(pictures_,code); }
    Q_INVOKABLE QString requestPicture(quint32 code) const { return picture(code); }
    Q_INVOKABLE bool picturePending(quint32 code) const;
    static QJsonObject readNames(const QByteArray& zip, const QByteArray& checksum);
    static QJsonArray readEffects(const QByteArray& json);
    static QJsonObject matchEffects(const QJsonObject& names, const QJsonArray& rows);
signals:
    void changed();
    void picturesChanged();
    void statusChanged();
private:
    using Callback = std::function<void(QByteArray,QByteArray)>;
    void get(const QString& url, int limit, Callback done, const QByteArray& etag = {});
    void loadEffects();
    void updateEffects();
    void finish(bool success);
    QString directory_, language_ = "local", pictures_ = "local", restoring_, status_;
    CardPicturePack pack_;
    int pictureRevision_ = 0;
    bool busy_ = false, offline_ = true;
    QJsonObject names_, effectSource_, effects_;
    QNetworkAccessManager network_;
};
}
