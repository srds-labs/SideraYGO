#include "duel_session.h"
#include <algorithm>

namespace sidera {

bool DuelSession::watchAvailable() const {
    return active_ && joined_ && inDuel_ && observer() && !practiceMode_ && !replayMode_
        && !watch_.syncing && !watch_.frames.isEmpty() && !resultPending_;
}

void DuelSession::clearWatch() {
    auto& w=watch_;
    if(!w.clock.isValid() && !w.syncing)return;
    const bool reset=w.syncing || bool(w.view);
    w.tick.stop();
    w.settle.stop();
    w.clock.invalidate();
    w.frames.clear();
    w.chat.clear();
    w.turns.clear();
    w.view.reset();
    w.syncing=w.snapshot=w.playing=w.flushing=false;
    w.waitingForFrame=w.holdingResult=false;
    w.clockMask=w.bytes=w.cursor=w.chatCursor=w.liveChatCursor=w.position=0;
    if(reset) {
        emit replayReset();
        emit stateChanged();
        emit duelHistoryChanged();
    }
    emit watchChanged();
}

// 第 0 步是收到的初始场面。计时、等待、属性刷新及内部提示随同前一步还原。
static bool watchAction(const QByteArray& body) {
    if(body.isEmpty())return false;
    const int msg=quint8(body[0]);
    return msg && msg!=3 && msg!=4 && msg!=6 && msg!=7 && msg!=162
        && !(msg==2 && body.size()>1 && (body[1]==1 || body[1]==3));
}

void DuelSession::recordWatch(const QByteArray& body) {
    auto& w=watch_;
    // 限制异常长局的内存用量。超限只关闭回看，不中断观战。
    if(w.frames.size()>=65536 || w.bytes+body.size()>16*1024*1024) {
        clearWatch();
        return;
    }
    const int msg=body.isEmpty()?0:quint8(body[0]);
    if(msg==162) {
        w.snapshot=true;
        w.clockMask=0;
    }
    const bool visible=watchAction(body);
    const int step=watchLength()+int(visible);
    if(msg==40)w.turns.append(step);
    w.frames.append(WatchFrame{step,body,timePlayer_,{timeLeft_[0],timeLeft_[1]}});
    w.bytes+=int(body.size());
    if(msg==4) {
        // 进入下一局时，不能把上一局聊天归入新一局开局。
        if(gameNumber_>1) {
            chatOffset_+=int(chatEntries_.size());
            chatEntries_.clear();
            chatMessages_.clear();
        }
        for(const auto& line:std::as_const(chatEntries_))w.chat.append(WatchChat{0,line});
        w.liveChatCursor=int(w.chat.size());
    } else if(visible)showWatchChat();
    if(w.syncing) {
        // 优先使用 FIELD_FINISH 或场面后的双时钟；部分服务器只发普通消息流。
        w.settle.start(int(std::clamp<qint64>(3000-w.clock.elapsed(),0,200)));
    } else if(visible || msg==4)emit watchChanged();
}

void DuelSession::recordWatchChat(const QVariant& entry) {
    auto& w=watch_;
    const int bytes=int(entry.toMap()["text"].toString().size())*2+128;
    if(w.chat.size()>=8192 || w.bytes+bytes>16*1024*1024) {
        clearWatch();
        return;
    }
    w.bytes+=bytes;
    int step=watchLength();
    // 同一批网络消息里，前几步可能仍在播放。不要让之后的发言抢在这些动作前面。
    for(const auto& packet:std::as_const(pendingPresentation_))
        if(packet.first==1 && watchAction(packet.second))++step;
    w.chat.append(WatchChat{step,entry});
}

void DuelSession::showWatchChat() {
    auto& w=watch_;
    while(w.liveChatCursor<w.chat.size() && w.chat[w.liveChatCursor].step<=watchLength()) {
        appendChat(w.chat[w.liveChatCursor++].entry);
        if(!skipWatchPresentation())emit soundRequested("chatmessage");
    }
}

void DuelSession::finishWatchSync() {
    auto& w=watch_;
    if(!w.syncing || w.frames.isEmpty())return;
    w.settle.stop();
    w.syncing=false;
    if(w.snapshot) {
        for(auto& frame:w.frames)frame.step=0;
        for(auto& line:w.chat)line.step=0;
        w.turns.clear();
    }
    // 天梯中途入场优先播放本局已下发的历史。只有快照时没有更早的动作。
    if(arenaDuel_ && wantObserver_ && watchLength()>0 && watchAvailable()) {
        seekWatch(0);
        playWatch(true);
        return;
    }
    emit stateChanged();
    emit changed();
    emit replayReset();
    emit watchChanged();
}

void DuelSession::flushWatch() {
    // 跳转前把尚未播放的网络消息直接结算到实时场面，取消本地展示，不发送响应。
    if(request_.value("localOnly").toBool())clearRequest();
    presentationTimer_.stop();
    waitingForLanding_=false;
    watch_.flushing=true;
    if(!watch_.holdingResult && !pendingPresentation_.isEmpty())drainPresentation();
    watch_.flushing=false;
}

void DuelSession::watchLatest() {
    if(!watchAvailable())return;
    watch_.holdingResult=false;
    flushWatch();
    if(!watchAvailable())return;
    watch_.view.reset();
    watch_.playing=watch_.waitingForFrame=false;
    watch_.tick.stop();
    pendingOverlayMoves_.clear();
    returningDeckCards_=false;
    emit replayReset();
    emit stateChanged();
    emit duelHistoryChanged();
    emit changed();
    emit watchChanged();
}

void DuelSession::seekWatch(int step) {
    if(!watchAvailable())return;
    step=qBound(0,step,watchLength());
    flushWatch();
    if(!watchAvailable())return;
    auto& w=watch_;
    w.playing=w.waitingForFrame=false;
    w.tick.stop();
    w.position=step;
    // 只读游标没有网络连接，也不启用录像的双方可见视角。
    w.view=std::make_unique<DuelSession>();
    auto& view=*w.view;
    connect(&view,&DuelSession::soundRequested,this,&DuelSession::soundRequested);
    view.cardName=cardName;
    view.description=description;
    view.cardType=cardType;
    view.state_.cardType=cardType;
    view.materialInfo=materialInfo;
    view.hintDescription=hintDescription;
    view.victoryReason=victoryReason;
    view.counterName=counterName;
    view.quickAnimation=quickAnimation;
    view.drawSingleChain=drawSingleChain;
    view.roomMode_=roomMode_;
    view.gameNumber_=gameNumber_;
    view.watchers_=watchers_;
    view.timeLimit_=timeLimit_;
    view.matchDraws_=matchDraws_;
    for(int i=0;i<2;++i) {
        view.names_[i]=names_[i];
        view.matchWins_[i]=matchWins_[i];
    }
    w.cursor=w.chatCursor=0;
    view.chatOffset_=chatOffset_+int(chatEntries_.size())-w.liveChatCursor;
    emit replayReset();
    advanceWatch(w.position,false);
    emit watchChanged();
}

int DuelSession::advanceWatch(int target,bool animate) {
    auto& w=watch_;
    auto& view=*w.view;
    int delay=0;
    try {
        while(w.cursor<w.frames.size() && w.frames[w.cursor].step<=target) {
            const auto& head=w.frames[w.cursor];
            const auto before=view.state_;
            // 同一步的同步帧也必须按原顺序应用，但不单独播放或等待。
            while(w.cursor<w.frames.size() && w.frames[w.cursor].step==head.step) {
                const auto& body=w.frames[w.cursor++].body;
                if(body.isEmpty())continue;
                view.state_.apply(body);
                view.updateEvent(body,&before);
                if(body[0]==3)view.waiting_=true;
                else if(body[0]==4)view.waiting_=false;
            }
            if(animate && head.step==target && !head.body.isEmpty()) {
                const int next=w.cursor<w.frames.size()?quint8(w.frames[w.cursor].body[0]):0;
                delay=replayGap(head.body,next);
                view.playMessageSound(head.body);
                emit stateChanged();
                for(const auto& event:view.visualEvents(head.body,before)) {
                    const auto row=event.toMap();
                    delay=qMax(delay,row.value("hold",row.value("duration")).toInt()+row.value("delay").toInt());
                    emit animationRequested(row);
                }
            }
        }
    } catch(const wire::Error&) {
        watchLatest();
        return 0;
    }
    if(w.cursor) {
        const auto& last=w.frames[w.cursor-1];
        view.timePlayer_=last.player;
        for(int i=0;i<2;++i)view.timeLeft_[i]=last.seconds[i];
    }
    while(w.chatCursor<w.chat.size() && w.chat[w.chatCursor].step<=target)
        view.appendChat(w.chat[w.chatCursor++].entry);
    if(!animate)emit stateChanged();
    emit duelHistoryChanged();
    emit changed();
    return delay;
}

void DuelSession::playWatch(bool play) {
    if(!watchAvailable())return;
    auto& w=watch_;
    if(!play && !w.view) {
        flushWatch();
        seekWatch(watchLength());
        return;
    }
    if(!w.view || play==w.playing)return;
    w.waitingForFrame=false;
    w.playing=play;
    if(play)w.tick.start(160);
    else {
        w.tick.stop();
        emit replayReset();
    }
    emit watchChanged();
}

void DuelSession::tickWatch() {
    auto& w=watch_;
    if(!w.playing || !w.view)return;
    // 像录像一样等动画落地，玩家思考期间的空白不占步，也没有额外延时。
    // 窗口最小化或离屏时可能没有 frameSwapped。沿用联机落地等待的上限。
    if(presentationEnabled_ && animationBusy_ && !w.waitingForFrame) {
        w.waitingForFrame=true;
        w.tick.start(250);
        return;
    }
    w.waitingForFrame=false;
    if(w.position>=watchLength()){watchLatest();return;}
    const int delay=advanceWatch(++w.position,true);
    if(w.playing && w.view)w.tick.start(delay);
    emit watchChanged();
}
}
