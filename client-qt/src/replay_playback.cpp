#include "duel_session.h"
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QSignalBlocker>
namespace sidera {
namespace {
QByteArray cachedFrame(wire::Reader& input,QList<quint32>& sources) {
    auto frame=input.take(int(input.u32()));
    if(frame.size()>=3 && frame[0]==90) {
        const int size=3+4*quint8(frame[2]);
        // 旧缓存没有来源字段。剥离后继续用相同的原始消息校验与播放流程。
        const bool annotated=frame.size()==size+8 && frame.mid(size,4)=="DSRC";
        sources.append(annotated?wire::Reader(frame.last(4)).u32():0u);
        if(annotated)frame.truncate(size);
    }
    return frame;
}
}
void DuelSession::restorePractice(const QList<QByteArray>& frames,const QList<QByteArray>& history) {
    // 引擎完整缓存中的每道旧问题对应一次实际响应（包括自动回答）。只恢复选择产生的状态，
    // 不调用 answer，不向界面发布中间问题，也不增加撤销点。
    const QSignalBlocker silent(this);
    gameNumber_=1;
    qsizetype answered=0;
    QVariantMap zone;
    QVariantList picks;
    for(int i=0;i<frames.size();++i) {
        const bool current=i==frames.size()-1;
        const auto& frame=frames[i];
        if(frame.startsWith(wire::restrictionHeader)) {state_.applyCached(frame);continue;}
        if(!prompt(frame,current?PromptMode::Restore:PromptMode::History)) {
            state_.apply(frame);
            if(takeoverMode_)state_.perspectivePlayer=seat_;
            updateEvent(frame);
            continue;
        }
        const int kind=requestMessage_;
        if(kind!=26)picks.clear();
        else if(!picks.isEmpty()) {
            QSet<int> selected;
            for(const auto& value:request_.value("options").toList()) {
                const auto item=value.toMap();
                if(item.value("alreadySelected").toBool())selected.insert(item.value("instance").toInt());
            }
            picks.removeIf([&](const QVariant& pick){return !selected.contains(pick.toMap().value("instance").toInt());});
        }
        if(current) {
            if(kind==19 && !zone.isEmpty())request_.insert("restoredZone",zone);
            if(kind==26)request_.insert("restoredPicks",picks);
            break;
        }
        if(answered>=history.size())throw wire::Error("练习响应记录缺失");
        const auto& response=history[answered++];
        zone.clear();
        if(kind!=11 && kind!=12 && kind!=14 && kind!=16 && kind!=18 && kind!=26)continue;
        // 逐张选择也按 cards 编码，单个选项前还有一字节张数。
        if(kind==26 && (response.size()!=2 || response[0]!=1))continue;
        const auto index=responses_.indexOf(kind==26?response.mid(1):response);
        if(index<0)continue; // 取消、结束或多格选择没有单个对应选项。
        const auto choice=request_.value("options").toList().at(index).toMap();
        rememberActivation(choice);
        if(kind==11 || kind==26)nextSynchro_=summonStep(choice);
        if(kind==14)state_.selectChainOption(choice.value("player").toInt(),choice.value("descriptionId").toUInt());
        if(kind==18 && choice.value("location").toInt()==4)
            zone={{"player",choice.value("relativePlayer")},{"location",4},{"sequence",choice.value("sequence")}};
        if(kind==26) {
            const int id=choice.value("instance").toInt();
            if(!id)continue;
            const bool material=request_.contains("materialHint") || (!picks.isEmpty() && picks.last().toMap().value("material").toBool());
            picks.removeIf([id](const QVariant& pick){return pick.toMap().value("instance").toInt()==id;});
            if(!choice.value("alreadySelected").toBool())
                picks.append(QVariantMap{{"instance",id},{"material",material}});
        }
    }
    if(answered!=history.size())throw wire::Error("练习响应步骤不一致");
}
bool DuelSession::loadPractice(const QByteArray& cache,bool reset,bool animateOpening,const QList<QByteArray>& simulatedSums,
                               const QList<QByteArray>& history,const QVariantMap& takeover) {
    if(active_ && !practiceMode_ && !(replayMode_ && !takeover.isEmpty()))return false;
    try {
        wire::Reader r(cache);const auto magic=r.take(6);const bool delta=magic=="YQPD1\n";
        if((magic!="YQPR1\n" && !delta) || (reset && delta) || cache.size()>64*1024*1024)throw wire::Error("练习缓存格式错误");
        QList<QByteArray> frames;
        QList<quint32> sources;
        while(r.left()){auto frame=cachedFrame(r,sources);if(frame.isEmpty() || frames.size()>200000)throw wire::Error("练习事件无效");frames.append(frame);}
        if(frames.isEmpty() || (!delta && quint8(frames.first()[0])!=4) || (delta && !practiceMode_))throw wire::Error("缺少练习初始场面");
        const int begin=reset || delta?0:practiceFrames_;
        if(begin>frames.size())throw wire::Error("练习步骤不一致");
        if(reset) {
            const auto players=takeover.value("players").toJsonArray();
            const int perspective=takeover.value("perspective").toInt();
            if(!takeover.isEmpty() && ((players.size()!=2 && players.size()!=4) || perspective<0 || perspective>1))
                throw wire::Error("接管玩家信息无效");
            if(practiceMode_ || replayMode_) {
                // 撤销和重新开始都在原牌桌上进行，避免闪回首页。
                presentationTimer_.stop();pendingPresentation_.clear();clearRequest();emit replayReset();
            } else leave();
            replayTimer_.stop();replayMode_=replayPlaying_=false;
            takeoverMode_=!takeover.isEmpty();
            state_=DuelState{};state_.cardType=cardType;state_.restrictionLookup=restrictionLookup;pendingOverlayMoves_.clear();messageOffset_=0;messages_.clear();
            waiting_=false;eventText_.clear();selectionHint_=0;summoning_=false;chainCode_=0;lastPrompt_.clear();
            gameNumber_=0;matchWins_[0]=matchWins_[1]=matchDraws_=0;seat_=0;names_[0]=QStringLiteral("练习");names_[1]=QStringLiteral("机器人");
            roomMode_=0;
            if(takeoverMode_) {
                seat_=perspective;
                roomMode_=players.size()==4?2:0;
                for(int i=0;i<seatCount();++i)names_[i]=players.at(i).toString();
            }
            state_.perspectivePlayer=seat_;
        }
        if(reset)drawIndex_=0;
        if(delta)drawSources_.append(sources);
        else drawSources_=std::move(sources);
        practiceSums_=simulatedSums;
        practiceMode_=active_=joined_=inDuel_=true;error_.clear();status_=takeoverMode_?QStringLiteral("录像接管"):QStringLiteral("自由练习");
        practiceFrames_=delta?practiceFrames_+int(frames.size()):int(frames.size());
        // 新开局也走消息队列，保证抽卡、准备、主要阶段依次展示；只有撤销才立即恢复。
        if(reset && !animateOpening) {
            restorePractice(frames,history);
            emit stateChanged();emit requestChanged();emit changed();
        } else {
            for(int i=begin;i<frames.size();++i)pendingPresentation_.append({1,frames[i]});
            drainPresentation();
        }
        return true;
    } catch(const std::exception& e){error_=QString::fromUtf8(e.what());emit changed();return false;}
}
// 录像状态不经过网络输入请求，所有交互响应已由后台规则引擎重放。
bool DuelSession::loadReplay(const QByteArray& cache,int position,int perspective,bool includeChat) {
    if(active_ && !(takeoverMode_ && position>0))return false;
    try {
        if(cache.size()>64*1024*1024)throw wire::Error("录像缓存过大");
        wire::Reader r(cache);if(r.take(6)!="YGEC1\n")throw wire::Error("录像缓存格式错误");
        const auto metadata=QJsonDocument::fromJson(r.take(int(r.u32()))).object();const auto names=metadata["players"].toArray();
        if(names.size()!=2 && names.size()!=4)throw wire::Error("录像玩家信息无效");
        const auto chat=includeChat?metadata["chat"].toArray():QJsonArray{};
        ChatAnchor anchor;
        QHash<quint64,int> positions;
        QVector<ReplayStep> steps;QVector<int> turnStarts;
        int sourceStep=0;
        DuelState validation;validation.cardType=cardType;int frames=0;
        QList<quint32> sources;
        while(r.left()) {
            const auto bytes=cachedFrame(r,sources);if(bytes.isEmpty() || ++frames>200000)throw wire::Error("录像事件数量无效");
            validation.applyCached(bytes);
            if(bytes.startsWith(wire::restrictionHeader)) {
                if(steps.isEmpty())throw wire::Error("限制快照缺少初始场面");
                steps.last().frames.append(bytes);continue;
            }
            const int kind=quint8(bytes[0]);
            if(kind==161 && names.size()!=4)throw wire::Error("录像换人信息无效");
            if(kind!=6)++sourceStep;
            // 内部描述和选取提示不产生独立画面。保留消息和后续区域刷新，
            // 与前一步一同应用，不改变引擎缓存和接管标记的原始编号。
            // 换人紧随新回合，跳转和播报回合时就应看到新上场的成员及手牌。
            const bool swap=kind==161 && !steps.isEmpty() && steps.last().frames.first()[0]==40;
            const bool internal=swap || (kind==2 && (bytes[1]==1 || bytes[1]==3));
            if(steps.isEmpty() || (kind!=6 && !internal))steps.append(ReplayStep{sourceStep,{}});
            // MSG_NEW_TURN 对应的播放步，从 1 开始计数。区域刷新合并在同一步内。
            if(kind==40)turnStarts.append(int(steps.size()));
            if(!chat.isEmpty() && anchor.advance(kind))positions.insert(anchor.key(),int(steps.size()));
            if(swap)steps.last().sourceStep=sourceStep;
            steps.last().frames.append(bytes);
        }
        if(steps.isEmpty() || quint8(steps.first().frames.first()[0])!=4)throw wire::Error("录像缺少初始场面");
        if(position<0 || position>steps.size() || perspective<0 || perspective>1)throw wire::Error("录像位置无效");
        replayChat_.clear();chatCursor_=0;
        int previous=1;
        for(const auto& value:chat) {
            const auto line=value.toArray();
            const bool spectator=line.size()==8 && line[4].toInt(-1)==7 && line[7].isString();
            if(!spectator && line.size()!=7)continue;
            const auto observer=spectator?line[7].toString():QString();
            if(observer.size()>19 || observer!=observer.trimmed() || observer.contains('$'))continue;
            ChatAnchor a{line[0].toInt(-1),line[1].toInt(-1),line[2].toInt(-1),line[3].toInt(-1)};
            const int player=line[4].toInt(-1);
            const auto text=line[6].toString();
            if(a.turn<0 || a.turn>200000 || a.phase<0 || a.phase>65535 || a.kind<0 || a.kind>255 ||
                a.ordinal<1 || a.ordinal>200000 || player<0 || (!spectator && player>=names.size()) || text.isEmpty() || text.size()>255)continue;
            // 缺少同步事件时退回同阶段或同回合，绝不跨越到下一回合或打乱发言顺序。
            int step=positions.value(a.key());
            if(!step && a.phase>0){a.kind=41;a.ordinal=1;step=positions.value(a.key());}
            if(!step && a.turn>0)step=turnStarts.value(a.turn-1);
            previous=qMax(previous,step);
            replayChat_.append({previous,player,text,observer});
        }
        practiceMode_=takeoverMode_=false;
        videoDelay_=-1;
        drawSources_=std::move(sources);drawIndex_=0;
        replayWinner_=validation.winner;
        replaySteps_=std::move(steps);replayTurnStarts_=std::move(turnStarts);
        roomMode_=names.size()==4?2:0;
        for(int i=0;i<seatCount();++i)names_[i]=names[i].toString();
        active_=true;joined_=inDuel_=host_=ready_=siding_=false;seat_=7;gameNumber_=1;
        matchWins_[0]=matchWins_[1]=matchDraws_=0;timeLimit_=0;timePlayer_=-1;timeLeft_[0]=timeLeft_[1]=0;clockTimer_.stop();
        replayMode_=true;replayPlaying_=replayLength()>1;replayPerspective_=0;replayPosition_=0;state_={};state_.cardType=cardType;state_.restrictionLookup=restrictionLookup;
        pendingOverlayMoves_.clear();presentationTimer_.stop();pendingPresentation_.clear();clearRequest();
        error_.clear();messageOffset_=chatOffset_=0;messages_.clear();chatMessages_.clear();chatEntries_.clear();chatNotice_.clear();waiting_=false;status_=QStringLiteral("录像回放");eventText_.clear();
        if(position>0) {
            replayPlaying_=false;replayPerspective_=perspective;restoreReplayPosition(position);
            emit stateChanged();emit changed();
        } else {emit replayReset();stepReplay();}
        return true;
    } catch(const std::exception& e){error_=QString::fromUtf8(e.what());emit changed();return false;}
}
void DuelSession::setReplaySpeed(double speed) {
    if(speed!=0.5 && speed!=1 && speed!=1.5 && speed!=2 && speed!=4)return;
    replaySpeed_=speed;emit changed();
}
void DuelSession::playReplay(bool playing) {
    if(!replayMode_)return;
    if(playing && replayPosition_>=replayLength())seekReplay(1);
    // 再次切换播放状态时，旧的单步请求不跨操作延续。
    pendingReplayStep_=false;
    replayPlaying_=playing && replayPosition_<replayLength();
    if(replayPlaying_)replayTimer_.start(1);else replayTimer_.stop();
    emit changed();
}
void DuelSession::setAnimationBusy(bool busy) {
    animationBusy_=busy;
    if(!busy && waitingForLanding_ && presentationTimer_.isActive()) {
        waitingForLanding_=false;
        presentationTimer_.start(0);
    }
    // 步间计时已到时由动画结束通知续播，避免高速播放每步额外轮询一帧。
    if(!busy && watch_.playing && watch_.waitingForFrame)watch_.tick.start(0);
    if(!busy && (replayPlaying_ || pendingReplayStep_) && videoDelay_<0 && !replayTimer_.isActive())
        replayTimer_.start(0);
}
void DuelSession::scheduleReplayStep(int ms) {
    if(videoDelay_>=0)videoDelay_=ms;
    else replayTimer_.start(ms);
}
// 离屏视频用帧时间推进。在起点前一帧恢复场面，裁掉终点之后的消息，
// 使连续移动的批量播放也不会跨出选段。只在独立导出进程使用。
bool DuelSession::prepareVideoRange(int first,int last,int perspective) {
    if(!replayMode_ || first<1 || last<first || last>replayLength() || (perspective!=0 && perspective!=1))return false;
    // 只裁剪独立导出进程内的副本，编码重试继续使用相同区间。
    replayChat_.removeIf([=](const ReplayLine& line){return line.step<first || line.step>last;});
    replaySteps_.resize(last);
    while(!replayTurnStarts_.isEmpty() && replayTurnStarts_.last()>last)replayTurnStarts_.removeLast();
    replayPerspective_=perspective;
    videoDelay_=0;
    animationBusy_=false;
    replayPlaying_=true;
    restoreReplayPosition(first-1);
    emit stateChanged();emit changed();
    return true;
}
int DuelSession::advanceVideoStep() {
    if(videoDelay_<0 || !replayPlaying_ || replayPosition_>=replayLength())return -1;
    if(presentationEnabled_ && animationBusy_)return 0;
    stepReplay();
    return error_.isEmpty()?videoDelay_:-1;
}
int DuelSession::replayGap(const QByteArray& message,int next) {
    const int kind=quint8(message[0]);
    // 同一叠内的排序刷新仍保留原步号，整组回收后不为每张再停一次。
    int gap=kind==50 && message.size()==17 && message[6]==1 && message[10]==1 && message[5]==message[9] ? 0 : 160;
    // 盖放动作已经落地，紧随的公开直接在原位翻牌。
    if(kind==54 && next==31)gap=0;
    else if(kind==70)gap=340; // 发动及入链轨迹
    else if(kind==75 || kind==76)gap=380; // 无效结果
    else if(kind==61 || kind==63 || kind==65 || kind==71)gap=80; // 前一动作已演出
    return gap;
}
void DuelSession::stepReplay() {
    if(!replayMode_)return;
    replayTimer_.stop();
    // QML 动画以渲染帧推进；计时器到期不代表最后一帧已经呈现。
    if(presentationEnabled_ && animationBusy_) {
        // 手动单步先暂停自动播放。当前动作完成后补这一步，不推进整批，也不进入自动播放。
        pendingReplayStep_=!replayPlaying_ && videoDelay_<0 && replayPosition_<replayLength();
        return;
    }
    pendingReplayStep_=false;
    if(replayPosition_>=replayLength()){playReplay(false);return;}
    const auto scaled=[speed=replaySpeed_](int ms){return qRound(ms/speed);};
    try {
        if(replayPlaying_ && presentMoveBatch())return;
        const auto& step=replaySteps_[replayPosition_++].frames;
        const auto before=state_;
        for(const auto& message:step) {
            state_.applyCached(message);state_.perspectivePlayer=replayPerspective_;
        }
        const auto& message=step.first();const int kind=quint8(message[0]);
        syncReplayChat();
        updateEvent(message);playMessageSound(message);emit stateChanged();
        const int next=replayPosition_<replayLength()?quint8(replaySteps_[replayPosition_].frames.first()[0]):0;
        const int gap=replayGap(message,next);
        int duration=scaled(gap);
        if(kind!=6)for(const auto& value:visualEvents(message,before)) {
            auto event=value.toMap();
            event["playbackRate"]=replaySpeed_;
            event["duration"]=scaled(kind==5 ? 1500 : event.value("duration").toInt());
            if(event.contains("delay"))event["delay"]=scaled(event.value("delay").toInt());
            const int hold=event.value("handActivation").toBool() ? scaled(event["hold"].toInt()) : event["duration"].toInt();
            duration=qMax(duration,hold+event.value("delay").toInt());
            emit animationRequested(event);
        }
        emit changed();
        if(replayPlaying_)scheduleReplayStep(duration);
    } catch(const std::exception& e){replayPlaying_=false;error_=QString::fromUtf8(e.what());emit changed();}
}
void DuelSession::restoreReplayPosition(int position) {
    drawIndex_=0;
    replayTimer_.stop();
    state_={};state_.cardType=cardType;state_.restrictionLookup=restrictionLookup;pendingOverlayMoves_.clear();eventText_.clear();emit replayReset();
    // 拖动松开后只重建一次场面和公开记录，不重放音效或动画。
    messages_.clear();messageOffset_=0;chainCode_=0;
    for(int i=0;i<position;++i) {
        const auto& step=replaySteps_[i].frames;
        for(const auto& message:step)state_.applyCached(message);
        state_.perspectivePlayer=replayPerspective_;
        try {updateEvent(step.first());}
        catch(const wire::Error&) {
            // 场面已通过载入校验，缺失的附加提示不能让一次定位退出客户端。
            eventText_.clear();
        }
    }
    eventText_.clear();replayPosition_=position;
    syncReplayChat(true);
}
QStringList DuelSession::replayObservers(int first,int last) const {
    QStringList result;
    QSet<QString> seen;
    for(const auto& line:replayChat_) {
        if(line.step>last)break;
        if(line.step<first || line.observer.isEmpty() || seen.contains(line.observer))continue;
        seen.insert(line.observer);
        result.append(line.observer);
    }
    return result;
}
void DuelSession::syncReplayChat(bool reset) {
    if(reset) {
        chatCursor_=chatOffset_=0;
        chatMessages_.clear();chatEntries_.clear();
    }
    while(chatCursor_<replayChat_.size() && replayChat_[chatCursor_].step<=replayPosition_) {
        const auto& line=replayChat_[chatCursor_++];
        if(line.player==7) {
            const auto author=line.observer.isEmpty()?QStringLiteral("观战者"):line.observer;
            QVariantMap entry{{"author",author},{"text",line.text},{"seat",7},{"self",false},
                {"side","observer"},{"role",QStringLiteral("观战")}};
            if(!line.observer.isEmpty())entry["observerAccount"]=line.observer;
            chatMessages_.append(author+QStringLiteral("：")+line.text);
            chatEntries_.append(entry);
            continue;
        }
        const bool own=(tagDuel()?line.player/2:line.player)==replayPerspective_;
        const auto& name=names_[line.player];
        chatMessages_.append(name+QStringLiteral("：")+line.text);
        chatEntries_.append(QVariantMap{{"author",name},{"text",line.text},{"seat",line.player},{"self",own},
            {"side",own?"own":"opponent"},{"role",own?QStringLiteral("我方"):QStringLiteral("对方")}});
    }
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
void DuelSession::recordReplayEvent(const QByteArray& message,quint32 source) {
    // 两个视角共用双方当时已知的信息，只交换我方和对方的归属。
    auto view=state_.replayHistoryView();
    journal_.record(message,view,gameNumber_,nullptr,source);
    view.perspectivePlayer^=1;
    otherReplayJournal_.record(message,view,gameNumber_,nullptr,source);
}
void DuelSession::swapTakeoverView() {
    if(!takeoverMode_)return;
    state_.perspectivePlayer^=1;seat_=state_.perspectivePlayer;
    std::swap(journal_,otherReplayJournal_);journal_.takeChange();
    // 协议中的 player 和响应字节保持原样，只翻转界面相对归属。
    const auto flip=[](const auto& self,QVariant value)->QVariant {
        if(value.metaType().id()==QMetaType::QVariantList) {
            auto list=value.toList();for(auto& item:list)item=self(self,item);return list;
        }
        if(value.metaType().id()!=QMetaType::QVariantMap)return value;
        auto map=value.toMap();
        for(auto it=map.begin();it!=map.end();++it) {
            if(it.key()=="relativePlayer" || it.key()=="actingPlayer")it.value()=it.value().toInt()^1;
            else it.value()=self(self,it.value());
        }
        auto label=map.value("label").toString();
        if(label.startsWith(QStringLiteral("我方 · ")))map["label"]=QStringLiteral("对方 · ")+label.mid(5);
        else if(label.startsWith(QStringLiteral("对方 · ")))map["label"]=QStringLiteral("我方 · ")+label.mid(5);
        return map;
    };
    request_=flip(flip,request_).toMap();
    for(const auto& key:{"restoredZone","responseLink"})if(request_.contains(key)) {
        auto value=request_[key].toMap();value["player"]=value["player"].toInt()^1;request_[key]=value;
    }
    pendingOverlayMoves_.clear();
    emit takeoverViewChanged();emit stateChanged();emit requestChanged();emit duelHistoryChanged();emit changed();
}
void DuelSession::swapReplayView() {
    if(!replayMode_)return;
    // 视角只影响显示，清掉旧坐标的动画，保留当前步及下一步的播放计时。
    pendingOverlayMoves_.clear();eventText_.clear();emit replayReset();
    replayPerspective_^=1;
    syncReplayChat(true);
    std::swap(journal_,otherReplayJournal_);
    state_.perspectivePlayer=replayPerspective_;
    journal_.takeChange();
    emit duelHistoryChanged();
    emit stateChanged();emit changed();
}
}
