#include "duel_session.h"

namespace sidera {
bool DuelSession::resumable() const {
    return active_ && inDuel_ && !tagDuel() && !observer() && !practiceMode_ && !replayMode_
        && !initialDeck_.isEmpty() && state_.started && state_.winner<0
        && !resultPending_ && !duelEnded_ && !hasQueuedResult();
}
bool DuelSession::canReconnect() const {
    return resumable() && !reconnecting() && request_.isEmpty() && pendingPresentation_.isEmpty();
}

void DuelSession::interruptDuel() {
    // 会话仍在，只有传输断开。使旧询问和异步选材结果立即过期。
    if(!joined_)return;
    if(chatClock_.isValid())replayRounds_.last().events.interrupt();
    stopShadow();
    joined_=false;
    clearReplyWait();
    clockTimer_.stop();
    presentationTimer_.stop();
    pendingPresentation_.clear();
    incoming_.clear();
    clearRequest();
    status_=QStringLiteral("连接已断开");
    emit changed();
}

void DuelSession::cancelReconnect(bool failed) {
    resumeTimeout_.stop();
    if(auto* candidate=resume_.socket) {
        QObject::disconnect(candidate,nullptr,this,nullptr);
        candidate->abort();
        candidate->deleteLater();
        resume_={};
    }
    reconnectFailed_=failed;
    if(failed)emit changed();
}

bool DuelSession::reconnectDuel() {
    if(!canReconnect())return false;
    if(tipTimer_.isActive())clearReplyWait();
    reconnectFailed_=false;
    // srvpro 支持新连接接管原座位。先验证新线路，不主动向旧线路发送离房或投降。
    auto* candidate=new QTcpSocket(this);
    resume_.socket=candidate;
    candidate->setReadBufferSize(131074);
    connect(candidate,&QTcpSocket::connected,this,[this,candidate]{
        const auto bytes=handshake();
        if(candidate->write(bytes)!=bytes.size())cancelReconnect(true);
    });
    connect(candidate,&QTcpSocket::readyRead,this,&DuelSession::readReconnect);
    connect(candidate,&QTcpSocket::errorOccurred,this,[this]{cancelReconnect(true);});
    connect(candidate,&QTcpSocket::disconnected,this,[this]{cancelReconnect(true);});
    resumeTimeout_.start();
    candidate->connectToHost(address_,port_);
    emit changed();
    return true;
}

void DuelSession::readReconnect() {
    auto& r=resume_;
    r.incoming+=r.socket->readAll();
    try {
        while(r.incoming.size()>=2) {
            const auto size=qFromLittleEndian<quint16>(r.incoming.constData());
            if(!size)throw wire::Error("空帧");
            if(r.incoming.size()<size+2)return;
            const auto op=quint8(r.incoming[2]);
            const auto body=r.incoming.mid(3,size-1);
            r.incoming.remove(0,size+2);
            wire::Reader data(body);
            if(op==0x19 || op==0x22)continue;
            if(!r.submitted) {
                // 只向原房间的原座位交验 G1 的原始字节，不能用换备后的卡组或当前编辑稿。
                if(op==0x12 && body==roomInfo_)r.room=true;
                else if(op==0x13 && r.room && (data.u8()&15)==seat_){data.end();r.seat=true;}
                else if(op==0x20 && r.seat) {
                    const auto name=wire::text(data.take(40));
                    const int seat=data.u8();
                    if(data.left()==1 && data.u8()!=0)throw wire::Error("座位填充无效");
                    data.end();
                    if(seat>1)continue;
                    if(name.isEmpty() || name!=names_[seat])throw wire::Error("玩家不匹配");
                    r.names|=1<<seat;
                    if(r.names==3) {
                        const auto packet=wire::packet(2,initialDeck_);
                        if(r.socket->write(packet)!=packet.size())throw wire::Error("发送失败");
                        r.submitted=true;
                    }
                } else throw wire::Error("房间不匹配");
                continue;
            }
            if(op==0x20)continue;
            if(op==0x15 && !r.duel){data.end();r.duel=true;continue;}
            if(!r.duel)throw wire::Error("未恢复决斗席");
            if(op==1) {
                const int msg=data.u8();
                // RequestField 的 START 及一至两条 NEW_TURN 只用于指明视角和当前回合方。
                if(msg==4 && !r.start) {
                    r.snapshot.apply(body);
                    if(quint8(body[1])!=state_.perspectivePlayer || body.mid(11)!=QByteArray(8,0))
                        throw wire::Error("不是本局场面");
                    r.start=true;
                } else if(r.start && !r.field && (msg==40 || msg==41)) {
                    r.snapshot.apply(body);
                } else if(msg==162 && r.start && !r.field) {
                    const int player=r.snapshot.turnPlayer,phase=r.snapshot.phase;
                    r.snapshot=state_;
                    r.snapshot.apply(body);
                    r.snapshot.turnPlayer=player;
                    r.snapshot.phase=phase;
                    r.field=true;
                } else if(r.field && (msg==6 || msg==7 || msg==37 || msg==38 || msg==56)) {
                    r.snapshot.apply(body);
                    if(msg==56)r.receivedFieldMask=true;
                } else throw wire::Error("场面消息异常");
            } else if(r.field && op==0x18) {
                const int player=data.u8();
                data.u8();
                if(player>1)throw wire::Error("计时玩家无效");
                r.seconds[player]=data.u16();data.end();
                r.clocks|=1<<player;
                r.lastClock=player;
                // srvpro 消费 FIELD_FINISH，双方时间是场面刷新后的最后两帧。
                if(r.clocks==3){acceptReconnect();return;}
            } else if(r.field && op==0x30) {
                data.end();acceptReconnect();return;
            } else throw wire::Error("重连未完成");
        }
    } catch(const wire::Error&) {
        cancelReconnect(true);
    }
}

void DuelSession::acceptReconnect() {
    // 接管连接只有当前场面，即使未触发断开回调也可能缺少中间动作。
    if(chatClock_.isValid())replayRounds_.last().events.interrupt();
    resumeTimeout_.stop();
    auto& r=resume_;
    QObject::disconnect(socket_,nullptr,this,nullptr);
    socket_->abort();
    socket_->deleteLater();
    socket_=r.socket;
    QObject::disconnect(socket_,nullptr,this,nullptr);
    bindSocket();
    incoming_=std::move(r.incoming);
    const bool newTurn=state_.turnPlayer!=r.snapshot.turnPlayer || !state_.turn;
    const bool newPhase=state_.phase!=r.snapshot.phase;
    r.snapshot.resumeTurn(state_,r.receivedFieldMask);
    state_=std::move(r.snapshot);
    // 快照缺少断线期间的效果与召唤记录，不能用旧场面的抽卡来源推断新消息。
    stopShadow();journal_.resetDrawEffects();
    if(newTurn)journal_.record(QByteArray(1,40),state_,gameNumber_);
    if(newTurn || newPhase)journal_.record(QByteArray(1,41),state_,gameNumber_);
    timePlayer_=r.lastClock;
    for(int p:{0,1})if(r.clocks&(1<<p))timeLeft_[p]=r.seconds[p];
    const bool confirm=r.clocks&(1<<state_.perspectivePlayer);
    resume_={};
    clearReplyWait();
    presentationTimer_.stop();pendingPresentation_.clear();
    if(!pendingOverlayMoves_.isEmpty()) {
        pendingOverlayMoves_.clear();
        emit animationRequested({{"kind","overlayClear"},{"duration",0}});
    }
    clearRequest();lastPrompt_.clear();eventText_.clear();selectionHint_=chainCode_=0;summoning_=false;
    // 与观战切换快照共用复位入口。清掉旧实例的飞牌、LP 和公开卡，再处理同包新询问。
    emit replayReset();
    joined_=true;waiting_=timePlayer_>=0 && timePlayer_!=state_.perspectivePlayer;
    pendingTips_.clear();afterAutoTip_=false;
    status_=QStringLiteral("对战进行中");error_.clear();
    if(timePlayer_>=0)clockTimer_.start();
    if(confirm)send(0x15);
    emit stateChanged();
    emit changed();
    // 同一个 TCP 包尾部可能紧跟新的询问。只有新连接收到的询问可以回答。
    if(active_ && joined_)receive();
}
}
