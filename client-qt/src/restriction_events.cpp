#include "duel_state.h"
#include <algorithm>
#include <utility>

namespace sidera {
namespace {
using R=Restriction;
constexpr quint32 material=0x8, synchro=0x80000, linkMaterial=0x10000000, procedure=0x800;
bool active(const DuelCard& card) {
    return card.id && (card.position&5) && !(card.values.value("status").toUInt()&1);
}
}

void DuelState::rememberTarget(int link) {
    const auto targets=chainTargets_.value(link);
    if(targets.size()!=1 || chainLinks_.value(link).value("unknownTarget").toBool())return;
    for(int p:{0,1})for(const auto& c:std::as_const(*this).zone(p,4)) {
        if(c.id!=*targets.cbegin() || !(c.position&5) || !c.code || c.handGuess)continue;
        auto& evidence=chainEvidence_[link];
        evidence.selected=c.id;
        evidence.linkValue=c.values.value("link").toUInt();
        return;
    }
}

void DuelState::beginResolution(int link) {
    resolution_={};
    if(coreRestrictions || !restrictionLookup || !chainLinks_.contains(link))return;
    auto& facts=resolution_;
    facts.link=link;
    facts.player=chainLinks_.value(link).value("player").toInt();
    const auto targets=chainTargets_.value(link);
    if(chainLinks_.value(link).value("unknownTarget").toBool())return;
    const auto saved=chainEvidence_.value(link);
    if(saved.selected && (targets.isEmpty() || (targets.size()==1 && targets.contains(saved.selected)))) {
        facts.selected=saved.selected;
        facts.linkValue=saved.linkValue;
    }
    if(targets.isEmpty())return;
    // 在处理开始时冻结对象的当前数值。此后送墓、回手会解除原对象关系。
    bool incomplete=false;
    for(int p:{0,1})for(int location:{4,16}) {
        if(location==16 && cannotCheckGrave_[perspectivePlayer])continue;
        for(const auto& c:std::as_const(*this).zone(p,location)) {
            if(!targets.contains(c.id) || !(c.position&5))continue;
            if(!c.code || c.handGuess) {incomplete=true;continue;}
            if(location==4) {
                const auto race=c.values.value("currentRace").toUInt();
                if(!race)incomplete=true;
                facts.races|=race;
            }
            if(targets.size()!=1)continue;
            facts.target=c.id;
            facts.targetCode=c.code;
            facts.attribute=c.values.value("currentAttribute").toUInt();
            if(location==4)facts.targetType=c.values.value("type").toUInt();
            if(!facts.linkValue)facts.linkValue=c.values.value("link").toUInt();
        }
    }
    if(incomplete)facts.races=0;
}

void DuelState::restrictionMove(const DuelCard& card,int p,int l,int np,int nl,int pos,quint32 code,quint32 reason) {
    if(coreRestrictions || !restrictionLookup)return;
    // 素材只属于紧随其后的出场。插入另一张非素材卡的移动时，不能向后借用召唤方式。
    if((batch_.materials || batch_.procedure) && batch_.announced.isEmpty() &&
       !(l==4 && (reason&(material|procedure))) && !(l==64 && nl==4))batch_={};
    if(l==4 && nl!=4) {
        if(nl&0x80)++batch_.overlaid;
        if((card.position&5) && card.code && !card.handGuess) {
            for(auto candidate:restrictionLookup(card.code)) {
                if(candidate.trigger!=R::LeaveField || candidate.text.isEmpty())continue;
                InferredRestriction entry{p,0,candidate};
                entry.registeredTurn=turn;
                inferredRestrictions.append(entry);
            }
        }
        // 有些服务端在连锁确认后才刷新连接值。离场前仍可补齐同一实例的公开查询。
        if((card.position&5) && card.code && !card.handGuess) {
            for(auto it=chainEvidence_.begin();it!=chainEvidence_.end();++it) {
                if(it->selected==card.id && !it->linkValue && chainTargets_.value(it.key()).contains(card.id))
                    it->linkValue=card.values.value("link").toUInt();
            }
        }
        if((reason&0x1a)==0x1a)batch_.tribute[p]=true;
        if(reason==procedure && nl==16)++batch_.procedure;
        const auto method=reason&(synchro|linkMaterial);
        if(method && (reason&material)) {
            batch_.method|=method;
            ++batch_.materials;
        }
        if(std::any_of(batch_.announced.cbegin(),batch_.announced.cend(),[&](const Summon& s){return s.id==card.id;})) {
            batch_={};afterChain_.reset();
        }
    }
    auto& f=resolution_;
    if(!f.link)return;
    // 解放对方怪兽也能成功。先按实例与原因判定，再筛选发动方自己的移动。
    if(l==4 && nl!=4) {
        if(f.target==card.id && (reason&0x42)==0x42)f.released=true;
        else if(f.selected==card.id || (reason&2))f.uncertainRelease=true;
    }
    if(l==4 && nl==4 && p!=np && np==f.player && (pos&5))f.taken=f.taken?-1:card.id;
    if(p!=np)return;
    if(l==1 && nl==2 && (reason&0x40))f.deckToHand[p]=card.id;
    if(l==1 && nl==16 && (reason&0x41)==0x41 && code && !cannotCheckGrave_[perspectivePlayer] &&
       !f.revealed[p].contains(code))f.revealed[p].append(code);
    if(p!=f.player)return;
    if(l==1 && nl==8 && (pos&10))f.setInstance=card.id;
    if(l==1 && nl==8 && (pos&5) && code) {
        f.placed=f.placed?0xffffffffu:code;
        if(cardType && (cardType(code)&0x1000000))f.pendulumPlaced=true;
    }
    if(!(reason&0x40))return;
    if(l==1 && (nl==16 || (nl==32 && (pos&5))))++f.deckMoves;
    if(l==16 && nl==2 && f.target==card.id && chainTargets_.value(f.link).contains(card.id))
        f.returned=f.targetCode;
    // 不读取非公开手牌消息中的卡号。只可沿用同一实例此前已公开的身份。
    if((l==1 || l==16 || l==4 || l==8 || l==32) && nl==2) {
        if(l!=1 && (card.position&5) && card.code && !card.handGuess &&
           (l!=16 || !cannotCheckGrave_[perspectivePlayer]))f.publicHand=card.code;
        f.hand=f.hand?-1:card.id;
        f.handZone=l;
    }
    if((l==1 || l==64) && nl==16 && !cannotCheckGrave_[perspectivePlayer])
        f.publicGrave=f.publicGrave || !code?0xffffffffu:code;
    if(l==2 && nl==32 && (pos&5))f.banished=f.banished?0xffffffffu:code;
    if(l==1 && nl==16 && !cannotCheckGrave_[perspectivePlayer])f.grave=f.grave?0xffffffffu:code;
}

void DuelState::restrictionSuccess(bool special) {
    const auto batch=std::exchange(batch_,Batch{});
    if(coreRestrictions || !restrictionLookup)return;
    auto& f=resolution_;
    if(!special) {
        auto pending=std::exchange(afterChain_,std::nullopt);
        if(batch.announced.size()!=1)return;
        const auto& s=batch.announced.first();
        if(f.link && s.player==f.player) {
            f.normal=s;f.opponentMaterial=batch.tribute[1-s.player];
        } else if(pending && pending->player==s.player && s.from==2 &&
                  (pending->rule.evidence!=R::OpponentTribute || batch.tribute[1-s.player])) {
            if(pending->rule.parameter==R::Race)pending->values.label=s.code;
            pending->link=0;
            registerActivity(pending->rule);
            inferredRestrictions.append(*pending);
        }
        return;
    }
    afterChain_.reset();
    if(f.link)f.summons+=batch.announced;
    if(batch.announced.size()!=1)return;
    const auto& s=batch.announced.first();
    const bool extra=s.from==64 && s.owner==s.player && (s.reason&procedure);
    const bool link=extra && batch.materials && batch.method==linkMaterial;
    const bool synch=extra && batch.materials && batch.method==synchro;
    const auto& monsters=std::as_const(*this).zone(s.player,4);
    for(auto candidate:restrictionLookup(s.code)) {
        if(candidate.trigger!=R::SummonSuccess || candidate.text.isEmpty())continue;
        int player=s.player;
        switch(candidate.evidence) {
        case R::AnySpecial:if(s.owner!=s.player)continue;break;
        case R::OneMaterialXyz:
            if(batch.overlaid!=1)continue;
            [[fallthrough]];
        case R::XyzSummon:
            if(!extra || !std::any_of(monsters.cbegin(),monsters.cend(),
                [&](const auto& card){if(card.id!=s.id || card.overlays.isEmpty())return false;
                    return candidate.evidence!=R::OneMaterialXyz ||
                        std::count_if(card.overlays.cbegin(),card.overlays.cend(),[](const auto& m){return m.previousZone==4;})==1;}))continue;
            break;
        case R::LinkSummon:if(!link)continue;break;
        case R::SynchroSummon:if(!synch)continue;break;
        case R::HandProcedure:
            if(chainCount || s.reason!=procedure || s.from!=2 || s.owner!=player || batch.materials)continue;
            break;
        case R::OpposingProcedure:
            if(chainCount || s.reason!=procedure || s.from!=2 || s.owner!=1-player || batch.materials)continue;
            player=s.owner;break;
        case R::ExtraProcedure:
            if(chainCount || s.reason!=procedure || s.from!=64 || s.owner!=1-player ||
               batch.materials || batch.procedure!=candidate.materialCount)continue;
            player=s.owner;break;
        default:continue;
        }
        InferredRestriction entry{player,0,candidate};
        if(candidate.parameter==R::Specials)entry.values.specials=1;
        inferredRestrictions.append(entry);
    }
    if(!link)return;
    for(int p:{0,1})for(const auto& c:std::as_const(*this).zone(p,8)) {
        if(!active(c) || !c.code)continue;
        for(const auto& candidate:restrictionLookup(c.code))
            if(candidate.trigger==R::SummonSuccess && candidate.evidence==R::FieldLink && !candidate.text.isEmpty())
                inferredRestrictions.append({s.player,0,candidate,c.id});
    }
}

void DuelState::registerActivity(const Restriction& restriction) {
    // 自定义计数器按来源注册一次。限制到期后计数器仍随回合清零并继续累计。
    if(restriction.guard==R::ChainCounter && restriction.exemptRace && !activities_.contains(restriction.code))
        activities_[restriction.code].exemptRace=restriction.exemptRace;
}

void DuelState::updateActivity(int link,const DuelCard* source,int location,bool undo) {
    const auto item=chainLinks_.value(link);
    const int p=item.value("player").toInt();
    if(p<0 || p>1)return;
    auto& evidence=chainEvidence_[link];
    if(undo) {
        // 发动无效在原环处理时撤销。沿用发动时卡种，重新核对该实例此时的种族。
        evidence.counted=false;
        const int id=item.value("instance").toInt();
        for(int side:{0,1})for(int loc:{4,8,16,32})for(const auto& c:std::as_const(*this).zone(side,loc)) {
            if(id && c.id==id) {source=&c;location=loc;}
        }
    } else {
        const auto code=item.value("code").toUInt();
        const auto type=source && (location==4 || location==8) && (source->position&5)
            ?source->values.value("type").toUInt():0u;
        evidence.activeType=type;
        if(item.value("cardActivation").toBool())evidence.activeType=2;
        else if(!type && cardType && code)evidence.activeType=cardType(code);
        evidence.counted=true;
    }
    const bool visible=location==4 || location==8 || location==32 || (location==16 && !cannotCheckGrave_[perspectivePlayer]);
    const auto race=source && visible && (source->position&5) && source->code && !source->handGuess
        ?source->values.value("currentRace").toUInt():0u;
    // 不公开的种族只能给出次数范围。上下界都能确定是否用完时才写剩余次数。
    for(auto& activity:activities_) {
        const bool monster=evidence.activeType&1;
        if(monster && (race&activity.exemptRace))continue;
        const bool known=monster?race!=0:(evidence.activeType&6)!=0;
        auto& used=activity.used[p];
        if(undo) {
            used.minimum=qMax(0,used.minimum-1);
            if(known)used.maximum=qMax(0,used.maximum-1);
        } else {
            if(known)++used.minimum;
            ++used.maximum;
        }
    }
}

void DuelState::countActivation(int link,bool undo) {
    const auto item=chainLinks_.value(link);
    for(auto& entry:inferredRestrictions) {
        if(entry.rule.parameter!=R::Activations || entry.player!=item.value("player").toInt() ||
           entry.values.activations<0)continue;
        // 带例外的计数在费用支付前单独处理。
        if(!entry.rule.activationException.isEmpty())continue;
        entry.values.activations=qMax(0,entry.values.activations+(undo?-1:1));
    }
}

bool DuelState::observeRestriction(InferredRestriction& entry,const QVariantMap& item) {
    const auto& r=entry.rule;
    auto& value=entry.values.label;
    const int p=item.value("player").toInt(),source=item.value("instance").toInt();
    const auto& f=resolution_;
    const auto& summons=f.summons;
    const auto only=summons.size()==1?summons.first():Summon{};
    const auto alive=[&](int location) {
        if(item.value("fieldReset").toBool())return false;
        for(const auto& c:std::as_const(*this).zone(p,location))if(c.id==source && active(c))return true;
        return false;
    };
    switch(r.evidence) {
    case R::Direct:
        if(r.parameter==R::Activations && r.activationException.isEmpty())entry.values.activations=0;
        return true;
    case R::SpecialSuccess:return item.value("specialSuccess").toBool();
    case R::SourcePresent:return alive(item.value("location").toInt());
    case R::ControlTaken:if(f.taken<=0)return false;entry.carrier=f.taken;return true;
    case R::AnnouncedChoice:return item.value("selectedOption").toUInt()==r.option;
    case R::FamilyCount:
        for(auto& prior:inferredRestrictions)if(prior.player==p && prior.rule.evidence==R::FamilyCount) {
            prior.rule.text="不能再发动「欢聚友伴」怪兽效果";return false;
        }
        return true;
    case R::DeckPlacement:return f.pendulumPlaced;
    case R::WhileNamedCard:
        if(!f.placed || f.placed==0xffffffffu)return false;
        value=f.placed;return true;
    case R::EquippedRace:
        if(!f.equipments || !f.targetCode)return false;
        value=f.targetCode;return true;
    case R::EquippedOrSummoned:return f.equipments || !summons.isEmpty();
    case R::FromDeckPair:return f.deckMoves==2;
    case R::GroupToHand:return f.hand!=0 && item.value("publicHandGroup").toBool();
    case R::SummonedPair:return summons.size()>=2 && summons[0].player==p && summons[1].player==p;
    case R::AbsentOnActivation:return item.value("absentAtActivation").toUInt()==r.relatedCode;
    case R::PublicHand:
        if(f.hand<=0)return false;
        value=f.added?f.added:f.publicHand;
        return value!=0;
    case R::AnyHand:return f.hand!=0;
    case R::PublicGrave:
        if(f.publicGrave==0xffffffffu)return false;
        value=f.publicGrave;return value!=0;
    case R::PublicSet:return f.sets>0;
    case R::PublicDraw:return f.drew;
    case R::FirstAttacker:return true;
    case R::MissingField:
        for(int side:{0,1}) {
            const auto& spells=std::as_const(*this).zone(side,8);
            if(spells.size()>5 && (spells[5].position&5) && spells[5].code==r.relatedCode && active(spells[5]))return false;
        }
        return true;
    case R::HandOrSpecial:return f.hand || !summons.isEmpty();
    case R::CarrierSummons:case R::AnyCarrier:case R::TokenCarrier:
        for(const auto& summoned:summons) {
            if(summoned.player!=p || !summoned.id)continue;
            if(r.evidence==R::CarrierSummons && summoned.id!=source)continue;
            if(r.evidence==R::TokenCarrier && (summoned.from || !summoned.code))continue;
            if(r.evidence==R::AnyCarrier && !summoned.from)continue;
            if(r.fromZones && !(r.fromZones&summoned.from))continue;
            for(const auto& c:std::as_const(*this).zone(p,4))if(c.id==summoned.id && (c.position&5)) {
                entry.carrier=c.id;
                inferredRestrictions.append(entry);
            }
        }
        return false;
    case R::SelfAttack:case R::TargetAttack:case R::SummonAttack:
        if(r.evidence==R::SelfAttack && alive(4))entry.marked=source;
        if(r.evidence==R::TargetAttack) {
            entry.marked=f.target;
            if(!entry.marked && pendingTargets_.size()==1)entry.marked=*pendingTargets_.cbegin();
        }
        if(r.evidence==R::SummonAttack && only.player==p)entry.marked=only.id;
        if(!entry.marked)return false;
        for(const auto& c:std::as_const(*this).zone(p,4))if(c.id==entry.marked && (c.position&5) && c.code) {
            entry.values.markedCode=c.code;entry.values.checkedMark=true;return true;
        }
        return false;
    case R::ConfirmedHand:value=item.value("confirmedHand").toUInt();return value;
    case R::GraveMove:value=item.value("sentToGrave").toUInt();return value;
    case R::PendulumIgnition:case R::FieldDeclaration: {
        const int slot=item.value("sequence").toInt();
        if(!item.contains("cardActivation") || item.value("cardActivation").toBool() || !alive(8))return false;
        if(r.evidence==R::PendulumIgnition)return (slot==0 || slot==4 || slot>=6) && cardType && (cardType(r.code)&0x1000000);
        return slot==5 && item.value("declaredCode").toUInt() && item.value("discardedSpellTrap").toBool();
    }
    case R::Granted:
        entry.marked=source;
        return item.value("grantedHint").toUInt()==r.requiredHint && item.value("halfPaid").toBool() && alive(4);
    case R::SelectedOption:return f.option==r.option;
    case R::EmptyFieldBanish:
        if(!item.value("emptyOpponent").toBool() || f.banished==0xffffffffu)return false;
        value=f.banished;return value;
    case R::AddedOrSummoned:
        if(f.added && f.hand>0 && (f.handZone&r.fromZones) && summons.isEmpty()) {value=f.added;return true;}
        if(f.hand)return false;
        [[fallthrough]];
    case R::SummonedName:case R::SummonedAttribute:
        if(only.player!=p || only.owner!=p || !(only.from&(r.evidence==R::SummonedAttribute?2:r.fromZones)))return false;
        value=only.code;return value;
    case R::DeckEquip:if(f.deckEquip==0xffffffffu)return false;value=f.deckEquip;return value;
    case R::Equipped:value=f.equipped;return value;
    case R::GraveCondition: {
        if(cannotCheckGrave_[perspectivePlayer] || !cardType)return false;
        bool found=false;
        for(const auto& c:std::as_const(*this).zone(p,16))if(c.code && (cardType(c.code)&6))found=true;
        if(!found)return false;
        if(chainTargets_.value(f.link).contains(f.target)) {value=f.targetCode;return value;}
        [[fallthrough]];
    }
    case R::ReturnedTarget:value=f.returned;return value;
    case R::FaceUpMonsterRace:
        if(!f.selected || f.selected!=f.target)return false;
        if(f.targetType) {
            if(!(f.targetType&1))return false;
            value=f.targetCode;return true;
        }
        // 缺少卡种查询时，仍可用同环检索并公开加手证明已越过对象校验。
        [[fallthrough]];
    case R::TargetAttribute:case R::TargetOriginalRace:
        if(!f.added || f.hand<=0 || f.handZone!=1 || !f.target)return false;
        value=r.evidence==R::TargetAttribute?f.attribute:f.targetCode;return value;
    case R::TargetRaces:value=f.races;return value;
    case R::SecondSummonRace:
        if(summons.size()!=2 || summons.first().from!=2 || summons.first().player!=1-p ||
           summons.last().from!=1 || summons.last().player!=p || summons.first().owner!=p || summons.last().owner!=p)return false;
        value=summons.last().code;return value;
    case R::DeckGrave:
        if(!alive(4) || !f.grave || f.grave==0xffffffffu || !cardType || !(cardType(f.grave)&1))return false;
        value=f.grave;return true;
    case R::DeckSet:return f.sets==1;
    case R::DeckReveals:
        for(auto id:f.revealed[entry.player]) {
            entry.values.label=id;
            inferredRestrictions.append(entry);
        }
        return false;
    case R::ConditionalRelease:
        if(!f.selected || !f.linkValue || f.linkValue>8 || f.uncertainRelease)return false;
        if(!f.released) {
            if(!summons.isEmpty() || !batch_.announced.isEmpty())return false;
            value=f.linkValue;return true;
        }
        [[fallthrough]];
    case R::ReleasedLink:
        if(!f.released || !f.linkValue || summons.size()!=f.linkValue)return false;
        for(const auto& token:summons)if(token.player!=p || token.code!=r.createdToken || token.from)return false;
        value=f.linkValue;return true;
    case R::ExtraCarrier:case R::SelfCarrier:
        if(only.player!=p || only.owner!=p)return false;
        if(r.evidence==R::SelfCarrier ? only.from!=8 || only.id!=source : only.from!=64)return false;
        for(const auto& card:std::as_const(*this).zone(p,4))if(card.id==only.id && (card.position&5)) {
            if(r.needsOverlay && card.overlays.isEmpty())return false;
            entry.carrier=only.id;return true;
        }
        return false;
    case R::FollowNormal:case R::OpponentTribute:
        // Duel.Summon 在环处理完成后执行。等待只跨过本次连锁收尾，不能吃到下一次主动召唤。
        if(!f.normal.id) {afterChain_=entry;return false;}
        if(r.evidence==R::OpponentTribute)return f.opponentMaterial;
        value=f.normal.code;return value;
    default:return false;
    }
}
}
