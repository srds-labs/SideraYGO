#pragma once
#include <QObject>
#include <QProcess>
#include <QTemporaryDir>
#include <QTimer>
#include "duel_session.h"
namespace sidera {
class EngineService : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(bool hosting READ hosting NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
    Q_PROPERTY(bool canUndo READ canUndo NOTIFY changed)
    Q_PROPERTY(bool canSavePractice READ canSavePractice NOTIFY changed)
    Q_PROPERTY(bool hasPracticeUndo READ hasPracticeUndo NOTIFY changed)
    Q_PROPERTY(bool hasPracticeReplay READ hasPracticeReplay NOTIFY changed)
public:
    explicit EngineService(DuelSession& session,QObject* parent=nullptr);
    ~EngineService() override;
    void setDataRoot(const QString& root){root_=root;}
    bool busy() const{return busy_;}
    bool hosting() const{return hosting_;}
    QString error() const{return error_;}
    QString status() const{return status_;}
    bool canUndo() const{return !busy_ && session_.practiceMode() && !practiceCheckpoints_.isEmpty();}
    bool canSavePractice() const{return !busy_ && session_.practiceMode() && !practiceReplay_.isEmpty();}
    bool hasPracticeUndo() const{return session_.practiceMode() && !practiceCheckpoints_.isEmpty();}
    bool hasPracticeReplay() const{return session_.practiceMode() && !practiceReplay_.isEmpty();}
    Q_INVOKABLE bool savePracticeReplay(const QUrl& file);
    Q_INVOKABLE bool startPractice(const QVariantMap& deck);
    Q_INVOKABLE bool startCustomPractice(const QVariantMap& deck,const QVariantList& opening);
    Q_INVOKABLE bool undoPractice();
    Q_INVOKABLE void stopPractice();
    Q_INVOKABLE bool openReplay(const QUrl& file);
    Q_INVOKABLE bool hostRoom(int port,const QString& nickname,const QString& room,const QString& password,const QVariantMap& settings);
    Q_INVOKABLE void cancel();
signals:
    void changed();
    void replayAvailable(const QUrl& file);
private:
    bool runPractice(bool reset,bool animateOpening=false);
    bool beginPractice(const QVariantMap& deck,const QVariantList* opening);
    QByteArray practiceReplay_;
    QUrl replaySource_;
    QVariantMap practiceDeck_;
    QList<QByteArray> practiceResponses_;
    QList<int> practiceCheckpoints_;
    quint32 practiceSeed_=0;
    bool practiceJob_=false,practiceReset_=false,practiceOpening_=false;
    void launch(const QStringList& arguments);
    DuelSession& session_;
    QProcess process_;
    QTemporaryDir work_;
    QTimer deadline_;
    QString root_,error_,status_,nickname_,room_,password_;
    QVariantMap settings_;
    QByteArray stdout_,stderr_;
    int port_=0;
    bool busy_=false,hosting_=false,ready_=false,replayJob_=false,cancelled_=false;
};
}
