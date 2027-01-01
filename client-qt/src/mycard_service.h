#pragma once
#include "duel_session.h"
#include "ladder.h"
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QPointer>
#include <QJsonObject>
#include <QJsonArray>
#include <QDate>
#include <QElapsedTimer>
#include <QTimer>
#include <QMap>
namespace sidera {
class MyCardService : public QObject {
    Q_OBJECT
    Q_PROPERTY(QObject* ladder READ ladder CONSTANT)
    Q_PROPERTY(QString watchStatus READ watchStatus NOTIFY changed)
    Q_PROPERTY(bool loggedIn READ loggedIn NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(bool matching READ matching NOTIFY changed)
    Q_PROPERTY(bool arenaDuel READ arenaDuel NOTIFY changed)
    Q_PROPERTY(QString username READ username NOTIFY changed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(QVariantMap monthStats READ monthStats NOTIFY monthStatsChanged)
    Q_PROPERTY(QString monthLabel READ monthLabel NOTIFY monthStatsChanged)
    Q_PROPERTY(int monthOffset READ monthOffset NOTIFY monthStatsChanged)
    Q_PROPERTY(bool hasPreviousMonth READ hasPreviousMonth NOTIFY monthStatsChanged)
    Q_PROPERTY(bool monthLoading READ monthLoading NOTIFY monthStatsChanged)
    Q_PROPERTY(QVariantList history READ history NOTIFY historyChanged)
    Q_PROPERTY(bool historyLoading READ historyLoading NOTIFY historyChanged)
    Q_PROPERTY(QString historyError READ historyError NOTIFY historyChanged)
    Q_PROPERTY(bool historyHasMore READ historyHasMore NOTIFY historyChanged)
    Q_PROPERTY(QVariantMap matchRating READ matchRating NOTIFY matchRatingChanged)
public:
    explicit MyCardService(DuelSession& session,QObject* parent=nullptr,const QUrl& endpoint=QUrl("https://sapi.moecube.com:444/"),const QString& sessionFile={});
    bool loggedIn() const{return !username_.isEmpty() && !token_.isEmpty();}
    bool busy() const{return busy_;}
    bool matching() const{return matching_;}
    bool arenaDuel() const{return arenaDuel_;}
    QString username() const{return username_;}
    QString status() const{return status_;}
    QString error() const{return error_;}
    QVariantList history() const{return history_;}
    bool historyLoading() const{return historyLoading_;}
    QString historyError() const{return historyError_;}
    bool historyHasMore() const{return historyHasMore_;}
    QVariantMap matchRating() const { return matchRating_; }
    QVariantMap monthStats() const { return monthStats_; }
    bool monthLoading() const { return !monthReply_.isNull(); }
    QString monthLabel() const;
    int monthOffset() const { return monthOffset_; }
    bool hasPreviousMonth() const;
    Ladder* ladder(){return &ladder_;}
    QString watchStatus() const{return watchStatus_;}
    Q_INVOKABLE void watch(const QString& id,const QString& first,const QString& second);
    Q_INVOKABLE void refreshMonth();
    Q_INVOKABLE void selectMonth(int offset);
    Q_INVOKABLE void refreshHistory();
    Q_INVOKABLE void loadMoreHistory();
    Q_INVOKABLE void login(const QString& account,const QString& password);
    Q_INVOKABLE bool match(const QVariantMap& deck);
    Q_INVOKABLE void cancel();
    Q_INVOKABLE void logout();
signals:
    void changed();
    void monthStatsChanged();
    void historyChanged();
    void loginSucceeded();
    void matchFinished();
    void matchRatingChanged();
private:
    void restoreSession();
    bool saveSession() const;
    void clearSavedSession();
    QString sessionFile_;
    void clearHistory(bool resetMonth = true);
    void clearMonth();
    void cancelMonthRequest();
    void loadMonth(const QDate& month, bool restarted = false);
    void loadMonthRank(const QDate& month);
    QDate currentMonth_;
    int monthOffset_ = 0;
    int monthPages_ = 0;
    int monthTotal_ = -1;
    QMap<QDate, QJsonArray> monthRecords_;
    QMap<QDate, QVariantMap> completedMonths_;
    void loadOpeningScore(const QDate& month);
    void requestMonth(const QUrl& url, std::function<void(int, const QByteArray&)> done);
    QPointer<QNetworkReply> monthReply_;
    QVariantMap monthStats_;
    void loadHistory(int limit);
    QNetworkReply* requestHistory(int limit, int timeout);
    void loadMatchRating();
    void clearMatchRating();
    QElapsedTimer arenaElapsed_;
    QTimer ratingRetry_;
    QPointer<QNetworkReply> ratingReply_;
    QVariantMap matchRating_;
    int ratingAttempts_ = 0;
    void request(const QString& path,const QByteArray& body,const QByteArray& auth,bool post,std::function<void(const QJsonObject&)> done,bool longPoll=false);
    void fail(const QString& error);
    void startMatchAttempt();
    void releaseMatchNetwork();
    void logMatch(const char* event,int http=0,int network=0) const;
    QNetworkAccessManager* matchNetwork_=nullptr;
    int matchAttempt_=0;
    bool queueRequest_=false;
    bool requestSent_=false;
    QElapsedTimer requestElapsed_;
    void authenticate(const QString& candidate,std::function<void()> done);
    DuelSession& session_;
    QNetworkAccessManager network_;
    QPointer<QNetworkReply> reply_;
    QPointer<QNetworkReply> historyReply_;
    QVariantList history_;
    QString historyError_;
    bool historyLoading_=false;
    bool historyHasMore_=false;
    int historyRequested_=0;
    int historyGeneration_=0;
    QUrl endpoint_;
    QString token_,username_,secret_,status_,error_;
    QString arenaPlayer_;
    Ladder ladder_;
    bool authorizingWatch_=false,watchJoining_=false;
    QString watchStatus_;
    bool arenaDuel_=false;
    QVariantMap deck_;
    bool busy_=false,matching_=false,joining_=false;
    int generation_=0;
};
}
