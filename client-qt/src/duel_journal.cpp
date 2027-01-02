#include "duel_journal.h"
#include <algorithm>

namespace sidera {
namespace {
void addCard(QVariantMap& row,const QString& field,quint32 code) {
    auto cards=row.value(field).toList();
    cards.append(code);
    row[field]=cards;
}
// 与 cards 一一对应。混合双方的对象、素材和多张结果不能沿用发动方或第一张卡的实例。
QVariantMap cardRef(int player,int instance) {
    return {{"player",player},{"instance",instance}};
}
void addHistoryCard(QVariantMap& row,quint32 code,int player,int instance) {
    addCard(row,"cards",code);
    auto refs=row.value("cardRefs").toList();
    refs.append(cardRef(player,code?instance:0));
    row["cardRefs"]=refs;
}
QString destination(int zone) {
    if(zone&128)return QStringLiteral("叠放");
    switch(zone) {
    case 1:return QStringLiteral("回卡组");
    case 2:return QStringLiteral("加手");
    case 16:return QStringLiteral("送墓");
    case 32:return QStringLiteral("除外");
    case 64:return QStringLiteral("回额外");
    default:return {};
    }
}
bool fusionMaterial(const QVariantMap& row) {
    return (row.value("reason").toUInt()&0x40008)==0x40008; // REASON_FUSION | REASON_MATERIAL
}

constexpr quint32 MaxxC=23434538, Purulia=84192580, Fuwalos=42141493, Nyalus=87126721;
bool triggersDraw(quint32 code,bool special,int zones,int monsters) {
    switch(code) {
    case MaxxC:return special;
    case Purulia:return zones&2; // 水母也计从手牌的通常召唤
    case Fuwalos:return special && (monsters&(1|64));
    case Nyalus:return special && (monsters&(16|32));
    default:return false;
    }
}

QString sourceZone(int zone) {
    if(zone&128)return QStringLiteral("素材");
    switch(zone) {
    case 1:return QStringLiteral("卡组");
    case 2:return QStringLiteral("手卡");
    case 4:case 8:return QStringLiteral("场上");
    case 16:return QStringLiteral("墓地");
    case 32:return QStringLiteral("除外");
    case 64:return QStringLiteral("额外");
    default:return {};
    }
}

// 仅给侧栏的结果加来源。展开记录已有独立的来源列。
void showOrigin(QVariantMap& row) {
    const int from=row.value("from").toInt();
    if(!from || row.contains("why"))return;
    if(row.value("to").toInt()==2)
        row["label"]=sourceZone(from)+(from==1?QStringLiteral("加手"):QStringLiteral("回手"));
    else if(row.value("label")==QStringLiteral("特召") || row.value("kind")=="set")
        row["label"]=sourceZone(from)+row.value("label").toString();
}

bool repeatsChoice(const QVariantMap& choice,const QVariantMap& result,const QVariantMap& parent) {
    if(choice.value("kind")!="selection" || result.value("invalid").toBool() || result.value("pending").toBool()
       || parent.value("invalid").toBool() || parent.value("replaced").toBool())return false;
    auto text=choice.value("label").toString();
    const auto prefix=QStringLiteral("已选择：");
    if(!text.startsWith(prefix))return false;
    text.remove(0,prefix.size());
    const auto kind=result.value("kind");
    const int from=result.value("from").toInt();
    const bool both=text==QStringLiteral("双方的卡回到手卡") && (from==4 || from==8);
    if(choice.value("side")!=(both?parent:result).value("side"))return false;
    if(choice.value("announcedNumber").toBool())
        return result.contains("tokenCount") && text==QString::number(result.value("tokenCount").toInt());
    if(kind=="draw") {
        text.remove(' ');
        if(text.startsWith(QStringLiteral("自己")))text.remove(0,2);
        const int count=result.value("count").toInt();
        return text==QStringLiteral("抽卡") || text==QStringLiteral("抽卡效果")
            || text==QStringLiteral("抽%1张卡").arg(count) || text==QStringLiteral("抽%1张").arg(count);
    }
    // 来源由实际移动确认，不能拿选项猜来源。只去掉与结果一致的前缀。
    auto zone=sourceZone(from);
    if(from==64 && text.contains(QStringLiteral("额外卡组")))zone=QStringLiteral("额外卡组");
    if(!zone.isEmpty()) {
        if(text.startsWith(QStringLiteral("从")+zone))text.remove(0,zone.size()+1);
        else if(text.startsWith(zone))text.remove(0,zone.size());
    }
    const auto label=result.value("label").toString();
    if(kind=="summon" || kind=="set")
        return text==label || (text==QStringLiteral("特殊召唤") && label==QStringLiteral("特召"));
    if(kind!="move")return false;
    // 只认效果本身的动作。破坏、丢弃等在侧栏显示原因，不能按最终去向合并。
    const auto reason=result.value("reason").toUInt();
    if(!(reason&0x40) || (reason&0x1000000))return false; // REASON_EFFECT / REASON_REPLACE
    const auto why=result.value("why").toString();
    if(!why.isEmpty())return why!=QStringLiteral("费用") && why!=QStringLiteral("素材") && text==why;
    if(text==label)return true;
    switch(result.value("to").toInt()) {
    case 1:return text==QStringLiteral("回到卡组");
    case 2:return both || (text==QStringLiteral("场地回到手卡") && (from==8 || from==16))
               || text==QStringLiteral("加入手卡") || text==QStringLiteral("回到手卡")
               || text==QStringLiteral("返回手卡") || text==QStringLiteral("回到手牌");
    case 16:return text==QStringLiteral("送去墓地");
    case 64:return text==QStringLiteral("回到额外卡组");
    default:return false;
    }
}
}
int DuelJournal::append(QVariantMap row) {
    markChanged();
    // 不同连锁会复用环数。用发动事件的序号记录归属，回放时也不必按相邻行猜测。
    if(row.value("kind")!="chain") {
        const int link=links_.value(declaring_?declaring_:resolving_);
        if(link)row["linkSerial"]=link;
    }
    row["serial"]=next_++;
    rows_.append(row);
    if(rows_.size()>500) rows_.removeFirst();
    return next_-1;
}
QVariantMap* DuelJournal::find(int serial) {
    const int index=serial-next_+int(rows_.size());
    if(index<0 || index>=rows_.size())return nullptr;
    markChanged();
    return get_if<QVariantMap>(&rows_[index]);
}
void DuelJournal::noteResolutionCard(const DuelState& state,int p,int l,int s,int sub,bool applied) {
    const auto code=state.historyCode(p,l,s,sub);
    if(!code)return;
    const int id=state.instanceAt(p,l,s,sub);
    for(auto& card:resolutionCards_)if(card.instance==id) {
        if(applied)card.applied=true;
        return;
    }
    resolutionCards_.append({code,p^state.perspectivePlayer,id,next_,applied});
}
void DuelJournal::finishResolution() {
    if(resolutionCards_.isEmpty())return;
    const int serial=links_.value(resolving_);
    const auto* link=find(serial);
    if(!link || link->value("invalid").toBool() || link->value("replaced").toBool())return;

    // 只为没有更具体结果的选卡补行。按实例去重，不能把同名卡或另一环的移动算进来。
    const auto targets=link->value("targets").toList();
    QHash<int,int> recorded;
    for(auto it=rows_.crbegin();it!=rows_.crend();++it) {
        const auto& row=get<QVariantMap>(*it);
        const int event=row.value("serial").toInt();
        if(event<resolutionCards_.first().firstResult)break;
        if(row.value("linkSerial").toInt()!=serial || row.value("detail").toBool())continue;
        for(const auto& ref:row.value("cardRefs").toList())
            if(const int id=ref.toMap().value("instance").toInt();id && !recorded.contains(id))recorded.insert(id,event);
    }
    const auto side=link->value("side");
    QVariantMap selected,applied;
    for(const auto& card:std::as_const(resolutionCards_)) {
        if(!card.applied && (targets.contains(card.instance) || recorded.value(card.instance)>=card.firstResult))continue;
        addHistoryCard(card.applied?applied:selected,card.code,card.side,card.instance);
    }
    const auto appendResult=[&](QVariantMap row,const QString& label) {
        if(row.isEmpty())return;
        row["kind"]="resolution";
        row["number"]=resolving_;
        row["side"]=side;
        row["label"]=label;
        append(row);
    };
    appendResult(applied,QStringLiteral("效果适用"));
    appendResult(selected,QStringLiteral("选择"));
}
QVariantList DuelJournal::groups() const {
    if(grouped_)return *grouped_;
    QVariantList result;
    QHash<int,int> links;
    QVariantMap turn;
    QString phase;
    for(const auto& item:rows_) {
        auto row=item.toMap();
        const auto kind=row.value("kind").toString();
        if(kind=="turn") {turn=row;phase.clear();}
        if(kind=="phase")phase=row.value("label").toString();
        const int link=row.value("linkSerial").toInt();
        const bool cost=row.value("why")==QStringLiteral("费用");
        if(row.value("detail").toBool() && !cost && !(kind=="draw" && row.contains("cards")))continue;
        if(kind=="chain") {
            // 只合并同一张盖卡紧接着的翻开发动。
            if(!result.isEmpty()) {
                const auto& last=get<QVariantMap>(result.constLast());
                if(last.value("label")==QStringLiteral("翻开") && last.value("instance").toInt()
                   && last.value("instance")==row.value("instance"))result.removeLast();
            }
            links.insert(row.value("serial").toInt(),result.size());
        }
        if(links.contains(link) && (kind=="move" || kind=="summon" || kind=="set"
                                    || kind=="selection" || kind=="resolution" || kind=="reveal" || kind=="draw" || kind=="roll")) {
            auto& parent=get<QVariantMap>(result[links.value(link)]);
            const auto cards=row.value("cards").toList();
            if(cost && row.value("paidBySource").toBool() && cards.size()==1)continue;
            parent["latestSerial"]=row.value("serial");
            auto branches=parent.value("branches").toList();
            // 只折叠本环紧邻的一次选择，展开记录仍保留原文和顺序。
            if(!branches.isEmpty() && repeatsChoice(get<QVariantMap>(branches.constLast()),row,parent))branches.removeLast();
            if(kind=="draw" && row.value("side")!=parent.value("side"))
                row["label"]=(row.value("side").toInt()?QStringLiteral("对方"):QStringLiteral("我方"))+row.value("label").toString();
            if(row.contains("destroyed")) {
                // 同名不同卡、部分对象被破坏时仍保留完整的取对象记录。
                if(row.value("destroyed")==parent.value("targets") && cards==parent.value("cards").toList())
                    parent["targetDestroyed"]=true;
            }
            // 连锁内按一次融合合并素材。不同去向仍在原始记录逐条保留。
            if(fusionMaterial(row)) {
                row.remove("from");
                row.remove("to");
                // 手牌素材可能在移动中途才公开，仍属于同一次融合。
                for(int i=branches.size()-1;i>=0;--i) {
                    const auto& previous=get<QVariantMap>(branches.at(i));
                    if(previous.value("kind")=="reveal")continue;
                    if(fusionMaterial(previous)) {
                        row["cards"]=previous.value("cards").toList()+cards;
                        row["cardRefs"]=previous.value("cardRefs").toList()+row.value("cardRefs").toList();
                        branches.removeAt(i);
                    }
                    break;
                }
            }
            if(kind=="summon" && !branches.isEmpty() && fusionMaterial(get<QVariantMap>(branches.constLast()))
               && row.value("method")==QStringLiteral("融合召唤"))row["label"]=QStringLiteral("融合");
            showOrigin(row);
            if(!branches.isEmpty() && kind=="summon") {
                auto& last=get<QVariantMap>(branches.last());
                if(last.value("kind")==kind && last.value("label")==row.value("label")
                   && last.value("from")==row.value("from")
                   && last.value("side")==row.value("side") && !last.value("invalid").toBool() && !row.value("invalid").toBool()) {
                    last["cards"]=last.value("cards").toList()+cards;
                    last["cardRefs"]=last.value("cardRefs").toList()+row.value("cardRefs").toList();
                    parent["branches"]=branches;
                    continue;
                }
            }
            branches.append(row);
            parent["branches"]=branches;
            continue;
        }
        if(kind=="summon" && !link) {
            QVariantList materials,refs;
            while(!result.isEmpty()) {
                const auto& last=get<QVariantMap>(result.constLast());
                if(last.value("why")!=QStringLiteral("素材") || last.contains("linkSerial"))break;
                materials=last.value("cards").toList()+materials;
                refs=last.value("cardRefs").toList()+refs;
                result.removeLast();
            }
            if(!materials.isEmpty()) {
                row["branches"]=QVariantList{QVariantMap{{"label",QStringLiteral("素材")},{"cards",materials},{"cardRefs",refs}}};
                if(!row.value("method").toString().isEmpty())row["label"]=row.value("method");
            }
        }
        if(kind=="summon" || kind=="move" || kind=="set")showOrigin(row);
        row["turn"]=turn.value("turn");
        row["turnSide"]=turn.value("side");
        row["phaseName"]=phase;
        result.append(row);
    }
    for(int index:links) {
        auto& row=get<QVariantMap>(result[index]);
        if(!row.contains("cards") || row.value("targetDestroyed").toBool())continue;
        auto branches=row.value("branches").toList();
        int at=0;
        while(at<branches.size() && branches.at(at).toMap().value("why")==QStringLiteral("费用"))++at;
        branches.insert(at,QVariantMap{{"label",QStringLiteral("对象")},{"cards",row.value("cards")},{"cardRefs",row.value("cardRefs")}});
        row["branches"]=branches;
    }
    grouped_=result;
    return result;
}
void DuelJournal::setDrawSource(QVariantMap& row,quint32 code) {
    row["source"]=code;
    row["detail"]=false;
    // 抽卡方不一定是发动方。只从这次抽卡之前的公开连锁取身份，不能借用抽到的卡的归属。
    row.remove("sourceRef");
    const int serial=row.value("linkSerial").toInt();
    if(serial) {
        if(const auto* link=find(serial);link && link->value("source").toUInt()==code) {
            row["sourceRef"]=cardRef(link->value("side").toInt(),link->value("instance").toInt());
            return;
        }
    }
    int player=-1, instance=0;
    for(int i=row.value("serial").toInt()-next_+int(rows_.size())-1;i>=0;--i) {
        const auto& link=get<QVariantMap>(rows_.at(i));
        if(link.value("kind")=="turn") break;
        if(link.value("kind")!="chain" || link.value("source").toUInt()!=code || link.value("invalid").toBool()) continue;
        const int side=link.value("side").toInt(), id=link.value("instance").toInt();
        if(player>=0 && player!=side) return;
        if(player<0) {player=side;instance=id;}
        else if(instance!=id) instance=0;
    }
    if(player>=0) row["sourceRef"]=cardRef(player,instance);
}
void DuelJournal::matchDraw(int player,int count,int serial) {
    // MSG_DRAW 没有来源。多个效果按本回合注册顺序结算，收齐对应玩家的抽卡后才补图。
    for(auto& effect:drawEffects_) {
        if(effect.player!=player || !effect.count || effect.serial)continue;
        if(effect.count!=count) {
            for(auto& other:drawEffects_)if(other.player==player)other.count=other.serial=0;
            return;
        }
        effect.serial=serial;
        break;
    }
    for(const auto& effect:std::as_const(drawEffects_))
        if(effect.player==player && effect.count && !effect.serial)return;
    for(auto& effect:drawEffects_) {
        if(effect.player!=player || !effect.serial)continue;
        if(auto* draw=find(effect.serial)) setDrawSource(*draw,effect.code);
        effect.count=effect.serial=0;
    }
}
void DuelJournal::resetDrawEffects() {
    drawEffects_.clear();
    drawHint_=flipped_[0]=flipped_[1]=0;
    effects_={};events_={};trial_.reset();eventLink_=0;
}
int DuelJournal::hintedDraw(int player,int count) const {
    // HINT_CARD 也可用于非抽卡提示。只接受本回合已结算的同名效果，
    // 并核对对方加手的批次，或提示后实际翻开的怪兽数量。
    if(!drawHint_ || count<=0 || player<0 || player>1)return 0;
    for(const auto& value:effects_) {
        const auto effect=value.toObject();
        if(effect["code"].toInt()!=drawHint_)continue;
        const int owner=effect["player"].toInt();
        if(flipped_[0] || flipped_[1]) {
            if(effect["flipDraw"].toBool() && owner!=player && flipped_[player]==count)return drawHint_;
        } else if(effect["handDraw"].toBool() && owner==player) {
            int batches=0,adjacent=0;
            for(const auto& item:events_) {
                const auto event=item.toObject();
                if(event["kind"].toInt()!=50 || event["toHand"].toInt(-1)!=1-player)continue;
                ++batches;
                if(event["adjacent"].toBool())++adjacent;
            }
            // 不同区域连续回手，协议不区分一次合并操作与多次独立操作。
            if(count>=batches-adjacent && count<=batches)return drawHint_;
        }
    }
    return 0;
}
void DuelJournal::applyTrial(const DrawTrial& trial) {
    // 网络消息和子进程结果可能任一先到。整组顺序、玩家和张数一致才原位补来源。
    if(trial.serials.size()!=trial.predictions.size())return;
    for(int i=0;i<trial.serials.size();++i) {
        const auto result=trial.predictions.at(i).toObject();
        const int index=trial.serials[i]-next_+int(rows_.size());
        if(index<0 || index>=rows_.size())return;
        const auto& row=get<QVariantMap>(rows_.at(index));
        if(row.value("kind")!="draw" || row.value("side").toInt()!=(result["player"].toInt(-1)^trial.input["view"].toInt())
           || row.value("count").toInt()!=result["count"].toInt(-1) || result["code"].toInt()<=0)return;
    }
    for(int i=0;i<trial.serials.size();++i) {
        auto* row=find(trial.serials[i]);
        setDrawSource(*row,trial.predictions.at(i).toObject()["code"].toInt());
    }
}
void DuelJournal::record(const QByteArray& message,const DuelState& state,int game,const CardInfo* scripts,quint32 localSource) {
    wire::Reader r(message);
    const int msg=r.u8();
    if(msg==4 || msg==40 || msg==5) {
        if(msg==4 && game<=1)*this={};
        links_.clear();summons_.clear();handMoves_.clear();arrivals_.clear();pendingSets_.clear();
        resetDrawEffects();
        declaring_=resolving_=attack_=move_=turn_=0;battle_=damageStep_=false;
        resolutionCards_.clear();
    }
    if(!state.turn)return; // 起手抽牌、载入初始场面均不入表。
    const auto side=[&](int p){return p^state.perspectivePlayer;};
    // 卡片提示、场面刷新和暂时除外卡的归还不切断结算中的抽卡。
    const bool hint=msg==2 && message.size()==7 && message[1]==10;
    const bool waiting=msg==3 || (msg==2 && message.size()==7 && message[1]==3);
    // 检索后的确认、洗牌和特召后的指示物变化都可能先于同一事件触发的抽卡。
    // 特召手续中先回手的卡可能在特召成功后才触发抽卡。
    const auto lastEvent=events_.isEmpty()?QJsonObject{}:events_.last().toObject();
    const bool summonReturn=lastEvent["toHand"].toInt(-1)>=0 && (lastEvent["reason"].toInt()&0x800)
        && (waiting || msg==62 || msg==63 || (msg==50 && message.size()>=17 && message[10]==4
            && (qFromLittleEndian<quint32>(message.constData()+13)&0x800)));
    const bool updatingEvent=!trial_ && !events_.isEmpty()
        && (msg==31 || msg==32 || msg==33 || msg==94 || msg==101 || msg==102
            || summonReturn || (eventLink_ && (msg==91 || msg==92)));
    const bool refresh=msg==6 || msg==7 || msg==38 || msg==160 || updatingEvent
        || (eventLink_ && !trial_ && waiting);
    const bool returned=msg==50 && eventLink_ && !trial_ && message.size()>=17 && message[6]==32
        && message[10]==4 && !(qFromLittleEndian<quint32>(message.constData()+13)&0x800);
    if(!refresh && msg!=90 && msg!=53) {
        drawHint_=hint?int(qFromLittleEndian<quint32>(message.constData()+3)):0;
        flipped_[0]=flipped_[1]=0;
    }
    if(!resolving_ && !refresh && !returned && msg!=90 && !hint) {
        for(auto& effect:drawEffects_)effect.count=effect.serial=0;
        if(msg!=50 || !move_ || trial_) {events_={};eventLink_=0;trial_.reset();}
    }
    if(msg!=6 && msg!=7 && msg!=50)move_=0;
    if(msg!=6 && msg!=7 && msg!=50 && msg!=31)handMoves_.clear();
    if(msg==70 || msg==71 || msg==72 || msg==73 || msg==74)pendingSets_.clear();
    switch(msg) {
    case 40:
        turn_=append({{"kind","turn"},{"game",qMax(1,game)},{"turn",state.turn},{"side",side(state.turnPlayer)}});
        break;
    case 41: {
        const int phase=state.phase;
        if(phase==8 || phase==16) {
            if(!battle_)append({{"kind","phase"},{"label",QStringLiteral("战斗阶段")}});
            battle_=true;
        } else if(phase==4 || phase==256 || phase==512) {
            battle_=false;attack_=0;
            const auto label=state.info().value("phaseName");
            if(phase==4) {
                if(auto* turn=find(turn_))(*turn)["phaseName"]=label;
            }
            append({{"kind","phase"},{"label",label},{"detail",phase!=256}});
        }
        break;
    }
    case 70: {
        const auto code=r.u32()&0x7fffffffu;
        const int cp=r.u8(),cl=r.u8(),cs=r.u8(),sub=r.u8();
        const int p=r.u8(),l=r.u8();r.u8();
        const auto desc=r.u32();
        const int n=r.u8();
        declaring_=n;
        pendingTargets_.clear();
        if(n==2) {
            if(auto* first=find(links_.value(1)))(*first)["chainStart"]=true;
        }
        links_[n]=append({{"kind","chain"},{"side",side(p)},{"number",n},{"source",code},
            {"instance",state.instanceAt(cp,cl,cs,sub)},
            {"from",l},{"description",desc},{"label",QStringLiteral("发动")}});
        break;
    }
    case 83: {
        if(!declaring_ && !resolving_)break;
        // 先保存当时可见的身份和选择顺序，等发动确认后再按实例写入，避免费用短暂闪成对象。
        const int count=r.u8();
        for(int i=0;i<count;++i) {
            const int p=r.u8(),l=r.u8(),s=r.u8(),sub=r.u8();
            if(!declaring_) {
                noteResolutionCard(state,p,l,s,sub,false);
                continue;
            }
            const auto code=state.historyCode(p,l,s,sub);
            const int id=state.instanceAt(p,l,s,sub);
            pendingTargets_.append({code,side(p),id});
        }
        break;
    }
    case 160: { // MSG_CARD_HINT：新增的描述必须属于正在处理的效果，移除和计数都不算。
        if(!resolving_)break;
        const int p=r.u8(),l=r.u8(),s=r.u8(),sub=r.u8();
        if(r.u8()!=6)break;
        const auto source=r.u32()>>4;
        const auto* link=find(links_.value(resolving_));
        if(!source || !link || (source!=link->value("source").toUInt()
           && source!=(link->value("description").toUInt()>>4)))break;
        // 发动卡给自身添加的次数、选项等内部标记不能证明另选了一张卡。
        const int id=state.instanceAt(p,l,s,sub);
        if(id==link->value("instance").toInt()
           && std::none_of(resolutionCards_.cbegin(),resolutionCards_.cend(),[id](const auto& card){return card.instance==id;}))break;
        noteResolutionCard(state,p,l,s,sub,true);
        break;
    }
    case 71: {
        const int link=r.u8();
        if(link!=declaring_)break;
        declaring_=0;
        if(pendingTargets_.isEmpty())break;
        if(auto* row=find(links_.value(link))) {
            for(const auto& target:std::as_const(pendingTargets_)) {
                addHistoryCard(*row,target.code,target.side,target.instance);
                if(target.code)addCard(*row,"targets",target.instance);
            }
            (*row)["label"]=QStringLiteral("对象");
        }
        pendingTargets_.clear();
        break;
    }
    case 72: case 73: case 75: case 76: {
        const int n=r.u8();
        if(msg==72) {
            resolving_=n;
            resolutionCards_.clear();
        }
        if(msg==73 && resolving_==n) {
            finishResolution();
            resolutionCards_.clear();
            resolving_=0;
        }
        auto* row=find(links_.value(n));
        if(!row)break;
        if((msg==75 || msg==76) && !row->value("invalid").toBool()) {
            (*row)["invalid"]=true;
            (*row)["result"]=msg==75?QStringLiteral("发动无效"):QStringLiteral("效果无效");
            (*row)["resolving"]=false;
            // 展开时也在实际无效时点保留一行，避免看起来像是发动时就失效。
            append({{"kind","negate"},{"source",row->value("source")},{"side",row->value("side")},
                {"instance",row->value("instance")},
                {"label",row->value("result")},{"number",n},{"detail",true}});
            break;
        }
        (*row)["resolving"]=msg==72 && !row->value("invalid").toBool();
        if(msg==73) {
            eventLink_=n;
            const auto code=row->value("source").toUInt();
            if(row->value("side").toUInt()<2 && !row->value("invalid").toBool()
               && !row->value("replaced").toBool() && !row->value("done").toBool()) {
                const int player=side(row->value("side").toInt());
                if(scripts) {
                    const auto script=(*scripts)(code).value("script").toString();
                    // 这里只筛选需要重放注册操作的残留效果。场上的永续效果由核心直接加载。
                    const bool onSolved=script.contains("EVENT_CHAIN_SOLVED") && script.contains("EFFECT_TYPE_IGNITION");
                    const bool endDraw=script.contains("EVENT_PHASE+PHASE_END") && script.contains("EVENT_REMOVE")
                        && script.contains("HINT_CARD");
                    if(script.contains("Duel.RegisterEffect") && script.contains("Duel.Draw")
                       && (script.contains("EVENT_FREE_CHAIN") || onSolved || endDraw) && script.contains("CATEGORY_DRAW") && effects_.size()<=32)
                        effects_.append(QJsonObject{{"player",player},{"code",int(code)},
                            {"onSolved",onSolved},{"endDraw",endDraw},
                            {"instance",row->value("instance").toInt()},{"description",double(row->value("description").toUInt())},
                            {"handDraw",script.contains("HINT_CARD") && script.contains("EVENT_TO_HAND")},
                            {"flipDraw",script.contains("HINT_CARD") && script.contains("PHASE_END") && script.contains("Duel.ChangePosition")}});
                } else if(code==MaxxC || code==Purulia || code==Fuwalos || code==Nyalus) {
                    // 旧缓存和没有脚本的客户端保留原有判断。
                    drawEffects_.append({code,player});
                }
            }
            (*row)["done"]=true;
        }
        break;
    }
    case 74: links_.clear();resolutionCards_.clear();declaring_=resolving_=0;break;
    case 50: {
        const auto raw=r.u32()&0x7fffffffu;
        const int p=r.u8(),l=r.u8();r.skip(2);
        const int np=r.u8(),nl=r.u8(),ns=r.u8(),pos=r.u8();
        const auto reason=r.u32();
        // 费用移动后立即排除旧提示。同一实例在新区域仍可被重新选为真正的对象。
        if(declaring_ && !pendingTargets_.isEmpty())
            pendingTargets_.removeIf([&](const PendingTarget& target){return !state.isPendingTarget(target.instance);});
        if(!pendingSets_.isEmpty() && (l==4 || l==8) && nl)
            pendingSets_.remove(state.instanceAt(np,nl,ns,pos));
        const auto label=destination(nl);
        if((nl==4 || (nl==8 && (pos&10))) && l!=nl) {
            if(const int id=state.instanceAt(np,nl,ns))arrivals_[id]={l,p};
        }
        if(reason&0x1000) {
            for(int serial:summons_)if(auto* row=find(serial)) {
                (*row)["pending"]=false;(*row)["invalid"]=true;
            }
            summons_.clear();
        }
        if(!l || !nl || l==nl || label.isEmpty()) {move_=0;break;}
        // 优先使用当前视角可确认的落点身份。回卡组时不读取牌堆内部的卡号。
        quint32 code=0;
        if(nl!=1)
            code=state.historyCode(np,nl,ns,pos);
        if(nl==16 && code!=raw)code=0;
        const bool cost=(reason&0x80)!=0,material=(reason&8)!=0;
        if(!code && (nl==1 || nl==2 || nl==64 || nl==32))code=state.lastMoveCode();
        const int n=declaring_?declaring_:resolving_;
        bool attached=false,paidBySource=false;
        if(cost && declaring_ && code) {
            if(auto* chain=find(links_.value(declaring_))) {
                const int source=chain->value("instance").toInt();
                paidBySource=source && source==state.instanceAt(np,nl,ns,pos);
                if(chain->value("source").toUInt()!=code) {
                    addCard(*chain,"costs",code);
                    if(reason&0x4000)(*chain)["costLabel"]=QStringLiteral("丢弃");
                }
                attached=true;
            }
        }
        // 正常处理完毕的魔陷按规则送墓只留在完整记录。
        const bool detail=attached || (l==8 && nl==16 && reason==0x400);
        const bool adjacent=move_ && nl==2 && lastEvent["move"].toInt()==move_
            && lastEvent["toHand"].toInt(-1)==np && lastEvent["reason"].toDouble()==reason;
        auto* last=find(move_);
        if(!last || last->value("side").toInt()!=side(np) || last->value("from").toInt()!=l
           || last->value("to").toInt()!=nl || last->value("reason").toUInt()!=reason
           || last->value("detail").toBool()!=detail || last->value("origin").toInt()!=p) {
            QVariantMap row{{"kind","move"},{"side",side(np)},{"from",l},{"to",nl},{"origin",p},
                {"reason",reason},{"label",label},{"number",n},{"detail",detail}};
            if(cost)row["why"]=QStringLiteral("费用");
            else if(material)row["why"]=QStringLiteral("素材");
            else if(reason&1)row["why"]=QStringLiteral("破坏");
            else if(reason&2)row["why"]=QStringLiteral("解放");
            else if(reason&0x4000)row["why"]=QStringLiteral("丢弃");
            move_=append(row);
            last=find(move_);
        }
        if(scripts && (nl==2 || (reason&2)) && events_.size()<=64) {
            // 同时移动多张卡只发一次事件，保留所有实例。
            QJsonObject event;
            if(!events_.isEmpty() && events_.last().toObject()["move"].toInt()==move_)
                event=events_.takeAt(events_.size()-1).toObject();
            else event={{"kind",50},{"move",move_},{"release",bool(reason&2)},{"reason",double(reason)},
                {"toHand",nl==2?np:-1},{"adjacent",adjacent}};
            auto cards=event["cards"].toArray();
            cards.append(QJsonObject{{"id",state.instanceAt(np,nl,ns,pos)},{"player",np},{"zone",nl},{"from",l}});
            event["cards"]=cards;
            events_.append(event);
        }
        addHistoryCard(*last,code,side(np),state.instanceAt(np,nl,ns,pos));
        if(paidBySource)(*last)["paidBySource"]=true;
        if(code && (reason&1))addCard(*last,"destroyed",state.instanceAt(np,nl,ns,pos));
        if(nl==2) {
            const int id=state.instanceAt(np,nl,ns);
            if(id)handMoves_[id]={move_,int(last->value("cards").toList().size())-1};
        }
        break;
    }
    case 30: case 31: case 42: {
        const int player=r.u8();
        if(msg==31)r.u8();
        const int count=r.u8();
        const bool privateCheck=msg==31 && count && message.size()>=11 && message[9]==1;
        if(privateCheck && !state.seesPrivateCards(player))break;
        QMap<int,QVariantMap> shown;
        for(int i=0;i<count;++i) {
            const auto code=r.u32()&0x7fffffffu;
            const int p=r.u8(),l=r.u8(),s=r.u8();
            if(!code)continue;
            // 效果盖放后可能另发公开消息。只补同一环、同一实体的盖放记录。
            if(msg==31 && (l==4 || l==8)) {
                if(auto* set=find(pendingSets_.take(state.instanceAt(p,l,s)))) {
                    (*set)["cards"]=QVariantList{code};
                    (*set)["cardRefs"]=QVariantList{cardRef(side(p),state.instanceAt(p,l,s))};
                    continue;
                }
            }
            if(msg==31 && l==2) {
                const auto ref=handMoves_.take(state.instanceAt(p,l,s));
                if(auto* move=find(ref.first)) {
                    auto cards=move->value("cards").toList();
                    cards[ref.second]=code;
                    (*move)["cards"]=cards;
                    auto refs=move->value("cardRefs").toList();
                    refs[ref.second]=cardRef(side(p),state.instanceAt(p,l,s));
                    (*move)["cardRefs"]=refs;
                    continue;
                }
            }
            const int owner=msg==31?p:player;
            addHistoryCard(shown[owner],code,side(owner),msg==31 && l ? state.instanceAt(p,l,s) : 0);
        }
        for(auto it=shown.cbegin();it!=shown.cend();++it) {
            auto row=it.value();
            row["kind"]="reveal";
            row["label"]=privateCheck?QStringLiteral("确认"):QStringLiteral("公开");
            if(it.key()<2)row["side"]=side(it.key());
            append(row);
        }
        break;
    }
    case 55: {
        // 交换盖卡时不借助原始卡号认牌。
        QVariantMap row{{"kind","swap"},{"label",QStringLiteral("交换")}};
        for(int i=0;i<2;++i) {
            r.u32();const int p=r.u8(),l=r.u8(),s=r.u8();r.u8();
            addHistoryCard(row,state.historyCode(p,l,s),side(p),state.instanceAt(p,l,s));
        }
        append(row);
        break;
    }
    case 53: case 54: case 60: case 62: case 64: {
        const auto raw=r.u32()&0x7fffffffu;
        const int p=r.u8(),l=r.u8(),s=r.u8(),pos=r.u8();
        const int next=msg==53?r.u8():pos;
        const bool hidden=msg==54 || (next&10);
        const auto code=hidden?state.historyCode(p,l,s):raw;
        QString label;
        if(msg==53)label=hidden?QStringLiteral("盖回"):(pos&10)?QStringLiteral("翻开"):(next&4)?QStringLiteral("转守"):QStringLiteral("转攻");
        else if(msg==54)label=QStringLiteral("盖放");
        else label=msg==60?QStringLiteral("通常召唤"):msg==62?QStringLiteral("特召"):QStringLiteral("反转召唤");
        const int id=state.instanceAt(p,l,s);
        if(scripts && msg==53 && events_.size()<=64)
            events_.append(QJsonObject{{"kind",msg},{"cards",QJsonArray{QJsonObject{{"id",id}}}}});
        if(msg==53 && drawHint_) {
            if(state.phase==512 && (pos&10) && (next&5) && l==4 && p<2)++flipped_[p];
            else drawHint_=0;
        }
        const auto arrival=arrivals_.take(id);
        const int from=arrival.zone;
        QString method;
        if(msg==62 && from==64 && code && state.cardType) {
            const auto type=state.cardType(code);
            if(type&0x4000000)method=QStringLiteral("连接召唤");
            else if(type&0x2000)method=QStringLiteral("同调召唤");
            else if(type&0x800000)method=QStringLiteral("超量召唤");
            else if(type&0x40)method=QStringLiteral("融合召唤");
        }
        const int serial=append({{"kind",msg>=60?"summon":msg==54?"set":"position"},{"side",side(p)},{"label",label},
            {"instance",hidden?0:id},{"method",method},
            {"cardRefs",QVariantList{cardRef(side(p),code?id:0)}},
            {"cards",QVariantList{code}},{"number",resolving_},{"pending",msg>=60},{"from",from}});
        if(msg>=60) {
            summons_.insert(id,serial);
            // 处理效果时可能从对方额外特召，手续特召则可能落到对方场上。
            // 从自己的手牌特召到自己场上也可能由对方的效果要求。
            int by=p;
            if(msg==62) {
                if(auto* link=find(links_.value(resolving_))) {
                    if(from!=2 || arrival.player!=p)by=side(link->value("side").toInt());
                } else if((from==2 || from==64) && arrival.player>=0)by=arrival.player;
            }
            if(scripts)get<QVariantMap>(rows_.last())["summonedBy"]=by;
        }
        if(msg==54 && id && (declaring_ || resolving_))pendingSets_.insert(id,serial);
        break;
    }
    case 61: case 63: case 65: {
        struct Origins {bool summoned=false;int zones=0,monsters=0;} origins[2];
        QJsonArray cards;
        int destinations=0;
        // 只在整批特召成功后核对数量。仅凭一张卡的来源为空，不能断定它是衍生物。
        const int firstSummon=next_-int(summons_.size());
        bool tokens=msg==63 && resolving_ && !summons_.isEmpty() && state.cardType;
        for(auto it=summons_.cbegin();it!=summons_.cend();++it)if(auto* row=find(it.value())) {
            if(tokens) {
                const auto code=row->value("cards").toList().value(0).toUInt();
                tokens=it.value()>=firstSummon && row->value("linkSerial").toInt()==links_.value(resolving_)
                    && !row->value("from").toInt() && code && (state.cardType(code)&0x4000);
            }
            (*row)["pending"]=false;
            const int p=side(row->value("side").toInt());
            if(p<0 || p>1)continue;
            destinations|=1<<p;
            if(scripts)cards.append(QJsonObject{{"id",it.key()},{"from",row->value("from").toInt()},
                {"by",row->value("summonedBy").toInt()},{"player",p},
                {"code",row->value("cards").toList().value(0).toInt()}});
            if(msg==65 || drawEffects_.isEmpty())continue;
            const int from=row->value("from").toInt();
            origins[p].summoned=true;
            origins[p].zones|=from;
            const auto code=row->value("cards").toList().value(0).toUInt();
            if(code && (!state.cardType || (state.cardType(code)&1)))origins[p].monsters|=from;
        }
        if(tokens && (destinations==1 || destinations==2)) {
            if(auto* row=find(firstSummon))(*row)["tokenCount"]=int(summons_.size());
        }
        // 同批从双方卡组各自特召与同一环分两次特召分别计数。
        if(destinations==3)for(int i=0;i<cards.size();++i) {
            auto c=cards.at(i).toObject();
            if(c["from"].toInt()!=1)continue;
            c["by"]=c["player"];
            cards[i]=c;
        }
        if(!cards.isEmpty() && events_.size()<=64)events_.append(QJsonObject{{"kind",msg},{"cards",cards}});
        // 一次同时特召只计一次。连锁处理中分次特召的次数累加到本环结束。
        for(auto& effect:drawEffects_) {
            const auto& opp=origins[1-effect.player];
            if(!opp.summoned || !triggersDraw(effect.code,msg==63,opp.zones,opp.monsters))continue;
            // 环内同名效果共用脚本计数，由先注册的那张一次抽完。环外则各抽一次。
            if(!resolving_) {
                ++effect.count;
                continue;
            }
            const auto first=std::find_if(drawEffects_.begin(),drawEffects_.end(),[&](const DrawEffect& other) {
                return other.player==effect.player && other.code==effect.code;
            });
            ++first->count;
        }
        summons_.clear();
        break;
    }
    case 90: {
        const int p=r.u8(),count=r.u8();
        // 公开提示指向改写连锁处理的效果时，本环已直接抽卡，不再注册原本的残留效果。
        if(scripts && resolving_ && drawHint_ && (*scripts)(drawHint_).value("script").toString().contains("Duel.ChangeChainOperation")) {
            if(auto* row=find(links_.value(resolving_));row && row->value("source").toInt()!=drawHint_)
                (*row)["replaced"]=true;
        }
        if(scripts && !localSource && !resolving_)localSource=hintedDraw(p,count);
        if(scripts && !localSource && !resolving_ && !declaring_ && !trial_
           && drawHint_ && state.phase==512 && events_.isEmpty()) {
            // 结束阶段只重放提示所指的已注册效果，抽卡张数由真实脚本根据当前场面计算。
            for(const auto& value:effects_) {
                const auto effect=value.toObject();
                if(effect["endDraw"].toBool() && effect["code"].toInt()==drawHint_ && effect["player"].toInt()==p) {
                    events_.append(QJsonObject{{"kind",41},{"player",p},{"code",drawHint_}});
                    break;
                }
            }
        }
        drawHint_=flipped_[0]=flipped_[1]=0;
        QVariantMap drawRow{{"kind","draw"},{"side",side(p)},{"count",count},{"label",QStringLiteral("抽卡 × %1").arg(count)},
            {"detail",state.phase==1 && !resolving_ && count==1},{"number",resolving_}};
        if(state.seesPrivateCards(p)) {
            // 只读本次抽卡消息，后续整理手牌、洗回或回放跳转都不改变抽卡顺序。
            QVariantList cards,refs;
            bool known=false;
            for(int i=0;i<count;++i) {
                const auto code=r.u32()&0x7fffffffu;
                cards.append(code);
                refs.append(cardRef(side(p),code?state.instanceAt(p,2,state.handSize(p)-count+i):0));
                known|=code!=0;
            }
            if(known) {drawRow["cards"]=cards;drawRow["cardRefs"]=refs;}
        }
        const int serial=append(drawRow);
        if(localSource) {
            auto* draw=find(serial);
            // 支付费用时触发的独立抽卡不属于正在发动的那一环。
            if(declaring_ && !resolving_)draw->remove("linkSerial");
            setDrawSource(*draw,localSource);
        } else if(scripts && !resolving_ && !declaring_ && (!events_.isEmpty() || eventLink_)) {
            if(!trial_) {
                trial_=std::make_shared<DrawTrial>();
                trial_->input={{"effects",effects_},{"events",events_},{"link",eventLink_},{"view",state.perspectivePlayer},
                    {"firstPlayer",p},{"firstCount",count}};
            }
            // 消息分批送达时，额外的抽卡也会令整组匹配失效。
            if(trial_->serials.size()==trial_->predictions.size() && !trial_->serials.isEmpty()) {
                for(int previous:std::as_const(trial_->serials))if(auto* row=find(previous)) {
                    if(row->remove("source")) {
                        row->remove("sourceRef");
                        (*row)["detail"]=state.phase==1 && row->value("count").toInt()==1;
                    }
                }
            }
            trial_->serials.append(serial);
            applyTrial(*trial_);
        } else if(scripts && events_.size()<=64) {
            QJsonArray cards;
            for(int i=state.handSize(p)-count;i<state.handSize(p);++i)
                cards.append(QJsonObject{{"id",state.instanceAt(p,2,i)},{"player",p},{"zone",2},{"from",1}});
            events_.append(QJsonObject{{"kind",msg},{"player",p},{"value",count},{"reason",0x2000000},{"cards",cards}});
        } else if(!resolving_ && !declaring_)matchDraw(p,count,serial);
        break;
    }
    case 91: case 92: case 94: case 100: {
        const int p=r.u8(),value=r.i32();
        if(scripts && (msg==91 || msg==92) && events_.size()<=64)
            events_.append(QJsonObject{{"kind",msg},{"player",p},{"value",value}});
        const int amount=msg==94?0:msg==92?value:-value;
        if(msg==91 && damageStep_ && !state.chainCount && attack_) {
            if(auto* row=find(attack_);row && !row->contains("amount")) {
                (*row)["amount"]=amount;(*row)["recipient"]=side(p);(*row)["lp"]=state.lp[p];
                break;
            }
        }
        append({{"kind","life"},{"side",side(p)},{"amount",amount},{"lp",state.lp[p]},{"number",resolving_},
            {"label",msg==100?QStringLiteral("支付"):msg==94?QStringLiteral("LP"):msg==92?QStringLiteral("回复"):QStringLiteral("伤害")}});
        break;
    }
    case 110: {
        const int p=r.u8(),l=r.u8(),s=r.u8();r.u8();
        const int tp=r.u8(),tl=r.u8(),ts=r.u8();r.u8();
        QVariantMap row{{"kind","attack"},{"side",side(p)},{"source",state.historyCode(p,l,s)},
            {"instance",state.instanceAt(p,l,s)},
            {"label",tl?QStringLiteral("攻击"):QStringLiteral("直接攻击")}};
        if(tl)addHistoryCard(row,state.historyCode(tp,tl,ts),side(tp),state.instanceAt(tp,tl,ts));
        attack_=append(row);
        break;
    }
    case 112:
        if(auto* row=find(attack_))(*row)["invalid"]=true;
        attack_=0;break;
    case 113:damageStep_=true;break;
    case 114:damageStep_=false;attack_=0;break;
    case 120: {
        const int p=r.u8(),l=r.u8(),s=r.u8(),sub=r.u8();
        QVariantMap row{{"kind","miss"},{"label",QStringLiteral("错过时点")},{"source",r.u32()&0x7fffffffu}};
        if(p<2 && l)row["sourceRef"]=cardRef(side(p),state.instanceAt(p,l,s,sub));
        append(row);
        break;
    }
    case 130:case 131: {
        const int p=r.u8(),count=r.u8();
        QStringList values;
        for(int i=0;i<count;++i){const int v=r.u8();values.append(msg==130?(v?QStringLiteral("正"):QStringLiteral("反")):QString::number(v));}
        append({{"kind","roll"},{"side",side(p)},{"label",(msg==130?QStringLiteral("硬币 "):QStringLiteral("骰子 "))+values.join(" · ")}});
        break;
    }
    }
}
}
