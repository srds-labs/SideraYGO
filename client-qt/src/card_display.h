#pragma once

#include <QJsonArray>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QQueue>
#include <QSet>
#include <functional>

namespace sidera {

// 译名、卡文和卡图只用于显示，不覆盖 MyCard 资源或引擎输入。
class CardDisplay : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString language READ language WRITE setLanguage NOTIFY changed)
    Q_PROPERTY(QString pictures READ pictures WRITE setPictures NOTIFY picturesChanged)
    Q_PROPERTY(QString status READ status NOTIFY statusChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY statusChanged)
public:
    void initialize(const QString& directory, bool offline);
    QString language() const { return language_; }
    QString pictures() const { return pictures_; }
    QString status() const { return status_; }
    bool busy() const { return busy_; }
    const QJsonObject& names() const { return names_; }
    const QJsonObject& effects() const { return effects_; }
    void setLanguage(const QString& value);
    void setPictures(const QString& value);
    Q_INVOKABLE void refresh();
    Q_INVOKABLE QString picture(quint32 code);
    Q_INVOKABLE QString requestPicture(quint32 code);
    Q_INVOKABLE bool picturePending(quint32 code) const;
    static QJsonObject readNames(const QByteArray& zip, const QByteArray& checksum);
    static QJsonArray readEffects(const QByteArray& json);
    static QJsonObject matchEffects(const QJsonObject& names, const QJsonArray& rows);
signals:
    void changed();
    void picturesChanged();
    void pictureReady(quint32 code);
    void pictureFailed(quint32 code);
    void statusChanged();
private:
    using Callback = std::function<void(QByteArray,QByteArray)>;
    void get(const QString& url, int limit, Callback done, const QByteArray& etag = {});
    void loadEffects();
    void updateEffects();
    void finish(bool success);
    void resetPictures();
    void checkCache();
    void failPicture(quint32 code);
    void pump();
    QString path(quint32 code) const;
    QString directory_, language_ = "local", pictures_ = "ygopro", status_;
    bool busy_ = false, offline_ = true;
    QJsonObject names_, effectSource_, effects_;
    QNetworkAccessManager network_;
    QQueue<quint32> queue_;
    QQueue<quint32> checks_;
    QHash<quint32,QString> resolved_;
    QSet<quint32> requested_;
    bool checking_ = false;
    int active_ = 0;
    int generation_ = 0;
};
}
