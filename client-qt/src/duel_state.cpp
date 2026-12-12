#include "duel_state.h"
#include <algorithm>
#include <QSet>

namespace sidera {
using wire::Reader;
using wire::Error;
namespace {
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
bool DuelState::fitsSet(quint32 code,int l,int s) const {
    const auto type=code && cardType ? cardType(code) : 0;
    if(l==4) return type & 1;
    if(s==5) return type & 0x80000; // 场地魔法
    return (type & 6) && !(type & 0x80000);
}
void DuelState::inferSet(int p,DuelCard& card,int l,int s) {
    // 只交换洗手后推测的卡名，不交换实例、连锁关系、已确认的卡或新抽的手牌。
    if(!card.handGuess || fitsSet(*card.handGuess,l,s)) return;
    DuelCard* unknown=nullptr;
    for(auto& other:zone(p,2)) {
        if(!other.handGuess) continue;
        if(fitsSet(*other.handGuess,l,s)) {
            card.handGuess.swap(other.handGuess);
            return;
        }
        if(!*other.handGuess) unknown=&other;
    }
    if(unknown) card.handGuess.swap(unknown->handGuess);
    else card.handGuess=0; // 没有合法位置时不把不匹配的卡种画到场上。
}
void DuelState::reveal(int p,DuelCard& card,quint32 code) {
    code &= 0x7fffffff;
    if(!code) return;
    const auto previous=card.handGuess;
    card.handGuess.reset();
    card.code=code;
    if(!previous || *previous==code) return;

    // 实际公开的位置与推测不符。只消耗一份同名推测，重复确认不会再扣一份。
    for(int l:{2,4,8}) {
        auto& cards=zone(p,l);
        auto it=std::find_if(cards.begin(),cards.end(),[code](const DuelCard& c){return c.handGuess==code;});
        if(it!=cards.end()) {it->handGuess=0;break;}
    }
    if(!*previous) return;
    // 被挤出的记忆优先归到同批手牌盖下的合适空位，其次放回仍不确定的手牌。
    for(int l:{4,8,2}) {
        auto& cards=zone(p,l);
        for(int i=0;i<cards.size();++i) {
            if(cards[i].handGuess==0 && (l==2 || fitsSet(*previous,l,i))) {
                cards[i].handGuess=previous;
                return;
            }
        }
    }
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
QVariantMap DuelState::info() const {
    const QMap<int,QString> phases={{1,QStringLiteral("抽卡阶段")},{2,QStringLiteral("准备阶段")},{4,QStringLiteral("主要阶段 1")},
        {8,QStringLiteral("战斗开始")},{16,QStringLiteral("战斗阶段")},{32,QStringLiteral("伤害步骤")},{64,QStringLiteral("伤害计算")},
        {128,QStringLiteral("战斗结束")},{256,QStringLiteral("主要阶段 2")},{512,QStringLiteral("结束阶段")}};
    // MSG_CHAINING 已公开发动卡，底栏与中央发动动画同时显示，确认时沿用同一环。
    // 内部按实际玩家记录，切换录像视角时再换算连锁归属。
    QVariantList links;
    for(auto link:chainLinks_) {
        if(perspectivePlayer)link["player"]=link.value("player").toInt()^perspectivePlayer;
        links.append(link);
    }
    return {{"started",started},{"ownLP",lp[perspectivePlayer]},{"opponentLP",lp[perspectivePlayer^1]},
            {"turn",turn},{"turnPlayer",turnPlayer ^ perspectivePlayer},{"firstPlayer",perspectivePlayer},{"phase",phase},{"phaseName",phases.value(phase)},{"chains",chainCount},
            {"finished",winner>=0},{"winner",winner>=0 && winner<2?winner ^ perspectivePlayer:winner},{"winReason",winReason},
            {"deckReversed",deckReversed},{"disabledField",disabledField},{"chainLinks",links},{"rule",rule},{"cannotCheckGrave",cannotCheckGrave_[perspectivePlayer]}};
}
QVariantMap DuelState::locationOf(int id) const {
    if(!id) return {};
    for(auto z=zones_.cbegin();z!=zones_.cend();++z) for(int s=0;s<z.value().size();++s) {
        const auto& c=z.value()[s];
        QVariantMap position={{"player",z.key()/256 ^ perspectivePlayer},{"location",z.key()%256},{"sequence",s},{"position",c.position}};
        if(c.id==id) return position;
        for(int i=0;i<c.overlays.size();++i) if(c.overlays[i].id==id) {position["location"]=(z.key()%256)|128;position["sub"]=i;return position;}
    }
    return {};
}
int DuelState::packedInstance(quint32 address) const {return instanceAt(address&255,(address>>8)&255,(address>>16)&255,(address>>24)&255);}
void DuelState::clearRelations(int id) {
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
int DuelState::instanceAt(int p,int l,int s,int sub) const {
    if(p<0 || p>1 || !l) return 0;
    const auto& z=zone(p,l & 0x7f);
    if(s<0 || s>=z.size()) return 0;
    if(l & 0x80) return sub>=0 && sub<z[s].overlays.size()?z[s].overlays[sub].id:0;
    return z[s].id;
}
void DuelState::query(DuelCard& c, int p, int l, const QByteArray& bytes) {
    Reader r(bytes);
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
            else if(bit == 8) c.values.insert("type",value);
            else if(bit == 0x10) c.values.insert("level",value);
            else if(bit == 0x20) c.values.insert("rank",value);
            else if(bit == 0x100) c.values.insert("attack",qint32(value));
            else if(bit == 0x200) c.values.insert("defense",qint32(value));
            else if(bit == 0x400) c.values.insert("baseAttack",qint32(value));
            else if(bit == 0x800) c.values.insert("baseDefense",qint32(value));
            else if(bit == 0x4000) {const int target=packedInstance(value);if(target) equipTargets_[c.id]=target;else equipTargets_.remove(c.id);}
            else if(bit == 0x80000) c.values.insert("status",value);
            else if(bit == 0x200000) c.values.insert("lscale",value);
            else if(bit == 0x400000) c.values.insert("rscale",value);
            else if(bit == 0x40) c.values.insert("currentAttribute",value);
            else if(bit == 0x80) c.values.insert("currentRace",value);
            else if(bit == 0x800000) { c.values.insert("link",value); c.values.insert("linkMarkers",r.u32()); }
        }
    }
    if(flags==1 && hiddenCode) {
        const auto padding=r.take(r.left());
        if(padding!=QByteArray(padding.size(),'\0')) throw Error("隐藏卡片填充字段无效");
    }
    r.end();
}
void DuelState::apply(const QByteArray& b) {
    auto next = *this;
    Reader r(b); next.parse(r); r.end();
    *this = std::move(next);
}
void DuelState::parse(Reader& r) {
    const int msg = r.u8();
    switch(msg) {
    case 4: {
        const auto types=cardType;
        *this = DuelState{};
        cardType=types;
        const int player = r.u8(); perspectivePlayer = player & 1; rule = r.u8();
        started = true; lp[0] = r.i32(); lp[1] = r.i32();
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
                if(!z[seq].id) z[seq] = create();
                query(z[seq],p,l,bytes);
            }
            ++seq;
        } while(msg == 6 && r.left());
        break;
    }
    case 50: {
        auto code = r.u32() & 0x7fffffff;
        int p = r.u8(), l = r.u8(), s = r.u8(), pos = r.u8();
        int np = r.u8(), nl = r.u8(), ns = r.u8(), npos = r.u8(); r.u32();
        auto c = l ? remove(p,l,s,pos) : create();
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
        c.position = npos;
        if(l!=nl) {clearRelations(c.id);c.values.remove("equipped");if(l&12)c.values.remove("counters");}
        if(nl) insert(np,nl,ns,npos,c);
        break;
    }
    case 53: {
        auto code = r.u32(); int p=r.u8(),l=r.u8(),s=r.u8(); r.u8(); int pos=r.u8();
        auto& c=at(p,l,s);
        reveal(p,c,code);
        c.position=pos;break;
    }
    case 54: {
        const auto code=r.u32();int p=r.u8(),l=r.u8(),s=r.u8();r.u8();
        if(code) confirmIdentity(p,l,s,0,code);
        break;
    }
    case 60: case 62: case 64: {
        auto code=r.u32(); int p=r.u8(),l=r.u8(),s=r.u8(),pos=r.u8();
        auto& c=at(p,l,s); reveal(p,c,code); c.position=pos; break;
    }
    case 55: {
        auto code1=r.u32(); int p1=r.u8(),l1=r.u8(),s1=r.u8(),pos1=r.u8();
        auto code2=r.u32(); int p2=r.u8(),l2=r.u8(),s2=r.u8(),pos2=r.u8();
        auto& a=at(p1,l1,s1); auto& b=at(p2,l2,s2);
        reveal(p1,a,code1); reveal(p2,b,code2);
        a.position=pos1; b.position=pos2; std::swap(a,b); break;
    }
    case 90: {
        int p=r.u8(), count=r.u8();
        for(int i=0;i<count;++i) {
            const auto raw=r.u32();
            auto c=remove(p,1,int(zone(p,1).size())-1,0);
            if((raw & 0x7fffffff) || !tracksHand(p)) c.code=raw & 0x7fffffff;
            c.position=(raw & 0x80000000) ? 0x5 : 0xa;
            zone(p,2).append(c);
        }
        break;
    }
    case 91: case 92: case 94: case 100: {
        int p=r.u8(); key(p,1); int value=r.i32();
        if(value < 0) throw Error("生命值变更无效");
        qint64 next = msg==94 ? value : qint64(lp[p]) + (msg==92 ? qint64(value) : -qint64(value));
        lp[p]=int(std::clamp<qint64>(next,0,2147483647)); break;
    }
    case 40: turnPlayer=r.u8(); key(turnPlayer,1); ++turn; phase=0; break;
    case 41: phase=r.u16(); break;
    case 5: winner=r.u8();winReason=r.u8();started=false;activeEffect_=0;chainCards_.clear();chainLinks_.clear();chainTargets_.clear();break;
    case 32: {
        int p=r.u8(); for(auto& c:zone(p,1)) { c.code=0; c.values.clear(); c.reversed=false; } break;
    }
    case 35: {
        const int p=r.u8();auto& deck=zone(p,1);auto& grave=zone(p,16);auto& extra=zone(p,64);
        deck.swap(grave);
        for(auto it=deck.begin();it!=deck.end();) {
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
            seen.insert(c.id);ids.append(c.id);c.code=0;c.handGuess.reset();c.values.clear();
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
        const auto previous=z;
        QMap<quint32,int> oldCounts,newCounts;
        QVector<quint32> codes;
        for(const auto& c:previous)if(msg==33 || !(c.position&5))++oldCounts[c.code];
        for(int i=0;i<count;++i){const auto code=r.u32() & 0x7fffffff;codes.append(code);++newCounts[code];}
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
            c.code=code;c.values.clear();c.handGuess.reset();
            if(msg==33) c.position=0xa; // 洗手后由后续位置查询重新确认公开状态。
        }
        if(read!=count) throw Error("洗额外卡组数量与里侧卡片不一致");
        if(msg==33 && tracksHand(p)) {
            // 服务器通常先把卡号全置零，随后再刷新公开手牌。重排后不沿用旧实例。
            QVector<quint32> remembered;
            for(const auto& old:previous) {
                const auto code=old.handGuess.value_or(old.code);
                if(!code) continue;
                if(newCounts.value(code)>0) --newCounts[code];
                else remembered.append(code);
            }
            int i=0;
            for(auto& c:z) if(!c.code) c.handGuess=remembered.value(i++);
        }
        break;
    }
    case 30: case 42: {
        int p=r.u8(), count=r.u8(); auto& z=zone(p,msg==30?1:64);
        int index=int(z.size())-1;
        if(msg==42) while(index>=0 && (z[index].position & 5)) --index;
        for(int i=0;i<count;++i) { auto code=r.u32(); r.skip(3); if(index<0) throw Error("确认牌顶数量无效"); z[index--].code=code; } break;
    }
    case 31: {
        r.u8(); r.u8(); int count=r.u8();
        for(int i=0;i<count;++i) { auto code=r.u32(); int p=r.u8(),l=r.u8(),s=r.u8(); if(l) reveal(p,at(p,l,s),code); }
        break;
    }
    case 38: {
        int p=r.u8(), offset=r.u8(); auto code=r.u32(); auto& c=at(p,1,int(zone(p,1).size())-1-offset);
        c.code=code & 0x7fffffff;c.reversed=bool(code & 0x80000000);break;
    }
    case 70: {
        const auto code=r.u32();const int p=r.u8(),l=r.u8(),s=r.u8(),sub=r.u8();
        const int cp=r.u8(),cl=r.u8(),cs=r.u8();const auto desc=r.u32();const int link=r.u8();
        if(!link) throw Error("连锁编号无效");
        activeEffect_=instanceAt(p,l,s,sub);resolvingEffect_=false;
        if(activeEffect_ && code) reveal(p,at(p,l,s,sub),code);
        chainCards_[link]=activeEffect_;chainCount=qMax(chainCount,link);
        chainLinks_[link]={{"number",link},{"instance",activeEffect_},{"code",code & 0x7fffffff},{"description",desc},
            {"player",cp},{"location",cl},{"sequence",cs},{"position",1},{"confirmed",false},{"solved",false}};
        break;
    }
    case 71: {const int link=r.u8();if(chainLinks_.contains(link)) chainLinks_[link]["confirmed"]=true;break;}
    case 72: {const int link=r.u8();activeEffect_=chainCards_.value(link);resolvingEffect_=true;if(chainLinks_.contains(link))chainLinks_[link]["resolving"]=true;break;}
    case 73: case 75: case 76: {
        const int link=r.u8();
        if(activeEffect_==chainCards_.value(link)) activeEffect_=0;
        if(chainLinks_.contains(link)) {
            auto& entry=chainLinks_[link];
            entry["solved"]=msg==73;
            entry["resolving"]=false;
            if(msg!=73) entry["negated"]=true;
        }
        if(msg!=73) chainCards_[link]=0;
        break;
    }
    case 74: chainCount=0;chainCards_.clear();chainLinks_.clear();chainTargets_.clear();activeEffect_=0;resolvingEffect_=false;break;
    case 93: {
        const int source=packedInstance(r.u32()),target=packedInstance(r.u32());
        if(!source || !target) throw Error("装备关系卡片不存在");equipTargets_[source]=target;break;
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
        const int n=r.u8();for(int i=0;i<n;++i) {const int id=packedInstance(r.u32());if(id && chainCount) chainTargets_[chainCount].insert(id);}break;
    }
    case 162: {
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
        }
        break;
    }
    // 这些事件只影响动画或提示，不改变上述区域、卡片身份与生命值。
    case 2: r.skip(6); break;
    case 3: case 61: case 63: case 65: case 112: case 113: case 114: break;
    case 34: r.u8(); break;
    case 170: r.skip(4); break;
    case 133: r.skip(1); break;
    case 110: case 120: r.skip(8); break;
    case 101: case 102: {
        const auto type=r.u16();int p=r.u8(),l=r.u8(),s=r.u8();int count=r.u16();
        auto& c=at(p,l,s);auto counters=c.values.value("counters").toMap();const auto id=QString::number(type);
        const int next=counters.value(id).toInt()+(msg==101?count:-count);
        if(next>0) counters.insert(id,next);else counters.remove(id);
        c.values.insert("counters",counters);break;
    }
    case 111: {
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
        if(value==38723936 && (type==6 || type==7))cannotCheckGrave_[p]=type==6;
        break;
    }
    case 81: { r.u8(); int n=r.u8(); r.skip(n*4); break; }
    case 80: { int n=r.u8(); r.skip(n*4); break; }
    case 130: case 131: { r.u8(); int n=r.u8(); r.skip(n); break; }
    default: throw Error("收到尚未支持的决斗消息，已停止同步以避免错误场面");
    }
}
}
