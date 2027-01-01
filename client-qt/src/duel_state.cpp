#include "duel_state.h"
#include <algorithm>
#include <QSet>
#include <QJsonArray>

namespace sidera {
using wire::Reader;
using wire::Error;
namespace {
bool isImpermanence(quint32 code) {
    return code==10045474 || code==10045475; // 原画、异画
}
int columnBit(int player,int sequence) {
    return 1 << (player ? 4-sequence : sequence);
}
int key(int p, int l) {
    if(p < 0 || p > 1 || (l != 1 && l != 2 && l != 4 && l != 8 && l != 16 && l != 32 && l != 64))
        throw Error("不支持的玩家或区域");
    return p * 256 + l;
}
}
DuelState::Zone& DuelState::zone(int p, int l) {
    auto& z = zones_[key(p,l)];
    if(l == 4 && z.size() != 7) z.resize(7);
    if(l == 8 && z.size() != 8) z.resize(8);
    return z;
}
const DuelState::Zone& DuelState::zone(int p, int l) const {
    static const Zone empty;
    const auto it = zones_.constFind(key(p,l));
    return it == zones_.cend() ? empty : it.value();
}
DuelCard DuelState::create() { DuelCard c; c.id = nextId_++; return c; }
void DuelState::confirmIdentity(int p,int l,int s,int sub,quint32 code) {
    if(!code || !instanceAt(p,l,s,sub))return;
    reveal(p,at(p,l,s,sub),code);
}
int DuelState::setPriority(quint32 code,int l,int s) const {
    const auto type=code && cardType ? cardType(code) : 0;
    if(l==4) return type & 1;
    if(s==5) return (type & 0x80000) ? 1 : 0; // 场地魔法
    if(type & 0x80000) return 0;
    if(type & 4) return 3; // 陷阱
    if(type & 2) return (type & 0x10000) ? 2 : 1; // 速攻魔法优先于其他魔法
    return 0;
}
void DuelState::inferSet(int p,DuelCard& card,int l,int s) {
    // 只交换洗手后推测的卡名，不交换实例、连锁关系、已确认的卡或新抽的手牌。
    if(!card.handGuess) return;
    int priority=setPriority(*card.handGuess,l,s);
    DuelCard* best=nullptr;
    DuelCard* unknown=nullptr;
    for(auto& other:zone(p,2)) {
        if(!other.handGuess) continue;
        const int candidate=setPriority(*other.handGuess,l,s);
        if(candidate>priority) {
            priority=candidate;
            best=&other;
        }
        if(!*other.handGuess) unknown=&other;
    }
    if(best) card.handGuess.swap(best->handGuess);
    else if(!priority && unknown) card.handGuess.swap(unknown->handGuess);
    else if(!priority) card.handGuess=0; // 没有合法位置时不把不匹配的卡种画到场上。
}
// 只接受明确公开的卡号。选择候选、普通区域刷新和洗牌后的推测不能算作公开。
void DuelState::recordPublic(int player,quint32 code,DuelCard* card) {
    // 跨场特召或转移控制权不改变牌表归属。无法定位实例时才沿用消息中的玩家。
    if(card && card->owner>=0)player=card->owner;
    code &= 0x7fffffff;
    if(!code || player<0 || player>1) return;
    if(card)card->historyCodes[0]=card->historyCodes[1]=code;
    auto& codes=publicCodes[player];
    if(!codes.isEmpty() && codes.first()==code) return;
    codes.removeOne(code);
    codes.prepend(code);
}
void DuelState::reveal(int p,DuelCard& card,quint32 code) {
    code &= 0x7fffffff;
    if(!code) return;
    const auto previous=card.handGuess;
    card.handGuess.reset();
    for(auto& known:card.historyCodes)if(known!=code)known=0;
    if(card.code!=code) card.values.remove("currentNameCode");
    card.code=code;
    if(!previous || *previous==code) return;

    // 实际公开的位置与推测不符。只消耗一份同名推测，重复确认不会再扣一份。
    for(int l:{2,4,8}) {
        auto& cards=zone(p,l);
        auto it=std::find_if(cards.begin(),cards.end(),[code](const DuelCard& c){return c.handGuess==code;});
        if(it!=cards.end()) {it->handGuess=0;break;}
    }
    if(!*previous) return;
    // 被挤出的记忆优先归到手牌盖下的合适空位，其次放回仍不确定的手牌。
    for(int l:{4,8,2}) {
        auto& cards=zone(p,l);
        for(int i=0;i<cards.size();++i) {
            if(cards[i].handGuess==0 && (l==2 || setPriority(*previous,l,i)>0)) {
                cards[i].handGuess=previous;
                return;
            }
        }
    }
}
void DuelState::setHandInference(bool enabled) {
    if(inferHand_==enabled) return;
    inferHand_=enabled;
    // 关闭时只清除推测，保留仍能确定位置的明牌。
    if(!enabled && rememberOpponentHand)
        for(int l:{2,4,8}) for(auto& c:zone(perspectivePlayer^1,l)) c.handGuess.reset();
}
void DuelState::forgetHand(int p) {
    // 无法确定哪一张回到卡组。保留持续公开的手牌、独立确认的盖卡。
    for(int l:{2,4,8}) for(auto& c:zone(p,l)) {
        if(l==2 && !(c.position&5)) { c.code=0; c.values.clear(); }
        c.handGuess.reset();
    }
}
DuelCard& DuelState::at(int p, int l, int s, int sub) {
    auto& z = zone(p, l & 0x7f);
    if(s < 0 || s >= z.size() || !z[s].id) throw Error("卡片区域索引与服务器状态不一致");
    if(l & 0x80) {
        if(sub < 0 || sub >= z[s].overlays.size()) throw Error("素材索引无效");
        return z[s].overlays[sub];
    }
    return z[s];
}
DuelCard DuelState::remove(int p, int l, int s, int sub) {
    auto c = at(p,l,s,sub);
    if(l & 0x80) at(p,l & 0x7f,s).overlays.removeAt(sub);
    else if(l == 4 || l == 8) zone(p,l)[s] = {};
    else zone(p,l).removeAt(s);
    return c;
}
void DuelState::insert(int p, int l, int s, int sub, DuelCard c) {
    if(l & 0x80) {
        auto& parent = at(p,l & 0x7f,s);
        if(sub > parent.overlays.size()) throw Error("素材插入位置无效");
        parent.overlays.insert(sub,c);
    } else {
        auto& z = zone(p,l);
        if(s < 0 || s > z.size() || z.size() > 255) throw Error("卡片数量或插入位置无效");
        if(l == 4 || l == 8) {
            if(s >= z.size() || z[s].id) throw Error("场上卡位已占用");
            z[s] = c;
        } else z.insert(s,c);
    }
}
QMap<quint32,int> DuelState::remainingMain(const QList<quint32>& submitted) const {
    QMap<quint32,int> counts;
    if(!started || spectator_ || !ownDeckSize()) return counts;
    for(auto code:submitted) ++counts[code];
    // 每次从当前场面重算，洗牌、回卡组、重连和撤销不依赖旧位置或移动记录。
    // 只按原持有者扣除，控制权和素材所在怪兽都可能已换边。
    const auto subtract=[&](const DuelCard& c,int player,int location) {
        if(!c.id || (c.owner<0 ? player : c.owner)!=perspectivePlayer) return;
        const auto code=historyCode(c,player,location,perspectivePlayer);
        auto it=counts.find(code);
        if(it!=counts.end() && --it.value()==0) counts.erase(it);
    };
    for(int p:{0,1}) for(int l:{2,4,8,16,32,64}) for(const auto& c:zone(p,l)) {
        subtract(c,p,l);
        for(const auto& material:c.overlays) subtract(material,p,128);
    }
    return counts;
}
QVariantMap DuelState::present(const DuelCard& c, int location) const {
    auto v = c.values;
    const auto displayCode=c.handGuess.value_or(c.code);
    v.insert("instance", c.id); v.insert("code", displayCode);
    v.insert("empty", !c.id); v.insert("known", displayCode != 0 || !c.id);
    if(c.handGuess && displayCode) v.insert("inferred",true);
    v.insert("location", location);
    v.insert("viewLocked",location==16 && cannotCheckGrave_[perspectivePlayer]);
    // 确认过身份的手牌未必持续公开，手牌也不使用场上的盖放标记。
    if(location==2) v.insert("publicHand",bool(c.code && (c.position & 5)));
    v.insert("faceDown", location == 1 ? deckReversed == c.reversed : location != 2 && location != 128 && bool(c.position & 0xA));
    v.insert("defensePosition", location == 4 && bool(c.position & 0xC));
    v.insert("overlayCount", c.overlays.size());
    QVariantList materials;for(const auto& overlay:c.overlays) {auto card=present(overlay,128);card["faceDown"]=false;materials.append(card);}v.insert("overlayCards",materials);
    v.insert("effectActive", c.id != 0 && c.id == activeEffect_ && c.code != 0);
    v.insert("effectResolving", c.id != 0 && c.id == activeEffect_ && resolvingEffect_);
    v.insert("equipped",equipTargets_.contains(c.id));
    QVariantList equips,targets,chains,targetSources;
    // 同一张来源卡可能同时出现在装备、持续对象和连锁关系里。
    auto addSource=[&](QVariantList& related,int source) {
        related.append(source);
        if(!targetSources.contains(source)) targetSources.append(source);
    };
    if(c.id) {
        for(auto it=equipTargets_.cbegin();it!=equipTargets_.cend();++it) {
            if(it.key()==c.id && it.value()) equips.append(it.value());
            if(it.value()==c.id) addSource(equips,it.key());
        }
        for(auto it=cardTargets_.cbegin();it!=cardTargets_.cend();++it) {
            if(it.key()==c.id) for(int target:it.value()) targets.append(target);
            if(it.value().contains(c.id)) addSource(targets,it.key());
        }
        for(auto it=chainTargets_.cbegin();it!=chainTargets_.cend();++it) {
            const int source=chainLinks_.value(it.key()).value("instance").toInt();
            if(source==c.id) for(int target:it.value()) chains.append(target);
            if(it.value().contains(c.id) && source) addSource(chains,source);
        }
    }
    v.insert("equipRelated",equips);v.insert("targetRelated",targets);v.insert("chainRelated",chains);
    v.insert("targetSources",targetSources);
    return v;
}
// 只传递给本机子进程，保留核心玩家编号和区域下标。未知卡只占位，不复制手牌推测。
QJsonObject DuelState::synchroSnapshot(quint32 target,int extra) const {
    if(!started || perspectivePlayer!=turnPlayer || !instanceAt(perspectivePlayer,64,extra))return {};
    QJsonArray cards;
    for(auto it=zones_.cbegin();it!=zones_.cend();++it) {
        const int p=it.key()/256,zone=it.key()%256;
        for(int i=0;i<it->size();++i) {
            const auto& c=it.value()[i];
            if(!c.id)continue;
            auto code=c.handGuess.has_value() || (zone==16 && cannotCheckGrave_[perspectivePlayer])?0u:c.code;
            if(p==perspectivePlayer && zone==64 && i==extra) {
                if(code && code!=target)return {};
                code=target;
            }
            QJsonObject entry{{"player",p},{"zone",zone},{"slot",i},{"position",c.position},{"code",int(code)}};
            if((zone==4 || zone==8) && code) {
                for(const auto* key:{"level","type","currentRace","currentAttribute","status"})
                    if(c.values.contains(key))entry.insert(key,c.values.value(key).toInt());
            }
            cards.append(entry);
        }
    }
    return {{"player",perspectivePlayer},{"turn",turn},{"phase",phase},{"rule",rule},{"lp",QJsonArray{lp[0],lp[1]}},
        {"disabled",double(disabledField)},{"target",int(target)},{"extra",extra},{"cards",cards}};
}
QJsonObject DuelState::shadowSnapshot() const {
    // 使用协议坐标与稳定实例编号，绝不从界面卡图、洗牌前的位置或牌表补全未知槽位。
    QJsonArray cards,chain,uses;
    const auto entry=[&](const DuelCard& c,int p,int l,int slot) {
        const bool locked=l==16 && cannotCheckGrave_[perspectivePlayer];
        const auto code=locked || c.handGuess.has_value()?0u:c.code;
        QJsonObject a=code?QJsonObject::fromVariantMap(c.values):QJsonObject{};
        a["id"]=c.id;a["player"]=p;a["owner"]=c.owner<0?p:c.owner;
        a["zone"]=l;a["slot"]=slot;a["code"]=int(code);
        a["position"]=l==1?(c.reversed?1:8):c.position;
        if(c.previousZone) {
            a["from"]=c.previousZone;a["previousPlayer"]=c.previousPlayer;
            a["previousSlot"]=c.previousSlot;a["previousPosition"]=c.previousPosition;
        }
        if(c.summonKind) {
            a["summonedBy"]=c.summonedBy;a["summonKind"]=c.summonKind;a["summonTurn"]=c.summonTurn;
        }
        if(c.reason)a["reason"]=double(c.reason);
        if(c.reasonCard)a["reasonCard"]=c.reasonCard;
        if(equipTargets_.contains(c.id))a["equip"]=equipTargets_.value(c.id);
        if(cardTargets_.contains(c.id)) {
            QJsonArray ids;
            for(int target:cardTargets_.value(c.id))ids.append(target);
            a["targets"]=ids;
        }
        return a;
    };
    for(auto it=zones_.cbegin();it!=zones_.cend();++it) {
        const int p=it.key()/256,l=it.key()%256;
        for(int i=0;i<it->size();++i) {
            const auto& c=it.value()[i];
            if(!c.id)continue;
            cards.append(entry(c,p,l,i));
            for(int j=0;j<c.overlays.size();++j) {
                auto a=entry(c.overlays[j],p,128,j);
                a["host"]=c.id;
                cards.append(a);
            }
        }
    }
    for(auto it=chainLinks_.cbegin();it!=chainLinks_.cend();++it) {
        auto link=QJsonObject::fromVariantMap(it.value());
        QJsonArray ids;
        for(int id:chainTargets_.value(it.key()))ids.append(id);
        link["targets"]=ids;
        chain.append(link);
    }
    for(const auto& use:turnEffects_)uses.append(QJsonObject::fromVariantMap(use));
    return {{"turnPlayer",turnPlayer},{"turn",turn},{"phase",phase},{"rule",rule},{"view",perspectivePlayer},
        {"lp",QJsonArray{lp[0],lp[1]}},{"disabled",double(disabledField)},{"reversed",deckReversed},
        {"cards",cards},{"chain",chain},{"uses",uses}};
}
QVariantMap DuelState::scene() const {
    QVariantMap result;
    const QList<QPair<QString,int>> fields = {{"Hand",2},{"Monsters",4},{"Spells",8},{"Grave",16},{"Banished",32},{"Deck",1},{"Extra",64}};
    for(int relative = 0; relative < 2; ++relative) {
        int p = relative ^ perspectivePlayer;
        for(const auto& f : fields) {
            QVariantList cards;
            const auto& z = zone(p,f.second);
            const int count = f.second == 4 ? 5 : f.second == 8 ? 5 : int(z.size());
            for(int i = 0; i < count; ++i) {
                auto card=present(i < z.size() ? z[i] : DuelCard{},f.second);
                if(f.second==4 || f.second==8) card.insert("zoneDisabled",bool(disabledField & (1u << (p*16+(f.second==8?8:0)+i))));
                cards.append(card);
            }
            result.insert((relative ? "opponent" : "own") + f.first,cards);
        }
        QVariantList special;
        const auto& spells = zone(p,8);
        for(int s = 5; s < 8; ++s) {auto card=present(s < spells.size() ? spells[s] : DuelCard{},8);card["zoneDisabled"]=bool(disabledField&(1u<<(p*16+8+s)));special.append(card);}
        result.insert(relative ? "opponentSpecialSpells" : "ownSpecialSpells", special);
    }
    QVariantList extra;
    const auto& own = zone(perspectivePlayer,4);
    const auto& opponent = zone(perspectivePlayer ^ 1,4);
    for(int i = 0; i < 2; ++i) {
        DuelCard c = own.size() > i+5 ? own[i+5] : DuelCard{};
        const bool isOpponent=!c.id && opponent.size()>6-i && opponent[6-i].id;
        if(isOpponent) c = opponent[6-i];
        auto card=present(c,4);card.insert("relativePlayer",isOpponent?1:0);
        card.insert("zoneDisabled",bool(disabledField & ((1u << (perspectivePlayer*16+i+5)) | (1u << ((perspectivePlayer^1)*16+6-i)))));
        extra.append(card);
    }
    result.insert("extraMonsters",extra);
    return result;
}
// 只在 MSG_CHAINING 到 MSG_CHAINED 之间关联发动手续。结算时的公开另行展示。
int DuelState::declaringSource(int player) const {
    const auto it=chainLinks_.constFind(chainCount);
    if(it==chainLinks_.cend() || it->value("player").toInt()!=player || it->value("confirmed").toBool()
        || it->value("solved").toBool() || it->value("resolving").toBool())return 0;
    return it->value("instance").toInt();
}
QVariantMap DuelState::info() const {
    const QMap<int,QString> phases={{1,QStringLiteral("抽卡阶段")},{2,QStringLiteral("准备阶段")},{4,QStringLiteral("主要阶段 1")},
        {8,QStringLiteral("战斗开始")},{16,QStringLiteral("战斗阶段")},{32,QStringLiteral("伤害步骤")},{64,QStringLiteral("伤害计算")},
        {128,QStringLiteral("战斗结束")},{256,QStringLiteral("主要阶段 2")},{512,QStringLiteral("结束阶段")}};
    // MSG_CHAINING 已公开发动卡，立即记录连锁，底栏显现时机由界面决定，确认时沿用同一环。
    // 内部按实际玩家记录，切换录像视角时再换算连锁归属。
    QVariantList links;
    for(auto link:chainLinks_) {
        if(perspectivePlayer)link["player"]=link.value("player").toInt()^perspectivePlayer;
        // 发动地点留作历史，追踪只认当前可辨认的同一实例。
        const int id=link.value("instance").toInt(),number=link.value("number").toInt();
        const auto current=locationOf(id);
        const int location=current.value("location").toInt();
        link["currentLocation"]=location;
        const auto source=card(id);
        const bool visible=(location==2 || location==4 || location==8 || location==16 || location==32 || location==64)
            && !source.value("viewLocked").toBool() && !source.value("faceDown").toBool()
            && !source.value("inferred").toBool() && source.value("code").toUInt()
            && (location!=2 || current.value("player").toInt()==0 || source.value("publicHand").toBool());
        link["traceInstance"]=visible ? id : 0;
        if(visible)link["traceZone"]=current;
        QVariantList targets;
        for(int target:chainTargets_.value(number)) targets.append(target);
        link["targets"]=targets;
        links.append(link);
    }
    QVariantMap result{{"started",started},{"ownLP",lp[perspectivePlayer]},{"opponentLP",lp[perspectivePlayer^1]},
            {"turn",turn},{"turnPlayer",turnPlayer ^ perspectivePlayer},{"firstPlayer",perspectivePlayer},{"phase",phase},{"phaseName",phases.value(phase)},{"chains",chainCount},
            {"finished",winner>=0},{"winner",winner>=0 && winner<2?winner ^ perspectivePlayer:winner},{"winReason",winReason},
            {"deckReversed",deckReversed},{"disabledField",disabledField},{"chainLinks",links},{"rule",rule},{"cannotCheckGrave",cannotCheckGrave_[perspectivePlayer]}};
    int columns=0;
    for(int i=0;i<5;++i)
        if(impermanenceColumns_ & (1<<i)) columns|=columnBit(perspectivePlayer,i);
    result.insert("impermanenceColumns",columns);
    // 只存实例。回放切视角、同场移位或翻开守备怪兽时，按当前场面重新投影。
    if(attack_.attacker) {
        const auto from=locationOf(attack_.attacker);
        const auto to=attack_.defender ? locationOf(attack_.defender)
            : QVariantMap{{"player",from.value("player").toInt()^1},{"location",2}};
        if(from.value("location")==4 && (!attack_.defender || to.value("location")==4))
            result["attackDeclaration"]=QVariantMap{{"from",from},{"to",to}};
    }
    return result;
}
QVariantMap DuelState::locationOf(int id) const {
    if(!id) return {};
    for(auto z=zones_.cbegin();z!=zones_.cend();++z) for(int s=0;s<z.value().size();++s) {
        const auto& c=z.value()[s];
        // 连锁和悬停会频繁定位实例。只给命中的卡创建位置，素材沿用宿主的表示形式。
        int sub=-1;
        if(c.id!=id) {
            for(int i=0;i<c.overlays.size();++i)if(c.overlays[i].id==id){sub=i;break;}
            if(sub<0)continue;
        }
        QVariantMap position={{"player",z.key()/256 ^ perspectivePlayer},{"location",(z.key()%256)|(sub<0?0:128)},
                              {"sequence",s},{"position",c.position}};
        if(sub>=0)position["sub"]=sub;
        return position;
    }
    return {};
}
int DuelState::packedInstance(quint32 address) const {return instanceAt(address&255,(address>>8)&255,(address>>16)&255,(address>>24)&255);}
void DuelState::clearRelations(int id) {
    for(auto& link:chainLinks_)
        if(link.value("shownInstance").toInt()==id)link.remove("shownInstance");
    // 离区使作为对象的关系失效，不抹掉这张卡自己已经发动的效果。
    for(auto it=chainTargets_.begin();it!=chainTargets_.end();++it) {
        if(it.value().remove(id) && chainLinks_.contains(it.key()))
            chainLinks_[it.key()]["lostTarget"]=true;
    }
    equipTargets_.remove(id);cardTargets_.remove(id);
    for(auto it=equipTargets_.begin();it!=equipTargets_.end();) {if(it.value()==id) it=equipTargets_.erase(it);else ++it;}
    for(auto& targets:cardTargets_) targets.remove(id);
}
QVariantMap DuelState::card(int id) const {
    for(auto z=zones_.cbegin();z!=zones_.cend();++z) for(const auto& c : z.value()) {
        if(c.id == id) return present(c,z.key()%256);
        for(const auto& o : c.overlays) if(o.id == id) return present(o,128);
    }
    return {};
}
DuelState DuelState::replayHistoryView() const {
    // 仅供录像记账。场面、公开卡片和按玩家追踪的身份仍使用原始状态。
    auto view=*this;
    view.sharedHistory_=!spectator_;
    return view;
}
quint32 DuelState::historyCode(const DuelCard& c,int p,int l,int view) const {
    if(!c.id || c.handGuess || (l==16 && cannotCheckGrave_[view]))return 0;
    if(l==1)return 0; // 不从卡组顺序或录像里的卡号推断。
    if((l&128) || l==16 || (c.position&5) || (!spectator_ && p==view && c.code))
        return c.code;
    return c.historyCodes[view];
}
quint32 DuelState::historyCode(int p,int l,int s,int sub) const {
    if(!instanceAt(p,l,s,sub))return 0;
    const auto& host=zone(p,l&0x7f).at(s);
    const auto& card=l&128?host.overlays.at(sub):host;
    const auto code=historyCode(card,p,l,perspectivePlayer);
    return code || !sharedHistory_ ? code : historyCode(card,p,l,perspectivePlayer^1);
}
int DuelState::instanceAt(int p,int l,int s,int sub) const {
    if(p<0 || p>1 || !l) return 0;
    const auto& z=zone(p,l & 0x7f);
    if(s<0 || s>=z.size()) return 0;
    if(l & 0x80) return sub>=0 && sub<z[s].overlays.size()?z[s].overlays[sub].id:0;
    return z[s].id;
}
void DuelState::query(DuelCard& c, int p, int l, const QByteArray& bytes) {
    Reader r(bytes);
    const auto priorPublicHand=(l==2 && (c.position&5)) ? c.code : 0u;
    const auto hide=[&] {
        const bool set=(l==4 || l==8 || l==32) && (c.position&0xA);
        if(l==2 && tracksHand(p)) c.position=0xa;
        else if(!set) c.code=0;
        c.values.clear();
    };
    // RefreshSingle 的默认掩码含 0x100000 保留位，core 原样返回但不写字段。
    auto flags = r.u32() & ~quint32(0x100000);
    // 旧版服务端隐藏卡片时会清零整条记录，但保留原来的记录长度。
    if(!flags) { hide(); return; }
    bool hiddenCode=false;
    if(flags & ~quint32(0xEFFFFF)) throw Error(QString("未支持的卡片查询字段 0x%1").arg(flags,0,16).toUtf8().constData());
    for(quint32 bit = 1; bit <= 0x800000; bit <<= 1) {
        if(!(flags & bit)) continue;
        if(bit == 0x8000 || bit == 0x10000 || bit == 0x20000) {
            const auto count = r.u32(); if(count > 255) throw Error("查询列表过长");
            if(bit == 0x10000) {
                while(c.overlays.size() < int(count)) c.overlays.append(create());
                c.overlays.resize(count);
                for(auto& o : c.overlays) o.code = r.u32() & 0x7fffffff;
            } else if(bit==0x20000) {
                QVariantMap counters;
                for(quint32 i=0;i<count;++i) {auto value=r.u32();counters.insert(QString::number(value&0xffff),int(value>>16));}
                c.values.insert("counters",counters);
            } else {
                auto& targets=cardTargets_[c.id];targets.clear();
                for(quint32 i=0;i<count;++i) {const int id=packedInstance(r.u32());if(id) targets.insert(id);}
            }
        } else {
            auto value = r.u32();
            if(bit == 1) {
                hiddenCode=!(value & 0x7fffffff);
                if(hiddenCode) hide(); else reveal(p,c,value);
            }
            else if(bit == 2) c.position = int(value >> 24);
            // QUERY_ALIAS 是核心当前认定的卡名，卡图和脚本仍由 QUERY_CODE 决定。
            else if(bit == 4 && (l==4 || l==8)) c.values.insert("currentNameCode",value);
            else if(bit == 8) c.values.insert("type",value);
            else if(bit == 0x10) c.values.insert("level",value);
            else if(bit == 0x20) c.values.insert("rank",value);
            else if(bit == 0x100) c.values.insert("attack",qint32(value));
            else if(bit == 0x200) c.values.insert("defense",qint32(value));
            else if(bit == 0x400) c.values.insert("baseAttack",qint32(value));
            else if(bit == 0x800) c.values.insert("baseDefense",qint32(value));
            else if(bit == 0x1000) c.reason=value;
            else if(bit == 0x2000) c.reasonCard=value?packedInstance(value):0;
            else if(bit == 0x4000) {const int target=packedInstance(value);if(target) equipTargets_[c.id]=target;else equipTargets_.remove(c.id);}
            else if(bit == 0x40000 && value<2) c.owner=int(value);
            else if(bit == 0x80000) {
                c.values.insert("status",value);
                if(pendingImpermanence_.target && c.id==pendingImpermanence_.target) {
                    if(l==4 && (c.position&5) && (value&1)) impermanenceColumns_|=pendingImpermanence_.column;
                    pendingImpermanence_={};
                }
            }
            else if(bit == 0x200000) c.values.insert("lscale",value);
            else if(bit == 0x400000) c.values.insert("rscale",value);
            else if(bit == 0x40) c.values.insert("currentAttribute",value);
            else if(bit == 0x80) c.values.insert("currentRace",value);
            else if(bit == 0x800000) { c.values.insert("link",value); c.values.insert("linkMarkers",r.u32()); }
        }
    }
    if(hiddenCode || (c.position&0xA)) c.values.remove("currentNameCode");
    if(l==2 && (flags&2) && (c.position&5) && !hiddenCode && !c.handGuess && c.code!=priorPublicHand)
        recordPublic(p,c.code,&c);
    if(flags==1 && hiddenCode) {
        const auto padding=r.take(r.left());
        if(padding!=QByteArray(padding.size(),'\0')) throw Error("隐藏卡片填充字段无效");
    }
    r.end();
}
bool DuelState::selectChainOption(int player, quint32 option) {
    if(resolution_.link && resolution_.player==player && option &&
       (option>>4)==chainLinks_.value(resolution_.link).value("code").toUInt()) {
        if(resolution_.option==option)return false;
        resolution_.option=resolution_.option?0xffffffffu:option;
        return true;
    }
    // 发动时的选项在 MSG_CHAINING 之后、MSG_CHAINED 之前确定。结算中的其他选择不能覆盖它。
    auto it = chainLinks_.find(chainCount);
    if(it == chainLinks_.end()) return false;
    auto& link = it.value();
    if(link.value("confirmed").toBool() || link.value("resolving").toBool()
       || link.value("solved").toBool() || link.value("negated").toBool()
       || link.value("player").toInt() != player) return false;
    const auto description = link.value("description").toUInt();
    const auto code = description ? description >> 4 : link.value("code").toUInt();
    if(!code || (option >> 4) != code || link.value("selectedOption").toUInt() == option) return false;
    link.insert("selectedOption", option);
    return true;
}
void DuelState::recordChainChoice(int player, const QString& label) {
    // 发动手续只归到当前发动方。逆序处理时，效果可能让另一方做选择。
    // 展示文字独立于定位卡文的 selectedOption，宣言卡名、数字等也可回看。
    for(auto& link:chainLinks_) {
        if(link.value("solved").toBool() || link.value("negated").toBool())continue;
        if(!link.value("resolving").toBool() && (link.value("confirmed").toBool()
           || link.value("number").toInt()!=chainCount || link.value("player").toInt()!=player))continue;
        const auto previous=link.value("choiceText").toString();
        link["choiceText"]=previous.isEmpty()?label:previous+QStringLiteral("、")+label;
        return;
    }
}
bool DuelState::isImpermanenceHint(int player,quint32 mask) const {
    // 脚本只在实际注册列效果后提示该魔陷格，掩码以发动者为基准。
    if(player<0 || player>1 || !(mask&0x1f00) || (mask&(mask-1)))return false;
    for(const auto& link:chainLinks_)
        if(link.value("resolving").toBool() && !link.value("negated").toBool()
           && link.value("player").toInt()==player && isImpermanence(link.value("code").toUInt()))return true;
    return false;
}
void DuelState::checkImpermanenceResolution(int link) {
    // 联机服只向对方和观战者转发 HINT_ZONE。我方须等本环后的刷新确认目标从有效变为无效。
    const auto& entry=chainLinks_.value(link);
    if(!isImpermanence(entry.value("code").toUInt()) || entry.value("negated").toBool()
       || !entry.value("resolving").toBool() || spectator_)return;
    const int player=entry.value("player").toInt();
    if(player!=perspectivePlayer || chainTargets_.value(link).size()!=1)return;
    const int target=*chainTargets_[link].cbegin();
    const auto& spells=zone(player,8);
    for(int i=0;i<5;++i) {
        if(spells[i].id!=entry.value("instance").toInt() || !spells[i].flippedFromSet
           || (impermanenceColumns_&columnBit(player,i)))continue;
        for(const auto& monster:zone(player^1,4))
            if(monster.id==target && (monster.position&5) && !(monster.values.value("status").toUInt()&1))
                pendingImpermanence_={target,columnBit(player,i)};
        break;
    }
}
void DuelState::resumeOpponentMemory(const DuelState& previous) {
    if(!rememberOpponentHand || !inferHand_ || perspectivePlayer!=previous.perspectivePlayer)return;
    const int p=perspectivePlayer^1;
    // 断线期间已在其他位置亮出的同名卡要按份数扣除，不能在旧位置多显示一份。
    QMap<quint32,int> remaining;
    for(int l:{2,4,8,16,32,64}) {
        for(const auto& c:previous.zone(p,l))
            if(auto code=c.handGuess.value_or(c.code))++remaining[code];
        for(const auto& c:std::as_const(*this).zone(p,l))
            if(c.code)--remaining[c.code];
    }
    // 固定格先于手牌。手牌减少时，仅当新公开的位置能解释全部离手卡时才收拢其余位置。
    for(int l:{4,8,2}) {
        const auto& before=previous.zone(p,l);
        auto& now=zone(p,l);
        QSet<int> left;
        if(l==2 && now.size()<before.size()) {
            // 仍公开在手里的卡也要算进留手份数。相同卡名只扣一次实际离开的份数。
            auto kept=remaining;
            for(const auto& c:std::as_const(now))if(c.code)++kept[c.code];
            for(int i=0;i<before.size();++i) {
                const auto code=before[i].handGuess.value_or(before[i].code);
                if(code && --kept[code]<0)left.insert(i);
            }
            if(before.size()-left.size()!=now.size())continue;
        }
        for(int i=0,j=0;i<before.size() && j<now.size();++i) {
            if(left.contains(i))continue;
            auto& card=now[j++];
            const auto& old=before[i];
            if(!old.id || !card.id || card.code || !(card.position&0xa))continue;
            if(l!=2 && old.position!=card.position)continue;
            const auto code=old.handGuess.value_or(old.code);
            if(code && remaining.value(code)>0) {
                card.handGuess=code;
                --remaining[code];
            } else if(l==2 || old.handGuess)card.handGuess=0;
        }
    }
}
QMap<int,int> DuelState::resumeCards(const DuelState& previous) {
    // 快照没有旧实例号。只为同一方、同一区域、同格且卡号吻合的卡建立对应关系。
    // 不复用旧 id，避免旧询问、动画和悬停引用命中新牌。
    QMap<int,int> ids;
    for(int p:{0,1})for(int l:{2,4,8,16,32,64}) {
        const auto& before=previous.zone(p,l);
        auto& now=zone(p,l);
        for(int i=0;i<qMin(before.size(),now.size());++i) {
            const auto& old=before[i];
            auto& c=now[i];
            if(!c.code || c.code!=old.code || old.handGuess || c.handGuess)continue;
            if(c.owner>=0 && old.owner>=0 && c.owner!=old.owner)continue;
            if(l!=2 && bool(c.position&5)!=bool(old.position&5))continue;
            ids.insert(old.id,c.id);
            if(c.owner<0)c.owner=old.owner;
            for(int view:{0,1})if(!c.historyCodes[view])c.historyCodes[view]=old.historyCodes[view];
            c.previousZone=old.previousZone;c.previousPlayer=old.previousPlayer;
            c.previousSlot=old.previousSlot;c.previousPosition=old.previousPosition;
            if(l!=4 && l!=8)continue;
            // 攻守、指示物、素材和装备等均用本次查询值，只补全事件才提供的资料。
            c.summonTurn=old.summonTurn;c.summonKind=old.summonKind;c.summonedBy=old.summonedBy;
            c.unchangedSinceSummon=old.unchangedSinceSummon && c.position==old.position;
            c.flippedFromSet=old.flippedFromSet;
            c.fromFaceUpExtra=old.fromFaceUpExtra;
            if(c.position&5)for(const auto* key:{"descriptionHints","hintType","hintValue"})
                if(old.values.contains(key) && !c.values.contains(key))c.values.insert(key,old.values.value(key));
        }
    }
    return ids;
}
bool DuelState::fieldUnchanged(const DuelState& previous) const {
    for(int p:{0,1})for(int l:{4,8}) {
        const auto& before=previous.zone(p,l);
        const auto& now=zone(p,l);
        for(int i=0;i<now.size();++i) {
            const auto& c=now[i];
            if(bool(c.id)!=bool(previous.instanceAt(p,l,i)))return false;
            if(!c.id)continue;
            const auto& old=before[i];
            if(c.position!=old.position || c.code!=old.code || c.overlays.size()!=old.overlays.size())return false;
            if((c.values.value("status").toUInt()^old.values.value("status").toUInt())&1)return false;
        }
    }
    return true;
}
void DuelState::resumeRestrictions(const DuelState& previous,const QMap<int,int>& ids,const QSet<int>& continued) {
    const bool sameTurn=turn==previous.turn;
    resumePlayerHints(previous,!continued.isEmpty());
    activities_=previous.activities_;
    for(auto entry:previous.inferredRestrictions) {
        if(entry.carrier) {
            entry.carrier=ids.value(entry.carrier);
            if(!entry.carrier)continue;
        }
        if(entry.marked) {
            entry.marked=ids.value(entry.marked);
            if(!entry.marked)entry.values.markedCode=0;
        }
        if(!continued.contains(entry.link)) {
            if(entry.rule.expiry==Restriction::Chain)continue;
            entry.link=0;
        }
        inferredRestrictions.append(entry);
    }
    if(!sameTurn) {
        if(previous.turn)finishRestrictionTurn(previous.turn,previous.turnPlayer);
        startRestrictionTurn();
    }
    if(!sameTurn || phase!=previous.phase)updateRestrictionPhase();
}
void DuelState::resumeTurn(const DuelState& previous,bool receivedFieldMask) {
    // 服务端只回传回合方。回合次数随换人清空，仍在场的表侧卡和跨回合限制单独处理。
    turn=qMax(1,previous.turn+(turnPlayer!=previous.turnPlayer));
    if(perspectivePlayer!=previous.perspectivePlayer)return;
    resumeOpponentMemory(previous);
    const auto ids=resumeCards(previous);
    const bool sameTurn=turn==previous.turn;
    // 只认从第一环连续吻合的部分，防止新连锁使用同一环号时串入旧对象。
    QSet<int> continued;
    if(sameTurn)for(auto it=previous.chainLinks_.cbegin();it!=previous.chainLinks_.cend();++it) {
        auto link=chainLinks_.constFind(it.key());
        if(link==chainLinks_.cend())break;
        const auto& old=it.value();
        if(link->value("code")!=old.value("code") || link->value("description")!=old.value("description")
           || link->value("player")!=old.value("player") || link->value("location")!=old.value("location")
           || link->value("sequence")!=old.value("sequence"))break;
        continued.insert(it.key());
    }
    resumeRestrictions(previous,ids,continued);
    if(!sameTurn)return;
    // 常规 RequestField 不补发区域封锁。没有来源编号，场上有卡更换时不再沿用旧封锁。
    if(!receivedFieldMask && previous.disabledField && fieldUnchanged(previous))disabledField=previous.disabledField;
    const auto archive=[&](QVariantMap use) {
        // 原卡消失也保留按卡名计次的记录，只有成功对应的卡能命中单卡次数。
        use["instance"]=ids.value(use.value("instance").toInt());
        turnEffects_.append(use);
    };
    for(const auto& use:previous.turnEffects_)archive(use);
    impermanenceColumns_=previous.impermanenceColumns_;
    for(int p:{0,1})procedureOrigins_[p]=previous.procedureOrigins_[p];
    for(auto it=previous.chainLinks_.cbegin();it!=previous.chainLinks_.cend();++it) {
        const auto& old=it.value();
        auto link=chainLinks_.find(it.key());
        if(continued.contains(it.key())) {
            for(int target:previous.chainTargets_.value(it.key())) {
                if(int id=ids.value(target))chainTargets_[it.key()].insert(id);
                else link->insert("lostTarget",true);
            }
            if(old.value("unknownTarget").toBool())link->insert("unknownTarget",true);
            if(old.value("lostTarget").toBool())link->insert("lostTarget",true);
            if(int shown=ids.value(old.value("shownInstance").toInt())) {
                link->insert("shownInstance",shown);
                link->insert("shownCode",old.value("shownCode"));
            }
            if(previous.chainEvidence_.contains(it.key())) {
                auto evidence=previous.chainEvidence_.value(it.key());
                evidence.selected=ids.value(evidence.selected);
                chainEvidence_[it.key()]=evidence;
            }
            for(const auto* key:{"selectedOption","choiceText","solved","negated","activationNegated","phase","cardActivation",
                                 "idleActivation","triggerType","previousZone","moveReason","directAttack","earlierSummon",
                                 "unchangedSinceSummon","turnCounter","targeted","banishCost","releaseCost","fieldReset"})
                if(old.contains(key))link->insert(key,old.value(key));
        } else if(old.value("confirmed").toBool())archive(old);
    }
}
void DuelState::resetFieldCounts(int instance) {
    for(auto& entry:inferredRestrictions)if(instance && entry.marked==instance) {
        entry.marked=0;entry.values.markedCode=0;
    }
    inferredRestrictions.removeIf([instance](const auto& e){return instance && e.carrier==instance;});
    // 同一张实体卡离场再登场或盖下再翻开时，保留历史和卡名次数，重置场上单卡次数。
    const auto reset=[instance](QVariantMap& link) {
        if(link.value("instance").toInt()==instance && (link.value("location").toInt()&12))
            link["fieldReset"]=true;
    };
    for(auto& link:turnEffects_)reset(link);
    for(auto& link:chainLinks_)reset(link);
}
void DuelState::resetTurnUses() {
    impermanenceColumns_=0;
    pendingImpermanence_={};
    turnEffects_.clear();
    procedureOrigins_[0].clear();
    procedureOrigins_[1].clear();
    selectedHandSummon_=0;
    activationInstance_=openingSpell_=0;
    summonAttempt_={};
}
bool DuelState::mayPendulumSummon(int player) const {
    const auto& spells=zone(player,8);
    const auto scale=[&](int index){
        if(index>=spells.size()) return false;
        const auto& card=spells[index];
        if(!card.id || !(card.position&5)) return false;
        const auto type=cardType && card.code ? cardType(card.code) : 0u;
        return !type || (type&0x1000000u);
    };
    return (scale(0) && scale(4)) || (scale(6) && scale(7));
}
QVariantList DuelState::effectUses(quint32 code, int instance, int player,
                                   const std::function<quint32(quint32)>& scriptCode) const {
    QVariantList result;
    if(!code || !started || player<0 || player>1) return result;
    const auto original=scriptCode?scriptCode(code):code;
    const auto matches=[&](quint32 id) {return id==code || id==original || (scriptCode && scriptCode(id)==original);};
    const auto collect = [&](const QVariantMap& link) {
        if(!link.value("confirmed").toBool() || link.value("player").toInt()!=player
           || !matches(link.value("code").toUInt())) return;
        result.append(QVariantMap{{"description",link.value("description")},
            {"phase",link.value("phase")},{"chain",link.value("number")},
            {"ownTurn",turnPlayer==player},
            {"cardActivation",link.value("cardActivation")},
            {"idleActivation",link.value("idleActivation")},
            {"triggerType",link.value("triggerType")},
            {"previousZone",link.value("previousZone")},
            {"moveReason",link.value("moveReason")},
            {"directAttack",link.value("directAttack")},
            {"earlierSummon",link.value("earlierSummon")},
            {"unchangedSinceSummon",link.value("unchangedSinceSummon")},
            {"turnCounter",link.value("turnCounter")},
            {"targeted",link.value("targeted")},
            {"banishCost",link.value("banishCost")},
            {"releaseCost",link.value("releaseCost")},
            {"location",link.value("location")},
            {"selectedOption",link.value("selectedOption").toUInt()},
            {"sameInstance",instance && link.value("instance").toInt()==instance},
            {"fieldReset",link.value("fieldReset")},
            {"activationNegated",link.value("activationNegated").toBool()}});
    };
    for(const auto& link:turnEffects_) collect(link);
    for(const auto& link:chainLinks_) collect(link);
    int origins=0;
    for(auto it=procedureOrigins_[player].cbegin();it!=procedureOrigins_[player].cend();++it)
        if(matches(it.key())) origins|=it.value();
    if(origins) result.append(QVariantMap{{"description",0},{"summonOrigins",origins}});
    // 表侧期间的提示跟随具体实例，包括跨回合及控制权转移。仅采用核心仍保留的提示。
    if(instance) for(const int location:{4,8}) for(const auto& c:zone(player,location)) {
        if(c.id!=instance || !matches(c.code) || !(c.position&5)) continue;
        const auto hints=c.values.value("descriptionHints").toMap();
        for(auto it=hints.cbegin();it!=hints.cend();++it) {
            const auto id=it.key().toUInt();
            if((id>>4)==original) result.append(QVariantMap{{"description",id},{"faceUpHint",true}});
        }
    }
    return result;
}
void DuelState::applyCached(const QByteArray& frame) {
    if(!frame.startsWith(wire::restrictionHeader)) {apply(frame);return;}
    const bool extended=frame.startsWith(wire::restrictionParameters);
    Reader input(frame.mid(extended?wire::restrictionParameters.size():wire::restrictionHeader.size()));
    QList<CoreRestriction> entries;
    while(input.left()) {
        CoreRestriction e;
        e.player=input.u8();e.code=input.u32();e.kind=input.u16();e.description=input.u32();
        e.attached=input.u8()!=0;e.flags=input.u32();e.count=input.i32();e.owner=input.u8();
        if(e.player>1 || !e.code || entries.size()>=4096)throw Error("限制快照无效");
        if(extended) {
            e.extended=true;
            const auto state=input.u8();
            e.values.conditional=state&1;e.values.sameController=state&2;e.values.selfSummoned=state&4;
            e.hasLabel=state&8;e.opponent=state&16;
            e.values.label=input.u32();
            e.values.summons=input.u8();e.values.specials=input.u8();e.values.activations=input.i32();
            e.values.markedCode=input.u32();
            e.values.checkedMark=e.values.markedCode!=0xffffffffu;
            if(!e.values.checkedMark)e.values.markedCode=0;
        }
        entries.append(e);
    }
    activities_.clear();chainEvidence_.clear();
    coreRestrictions=entries;
    inferredRestrictions.clear();
}

void DuelState::recordDeclaration(int player,int type,quint32 value) {
    if(coreRestrictions || !chainLinks_.contains(chainCount))return;
    auto& link=chainLinks_[chainCount];
    if(link.value("player").toInt()!=player || link.value("confirmed").toBool())return;
    if(type==8)link["declaredCode"]=value;
    if(type==6)link["declaredRace"]=value;
}

void DuelState::countRestrictionSummon(bool special) {
    // 同一批特召只扣一次。协议不提供实际执行召唤的玩家时，避免把受益方当作执行者。
    for(auto& entry:inferredRestrictions) {
        if(entry.rule.parameter!=Restriction::Summons && !(special && entry.rule.parameter==Restriction::Specials))continue;
        auto& v=entry.values;
        if(resolvingEffect_ || summoningPlayer_<0) {v.specials=-1;continue;}
        if(entry.player==summoningPlayer_ && v.specials>=0)++v.specials;
    }
    summoningPlayer_=-1;
}

void DuelState::inferRestrictions(int link,Restriction::Trigger trigger) {
    if(coreRestrictions || !restrictionLookup || !chainLinks_.contains(link))return;
    const auto& item=chainLinks_.value(link);
    const auto code=item.value("code").toUInt();
    const int player=item.value("player").toInt();
    if(!code || player<0 || player>1 || item.value("negated").toBool())return;
    const auto desc=item.value("description").toUInt();
    auto rules=restrictionLookup(code);
    if((desc>>4) && (desc>>4)!=code)
        for(const auto& effect:restrictionLookup(desc>>4))
            if(effect.granted || (item.value("grantedHint").toUInt() && effect.evidence==Restriction::Granted))rules.append(effect);
    for(auto candidate:rules) {
        if(candidate.trigger!=trigger || (candidate.description!=desc && !candidate.otherDescriptions.contains(desc)) ||
           candidate.text.isEmpty() || candidate.clientHint)continue;
        if(candidate.originZones && !(candidate.originZones&item.value("location").toInt()))continue;
        if(candidate.checkActivation && (!item.contains("cardActivation") ||
           candidate.activationOnly!=item.value("cardActivation").toBool()))continue;
        if(candidate.expiry==Restriction::NextOwn) {
            candidate.expiry=Restriction::OwnEnd;
            candidate.count=turnPlayer==player?2:1;
        }
        if(candidate.tokenCode) {
            const auto summons=item.value("restrictionTokens").toList();
            for(const auto& v:summons) {
                const auto token=v.toMap();
                if(token.value("code").toUInt()==candidate.tokenCode)
                    inferredRestrictions.append({player,link,candidate,token.value("id").toInt()});
            }
        } else {
            InferredRestriction inferred{candidate.opponent?1-player:player,link,candidate};
            inferred.registeredTurn=turn;
            auto& values=inferred.values;
            if(!observeRestriction(inferred,item))continue;
            if(candidate.parameter==Restriction::MarkedMonster && !values.checkedMark && item.value("specialSuccess").toBool()) {
                inferred.marked=item.value("summonedInstance").toInt();
                values.markedCode=item.value("summonedCode").toUInt();
                values.checkedMark=inferred.marked && values.markedCode;
            }
            if(candidate.parameter==Restriction::Declaration)values.label=item.value("declaredCode").toUInt();
            if(candidate.parameter==Restriction::DeclaredRace)values.label=item.value("declaredRace").toUInt();
            if(candidate.parameter==Restriction::Summons || candidate.parameter==Restriction::Specials)
                values.summons=values.specials=0;
            registerActivity(candidate);
            inferredRestrictions.append(inferred);
            if(candidate.bothPlayers) {
                inferred.player=1-player;
                inferredRestrictions.append(inferred);
            }
        }
    }
}

QList<Restriction> DuelState::visibleRestrictions(int player,const RestrictionName& name,
                                                  const std::function<quint32(quint32)>& race,
                                                  const std::function<quint32(quint32)>& attribute) const {
    QList<Restriction> result;
    for(const auto& entry:inferredRestrictions)
        if(entry.player==player && !entry.carrier) {
            auto restriction=entry.rule;
            auto values=entry.values;
            using R=Restriction;
            const auto evidence=restriction.evidence;
            if(restriction.guard==R::NextTurnOnly && (entry.registeredTurn==turn || turnPlayer!=player))continue;
            if(restriction.exemptRace && activities_.contains(restriction.code)) {
                const auto& used=activities_.constFind(restriction.code)->used[player];
                values.activations=used.minimum>0?1:used.maximum==0?0:-1;
            }
            if(evidence==R::WhileNamedCard) {
                bool present=false;
                for(int loc:{4,8})for(const auto& c:zone(player,loc))
                    if(c.code==values.label && (c.position&5))present=true;
                if(!present)continue;
            }
            if(evidence==R::GraveMove || evidence==R::EquippedRace || evidence==R::TargetOriginalRace || evidence==R::FaceUpMonsterRace || evidence==R::FollowNormal ||
               evidence==R::SecondSummonRace)values.label=race?race(values.label):0;
            if(evidence==R::SummonedAttribute)values.label=attribute?attribute(values.label):0;
            restriction.text=restrictionText(restriction,values,name);
            if(evidence==R::Granted && !entry.marked)restriction.text="不能发动卡的效果";
            result.append(restriction);
        }
    if(!restrictionLookup)return result;
    // 只看公开表侧卡。衍生物按场上实例跟踪，不把同名的另一只当成原效果的载体。
    for(int controller:{0,1})for(int location:{4,8}) {
        const auto& cards=zone(controller,location);
        for(int slot=0;slot<cards.size();++slot) {
            const auto& c=cards[slot];
            if(!c.code || !(c.position&5))continue;
            const auto status=c.values.value("status").toUInt();
            if(location==4 && controller==player) {
                const auto hints=c.values.value("descriptionHints").toMap();
                for(auto it=hints.cbegin();it!=hints.cend();++it) {
                    const auto id=it.key().toUInt();
                    if(!(id>>4) || it.value().toInt()<1)continue;
                    for(const auto& notice:restrictionLookup(id>>4))
                        if(notice.evidence==Restriction::CardNotice && notice.hint==id &&
                           (!(status&1) || notice.unaffectedByDisable))result.append(notice);
                }
            }
            for(const auto& entry:inferredRestrictions) {
                if(entry.carrier!=c.id || ((status&1) && !entry.rule.unaffectedByDisable))continue;
                auto effect=entry.rule;
                if(effect.guard==Restriction::SameController && controller!=entry.player)continue;
                if(effect.guard==Restriction::SelfSummoned) {
                    if(controller!=player)continue;
                    const auto attr=c.values.value("currentAttribute").toUInt();
                    if(attr) {
                        effect.parameter=Restriction::Attribute;
                        effect.format="只能特召%1怪兽";
                        effect.text=restrictionText(effect,{attr},name);
                    }
                } else if(entry.player!=player)continue;
                if(effect.tokenCode && effect.tokenCode!=c.code)continue;
                result.append(effect);
            }
            for(const auto& effect:restrictionLookup(c.code)) {
                if(controller!=player && !effect.bothPlayers)continue;
                using R=Restriction;
                if(!effect.fieldZone || effect.clientHint || effect.text.isEmpty() || ((status&1) && !effect.unaffectedByDisable))continue;
                const auto count=[&](int p,int positions) {
                    const auto& monsters=zone(p,4);
                    return std::count_if(monsters.cbegin(),monsters.cend(),[&](const auto& m){return m.id && (m.position&positions);});
                };
                if(effect.evidence==R::DrawLock) {
                    bool found=false;
                    for(int loc:{4,8})for(const auto& card:zone(player,loc))
                        if((card.position&5) && card.code==effect.relatedCode)found=true;
                    if(!found)continue;
                }
                switch(effect.guard) {
                case R::Always:break;
                case R::NotForbidden:if(status&0x4000000)continue;break;
                case R::HasMonsters:if(!count(player,15))continue;break;
                case R::MoreMonsters:if(count(player,15)<=count(1-player,15))continue;break;
                case R::HasSetMonster:if(!count(player,10))continue;break;
                default:continue;
                }
                if(effect.fieldZone==location || (effect.fieldZone==0x100 && location==8 && slot==5) ||
                   (effect.fieldZone==0x200 && location==8 && (slot==0 || slot==4 || slot>=6) &&
                    cardType && (cardType(c.code)&0x1000000)))result.append(effect);
            }
        }
    }
    return result;
}

void DuelState::finishRestrictionTurn(int endingTurn,int endingPlayer) {
    for(auto& activity:activities_)for(auto& used:activity.used)used={};
    for(auto& entry:inferredRestrictions) {
        const auto until=entry.rule.expiry;
        const bool own=entry.player==endingPlayer;
        const bool due=((until==Restriction::NextTurnBattle || until==Restriction::NextMain) && own && entry.registeredTurn<endingTurn) ||
                       until==Restriction::End || (own && until==Restriction::OwnEnd) ||
                       (!own && until==Restriction::OtherEnd);
        if(due)--entry.rule.count;
        if(entry.values.activations>=0)entry.values.activations=0;
    }
    inferredRestrictions.removeIf([](const auto& entry){return entry.rule.count<=0;});
}
void DuelState::startRestrictionTurn() {
    // 被跳过的抽卡阶段没有阶段消息。只在受限方回合开始时消费一次。
    for(auto& entry:inferredRestrictions) {
        if(entry.player!=turnPlayer || entry.rule.expiry!=Restriction::NextDraw)continue;
        entry.rule.text="跳过下次抽卡阶段";
        --entry.rule.count;
    }
    inferredRestrictions.removeIf([](const auto& entry){return entry.rule.count<=0;});
}
void DuelState::updateRestrictionPhase() {
    // 直接进入结束阶段不会消费「下次战斗阶段」。
    inferredRestrictions.removeIf([&](const auto& entry) {
        return entry.player==turnPlayer && ((entry.registeredTurn<turn &&
            ((phase==8 && entry.rule.expiry==Restriction::NextTurnBattle) ||
             (phase>=4 && entry.rule.expiry==Restriction::NextMain))) ||
            (phase==8 && entry.rule.expiry==Restriction::NextBattle) ||
            ((phase==2 || phase==4) && entry.registeredTurn<turn && entry.rule.expiry==Restriction::NextStandby));
    });
}
void DuelState::apply(const QByteArray& b) {
    auto next = *this;
    Reader r(b); next.parse(r); r.end();
    *this = std::move(next);
}
void DuelState::parse(Reader& r) {
    const int msg = r.u8();
    // 保留中间的提示和区域查询。其他动作不能沿用前一次翻开的信息。
    if(msg!=2 && msg!=6 && msg!=7 && msg!=70) openingSpell_=0;
    if(msg==40 || msg==41 || msg==74) activationInstance_=0;
    if(msg==40 || msg==41 || msg==70 || msg==72 || msg==162 || msg==5) {
        batch_={};afterChain_.reset();resolution_={};
    }
    if(msg==70 || msg==74 || msg==5 || msg==162)pendingTargets_.clear();
    if(msg==74 || msg==5 || msg==162)chainEvidence_.clear();
    if(msg==5 || msg==162)activities_.clear();
    if(msg==54 || msg==64 || msg==90 || msg==110 || msg==161)beginFreeAction();
    if(msg!=6 && msg!=7)pendingImpermanence_={};
    // 同一实例离墓后可能在本次连锁内再次入墓。保留来源追踪，但不再沿用旧环的展示顺序。
    const auto leaveGrave = [this](int id, int player=-1, int sequence=-1) {
        for(auto& link : chainLinks_) {
            if(link.value("location").toInt()!=16) continue;
            if(link.value("instance").toInt()==id) link["leftGrave"]=true;
            // 移走发动前已在墓地的卡才降低当时的堆顶。原位交换不抽走位置。
            const int top=link.value("graveTop").toInt();
            if(sequence>=0 && sequence<=top && link.value("player").toInt()==player)
                link["graveTop"]=top-1;
        }
    };
    switch(msg) {
    case 4: {
        const auto types=cardType;
        const auto lookup=restrictionLookup;
        *this = DuelState{};
        restrictionLookup=lookup;
        cardType=types;
        const int player = r.u8(); perspectivePlayer = player & 1; rule = r.u8();
        spectator_=player&0x10;
        started = true; startLP = lp[0] = r.i32(); lp[1] = r.i32();
        for(int p = 0; p < 2; ++p) for(int l : {1,64}) {
            int count = r.u16(); if(count > 255) throw Error("初始卡组数量无效");
            for(int i = 0; i < count; ++i) zone(p,l).append(create());
        }
        break;
    }
    case 6: case 7: {
        int p = r.u8(), l = r.u8(), seq = msg == 7 ? r.u8() : 0;
        auto& z = zone(p,l);
        if(msg == 6 && !r.left()) break;
        do {
            const int size = int(r.u32()); if(size < 4) throw Error("查询记录长度无效");
            auto bytes = r.take(size - 4);
            if(seq >= z.size()) throw Error("查询超出区域长度");
            if(size > 4) {
                if(!z[seq].id) {
                    if(attack_.tracksZone(p,l))clearAttackDeclaration();
                    z[seq] = create();
                }
                query(z[seq],p,l,bytes);
            }
            ++seq;
        } while(msg == 6 && r.left());
        break;
    }
    case 50: {
        auto code = r.u32() & 0x7fffffff;
        int p = r.u8(), l = r.u8(), s = r.u8(), pos = r.u8();
        int np = r.u8(), nl = r.u8(), ns = r.u8(), npos = r.u8(); const auto reason=r.u32();
        if(!coreRestrictions && resolvingEffect_ && code && nl==16 && (reason&0x40)) {
            for(auto& link:chainLinks_)if(link.value("resolving").toBool() && link.value("player").toInt()==np)
                link["sentToGrave"]=link.contains("sentToGrave")?0u:code;
        }
        // 只在 MSG_CHAINING 到 MSG_CHAINED 之间采集本环费用，结算中的除外和解放不计。
        if((reason&0x80) && chainLinks_.contains(chainCount)) {
            auto& link=chainLinks_[chainCount];
            if(!link.value("confirmed").toBool() && p==link.value("player").toInt()) {
                if(l==2 && (reason&0x4000) && code && cardType && (cardType(code)&6))link["discardedSpellTrap"]=true;
                if(l==16 && nl==32 && (npos&5))link["banishCost"]=true;
                if(l==4 && (reason&2))link["releaseCost"]=true;
            }
        }
        auto c = l ? remove(p,l,s,pos) : create();
        restrictionMove(c,p,l,np,nl,npos,code,reason);
        if(l==4 && nl==4 && p!=np)
            inferredRestrictions.removeIf([&](const auto& entry){return entry.carrier==c.id && entry.rule.resetsOnControl;});
        // HintSelection 和取对象共用 MSG_BECOME_TARGET。只排除本环提示后付作费用的实例，
        // 先前连锁的真实对象仍由 clearRelations 正常记为离场。
        if((reason&0x80) && l!=nl && c.id)pendingTargets_.remove(c.id);
        if((l==4 || l==8) && (l!=nl || ((pos&5) && (npos&10))))resetFieldCounts(c.id);
        if(attack_.invalidatedByMove(p,l,np,nl,c.id))clearAttackDeclaration();
        // 先按离开前的视角记账。录像移动帧可能带私有卡号，随后区域刷新也可能清空身份。
        for(int view:{0,1})lastMoveCodes_[view]=historyCode(c,p,l,view);
        if(nl==1 || (nl==64 && !(npos&5)))c.forgetHistory();
        else for(int view:{0,1})c.historyCodes[view]=lastMoveCodes_[view];
        if(l==16 && (nl!=16 || p!=np || s!=ns)) leaveGrave(c.id,p,s);
        if(c.id==summonAttempt_.instance || !summonAttempt_.announced) summonAttempt_={};
        // 对手和录像没有本地选择。可能是灵摆召唤时，仅接受明确选中的手卡特召指令。
        if((l==2 || l==16) && nl==4 && p==np && p==turnPlayer && (phase==4 || phase==256)
           && !chainCount && reason==0x800 && (npos&5)) {
            if(!summonAttempt_.announced && (l==16 || selectedHandSummon_==c.id || !mayPendulumSummon(p)))
                summonAttempt_={c.id,l,false};
            selectedHandSummon_=0;
        }
        const bool set=(nl==4 || nl==8) && (npos&0xA);
        if(code) reveal(p,c,code);
        else {
            if(l==2 && tracksHand(p) && nl==1 && !c.code) forgetHand(p);
            if(l==2 && p==np && set) inferSet(p,c,nl,ns);
            // 原位置可追踪的已知卡可以回手、盖放或里侧除外。推测不随卡进入卡组。
            const bool hand=nl==2 && tracksHand(np);
            if(!hand && !set && !(nl==32 && (npos&0xA))) c.code=0;
            if(p!=np || (!hand && !set)) c.handGuess.reset();
        }
        if(c.owner<0)c.owner=l?p:np;
        c.previousZone=l;c.previousPlayer=p;c.previousSlot=s;c.previousPosition=l&128?0:pos;
        c.reason=reason;c.reasonCard=0;
        if(l!=nl) {c.summonKind=0;c.unchangedSinceSummon=false;}
        c.fromFaceUpExtra=l==64 && (pos&5);
        if(l!=8 || nl!=8 || set)c.flippedFromSet=false;
        c.position = npos;
        if(l==2 && nl==8 && p==np && (npos&5) && !resolvingEffect_) openingSpell_=c.id;
        c.values.remove("hintType");
        c.values.remove("hintValue");
        if(l!=nl || set) {
            c.values.remove("currentNameCode");
            c.values.remove("type");c.values.remove("currentRace");
        }
        if(l!=nl) {clearRelations(c.id);c.values.remove("equipped");if(l&12)c.values.remove("counters");}
        // 素材的 npos 表示叠放序号，不能按表里侧判定。
        if((nl&0x80) || (nl==16 && !cannotCheckGrave_[perspectivePlayer])
           || ((nl==4 || nl==8 || nl==32 || nl==64) && (npos&5)))
            recordPublic(np,code,&c);
        if(nl) insert(np,nl,ns,npos,c);
        break;
    }
    case 53: {
        auto code = r.u32(); int p=r.u8(),l=r.u8(),s=r.u8(); int oldPos=r.u8(),pos=r.u8();
        auto& c=at(p,l,s);
        c.flippedFromSet=l==8 && (oldPos&0xa) && (pos&5);
        if((l==4 || l==8) && (oldPos&5) && (pos&10))resetFieldCounts(c.id);
        c.unchangedSinceSummon=false;
        if(c.flippedFromSet && !resolvingEffect_) openingSpell_=c.id;
        for(int view:{0,1})c.historyCodes[view]=historyCode(c,p,l,view);
        reveal(p,c,code);
        if(pos&0xA) {
            c.values.remove("currentNameCode");
            c.values.remove("type");c.values.remove("currentRace");
        }
        if(pos&5) recordPublic(p,code,&c);
        c.position=pos;break;
    }
    case 54: {
        const auto code=r.u32();int p=r.u8(),l=r.u8(),s=r.u8();r.u8();
        if(code) confirmIdentity(p,l,s,0,code);
        if(resolution_.link && l==8 && resolution_.setInstance && resolution_.setInstance==instanceAt(p,l,s))
            ++resolution_.sets;
        break;
    }
    case 60: case 62: case 64: {
        auto code=r.u32(); int p=r.u8(),l=r.u8(),s=r.u8(),pos=r.u8();
        if(msg==60 || msg==62)summoningPlayer_=p;
        if(msg==62) {
            if(summonAttempt_.announced || summonAttempt_.instance!=instanceAt(p,l,s)) summonAttempt_={};
            else if(summonAttempt_.instance) summonAttempt_.announced=true;
        }
        auto& c=at(p,l,s); reveal(p,c,code); c.position=pos;
        if(!coreRestrictions && restrictionLookup && msg!=64 && l==4) {
            if(!(pos&5) || !code || !c.id)batch_={};
            else batch_.announced.append(Summon{c.id,p,c.previousZone,c.previousPlayer,c.code,c.reason});
        }
        if(!coreRestrictions && resolvingEffect_ && msg==62 && (pos&5)) {
            for(auto& link:chainLinks_)if(link.value("resolving").toBool() && link.value("player").toInt()==p) {
                link["summonedInstance"]=link.contains("summonedInstance")?0:c.id;
                link["summonedCode"]=c.code;
            }
        }
        if(msg==60 || msg==62 || msg==64) {c.summonedBy=p;c.summonKind=msg;c.summonTurn=turn;}
        c.unchangedSinceSummon=msg==60 || msg==62;
        if(pos&5) recordPublic(p,code,&c);
        if(msg==62) {
            // 特召消息没有召唤方式。仅使用本次公开的卡号和移动来源，避免把苏生播成额外召唤。
            specialSound="specialsummon";
            const auto type=code && cardType ? cardType(code&0x7fffffffu) : 0u;
            if(type&0x4000) {
                specialSound="token";
                if(!coreRestrictions && (pos&5) && !c.previousZone) {
                    for(auto& link:chainLinks_) {
                        if(!link.value("resolving").toBool() || link.value("player").toInt()!=p)continue;
                        auto tokens=link.value("restrictionTokens").toList();
                        tokens.append(QVariantMap{{"code",c.code},{"id",c.id}});
                        link["restrictionTokens"]=tokens;
                    }
                }
            }
            else if((type&0x1000000) && c.fromFaceUpExtra && !chainCount && mayPendulumSummon(p))
                specialSound="pendulum";
            else if(c.previousZone==64 && !c.fromFaceUpExtra) {
                if(type&0x40)specialSound="fusion";
                else if(type&0x2000)specialSound="synchro";
                else if(type&0x800000)specialSound="xyz";
                else if(type&0x4000000)specialSound="link";
            } else if((c.previousZone==2 || c.previousZone==1) && (type&0x80))specialSound="ritual";
        }
        break;
    }
    case 61: countRestrictionSummon(false);restrictionSuccess(false);break;
    case 63: {
        if(!coreRestrictions && resolvingEffect_)for(auto& link:chainLinks_)
            if(link.value("resolving").toBool() && link.contains("summonedInstance"))link["specialSuccess"]=true;
        countRestrictionSummon(true);restrictionSuccess(true);
        if(summonAttempt_.announced) for(const auto& c:zone(turnPlayer,4))
            if(c.id==summonAttempt_.instance && c.code && (c.position&5))
                procedureOrigins_[turnPlayer][c.code]|=summonAttempt_.origin;
        summonAttempt_={};
        break;
    }
    case 55: {
        auto code1=r.u32(); int p1=r.u8(),l1=r.u8(),s1=r.u8(),pos1=r.u8();
        auto code2=r.u32(); int p2=r.u8(),l2=r.u8(),s2=r.u8(),pos2=r.u8();
        auto& a=at(p1,l1,s1); auto& b=at(p2,l2,s2);
        if(attack_.invalidatedByMove(p1,l1,p2,l2,a.id,b.id))clearAttackDeclaration();
        reveal(p1,a,code1); reveal(p2,b,code2);
        if(l1==16) leaveGrave(a.id);
        if(l2==16) leaveGrave(b.id);
        a.position=pos1; b.position=pos2; std::swap(a,b); break;
    }
    case 90: {
        int p=r.u8(), count=r.u8();
        if(resolution_.link && p==resolution_.player && count>0)resolution_.drew=true;
        for(int i=0;i<count;++i) {
            const auto raw=r.u32();
            auto c=remove(p,1,int(zone(p,1).size())-1,0);
            c.forgetHistory();
            c.previousZone=1;c.previousPlayer=p;c.previousSlot=int(zone(p,1).size());c.previousPosition=c.position;
            c.reason=0x2000000;c.reasonCard=0;
            if((raw & 0x7fffffff) || !tracksHand(p)) c.code=raw & 0x7fffffff;
            c.position=(raw & 0x80000000) ? 0x5 : 0xa;
            if(raw & 0x80000000) recordPublic(p,raw,&c);
            zone(p,2).append(c);
        }
        break;
    }
    case 91: case 92: case 94: case 100: {
        int p=r.u8(); key(p,1); int value=r.i32();
        if(value < 0) throw Error("生命值变更无效");
        if(msg==100 && value==lp[p]/2 && chainLinks_.contains(chainCount)) {
            auto& link=chainLinks_[chainCount];
            if(!link.value("confirmed").toBool() && link.value("player").toInt()==p)link["halfPaid"]=true;
        }
        qint64 next = msg==94 ? value : qint64(lp[p]) + (msg==92 ? qint64(value) : -qint64(value));
        lp[p]=int(std::clamp<qint64>(next,0,2147483647)); break;
    }
    case 40:
        clearAttackDeclaration();
        if(turn)finishRestrictionTurn(turn,turnPlayer);
        turnPlayer=r.u8(); key(turnPlayer,1); ++turn; phase=0; resetTurnUses();
        startRestrictionTurn();
        break;
    case 41:
        phase=r.u16();
        updateRestrictionPhase();
        if(phase==0x20 || phase==0x40)attack_.defendingPlayer=-1;
        else clearAttackDeclaration();
        break;
    case 5: impermanenceColumns_=0;clearAttackDeclaration();winner=r.u8();winReason=r.u8();started=false;activeEffect_=0;chainCards_.clear();chainLinks_.clear();chainTargets_.clear();break;
    case 32: {
        int p=r.u8(); for(auto& c:zone(p,1)) { c.code=0; c.values.clear(); c.reversed=false; c.forgetHistory(); } break;
    }
    case 35: {
        const int p=r.u8();auto& deck=zone(p,1);auto& grave=zone(p,16);auto& extra=zone(p,64);
        for(const auto& c:std::as_const(grave)) leaveGrave(c.id);
        deck.swap(grave);
        for(auto it=deck.begin();it!=deck.end();) {
            it->forgetHistory();
            const auto type=it->values.contains("type")?it->values.value("type").toUInt():cardType?cardType(it->code):0;
            if(type & (0x40|0x2000|0x800000|0x4000000)) {
                auto c=*it;c.position=8;c.reversed=false;
                auto where=std::find_if(extra.begin(),extra.end(),[](const DuelCard& c){return c.position & 5;});
                extra.insert(where,c);it=deck.erase(it);
            } else {it->reversed=false;++it;}
        }
        break;
    }
    case 36: {
        const int location=r.u8(),count=r.u8();
        if((location!=4 && location!=8) || count>7) throw Error("盖卡洗切区域或数量无效");
        QVector<int> ids;QSet<int> seen;
        for(int i=0;i<count;++i) {
            const int p=r.u8(),l=r.u8(),s=r.u8();r.u8();
            if(l!=location) throw Error("盖卡洗切来源区域无效");
            auto& c=at(p,l,s);if(seen.contains(c.id)) throw Error("盖卡洗切来源重复");
            seen.insert(c.id);ids.append(c.id);c.code=0;c.handGuess.reset();c.values.clear();c.forgetHistory();
        }
        for(int i=0;i<count;++i) {
            const int p=r.u8(),l=r.u8(),s=r.u8();r.u8();
            if(!l) continue; // 对手视角不会获得被洗切卡片的新旧对应关系。
            if(l!=location) throw Error("盖卡洗切目标区域无效");
            auto& z=zone(p,l);auto source=std::find_if(z.begin(),z.end(),[&](const DuelCard& c){return c.id==ids[i];});
            if(source==z.end() || !seen.contains(at(p,l,s).id)) throw Error("盖卡洗切目标不在原列表中");
            std::swap(*source,z[s]);
        }
        break;
    }
    case 37: deckReversed=!deckReversed;break;
    case 56: disabledField=r.u32();break;
    case 33: case 39: {
        int p=r.u8(), count=r.u8(); auto& z=zone(p,msg==33?2:64);
        if(count > z.size() || (msg==33 && count!=z.size())) throw Error("洗牌数量与区域不一致");
        // 洗牌后仍可复述本环展示过的卡名，但不能再指认它的位置。
        if(msg==33)for(auto& link:chainLinks_)
            if(link.value("player").toInt()==p)link.remove("shownInstance");
        const auto previous=z;
        QMap<quint32,int> oldCounts,newCounts;
        QVector<quint32> codes;
        for(const auto& c:previous)if(msg==33 || !(c.position&5))++oldCounts[c.code];
        // 现行核心发送整个额外卡组，表侧卡也占一项但不参与洗牌。兼容只发里侧项的录像。
        for(int i=0;i<count;++i) {
            const auto code=r.u32() & 0x7fffffff;
            if(msg==39 && count==previous.size() && (previous[i].position&5))continue;
            codes.append(code);++newCounts[code];
        }
        count=int(codes.size());
        int read=0;
        for(auto& c:z) {
            if(msg==39 && (c.position & 5)) continue;
            if(read==count) break;
            const auto code=codes[read++];
            // 重排后实例跟着可唯一辨认的卡走，而非继续绑定原序号。
            // 同名多张或未公开卡无法确定对应关系，使用新实例，避免流光错标其他卡。
            if(code && oldCounts.value(code)==1 && newCounts.value(code)==1) {
                c=*std::find_if(previous.cbegin(),previous.cend(),[&](const DuelCard& old){return old.code==code && (msg==33 || !(old.position&5));});
            } else c=create();
            c.code=code;c.values.clear();c.handGuess.reset();c.forgetHistory();
            if(msg==33) c.position=0xa; // 洗手后由后续位置查询重新确认公开状态。
        }
        if(read!=count) throw Error("洗额外卡组数量与里侧卡片不一致");
        if(msg==33 && tracksHand(p) && inferHand_) {
            // 只沿用卡图的显示位置，不沿用实例。公开卡号可能随洗手包或随后的查询到达。
            for(int i=0;i<count;++i) z[i].handGuess=previous[i].handGuess.value_or(previous[i].code);
            for(auto& c:z) if(c.code) reveal(p,c,c.code);
        }
        break;
    }
    case 30: case 42: {
        int p=r.u8(), count=r.u8(); auto& z=zone(p,msg==30?1:64);
        int index=int(z.size())-1;
        if(msg==42) while(index>=0 && (z[index].position & 5)) --index;
        for(int i=0;i<count;++i) {
            auto code=r.u32(); r.skip(3);
            if(index<0) throw Error("确认牌顶数量无效");
            auto& card=z[index--];
            card.code=code & 0x7fffffff;
            recordPublic(p,code,&card);
        }
        break;
    }
    case 31: {
        int receiver=r.u8(); r.u8(); int count=r.u8();
        for(int i=0;i<count;++i) {
            auto code=r.u32(); int p=r.u8(),l=r.u8(),s=r.u8();
            auto* card=l?&at(p,l,s):nullptr;
            if(card) reveal(p,*card,code);
            if(resolution_.link && card && (code&0x7fffffff) && l==2 && receiver==1-p && p==resolution_.player)
                chainLinks_[resolution_.link]["publicHandGroup"]=true;
            if(resolution_.link && count==1 && card && (code&0x7fffffff)) {
                if(l==2 && p==resolution_.player && card->id==resolution_.hand)resolution_.added=code&0x7fffffff;
                if((l==1 && receiver==1-p) || (l==2 && resolution_.deckToHand[p]==card->id)) {
                    auto& revealed=resolution_.revealed[p];
                    if(!revealed.contains(code&0x7fffffff))revealed.append(code&0x7fffffff);
                }
            }
            // 只记录发动声明到确认之间实际亮出的另一张手牌。同名卡按实例区分。
            if(count==1 && l==2 && (code&0x7fffffff)) {
                if(!coreRestrictions && resolvingEffect_)for(auto& link:chainLinks_)
                    if(link.value("resolving").toBool() && link.value("player").toInt()==p)
                        link["confirmedHand"]=link.contains("confirmedHand")?0u:code&0x7fffffffu;
                const int source=declaringSource(p);
                if(source && source!=card->id) {
                    auto& link=chainLinks_[chainCount];
                    link["shownCode"]=code&0x7fffffff;
                    link["shownInstance"]=card->id;
                }
            }
            // 查卡和换备收录实际收到的确认。录像记录的接收方限制由 DuelJournal 处理。
            recordPublic(p,code,card);
        }
        break;
    }
    case 38: {
        int p=r.u8(), offset=r.u8(); auto code=r.u32(); auto& c=at(p,1,int(zone(p,1).size())-1-offset);
        c.code=code & 0x7fffffff;c.reversed=bool(code & 0x80000000);
        if(deckReversed!=c.reversed) recordPublic(p,code,&c);
        break;
    }
    case 70: {
        selectedHandSummon_=0;
        summonAttempt_={};
        const auto code=r.u32();const int p=r.u8(),l=r.u8(),s=r.u8(),sub=r.u8();
        const int cp=r.u8(),cl=r.u8(),cs=r.u8();const auto desc=r.u32();const int link=r.u8();
        if(!link) throw Error("连锁编号无效");
        activeEffect_=instanceAt(p,l,s,sub);resolvingEffect_=false;
        auto* source=activeEffect_?&at(p,l,s,sub):nullptr;
        if(source && code) reveal(p,*source,code);
        recordPublic(cp,code,source);
        chainCards_[link]=activeEffect_;chainCount=qMax(chainCount,link);
        chainLinks_[link]={{"number",link},{"phase",phase},{"instance",activeEffect_},{"code",code & 0x7fffffff},{"description",desc},
            {"player",cp},{"location",cl},{"sequence",cs},{"position",1},{"confirmed",false},{"solved",false}};
        if(!coreRestrictions && restrictionLookup && cp>=0 && cp<=1) {
            if(cl==8) {
                for(const auto& restriction:restrictionLookup(code&0x7fffffffu)) {
                    if(restriction.evidence!=Restriction::AbsentOnActivation || restriction.description!=desc)continue;
                    bool found=false;
                    for(int loc:{4,8})for(const auto& c:std::as_const(*this).zone(cp,loc))
                        if((c.position&5) && c.code==restriction.relatedCode)found=true;
                    if(!found)chainLinks_[link]["absentAtActivation"]=restriction.relatedCode;
                }
                bool empty=true;
                for(int loc:{4,8})for(const auto& c:std::as_const(*this).zone(1-cp,loc))if(c.id)empty=false;
                chainLinks_[link]["emptyOpponent"]=empty;
            }
            if(source && cl==4 && l==4 && (desc>>4) && (desc>>4)!=code) {
                const auto hints=source->values.value("descriptionHints").toMap();
                for(auto it=hints.cbegin();it!=hints.cend();++it)
                    if((it.key().toUInt()>>4)==(desc>>4))chainLinks_[link]["grantedHint"]=it.key().toUInt();
            }
        }
        if(cl==8 && l==8 && source && (source->position&5))
            chainLinks_[link]["cardActivation"]=openingSpell_==activeEffect_;
        if(!activities_.isEmpty())updateActivity(link,source,l,false);
        if(attack_.attacker) chainLinks_[link]["directAttack"]=!attack_.defender;
        if(cl==8 && l==8 && source && source->values.value("hintType").toInt()==1)
            chainLinks_[link]["turnCounter"]=source->values.value("hintValue");
        if(cl==16 && l==16 && source) chainLinks_[link]["banishCost"]=false;
        if(cl==4 && l==4 && source && source->unchangedSinceSummon && source->summonTurn==turn)
            chainLinks_[link]["unchangedSinceSummon"]=true;
        if(cl==4 && l==4 && source && source->summonKind && source->summonTurn>0 && source->summonTurn<turn)
            chainLinks_[link]["earlierSummon"]=true;
        // 只保存发动时仍在原区的同一实例。支付费用移走后不能反推发动前的移动。
        if(source && cl==l && cp==p && source->previousZone
           && (cl==16 || cl==32 || (cl==4 && source->summonKind==62 && source->summonTurn==turn))) {
            chainLinks_[link]["previousZone"]=source->previousZone;
            chainLinks_[link]["moveReason"]=source->reason;
        }
        if(activationInstance_ && activationInstance_==activeEffect_) {
            chainLinks_[link]["idleActivation"]=idleActivation_;
            if(!triggerType_.isEmpty()) chainLinks_[link]["triggerType"]=triggerType_;
        }
        activationInstance_=0;
        openingSpell_=0;
        if(cl==16) chainLinks_[link]["graveTop"]=int(zone(cp,16).size())-1;
        break;
    }
    case 71: {
        const int link=r.u8();
        if(!chainLinks_.contains(link))break;
        if(!chainLinks_[link].value("confirmed").toBool()) {
            countActivation(link,false);
            inferRestrictions(link,Restriction::Cost);
        }
        chainLinks_[link]["confirmed"]=true;
        if(link==chainCount && !pendingTargets_.isEmpty()) {
            chainLinks_[link]["targeted"]=true;
            // 未知位置可表示发生过取对象，但不能建立卡片关联。
            if(pendingTargets_.remove(0))chainLinks_[link]["unknownTarget"]=true;
            chainTargets_[link].swap(pendingTargets_);
            if(!coreRestrictions && restrictionLookup)rememberTarget(link);
            pendingTargets_.clear();
        }
        break;
    }
    case 72: {
        const int link=r.u8();
        activeEffect_=chainCards_.value(link);resolvingEffect_=true;
        if(chainLinks_.contains(link)) {
            if(chainLinks_[link].value("activationNegated").toBool() && chainEvidence_.value(link).counted)
                updateActivity(link,nullptr,0,true);
            beginResolution(link);
            chainLinks_[link]["resolving"]=true;
        }
        break;
    }
    case 73: case 75: case 76: {
        const int link=r.u8();
        if(msg==73)checkImpermanenceResolution(link);
        if(activeEffect_==chainCards_.value(link)) activeEffect_=0;
        if(chainLinks_.contains(link)) {
            auto& entry=chainLinks_[link];
            if(msg==73 && entry.value("resolving").toBool() && entry.value("confirmed").toBool())
                inferRestrictions(link,Restriction::Operation);
            if(msg==75 && entry.value("confirmed").toBool() && !entry.value("activationNegated").toBool())
                countActivation(link,true);
            if(resolution_.link==link)resolution_={};
            if(msg==75)inferredRestrictions.removeIf([link](const auto& e){return e.link==link && e.rule.oath;});
            entry["solved"]=msg==73;
            entry["resolving"]=false;
            if(msg!=73) entry["negated"]=true;
            if(msg==75) entry["activationNegated"]=true;
        }
        if(msg!=73) chainCards_[link]=0;
        break;
    }
    case 74:
        batch_={};resolution_={};
        inferredRestrictions.removeIf([](const auto& e){return e.rule.expiry==Restriction::Chain;});
        for(auto& e:inferredRestrictions)e.link=0;
        // 连锁结束才归档，保留本环最终的选项和发动无效状态。录像跳转随决斗状态一起重建。
        for(const auto& link:std::as_const(chainLinks_))
            if(link.value("confirmed").toBool()) turnEffects_.append(link);
        chainCount=0;chainCards_.clear();chainLinks_.clear();chainTargets_.clear();activeEffect_=0;resolvingEffect_=false;break;
    case 93: {
        const int source=packedInstance(r.u32()),target=packedInstance(r.u32());
        if(!source || !target) throw Error("装备关系卡片不存在");equipTargets_[source]=target;
        if(resolution_.link && resolution_.target==source && resolution_.summons.size()==1 &&
           resolution_.summons.first().id==target && resolution_.summons.first().from==2)
            resolution_.equipped=resolution_.targetCode;
        if(resolution_.link && resolution_.target==target)++resolution_.equipments;
        if(resolution_.link && resolution_.target==target)
            for(const auto& c:std::as_const(*this).zone(resolution_.player,8))
                if(c.id==source && c.previousZone==1 && (c.position&5) && c.code)
                    resolution_.deckEquip=resolution_.deckEquip?0xffffffffu:c.code;
        break;
    }
    case 95: {
        equipTargets_.remove(packedInstance(r.u32()));break;
    }
    case 96: case 97: {
        const int source=packedInstance(r.u32()),target=packedInstance(r.u32());
        if(!source || !target) throw Error("对象关系卡片不存在");
        if(msg==96) cardTargets_[source].insert(target);else cardTargets_[source].remove(target);break;
    }
    case 83: {
        const int n=r.u8();
        const bool declaring=chainLinks_.contains(chainCount) && !chainLinks_[chainCount].value("confirmed").toBool();
        for(int i=0;i<n;++i) {
            const int id=packedInstance(r.u32());
            if(declaring)pendingTargets_.insert(id);
            else if(id && chainCount)chainTargets_[chainCount].insert(id);
        }
        break;
    }
    case 161: { // MSG_TAG_SWAP 只替换三处私人区域，场上及墓地仍归全队共享。
        const int p=r.u8(), main=r.u8(), extra=r.u8(), faceUp=r.u8(), hand=r.u8();
        const auto top=r.u32();
        if(p>1 || faceUp>extra || (!main && top) || r.left()!=4*(extra+hand))
            throw Error("双打换人数据无效");
        tagPartner[p]^=1;
        for(int location:{1,2,64}) {
            auto& cards=zone(p,location);
            for(const auto& card:cards)clearRelations(card.id);
            cards.clear();
            const int count=location==1?main:location==2?hand:extra;
            for(int i=0;i<count;++i) {
                auto card=create();
                const quint32 raw=location==1?(i+1==main?top:0u):r.u32();
                card.code=raw&0x7fffffff;
                card.owner=p;
                if(location==1) card.reversed=bool(raw&0x80000000);
                else if((raw&0x80000000) || (location==64 && i>=extra-faceUp)) card.position=1;
                if(card.code && (location==1?deckReversed!=card.reversed:bool(card.position&5)))
                    recordPublic(p,card.code,&card);
                cards.append(card);
            }
        }
        break;
    }
    case 162: {
        resetTurnUses();
        for(auto& hints:playerHints)hints.clear();
        inferredRestrictions.clear();coreRestrictions.reset();summoningPlayer_=-1;
        zones_.clear(); started=true; rule=r.u8(); chainCount=0;chainCards_.clear();activeEffect_=0;resolvingEffect_=false;
        chainLinks_.clear();chainTargets_.clear();cardTargets_.clear();equipTargets_.clear();deckReversed=false;disabledField=0;cannotCheckGrave_[0]=cannotCheckGrave_[1]=false;
        for(int p=0;p<2;++p) {
            lp[p]=r.i32();
            for(int l:{4,8}) for(int s=0;s<(l==4?7:8);++s) {
                if(!r.u8()) { zone(p,l); continue; }
                auto c=create(); c.position=r.u8();
                if(l==4) { int n=r.u8(); for(int i=0;i<n;++i) c.overlays.append(create()); }
                zone(p,l)[s]=c;
            }
            for(int l:{1,2,16,32,64}) { int n=r.u8(); for(int i=0;i<n;++i) zone(p,l).append(create()); }
            const int faceup=r.u8();auto& extra=zone(p,64);
            if(faceup>extra.size()) throw Error("表侧额外卡片数量无效");
            for(int i=0;i<faceup;++i) extra[extra.size()-1-i].position=1;
        }
        chainCount=r.u8();
        for(int i=1;i<=chainCount;++i) {
            const auto code=r.u32();const int p=r.u8(),l=r.u8(),s=r.u8(),sub=r.u8();
            const int cp=r.u8(),cl=r.u8(),cs=r.u8();const auto desc=r.u32();
            chainCards_[i]=instanceAt(p,l,s,sub);
            chainLinks_[i]={{"number",i},{"instance",chainCards_[i]},{"code",code},{"description",desc},{"player",cp},
                {"location",cl},{"sequence",cs},{"position",1},{"confirmed",true},{"solved",false}};
            if(cl==16) chainLinks_[i]["graveTop"]=int(zone(cp,16).size())-1;
        }
        break;
    }
    case 2: {
        const int type=r.u8(), player=r.u8();
        const auto value=r.u32();
        if(type==6 || type==8)recordDeclaration(player,type,value);
        if(type==4) selectChainOption(player,value); // HINT_OPSELECTED，观战、练习和录像也会收到。
        if(type==11 && isImpermanenceHint(player,value))
            for(int i=0;i<5;++i)if(value==(1u<<(8+i)))impermanenceColumns_|=columnBit(player,i);
        break;
    }
    case 110: {
        const auto source=r.u32(),target=r.u32();
        attack_={packedInstance(source),packedInstance(target),int(source&0xff)^1};
        const int declaring=int(source&0xff);
        if(attack_.attacker && declaring<2)for(auto& entry:inferredRestrictions) {
            if(entry.player!=declaring || entry.rule.evidence!=Restriction::FirstAttacker || entry.values.checkedMark)continue;
            for(const auto& card:std::as_const(*this).zone(declaring,4))
                if(card.id==attack_.attacker && (card.position&5) && card.code) {
                    entry.marked=card.id;entry.values.markedCode=card.code;entry.values.checkedMark=true;
                }
        }
        // 有目标但无法定位时不能误画为直攻。
        if((target&0xff00) && !attack_.defender)clearAttackDeclaration();
        break;
    }
    case 112: case 114: clearAttackDeclaration();break;
    case 113: attack_.defendingPlayer=-1;break;
    // 这些事件只影响动画或提示，不改变上述区域、卡片身份与生命值。
    case 3: case 65: break;
    case 34: r.u8(); break;
    case 170: r.skip(4); break;
    case 133: r.skip(1); break;
    case 120: r.skip(8); break;
    case 101: case 102: {
        const auto type=r.u16();int p=r.u8(),l=r.u8(),s=r.u8();int count=r.u16();
        auto& c=at(p,l,s);auto counters=c.values.value("counters").toMap();const auto id=QString::number(type);
        const int next=counters.value(id).toInt()+(msg==101?count:-count);
        if(next>0) counters.insert(id,next);else counters.remove(id);
        c.values.insert("counters",counters);break;
    }
    case 111: {
        clearAttackDeclaration();
        for(int i=0;i<2;++i) {
            const int p=r.u8(),l=r.u8(),s=r.u8();r.u8();const int attack=r.i32(),defense=r.i32();r.u8();
            if(l) {auto& c=at(p,l,s);c.values.insert("attack",attack);c.values.insert("defense",defense);}
        }
        break;
    }
    case 160: {
        const int id=packedInstance(r.u32()),type=r.u8();const auto value=r.u32();
        for(auto& z:zones_)for(auto& c:z)if(c.id==id && id) {
            if(type==6 || type==7) {
                auto hints=c.values.value("descriptionHints").toMap();const auto key=QString::number(value);
                const int count=hints.value(key).toInt()+(type==6?1:-1);if(count>0)hints[key]=count;else hints.remove(key);c.values["descriptionHints"]=hints;
            } else {c.values["hintType"]=type;c.values["hintValue"]=value;}
        }
        break;
    }
    case 165: {
        const int p=r.u8(),type=r.u8();const auto value=r.u32();key(p,1);
        if(type!=6 && type!=7)break;
        auto& hints=playerHints[p];
        if(type==6) {
            auto& hint=hints[value];
            // 跨回合重叠时无法识别被解除的是哪一份，保留提示但不推算到期回合。
            if(!hint.count)hint.startTurn=turn;
            else if(hint.startTurn!=turn)hint.startTurn=0;
            ++hint.count;
        } else if(auto it=hints.find(value);it!=hints.end() && --it->count==0)hints.erase(it);
        if(value==38723936)cannotCheckGrave_[p]=hints.contains(value);
        break;
    }
    case 81: { r.u8(); int n=r.u8(); r.skip(n*4); break; }
    case 80: { int n=r.u8(); r.skip(n*4); break; }
    case 130: case 131: { r.u8(); int n=r.u8(); r.skip(n); break; }
    default: throw Error("收到尚未支持的决斗消息，已停止同步以避免错误场面");
    }
}
}
