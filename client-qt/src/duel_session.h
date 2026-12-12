#pragma once
#include "duel_state.h"
#include "deck_document.h"
#include <QObject>
#include <QTcpSocket>
#include <QTimer>
#include <QUrl>
#include <functional>

namespace sidera {
class DuelSession : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool active READ active NOTIFY changed)
    Q_PROPERTY(bool practiceMode READ practiceMode NOTIFY changed)
    Q_PROPERTY(bool joined READ joined NOTIFY changed)
    Q_PROPERTY(bool inDuel READ inDuel NOTIFY changed)
    Q_PROPERTY(bool observer READ observer NOTIFY changed)
    Q_PROPERTY(bool host READ host NOTIFY changed)
    Q_PROPERTY(bool ready READ ready NOTIFY changed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(QVariantList players READ players NOTIFY changed)
    Q_PROPERTY(QStringList messages READ messages NOTIFY changed)
    Q_PROPERTY(QStringList chatMessages READ chatMessages NOTIFY changed)
    Q_PROPERTY(QVariantList chatEntries READ chatEntries NOTIFY changed)
    Q_PROPERTY(QVariantMap info READ info NOTIFY changed)
    Q_PROPERTY(QVariantMap request READ request NOTIFY requestChanged)
    Q_PROPERTY(int chainMode READ chainMode WRITE setChainMode NOTIFY changed)
    Q_PROPERTY(QString eventText READ eventText NOTIFY changed)
    Q_PROPERTY(bool siding READ siding NOTIFY changed)
    Q_PROPERTY(bool sideSubmitted READ sideSubmitted NOTIFY changed)
    Q_PROPERTY(QVariantMap submittedDeck READ submittedDeck NOTIFY changed)
    Q_PROPERTY(QVariantList replays READ replays NOTIFY changed)
    Q_PROPERTY(int unsavedReplayCount READ unsavedReplayCount NOTIFY changed)
    Q_PROPERTY(bool replayMode READ replayMode NOTIFY changed)
    Q_PROPERTY(bool replayPlaying READ replayPlaying NOTIFY changed)
    Q_PROPERTY(int replayPosition READ replayPosition NOTIFY changed)
    Q_PROPERTY(int replayLength READ replayLength NOTIFY changed)
    Q_PROPERTY(int replayTurnCount READ replayTurnCount NOTIFY changed)
    Q_PROPERTY(double replaySpeed READ replaySpeed WRITE setReplaySpeed NOTIFY changed)
public:
    explicit DuelSession(QObject* parent=nullptr);
    bool practiceMode() const {return practiceMode_;}
    bool loadPractice(const QByteArray& cache,bool reset,bool animateOpening=false);
    ~DuelSession() override;
    Q_INVOKABLE bool join(const QString& address, int port, const QString& name, const QString& password, bool spectate=false, int version=0x1362);
    Q_INVOKABLE void leave();
    Q_INVOKABLE bool surrender();
    Q_INVOKABLE bool answerCounters(int serial, const QVariantList& amounts);
    Q_INVOKABLE bool declareCard(int serial, quint32 code);
    Q_INVOKABLE void setReady(bool value);
    Q_INVOKABLE void startDuel();
    Q_INVOKABLE void setObserver(bool value);
    Q_INVOKABLE bool submitDeck(const QUrl& file);
    Q_INVOKABLE bool submitDeckData(const QVariantMap& deck);
    Q_INVOKABLE bool createRoom(const QString& address,int port,const QString& nickname,const QString& roomName,const QString& password,const QVariantMap& settings);
    Q_INVOKABLE void kickPlayer(int seat);
    Q_INVOKABLE bool saveReplay(int index,const QUrl& file);
    Q_INVOKABLE bool saveReplayById(quint64 id,const QUrl& file);
    bool siding() const {return siding_;}
    bool sideSubmitted() const {return sideSubmitted_;}
    QVariantMap submittedDeck() const {return deck_.data();}
    QVariantList replays() const;
    int unsavedReplayCount() const;
    bool replayMode() const {return replayMode_;}
    bool replayPlaying() const {return replayPlaying_;}
    int replayPosition() const {return replayPosition_;}
    int replayLength() const {return int(replaySteps_.size());}
    int replayTurnCount() const {return int(replayTurnStarts_.size());}
    double replaySpeed() const {return replaySpeed_;}
    void setReplaySpeed(double speed);
    bool loadReplay(const QByteArray& cache);
    Q_INVOKABLE void playReplay(bool playing);
    Q_INVOKABLE void stepReplay();
    Q_INVOKABLE void seekReplay(int position);
    Q_INVOKABLE void seekReplayTurn(int turn);
    Q_INVOKABLE void swapReplayView();
    const DeckList& deck() const {return deck_;}
    Q_INVOKABLE bool sendChat(const QString& message);
    Q_INVOKABLE bool answer(int serial, const QVariantList& choices);
    Q_INVOKABLE bool sumSelectionValid(int serial, const QVariantList& choices) const;
    Q_INVOKABLE bool tributeSelectionValid(int serial, const QVariantList& choices) const;
    Q_INVOKABLE bool materialSelectionComplete(int serial, const QVariantList& choices) const;
    Q_INVOKABLE void cancelRequest(int serial);
    int chainMode() const { return chainMode_; }
    void setChainMode(int mode);
    QString eventText() const { return eventText_; }
    bool active() const { return active_; }
    bool joined() const { return joined_; }
    bool inDuel() const { return inDuel_; }
    bool observer() const { return seat_>=2; }
    bool host() const { return host_; }
    bool ready() const { return ready_; }
    QString status() const { return status_; }
    QString error() const { return error_; }
    QVariantList players() const;
    QStringList messages() const { return messages_; }
    QStringList chatMessages() const { return chatMessages_; }
    QVariantList chatEntries() const { return chatEntries_; }
    QVariantMap info() const;
    QVariantMap request() const { return request_; }
    const DuelState& state() const { return state_; }
    void setPresentationEnabled(bool enabled) {presentationEnabled_=enabled;}
    Q_INVOKABLE void setAnimationBusy(bool busy);
    bool quickAnimation=true,drawSingleChain=false;
    std::function<QString(quint32)> cardName;
    std::function<QString(quint32)> description;
    std::function<quint32(quint32)> cardType;
    std::function<QString(int,quint32)> hintDescription;
    std::function<QString(quint32)> victoryReason;
    std::function<QString(quint32)> counterName;
    std::function<bool(quint32,const QVariantList&)> declarable;
signals:
    void practiceResponse(const QByteArray& response,bool userAction);
    void changed();
    void stateChanged();
    void requestChanged();
    void packetSent(quint8 opcode, const QByteArray& payload);
    void animationRequested(const QVariantMap& event);
    void soundRequested(const QString& sound);
    void sideStarted();
    void replayReset();
    void replaySaved(const QUrl& file);
    void deckSubmitted(const QUrl& file);
private:
    bool practiceMode_=false;
    int practiceFrames_=0;
    QVector<QList<QByteArray>> replaySteps_;
    QVector<int> replayTurnStarts_;
    void restoreReplayPosition(int position);
    QTimer replayTimer_;
    bool replayMode_=false,replayPlaying_=false;
    bool animationBusy_=false;
    int replayPosition_=0,replayPerspective_=0;
    double replaySpeed_=1;
    void receive();
    void drainPresentation();
    void handle(quint8 opcode, const QByteArray& body);
    bool prompt(const QByteArray& body);
    void send(quint8 opcode, const QByteArray& body={});
    void fail(const QString& message);
    void log(const QString& message);
    void clearRequest();
    void publishRequest(QString title, QVariantList options, int min=1, int max=1, bool cancel=false, QString mode="single");
    void publishNotice(const QString& title, const QVariantList& cards={});
    QVariantMap option(const QString& label, const QByteArray& response, quint32 code=0, quint32 desc=0);
    QVariantMap located(QVariantMap option, int p, int l, int s, int sub=0);
    QString name(quint32 code) const;
    QString desc(quint32 code) const;
    void updateEvent(const QByteArray& message);
    void playMessageSound(const QByteArray& message);
    QVariantList visualEvents(const QByteArray& message, const DuelState& before);
    QMap<int,QVariantMap> pendingOverlayMoves_;
    QTcpSocket socket_;
    QTimer timeout_;
    QTimer presentationTimer_;
    QTimer clockTimer_;
    int timeLimit_=0, timePlayer_=-1, timeLeft_[2]={0,0};
    int gameNumber_=0;
    int matchWins_[2]={0,0},matchDraws_=0;
    bool siding_=false,sideSubmitted_=false;
    DeckList deck_,matchDeck_,pendingDeck_;
    QByteArray createPacket_;
    struct ReplayEntry {QByteArray bytes;QString title;bool saved=false;quint64 id=0;};
    QVector<ReplayEntry> replays_;
    quint64 nextReplayId_=1;
    bool waiting_=false;
    QList<QPair<quint8,QByteArray>> pendingPresentation_;
    bool presentationEnabled_ = false;
    QByteArray incoming_;
    QString address_, nickname_, password_;
    QString status_=QStringLiteral("未连接"), error_;
    QString names_[4];
    bool readiness_[4]={false,false,false,false};
    int seat_=7, version_=0x1362, watchers_=0, roomMode_=0;
    bool active_=false,joined_=false,inDuel_=false,host_=false,ready_=false,wantObserver_=true,deckSent_=false;
    DuelState state_;
    QStringList messages_;
    QStringList chatMessages_;
    QVariantList chatEntries_;
    int chatSeatSwap_=0; // 按网络顺序更新，不使用可能仍在播放上一阶段的场面状态。
    QVariantMap request_;
    QVector<QByteArray> responses_;
    int serial_=0, responseOpcode_=1, requestMessage_=0;
    QByteArray lastPrompt_;
    int chainMode_=3; // 启动时选中可用时点；0/1/2/3 分别为默认、忽略、显示、可用。
    bool summoning_=false;
    quint32 chainCode_=0;
    QString eventText_;
    quint32 selectionHint_ = 0;
};
}
