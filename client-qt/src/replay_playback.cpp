#include "duel_session.h"
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QScopedValueRollback>
namespace sidera {
bool DuelSession::loadPractice(const QByteArray& cache,bool reset,bool animateOpening) {
    if(active_ && !practiceMode_)return false;
    try {
        wire::Reader r(cache);const auto magic=r.take(6);const bool delta=magic=="YQPD1\n";
        if((magic!="YQPR1\n" && !delta) || (reset && delta) || cache.size()>64*1024*1024)throw wire::Error("练习缓存格式错误");
        QList<QByteArray> frames;
        while(r.left()){auto frame=r.take(int(r.u32()));if(frame.isEmpty() || frames.size()>200000)throw wire::Error("练习事件无效");frames.append(frame);}
        if(frames.isEmpty() || (!delta && quint8(frames.first()[0])!=4) || (delta && !practiceMode_))throw wire::Error("缺少练习初始场面");
        const int begin=reset || delta?0:practiceFrames_;
        if(begin>frames.size())throw wire::Error("练习步骤不一致");
        if(reset) {
            if(practiceMode_ && !animateOpening) {
                // 撤销保持练习会话有效，只替换最终场面，避免短暂返回首页。
                presentationTimer_.stop();pendingPresentation_.clear();clearRequest();emit replayReset();
            } else leave();
            state_=DuelState{};state_.cardType=cardType;pendingOverlayMoves_.clear();messages_.clear();
            waiting_=false;eventText_.clear();selectionHint_=0;summoning_=false;chainCode_=0;lastPrompt_.clear();
            gameNumber_=0;matchWins_[0]=matchWins_[1]=matchDraws_=0;seat_=0;names_[0]=QStringLiteral("练习");names_[1]=QStringLiteral("机器人");
        }
        practiceMode_=active_=joined_=inDuel_=true;error_.clear();status_=QStringLiteral("自由练习");
        practiceFrames_=delta?practiceFrames_+int(frames.size()):int(frames.size());
        // 新开局也走消息队列，保证抽卡、准备、主要阶段依次展示；只有撤销才立即恢复。
        if(reset && !animateOpening) {
            const QScopedValueRollback<bool> presentation(presentationEnabled_,false);
            for(int i=0;i<frames.size();++i) {
                const int kind=quint8(frames[i][0]);
                if((kind>=10 && kind<=26) || kind==132 || (kind>=140 && kind<=143)) {
                    if(i==frames.size()-1)prompt(frames[i]);
                } else {state_.apply(frames[i]);updateEvent(frames[i]);}
            }
            gameNumber_=1;emit stateChanged();emit changed();
        } else {
            for(int i=begin;i<frames.size();++i)pendingPresentation_.append({1,frames[i]});
            drainPresentation();
        }
        return true;
    } catch(const std::exception& e){error_=QString::fromUtf8(e.what());emit changed();return false;}
}
// 录像状态不经过网络输入请求，所有交互响应已由后台规则引擎重放。
bool DuelSession::loadReplay(const QByteArray& cache) {
    if(active_)return false;
    try {
        if(cache.size()>64*1024*1024)throw wire::Error("录像缓存过大");
        wire::Reader r(cache);if(r.take(6)!="YGEC1\n")throw wire::Error("录像缓存格式错误");
        const auto metadata=QJsonDocument::fromJson(r.take(int(r.u32()))).object();const auto names=metadata["players"].toArray();
        if(names.size()!=2)throw wire::Error("录像玩家信息无效");
        QVector<QList<QByteArray>> steps;QVector<int> turnStarts;
        DuelState validation;validation.cardType=cardType;int frames=0;
        while(r.left()) {
            const auto bytes=r.take(int(r.u32()));if(bytes.isEmpty() || ++frames>200000)throw wire::Error("录像事件数量无效");
            validation.apply(bytes);
            const int kind=quint8(bytes[0]);
            if(kind!=6 || steps.isEmpty())steps.append(QList<QByteArray>{});
            // MSG_NEW_TURN 对应的播放步，从 1 开始计数。区域刷新合并在同一步内。
            if(kind==40)turnStarts.append(int(steps.size()));
            steps.last().append(bytes);
        }
        if(steps.isEmpty() || quint8(steps[0][0][0])!=4)throw wire::Error("录像缺少初始场面");
        replaySteps_=std::move(steps);replayTurnStarts_=std::move(turnStarts);
        names_[0]=names[0].toString();names_[1]=names[1].toString();
        active_=true;joined_=inDuel_=host_=ready_=siding_=false;seat_=7;roomMode_=0;gameNumber_=1;
        matchWins_[0]=matchWins_[1]=matchDraws_=0;timeLimit_=0;timePlayer_=-1;timeLeft_[0]=timeLeft_[1]=0;clockTimer_.stop();
        replayMode_=true;replayPlaying_=replayLength()>1;replayPerspective_=0;replayPosition_=0;state_={};state_.cardType=cardType;
        pendingOverlayMoves_.clear();presentationTimer_.stop();pendingPresentation_.clear();clearRequest();
        error_.clear();messages_.clear();chatMessages_.clear();chatEntries_.clear();waiting_=false;status_=QStringLiteral("录像回放");eventText_.clear();
        emit replayReset();stepReplay();return true;
    } catch(const std::exception& e){error_=QString::fromUtf8(e.what());emit changed();return false;}
}
void DuelSession::setReplaySpeed(double speed) {
    if(speed!=0.5 && speed!=1 && speed!=2 && speed!=4)return;
    replaySpeed_=speed;emit changed();
}
void DuelSession::playReplay(bool playing) {
    if(!replayMode_)return;
    if(playing && replayPosition_>=replayLength())seekReplay(1);
    replayPlaying_=playing && replayPosition_<replayLength();
    if(replayPlaying_)replayTimer_.start(1);else replayTimer_.stop();
    emit changed();
}
void DuelSession::setAnimationBusy(bool busy) {
    animationBusy_=busy;
    // 步间计时已到时由动画结束通知续播，避免高速播放每步额外轮询一帧。
    if(!busy && replayPlaying_ && !replayTimer_.isActive())replayTimer_.start(0);
}
void DuelSession::stepReplay() {
    if(!replayMode_)return;
    replayTimer_.stop();
    // QML 动画以渲染帧推进；计时器到期不代表最后一帧已经呈现。
    if(presentationEnabled_ && animationBusy_)return;
    if(replayPosition_>=replayLength()){playReplay(false);return;}
    const auto scaled=[speed=replaySpeed_](int ms){return qRound(ms/speed);};
    int duration=scaled(160);
    try {
        const auto& step=replaySteps_[replayPosition_++];
        const auto before=state_;
        for(const auto& message:step) {
            state_.apply(message);state_.perspectivePlayer=replayPerspective_;
        }
        const auto& message=step.first();const int kind=quint8(message[0]);
        updateEvent(message);playMessageSound(message);emit stateChanged();
        if(kind!=6)for(const auto& value:visualEvents(message,before)) {
            auto event=value.toMap();
            event["playbackRate"]=replaySpeed_;
            event["duration"]=scaled(event.value("duration").toInt());
            if(event.contains("delay"))event["delay"]=scaled(event.value("delay").toInt());
            duration=qMax(duration,event["duration"].toInt()+event.value("delay").toInt());
            emit animationRequested(event);
        }
        emit changed();
        if(replayPlaying_)replayTimer_.start(duration);
    } catch(const std::exception& e){replayPlaying_=false;error_=QString::fromUtf8(e.what());emit changed();}
}
void DuelSession::restoreReplayPosition(int position) {
    replayTimer_.stop();
    state_={};state_.cardType=cardType;pendingOverlayMoves_.clear();eventText_.clear();emit replayReset();
    for(int i=0;i<position;++i)for(const auto& message:replaySteps_[i])state_.apply(message);
    state_.perspectivePlayer=replayPerspective_;replayPosition_=position;
}
void DuelSession::seekReplay(int position) {
    if(!replayMode_)return;
    replayPlaying_=false;
    restoreReplayPosition(qBound(1,position,replayLength()));
    emit stateChanged();emit changed();
}
void DuelSession::seekReplayTurn(int turn) {
    if(!replayMode_ || turn<1 || turn>replayTurnCount())return;
    const int position=replayTurnStarts_[turn-1];
    if(!replayPlaying_) {seekReplay(position);return;}
    // 播放中让目标回合的提示和音效正常出现，跳过的步骤不触发演出。
    restoreReplayPosition(position-1);
    stepReplay();
}
void DuelSession::swapReplayView() {
    if(!replayMode_)return;
    // 视角只影响显示，清掉旧坐标的动画，保留当前步及下一步的播放计时。
    pendingOverlayMoves_.clear();eventText_.clear();emit replayReset();
    replayPerspective_^=1;
    state_.perspectivePlayer=replayPerspective_;
    emit stateChanged();emit changed();
}
}
