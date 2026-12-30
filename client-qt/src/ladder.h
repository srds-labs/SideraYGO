#pragma once
#include <QCache>
#include <QDeadlineTimer>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QTimer>
#include <QVariantList>
#include <QElapsedTimer>
#include <QMap>

namespace sidera {
class RoomStream;
class Ladder : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList players READ players NOTIFY playersChanged)
    Q_PROPERTY(QVariantList games READ games NOTIFY gamesChanged)
    Q_PROPERTY(QString rankStatus READ rankStatus NOTIFY playersChanged)
    Q_PROPERTY(QString roomStatus READ roomStatus NOTIFY gamesChanged)
public:
    explicit Ladder(QObject* parent=nullptr);
    ~Ladder() override;
    QVariantList players() const { return players_; }
    QVariantList games() const { return games_; }
    QString rankStatus() const { return rankStatus_; }
    QString roomStatus() const { return roomStatus_; }
    bool matches(const QString& id,const QString& first,const QString& second) const;
    void allowNetwork() { allowed_=true; }
    Q_INVOKABLE void setActive(bool active);
    Q_INVOKABLE void setRankingVisible(bool visible);
    Q_INVOKABLE void retry();
    Q_INVOKABLE void refreshRooms();
    Q_INVOKABLE void setVisibleRooms(const QStringList& ids);
    bool setRanking(const QJsonObject& snapshot);
    bool setArenaRanking(const QJsonArray& list);
    void setArenaRating(const QString& name,const QJsonObject& data);
    QStringList missingRatings() const;
    bool updateRooms(const QJsonObject& event);
signals:
    void playersChanged();
    void gamesChanged();
private:
    void refreshArena();
    void refreshRanking();
    void showArenaFallback();
    void indexRoomNames();
    void connectRooms();
    void dropRooms(RoomStream* source);
    void publish();
    void queueRatings();
    void fetchRating();
    struct Rating { QVariantMap fields; QDeadlineTimer expires; };
    bool active_=false,allowed_=false,initialized_=false;
    bool rankingVisible_=false,rankingLoading_=false,rankingFailed_=false;
    double rankingTimestamp_=0;
    int retryDelay_=3000;
    RoomStream* stream_=nullptr;
    RoomStream* opening_=nullptr;
    QTimer roomRefresh_,openingTimeout_;
    QTimer arenaTimer_,rankingTimer_,reconnect_,publishTimer_,watchdog_,ratingTimer_;
    QElapsedTimer arenaAge_,rankingAge_,roomAge_;
    QNetworkAccessManager network_;
    QMap<QString,QJsonObject> rooms_;
    QStringList visibleRooms_;
    QVariantList players_,games_;
    QHash<QString,QVariantMap> scores_,top100_;
    QHash<QString,QString> roomNames_;
    QCache<QString,Rating> ratings_{128};
    QHash<QString,QNetworkReply*> pendingRatings_;
    QString rankStatus_=QStringLiteral("正在加载排行…");
    QString roomStatus_=QStringLiteral("正在获取对局…");
};
}
