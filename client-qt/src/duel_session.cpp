#include "duel_session.h"
#include "chain_candidates.h"
#include <QFile>
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDir>
#include <QJsonDocument>
#ifdef Q_OS_WIN
#include <qt_windows.h>
#endif
#include "player_files.h"
#include <QDateTime>
#include <QTextStream>
#include <QUrl>
#include <QSet>
#include <QRegularExpression>
#include <algorithm>
#include <array>
#include <bitset>

namespace sidera {
using wire::Reader;
using wire::Error;
namespace {
std::array<qint64,2> sumValues(quint32 value) {
    if(value&0x80000000u)return {value&0x7fffffffu,0};
    return {value&0xffffu,value>>16};
}
bool isDuelPrompt(int msg) {
    return (msg>=10 && msg<=26) || msg==132 || (msg>=140 && msg<=143);
}
bool isChatRestriction(int player,const QString& text) {
    if(player==14)return text==QStringLiteral("[Server]: 本房间禁止聊天。")
        || text==QStringLiteral("[Server]: Chat is disabled in this room.");
    if(player!=11)return false;
    // 禁言原因由服务器追加，兼容中英文标点，不依赖邮箱验证等具体原因。
    static const QRegularExpression banned(QStringLiteral(
        R"(^(?:\[Server\]: )?(?:[你您]已被禁言[！!。]?|You are banned from chatting\.|)"
        R"(Estas Prohibido chatear\.|채팅이 금지되어 있습니다\.|貴方のチャットは禁止されています。)(?:[:：，,]\s*.*)?$)"));
    return banned.match(text).hasMatch();
}
// 联机放行和画面时长分开。会占用同一位置的动作仍按批次保留间隔。
int liveWait(const QByteArray& body,int duration,int moves=1) {
    constexpr int moveWait=50;
    switch(quint8(body[0])) {
    case 37: case 38: // 卡组翻转、顶卡朝向
    case 111: // 碰撞与攻守更新、伤害结算并行
        return 0;
    case 50:
        // 同一牌堆的横移和取除素材各分两段。批量移动仍沿用更短的错峰时间。
        if(moves==1 && body.size()>=11) {
            const int from=quint8(body[6]),to=quint8(body[10]);
            if(!from || !to)return qMin(duration,60);
            if((from==to && (from&0x71) && body[5]==body[9]) || ((from&128) && !(to&128)))
                return qMin(duration,80);
            if(to==4 && duration>167)return qMin(duration,160); // 素材先行，宿主随后
        }
        return qMin(duration,qMin(180,moveWait*moves));
    case 90: // 同一条抽牌消息
        return qMin(duration,qMin(200,moveWait*quint8(body[2])));
    case 36: return qMin(duration,100);
    case 35: case 53: case 55: return qMin(duration,90);
    case 30:
        // 多张牌一起铺开，读牌时间从最后一张翻正起算，不能再按逐张翻牌截短。
        if(quint8(body[2])>1)return duration;
        return qMin(duration,265);
    case 42:
        return qMin(duration,265*quint8(body[2]));
    case 110: return qMin(duration,120);
    case 91: case 92: case 100: // LP 滚动在计分板上独立完成
        return qMin(duration,100);
    case 101: case 102: return 0;
    case 2: case 60: case 62: case 64: case 70: // 提示、召唤和发动
    case 130: case 131: case 133: case 160: // 随机结果和回合计数
        return qMin(duration,180);
    default:
        return duration;
    }
}
QString selectionMessage(const QString& label) {
    return QStringLiteral("已选择：")+label;
}
bool showSelection(const QString& label) {
    return !label.isEmpty() && label!=QStringLiteral("什么都不做");
}
bool isMaterialHint(quint32 id) {
    return id==511 || id==512 || id==513 || id==533; // 融合、同调、超量、连接
}
// 原版 strings.conf 使用 %ls。按顺序替换字符串占位符，不把卡名当成格式串。
QString formatQuestion(const QString& pattern, const QStringList& values) {
    QString result; int at=0;
    static const QRegularExpression placeholder(QStringLiteral("%ls|%[du]"));
    for(const auto& value:values) {
        const auto match=placeholder.match(pattern,at);
        if(!match.hasMatch()) break;
        result+=pattern.mid(at,match.capturedStart()-at)+value; at=int(match.capturedEnd());
    }
    return result+pattern.mid(at);
}
int locationString(int location,int sequence) {
    if(location==8) return sequence<5?1003:sequence==5?1008:1009;
    for(int i=0;i<8;++i) if(location==(1<<i)) return 1000+i;
    return 0;
}
}
QString DuelSession::engineProgram() const {
    return engineOverride_.isEmpty() ? QDir(QCoreApplication::applicationDirPath()).filePath("SideraEngine.exe") : engineOverride_;
}
DuelSession::DuelSession(QObject* parent):QObject(parent) {
    // 操作询问、特召余光等也会发 changed。记分牌和连锁只在内容变化时刷新。
    connect(this,&DuelSession::changed,this,[this,last=info()]() mutable {
        const auto current=info();
        if(current==last)return;
        last=current;
        emit infoChanged();
    });
    // 计时、询问和回放步进共用 changed。聊天列表未变时复用共享快照，
    // 同样内容的旧行被淘汰时仍要更新滚动锚点。
    connect(this,&DuelSession::changed,this,[this,last=chatEntries(),offset=chatOffset()]() mutable {
        const auto entries=chatEntries();
        const int first=chatOffset();
        if(first==offset && entries==last)return;
        last=entries;
        offset=first;
        emit chatChanged();
    });
    watch_.settle.setSingleShot(true);
    connect(&watch_.settle,&QTimer::timeout,this,&DuelSession::finishWatchSync);
    connect(&watch_.tick,&QTimer::timeout,this,&DuelSession::tickWatch);
    watch_.tick.setSingleShot(true);
    watch_.tick.setTimerType(Qt::PreciseTimer);
    shadowSync_.setSingleShot(true);
    shadowTimeout_.setSingleShot(true);
    connect(&shadowSync_,&QTimer::timeout,this,&DuelSession::syncShadow);
    connect(&shadowTimeout_,&QTimer::timeout,this,&DuelSession::stopShadow);
    // 同一批移动或录像跳转只刷新一次，普通场面刷新不打断回看和悬停。
    connect(this,&DuelSession::stateChanged,this,[this] {
        if(state_.started && state_.winner<0 && !practiceMode_ && !replayMode_ && !probeRoot_.isEmpty() && !shadowSync_.isActive())
            shadowSync_.start(35);
        if(journal_.takeChange())emit duelHistoryChanged();
    });
    replayTimer_.setSingleShot(true);
    replayTimer_.setTimerType(Qt::PreciseTimer);
    connect(&replayTimer_,&QTimer::timeout,this,&DuelSession::stepReplay);
    presentationTimer_.setSingleShot(true);
    presentationTimer_.setTimerType(Qt::PreciseTimer);
    connect(&presentationTimer_,&QTimer::timeout,this,&DuelSession::drainPresentation);
    connect(this,&DuelSession::replayReset,this,[this]{
        revealedDeckCards_.clear();
        if(pendingReplayStep_)replayTimer_.stop();
        pendingReplayStep_=false;
    });
    replyTimer_.setTimerType(Qt::PreciseTimer);
    replyTimer_.setInterval(500);
    connect(&replyTimer_,&QTimer::timeout,this,[this]{
        const int seconds=int(replyElapsed_.elapsed()/1000);
        if(tipTimer_.isActive() && seconds<3)return;
        setReplyWaitSeconds(seconds);
    });
    tipTimer_.setTimerType(Qt::PreciseTimer);
    tipTimer_.setInterval(1000);
    connect(&tipTimer_,&QTimer::timeout,this,[this]{
        syncTipPolling();
        if(tipTimer_.isActive())sendChatMessage(QStringLiteral("/tip"),true);
    });
    clockTimer_.setInterval(1000);
    inactivityTimer_.setTimerType(Qt::PreciseTimer);
    connect(&inactivityTimer_,&QTimer::timeout,this,[this]{
        if(inactivityDeadline_.hasExpired())inactivityTimer_.stop();
        emit inactivityChanged();
    });
    connect(this,&DuelSession::changed,this,[this]{
        if(inactivityTimer_.isActive() && !canWarnInactivity())setInactivityWarning(0);
    });
    seatChangeTimer_.setSingleShot(true);
    connect(&seatChangeTimer_,&QTimer::timeout,this,[this] {
        if(!inLobby())return;
        error_=names_[targetSeat_].isEmpty()?QStringLiteral("换座未确认，请重试。"):QStringLiteral("座位已被占用。");
        emit changed();
    });
    connect(&clockTimer_,&QTimer::timeout,this,[this]{if(active_ && timePlayer_>=0 && timeLeft_[timePlayer_]>0){--timeLeft_[timePlayer_];emit changed();}});
    timeout_.setSingleShot(true); timeout_.setInterval(10000);
    connect(&timeout_,&QTimer::timeout,this,[this]{fail(QStringLiteral("连接或入房超时"));});
    resumeTimeout_.setSingleShot(true);
    resumeTimeout_.setInterval(10000);
    connect(&resumeTimeout_,&QTimer::timeout,this,[this]{cancelReconnect(true);});
    bindSocket();
}
QByteArray DuelSession::handshake() const {
    QByteArray external(4,'\0'); external+=wire::utf16(address_,int(address_.size())+1);
    auto data=wire::packet(0x17,external)+wire::packet(0x10,wire::utf16(nickname_,20));
    if(!createPacket_.isEmpty())return data+wire::packet(0x11,createPacket_);
    QByteArray join; wire::u16(join,quint16(version_)); join.append(6,'\0'); join+=wire::utf16(password_,20);
    return data+wire::packet(0x12,join);
}
void DuelSession::bindSocket() {
    socket_->setReadBufferSize(131074);
    connect(socket_,&QTcpSocket::stateChanged,this,[this](QAbstractSocket::SocketState state){
        if(state!=QAbstractSocket::ConnectedState)clearReplyWait();
    });
    connect(socket_,&QTcpSocket::connected,this,[this]{
        try {
            const auto bytes=handshake();
            createPacket_.clear();
            if(socket_->write(bytes)!=bytes.size()){fail(QStringLiteral("未能连接房间，请重试。"));return;}
            status_=QStringLiteral("已连接，正在加入房间"); emit changed();
        } catch(const Error& e) { fail(QString::fromUtf8(e.what())); }
    });
    connect(socket_,&QTcpSocket::readyRead,this,&DuelSession::receive);
    connect(socket_,&QTcpSocket::errorOccurred,this,[this](QAbstractSocket::SocketError reason){
        // Qt 在 disconnected 前报告远端关闭。结算包可能还在最后一次读入或等待播放。
        if(active_ && socket_->bytesAvailable())receive();
        if(active_ && (resultPending_ || duelEnded_ || hasQueuedResult()))return;
        // 已入房时由 disconnected 收尾，不把远端关连接写成下一次操作的错误。
        if(joined_ && reason==QAbstractSocket::RemoteHostClosedError)return;
        if(resumable()){interruptDuel();return;}
        if(active_)fail(joined_ ? QStringLiteral("连接已断开") : QStringLiteral("未能连接房间，请重试。"));
    });
    connect(socket_,&QTcpSocket::disconnected,this,[this]{
        if(active_ && hasQueuedResult()) {
            drainingDisconnect_=true;
            drainPresentation();
        } else if(resumable())interruptDuel();
        else finishDisconnect();
    });
}
bool DuelSession::hasQueuedResult() const {
    return std::any_of(pendingPresentation_.cbegin(),pendingPresentation_.cend(),[](const auto& packet){
        return packet.first==0x16 || (packet.first==1 && packet.second.startsWith(char(5)));
    });
}
void DuelSession::stopArenaWatch() {
    if(!active_ || !arenaSpectator() || duelEnded_)return;
    // 等待换备时断线不能把上一小局的胜负当作整场结果。
    if(roomMode_==1 && !inDuel_)resultPending_=false;
    if(!resultPending_)emit watchStopped(false);
}
void DuelSession::finishDisconnect() {
    stopArenaWatch();
    clearWatch();
    stopShadow();
    cancelReconnect();
    if(joined_)error_.clear();
    drainingDisconnect_=false;
    presentationTimer_.stop();pendingPresentation_.clear();
    clockTimer_.stop();timePlayer_=-1;
    timeout_.stop(); active_=joined_=inDuel_=ready_=siding_=sideSubmitted_=false;createPacket_.clear(); password_.clear(); clearRequest();
    if(error_.isEmpty()) status_=resultPending_?QStringLiteral("对局已结束"):QStringLiteral("连接已断开");
    emit changed();
}
DuelSession::~DuelSession() {
    stopShadow();
    cancelLiveProbe();
    cancelReconnect();
    timeout_.stop();
    QObject::disconnect(socket_,nullptr,this,nullptr);
    socket_->abort();
}
void DuelSession::setChainMode(int mode) {
    if(mode<0 || mode>3 || mode==chainMode_) return;
    chainMode_=mode;emit changed();
}
void DuelSession::setPauseOnEmptySummon(bool enabled) {
    if(pauseOnEmptySummon_==enabled)return;
    pauseOnEmptySummon_=enabled;
    emit pauseOnEmptySummonChanged();
}
void DuelSession::setHandMemory(bool enabled) {
    if(handMemory_==enabled) return;
    handMemory_=enabled;
    state_.setHandInference(enabled);
    if(reconnecting()) resume_.snapshot.setHandInference(enabled);
    emit handMemoryChanged();
    if(!enabled && state_.rememberOpponentHand) emit stateChanged();
}
bool DuelSession::join(const QString& address,int port,const QString& nickname,const QString& password,bool spectate,int version) {
    if(active_ || resultPending_) return false;
    try {
        if(address.trimmed().isEmpty() || address.size()>255 || address.contains(QChar(0)) || port<1 || port>65535 || version<1 || version>65535)
            throw Error("服务器地址、端口或协议版本无效");
        if(nickname.trimmed().isEmpty()) throw Error("请输入昵称");
        wire::utf16(nickname,20); wire::utf16(password,20);
    } catch(const Error& e) { error_=QString::fromUtf8(e.what()); emit changed(); return false; }
    // 进入房间仍可查上一局，直到收到新一局的开局消息。
    if(gameNumber_>0) for(int side:{0,1}) lastGameCards_[side]=recentCards(side);
    clearWatch();
    watch_.joined.invalidate();
    earlierOpponentCards_.clear();
    stopShadow();
    journal_={};
    chatClock_.invalidate();replayRounds_.clear();replayReceipts_.clear();startedRounds_=receivedReplays_=0;
    arenaDuel_=false;
    replayMatch_=QUuid::createUuid();
    seatChangeTimer_.stop();
    socket_->abort(); incoming_.clear(); state_=DuelState{}; chatSeatSwap_=0; pendingOverlayMoves_.clear(); clearRequest(); messageOffset_=chatOffset_=0; messages_.clear(); chatMessages_.clear(); chatEntries_.clear(); chatNotice_.clear(); lastPrompt_.clear();
    presentationTimer_.stop();pendingPresentation_.clear();
    clockTimer_.stop();timeLimit_=0;timePlayer_=-1;timeLeft_[0]=timeLeft_[1]=0;
    openingDeckCounts_.clear();
    gameNumber_=0;matchWins_[0]=matchWins_[1]=matchDraws_=0;
    resultPending_=duelEnded_=drainingDisconnect_=false;
    siding_=sideSubmitted_=false;deck_={};matchDeck_={};pendingDeck_={};createPacket_.clear();
    waiting_=tagWaitingForClock_=serverTips_=false;pendingTips_.clear();afterAutoTip_=false;
    tagSwapPending_=false;
    eventText_.clear();selectionHint_=0;summoning_=false;chainCode_=0;
    for(int i=0;i<4;++i) {names_[i].clear(); readiness_[i]=false;}
    port_=quint16(port);roomInfo_.clear();initialDeck_.clear();
    address_=address.trimmed(); nickname_=nickname; password_=password; version_=version;
    seatAssigned_=false;
    active_=true; joined_=inDuel_=host_=ready_=readyPending_=deckSent_=false; seat_=7; roomMode_=0; tagClockSeat_=-1; votedSurrender_=false; watchers_=0; wantObserver_=spectate;
    error_.clear(); status_=QStringLiteral("正在连接");
    timeout_.start(); socket_->connectToHost(address_,quint16(port)); emit stateChanged(); emit changed(); return true;
}
bool DuelSession::canWarnInactivity() const {
    return active_ && joined_ && inDuel_ && !observer() && !reconnecting() && !resultPending_
        && !practiceMode_ && !replayMode_ && !duelEnded_ && state_.winner<0;
}
int DuelSession::inactivitySeconds() const {
    return inactivityTimer_.isActive() ? int((inactivityDeadline_.remainingTime()+999)/1000) : 0;
}
void DuelSession::setInactivityWarning(int seconds) {
    if(seconds>0) {
        // 每条预警按服务器给出的剩余时间校准，界面繁忙时也不累计计时误差。
        inactivityDeadline_.setRemainingTime(seconds*1000,Qt::PreciseTimer);
        inactivityTimer_.start(1000);
    } else {
        if(!inactivityTimer_.isActive())return;
        inactivityTimer_.stop();
    }
    emit inactivityChanged();
}
void DuelSession::syncTipPolling() {
    // 原版局域网会广播斜杠命令。只在竞技或已收到 srvpro Tip 的房间探测。
    // 我方操作的等待优先，不能让对方计时包或迟到的 Tip 抵消。
    if(!serverTips_ || (replyTimer_.isActive() && !tipTimer_.isActive()))return;
    const bool opponent=timePlayer_>=0 ? timePlayer_!=state_.perspectivePlayer : waiting_;
    if(!opponent || !active_ || !joined_ || !inDuel_ || !state_.started || observer()
        || practiceMode_ || replayMode_ || reconnecting() || reconnectFailed_ || resultPending_
        || state_.winner>=0 || !request_.isEmpty() || !pendingPresentation_.isEmpty()) {
        if(tipTimer_.isActive())clearReplyWait();
        return;
    }
    if(tipTimer_.isActive())return;
    tipTimer_.start();
    restartReplyWait();
}
void DuelSession::setReplyWaitSeconds(int seconds) {
    if(replyWaitSeconds_==seconds)return;
    replyWaitSeconds_=seconds;
    emit replyWaitChanged();
}
void DuelSession::restartReplyWait() {
    replyElapsed_.start();
    replyTimer_.start();
    setReplyWaitSeconds(-1);
}
void DuelSession::clearReplyWait() {
    tipTimer_.stop();
    replyTimer_.stop();
    setReplyWaitSeconds(-1);
}
void DuelSession::send(quint8 op,const QByteArray& body,bool automaticRps) {
    if(practiceMode_) {
        if(op==1) {
            // 自动猜拳沿用练习的撤销点，只有手动输入才交还助手控制权。
            const bool checkpoint=!request_.isEmpty() && !request_.value("autoMaterial").toBool();
            if(checkpoint && !automaticRps)emit playerInput();
            emit practiceResponse(body,checkpoint);
        }
        return;
    }
    if(socket_->state()!=QAbstractSocket::ConnectedState) return;
    const bool answer=(op==1 || op==3 || op==4) && !request_.isEmpty();
    if(!automaticRps && (answer || op==2 || op==0x22 || op==0x23 || op==0x25))
        emit playerInput();
    const auto bytes=wire::packet(op,body);
    if(socket_->write(bytes)!=bytes.size()) {if(resumable())interruptDuel();else fail(QStringLiteral("发送失败")); return;}
    if(op==1)timePlayer_=-1;
    if(op==1 || op==3 || op==4 || op==0x14)setInactivityWarning(0);
    // 效果猜拳也要等另一方提交，不能把等待出拳当作服务器响应慢。
    const bool waitForReply=op==1 && request_.value("message").toInt()!=132;
    if(inDuel_ && !observer() && (waitForReply || op==4 || op==0x14)) {
        tipTimer_.stop();
        restartReplyWait();
    }
    // 不向调试接口暴露入房参数和可能含认证信息的昵称。
    if(op!=0x10 && op!=0x11 && op!=0x12) emit packetSent(op,body);
}
bool DuelSession::surrender() {
    if(!active_ || !joined_ || reconnecting() || !inDuel_ || observer() || state_.winner>=0) return false;
    if(tagDuel()) {
        if(votedSurrender_ || !state_.started)return false;
        votedSurrender_=true;
        emit changed();
    }
    send(0x14);return true;
}
bool DuelSession::answerCounters(int serial,const QVariantList& amounts) {
    if(!active_ || request_.isEmpty() || serial!=serial_ || requestMessage_!=22) return false;
    const auto options=request_["options"].toList();
    if(amounts.size()!=options.size()) return false;
    QByteArray response;int sum=0;
    for(int i=0;i<amounts.size();++i) {
        bool ok=false;const int amount=amounts[i].toInt(&ok);
        if(!ok || amount<0 || amount>options[i].toMap()["available"].toInt()) return false;
        sum+=amount;wire::u16(response,amount);
    }
    if(sum!=request_["counterRequired"].toInt() || response.size()>256) return false;
    send(responseOpcode_,response);timePlayer_=-1;clearRequest();emit changed();return true;
}
bool DuelSession::declareCard(int serial,quint32 code) {
    if(!active_ || request_.isEmpty() || serial!=serial_ || requestMessage_!=142
       || !declarable || !declarable(code,request_["opcodes"].toList())) return false;
    send(responseOpcode_,wire::integer(qint32(code)));
    if(active_ && !practiceMode_) {
        state_.recordDeclaration(state_.perspectivePlayer,8,code);
        logSelection(state_.perspectivePlayer,selectionLabel(8,code));
        emit stateChanged();
    }
    timePlayer_=-1;clearRequest();emit changed();return true;
}
void DuelSession::confirmResult() {
    if(!resultPending_)return;
    resultPending_=false;
    // 比赛的小局胜负先于换备或整场结束通知到达，不能凭比分提前离房。
    if(active_ && (duelEnded_ || (roomMode_!=1 && inDuel_)))leave();
    else {
        if(siding_)emit sideStarted();
        emit changed();
    }
}
void DuelSession::leave() {
    clearWatch();
    otherReplayJournal_={};
    stopShadow();
    cancelReconnect();
    error_.clear();
    resultPending_=duelEnded_=drainingDisconnect_=false;
    practiceMode_=takeoverMode_=false;practiceFrames_=0;
    replayTimer_.stop();replayMode_=replayPlaying_=false;replaySteps_.clear();replayChat_.clear();replayTurnStarts_.clear();replayPosition_=0;emit replayReset();
    presentationTimer_.stop();pendingPresentation_.clear();
    active_=false; send(0x13); socket_->flush(); socket_->disconnectFromHost(); timeout_.stop();
    joined_=inDuel_=ready_=siding_=sideSubmitted_=false; password_.clear();createPacket_.clear(); clearRequest(); status_=QStringLiteral("已离开房间"); emit changed();
}
bool DuelSession::sendChat(const QString& message) {
    return sendChatMessage(message,false);
}
bool DuelSession::sendChatMessage(const QString& message,bool automatic) {
    if(!active_ || !joined_ || reconnecting() || message.trimmed().isEmpty() || message.size()>255 || message.contains(QChar(0))) return false;
    afterAutoTip_=false;
    if(serverTips_ && message.trimmed()==QStringLiteral("/tip")) {
        // 命令和回包没有请求号。行动切换时仍要识别迟到的自动回复。
        if(pendingTips_.size()>=256)pendingTips_.removeFirst();
        pendingTips_.append(automatic);
    }
    // 原版 CTOS_CHAT：UTF-16LE 文本和一个结尾空字符；显示等待服务器回送。
    send(0x16,wire::utf16(message,int(message.size())+1));
    if(state_.started && !message.trimmed().startsWith('/'))setInactivityWarning(0);
    return active_ && joined_;
}
void DuelSession::fail(const QString& message) {
    stopArenaWatch();
    clearWatch();
    stopShadow();
    cancelReconnect();
    drainingDisconnect_=false;
    presentationTimer_.stop();pendingPresentation_.clear();
    error_=message; status_=QStringLiteral("连接已停止"); active_=joined_=inDuel_=ready_=siding_=sideSubmitted_=false;createPacket_.clear();
    password_.clear(); timeout_.stop(); clearRequest(); socket_->abort(); emit changed();
}
void DuelSession::log(const QString& message) { messages_.append(message); while(messages_.size()>500) {messages_.removeFirst();++messageOffset_;} }
QJsonObject DuelSession::replayRoom() const {
    QJsonObject info;
    if(observer())info["spectator"]=true;
    if(roomInfo_.size()!=20)return info;
    // HostInfo 只取明确的规则字段，排除填充字节、连接参数与房间口令。
    Reader r(roomInfo_);
    info["source"]=arenaDuel_?"mycard-arena":"ordinary";
    info["protocol"]=version_;
    info["banlist"]=qint64(r.u32());info["rule"]=r.u8();info["mode"]=r.u8();
    info["duelRule"]=r.u8();info["noCheckDeck"]=bool(r.u8());info["noShuffleDeck"]=bool(r.u8());
    r.skip(3);
    info["startLP"]=r.i32();info["startHand"]=r.u8();info["drawCount"]=r.u8();info["timeLimit"]=r.u16();
    return info;
}
DuelSession::ReplayRound DuelSession::takeReplayRound(const QByteArray& replay) {
    if(replayRounds_.isEmpty())return {};
    ReplaySetup setup;
    try {setup=parseReplaySetup(replay);}
    catch(const Error&) {return {};} // 未识别的录像不消耗排队中的小局。
    if(setup.metadataOffset-setup.bodyEnd>8 || setup.metadataOffset!=replay.size())return {};
    const auto players=setup.players();
    auto matchesPlayers=[&](const ReplayRound& round) {
        if(round.players.size()!=players.size())return false;
        for(int i=0;i<players.size();++i)
            if(!round.players[i].isEmpty() && round.players[i]!=players[i].toString())return false;
        return true;
    };
    QList<int> candidates,nearby;
    for(int i=0;i<replayRounds_.size();++i) {
        const auto& round=replayRounds_.at(i);
        if(!matchesPlayers(round)
           || !round.events.matchesOpening(setup))continue;
        candidates.append(i);
        if(setup.startTime && qAbs(qint64(setup.startTime)-round.started)<=5)nearby.append(i);
    }
    // 协议没有局号。按先后攻、起手和牌组张数匹配，仍有多局相同时只认唯一相近的开局时间。
    int index=-1;
    if(candidates.size()==1)index=candidates.first();
    else if(nearby.size()==1)index=nearby.first();
    else if(candidates.isEmpty()) {
        // 旧房间、快照和缺少开局的录像维持既有顺序与聊天，不把不符的事件交给播放器。
        if(std::any_of(replayRounds_.cbegin(),replayRounds_.cend(),
            [](const ReplayRound& round){return round.events.complete();}))return {};
        index=0;
    } else {
        // 多局观战可能连双方起手都不可见。分组与聊天沿用协议顺序，所有歧义候选放弃事件。
        for(int i:candidates) {
            auto& uncertain=replayRounds_[i];
            uncertain.events.interrupt();
            uncertain.room.remove("winner");
            uncertain.room.remove("winReason");
        }
        index=candidates.first();
    }
    if(index==replayRounds_.size()-1)chatClock_.invalidate();
    auto round=replayRounds_.takeAt(index);
    if(candidates.isEmpty()) {
        round.events={};
        // 旧房间按顺序补聊天。若座次矛盾或几份待配对的结算不同，就不能沿用队首的胜负。
        if(!matchesPlayers(round)
           || std::any_of(replayRounds_.cbegin(),replayRounds_.cend(),[&](const ReplayRound& other) {
                return other.room["winner"]!=round.room.value("winner")
                    || other.room["winReason"]!=round.room.value("winReason");
           })) {
            round.room.remove("winner");
            round.room.remove("winReason");
            for(auto& other:replayRounds_) {
                other.room.remove("winner");
                other.room.remove("winReason");
            }
        }
    }
    return round;
}
void DuelSession::receive() {
    incoming_+=socket_->readAll();
    try {
        while(active_ && incoming_.size()>=2) {
            const auto size=qFromLittleEndian<quint16>(incoming_.constData());
            if(!size) throw Error("收到空网络帧");
            if(incoming_.size()<size+2) break;
            const auto data=incoming_.mid(2,size); incoming_.remove(0,size+2);
            const quint8 op=quint8(data[0]);
            // 聊天不等动画：先后攻/换备的身份变化也必须在收包时生效。
            if(op==1 && data.size()>1 && quint8(data[1])==4) {
                DuelState startState;
                startState.apply(data.mid(1)); // 先验证完整 MSG_START，再接受编号映射。
                chatSeatSwap_=(startState.perspectivePlayer^roomTeam())*(tagDuel()?2:1);
                if(tagDuel())tagClockSeat_=2*roomTeam()+startState.perspectivePlayer;
            } else if(tagDuel() && op==1 && data.size()>=11 && quint8(data[1])==161
                      && quint8(data[2])==(roomTeam()^(chatSeatSwap_>>1))) {
                // 计时确认走控制通道，换人动画可能尚未播放到这一帧。
                tagClockSeat_^=1;
            } else if(op==7 || op==8) {
                Reader(data.mid(1)).end();
                chatSeatSwap_=0;
            }
            // 以收包顺序记录，不能取可能还在播放上一动作的 state_。
            if(op==1 && data.size()>1) {
                // MSG_WAITING 发给未操作的席位。计时包不排队，不能等动画播放后再读 waiting_。
                if(tagDuel())tagWaitingForClock_=quint8(data[1])==3;
                if(quint8(data[1])==4) {
                    // 部分房间等整场打完才按顺序补发所有录像，空聊天的小局也要占位。
                    if(replayRounds_.size()>=100)throw Error("待接收录像过多");
                    ReplayRound round;
                    round.started=QDateTime::currentSecsSinceEpoch();round.number=++startedRounds_;
                    for(int i=0;i<seatCount();++i)round.players.append(names_[chatSeatSwap_^i]);
                    round.room=replayRoom();
                    replayRounds_.append(std::move(round));
                    chatBytes_=0;chatClock_.start();
                }
                // 换备会先关闭聊天，但本局录像尚未交付时仍能收到结算。不能补到更早的待发小局。
                if(data.size()==4 && data[1]==5 && quint8(data[2])<=2 && !replayRounds_.isEmpty()
                   && replayRounds_.last().number==startedRounds_ && !replayRounds_.last().room.contains("winner")) {
                    auto& room=replayRounds_.last().room;
                    room["winner"]=quint8(data[2]);
                    room["winReason"]=quint8(data[3]);
                }
                if(chatClock_.isValid()) {
                    replayRounds_.last().events.record(data.mid(1));
                    chatAnchor_.advance(quint8(data[1]));
                }
            } else if(op==7 || op==8 || op==0x16)chatClock_.invalidate();
            // 决斗场面和输入请求按原版播放顺序串行；聊天、计时确认等网络控制不等待动画。
            const bool ordered=op==1 || (op>=3 && op<=8) || op==0x15 || op==0x16;
            // 完整对局帧或错误一到就结束等待，避免把动画排队算进网络延迟。
            if(ordered || op==2) {
                // 原连接先恢复时不用切线。已验证牌组后服务器可能已接管，仍以胜负包为先。
                if(!resume_.submitted || op==0x16 || op==7 || op==8 || (op==1 && data.mid(1,1)==QByteArray(1,5)))
                    cancelReconnect();
                clearReplyWait();
            } else if(tipTimer_.isActive())restartReplyWait();
            // 回看尚未赶上时，让本局结算等待最后一步，避免提前展示胜负和销毁游标。
            // 到达下一局的开局必须先结算旧局，不能把两局帧混入同一条进度。
            const bool newGame=op==1 && data.size()>1 && data[1]==4;
            const bool justJoined=newGame && watch_.joined.isValid() && watch_.joined.elapsed()<2000;
            // 比赛小局一旦结束就按收包顺序归档。保留原游标及其播放状态，
            // 不将胜负、换备聊天和下一局的先后攻关系一起积压到下一次开局。
            const bool endRound=op==7 || op==8 || (op==1 && data.size()>1 && data[1]==5);
            if((endRound || newGame) && watch_.view && !watch_.selected && roomMode_==1)
                watch_.selected=watch_.current.number;
            if(newGame && observer() && joined_ && gameNumber_>0) {
                watch_.holdingResult=false;
                flushWatch();
                if(!active_ || !joined_)return;
            }
            if(watch_.holdingResult && pendingPresentation_.size()>=4095)watchLatest();
            const bool behind=watch_.view && !watch_.selected && (watch_.playing || watch_.position<watchLength());
            // 看旧局时后台照收后续小局，只延后整场结束通知，避免提早揭晓结果。
            if((op==0x16 && watch_.selected) ||
               (behind && (op==0x16 || endRound)))
                watch_.holdingResult=true;
            // 录像独立于结算画面，回看或暂停时也要及时入库，避免退出时丢失。
            if(watch_.holdingResult && op!=0x17) {
                pendingPresentation_.append({op,data.mid(1)});
                continue;
            }
            // 一次收包中的连续移动一起检查，单张不额外等下一次收包。
            // 直接观战时首批帧是进房同步。即使分多个 TCP 包也不排队播放旧演出。
            if(newGame && observer() && joined_) {
                clearWatch(true);
                // 房内正在放猜拳等开局演出时，是现场开局，不是中途入场的历史包。
                const bool initial=gameNumber_==0 && (arenaDuel_ || justJoined);
                const bool bufferedRound=gameNumber_>0 && arenaDuel_ && justJoined;
                watch_.syncing=!watch_.selected && wantObserver_ && (initial || bufferedRound)
                    && !presentationTimer_.isActive() && pendingPresentation_.isEmpty();
            }
            if(skipWatchPresentation() && (op==1 || op==0x18 || op==0x30)) {
                handle(op,data.mid(1));
                continue;
            }
            const bool move=presentationEnabled_ && op==1 && data.size()>1 && data[1]==50;
            const bool queued=move || (presentationEnabled_ && presentationTimer_.isActive())
                || (presentationEnabled_ && (!tableDisplay_.isEmpty() || hasLocalDisplay()))
                || request_.value("localOnly").toBool() || !pendingPresentation_.isEmpty();
            if(ordered && queued) {
                if(pendingPresentation_.size()>=4096) throw Error("待播放决斗消息过多");
                pendingPresentation_.append({op,data.mid(1)});
            } else handle(op,data.mid(1));
        }
        if(!pendingPresentation_.isEmpty())drainPresentation();
        else syncTipPolling();
        if(incoming_.size()>65537) throw Error("网络缓冲区超过限制");
    } catch(const Error& e) {fail(QString::fromUtf8(e.what()));}
}
void DuelSession::setTableDisplay(const QString& kind) {
    tableDisplay_=kind;
    // 交帧回调不直接重入 QML。上一段结束后，队首也可能已能接续下一段。
    if(!pendingPresentation_.isEmpty())
        QTimer::singleShot(0,this,&DuelSession::drainPresentation);
}
void DuelSession::setLocalDisplay(const QVariantList& cards,bool zones,int ownLife,int otherLife) {
    if(cards.isEmpty() && cueCards_.isEmpty() && showingZones_==zones
       && lifeReads_[0]==ownLife && lifeReads_[1]==otherLife)return;
    cueCards_.clear();
    for(const auto& card:cards)if(card.toInt()>0)cueCards_.insert(card.toInt());
    showingZones_=zones;
    lifeReads_={ownLife,otherLife};
    if(!pendingPresentation_.isEmpty())
        QTimer::singleShot(0,this,&DuelSession::drainPresentation);
}
// 与 DeckReveal.choices 一致。每个候选只能消耗一张公开牌，匿名序号按卡号匹配。
bool DuelSession::choosesRevealedDeck(const QByteArray& body) const {
    if(body.isEmpty() || (body[0]!=15 && body[0]!=25))return false;
    const bool sort=body[0]==25;
    const int header=sort?3:6,stride=sort?7:8;
    if(body.size()<=header || body.size()!=header+stride*quint8(body[header-1]))return false;
    bool anonymous=!sort;
    for(int i=header;i<body.size();i+=stride)
        if(quint8(body[i+6])!=(i-header)/stride)anonymous=false;
    auto available=revealedDeckCards_;
    Reader r(body);r.skip(header);
    while(!available.isEmpty() && r.left()) {
        const auto code=r.u32()&0x7fffffffu;
        const int player=r.u8(),location=r.u8(),sequence=r.u8();
        if(!sort)r.u8();
        if(!code || player>1 || location!=1)return false;
        const int id=anonymous?0:state_.instanceAt(player,1,sequence);
        const auto match=std::find_if(available.cbegin(),available.cend(),[&](int candidate) {
            return (anonymous || id==candidate)
                && state_.locationOf(candidate)["player"].toInt()==(player^state_.perspectivePlayer)
                && state_.card(candidate)["code"].toUInt()==code;
        });
        if(match==available.cend())return false;
        available.erase(match);
    }
    return !r.left();
}
bool DuelSession::waitsForDisplay(quint8 op,const QByteArray& body) const {
    if(!presentationEnabled_)return false;
    const int msg=op==1 && !body.isEmpty()?quint8(body[0]):-1;
    // 只拦会覆盖局部提示的后续消息。另一方 LP、其他格子的移动和询问可并行。
    if(showingZones_ && msg==2 && body.size()>1 && body[1]==11)return true;
    if((msg==91 || msg==92 || msg==94 || msg==100) && body.size()>1 && quint8(body[1])<2) {
        const int prior=lifeReads_[quint8(body[1])^state_.perspectivePlayer];
        if(prior && prior!=msg)return true;
    }
    if(!cueCards_.isEmpty()) {
        const auto protectedAt=[&](int offset) {
            return body.size()>=offset+3 && cueCards_.contains(state_.instanceAt(
                quint8(body[offset]),quint8(body[offset+1]),quint8(body[offset+2])));
        };
        switch(msg) {
        case 101: case 102: if(protectedAt(3))return true;break; // 指示物
        case 50: case 53: case 60: case 62: case 64: case 70:
            if(protectedAt(5))return true;
            break;
        case 55: if(protectedAt(5) || protectedAt(13))return true;break;
        case 31: case 81: case 83: { // 普通公开、随机选中、取对象
            const int stride=msg==31?7:4;
            for(int i=msg==31?8:msg==81?3:2;i+2<body.size();i+=stride)
                if(protectedAt(i))return true;
            break;
        }
        case 36: case 75: case 76:return true; // 盖卡洗切或覆盖无效光效
        }
    }
    if(tableDisplay_.isEmpty() || tableDisplay_=="deckReady")return false;
    if(tableDisplay_=="deck") {
        if(msg==2 && body.size()>1 && body[1]==3)return false;
        return !livePlayer() || !choosesRevealedDeck(body);
    }
    // 发起手牌和更新回合可与开局横幅并行，下一条中央提示或询问等它退场。
    if(tableDisplay_=="opening")return msg!=90 && msg!=40;
    if(tableDisplay_=="source")return msg==31;
    // 阶段播报、随机选中和中央结果都等实际退场交帧，读秒时也不被下一条动作截断。
    // 计时确认和聊天不走此队列。
    return true;
}
void DuelSession::startPresentationTimer(int duration,bool moving) {
    // 计时与询问可能分包。计时后不加固定等待，亮牌和掷骰交帧由 waitsForDisplay 单独保护。
    if(duration<=0 || ownClockRunning())return;
    // 练习和观战保留实体落地的交帧保护。联机不能让渲染延迟延长等待。
    waitingForLanding_=moving && animationBusy_ && !livePlayer();
    presentationTimer_.start(duration+(waitingForLanding_?250:0));
}
void DuelSession::drainPresentation() {
    if(watch_.holdingResult)return;
    try {
        QVariantList landingCues;
        while(active_ && (drainingDisconnect_ || !request_.value("localOnly").toBool()) && !pendingPresentation_.isEmpty()) {
            if(presentationTimer_.isActive())break;
            const auto& front=pendingPresentation_.constFirst();
            if(waitsForDisplay(front.first,front.second))break;
            // 直接收到别的询问时可能没有连锁结束消息。先收回这一批，原位选卡仍能直接接手。
            if(tableDisplay_=="deckReady" && front.first==1 && !front.second.isEmpty()
               && isDuelPrompt(quint8(front.second[0])) && !revealedDeckCards_.isEmpty()
               && !choosesRevealedDeck(front.second)) {
                returningDeckCards_=true;
                const auto event=deckReturnEvent(state_);
                revealedDeckCards_.clear();
                emit animationRequested(event);
                if(tableDisplay_=="collect")break;
            }
            if(presentationEnabled_ && cueCards_.isEmpty() && !skipWatchPresentation() && presentMoveBatch()) {
                if(ownClockRunning())continue;
                break;
            }
            const auto next=pendingPresentation_.takeFirst();handle(next.first,next.second,&landingCues);
        }
        if(drainingDisconnect_ && pendingPresentation_.isEmpty())finishDisconnect();
        else syncTipPolling();
    } catch(const Error& e) {fail(QString::fromUtf8(e.what()));}
}
// 连续同原因、同方向的堆墓、除外、弃牌等按一批播放。只合并视觉表现，
// 每张牌仍按协议顺序单独结算。录像暂停时保留原本的逐步前进。
bool DuelSession::presentMoveBatch() {
    const int available=replayMode_?replayLength()-replayPosition_:int(pendingPresentation_.size());
    if(available<3)return false;
    QList<QByteArray> messages;
    int moves=0,steps=0;
    const auto pile=[](int zone){return zone==1 || zone==2 || zone==16 || zone==32 || zone==64;};
    const auto field=[](int zone){return zone==4 || zone==8;};
    for(int i=0;i<available && moves<128;++i) {
        if(!replayMode_ && pendingPresentation_[i].first!=1)break;
        // 隐藏的提示仍分隔两批动作，避免把不同询问前后的移动合在一起。
        if(replayMode_ && i && replaySteps_[replayPosition_+i].sourceStep!=replaySteps_[replayPosition_+i-1].sourceStep+1)break;
        const auto& body=replayMode_?replaySteps_[replayPosition_+i].frames.first():pendingPresentation_[i].second;
        // 同步区域属性不另起动作。不能跨过提示、连锁、抽卡或任何玩家输入。
        if(moves && !body.isEmpty() && (body[0]==6 || body[0]==7)) {
            messages.append(body);
        } else {
            if(body.size()!=17 || body[0]!=50 || !pile(body[10]) || body[6]==body[10])break;
            if(!pile(body[6]) && !field(body[6]))break;
            // 同一批离场可跨双方的怪兽区和魔陷区，仍按消息顺序分别入堆。
            if(moves && ((messages.first()[6]!=body[6] && !(field(messages.first()[6]) && field(body[6])))
                || messages.first()[10]!=body[10]
                || messages.first().last(4)!=body.last(4)))break;
            messages.append(body);
            ++moves;
        }
        if(replayMode_) {
            const auto& step=replaySteps_[replayPosition_+i].frames;
            for(int j=1;j<step.size();++j)messages.append(step[j]);
        }
        ++steps;
    }
    if(moves<3)return false;
    const auto before=state_;
    QList<int> moved;
    for(const auto& message:messages) {
        // 弃牌后手牌序号不断前移，用实例找回最初的起点和最终落点。
        if(message[0]==50)moved.append(state_.instanceAt(quint8(message[5]),quint8(message[6]),quint8(message[7])));
        if(replayMode_ && message.startsWith(wire::restrictionHeader)) {state_.applyCached(message);continue;}
        state_.apply(message);
        if(watch_.clock.isValid())recordWatch(message);
        if(replayMode_ || takeoverMode_)recordReplayEvent(message);
        else journal_.record(message,state_,gameNumber_,!practiceMode_ && !probeRoot_.isEmpty() && materialInfo?&materialInfo:nullptr);
    }
    if(replayMode_){replayPosition_+=steps;syncReplayChat();}
    else {
        pendingPresentation_.remove(0,steps);
        nextSynchro_={};summonDraft_={};
    }
    playMessageSound(messages.first());
    emit stateChanged();
    const double rate=replayMode_?replaySpeed_:1.;
    int duration=0;
    for(const auto& value:visualEvents(messages.first(),before,moved)) {
        auto event=value.toMap();
        event["playbackRate"]=rate;
        const int delay=qRound(event.value("delay").toInt()/rate);
        const int flight=qRound(event.value("duration").toInt()/rate);
        event["delay"]=delay;event["duration"]=flight;
        duration=qMax(duration,delay+flight);
        emit animationRequested(event);
    }
    if(!replayMode_)startPresentationTimer(livePlayer()?liveWait(messages.first(),duration,moves):duration,true);
    else if(replayPlaying_)scheduleReplayStep(duration);
    emit changed();
    return true;
}
QVariantList DuelSession::players() const {
    QVariantList result;
    for(int i=0;i<seatCount();++i) result.append(QVariantMap{{"name",names_[i]},{"ready",readiness_[i]},{"seat",i},{"self",seat_==i}});
    return result;
}
QList<quint32> DuelSession::recentCards(int side) const {
    return gameNumber_ ? distinctCards(state().publicCodes[state().perspectivePlayer^side],16) : lastGameCards_[side];
}
QList<quint32> DuelSession::matchOpponentCards() const {
    const auto& current=state().publicCodes[state().perspectivePlayer^1];
    return distinctCards(current+earlierOpponentCards_);
}
QList<quint32> DuelSession::distinctCards(const QList<quint32>& codes,int limit) const {
    QList<quint32> result;
    QSet<QString> names;
    for(auto code:codes) {
        const auto title=name(code);
        if(names.contains(title)) continue;
        names.insert(title);
        result.append(code);
        if(result.size()==limit) break;
    }
    return result;
}
QVariantMap DuelSession::info() const {
    if(watch_.view)return watch_.view->info();
    auto data=state_.info();
    data.insert("gameNumber",gameNumber_);
    if(inDuel_ && !replayMode_ && !practiceMode_ && !openingDeckCounts_.isEmpty())
        data.insert("openingDeckCounts",openingDeckCounts_);
    for(int side:{0,1})appendPlayerHints(data,side);
    data.insert("match",roomMode_==1);data.insert("ownWins",matchWins_[0]);data.insert("opponentWins",matchWins_[1]);data.insert("draws",matchDraws_);
    // 先后攻会交换 core 玩家编号；房间昵称仍按入房座位排列。
    // 观战 MSG_START 的 0x10/0x11 已将场面转为房间 0 号玩家的视角。
    const int ownSeat=activeSeat(0);
    const int otherSeat=activeSeat(1);
    data.insert("ownName",names_[ownSeat]); data.insert("opponentName",names_[otherSeat]);
    if(tagDuel()) {
        data["tag"]=true;
        int startLP=state_.startLP;
        // 中途加入观战可能只收到场面快照，当前 LP 不能当作开局值。
        if(startLP<=0 && !replayMode_ && !practiceMode_ && roomInfo_.size()==20)
            startLP=qFromLittleEndian<qint32>(roomInfo_.constData()+12);
        data["startLP"]=startLP>0?startLP:16000;
        // 与聊天的 seat 同序。联机用房间座位，录像用录像座位，换人只改变上场者。
        data["tagNames"]=QStringList{names_[0],names_[1],names_[2],names_[3]};
        data["ownSeat"]=ownSeat;
        data["opponentSeat"]=otherSeat;
        data["votedSurrender"]=votedSurrender_;
        data["ownPartner"]=names_[ownSeat^1];
        data["opponentPartner"]=names_[otherSeat^1];
        data["partnerPlaying"]=!takeoverMode_ && !observer() && ownSeat!=seat_;
    }
    data.insert("watchers",watchers_);data.insert("timeLimit",timeLimit_);
    data.insert("timePlayer",timePlayer_<0?-1:timePlayer_^state_.perspectivePlayer);
    data.insert("drawSingleChain",drawSingleChain);data.insert("quickAnimation",quickAnimation);
    data.insert("waiting",waiting_);
    data.insert("ownTime",timeLeft_[state_.perspectivePlayer]);data.insert("opponentTime",timeLeft_[state_.perspectivePlayer^1]);return data;
}
void DuelSession::changeTagSeat(int target) {
    if(!tagDuel() || !inLobby() || ready_ || readyPending_ || tagSeatTarget()>=0
       || target<0 || target>=seatCount() || target==seat_ || !names_[target].isEmpty())return;
    error_.clear();
    targetSeat_=target;
    visitedSeats_=observer()?0:1<<seat_;
    requestNextSeat();
    emit changed();
}
void DuelSession::requestNextSeat() {
    // 标准协议不带目标座号。每次仅发一条请求，收到本人座次确认后才继续。
    seatChangeTimer_.start(3000);
    send(0x20);
}
void DuelSession::setObserver(bool value) {if(arenaDuel_ && wantObserver_)return; if(inLobby() && tagSeatTarget()<0 && !readyPending_ && value!=observer()) send(value?0x21:0x20);}
void DuelSession::setReady(bool value) {
    if(!inLobby() || observer() || tagSeatTarget()>=0 || readyPending_ || value==ready_) return;
    if(value&&!deckSent_) {error_=QStringLiteral("请在首页卡盒中选择卡组"); emit changed(); return;}
    // 在服务器回报座位状态前锁定本次提交，避免连续点击或换组造成桌面与房间不一致。
    readyPending_=true;
    send(value?0x22:0x23);
    emit changed();
}
void DuelSession::startDuel() {
    if(!inLobby() || !host_ || readyPending_)return;
    for(int i=0;i<seatCount();++i)if(!readiness_[i])return;
    send(0x25);
}
bool DuelSession::submitDeck(const QUrl& url) {
    DeckList next;
    const auto file=url.isLocalFile()?url:QUrl::fromLocalFile(url.toString());
    if(!DeckList::read(file,next,error_)) {emit changed();return false;}
    if(!submitDeckData(next.data()))return false;
    emit deckSubmitted(file);
    return true;
}
bool DuelSession::submitDeckData(const QVariantMap& data) {
    if(!joined_ || inDuel_ || observer() || tagSeatTarget()>=0 || ready_ || readyPending() || sideSubmitted_ || (gameNumber_>0 && !siding_))return false;
    DeckList next;
    if(!DeckList::fromData(data,next,error_)) {emit changed();return false;}
    // 只采信当前房间 HostInfo 的 no_check_deck（后一个字节是 no_shuffle_deck）。
    // 免检仍需有主卡组；换备和竞技匹配始终按原规则校验。
    const bool skipRules=inLobby() && !arenaDuel_ && roomInfo_.size()==20 && roomInfo_.at(7)==1 && !next.zones[0].isEmpty();
    error_=skipRules?QString():next.validate(siding_?&matchDeck_:nullptr);
    if(!skipRules && error_.isEmpty() && cardType) for(int z=0;z<3;++z)for(auto id:next.zones[z]) {
        const auto type=cardType(id);const bool extra=type&(0x40|0x2000|0x800000|0x4000000);
        if((type&0x4000) || (type && z<2 && extra!=(z==1)))error_=QStringLiteral("卡片所属主卡组／额外区域不正确，或包含衍生物。");
    }
    if(!error_.isEmpty()) {emit changed();return false;}
    QByteArray bytes;wire::u32(bytes,quint32(next.zones[0].size()+next.zones[1].size()));wire::u32(bytes,quint32(next.zones[2].size()));
    for(const auto& zone:next.zones)for(auto id:zone)wire::u32(bytes,id);
    send(2,bytes);if(!active_)return false;
    if(siding_) {pendingDeck_=next;sideSubmitted_=true;status_=QStringLiteral("换备已提交，等待服务器确认");}
    else {initialDeck_=bytes;deck_=matchDeck_=next;deckSent_=true;log(QStringLiteral("已提交卡组：主卡组 %1 / 额外 %2 / 副卡组 %3").arg(next.zones[0].size()).arg(next.zones[1].size()).arg(next.zones[2].size()));}
    emit changed();return true;
}
bool DuelSession::createRoom(const QString& address,int port,const QString& nickname,const QString& roomName,const QString& password,const QVariantMap& settings) {
    if(active_)return false;
    try {
        const int mode=settings.value("mode",0).toInt(),rule=settings.value("rule",4).toInt();
        const int lp=settings.value("lp",mode==2?16000:8000).toInt(),hand=settings.value("hand",5).toInt(),draw=settings.value("draw",1).toInt(),time=settings.value("time",180).toInt();
        if(mode<0 || mode>2 || rule<0 || rule>5 || lp<1 || hand<0 || hand>60 || draw<0 || draw>60 || time<0 || time>65535)throw Error("建房参数超出范围");
        QByteArray data;wire::u32(data,settings.value("banlist",0).toUInt());wire::u8(data,rule);wire::u8(data,mode);wire::u8(data,5);
        wire::u8(data,settings.value("noCheck",false).toBool());wire::u8(data,settings.value("noShuffle",false).toBool());data.append(3,'\0');
        wire::u32(data,lp);wire::u8(data,hand);wire::u8(data,draw);wire::u16(data,time);
        data+=wire::utf16(roomName,20);data+=wire::utf16(password,20);
        if(!join(address,port,nickname,password,false))return false;
        createPacket_=data;return true;
    } catch(const Error& e) {error_=QString::fromUtf8(e.what());emit changed();return false;}
}
void DuelSession::kickPlayer(int seat) {
    if(inLobby() && host_ && seat>=0 && seat<seatCount() && seat!=seat_ && !names_[seat].isEmpty())send(0x24,QByteArray(1,char(seat)));
}
QVariantList DuelSession::replays() const {
    QVariantList result;for(int i=0;i<replays_.size();++i)result.append(QVariantMap{{"index",i},{"id",replays_[i].id},{"title",replays_[i].title},{"defaultName",replays_[i].defaultName},{"saved",replays_[i].saved}});return result;
}
QString DuelSession::replayDefaultName(quint64 id) const {
    for(const auto& entry:replays_)if(entry.id==id)return entry.defaultName;
    return {};
}
int DuelSession::unsavedReplayCount() const {
    return int(std::count_if(replays_.cbegin(),replays_.cend(),[](const ReplayEntry& entry){return !entry.saved;}));
}
bool DuelSession::saveReplay(int index,const QUrl& url) {
    if(index<0 || index>=replays_.size() || !url.isLocalFile())return false;
    if(!writeNewReplay(url,replays_[index].bytes)) {
        error_=QStringLiteral("未能保存录像，请检查文件名和录像目录。");emit changed();return false;
    }
    replays_[index].saved=true;error_.clear();log(QStringLiteral("录像已保存"));emit replaySaved(url);emit changed();return true;
}
bool DuelSession::saveReplayById(quint64 id,const QUrl& url) {
    for(int i=0;i<replays_.size();++i)if(replays_[i].id==id)return saveReplay(i,url);
    // 保存窗口打开期间列表可能淘汰旧记录，不能用旧行号保存另一局。
    error_=QStringLiteral("这份录像已不在列表中，请重新选择。");emit changed();return false;
}
void DuelSession::appendChat(const QVariant& entry) {
    const auto row=entry.toMap();
    chatEntries_.append(entry);
    chatMessages_.append(QStringLiteral("%1：%2").arg(row["author"].toString(),row["text"].toString()));
    if(chatEntries_.size()>100) {
        chatEntries_.removeFirst();
        chatMessages_.removeFirst();
        ++chatOffset_;
    }
}
void DuelSession::handle(quint8 op,const QByteArray& body,QVariantList* landingCues) {
    if(op==0x16)clearWatch();
    else if(op==7 || op==8)clearWatch(true);
    Reader r(body);
    switch(op) {
    case 0x12: {
        r.u32(); r.u8(); roomMode_=r.u8(); r.skip(12); timeLimit_=r.u16();r.end();
        timeLeft_[0]=timeLeft_[1]=timeLimit_;timePlayer_=-1;
        if(roomMode_>2) throw Error("不支持的房间模式");
        roomInfo_=body;
        watch_.joined.start();
        joined_=true; timeout_.stop(); status_=QStringLiteral("已加入房间");
        if(wantObserver_) send(0x21);
        if(arenaSpectator())emit stateChanged();
        break;
    }
    case 0x13: {
        int type=r.u8(); r.end();
        if(arenaDuel_ && wantObserver_ && (type&15)<2)throw Error("该对局无法观战");
        if(seat_!=(type&15)) {
            if((type&15)<seatCount())clearWatch();
            seat_=type&15;
            ready_=readyPending_=deckSent_=false;
            error_.clear();
        }
        host_=(type&0xf0)!=0;
        seatAssigned_=true;
        emit lobbyEligibilityChanged();
        if(tagSeatTarget()>=0) {
            seatChangeTimer_.stop();
            if(seat_!=targetSeat_) {
                if(!names_[targetSeat_].isEmpty())error_=QStringLiteral("座位已被占用。");
                else if(observer() || (visitedSeats_ & (1<<seat_)))error_=QStringLiteral("无法换到该座位。");
                else {
                    visitedSeats_|=1<<seat_;
                    requestNextSeat();
                }
            }
        }
        break;
    }
    case 0x20: {auto n=wire::text(r.take(40)); int seat=r.u8(); r.end(); if(seat>=4) throw Error("房间座位无效"); names_[seat]=n;emit soundRequested("playerenter");break;}
    case 0x21: {
        int value=r.u8(); r.end(); int seat=value>>4,change=value&15;
        if(seat>=4) throw Error("房间座位无效");
        if(change==9||change==10) {
            readiness_[seat]=change==9;
            if(seat==seat_) {ready_=change==9;readyPending_=false;}
        } else if(change==8||change==11) {
            // 单打房间转为观战只广播 PLAYERCHANGE_OBSERVE，下一次人数广播再以服务器为准。
            if(change==8) {
                ++watchers_;
                // 本人座位确认可能稍后才到，先撤销玩家权限，避免在两包之间仍可操作。
                if(seat==seat_ && inLobby() && !tagDuel()) {
                    seat_=7;
                    ready_=readyPending_=deckSent_=false;
                    error_.clear();
                }
            }
            names_[seat].clear(); readiness_[seat]=false;
        } else if(change<4) {names_[change]=names_[seat]; names_[seat].clear(); readiness_[change]=readiness_[seat]=false;}
        emit lobbyEligibilityChanged();
        break;
    }
    case 0x23: {
        r.end();
        if(!tagDuel())throw Error("房间消息与对战模式不符");
        chatNotice_=votedSurrender_?QStringLiteral("已提出投降，等待队友确认"):QStringLiteral("队友提出投降，本回合内双方同意后生效");
        emit chatNoticeReceived(chatNotice_);
        clearReplyWait();
        break;
    }
    case 0x22: watchers_=r.u16(); r.end(); break;
    case 0x15: r.end(); seatChangeTimer_.stop(); openingDeckCounts_.clear(); if(siding_ && sideSubmitted_)deck_=pendingDeck_;siding_=sideSubmitted_=false; inDuel_=true; ready_=false; resultPending_=duelEnded_=false; error_.clear(); status_=observer()?QStringLiteral("正在观战"):QStringLiteral("对战进行中"); clearRequest(); break;
    case 0x16:
        r.end();
        if(arenaSpectator() && !gameNumber_ && state_.winner<0) {
            // 已进房，第一帧到达前房间就结束了，没收到可供结算的小局。
            emit watchStopped(true);
            leave();
            return;
        }
        if(inDuel_ && state_.winner<0)resultPending_=true;
        duelEnded_=true;inDuel_=false;timePlayer_=-1;clockTimer_.stop();status_=QStringLiteral("对局已结束");clearRequest();
        if(state_.winner>=0 && !resultPending_){leave();return;}
        break;
    case 0x18: {int player=r.u8();r.u8();const int remaining=r.u16();r.end();
        if(player>1)throw Error("计时玩家编号无效");
        const bool ownTeam=tagDuel() && livePlayer() && player==(roomTeam()^(chatSeatSwap_>>1));
        const bool waiting=std::exchange(tagWaitingForClock_,false);
        // srvpro 在开局前或无计时房向每席依次发送双方的零秒心跳。每人只回本队一次。
        if(tagDuel() && !remaining && (!timeLimit_ || tagClockSeat_<0)) {
            if(ownTeam)send(0x15);
            return;
        }
        timePlayer_=player;timeLeft_[player]=remaining;clockTimer_.start();
        if(ownClockRunning()) {
            // 不推迟确认，不重排规则消息。在本次收包末尾继续处理已入队的场面和询问。
            presentationTimer_.stop();
            waitingForLanding_=false;
            send(0x15);
        } else if(ownTeam && waiting) {
            // 队友操作时也要确认自己的连接，保留候场动画和队友的操作权。
            send(0x15);
        }
        if(watch_.clock.isValid()) {
            recordWatch({});
            watch_.clockMask|=1<<player;
            if(watch_.syncing && watch_.snapshot && watch_.clockMask==3)finishWatchSync();
        }
        break;}
    case 0x19: {
        const int player=r.u16();
        auto text=wire::text(r.take(r.left()));
        // srvpro 先处理 /tip，再检查聊天限制。第二条回执不能消耗下一次请求。
        if(std::exchange(afterAutoTip_,false) && isChatRestriction(player,text))return;
        // srvpro 开启 display_watchers 时用 9 号发送“昵称: 正文”。
        // 7 号只有匿名正文，不能用相同的分隔符猜发言人。
        QString watcher;
        if(player==9) {
            const auto split=text.indexOf(QStringLiteral(": "));
            if(split>0 && split<20 && split+2<text.size()) {
                const auto name=text.left(split);
                static const QRegularExpression invalidName(QStringLiteral(R"([:$\p{Cc}\[\]])"));
                if(name==name.trimmed() && !name.contains(invalidName)) {
                    watcher=name;
                    text.remove(0,split+2);
                }
            }
        }
        if(player>=8 && watcher.isEmpty()) {
            // srvpro 会向全房广播预警，正文里只有昵称，没有座次。不能拿它抵消待回的 /tip。
            static const QRegularExpression warning(QStringLiteral(
                "^\\[Server\\]: (.+) 已经很久没有操作了，若继续挂机，将于([1-9][0-9]?)秒后被请出房间$"));
            const auto match=player==11 ? warning.match(text) : QRegularExpressionMatch{};
            if(match.hasMatch() && canWarnInactivity() && match.captured(1)==names_[seat_]
                && names_[seat_]!=names_[seat_ ^ 1]) {
                setInactivityWarning(match.captured(2).toInt());
            } else {
                // 前缀只用于识别支持探测的房间。其余系统消息按发送顺序匹配一次。
                if(!serverTips_ && player==8 && (text.startsWith("Tip:",Qt::CaseInsensitive)
                    || text.startsWith(QStringLiteral("Tip："),Qt::CaseInsensitive)))enableServerTips();
                if(!match.hasMatch() && !pendingTips_.isEmpty() && pendingTips_.takeFirst()) {
                    afterAutoTip_=player==8;
                    return;
                }
                chatNotice_=text;
                emit chatNoticeReceived(text);
            }
            emit soundRequested("chatmessage");
            break;
        }
        // 保留参战者原有七项格式。观战消息固定用 7 号，追加公开昵称（空串为匿名）。
        // 旧客户端会跳过八项记录，不会误当成参战者。
        const bool spectator=player>=4;
        if((player<seatCount() || spectator) && chatClock_.isValid() && !text.isEmpty() && text.size()<=255) {
            const auto& a=chatAnchor_;
            QJsonArray line{a.turn,a.phase,a.kind,a.ordinal,spectator?7:player,chatClock_.elapsed(),text};
            if(spectator)line.append(watcher);
            const int bytes=int(QJsonDocument(line).toJson(QJsonDocument::Compact).size()+1);
            if(chatBytes_+bytes<1024*1024){replayRounds_.last().chat.append(line);chatBytes_+=bytes;}
        }
        // 昵称仍按房间座位保存，需还原先后攻交换。
        const int authorSeat=player<seatCount() ? player^chatSeatSwap_ : player;
        const auto author=authorSeat<4&&!names_[authorSeat].isEmpty()?names_[authorSeat]
            :watcher.isEmpty()?QStringLiteral("观战者"):watcher;
        const bool isPlayer=authorSeat<4;
        const bool own=isPlayer && (tagDuel()?authorSeat/2:authorSeat)==roomTeam();
        const auto side=isPlayer?(own?QStringLiteral("own"):QStringLiteral("opponent"))
            :QStringLiteral("observer");
        const auto role=isPlayer?(observer()?QStringLiteral("玩家 %1").arg(authorSeat+1)
            :own?(authorSeat==seat_?QStringLiteral("我方"):QStringLiteral("队友")):QStringLiteral("对方"))
            :QStringLiteral("观战");
        // 保留发送者身份，不从昵称或正文反推；同名玩家也能正确区分。
        QVariantMap entry{{"author",author},{"text",text},{"side",side},{"role",role},
            {"self",isPlayer&&!observer()&&authorSeat==seat_},{"seat",authorSeat}};
        if(!watcher.isEmpty())entry["observerAccount"]=watcher;
        // 原始发言的座位与录像锚点在收包时确定，只有观战展示等到对应画面。
        if(watch_.clock.isValid() && chatClock_.isValid()) {
            recordWatchChat(entry);
            if(watch_.clock.isValid()) {
                showWatchChat();
                break;
            }
        }
        appendChat(entry);
        if(!skipWatchPresentation())emit soundRequested("chatmessage");
        break;
    }
    case 0x02: {
        int kind=r.u8(); r.skip(7); r.end();
        if(kind==4) {fail(QStringLiteral("客户端版本与房间不兼容，请更新后重试。"));return;}
        if(kind==1) {fail(QStringLiteral("未能加入房间，请检查房间信息。"));return;}
        if(kind==3) {sideSubmitted_=false;error_=QStringLiteral("请检查换备的卡片和各区张数后重新提交。");}
        else if(kind==2)error_=QStringLiteral("请检查卡组是否符合房间规则。");
        else error_=QStringLiteral("操作未成功，请重试。");
        ready_=readyPending_=false;
        if(!observer())readiness_[seat_]=false;
        break;
    }
    case 3: case 4: {
        r.end(); clearRequest(); responseOpcode_=op; requestMessage_=0;
        QVariantList options;
        if(op==3) for(int i=1;i<=3;++i) options.append(option(QStringList{QStringLiteral("剪刀"),QStringLiteral("石头"),QStringLiteral("布")}[i-1],QByteArray(1,char(i))));
        else {options.append(option(QStringLiteral("先攻"),QByteArray(1,1)));options.append(option(QStringLiteral("后攻"),QByteArray(1,0)));}
        publishRequest(op==3?QStringLiteral("选择猜拳"):QStringLiteral("选择先后攻"),options,1,1,false,op==3?"rps":"turnOrder"); break;
    }
    case 1: {
        if(body.isEmpty()) throw Error("决斗消息为空");
        const int msg=quint8(body[0]);
        if(practiceMode_ && body.startsWith(wire::restrictionHeader)) {
            state_.applyCached(body);emit changed();return;
        }
        // 超先行服在新回合与换人之间提前刷新新队员的手牌。旧手牌的数量和实例都不能沿用，
        // 即使张数相同也等 MSG_TAG_SWAP 提供完整手牌，再正常接收后续查询。
        if(tagSwapPending_ && msg==6 && body.size()>=3 && quint8(body[1])==state_.turnPlayer && body[2]==2)
            return;
        if(msg!=2 && msg!=3 && msg!=6 && msg!=7 && msg!=18 && handPlacement_.zone>=0)handPlacement_={};
        if(msg==1) { nextSynchro_={};summonDraft_={};if(lastPrompt_.isEmpty()) throw Error("无法恢复服务器重试请求"); prompt(lastPrompt_); log(QStringLiteral("服务器拒绝了上次响应，请重新选择")); }
        else if(!prompt(body)) {
            const auto before=state_;
            state_.cardType=cardType;state_.restrictionLookup=restrictionLookup;
            try {state_.apply(body);} catch(const Error& e) {throw Error(QString("决斗消息 %1：%2").arg(msg).arg(QString::fromUtf8(e.what())).toUtf8().constData());}
            if(msg==4) {
                // 观战席换备后没有单独的 STOC_DUEL_START。
                if(observer() && !inDuel_) {
                    inDuel_=true;
                    status_=QStringLiteral("正在观战");
                }
                openingDeckCounts_.clear();
                // 先后攻可能互换，合并时必须用上一局自己的视角。
                if(gameNumber_>0)
                    earlierOpponentCards_=distinctCards(before.publicCodes[before.perspectivePlayer^1]+earlierOpponentCards_);
                else earlierOpponentCards_.clear();
                ++gameNumber_;
                if(observer() && joined_)journal_={};
                // G2 起先后攻可能互换。首个计时包到来前不能显示上局同一座次的剩余时间。
                clockTimer_.stop();timePlayer_=-1;
                timeLeft_[0]=timeLeft_[1]=timeLimit_;
                resultPending_=duelEnded_=false;
                state_.rememberOpponentHand=!observer() && !practiceMode_;
                state_.setHandInference(handMemory_);
            }
            if(tagDuel() && msg==40) {
                votedSurrender_=false;
                tagSwapPending_=state_.turn>1;
            } else if(msg==4 || msg==5 || msg==41 || msg==161 || msg==162)tagSwapPending_=false;
            if(msg==161)lastPrompt_.clear();
            if(msg==3)waiting_=true;else if(msg==4 || msg==5)waiting_=false;
            if(msg==5 && before.winner<0) {
                timePlayer_=-1;clockTimer_.stop();
                const int winner=state_.info().value("winner").toInt();
                if(winner<2 && winner>=0)++matchWins_[winner];else ++matchDraws_;
                if(!practiceMode_) {resultPending_=true;clearRequest();}
            }
            updateEvent(body,&before);
            if(observer() && joined_ && !practiceMode_ && !replayMode_) {
                if(msg==4)watch_.clock.start();
                if(watch_.clock.isValid())recordWatch(body);
                if(msg==5)clearWatch(true);
                if(skipWatchPresentation())return;
            }
            // 只合并队列内相邻的场面通知，不跨收包等待，也不越过操作请求。
            int next=0;
            if(landingCues && !pendingPresentation_.isEmpty()) {
                const auto& packet=pendingPresentation_.constFirst();
                if(packet.first==1 && !packet.second.isEmpty())next=quint8(packet.second[0]);
            }
            if((msg==6 || msg==7) && (next==6 || next==7 || next==60 || next==62 || next==64))return;
            if(msg==63 && next==32)return;
            // HINT_SELECTMSG 只提供下一条询问的提示，不改变牌桌。
            if(msg==2 && body[1]==3)return;
            playMessageSound(body);
            auto events=visualEvents(body,before);
            // 最后一张特召的原地光效随成功消息一起显示。公开卡图和翻牌回收仍单独播放。
            if(landingCues && msg==62 && next==63 && events.size()==1 && events.first().toMap()["kind"]=="localCue") {
                *landingCues=std::move(events);
                return;
            }
            if(msg==73 && next==74 && events.isEmpty())return;
            emit stateChanged();
            if(landingCues && !landingCues->isEmpty()) {
                events=*landingCues+events;
                landingCues->clear();
            }
            int duration=0;
            bool moving=msg==50;
            for(const auto& value:std::as_const(events)) {
                const auto event=value.toMap();emit animationRequested(event);
                // 练习和观战等界面交帧时，抽卡、换位和取对象也按实体移动处理。
                const auto kind=event.value("kind").toString();
                if(kind=="move" || kind=="position" || kind=="shuffle" || kind=="shuffleHand"
                    || kind=="shuffleSet" || kind=="target")
                    moving=true;
                // 同组动作同时起算，单独指定的放行时间优先于完整展示时长。
                const int hold=event.value("hold",event.value("duration")).toInt();
                duration=qMax(duration,hold+event.value("delay").toInt());
            }
            // 翻牌由界面从翻正帧开始计时，允许同批选卡立即接手。无界面时保留消息时长。
            if(presentationEnabled_ && duration>0 && !(msg==30 && tableDisplay_=="deck"))
                startPresentationTimer(livePlayer()?liveWait(body,duration):duration,moving);
            Reader notice(body);notice.u8();
            if(msg==2) {
                const int type=notice.u8();notice.u8();const auto value=notice.u32();
                if(type==2)publishNotice(desc(value));
            } else if(msg==31) {
                notice.u8();const bool skip=notice.u8()!=0;const int count=notice.u8();QVariantList cards;
                bool needsPanel=false;
                for(int i=0;i<count;++i) {
                    const auto code=notice.u32();notice.u8();const int l=notice.u8();notice.u8();
                    cards.append(QVariantMap{{"code",code&0x7fffffff},{"known",true}});
                    if(!(l&14))needsPanel=true;
                }
                if(!skip && needsPanel)publishNotice(QStringLiteral("确认公开卡片"),cards);
            }
        }
        break;
    }
    case 7:
        r.end();inDuel_=ready_=false;timePlayer_=-1;clockTimer_.stop();clearRequest();lastPrompt_.clear();
        siding_=true;sideSubmitted_=false;error_.clear();status_=QStringLiteral("请进行换备");
        // 先保留结算时的牌桌，确认之后再打开换备界面。
        emit stateChanged();if(!resultPending_)emit sideStarted();break;
    case 8:
        r.end();inDuel_=false;timePlayer_=-1;clockTimer_.stop();clearRequest();lastPrompt_.clear();
        status_=QStringLiteral("等待双方换备");emit stateChanged();break;
    case 0x17: {
        if(body.size()<32) {log(QStringLiteral("收到的录像不完整，未加入保存列表。"));break;}
        const auto magic=r.u32();if(magic!=0x31707279u && magic!=0x32707279u) {log(QStringLiteral("收到的录像格式无法识别，未加入保存列表。"));break;}
        const auto receipt=QCryptographicHash::hash(body,QCryptographicHash::Sha256);
        if(replayReceipts_.contains(receipt))break;
        auto round=takeReplayRound(body);
        if(round.started && qFromLittleEndian<quint32>(body.constData()+20) && replayReceipts_.size()<100)
            replayReceipts_.insert(receipt);
        ++receivedReplays_;
        const int number=round.number?round.number:receivedReplays_;
        const bool match=roomMode_==1;
        if(round.room.isEmpty())round.room=replayRoom();
        if(!round.room.isEmpty()) {
            round.room["game"]=number;
            if(round.started)round.room["started"]=round.started;
        }
        const auto replay=attachReplayEvents(
            attachReplayChat(body,round.chat,match?ReplayGame{replayMatch_,number}:ReplayGame{},round.room),
            round.events);
        r.skip(16);
        const auto timestamp=r.u32();
        const auto started=timestamp?QDateTime::fromSecsSinceEpoch(timestamp)
            :round.started?QDateTime::fromSecsSinceEpoch(round.started):QDateTime::currentDateTime();
        auto title=QStringLiteral("%1 · G%2 · %3 / %4").arg(started.toString("MM-dd HH:mm:ss")).arg(number).arg(names_[0],names_[1]);
        if(tagDuel())title=QStringLiteral("%1 · 双打 · %2、%3 / %4、%5")
            .arg(started.toString("MM-dd HH:mm:ss"),names_[0],names_[1],names_[2],names_[3]);
        if(round.room.value("spectator").toBool())title.prepend(QStringLiteral("观战 · "));
        const auto filename=match?started.toString("yyyy-MM-dd HH-mm-ss")+QStringLiteral(" G%1").arg(number):QString();
        replays_.append({replay,title,false,nextReplayId_++,filename});
        // 逐局冻结录像和聊天，换备、离房和重连均不覆盖已收到的各局录像。
        if(replays_.size()>100)replays_.removeFirst();
        emit replayReceived(replays_.last().id);
        if(!replays_.last().saved)log(QStringLiteral("本局录像已收到，可在录像列表保存。"));
        break;
    }
    case 5: {
        const int a=r.u8(),b=r.u8();r.end();const QStringList hands={"?",QStringLiteral("剪刀"),QStringLiteral("石头"),QStringLiteral("布")};
        if(a<1 || a>3 || b<1 || b>3)throw Error("猜拳结果无效");
        const QString text=QStringLiteral("猜拳：%1 / %2").arg(hands[a],hands[b]);log(text);
        // 开局猜拳和下一次操作同时展示，不能让结果动画阻塞重猜、先后攻或开局包。
        emit animationRequested({{"kind","openingRps"},{"own",a},{"opponent",b}});
        break;
    }
    case 0x30: finishWatchSync();break;
    case 6: case 0x11: case 0x14: break;
    case 9: { // STOC_DECK_COUNT 已按收件人排成我方、对方，和先后攻无关。
        QVariantList counts;
        for(int side=0;side<2;++side) {
            const int main=r.u16(),extra=r.u16(),reserve=r.u16();
            counts.append(QVariantMap{{"main",main},{"extra",extra},{"side",reserve}});
        }
        r.end();
        openingDeckCounts_=counts;
        break;
    }
    default: throw Error("收到未知服务器消息，连接已停止");
    }
    emit changed();
}
void DuelSession::playMessageSound(const QByteArray& message) {
    Reader r(message);const int msg=r.u8();QString sound;
    static const QMap<int,QString> names={{30,"reveal"},{31,"reveal"},{42,"reveal"},{32,"shuffle"},{33,"shuffle"},{36,"shuffle"},{39,"shuffle"},
        {40,"nextturn"},{41,"phase"},{54,"set"},{60,"summon"},{62,"specialsummon"},{64,"flip"},{70,"activate"},{75,"negate"},{76,"negate"},
        {81,"diceroll"},{90,"draw"},{91,"damage"},{92,"gainlp"},{93,"equip"},{100,"damage"},{101,"addcounter"},{102,"removecounter"},{130,"coinflip"},{131,"diceroll"}};
    sound=names.value(msg);
    if(msg==62) sound=state_.specialSound;
    else if(msg==71 && r.u8()>1)sound="chain";
    else if(msg==72)sound="resolve";
    else if(msg==83)sound="target";
    else if(msg==100)sound="pay";
    else if(msg==50) {r.u32();r.u8();const int source=r.u8();r.skip(3);const int destination=r.u8();r.skip(2);const auto reason=r.u32();
        if(source!=destination) {if(destination==32)sound="banished";else if(reason&1)sound="destroyed";}}
    else if(msg==53) {r.u32();r.skip(3);const int old=r.u8(),next=r.u8();if((old&10)&&(next&5))sound="flip";}
    else if(msg==111) {r.skip(14);sound=r.u8()?"attack":"directattack";}
    if(!sound.isEmpty())emit soundRequested(sound);
}
QString DuelSession::name(quint32 code) const {return cardName?cardName(code):QString::number(code);}
void DuelSession::publishNotice(const QString& title,const QVariantList& cards) {
    clearRequest();requestMessage_=cards.isEmpty()?2:31;responseOpcode_=1;
    const bool autoDismiss=observer() && !practiceMode_ && !replayMode_ && !cards.isEmpty();
    const int noticeSerial=serial_;
    publishRequest(title,{option(QStringLiteral("确定"),{})},1,1,false,"single",
        {{"localOnly",true},{"revealedCards",cards},{"autoDismiss",autoDismiss}});
    // 只在实时观战中展示片刻。回看、离房或新一局会使旧序号失效，不能确认后来的请求。
    if(autoDismiss)QTimer::singleShot(1500,this,[this,noticeSerial] {
        if(serial_==noticeSerial && request_.value("autoDismiss").toBool())answer(noticeSerial,{0});
    });
}
QString DuelSession::desc(quint32 code) const {
    const auto text=description?description(code):QString();
    return text.isEmpty()?QStringLiteral("描述未收录"):text;
}
QVariantMap DuelSession::deckReturnEvent(const DuelState& before) const {
    const int span=qMin(360,40*(int(revealedDeckCards_.size())-1));
    const bool flip=std::any_of(revealedDeckCards_.cbegin(),revealedDeckCards_.cend(),[&](int id){
        const auto card=before.card(id);
        return card["faceDown"].toBool() && card["known"].toBool();
    });
    QVariantMap event{{"kind","deckReturn"},{"duration",flip?490+span:260}};
    if(livePlayer())event["hold"]=0;
    return event;
}
QVariantList DuelSession::visualEvents(const QByteArray& message,const DuelState& before,const QList<int>& moved) {
    Reader r(message);const int msg=r.u8();QVariantList events;
    const bool interactive=quickAnimation && !replayMode_ && !observer();
    const auto collectDeck=[&] {
        if(returningDeckCards_ || revealedDeckCards_.isEmpty())return;
        returningDeckCards_=true;
        events.append(deckReturnEvent(before));
    };
    const bool shuffleRevealed=msg==32 && !revealedDeckCards_.isEmpty()
        && before.locationOf(*revealedDeckCards_.cbegin())["player"].toInt()==(quint8(message[1])^before.perspectivePlayer);
    if(msg==4 || msg==5 || msg==30 || shuffleRevealed || msg==35 || msg==37 || msg==40 || msg==41
        || msg==73 || msg==74 || msg==162) {
        if(msg==73 || msg==74 || shuffleRevealed)collectDeck();
        else if(!revealedDeckCards_.isEmpty() && !returningDeckCards_)events.append(QVariantMap{{"kind","deckClear"},{"duration",0}});
        revealedDeckCards_.clear();
    }
    const auto location=[this](int p,int l,int s,int pos) {
        QVariantMap result{{"player",p^state_.perspectivePlayer},{"location",l},{"sequence",s},{"position",(l&128)?0:pos}};
        if(l&128)result.insert("sub",pos);
        return result;
    };
    // 动画只使用已校验场面中的卡号；不直接把网络负载的卡号交给界面。
    const auto cardAt=[](const DuelState& state,int p,int l,int s,int pos) {
        return l?state.card(state.instanceAt(p,l,s,(l&0x80)?pos:0)):QVariantMap{};
    };
    const auto departure=[](QVariantMap& event,int from,int to,quint32 reason) {
        if((from!=4 && from!=8) || from==to)return;
        if(reason&1) event["departure"]="destroy";
        else if(reason&2) event["departure"]="release";
    };
    if(!moved.isEmpty()) {
        r.skip(12);const auto reason=r.u32();
        const int span=qMin(interactive?210:300,(interactive?30:36)*(int(moved.size())-1));
        for(int i=0;i<moved.size();++i) {
            const int id=moved[i];
            auto from=before.locationOf(id);
            const auto to=state_.locationOf(id);
            const int l=from.value("location").toInt();
            if(l!=4 && l!=8)
                from["count"]=before.zoneSize(from.value("player").toInt()^before.perspectivePlayer,l);
            QVariantMap event{{"kind","move"},{"from",from},{"to",to},{"fromCard",before.card(id)},
                {"card",state_.card(id)},{"duration",220},{"delay",int(i*span/(moved.size()-1))}};
            departure(event,l,to.value("location").toInt(),reason);
            events.append(event);
        }
    } else if(msg==50) {
        r.u32();int p=r.u8(),l=r.u8(),s=r.u8(),pos=r.u8();
        int np=r.u8(),nl=r.u8(),ns=r.u8(),npos=r.u8();const auto reason=r.u32();
        // 手动加牌没有来源区域。立即刷新手牌和空闲指令，避免出现动画期间仍可提交上一次的指令。
        if(practiceMode_ && !takeoverMode_ && !l && np==1 && nl==2 && !reason)return events;
        if(l || nl) {
            auto source=l?location(p,l,s,pos):location(np,nl,ns,npos);
            if(l==1 || l==2 || l==16 || l==32 || l==64)source["count"]=before.zoneSize(p,l);
            const bool samePile=p==np && l==nl && (l&0x71);
            // 排序先逐张刷新原位，再逐张挪到卡组底。只在第一条消息播一次回收。
            if(l==1 && samePile && revealedDeckCards_.contains(before.instanceAt(p,l,s))) {
                collectDeck();
                return events;
            }
            QVariantMap event{{"kind",!l?"appear":!nl?"disappear":samePile?"peek":"move"},{"from",source},{"to",nl?location(np,nl,ns,npos):source},
                {"duration",!l||!nl?333:220},{"card",nl?cardAt(state_,np,nl,ns,npos):cardAt(before,p,l,s,pos)},
                {"fromCard",l?cardAt(before,p,l,s,pos):cardAt(state_,np,nl,ns,npos)}};
            departure(event,l,nl,reason);
            // 效果从卡组里侧盖放时保持卡背朝上。是否公开由后续确认消息决定。
            if(before.chainCount && l==1 && nl==8 && (npos&10) && event["fromCard"].toMap()["faceDown"].toBool())
                event["style"]="deckSet";
            if(l==1 && nl==8 && (npos&5) && event["fromCard"].toMap()["faceDown"].toBool()
                && event["card"].toMap()["code"].toUInt()) {
                event["deckPlacement"]=true;
            }
            const bool hold=(nl&128) && (nl&127)!=4;
            // 录像把区域刷新合到移动这一步，落点的素材可能已被清空。不能创建无实例的常驻副本。
            if(hold && !event.value("card").toMap().value("instance").toInt())event["card"]=event.value("fromCard");
            const int instance=event.value("card").toMap().value("instance").toInt();
            if(hold) {
                if(!instance)return events;
                // 保留挂载时的宿主与叠放序号。确定目标格前只在原处显示，不飞去额外。
                event["hostInstance"]=state_.instanceAt(np,nl&127,ns);
                pendingOverlayMoves_[instance]=event;
                event["kind"]="overlayHold";event["to"]=source;event["duration"]=0;
            } else if(pendingOverlayMoves_.contains(instance)) {
                const auto pending=pendingOverlayMoves_.take(instance);
                event["from"]=pending.value("from");event["fromCard"]=pending.value("fromCard");
            }
            events.append(event);
            if(nl==4 && !pendingOverlayMoves_.isEmpty()) {
                const auto land=[&](const QVariantMap& pending,const QVariantMap& to,const QVariantMap& card) {
                    events.append(QVariantMap{{"kind","move"},{"from",pending.value("from")},{"to",to},
                        {"fromCard",pending.value("fromCard")},{"card",card},{"duration",167}});
                };
                auto materials=event.value("card").toMap().value("overlayCards").toList();
                for(auto& value:materials) {
                    const auto card=value.toMap();const int id=card.value("instance").toInt();
                    if(!pendingOverlayMoves_.contains(id))continue;
                    land(pendingOverlayMoves_.take(id),state_.locationOf(id),card);
                    value.clear();
                }
                // 选格期间刷新额外可能清空素材，直到落场后才用新实例补回。
                // 按同一宿主的原挂载序号收完剩余动画，不向真实场面补造素材。
                for(auto it=pendingOverlayMoves_.begin();it!=pendingOverlayMoves_.end();) {
                    if(it->value("hostInstance").toInt()!=instance) {++it;continue;}
                    const int sub=it->value("to").toMap().value("sub").toInt();
                    const auto original=it->value("card").toMap();
                    const auto restored=materials.value(sub).toMap();
                    // 已在入场前补回时，飞行期间隐藏新实例，起点仍用原实例。
                    const bool match=!restored.isEmpty() && restored.value("code")==original.value("code");
                    land(it.value(),location(np,nl|128,ns,sub),match?restored:original);
                    it=pendingOverlayMoves_.erase(it);
                }
                if(events.size()>1) {
                    event["delay"]=quickAnimation?167:220;
                    events[0]=event;
                }
            }
            // 移动超量怪兽时，素材必须从原叠放位置一起移动，不能提前跳到终点。
            if(l==4 && nl==4) {
                const auto host=cardAt(before,p,l,s,pos);
                for(const auto& value:host.value("overlayCards").toList()) {
                    const auto old=value.toMap();const int id=old.value("instance").toInt();
                    const auto to=state_.locationOf(id);if(to.isEmpty())continue;
                    events.append(QVariantMap{{"kind","move"},{"from",before.locationOf(id)},{"to",to},
                        {"duration",167},{"card",state_.card(id)},{"fromCard",old}});
                }
            }
        }
    } else if(msg==90) {
        const int p=r.u8(),count=r.u8();
        const int first=before.handSize(p),deckSize=before.zoneSize(p,1);
        for(int i=0;i<count;++i) {
            const int remaining=deckSize-i;
            auto from=location(p,1,remaining-1,8);
            from["count"]=remaining;
            auto top=cardAt(before,p,1,remaining-1,0);
            if(top.value("faceDown").toBool())top={{"code",0},{"known",false},{"instance",top.value("instance")}};
            const int delay=interactive ? (count>7?i*240/(count-1):i*36) : (count>8?i*300/(count-1):i*83/2);
            events.append(QVariantMap{{"kind","move"},{"duration",167},{"delay",delay},{"from",from},{"to",location(p,2,first+i,1)},
                {"card",cardAt(state_,p,2,first+i,0)},{"fromCard",top}});
        }
    } else if(msg==53) {
        r.u32();int p=r.u8(),l=r.u8(),s=r.u8(),pos=r.u8(),npos=r.u8();
        events.append(QVariantMap{{"kind","position"},{"duration",260},{"from",location(p,l,s,pos)},{"to",location(p,l,s,npos)},
            {"card",cardAt(state_,p,l,s,npos)},{"fromCard",cardAt(before,p,l,s,pos)}});
    } else if(msg==41) {
        // 新回合只更新状态。首个实际阶段携带回合信息，跳过抽卡时也不虚构阶段。
        // 视角随消息固化，避免动画先于界面属性刷新时读到上一回合。
        const auto info=state_.info();
        // 战斗内部步骤不播报，也不延迟响应。直接进入战斗步骤时仍播报一次。
        const int phase=state_.phase;
        if(phase==0x20 || phase==0x40 || phase==0x80 || (phase==0x10 && (before.phase & 0xf8)))return events;
        // 六个阶段共用完整时长。录像在播放时按倍速缩放一次。
        QVariantMap phaseEvent{{"kind","banner"},{"style","phase"},{"duration",400},
            {"phase",state_.phase},{"previousPhase",before.phase},{"text",info.value("phaseName")},
            {"turn",state_.turn},{"turnPlayer",info.value("turnPlayer")}};
        if(interactive)phaseEvent["tableTiming"]=true;
        events.append(phaseEvent);
    } else if(msg==110 || msg==111) {
        // 宣言后可能无效、回卷或更换对象。只按伤害计算帧中的双方位置演出碰撞。
        const int p=r.u8(),l=r.u8(),s=r.u8(),pos=r.u8();
        if(msg==111)r.skip(9); // 攻击力、防御力、战斗破坏标记
        const int tp=r.u8(),tl=r.u8(),ts=r.u8(),tpos=r.u8();
        events.append(QVariantMap{{"kind","attack"},{"collision",msg==111},{"duration",msg==111?360:interactive?220:240},{"from",location(p,l,s,pos)},
            {"attacker",state_.instanceAt(p,l,s,pos)},{"defender",tl?state_.instanceAt(tp,tl,ts,tpos):0},
            {"to",tl?location(tp,tl,ts,tpos):location(p^1,2,0,0)}});
    } else if(msg==35 || msg==55 || msg==36) {
        QSet<int> shuffled;
        if(msg==36) {
            r.u8();const int count=r.u8();
            for(int i=0;i<count;++i) {const int p=r.u8(),l=r.u8(),s=r.u8();r.u8();shuffled.insert(before.instanceAt(p,l,s));}
        }
        // 按实例追踪交换/洗切；素材随其所属怪兽一起移动。
        const auto scene=before.scene();
        for(auto it=scene.cbegin();it!=scene.cend();++it) for(const auto& value:it.value().toList()) {
            const auto old=value.toMap();const int id=old.value("instance").toInt();if(!id)continue;
            const auto from=before.locationOf(id),to=state_.locationOf(id);if(to.isEmpty())continue;
            if(from==to && msg!=36)continue;
            if(msg==36 && !shuffled.contains(id))continue;
            auto hidden=old;if(msg==36){hidden["code"]=0;hidden["known"]=false;}
            events.append(QVariantMap{{"kind",msg==36?"shuffleSet":"move"},{"from",from},{"to",to},
                {"fromCard",hidden},{"card",state_.card(id)},{"duration",msg==36?683:167}});
        }
    } else if(msg==32 || msg==33 || msg==39) {
        const int p=r.u8(),l=msg==32?1:msg==33?2:64;
        const int count=state_.zoneSize(p,l);
        if(msg==33 && (replayMode_ || p==state_.perspectivePlayer)) {
            // 洗手后同名卡可能重建实例。只用卡号配对画面位置，不改服务端顺序或实例关系。
            // 原位相同的卡不动，剩下的同名卡按原顺序各取一次；不推断未公开卡。
            if(before.handSize(p)!=count)return events;
            QList<QVariantMap> old,cards;
            QMap<quint32,QList<int>> sources;
            for(int i=0;i<count;++i) {
                old.append(cardAt(before,p,2,i,0));
                cards.append(cardAt(state_,p,2,i,0));
                const auto code=old.at(i).value("code").toUInt();
                if(code && code!=cards.at(i).value("code").toUInt())sources[code].append(i);
            }
            for(int i=0;i<count;++i) {
                const auto& card=cards.at(i);
                const auto code=card["code"].toUInt();
                if(!code || code==old.at(i).value("code").toUInt() || sources[code].isEmpty())continue;
                const int from=sources[code].takeFirst();
                events.append(QVariantMap{{"kind","move"},{"from",location(p,2,from,1)},{"to",location(p,2,i,1)},
                    {"fromCard",old[from]},{"card",card},{"duration",167}});
            }
            // 已知手牌换位也要走下方连续 move 的批次标记。
        } else {
            if(livePlayer() && l!=2) {
                int hidden=count;
                if(l==64)for(int i=0;i<count;++i)
                    if(!cardAt(state_,p,l,i,0).value("faceDown").toBool())--hidden;
                if(hidden<2)return events;
            }
            const int afterReturn=events.isEmpty()?0:events.first().toMap().value("duration").toInt();
            for(int i=0;i<count;++i) {
                const auto card=cardAt(state_,p,l,i,0);
                if(l==64 && !card.value("faceDown").toBool())continue;
                auto concealed=card;concealed["code"]=0;concealed["known"]=false;
                events.append(QVariantMap{{"kind",l==2?"shuffleHand":"shuffle"},{"from",location(p,l,i,l==2?1:8)},
                    {"to",location(p,l,i,l==2?1:8)},{"card",card},{"fromCard",concealed},{"duration",l==2?417:500},{"delay",afterReturn}});
                // 主卡组和额外整叠洗牌，只需向界面发一次动画。手牌仍逐张换位。
                if(l!=2)break;
            }
        }
    } else if(msg==37 || msg==38) {
        for(int p=0;p<2;++p) {
            const int count=state_.zoneSize(p,1);
            if(!count)continue;
            const auto card=cardAt(state_,p,1,count-1,0);const int id=card.value("instance").toInt();
            if(msg==38 && card.value("faceDown")==before.card(id).value("faceDown"))continue;
            const auto pos=state_.locationOf(id);
            events.append(QVariantMap{{"kind","position"},{"from",pos},{"to",pos},{"card",card},{"fromCard",before.card(id)},{"duration",msg==37?167:83}});
        }
    } else if(msg==4 || msg==5) {
        pendingOverlayMoves_.clear();
        const int winner=state_.info().value("winner").toInt();
        auto text=msg==4?QStringLiteral("决斗开始"):winner==2?QStringLiteral("平局"):winner==0?QStringLiteral("胜利"):QStringLiteral("败北");
        if(msg==5 && victoryReason) {const auto reason=victoryReason(state_.winReason);if(!reason.isEmpty())text+="\n"+reason;}
        QVariantMap banner{{"kind","banner"},{"duration",msg==4?667:1500},{"text",text},{"resetOverlays",true}};
        if(msg==5) {
            banner["style"]="result";
            banner["winner"]=winner;
            if(replayMode_ && state_.winner>=0 && state_.winner<2) {
                const int seat=state_.winner;
                if(tagDuel())banner["winnerName"]=seat?QStringLiteral("后攻队"):QStringLiteral("先攻队");
                else {
                    const auto name=names_[seat].simplified();
                    banner["winnerName"]=name.isEmpty() || name==names_[seat^1].simplified()
                        ? (seat?QStringLiteral("后攻"):QStringLiteral("先攻")) : name;
                }
            }
            // 实战和练习由结算框接管，只清除场上演出，不让隐藏横幅阻塞换备和整场结束包。
            if(!replayMode_)banner["duration"]=0;
        }
        // 联机开局由界面保护横幅，允许同时发牌。
        if(msg==4 && !practiceMode_ && !replayMode_ && !observer())banner["hold"]=0;
        events.append(banner);
    } else if(msg==60 || msg==62 || msg==64 || msg==70) {
        const auto code=r.u32();const int p=r.u8(),l=r.u8(),s=r.u8(),pos=r.u8();
        const auto card=cardAt(state_,p,l,s,pos);
        const auto style=msg==62?"special":msg==70?"activate":"summon";
        const bool visibleSource=card.value("instance").toInt() && card.value("known").toBool()
            && !card.value("faceDown").toBool() && !card.value("viewLocked").toBool()
            && (l==4 || l==8 || (msg==70 && (l==16 || l==32)));
        if(code && visibleSource) {
            // 召唤消息只保证卡片位置，不据此推测素材、召唤手续或卡组中的地位。
            events.append(QVariantMap{{"kind","localCue"},{"style",style},{"duration",msg==62?200:160},
                {"hold",0},{"from",location(p,l,s,pos)},{"card",card},
                {"number",msg==70?state_.chainCount:0}});
        } else if(code) {
            // 只有真正入链的展示才带环号，普通卡片提示不生成连锁轨迹。
            QVariantMap show{{"kind","showCard"},{"style",style},{"duration",500},{"card",card},
                {"number",msg==70?state_.chainCount:0}};
            if(msg==70 && l==2 && card.value("instance").toInt() && card.value("code").toUInt()==(code&0x7fffffff)) {
                // 大图淡出可和后续送墓、选卡同时进行，不提前处理任何规则消息。
                show["handActivation"]=true;
                show["from"]=state_.locationOf(card.value("instance").toInt());
                const bool own=p==state_.perspectivePlayer;
                // 双方手牌只统一大图时长，普通询问仍按各自的放行时间接续。
                show["duration"]=interactive?400:430;
                if(interactive && own) {
                    if(livePlayer())show["hold"]=140;
                } else show["hold"]=livePlayer()?(own?100:160):335;
            }
            events.append(show);
        }
        if(msg==64) events.append(QVariantMap{{"kind","position"},{"duration",260},{"from",before.locationOf(card.value("instance").toInt())},
            {"to",state_.locationOf(card.value("instance").toInt())},{"fromCard",before.card(card.value("instance").toInt())},{"card",card}});
    } else if(msg==75 || msg==76) {
        const int number=r.u8();
        for(const auto& value:before.info().value("chainLinks").toList()) {
            const auto link=value.toMap();if(link.value("number").toInt()!=number)continue;
            const int id=link.value("instance").toInt();
            events.append(QVariantMap{{"kind","localCue"},{"style","negate"},{"duration",interactive?240:160},{"hold",0},
                {"number",number},{"from",state_.locationOf(id)},{"card",state_.card(id)}});
        }
    } else if(msg==72) {
        const int number=r.u8();
        if(state_.chainCount>1 || drawSingleChain)events.append(QVariantMap{{"kind","chainSolve"},{"number",number},{"duration",interactive?110:125}});
    } else if(msg==81 || msg==83 || msg==101 || msg==102) {
        int count=1;if(msg==81) {r.u8();count=r.u8();}else if(msg==83)count=r.u8();else r.u16();
        int fieldReady=0,nextTarget=0;
        QHash<int,int> pileReady;
        for(int i=0;i<count;++i) {
            const int p=r.u8(),l=r.u8(),s=r.u8(),sub=(msg==81||msg==83)?r.u8():0;
            const auto card=cardAt(state_,p,l,s,sub),pos=state_.locationOf(card.value("instance").toInt());
            int duration=msg==101||msg==102?667:500,delay=msg==83?i*500:0;
            const bool tableTarget=msg==83 && interactive && (l==4 || l==8 || l==16 || l==32);
            const bool slide=tableTarget && (l==16 || l==32);
            if(msg==83 && interactive) {
                // 同一个效果只用一条时间线，跨牌堆也要等上一张完全收回。
                delay=nextTarget;
                duration=tableTarget?(slide?560:400):150;
                nextTarget+=duration;
            } else if(msg==83 && quickAnimation) {
                delay=qMin(120,i*30);
                if(l==4 || l==8) {
                    delay=qMax(delay,fieldReady);
                    fieldReady=delay+duration;
                } else if(l==16 || l==32) {
                    // 录像与观战沿用逐张横移。
                    duration=200;
                    const int pile=(p<<8)|l;
                    delay=qMax(delay,pileReady.value(pile));
                    pileReady[pile]=delay+duration;
                } else duration=150;
            }
            QVariantMap hint{{"kind",msg==83?"target":"highlight"},{"from",pos},{"to",pos},{"card",card},{"fromCard",card},
                {"duration",duration},{"delay",delay}};
            if(msg==81)hint["randomSelection"]=true;
            if(tableTarget)hint["tableTarget"]=true;
            if(slide)hint["travel"]=80;
            if(msg==83 && livePlayer())hint["hold"]=tableTarget?120:l==2?60:duration-16;
            events.append(hint);
        }
    } else if(msg==133) {
        const int result=r.u8(),a=result&3,b=(result>>2)&3;
        QVariantMap resultEvent{{"kind","rps"},{"own",state_.perspectivePlayer?b:a},{"opponent",state_.perspectivePlayer?a:b},{"duration",1000}};
        // 平局不一定重猜。允许下一条出拳请求与当前碰拳并行，是否重猜仍由引擎决定。
        if(a==b && !observer() && !replayMode_)resultEvent["hold"]=0;
        events.append(resultEvent);
    } else if(msg==130 || msg==131) {
        const int player=r.u8(),count=r.u8();
        QVariantList dice;
        QStringList labels;
        for(int i=0;i<count;++i) {
            const int value=r.u8();
            if(msg==131 && value>=1 && value<=6)dice.append(value);
            labels.append(msg==131?QString::number(value):value?QStringLiteral("正面"):QStringLiteral("反面"));
        }
        // 标准骰子按消息顺序展示。扩展规则中的特殊点数仍按原值播报。
        if(msg==131 && count>0 && count<=5 && dice.size()==count) {
            events.append(QVariantMap{{"kind","dice"},{"player",player^state_.perspectivePlayer},
                {"values",dice},{"duration",interactive?780:quickAnimation?700:1050},{"settle",interactive?300:0}});
        } else {
            const auto title=msg==130?QStringLiteral("投掷硬币："):QStringLiteral("投掷骰子：");
            // 同一次投掷的结果按原顺序并排显示，下一次投掷由展示队列接续。
            events.append(QVariantMap{{"kind","banner"},{"duration",667},{"text",title+labels.join(" · ")}});
        }
    } else if(msg==91 || msg==92 || msg==94 || msg==100) {
        const int p=r.u8(),amount=r.i32();
        // 过量伤害仍显示本次伤害值，滚动终点以实际结算后的 LP 为准。直接设置 LP 时不显示增减。
        events.append(QVariantMap{{"kind",msg==94?"lifeSet":"life"},{"player",p^state_.perspectivePlayer},
            {"previousLP",before.lp[p]},{"nextLP",state_.lp[p]},{"delta",msg==94?0:msg==92?amount:-amount},
            {"duration",msg==94?167:667}});
    } else if(msg==2) {
        const int type=r.u8(),player=r.u8();const auto value=r.u32();
        if(type==5 || type==10) events.append(QVariantMap{{"kind","showCard"},{"style","activate"},{"duration",650},{"card",QVariantMap{{"code",value},{"known",true}}}});
        else if(type==11) {
            if(!state_.isImpermanenceHint(player,value))
                events.append(QVariantMap{{"kind","zones"},{"mask",player!=state_.perspectivePlayer?(value<<16)|(value>>16):value},{"duration",667}});
        }
        else if(replayMode_ || observer() || player!=state_.perspectivePlayer) {
            const auto label=selectionLabel(type,value);
            if(showSelection(label))events.append(QVariantMap{{"kind","banner"},{"duration",667},{"text",selectionMessage(label)}});
        }
    } else if(msg==30 || msg==42 || msg==31) {
        const int player=r.u8();if(msg==31)r.u8();const int count=r.u8();
        if(msg==30 && count>1) {
            const int side=player^state_.perspectivePlayer;
            const int deckSize=state_.zoneSize(player,1);
            QVariantList cards;
            int lastFlip=-1;
            returningDeckCards_=false;
            for(int i=0;i<count;++i) {
                const auto card=cardAt(state_,player,1,deckSize-1-i,0);
                revealedDeckCards_.insert(card.value("instance").toInt());
                if(card.value("faceDown").toBool() && card.value("known").toBool())lastFlip=i;
                cards.append(card);
            }
            // 先铺稳，再从左向右翻。卡组倒置时按每张牌的实际朝向判断。
            const int span=qMin(360,40*(count-1));
            const int open=lastFlip<0?240:300+180+qRound(double(lastFlip)*span/(count-1));
            const int readMs=interactive ? (count<=3?400:count<=5?500:600) : 650;
            return {QVariantMap{{"kind","deckReveal"},{"player",side},{"cards",cards},{"count",deckSize},
                {"span",span},{"open",open},{"readMs",interactive?readMs:0},
                {"duration",open+readMs}}};
        }
        int top=-1;
        if(msg==42) {
            top=state_.zoneSize(player,64)-1;
            while(top>=0 && !cardAt(state_,player,64,top,0).value("faceDown").toBool())--top;
        }
        for(int i=0;i<count;++i) {
            const auto code=r.u32();int p=r.u8(),l=r.u8(),s=r.u8();
            if(msg==30) {p=player;l=1;s=state_.zoneSize(p,1)-1-i;}
            else if(msg==42) {p=player;l=64;s=top-i;}
            if(!l || (msg==31 && !(l&14)))continue;
            const int id=state_.instanceAt(p,l,s);auto card=state_.card(id),from=before.card(id);
            if(!id)continue;
            // 发动卡已在中央展示。同名的另一张仍按不同实例展示，多张同时确认保留手牌行。
            const int source=msg==31 && l==2 && (code&0x7fffffff) ? before.declaringSource(p) : 0;
            if(source && source==id)continue;
            const bool knownOwnHand=l==2 && p==state_.perspectivePlayer && code && from.value("code").toUInt()==(code&0x7fffffff);
            if(source && count==1) {
                const auto hand=state_.locationOf(id);
                // 已知的我方手牌飞行更快，双方在中央的停留时间一致。
                const bool brief=knownOwnHand && !replayMode_ && !observer();
                // 只计算这张手牌在中央停稳的时间，飞入、收回和上一张发动卡另计。
                const int travel=brief?70:110;
                constexpr int dwell=400;
                const int duration=interactive?dwell+2*travel:(brief?320:680);
                events.append(QVariantMap{{"kind","reveal"},{"style","activationReveal"},{"duration",duration},{"brief",brief},
                    {"travel",interactive?travel:0},
                    {"from",hand},{"to",hand},{"fromCard",from},{"card",card}});
                continue;
            }
            // 我方已亮出的手牌不再翻回卡背。只点亮该实例，不延迟下一条操作。
            if(knownOwnHand) {
                events.append(QVariantMap{{"kind","localCue"},{"style","handShow"},{"duration",150},{"hold",0},
                    {"from",state_.locationOf(id)},{"card",card}});
                continue;
            }
            // 场上里侧卡临时翻开再盖回，起止都沿用实际场面的可见性。
            const bool fieldReveal=(l==4 || l==8) && from.value("faceDown").toBool() && (code&0x7fffffff);
            if(!fieldReveal) {
                card["code"]=code&0x7fffffff;card["known"]=true;card["faceDown"]=false;
                if(l==1 || l==64 || from.value("faceDown").toBool()) {from["known"]=false;from["code"]=0;}
            }
            const int duration=count>5?367:917;
            QVariantMap event{{"kind","reveal"},{"from",state_.locationOf(id)},{"to",state_.locationOf(id)},
                {"fromCard",from},{"card",card},{"duration",duration},{"delay",l==2?0:i*duration}};
            if(fieldReveal)event["style"]="fieldReveal";
            events.append(event);
        }
    } else if(msg==160) {
        const int p=r.u8(),l=r.u8(),s=r.u8();r.u8();const int type=r.u8();const auto value=r.u32();
        if(type==1 && value)events.append(QVariantMap{{"kind","showCard"},{"style","turnCounter"},{"duration",650},{"number",value},{"card",cardAt(state_,p,l,s,0)}});
    }
    // 手牌增减后，其余手牌也滑动到新位置，避免只有操作卡移动、其余卡瞬移。
    if(msg==50 || msg==90) for(int p=0;p<2;++p) {
        // 只为实际换位的卡生成展示数据，避免每次抽牌或移动都构造三份完整牌桌。
        const int old=before.handSize(p),now=state_.handSize(p);
        for(int i=0;i<old;++i) {
            const int id=before.instanceAt(p,2,i);
            if(old==now && state_.instanceAt(p,2,i)==id)continue;
            const auto to=state_.locationOf(id);
            if(to.value("location").toInt()!=2 || to.value("player").toInt()!=(p^state_.perspectivePlayer))continue;
            auto from=location(p,2,i,1);from["count"]=old;
            events.append(QVariantMap{{"kind","move"},{"duration",interactive?105:msg==90?83:167},{"from",from},{"to",to},{"fromCard",before.card(id)},{"card",state_.card(id)}});
        }
    }
    // 刷新整场或洗切后失去宿主时，后续不再有能接走旧占位的移动。
    if(!pendingOverlayMoves_.isEmpty() && (msg==162 || msg==39 || msg==33 || msg==50)) {
        for(auto it=pendingOverlayMoves_.begin();it!=pendingOverlayMoves_.end();) {
            if(msg!=162 && !state_.locationOf(it->value("hostInstance").toInt()).isEmpty()) {++it;continue;}
            events.append(QVariantMap{{"kind","overlayClear"},{"instance",it.key()},{"duration",0}});
            it=pendingOverlayMoves_.erase(it);
        }
    }
    if(quickAnimation) for(auto& value:events) {
        auto event=value.toMap();const auto kind=event.value("kind").toString();
        if(kind=="banner" && !event.contains("style")) {
            const auto text=event.value("text").toString();
            if(interactive && (msg==4 || msg==2 || msg==130 || msg==131)) {
                // 入场 100、退场 180 另计。长选择留 600 毫秒，投币仍按整组计时。
                const int readMs=text.size()<=22 ? 400 : msg==2 ? 600 : msg==131 ? 1020 : 400;
                event["duration"]=100+readMs+180;
                event["resultKind"]=msg;
            } else event["duration"]=500;
        }
        // 公开卡面留出读牌时间。
        else if(kind=="showCard" && !event.value("handActivation").toBool()) {
            event["duration"]=interactive?650:qMin(500,event["duration"].toInt());
            if(livePlayer())event["hold"]=140;
        }
        // 跨区取放共用一个节奏。多张抽卡的错峰和手牌内部让位独立计算。
        else if(kind=="move" && msg==33 && interactive) {
            event["duration"]=145;
            if(livePlayer())event["hold"]=60;
        }
        else if(kind=="move" || kind=="position" || kind=="peek")event["duration"]=qMin(167,event["duration"].toInt());
        else if(kind=="shuffle") {
            event["duration"]=interactive?240:320;
            if(livePlayer())event["hold"]=0;
        }
        else if(kind=="shuffleHand") {
            event["duration"]=interactive?220:260;
            if(livePlayer())event["hold"]=80;
        }
        else if(kind=="shuffleSet")event["duration"]=interactive?260:300;
        else if(kind=="highlight")event["duration"]=interactive?220:200;
        else if(kind=="zones") {
            event["duration"]=interactive?360:200;
            if(livePlayer())event["hold"]=0;
        }
        else if(kind=="appear" || kind=="disappear")event["duration"]=qMin(interactive?180:200,event.value("duration").toInt());
        else if(kind=="reveal" && event.value("style")!="activationReveal") {
            // 同时公开的场上卡各在自己的格子翻开，不在下一道题后继续逐张排队。
            const int order=msg==31 && interactive ? 0
                : event.value("delay").toInt()/event.value("duration").toInt();
            const bool singleSet=event.value("style")=="fieldReveal" && events.size()==1;
            if(interactive) {
                // 保留原来的翻转速度，最后一张翻正后留出完整的读牌段。
                const int travel=singleSet?150:92;
                event["travel"]=travel;
                event["duration"]=2*travel+400;
            } else event["duration"]=singleSet?600:367;
            event["delay"]=order*event["duration"].toInt();
        }
        else if(kind=="life") {
            event["duration"]=interactive?240:383;
            if(interactive)event["lifeMessage"]=msg;
        }
        else if(kind=="lifeSet" && interactive) {
            event["duration"]=140;
            if(livePlayer())event["hold"]=0;
        }
        // 普通确认并行翻开。发动时额外展示的单张牌独占中央，正常播完才进入下一步。
        if(msg==31 && livePlayer() && kind=="reveal" && event.value("style")!="activationReveal")
            event["hold"]=qMin(350,event.value("duration").toInt());
        value=event;
    }
    if(!revealedDeckCards_.isEmpty() && (msg==50 || msg==90)) {
        for(const auto& value:events) {
            const auto event=value.toMap();
            if(event["from"].toMap()["location"]==1 && event["kind"]!="peek")
                revealedDeckCards_.remove(event["fromCard"].toMap()["instance"].toInt());
        }
    }
    // 同一条消息内连续的飞牌同步交给界面。保留每张牌原有的事件、起点与延迟。
    for(int i=1;i<events.size();++i) {
        if(events.at(i).toMap().value("kind")!="move")continue;
        auto previous=events.at(i-1).toMap();
        if(previous.value("kind")!="move")continue;
        previous["moreMoves"]=true;
        events[i-1]=previous;
    }
    return events;
}
QString DuelSession::selectionLabel(int type,quint32 value) const {
    switch(type) {
    case 4: return desc(value);
    case 6: case 7: return hintDescription?hintDescription(type,value):QString::number(value);
    case 8: return name(value);
    case 9: return QString::number(value);
    default: return {};
    }
}
void DuelSession::logSelection(int player,const QString& label,bool announcedNumber) {
    if(!showSelection(label))return;
    state_.recordChainChoice(player,label);
    const auto text=selectionMessage(label);
    log(text);
    journal_.recordSelection(player^state_.perspectivePlayer,text,announcedNumber);
    if(replayMode_ || takeoverMode_)otherReplayJournal_.recordSelection(player^state_.perspectivePlayer^1,text,announcedNumber);
}
void DuelSession::stopShadow() {
    shadowSync_.stop();
    shadowTimeout_.stop();
    shadowRequests_.clear();
    shadowFeed_={};
    shadowBusy_=false;
    if(auto* job=std::exchange(shadow_,nullptr)) {
        job->disconnect(this);
        // 终止是异步的。等待退出通知再释放，避免退房时在 GUI 线程析构运行中的进程。
        job->setParent(QCoreApplication::instance());
        connect(job,&QProcess::finished,job,&QObject::deleteLater);
        job->kill();
        if(job->state()==QProcess::NotRunning)job->deleteLater();
    }
}

void DuelSession::syncShadow() {
    if(!state_.started || state_.winner>=0 || !active_ || !joined_ || practiceMode_ || replayMode_ || probeRoot_.isEmpty() || !materialInfo)return;
    // 连锁处理中由每环结算负责推进，避免定时刷新重复计入同一次发动。
    if(state_.chainCount)return;
    enqueueShadow({{"op","refresh"},{"scene",state_.shadowSnapshot()},{"effects",journal_.lingeringEffects()}});
}

void DuelSession::enqueueShadow(QJsonObject input,std::shared_ptr<DuelJournal::DrawTrial> trial) {
    // 只合并未发出的普通刷新。即使没有抽卡，每个触发点也可能改变同一张卡的脚本状态。
    if(shadowRequests_.size()>int(shadowBusy_) && shadowRequests_.last().input["op"]=="refresh"
       && input.contains("scene"))shadowRequests_.removeLast();
    // 极端积压时保留待核对的抽卡，后续从完整场面恢复，不能跳过事件后沿用旧预测。
    if(shadowRequests_.size()>=64) {
        if(input["op"]=="refresh")return;
        for(int i=int(shadowRequests_.size())-1;i>=int(shadowBusy_);--i)
            if(!shadowRequests_[i].trial)shadowRequests_.removeAt(i);
        for(int i=int(shadowBusy_);i<shadowRequests_.size();++i)shadowRequests_[i].input["reset"]=true;
        input["reset"]=true;
        if(shadowRequests_.size()>=64) {stopShadow();return;}
    }
    shadowRequests_.append(ShadowRequest{std::move(input),std::move(trial)});
    pumpShadow();
}

void DuelSession::pumpShadow() {
    if(shadowBusy_ || shadowRequests_.isEmpty())return;
    if(!shadow_) {
        auto* job=shadow_=new QProcess(this);
#ifdef Q_OS_WIN
        job->setCreateProcessArgumentsModifier([](QProcess::CreateProcessArguments* args){args->flags|=CREATE_NO_WINDOW;});
#endif
        connect(job,&QProcess::errorOccurred,this,[this]{stopShadow();});
        connect(job,&QProcess::finished,this,[this]{stopShadow();});
        connect(job,&QProcess::readyReadStandardOutput,this,[this,job] {
            if(!job->canReadLine())return;
            const auto reply=QJsonDocument::fromJson(job->readLine()).object();
            if(!shadowBusy_ || shadowRequests_.isEmpty() || reply["seq"].toInt()!=shadowSequence_){stopShadow();return;}
            shadowTimeout_.stop();
            shadowBusy_=false;
            const auto trial=shadowRequests_.takeFirst().trial;
            if(reply["ready"].toBool()) {
                if(trial) {
                    trial->predictions=reply["draws"].toArray();
                    journal_.applyTrial(*trial);
                    if(journal_.takeChange())emit duelHistoryChanged();
                }
                emit shadowSynchronized(reply["cards"].toInt(),reply["unknown"].toInt(),bool(trial));
            }
            if(state_.winner>=0 && shadowRequests_.isEmpty())stopShadow();
            else pumpShadow();
        });
        job->start(engineProgram(),
            {"--data",probeRoot_,"--super-pre",probeSuperPre_,"--shadow-duel"});
        if(!shadow_)return;
    }
    auto input=shadowRequests_.constFirst().input;
    input["seq"]=++shadowSequence_;
    shadowBusy_=true;
    shadowTimeout_.start(2000);
    shadow_->write(QJsonDocument(input).toJson(QJsonDocument::Compact)+'\n');
}
void DuelSession::updateEvent(const QByteArray& message,const DuelState* before) {
    Reader r(message);const int msg=r.u8();
    if(msg==4 || (msg==5 && shadowRequests_.isEmpty()))stopShadow();
    if(msg==161 && tagDuel()) {
        const int side=quint8(message[1])^state_.perspectivePlayer;
        log(QStringLiteral("双打换人 · %1 上场").arg(names_[activeSeat(side)]));
    }
    const bool local=practiceMode_ || replayMode_;
    const auto source=local && msg==90?drawSources_.value(drawIndex_++):0u;
    const auto* scripts=!local && !tagDuel() && !probeRoot_.isEmpty() && materialInfo?&materialInfo:nullptr;
    if(replayMode_ || takeoverMode_)recordReplayEvent(message,source);
    else journal_.record(message,state_,gameNumber_,scripts,source);
    if(scripts && before && state_.started && state_.winner<0 && active_ && joined_) {
        auto input=shadowFeed_.checkpoint(message,state_,journal_);
        if(!input.isEmpty())enqueueShadow(std::move(input));
        if(msg==90) {
            const auto trial=journal_.pendingTrial();
            if(trial && trial->serials.size()==1)enqueueShadow(shadowFeed_.draw(*before,*trial),trial);
        }
    }
    if(msg==4 || msg==40) {eventText_.clear();selectionHint_=0;summoning_=false;}
    if(msg==2) {
        const int type=r.u8(),player=r.u8();const auto id=r.u32();
        if(type==1) eventText_=desc(id);
        else if(type==3) selectionHint_=id;
        else if(type==2) log(desc(id));
        else if(const auto label=selectionLabel(type,id);!label.isEmpty())logSelection(player,label,type==9);
    } else if(msg==53 || msg==54 || msg==55) eventText_=desc(1600+msg-53);
    else if(msg==60 || msg==62 || msg==64) {
        eventText_=formatQuestion(desc(1603+msg-60),{name(r.u32())});summoning_=true;
    } else if(msg==61 || msg==63 || msg==65) {
        eventText_=desc(1604+msg-61);summoning_=false;
    } else if(msg==70) {summoning_=false;chainCode_=r.u32();}
    else if(msg==71) eventText_=formatQuestion(desc(1609),{name(chainCode_)});
    else if(msg==74 || msg==41 || msg==5) {summoning_=false;eventText_.clear();}
    else if(msg==90 || msg==91 || msg==92) {
        const bool opponent=r.u8()!=state_.perspectivePlayer;
        const auto value=msg==90?r.u8():r.u32();
        eventText_=formatQuestion(desc((msg==90?1611:msg==91?1613:1615)+opponent),{QString::number(value)});
    } else if(msg==110) {
        QStringList names;
        for(int i=0;i<2;++i) {
            int p=r.u8(),l=r.u8(),s=r.u8();r.u8();
            names.append(l?name(state_.card(state_.instanceAt(p,l,s)).value("code").toUInt()):QString());
        }
        eventText_=formatQuestion(desc(names[1].isEmpty()?1620:1619),names);
    } else if(msg==112) eventText_=QStringLiteral("攻击被无效");
    else if(msg==120) {
        r.u32();const auto code=r.u32();
        log(QStringLiteral("%1 错过发动时点，无法发动效果").arg(name(code)));
    }
    else if(msg==130 || msg==131) {
        r.u8();const int count=r.u8();QStringList values;
        for(int i=0;i<count;++i){const int value=r.u8();values.append(msg==130?(value?QStringLiteral("正面"):QStringLiteral("反面")):QString::number(value));}
        log((msg==130?QStringLiteral("投掷硬币："):QStringLiteral("投掷骰子："))+values.join(" · "));
    }
    if(msg==40) log(QStringLiteral("G%1 · T%2").arg(gameNumber_).arg(state_.turn));
    // 记录协议已经公开的事件；抽卡只记录数量，不能从状态卡库补出对手手牌身份。
    if(msg==53 || msg==54 || msg==55 || msg==60 || msg==62 || msg==64 || msg==71
       || msg==90 || msg==91 || msg==92 || msg==110 || msg==112) {
        if(!eventText_.isEmpty() && eventText_!=QStringLiteral("描述未收录")) log(eventText_);
    }
}
void DuelSession::clearRequest() {cancelLiveProbe();nextSynchro_={};handPlacement_={};summonDraft_={};request_.clear();responses_.clear();++serial_;emit requestChanged();}
QVariantMap DuelSession::option(const QString& label,const QByteArray& response,quint32 code,quint32 descriptionId) {
    const int index=int(responses_.size());
    responses_.append(response); return {{"index",index},{"label",label},{"code",code & 0x7fffffff},
        {"description",descriptionId && description?description(descriptionId):QString()},{"descriptionId",descriptionId}};
}
QVariantMap DuelSession::located(QVariantMap item,int p,int l,int s,int sub) {
    item.insert("player",p);item.insert("relativePlayer",p^state_.perspectivePlayer);
    item.insert("location",l);item.insert("sequence",s);item.insert("sub",sub);
    item.insert("instance",state_.instanceAt(p,l,s,sub));
    // 候选列表也是服务器明确公开的身份，后续盖放移动可能不再重复发送卡号。
    // 翻开后 SELECT_CARD 的匿名卡组序号不是实际位置，不能把候选写进牌底。
    if(item.value("code").toUInt() && !(l==1 && requestMessage_==15 && !revealedDeckCards_.isEmpty()))
        state_.confirmIdentity(p,l,s,sub,item.value("code").toUInt());
    // 选卡消息的 0 卡号可表示沿用场面卡片，不应把已知墓地等候选重新显示成卡背。
    if(!item.value("code").toUInt()) {
        const auto known=state_.card(item.value("instance").toInt());
        const auto code=known.value("code").toUInt();
        if(code && !known.value("inferred").toBool() && !known.value("viewLocked").toBool()) {
            item.insert("code",code);
            auto label=item.value("label").toString();const auto unknown=name(0);
            if(label==QStringLiteral("未公开卡片") || label==unknown)label=name(code);
            else if(label.startsWith(unknown+QStringLiteral(" · ")))label=name(code)+label.mid(unknown.size());
            else if(label.endsWith(QStringLiteral(" · ")+unknown))label=label.left(label.size()-unknown.size())+name(code);
            item.insert("label",label);
        }
    }
    return item;
}
void DuelSession::publishRequest(QString title,QVariantList options,int min,int max,bool cancel,QString mode,const QVariantMap& details) {
    if(min<0||max<min||max>255||min>options.size()) throw Error("服务器选择范围无效");
    const bool material=(requestMessage_==15 || requestMessage_==23 || requestMessage_==26)
        && isMaterialHint(selectionHint_);
    const auto materialHint=selectionHint_;
    if(requestMessage_==18 || requestMessage_==24 || requestMessage_==14 || requestMessage_==15 || requestMessage_==20 || requestMessage_==23 || requestMessage_==26) {
        // 选放置区域的提示是卡号，其余选择是描述编号；用过即清除，不能串到下一次选择。
        const auto hint=selectionHint_ ? (requestMessage_==18 ? name(selectionHint_) : description?description(selectionHint_):QString()) : QString();
        // 同调的等级由目标怪兽决定，保留合计校验，无需再重复提示。
        if(requestMessage_==23 && materialHint==512)title=QStringLiteral("选择同调素材");
        else if(!hint.isEmpty())title=hint+"\n"+title;
        selectionHint_=0;
    }
    request_={{"actingPlayer",selectingPlayer_^state_.perspectivePlayer},{"serial",serial_},{"message",requestMessage_},{"title",title},{"options",options},{"min",min},{"max",max},{"cancelable",cancel},{"mode",mode}};
    if(!handPlacement_.command.isEmpty())request_.insert("placementPending",true);
    if(material) request_.insert("materialHint",materialHint);
    request_.insert(details);
    // 预选自动匹配前不向界面暴露短暂的第二步，避免弹窗抢焦点。
    if(requestMessage_!=23)emit requestChanged();
}
bool DuelSession::prompt(const QByteArray& body,PromptMode mode) {
    const int msg=quint8(body[0]);
    // 正常推进与练习重建都只允许提示、等待和场面刷新穿插在两步选材之间。
    if(msg!=2 && msg!=3 && msg!=6 && msg!=7 && msg!=15 && msg!=23 && msg!=26) nextSynchro_={};
    if(!summonDraft_.selected.isEmpty() && msg!=3 && msg!=6 && msg!=7 && msg!=15) {
        // 只跨过本次选卡的提示。新事件、其他玩家的提示都不能沿用已选实例。
        if(msg!=2 || body.size()!=7 || body[1]!=3 || quint8(body[2])!=selectingPlayer_
            || wire::Reader(body.mid(3)).u32()!=summonDraft_.hint)summonDraft_={};
    }
    if(!isDuelPrompt(msg)) return false;
    if(msg==10 || msg==11)state_.beginFreeAction();
    if(observer()) throw Error("观战连接收到了需要对战玩家响应的请求");
    const auto previous=nextSynchro_;
    const auto draft=summonDraft_;
    const auto placement=handPlacement_;
    clearRequest();waiting_=false;responseOpcode_=1;requestMessage_=msg;lastPrompt_=body;
    Reader r(body); r.u8();
    const int sumMode=msg==23?r.u8():0;
    const int selectingPlayer=r.u8();
    if(selectingPlayer>1) throw Error("选择玩家无效");
    selectingPlayer_=selectingPlayer;
    QVariantList options;
    const auto extraChoice=[&]() {
        QVariantMap details;
        if(previous.target && selectingPlayer==state_.perspectivePlayer
            && isMaterialHint(selectionHint_))
            details.insert("extraSummonName",name(previous.target));
        return details;
    };
    if(msg==10||msg==11) {
        const QStringList labels=msg==11?QStringList{QStringLiteral("通常召唤"),QStringLiteral("特殊召唤"),QStringLiteral("改变表示"),QStringLiteral("盖放怪兽"),QStringLiteral("盖放魔陷"),QStringLiteral("发动效果")}:QStringList{QStringLiteral("发动效果"),QStringLiteral("攻击")};
        for(int group=0;group<labels.size();++group) {
            int n=r.u8();
            for(int i=0;i<n;++i) {
                const auto rawCode=r.u32();auto code=rawCode&0x7fffffff; int p=r.u8(),l=r.u8(),s=r.u8();
                const bool activate=(msg==11 && group==5) || (msg==10 && group==0);
                const quint32 d=activate?r.u32():0;
                if(msg==10&&group==1) r.u8();
                auto item=located(option(labels[group]+QStringLiteral(" · ")+name(code),wire::integer((i<<16)|group),code,d),p,l,s);
                if(msg==11 && group==1 && l==64 && p==state_.perspectivePlayer)
                    item.insert("extraSummon",true);
                if(msg==11 && group==1 && l==2 && p==selectingPlayer)
                    item.insert("handSummon",true);
                item.insert("action",labels[group]);
                static const QStringList agentActions{"summon","special","position","set_monster","set_spell","activate"};
                item.insert("op",msg==11?agentActions[group]:QString(group?"attack":"activate"));
                if(msg==11 && activate && !(rawCode&0x80000000))item.insert("activationCommand",true);
                item.insert("operationEffect",activate && (rawCode&0x80000000)!=0);
                if(l==2 && p==selectingPlayer && p==state_.perspectivePlayer) {
                    if(msg==11 && (group==0 || group==3))item.insert("placeLocation",4);
                    if(activate && !(rawCode&0x80000000))
                        item.insert("placeLocation",8);
                }
                options.append(item);
            }
        }
        if(r.u8()) {auto item=option(msg==11?QStringLiteral("进入战斗阶段"):QStringLiteral("进入主要阶段 2"),wire::integer(msg==11?6:2));item.insert("phase",msg==11?8:256);options.append(item);}
        if(r.u8()) {auto item=option(QStringLiteral("结束回合"),wire::integer(msg==11?7:3));item.insert("phase",512);options.append(item);}
        if(msg==11&&r.u8()) {
            auto item=option(QStringLiteral("整理手牌"),wire::integer(8));
            item.insert("shuffleHand",true);
            options.append(item);
        }
        state_.clearAttackDeclaration();
        eventText_.clear();
        publishRequest(QStringLiteral("请选择操作"),options);
    } else if(msg==12||msg==13) {
        quint32 code=0,d;int location=0,sequence=0,player=0,sub=0;
        if(msg==12) {code=r.u32();player=r.u8();location=r.u8();sequence=r.u8();sub=r.u8();}
        d=r.u32(); options.append(option(QStringLiteral("是"),wire::integer(1)));options.append(option(QStringLiteral("否"),wire::integer(0)));
        QString title;
        if(msg==13) {
            if(d==30)state_.clearAttackDeclaration(); // 回卷询问开始，旧对象已经失效。
            title=desc(d);
        }
        else if(d==0 || d==221) {
            const int locationId=locationString(location,sequence);
            title=formatQuestion(desc(d?d:200),{locationId?desc(locationId):QStringLiteral("未知区域"),name(code)});
            if(d==221) title+="\n"+desc(223);
            if(!eventText_.isEmpty()) title=eventText_+"\n"+title;
        } else title=formatQuestion(desc(d),{name(code)});
        QVariantMap details;
        if(msg==12) {
            details={{"effectCode",code},{"effectName",name(code)},{"effectDescription",d}};
            if(d==0 || d==221) {
                const int where=locationString(location,sequence);
                details.insert("effectZone",where?desc(where):QString());
                details.insert("eventContext",eventText_);
            }
            if(location!=1) details.insert("highlightInstance",state_.instanceAt(player,location,sequence,sub));
        }
        publishRequest(title,options,1,1,false,"single",details);
        if(msg==12 && location!=1) {
            if(state_.rememberOpponentHand && player!=state_.perspectivePlayer && code && (location==2 || location==4 || location==8)) {
                state_.confirmIdentity(player,location,sequence,sub,code);
                emit stateChanged();
            }
        }
    } else if(msg==14||msg==143) {
        int n=r.u8(); for(int i=0;i<n;++i) {
            const auto d=r.u32();QString label=QString::number(d);
            if(msg==14) {label=description?description(d):QString();if(label.isEmpty())label=QStringLiteral("选项 %1（描述未收录）").arg(i+1);}
            auto item=option(label,wire::integer(i));
            if(msg==14) {
                item["descriptionId"]=d;
                item["player"]=selectingPlayer;
            }
            options.append(item);
        }
        publishRequest(msg==14?QStringLiteral("选择效果或选项"):QStringLiteral("选择数值"),options);
    } else if(msg==15) {
        bool cancel=r.u8()!=0; int min=r.u8(),max=r.u8(),n=r.u8();
        for(int i=0;i<n;++i) {auto code=r.u32();int p=r.u8(),l=r.u8(),s=r.u8();int sub=r.u8(); options.append(located(option(code?name(code):QStringLiteral("未公开卡片"),QByteArray(1,char(i)),code),p,l,s,sub));}
        if(!cancel && mode==PromptMode::Normal && !draft.selected.isEmpty()) {
            r.end();
            if(matchSummonChoice(draft,options,min,max))return true;
        }
        auto details=cancel?extraChoice():QVariantMap{};
        if(mode!=PromptMode::History && selectionHint_==512 && !details.isEmpty() && min==1 && max==1) {
            r.end();
            if(startLiveProbe(previous.target,previous.extra,options,details))return true;
            details.insert(synchroPreview(previous.target,options));
        }
        publishRequest(QStringLiteral("选择 %1–%2 张卡").arg(min).arg(max),options,min,max,cancel,"cards",details);
    } else if(msg==16) {
        int n=r.u8(),specount=r.u8();r.skip(8);bool forced=false;
        // 每道询问只在遇到完全相同的第二项时读取脚本，保留第一项的原始响应编号。
        enum class Merge { First, Keep, Collapse };
        QHash<QByteArray,Merge> duplicates;
        for(int i=0;i<n;++i) {
            const auto start=body.size()-r.left();
            const int flag=r.u8(),mandatory=r.u8();
            forced|=mandatory!=0;
            auto code=r.u32();int p=r.u8(),l=r.u8(),s=r.u8(),sub=r.u8();auto d=r.u32();
            if(n>1 && !flag && !mandatory && code && (d>>4)==code && materialInfo && mode!=PromptMode::History) {
                const auto entry=body.mid(start,body.size()-r.left()-start);
                auto it=duplicates.find(entry);
                if(it==duplicates.end())duplicates.insert(entry,Merge::First);
                else {
                    if(*it==Merge::First) {
                        const auto script=materialInfo(code).value("script").toString();
                        *it=eventIndependentActivation(script,code,d,l,s) ? Merge::Collapse : Merge::Keep;
                    }
                    if(*it==Merge::Collapse)continue;
                }
            }
            auto item=located(option(QStringLiteral("发动 · ")+name(code),wire::integer(i),code,d),p,l,s,sub);
            item.insert("action",flag&2?QStringLiteral("重置"):flag&1?QStringLiteral("适用效果"):QStringLiteral("发动效果"));
            item.insert("operationEffect",(flag&1)!=0);
            item.insert("mandatoryEffect",mandatory!=0);
            if(!flag)item.insert("activationCommand",true);
            if(!flag && l==2 && p==selectingPlayer && p==state_.perspectivePlayer)
                item.insert("placeLocation",8);
            options.append(item);
        }
        if(!forced) {auto decline=option(QStringLiteral("不连锁"),wire::integer(-1));decline.insert("decline",true);options.append(decline);}
        // 「全部」默认仅跳过召唤无效的空询问。召唤成功或已有卡发动后，按新时点处理。
        const bool skip=specount!=0x7f && !forced && (chainMode_==2
            ? summoning_ && n==0 && !pauseOnEmptySummon_
            : chainMode_==1 || n==0 || (chainMode_==0 && specount==0));
        // 预选中改变时点设置，也不能在取消时替玩家放弃原来的连锁机会。
        if(skip && (n==0 || (!takeoverMode_ && !(practiceMode_ && selectingPlayer==1))) && mode==PromptMode::Normal) {r.end();send(1,wire::integer(-1));clearRequest();return true;}
        QString title=forced?QStringLiteral("请选择必须发动的效果"):n==0?QStringLiteral("没有可以发动的效果")
            :specount==0x7f?desc(222)+"\n"+desc(223):QStringLiteral("是否要进行连锁？");
        if(n && !eventText_.isEmpty()) title=eventText_+"\n"+title;
        // 冻结询问时的连锁状态。光效和后续演出都不能改变玩家正在回答的问题。
        QVariantMap details{{"eventContext",eventText_},{"triggerChoice",specount==0x7f},{"respondingToChain",state_.chainCount>0}};
        if(state_.chainCount>0 && specount!=0x7f) {
            // 和底栏共用已换算视角的公开信息。不能把可响应的候选卡当成发动源。
            const auto links=state_.info().value("chainLinks").toList();
            const auto link=links.value(links.size()-1).toMap();
            if(link.value("number").toInt()==state_.chainCount && !link.value("solved").toBool()
                && !link.value("resolving").toBool() && !link.value("negated").toBool())
                details.insert("responseLink",link);
        }
        publishRequest(title,options,1,1,false,"single",details);
    } else if(msg==18||msg==24) {
        int count=r.u8();auto allowed=~r.u32();
        // 只回答同一实例的强制单格问题。区域受限、换题、重试均交回原生选格。
        if(msg==18 && count==1 && placement.zone>=0 && selectionHint_==placement.code
            && (allowed & (1u<<((placement.location==8?8:0)+placement.zone)))
            && state_.instanceAt(selectingPlayer,2,placement.hand)==placement.instance
            && state_.card(placement.instance).value("code").toUInt()==placement.code) {
            r.end();
            selectionHint_=0;
            QByteArray response;
            wire::u8(response,selectingPlayer);wire::u8(response,placement.location);wire::u8(response,placement.zone);
            send(1,response);timePlayer_=-1;
            return true;
        }
        for(int bit=0;bit<32;++bit) if(allowed&(quint32(1)<<bit)) {
            int p=(bit/16)^selectingPlayer,l=(bit%16<8)?4:8,s=bit%8; if((l==4&&s>=7)) continue;
            QByteArray response;wire::u8(response,p);wire::u8(response,l);wire::u8(response,s);
            options.append(located(option(QStringLiteral("%1 · %2 %3").arg(p==state_.perspectivePlayer?QStringLiteral("我方"):QStringLiteral("对方"),l==4?QStringLiteral("怪兽区"):QStringLiteral("魔陷区")).arg(s+1),response),p,l,s));
        }
        publishRequest(QStringLiteral("选择场地区域"),options,count?count:1,count?count:1,count==0,"places");
    } else if(msg==19) {
        auto code=r.u32();int positions=r.u8();
        const QStringList labels={QStringLiteral("表侧攻击"),QStringLiteral("里侧攻击"),QStringLiteral("表侧守备"),QStringLiteral("里侧守备")};
        if(mode==PromptMode::Normal && (positions==1 || positions==2 || positions==4 || positions==8)) {
            r.end();send(1,wire::integer(positions));timePlayer_=-1;return true;
        }
        for(int i=0;i<4;++i) if(positions&(1<<i)) {
            auto item=option(labels[i],wire::integer(1<<i),code);
            item.insert("position",1<<i);options.append(item);
        }
        publishRequest(name(code)+QStringLiteral("：选择表示形式"),options,1,1,false,"position");
    } else if(msg==20) {
        bool cancel=r.u8()!=0;int min=r.u8(),max=r.u8(),n=r.u8();
        for(int i=0;i<n;++i) {
            auto code=r.u32();int p=r.u8(),l=r.u8(),s=r.u8(),value=r.u8();
            auto item=option(name(code)+QStringLiteral(" · 可计作 1 或 %1 个解放").arg(value),QByteArray(1,char(i)),code);
            item.insert("tribute",value);options.append(located(item,p,l,s));
        }
        publishRequest(QStringLiteral("选择解放（总计 %1–%2）").arg(min).arg(max),options,1,qMin(max,n),cancel,"tribute",
                       {{"tributeMin",min},{"tributeMax",max}});
    } else if(msg==23) {
        if(sumMode>1) throw Error("合计选择模式无效");
        const auto target=r.u32();const int min=r.u8(),max=r.u8();
        QVariantList required;
        for(int group=0;group<2;++group) {
            const int count=r.u8();
            for(int i=0;i<count;++i) {
                const auto code=r.u32();const int p=r.u8(),l=r.u8(),s=r.u8();const auto value=r.u32();
                const auto [low,high]=sumValues(value);
                const QString values=high?QStringLiteral("%1 或 %2").arg(low).arg(high):QString::number(low);
                QVariantMap item;
                if(group) item=option(name(code)+QStringLiteral(" · ")+values,QByteArray(1,char(i)),code);
                else item={{"label",name(code)+QStringLiteral(" · ")+values},{"code",code}};
                item=located(item,p,l,s);item.insert("sumValue",value);
                if(group) options.append(item);else required.append(item);
            }
        }
        const int limit=qMin(255-int(required.size()),int(options.size()));
        r.end();
        publishRequest(QStringLiteral("选择卡片，合计%1 %2").arg(sumMode?QStringLiteral("至少"):QStringLiteral("等于")).arg(target),
            options,sumMode?0:min,sumMode?limit:qMin(max,limit),false,"sum",
            {{"sumTarget",target},{"sumMode",sumMode},{"requiredCards",required}});
        if(!previous.instances.isEmpty() && (takeoverMode_ || selectingPlayer==state_.perspectivePlayer) && finishSynchro(previous)) return true;
        emit requestChanged();
    } else if(msg==25) {
        int n=r.u8();
        for(int i=0;i<n;++i) {auto code=r.u32();int p=r.u8(),l=r.u8(),s=r.u8();options.append(located(option(name(code),QByteArray(1,char(i)),code),p,l,s));}
        publishRequest(QStringLiteral("按所需顺序逐张选择"),options,n,n,true,"sort");
    } else if(msg==26) {
        bool finish=r.u8()!=0,cancel=r.u8()!=0;r.skip(2);
        for(int group=0;group<2;++group) {
            int n=r.u8();
            for(int i=0;i<n;++i) {
                auto code=r.u32();int p=r.u8(),l=r.u8(),s=r.u8(),sub=r.u8();const int index=int(options.size());
                auto item=located(option((group?QStringLiteral("取消已选 · "):QStringLiteral("加入选择 · "))+name(code),QByteArray(1,char(index)),code),p,l,s,sub);
                item.insert("alreadySelected",group==1);options.append(item);
            }
        }
        auto details=extraChoice();
        // SelectUnselect 每点一张就重新发题，选项下标会重排。按实例检查上次点选的结果。
        if(!previous.materialName.isEmpty() && selectingPlayer==state_.perspectivePlayer
            && (!selectionHint_ || selectionHint_==previous.materialHint)) {
            bool matched=false,hasSelected=false;
            for(const auto& value:options) {
                const auto item=value.toMap();
                const bool selected=item.value("alreadySelected").toBool();
                hasSelected|=selected;
                if(item.value("instance").toInt()==previous.toggledInstance && selected!=previous.removing)
                    matched=true;
            }
            // 混合同调撤选时脚本可能直接回到第一步，只列出调整。
            if(matched || (previous.removing && !hasSelected && selectionHint_==previous.materialHint)) {
                details.insert("extraSummonName",previous.materialName);
                details.insert("materialHint",previous.materialHint);
            }
        }
        details.insert("cancelLabel",finish?QStringLiteral("结束选择"):QStringLiteral("取消选择"));
        details.insert("finishable",finish);
        publishRequest(QStringLiteral("调整选择，完成后点击结束选择"),options,options.isEmpty()?0:1,1,finish||cancel,"cards",details);
    } else if(msg==22) {
        selectionHint_=0;
        const int type=r.u16(),required=r.u16(),count=r.u8();
        if(count>128) throw Error("指示物候选数量超出响应上限");
        int availableTotal=0;
        for(int i=0;i<count;++i) {
            const auto code=r.u32();const int p=r.u8(),l=r.u8(),s=r.u8(),available=r.u16();
            auto item=located(option(name(code),{},code),p,l,s);
            item.insert("available",available);options.append(item);availableTotal+=available;
        }
        if(required<=0 || required>availableTotal) throw Error("指示物选择数量无效");
        publishRequest(QStringLiteral("移除 %1 个%2").arg(required).arg(counterName?counterName(type):QStringLiteral("指示物")),options,0,0,false,"counters");
        request_.insert("counterRequired",required);request_.insert("counterType",type);emit requestChanged();
    } else if(msg==142) {
        const int count=r.u8();QVariantList opcodes;
        for(int i=0;i<count;++i) opcodes.append(r.u32());
        const QString hint=selectionHint_ && description?description(selectionHint_):QString();selectionHint_=0;
        publishRequest(hint.isEmpty()?QStringLiteral("宣言卡名"):hint,{},0,0,false,"declareCard");
        request_.insert("opcodes",opcodes);emit requestChanged();
    } else if(msg==140||msg==141) {
        int n=r.u8();auto mask=r.u32();
        for(int i=0;i<(msg==140?26:7);++i) if(mask&(quint32(1)<<i)) {
            auto item=option(desc((msg==140?1020:1010)+i),wire::integer(1<<i));
            // 可选属性可能只有一部分，颜色按属性位确定，不按列表顺序推断。
            if(msg==141)item["attributeIndex"]=i;
            options.append(item);
        }
        const QString hint=selectionHint_ && description?description(selectionHint_):QString();selectionHint_=0;
        publishRequest(hint.isEmpty()?(msg==140?QStringLiteral("宣言种族"):QStringLiteral("宣言属性")):hint,options,n,n,false,"mask");
    } else if(msg==132) {
        for(int i=1;i<=3;++i) options.append(option(QStringList{QStringLiteral("剪刀"),QStringLiteral("石头"),QStringLiteral("布")}[i-1],wire::integer(i)));
        publishRequest(QStringLiteral("选择猜拳"),options,1,1,false,"rps");
    } else throw Error(QString("尚未支持的对战选择（消息 %1），连接已停止。请先在测试房间使用").arg(msg).toUtf8().constData());
    r.end();
    // 选卡列表也可能首次公开对方手牌或纠正先前的盖卡推测。
    const auto revealsOpponent=[](const QVariantList& cards) {
        return std::any_of(cards.cbegin(),cards.cend(),[](const QVariant& value) {
            const auto item=value.toMap();
            const int l=item.value("location").toInt();
            return item.value("relativePlayer").toInt()==1 && item.value("code").toUInt() && (l==2 || l==4 || l==8);
        });
    };
    if(state_.rememberOpponentHand && (revealsOpponent(options) || revealsOpponent(request_.value("requiredCards").toList())))
        emit stateChanged();
    if(practiceMode_ && !takeoverMode_ && selectingPlayer==1 && !request_.isEmpty()) {
        request_["title"]=QStringLiteral("对方选择 · ")+request_["title"].toString();emit requestChanged();
    }
    return true;
}
namespace {
using SumIndices=std::bitset<256>; // 候选数量和下标均使用一个字节。
std::array<qint64,2> materialValues(const QVariant& card,bool tribute) {
    const auto item=card.toMap();
    if(tribute)return {1,item.value("tribute").toInt()};
    return sumValues(item.value("sumValue").toUInt());
}

// 精确合计和解放区间：每种张数和合计只保留能参与的下标并集。
// 按张数倒序更新，同一张卡的两个数值不会被同时使用，同名的不同卡仍可各选一次。
SumIndices sumExtensions(const QVariantList& options,const SumIndices& selected,const QSet<qint64>& totals,
                         qint64 low,qint64 high,int least,int most,bool tribute) {
    SumIndices result;
    if(most<=0 || totals.isEmpty())return result;
    QVector<QHash<qint64,SumIndices>> paths(most+1);
    for(auto total:totals)paths[0].insert(total,SumIndices{});
    for(int i=0;i<options.size();++i) {
        if(selected[i])continue;
        const auto values=materialValues(options[i],tribute);
        for(int n=qMin(i+1,most);n>0;--n) {
            const auto& previous=paths[n-1];
            for(auto it=previous.cbegin();it!=previous.cend();++it) {
                for(auto value:values) {
                    const auto total=it.key()+value;
                    if(value<=0 || total>high || (n==most && total<low))continue;
                    auto& indices=paths[n][total];
                    indices|=it.value();
                    indices.set(i);
                    if(n>=least && total>=low)result|=indices;
                }
            }
        }
    }
    return result;
}

// 与原版 CheckSelectSum / check_min 一致：试选的卡可取任一数值，其他补足卡只取较小值。
// 每个和记录哪些候选可以不参与就能凑出这个和，试选时不能重复使用自己。
SumIndices atLeastExtensions(const QVariantList& options,const SumIndices& selected,qint64 remaining,qint64 smallest) {
    SumIndices result;
    if(remaining<=0)return result;
    QMap<qint64,SumIndices> sums{{0,~selected}};
    for(int i=0;i<options.size();++i) {
        if(selected[i])continue;
        const auto [a,b]=materialValues(options[i],false);
        const auto value=b?qMin(a,b):a;
        if(value<=0 || value>=remaining)continue;
        // 倒序加入正数，新增的更大合计不会在本轮再次使用。
        for(auto it=sums.lowerBound(remaining-value);it!=sums.begin();) {
            --it;
            auto excluded=it.value();
            excluded.reset(i);
            sums[it.key()+value]|=excluded;
        }
    }
    for(int i=0;i<options.size();++i) {
        if(selected[i])continue;
        for(auto value:materialValues(options[i],false)) {
            if(value<=0 || result[i])continue;
            const auto need=remaining-value;
            const auto limit=need+qMin(smallest,value);
            for(auto it=std::as_const(sums).lowerBound(need);it!=sums.cend() && it.key()<limit;++it) {
                if(it.value()[i]) {result.set(i);break;}
            }
        }
    }
    return result;
}
}

QVariantMap DuelSession::materialSelection(int serial,const QVariantList& choices) const {
    QVariantMap preview;
    evaluateMaterials(serial,choices,&preview);
    return preview;
}
bool DuelSession::sumSelectionValid(int serial,const QVariantList& choices) const {
    return requestMessage_==23 && evaluateMaterials(serial,choices,nullptr);
}
bool DuelSession::tributeSelectionValid(int serial,const QVariantList& choices) const {
    return requestMessage_==20 && evaluateMaterials(serial,choices,nullptr);
}
bool DuelSession::materialSelectionComplete(int serial,const QVariantList& choices) const {
    return materialSelection(serial,choices).value("complete").toBool();
}
bool DuelSession::evaluateMaterials(int serial,const QVariantList& choices,QVariantMap* preview) const {
    const bool tribute=requestMessage_==20;
    if((!tribute && requestMessage_!=23) || request_.isEmpty() || serial!=serial_)return false;
    const int count=int(choices.size()),least=request_["min"].toInt(),most=request_["max"].toInt();
    if(count>most || (!preview && count<least))return false;
    const bool atLeast=!tribute && request_["sumMode"].toInt()!=0;
    auto cards=request_["requiredCards"].toList();
    const auto options=request_["options"].toList();
    SumIndices used;
    for(const auto& choice:choices) {
        bool ok=false;const int i=choice.toInt(&ok);
        if(!ok || i<0 || i>=options.size() || used[i])return false;
        used.set(i);cards.append(options[i]);
    }
    const qint64 low=tribute?request_["tributeMin"].toLongLong():request_["sumTarget"].toLongLong();
    const qint64 high=tribute?request_["tributeMax"].toLongLong():low;
    qint64 minimum=0,maximum=0,smallest=0x7fffffff,smallestMax=0x7fffffff;
    QSet<qint64> totals{0};
    for(const auto& card:cards) {
        const auto [a,b]=materialValues(card,tribute);
        if(atLeast) {
            const qint64 lower=b?qMin(a,b):a,upper=qMax(a,b);
            minimum+=lower;maximum+=upper;
            smallest=qMin(smallest,lower);smallestMax=qMin(smallestMax,upper);
        } else {
            QSet<qint64> next;
            // 沿用 core 的正数贡献判定，不允许用 0 值卡凑张数。
            for(auto total:totals) {
                if(a>0 && total+a<=high)next.insert(total+a);
                if(b>0 && total+b<=high)next.insert(total+b);
            }
            totals=next;
        }
    }
    const bool valid=!cards.isEmpty() && count>=least && (atLeast
        ? maximum>=low && minimum-smallest<low
        : std::any_of(totals.cbegin(),totals.cend(),[low](qint64 total){return total>=low;}));
    if(!preview)return valid;

    SumIndices extra;
    bool ready=valid;
    if(atLeast) {
        // 引擎按最小贡献校验多余素材。原版界面在只有大值够用时，还要求按大值算也不能少一张。
        ready=valid && (minimum>=low || maximum-smallestMax<low);
        if(count<most)extra=atLeastExtensions(options,used,low-minimum,smallest);
    } else {
        extra=sumExtensions(options,used,totals,low,high,least-count,most-count,tribute);
    }
    QVariantList visible;
    for(int i=0;i<options.size();++i)if(used[i] || extra[i])visible.append(options[i]);
    *preview={{"options",visible},{"valid",ready},{"complete",ready && extra.none()}};
    if(atLeast) {
        preview->insert("total",minimum);
        preview->insert("upper",maximum);
    } else if(totals.size()==1)preview->insert("total",*totals.cbegin());
    return valid;
}
bool DuelSession::previewHandPlacement(const QVariantMap& action,const QByteArray& command) {
    // 原指令发出后可能已消耗召唤或发动次数，只在本地预选时允许取消。
    const int location=action.value("placeLocation").toInt();
    const auto code=action.value("code").toUInt();
    const int id=action.value("instance").toInt(),p=action.value("player").toInt();
    if(!location || !id || !code)return false;
    bool pendulum=false;
    if(location==4) {
        if(!materialInfo)return false;
        // 默认值会被提前求值。场上已有等级时无须再读卡图和脚本。
        const auto card=state_.card(id);
        const int level=(card.contains("level") ? card.value("level") : materialInfo(code).value("level")).toInt();
        if(level<1 || level>4)return false;
    } else {
        const auto type=cardType?cardType(code):0u;
        pendulum=(type&0x1000000) && action.value("descriptionId").toUInt()==1160 && state_.rule>=4;
        if(!pendulum) {
            // 场地魔法自动落位。手牌另有效果或脚本指定落点时，以引擎的实际流程为准。
            if(!(type&0x6) || (type&0x80000))return false;
            if(materialInfo) {
                const auto script=materialInfo(code).value("script").toString();
                static const QRegularExpression handRange(QStringLiteral(R"(SetRange\s*\([^)]*LOCATION_HAND)"));
                if(script.contains(handRange) || script.contains("EFFECT_FLAG_LIMIT_ZONE"))return false;
            }
        }
    }
    const int offset=p*16+(location==8?8:0);
    QList<int> zones;
    for(int i=0;i<5;++i) {
        if(pendulum && i!=0 && i!=4)continue;
        if(!state_.instanceAt(p,location,i) && !(state_.disabledField & (1u<<(offset+i))))zones.append(i);
    }
    if(zones.isEmpty())return false;
    clearRequest();
    requestMessage_=18;
    handPlacement_={command,code,action.value("sequence").toInt(),id,location};
    QVariantList options;
    for(int zone:zones) {
        QByteArray place;
        wire::u8(place,p);wire::u8(place,location);wire::u8(place,zone);
        const auto label=QStringLiteral("%1 · %2 %3").arg(p==state_.perspectivePlayer?QStringLiteral("我方"):QStringLiteral("对方"),
            location==4?QStringLiteral("怪兽区"):QStringLiteral("魔陷区")).arg(zone+1);
        options.append(located(option(label,place),p,location,zone));
    }
    selectionHint_=code;
    publishRequest(QStringLiteral("选择场地区域"),options,1,1,true,"places");
    return true;
}
void DuelSession::rememberActivation(const QVariantMap& choice) {
    // 对手和旧录像没有本地响应，不能把缺失的操作当作连锁选择。
    // 核心以 221 单独询问一张可选诱发，多个诱发排序则用 0x7f。
    if(requestMessage_==12 && request_.value("effectDescription").toUInt()==221) {
        state_.selectActivation(choice.value("index").toInt()==0 ? request_.value("highlightInstance").toInt() : 0,
                                false,QStringLiteral("EFFECT_TYPE_TRIGGER_O"));
    } else if(requestMessage_==12 && !request_.value("effectDescription").toUInt() && !state_.chainCount
              && (state_.phase==2 || state_.phase==0x200)) {
        state_.selectActivation(choice.value("index").toInt()==0 ? request_.value("highlightInstance").toInt() : 0,
                                false,QStringLiteral("response"));
    } else if(requestMessage_==11 || requestMessage_==16) {
        QString trigger;
        if(requestMessage_==16 && !request_.value("triggerChoice").toBool())
            trigger=QStringLiteral("response");
        else if(requestMessage_==16)
            trigger=choice.value("mandatoryEffect").toBool() ? QStringLiteral("EFFECT_TYPE_TRIGGER_F")
                                                            : QStringLiteral("EFFECT_TYPE_TRIGGER_O");
        state_.selectActivation(choice.value("activationCommand").toBool()?choice.value("instance").toInt():0,
                                requestMessage_==11,trigger);
    }
}
DuelSession::SynchroStep DuelSession::summonStep(const QVariantMap& choice) {
    SynchroStep next;
    if(requestMessage_==11) {
        state_.selectHandSummon(choice.value("handSummon").toBool()?choice.value("instance").toInt():0);
        if(choice.value("extraSummon").toBool()) {
            next.target=choice.value("code").toUInt();
            next.extra=choice.value("sequence").toInt();
        }
    } else if(requestMessage_==26 && request_.contains("extraSummonName")) {
        next.toggledInstance=choice.value("instance").toInt();
        if(next.toggledInstance) {
            next.materialName=request_.value("extraSummonName").toString();
            next.materialHint=request_.value("materialHint").toUInt();
            next.removing=choice.value("alreadySelected").toBool();
        }
    }
    return next;
}
bool DuelSession::answer(int serial,const QVariantList& choices) {
    return answerSelection(serial,choices,false);
}
bool DuelSession::answerAutomaticRps(int serial,int index) {
    if(observer() || replayMode_ || request_.value("mode").toString()!="rps")return false;
    return answerSelection(serial,{index},true);
}
bool DuelSession::answerSelection(int serial,const QVariantList& choices,bool automaticRps) {
    if(requestMessage_==22 || requestMessage_==142) return false;
    if(!active_||request_.isEmpty()||serial!=serial_) return false;
    const int min=request_.value("min").toInt(),max=request_.value("max").toInt();
    if(choices.size()<min||choices.size()>max) return false;
    if(request_.value("localOnly").toBool()) {
        if(choices.size()!=1 || choices[0].toInt()!=0)return false;
        clearRequest();QTimer::singleShot(0,this,&DuelSession::drainPresentation);return true;
    }
    QSet<int> used; QByteArray response;
    const auto mode=request_.value("mode").toString();
    if(mode=="sum") {
        if(!sumSelectionValid(serial,choices)) {error_=QStringLiteral("所选卡片的合计数值不符合要求");emit changed();return false;}
        const int required=int(request_["requiredCards"].toList().size());
        wire::u8(response,required+int(choices.size()));response.append(required,'\0');
    }
    if(mode=="cards"||mode=="tribute") wire::u8(response,int(choices.size()));
    for(const auto& choice:choices) {
        bool ok=false;const int index=choice.toInt(&ok);
        if(!ok||index<0||index>=responses_.size()||used.contains(index)) return false;
        used.insert(index);response+=responses_[index];
    }
    if(!summonDraft_.command.isEmpty()) {
        commitSummon(choices);return true;
    }
    if(mode=="tribute") {
        if(!tributeSelectionValid(serial,choices)) {error_=QStringLiteral("选择的解放数量不符合要求");emit changed();return false;}
    } else if(mode=="sort") {
        response=QByteArray(responses_.size(),'\0');
        for(int rank=0;rank<choices.size();++rank) response[choices[rank].toInt()]=char(rank);
    } else if(mode=="mask") {
        quint32 value=0;for(const auto& c:choices) value|=qFromLittleEndian<quint32>(responses_[c.toInt()].constData());
        response=wire::integer(qint32(value));
    }
    if(response.size()>256) {error_=QStringLiteral("响应超过当前协议长度限制");emit changed();return false;}
    if(!handPlacement_.command.isEmpty()) {
        auto pending=handPlacement_;
        pending.zone=quint8(response[2]);
        send(1,pending.command);timePlayer_=-1;clearRequest();
        pending.command.clear();
        handPlacement_=pending;
        emit changed();return true;
    }
    SynchroStep next;
    if(requestMessage_==12 && choices.size()==1)
        rememberActivation(request_.value("options").toList().at(choices.first().toInt()).toMap());
    if((requestMessage_==10 || requestMessage_==11 || requestMessage_==16 || requestMessage_==26) && choices.size()==1) {
        const auto action=request_.value("options").toList().at(choices.first().toInt()).toMap();
        if(requestMessage_==11 && previewSummon(action,response))return true;
        rememberActivation(action);
        next=summonStep(action);
        if(requestMessage_!=26 && previewHandPlacement(action,response))return true;
    }
    // 联机时服务器只把已选提示发给对手和观战者。自己按选项原始 ID 记录，仍回传过滤后的下标。
    bool optionChanged=false;
    if(requestMessage_==14 && choices.size()==1) {
        const auto item=request_["options"].toList().at(choices.first().toInt()).toMap();
        optionChanged=state_.selectChainOption(item["player"].toInt(),item["descriptionId"].toUInt());
    }
    error_.clear();
    send(quint8(responseOpcode_),response,automaticRps);
    // 练习由引擎回传双方的选择。联机只回传对方的，自己的按实际点选的文字补记。
    if(active_ && !practiceMode_ && (requestMessage_==14 || requestMessage_==140 || requestMessage_==141 || requestMessage_==143)) {
        const auto options=request_.value("options").toList();
        QStringList labels;
        for(const auto& choice:choices)labels.append(options.at(choice.toInt()).toMap()["label"].toString());
        if(requestMessage_==140 && response.size()==4)
            state_.recordDeclaration(state_.perspectivePlayer,6,Reader(response).u32());
        logSelection(state_.perspectivePlayer,labels.join(QStringLiteral("、")),requestMessage_==143);
        optionChanged=true;
    }
    timePlayer_=-1;clearRequest();
    if(optionChanged) emit stateChanged();
    nextSynchro_=next;
    emit changed();return true;
}
void DuelSession::cancelRequest(int serial) {
    if(!active_||request_.isEmpty()||serial!=serial_||!request_.value("cancelable").toBool()) return;
    if(!handPlacement_.command.isEmpty() || !summonDraft_.command.isEmpty()) {
        prompt(lastPrompt_,PromptMode::Restore);emit changed();return;
    }
    // 没有可加入的卡时，界面会自动结束选择。撤销应退回上一次点卡。
    if(practiceMode_ && requestMessage_==26 && request_.value("finishable").toBool()) {
        const auto options=request_.value("options").toList();
        if(std::all_of(options.cbegin(),options.cend(),[](const QVariant& o){return o.toMap().value("alreadySelected").toBool();}))
            request_.insert("autoMaterial",true);
    }
    QByteArray response=request_.value("mode")=="places"?QByteArray(3,'\0'):wire::integer(-1);
    send(quint8(responseOpcode_),response);timePlayer_=-1;clearRequest();emit changed();
}
}
