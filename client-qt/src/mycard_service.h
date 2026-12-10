#pragma once
#include "duel_session.h"
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QPointer>
#include <QJsonObject>
namespace sidera {
class MyCardService : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool loggedIn READ loggedIn NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(bool matching READ matching NOTIFY changed)
    Q_PROPERTY(QString username READ username NOTIFY changed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(QVariantList history READ history NOTIFY historyChanged)
    Q_PROPERTY(bool historyLoading READ historyLoading NOTIFY historyChanged)
    Q_PROPERTY(QString historyError READ historyError NOTIFY historyChanged)
    Q_PROPERTY(bool historyHasMore READ historyHasMore NOTIFY historyChanged)
public:
    explicit MyCardService(DuelSession& session,QObject* parent=nullptr,const QUrl& endpoint=QUrl("https://sapi.moecube.com:444/"),const QString& sessionFile={});
    bool loggedIn() const{return !username_.isEmpty() && !token_.isEmpty();}
    bool busy() const{return busy_;}
    bool matching() const{return matching_;}
    QString username() const{return username_;}
    QString status() const{return status_;}
    QString error() const{return error_;}
    QVariantList history() const{return history_;}
    bool historyLoading() const{return historyLoading_;}
    QString historyError() const{return historyError_;}
    bool historyHasMore() const{return historyHasMore_;}
    Q_INVOKABLE void refreshHistory();
    Q_INVOKABLE void loadMoreHistory();
    Q_INVOKABLE void login(const QString& account,const QString& password);
    Q_INVOKABLE bool match(const QVariantMap& deck);
    Q_INVOKABLE void cancel();
    Q_INVOKABLE void logout();
signals:
    void changed();
    void historyChanged();
private:
    void restoreSession();
    bool saveSession() const;
    void clearSavedSession();
    QString sessionFile_;
    void clearHistory();
    void loadHistory(int limit);
    void request(const QString& path,const QByteArray& body,const QByteArray& auth,bool post,std::function<void(const QJsonObject&)> done,bool longPoll=false);
    void fail(const QString& error);
    void authenticate(std::function<void()> done);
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
    QVariantMap deck_;
    bool busy_=false,matching_=false,joining_=false;
    int generation_=0;
};
}
