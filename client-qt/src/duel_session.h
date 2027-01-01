#pragma once
#include <array>
#include "duel_state.h"
#include "replay_setup.h"
#include "replay_events.h"
#include "duel_journal.h"
#include "shadow_feed.h"
#include "deck_document.h"
#include <QElapsedTimer>
#include <QDeadlineTimer>
#include <QObject>
#include <QTcpSocket>
#include <QProcess>
#include <QTimer>
#include <QUrl>
#include <functional>
#include <memory>

namespace sidera {
class DuelSession : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool active READ active NOTIFY changed)
    Q_PROPERTY(bool practiceMode READ practiceMode NOTIFY changed)
    Q_PROPERTY(bool joined READ joined NOTIFY changed)
    Q_PROPERTY(bool inLobby READ inLobby NOTIFY changed)
    Q_PROPERTY(bool inDuel READ inDuel NOTIFY changed)
    Q_PROPERTY(bool resultPending READ resultPending NOTIFY changed)
    Q_PROPERTY(bool finalResultPending READ finalResultPending NOTIFY changed)
    Q_PROPERTY(bool observer READ observer NOTIFY changed)
    Q_PROPERTY(bool arenaSpectator READ arenaSpectator NOTIFY changed)
    Q_PROPERTY(bool host READ host NOTIFY changed)
    Q_PROPERTY(bool ready READ ready NOTIFY changed)
    Q_PROPERTY(int tagSeatTarget READ tagSeatTarget NOTIFY changed)
    Q_PROPERTY(bool readyPending READ readyPending NOTIFY changed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(QVariantList players READ players NOTIFY changed)
    Q_PROPERTY(int messageOffset READ messageOffset NOTIFY changed)
    Q_PROPERTY(int chatOffset READ chatOffset NOTIFY chatChanged)
    Q_PROPERTY(QList<int> replayTurnStarts READ replayTurnStarts NOTIFY replayReset)
    Q_PROPERTY(QStringList messages READ messages NOTIFY changed)
    Q_PROPERTY(QVariantList duelHistory READ duelHistory NOTIFY duelHistoryChanged)
    Q_PROPERTY(QVariantList historyGroups READ historyGroups NOTIFY duelHistoryChanged)
    Q_PROPERTY(QStringList chatMessages READ chatMessages NOTIFY chatChanged)
    Q_PROPERTY(bool hasReplayChat READ hasReplayChat NOTIFY changed)
    Q_PROPERTY(QVariantList chatEntries READ chatEntries NOTIFY chatChanged)
    Q_PROPERTY(QString chatNotice READ chatNotice NOTIFY changed)
    Q_PROPERTY(QVariantMap info READ info NOTIFY infoChanged)
    Q_PROPERTY(QList<quint32> recentOwnCards READ recentOwnCards NOTIFY stateChanged)
    Q_PROPERTY(QList<quint32> recentOpponentCards READ recentOpponentCards NOTIFY stateChanged)
    Q_PROPERTY(QList<quint32> matchOpponentCards READ matchOpponentCards NOTIFY stateChanged)
    Q_PROPERTY(QVariantMap request READ request NOTIFY requestChanged)
    Q_PROPERTY(int chainMode READ chainMode WRITE setChainMode NOTIFY changed)
    Q_PROPERTY(bool pauseOnEmptySummon READ pauseOnEmptySummon WRITE setPauseOnEmptySummon NOTIFY pauseOnEmptySummonChanged)
    Q_PROPERTY(bool handMemory READ handMemory WRITE setHandMemory NOTIFY handMemoryChanged)
    Q_PROPERTY(QString eventText READ eventText NOTIFY changed)
    Q_PROPERTY(bool canReconnect READ canReconnect NOTIFY changed)
    Q_PROPERTY(bool reconnecting READ reconnecting NOTIFY changed)
    Q_PROPERTY(bool reconnectFailed READ reconnectFailed NOTIFY changed)
    Q_PROPERTY(int replyWaitSeconds READ replyWaitSeconds NOTIFY replyWaitChanged)
    Q_PROPERTY(int inactivitySeconds READ inactivitySeconds NOTIFY inactivityChanged)
    Q_PROPERTY(bool siding READ siding NOTIFY changed)
    Q_PROPERTY(bool sideSubmitted READ sideSubmitted NOTIFY changed)
    Q_PROPERTY(QVariantMap submittedDeck READ submittedDeck NOTIFY changed)
    Q_PROPERTY(QVariantList replays READ replays NOTIFY changed)
    Q_PROPERTY(int unsavedReplayCount READ unsavedReplayCount NOTIFY changed)
    Q_PROPERTY(bool takeoverMode READ takeoverMode NOTIFY changed)
    Q_PROPERTY(bool watchAvailable READ watchAvailable NOTIFY watchChanged)
    Q_PROPERTY(QList<int> watchGames READ watchGames NOTIFY watchChanged)
    Q_PROPERTY(int watchGame READ watchGame NOTIFY watchChanged)
    Q_PROPERTY(int watchLiveGame READ watchLiveGame NOTIFY watchChanged)
    Q_PROPERTY(bool watchLive READ watchLive NOTIFY watchChanged)
    Q_PROPERTY(bool watchPlaying READ watchPlaying NOTIFY watchChanged)
    Q_PROPERTY(int watchPosition READ watchPosition NOTIFY watchChanged)
    Q_PROPERTY(int watchLength READ watchLength NOTIFY watchChanged)
    Q_PROPERTY(QList<int> watchTurns READ watchTurns NOTIFY watchChanged)
    Q_PROPERTY(bool replayMode READ replayMode NOTIFY changed)
    Q_PROPERTY(bool replayPlaying READ replayPlaying NOTIFY changed)
    Q_PROPERTY(int replayPosition READ replayPosition NOTIFY changed)
    Q_PROPERTY(int replayLength READ replayLength NOTIFY changed)
    Q_PROPERTY(int replayTurnCount READ replayTurnCount NOTIFY changed)
    Q_PROPERTY(double replaySpeed READ replaySpeed WRITE setReplaySpeed NOTIFY changed)
public:
    explicit DuelSession(QObject* parent=nullptr);
    QString engineProgram() const;
    bool takeoverMode() const {return takeoverMode_;}
    bool practiceMode() const {return practiceMode_;}
    bool loadPractice(const QByteArray& cache,bool reset,bool animateOpening=false,
                      const QList<QByteArray>& simulatedSums={},const QList<QByteArray>& history={},const QVariantMap& takeover={});
    ~DuelSession() override;
    Q_INVOKABLE bool join(const QString& address, int port, const QString& name, const QString& password, bool spectate=false, int version=0x1362);
    Q_INVOKABLE bool reconnectDuel();
    bool canReconnect() const;
    bool reconnecting() const {return resume_.socket!=nullptr;}
    bool reconnectFailed() const {return reconnectFailed_;}
    Q_INVOKABLE void leave();
    Q_INVOKABLE void confirmResult();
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
    QString replayDefaultName(quint64 id) const;
    int unsavedReplayCount() const;
    bool watchAvailable() const;
    bool watchLive() const {return !watch_.view;}
    bool watchPlaying() const {return watchLive() || watch_.playing;}
    int watchPosition() const {return watchLive()?watchLength():watch_.position;}
    int watchLength() const {return watchRound().length();}
    QList<int> watchTurns() const {return watchRound().turns;}
    QList<int> watchGames() const;
    int watchGame() const {return watchRound().number;}
    int watchLiveGame() const {return watch_.current.number;}
    Q_INVOKABLE void selectWatchGame(int number);
    Q_INVOKABLE void seekWatch(int step);
    Q_INVOKABLE void playWatch(bool play);
    Q_INVOKABLE void watchLatest();
    bool replayMode() const {return replayMode_;}
    bool replayPlaying() const {return replayPlaying_;}
    int replayPosition() const {return replayPosition_;}
    int replayLength() const {return int(replaySteps_.size());}
    QList<int> replayTurnStarts() const {return replayTurnStarts_;}
    int replayTurnCount() const {return int(replayTurnStarts_.size());}
    double replaySpeed() const {return replaySpeed_;}
    void setReplaySpeed(double speed);
    bool loadReplay(const QByteArray& cache,int position=0,int perspective=0,bool includeChat=true);
    void swapTakeoverView();
    int replayWinner() const {return replayMode_?replayWinner_:-1;}
    int replayPerspective() const {return replayPerspective_;}
    bool prepareVideoRange(int first,int last,int perspective);
    int advanceVideoStep();
    Q_INVOKABLE void playReplay(bool playing);
    Q_INVOKABLE void stepReplay();
    Q_INVOKABLE void seekReplay(int position);
    Q_INVOKABLE void seekReplayTurn(int turn);
    Q_INVOKABLE void swapReplayView();
    const DeckList& deck() const {return deck_;}
    const DeckList& matchDeck() const {return matchDeck_;}
    Q_INVOKABLE bool sendChat(const QString& message);
    void markArenaDuel() {arenaDuel_=true;}
    bool seatAssigned() const { return seatAssigned_; }
    bool arenaDuel() const { return arenaDuel_; }
    QUuid roomId() const { return replayMatch_; }
    bool duelEnded() const { return duelEnded_; }
    void enableServerTips() {serverTips_=true;}
    Q_INVOKABLE bool answer(int serial, const QVariantList& choices);
    Q_INVOKABLE bool answerAutomaticRps(int serial, int index);
    Q_INVOKABLE bool answerSynchro(int serial, const QVariantList& instances);
    Q_INVOKABLE bool sumSelectionValid(int serial, const QVariantList& choices) const;
    Q_INVOKABLE QVariantMap materialSelection(int serial, const QVariantList& choices) const;
    Q_INVOKABLE bool tributeSelectionValid(int serial, const QVariantList& choices) const;
    Q_INVOKABLE bool materialSelectionComplete(int serial, const QVariantList& choices) const;
    Q_INVOKABLE void cancelRequest(int serial);
    int chainMode() const { return chainMode_; }
    void setChainMode(int mode);
    bool pauseOnEmptySummon() const { return pauseOnEmptySummon_; }
    void setPauseOnEmptySummon(bool enabled);
    bool handMemory() const { return handMemory_; }
    void setHandMemory(bool enabled);
    QString eventText() const { return watch_.view ? watch_.view->eventText_ : eventText_; }
    int replyWaitSeconds() const {return replyWaitSeconds_;}
    int inactivitySeconds() const;
    bool active() const { return active_; }
    // 天梯观众在小局之间保留观战栏，整场结束才弹出结算。
    bool resultPending() const {
        return resultPending_ && !watch_.selected && !(arenaSpectator() && roomMode_==1 && !duelEnded_);
    }
    bool finalResultPending() const { return resultPending() && (duelEnded_ || !active_ || roomMode_!=1); }
    bool joined() const { return joined_; }
    bool arenaSpectator() const { return joined_ && arenaDuel_ && wantObserver_ && observer(); }
    bool inLobby() const { return joined_ && !arenaSpectator() && !inDuel_ && !duelEnded_ && !siding_ && !practiceMode_ && gameNumber_==0; }
    bool inDuel() const { return inDuel_; }
    bool tagDuel() const { return roomMode_==2; }
    int seatCount() const { return tagDuel()?4:2; }
    bool observer() const { return seat_>=seatCount(); }
    int roomTeam() const { return observer()?0:tagDuel()?seat_/2:seat_; }
    int activeSeat(int side) const {
        const int team=(replayMode_ || takeoverMode_?state_.perspectivePlayer:roomTeam())^side;
        if(!tagDuel())return team;
        return team*2+(replayMode_ || takeoverMode_ || state_.started || state_.winner>=0 ? state_.tagPartner[state_.perspectivePlayer^side] : 0);
    }
    int tagSeatTarget() const { return inLobby() && seatChangeTimer_.isActive() ? targetSeat_ : -1; }
    Q_INVOKABLE void changeTagSeat(int target);
    bool host() const { return host_; }
    bool ready() const { return ready_; }
    bool readyPending() const { return inLobby() && readyPending_; }
    QString status() const { return status_; }
    QString error() const { return error_; }
    QVariantList players() const;
    int messageOffset() const {return messageOffset_;}
    int chatOffset() const {return watch_.view ? watch_.view->chatOffset_ : chatOffset_;}
    QStringList messages() const { return messages_; }
    QVariantList duelHistory() const {return watch_.view ? watch_.view->journal_.entries() : journal_.entries();}
    QVariantList historyGroups() const {return watch_.view ? watch_.view->journal_.groups() : journal_.groups();}
    QStringList chatMessages() const {
        if(watch_.syncing && arenaDuel_ && !watch_.view)return {};
        return watch_.view ? watch_.view->chatMessages_ : chatMessages_;
    }
    Q_INVOKABLE QStringList replayObservers(int first,int last) const;
    bool hasReplayChat() const {return replayMode_ && !replayChat_.isEmpty();}
    QVariantList chatEntries() const {
        if(watch_.syncing && arenaDuel_ && !watch_.view)return {};
        return watch_.view ? watch_.view->chatEntries_ : chatEntries_;
    }
    QString chatNotice() const { return chatNotice_; }
    QVariantMap info() const;
    QList<quint32> recentOwnCards() const {return recentCards(0);}
    QList<quint32> recentOpponentCards() const {return recentCards(1);}
    QList<quint32> matchOpponentCards() const;
    QVariantMap request() const { return request_; }
    const DuelState& state() const { return watch_.view ? watch_.view->state_ : state_; }
    void setPresentationEnabled(bool enabled) {presentationEnabled_=enabled;}
    Q_INVOKABLE void setAnimationBusy(bool busy);
    Q_INVOKABLE void setTableDisplay(const QString& kind);
    Q_INVOKABLE void setLocalDisplay(const QVariantList& cards,bool zones,int ownLife,int otherLife);
    bool quickAnimation=true,drawSingleChain=false;
    std::function<QString(quint32)> cardName;
    RestrictionLookup restrictionLookup;
    std::function<quint32(quint32)> originalRace, originalAttribute;
    std::function<QString(quint32)> description;
    std::function<quint32(quint32)> cardType;
    std::function<QVariantMap(quint32)> materialInfo;
    void setProbeDataRoot(const QString& root,const QString& superPre={}){probeRoot_=root;probeSuperPre_=superPre;}
    std::function<QString(int,quint32)> hintDescription;
    std::function<QString(quint32)> victoryReason;
    std::function<QString(quint32)> counterName;
    std::function<bool(quint32,const QVariantList&)> declarable;
signals:
    void playerInput();
    void lobbyEligibilityChanged();
    void practiceResponse(const QByteArray& response,bool userAction);
    void changed();
    void infoChanged();
    void chatChanged();
    void stateChanged();
    void pauseOnEmptySummonChanged();
    void handMemoryChanged();
    void duelHistoryChanged();
    void shadowSynchronized(int cards,int unknown,bool checkedDraw);
    void requestChanged();
    void replyWaitChanged();
    void inactivityChanged();
    void packetSent(quint8 opcode, const QByteArray& payload);
    void animationRequested(const QVariantMap& event);
    void soundRequested(const QString& sound);
    void chatNoticeReceived(const QString& text);
    void sideStarted();
    void replayReset();
    void watchChanged();
    void takeoverViewChanged();
    void replayReceived(quint64 id);
    void watchStopped(bool ended);
    void replaySaved(const QUrl& file);
    void deckSubmitted(const QUrl& file);
private:
    friend class EngineService;
    QString engineOverride_;
    bool practiceMode_=false,takeoverMode_=false;
    int selectingPlayer_=0;
    QList<QByteArray> practiceSums_;
    QVariantMap simulatedSynchroPlans(const QVariantList& tuners,const QList<QByteArray>& sums) const;
    QString probeRoot_,probeSuperPre_;
    QProcess* liveProbe_=nullptr;
    void runChoiceProbe(const QString& flag,const QJsonObject& scene,
                        std::function<void(bool,const QByteArray&)> callback);
    struct SummonDraft {
        QVariantMap action;
        QByteArray command;
        quint32 hint=0;
        int min=0,max=0;
        QVariantList options;
        QList<int> selected;
    };
    SummonDraft summonDraft_;
    bool previewSummon(const QVariantMap& action,const QByteArray& command);
    bool showSummonChoice(const QByteArray& result);
    void commitSummon(const QVariantList& choices);
    bool matchSummonChoice(const SummonDraft& draft,const QVariantList& options,int min,int max);
    ShadowFeed shadowFeed_;
    struct ShadowRequest {QJsonObject input;std::shared_ptr<DuelJournal::DrawTrial> trial;};
    QList<ShadowRequest> shadowRequests_;
    QTimer shadowSync_,shadowTimeout_;
    QProcess* shadow_=nullptr;
    int shadowSequence_=0;
    bool shadowBusy_=false;
    void stopShadow();
    void syncShadow();
    void enqueueShadow(QJsonObject input,std::shared_ptr<DuelJournal::DrawTrial> trial={});
    void pumpShadow();
    QList<quint32> drawSources_;
    int drawIndex_=0;
    void cancelLiveProbe();
    bool startLiveProbe(quint32 target,int extra,const QVariantList& tuners,const QVariantMap& details);
    int practiceFrames_=0;
    struct ReplayStep {
        int sourceStep; // 引擎接管标记仍按未过滤的步号定位。
        QList<QByteArray> frames;
    };
    QVector<ReplayStep> replaySteps_;
    QVector<int> replayTurnStarts_;
    void restoreReplayPosition(int position);
    QTimer replayTimer_;
    int videoDelay_=-1;
    void scheduleReplayStep(int ms);
    bool replayMode_=false,replayPlaying_=false;
    DuelJournal otherReplayJournal_;
    void recordReplayEvent(const QByteArray& message,quint32 source=0);
    bool animationBusy_=false;
    bool pendingReplayStep_=false;
    int replayPosition_=0,replayPerspective_=0,replayWinner_=-1;
    double replaySpeed_=1;
    // 回看游标独立，实时场面始终继续结算。
    struct WatchFrame {
        int step;
        QByteArray body;
        int player;
        int seconds[2];
    };
    struct WatchChat {
        int step;
        QVariant entry;
    };
    // 每局仅保留本房间观战席收到的公开消息，不读取赛后录像。
    struct WatchRound {
        int number=0, wins[2]={}, draws=0, chatOffset=0;
        QString names[4];
        QVector<WatchFrame> frames;
        QVector<WatchChat> chat;
        QList<int> turns;
        int length() const {return frames.isEmpty()?0:frames.last().step;}
        void resetToSnapshot() {
            for(auto& frame:frames)frame.step=0;
            for(auto& line:chat)line.step=0;
            turns.clear();
        }
    };
    struct Watch {
        WatchRound current;
        QList<WatchRound> completed;
        int selected=0; // 0 跟随最新局，非 0 仅移动已结束小局的只读游标。
        std::unique_ptr<DuelSession> view;
        QTimer tick, settle;
        QElapsedTimer joined, clock;
        int bytes=0, cursor=0, position=0, chatCursor=0, liveChatCursor=0, clockMask=0;
        bool playing=false, syncing=false, snapshot=false, flushing=false;
        bool waitingForFrame=false, holdingResult=false;
    } watch_;
    const WatchRound& watchRound() const;
    void clearWatch(bool archive=false);
    void recordWatch(const QByteArray& body);
    void finishWatchSync();
    int advanceWatch(int target,bool animate);
    void recordWatchChat(const QVariant& entry);
    void showWatchChat();
    void appendChat(const QVariant& entry);
    static int replayGap(const QByteArray& message,int next);
    void tickWatch();
    void continueWatch();
    void flushWatch();
    bool skipWatchPresentation() const {return watch_.syncing || watch_.flushing || bool(watch_.view);}
    void receive();
    bool hasQueuedResult() const;
    void stopArenaWatch();
    void finishDisconnect();
    void drainPresentation();
    bool presentMoveBatch();
    void handle(quint8 opcode, const QByteArray& body, QVariantList* landingCues=nullptr);
    enum class PromptMode { Normal, Restore, History };
    bool prompt(const QByteArray& body, PromptMode mode=PromptMode::Normal);
    bool evaluateMaterials(int serial,const QVariantList& choices,QVariantMap* preview) const;
    void restorePractice(const QList<QByteArray>& frames,const QList<QByteArray>& history);
    bool answerSelection(int serial, const QVariantList& choices, bool automaticRps);
    void send(quint8 opcode, const QByteArray& body={}, bool automaticRps=false);
    void fail(const QString& message);
    void log(const QString& message);
    void clearRequest();
    bool previewHandPlacement(const QVariantMap& action, const QByteArray& command);
    void publishRequest(QString title, QVariantList options, int min=1, int max=1, bool cancel=false, QString mode="single", const QVariantMap& details={});
    void publishNotice(const QString& title, const QVariantList& cards={});
    QVariantMap option(const QString& label, const QByteArray& response, quint32 code=0, quint32 desc=0);
    QVariantMap located(QVariantMap option, int p, int l, int s, int sub=0);
    QString name(quint32 code) const;
    QList<quint32> distinctCards(const QList<quint32>& codes, int limit=0) const;
    QList<quint32> recentCards(int side) const;
    QList<quint32> lastGameCards_[2], earlierOpponentCards_;
    QString desc(quint32 code) const;
    void appendPlayerHints(QVariantMap& data,int side) const;
    QString selectionLabel(int type,quint32 value) const;
    void logSelection(int player,const QString& label,bool announcedNumber=false);
    void updateEvent(const QByteArray& message,const DuelState* before=nullptr);
    void playMessageSound(const QByteArray& message);
    QVariantList visualEvents(const QByteArray& message, const DuelState& before, const QList<int>& moved={});
    QMap<int,QVariantMap> pendingOverlayMoves_;
    // 只合并这批公开卡的回收演出，移动消息仍逐条更新场面。
    QVariantMap deckReturnEvent(const DuelState& before) const;
    QSet<int> revealedDeckCards_;
    bool returningDeckCards_=false;
    QTcpSocket* socket_=new QTcpSocket(this);
    void bindSocket();
    QByteArray handshake() const;
    bool resumable() const;
    void interruptDuel();
    void cancelReconnect(bool failed=false);
    void readReconnect();
    void acceptReconnect();
    struct Resume {
        QTcpSocket* socket=nullptr;
        QByteArray incoming;
        bool room=false,seat=false,submitted=false,duel=false,start=false,field=false,receivedFieldMask=false;
        int names=0,clocks=0,lastClock=-1,seconds[2]={};
        DuelState snapshot;
    } resume_;
    QTimer resumeTimeout_;
    bool reconnectFailed_=false;
    quint16 port_=0;
    QByteArray roomInfo_,initialDeck_;

    QTimer timeout_;
    QTimer presentationTimer_;
    QSet<int> cueCards_;
    bool showingZones_=false;
    std::array<int,2> lifeReads_{};
    bool hasLocalDisplay() const { return showingZones_ || !cueCards_.isEmpty() || lifeReads_[0] || lifeReads_[1]; }
    bool choosesRevealedDeck(const QByteArray& body) const;
    bool waitingForLanding_=false;
    QString tableDisplay_;
    bool waitsForDisplay(quint8 op,const QByteArray& body) const;
    bool livePlayer() const { return !practiceMode_ && !replayMode_ && !observer(); }
    bool ownClockRunning() const { return timePlayer_>=0 && livePlayer() && (tagDuel()
        ? seat_==tagClockSeat_ && timePlayer_==(roomTeam()^(chatSeatSwap_>>1))
        : timePlayer_==state_.perspectivePlayer); }
    void startPresentationTimer(int duration,bool moving);
    QTimer clockTimer_;
    bool canWarnInactivity() const;
    void setInactivityWarning(int seconds);
    QDeadlineTimer inactivityDeadline_;
    QTimer inactivityTimer_;
    void syncTipPolling();
    bool sendChatMessage(const QString& message,bool automatic);
    bool serverTips_=false;
    QTimer tipTimer_;
    QList<bool> pendingTips_; // 同一连接按发送顺序区分自动和手动 /tip
    bool afterAutoTip_=false; // 仅检查紧邻自动回复的下一条聊天消息
    void setReplyWaitSeconds(int seconds);
    void restartReplyWait();
    void clearReplyWait();
    QElapsedTimer replyElapsed_;
    QTimer replyTimer_;
    int replyWaitSeconds_=-1; // 未提交或尚在半秒内，不显示提示
    int timeLimit_=0, timePlayer_=-1, timeLeft_[2]={0,0};
    QVariantList openingDeckCounts_;
    int gameNumber_=0;
    int matchWins_[2]={0,0},matchDraws_=0;
    bool siding_=false,sideSubmitted_=false;
    DeckList deck_,matchDeck_,pendingDeck_;
    QByteArray createPacket_;
    struct ReplayEntry {QByteArray bytes;QString title;bool saved=false;quint64 id=0;QString defaultName;};
    QVector<ReplayEntry> replays_;
    quint64 nextReplayId_=1;
    bool waiting_=false;
    QList<QPair<quint8,QByteArray>> pendingPresentation_;
    bool presentationEnabled_ = false;
    bool drainingDisconnect_=false;
    bool resultPending_=false,duelEnded_=false;
    QByteArray incoming_;
    QString address_, nickname_, password_;
    QString status_=QStringLiteral("未连接"), error_;
    QString names_[4];
    bool readiness_[4]={false,false,false,false};
    QTimer seatChangeTimer_;
    int targetSeat_=-1, visitedSeats_=0;
    void requestNextSeat();
    int tagClockSeat_=-1;
    bool tagWaitingForClock_=false;
    bool tagSwapPending_=false;
    bool votedSurrender_=false;
    int seat_=7, version_=0x1362, watchers_=0, roomMode_=0;
    bool active_=false,joined_=false,inDuel_=false,host_=false,ready_=false,wantObserver_=true,deckSent_=false;
    bool readyPending_=false;
    DuelState state_;
    DuelJournal journal_;
    int messageOffset_=0,chatOffset_=0;
    QStringList messages_;
    QStringList chatMessages_;
    QVariantList chatEntries_;
    ChatAnchor chatAnchor_;
    QElapsedTimer chatClock_;
    // 以网络开局顺序保存，独立于场面动画进度和已保存列表。
    struct ReplayRound {
        qint64 started=0;
        int number=0;
        QStringList players;
        QJsonArray chat;
        QJsonObject room;
        ReplayEvents events;
    };
    ReplayRound takeReplayRound(const QByteArray& replay);
    QJsonObject replayRoom() const;
    QList<ReplayRound> replayRounds_;
    QSet<QByteArray> replayReceipts_;
    int startedRounds_=0;
    bool seatAssigned_=false;
    bool arenaDuel_=false;
    QUuid replayMatch_;
    int receivedReplays_=0;
    int chatBytes_=0;
    struct ReplayLine {int step,player;QString text,observer;};
    QVector<ReplayLine> replayChat_;
    int chatCursor_=0;
    void syncReplayChat(bool reset=false);
    QString chatNotice_;
    int chatSeatSwap_=0; // 按网络顺序更新，不使用可能仍在播放上一阶段的场面状态。
    QVariantMap request_;
    QVector<QByteArray> responses_;
    int serial_=0, responseOpcode_=1, requestMessage_=0;
    QByteArray lastPrompt_;
    // command 非空时还在本地选格，提交后只匹配紧接着的这张手牌的放置请求。
    struct HandPlacement {
        QByteArray command;
        quint32 code=0;
        int hand=-1,instance=0,location=0,zone=-1;
    };
    HandPlacement handPlacement_;
    bool handMemory_=false;
    int chainMode_=3; // 启动时选中可用时点；0/1/2/3 分别为默认、忽略、全部、可用。
    bool pauseOnEmptySummon_=false;
    bool summoning_=false;
    quint32 chainCode_=0;
    QString eventText_;
    quint32 selectionHint_ = 0;
    // 仅跨越下一个选择请求。目标来自额外卡组指令，素材始终按场上实例关联。
    struct SynchroStep {
        quint32 target = 0;
        int extra = -1;
        int level = 0;
        QList<int> instances;
        QList<quint32> codes;
        // 逐张选材只传递显示信息，不参与同调合计的自动应答。
        QString materialName;
        quint32 materialHint = 0;
        int toggledInstance = 0;
        bool removing = false;
    };
    SynchroStep nextSynchro_;
    SynchroStep summonStep(const QVariantMap& choice);
    void rememberActivation(const QVariantMap& choice);
    QVariantMap synchroPreview(quint32 target, const QVariantList& tuners) const;
    bool finishSynchro(const SynchroStep& step);
};
}
