#include "duel_session.h"
#include <algorithm>

namespace sidera {

bool DuelSession::watchAvailable() const {
    return active_ && joined_ && inDuel_ && observer() && !practiceMode_ && !replayMode_
        && !watch_.syncing && !watch_.frames.isEmpty() && !resultPending_;
}

int DuelSession::watchDuration() const {
    if(!watch_.clock.isValid())return 0;
    return watch_.offset+int(watch_.clock.elapsed());
}

void DuelSession::clearWatch() {
    auto& w=watch_;
    if(!w.clock.isValid() && !w.syncing)return;
    const bool reset=w.syncing || bool(w.view);
    w.tick.stop();
    w.settle.stop();
    w.clock.invalidate();
    w.frames.clear();
    w.turns.clear();
    w.view.reset();
    w.syncing=w.snapshot=w.playing=w.flushing=false;
    w.clockMask=w.bytes=w.cursor=w.offset=w.position=0;
    if(reset) {
        emit replayReset();
        emit stateChanged();
        emit duelHistoryChanged();
    }
    emit watchChanged();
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
    // 初次同步的历史帧没有原始时间戳，按可见动作给回看分配间距。
    // 场面快照的空牌堆、回合定位和查询帧在同一时刻还原。
    if(w.syncing && !w.snapshot && msg && msg!=4 && msg!=6 && msg!=7 && msg!=3)
        w.offset+=350;
    const int ms=w.syncing?w.offset:watchDuration();
    if(msg==40)w.turns.append(ms);
    w.frames.append(WatchFrame{ms,body,timePlayer_,{timeLeft_[0],timeLeft_[1]}});
    w.bytes+=int(body.size());
    if(w.syncing) {
        // 优先使用 FIELD_FINISH 或场面后的双时钟；部分服务器只发普通消息流。
        w.settle.start(int(std::clamp<qint64>(3000-w.clock.elapsed(),0,200)));
    } else if(!w.tick.isActive()) {
        w.tick.start(250);
        emit watchChanged();
    }
}

void DuelSession::finishWatchSync() {
    auto& w=watch_;
    if(!w.syncing || w.frames.isEmpty())return;
    w.settle.stop();
    w.syncing=false;
    if(w.snapshot) {
        for(auto& frame:w.frames)frame.ms=0;
        w.offset=0;
        w.turns.clear();
    }
    w.clock.restart();
    w.tick.start(250);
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
    if(!pendingPresentation_.isEmpty())drainPresentation();
    watch_.flushing=false;
}

void DuelSession::watchLatest() {
    if(!watchAvailable())return;
    flushWatch();
    if(!watchAvailable())return;
    watch_.view.reset();
    watch_.playing=false;
    watch_.tick.setInterval(250);
    pendingOverlayMoves_.clear();
    returningDeckCards_=false;
    emit replayReset();
    emit stateChanged();
    emit duelHistoryChanged();
    emit changed();
    emit watchChanged();
}

void DuelSession::seekWatch(int ms) {
    if(!watchAvailable())return;
    ms=qBound(0,ms,watchDuration());
    flushWatch();
    if(!watchAvailable())return;
    auto& w=watch_;
    w.playing=false;
    w.tick.setInterval(250);
    w.position=qMax(0,ms);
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
    w.cursor=0;
    emit replayReset();
    advanceWatch(w.position,false);
    emit watchChanged();
}

void DuelSession::advanceWatch(int target,bool animate) {
    auto& w=watch_;
    auto& view=*w.view;
    bool updated=false;
    try {
        while(w.cursor<w.frames.size() && w.frames[w.cursor].ms<=target) {
            const auto& frame=w.frames[w.cursor++];
            const auto& body=frame.body;
            if(body.isEmpty())continue; // 计时同步
            const auto before=view.state_;
            view.state_.apply(body);
            view.updateEvent(body,&before);
            if(body[0]==3)view.waiting_=true;
            if(animate) {
                emit stateChanged();
                view.playMessageSound(body);
                for(const auto& event:view.visualEvents(body,before))
                    emit animationRequested(event.toMap());
            }
            updated=true;
        }
    } catch(const wire::Error&) {
        watchLatest();
        return;
    }
    const int clockBefore=view.timePlayer_<0?-1:view.timeLeft_[view.timePlayer_];
    if(w.cursor) {
        const auto& last=w.frames[w.cursor-1];
        view.timePlayer_=last.player;
        for(int i=0;i<2;++i)
            view.timeLeft_[i]=qMax(0,last.seconds[i]-(last.player==i?(target-last.ms)/1000:0));
    }
    if(!animate)emit stateChanged();
    if(updated || !animate)emit duelHistoryChanged();
    if(updated || !animate || (view.timePlayer_>=0 && view.timeLeft_[view.timePlayer_]!=clockBefore))
        emit changed();
}

void DuelSession::playWatch(bool play) {
    if(!watchAvailable())return;
    auto& w=watch_;
    if(!play && !w.view) {
        seekWatch(watchDuration());
        return;
    }
    if(!w.view || play==w.playing)return;
    w.playing=play;
    w.playback.start();
    w.tick.setInterval(play?33:250);
    if(!play)emit replayReset();
    emit watchChanged();
}

void DuelSession::tickWatch() {
    auto& w=watch_;
    if(w.playing && w.view) {
        w.position+=int(w.playback.restart());
        if(w.position>=watchDuration()){watchLatest();return;}
        advanceWatch(w.position,true);
    }
    emit watchChanged();
}
}
