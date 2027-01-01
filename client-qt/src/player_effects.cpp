#include "duel_session.h"

namespace sidera {
namespace {
// 只解释核心实际发来的 MSG_PLAYER_HINT。按脚本的 aux.Stringid 和重置条件核对，
// 同一卡名下的不同限制不能用卡号、卡名或提示文本合并。
enum class Until { Turn, Next, NextSelf, Opponent, Duel, Chain, Unknown };
struct Rule { Until until; QString text; };
constexpr quint32 hint(quint32 code,int slot) { return code*16+slot; }
constexpr quint32 question=38723936; // 「谜题」直接传卡号。

const QHash<quint32,Rule>& rules() {
    static const QHash<quint32,Rule> table{
        {question,{Until::Chain,"不能查看墓地"}},
        {hint(47605577,3),{Until::Duel,"除抽卡外，不能从卡组加手"}},
        {hint(47605577,4),{Until::Next,"从额外卡组只能特召 7 阶超量"}},
        {hint(70088809,2),{Until::NextSelf,"从额外卡组特召的非同调怪兽\n不能在场上发动效果"}},
        {hint(16693934,1),{Until::NextSelf,"不能从额外卡组特召"}},
        {hint(2932235,2),{Until::NextSelf,"从额外卡组只能特召超量怪兽"}},
        {hint(80565021,2),{Until::NextSelf,"从额外卡组只能特召同调怪兽"}},
        {hint(49415281,4),{Until::Next,"从额外卡组只能特召同调怪兽"}},
        {hint(57561463,2),{Until::Next,"只能特召昆虫族怪兽"}},
        {hint(44451698,1),{Until::Turn,"只能特召植物族怪兽"}},
        {hint(80749819,3),{Until::Opponent,"除从墓地特召外，只能特召不死族怪兽"}},
        {hint(76978105,3),{Until::Opponent,"只能特召「英雄」怪兽"}},
        {hint(58053438,3),{Until::Next,"不能发动手牌、墓地及除外状态的怪兽效果"}},
        {hint(40366667,2),{Until::Duel,"不能发动光、地、风属性怪兽的效果"}},
        {hint(42091632,3),{Until::Duel,"不能发动光、暗属性怪兽的效果"}},
        {hint(6325660,3),{Until::Duel,"不能发动地、水、炎、风属性怪兽的效果"}},
        {hint(97045737,2),{Until::Duel,"不能发动暗、水、炎属性怪兽的效果"}},
        {hint(24940422,2),{Until::Duel,"不能发动「雪花之光」以外的魔法、陷阱卡的效果"}},
        {hint(19403423,2),{Until::Duel,"不能发动手牌的怪兽效果。通常抽卡变为 2 张，每回合可通常召唤 2 次"}},
        {hint(61822419,1),{Until::Duel,"不能发动手牌的怪兽效果。召唤 5 星以上怪兽可免解放，发动魔法、陷阱卡无需支付 LP"}},
        {hint(81756619,2),{Until::Duel,"不能发动手牌的怪兽效果。怪兽每次战斗阶段可向怪兽攻击 2 次，与怪兽战斗给予的伤害翻倍"}},
        {hint(3909436,2),{Until::Turn,"不能发动怪兽效果"}},
        {hint(3909436,3),{Until::Turn,"不能发动魔法卡的效果"}},
        {hint(3909436,4),{Until::Turn,"不能发动陷阱卡的效果"}},
        {hint(54719828,2),{Until::Next,"双方不能发动怪兽效果"}},
        {hint(54719828,3),{Until::Next,"双方不能发动魔法卡"}},
        {hint(54719828,4),{Until::Next,"双方不能发动陷阱卡"}},
        {hint(59494222,0),{Until::Next,"双方不能发动墓地的卡的效果"}},
        {hint(59494222,1),{Until::Next,"双方不能除外墓地的卡"}},
        {hint(59494222,2),{Until::Next,"双方不能从墓地特召怪兽"}},
        {hint(5574510,2),{Until::Turn,"不能再发动①效果"}},
        {hint(37552929,2),{Until::Turn,"场上 5 星以上的幻想魔族、魔法师族怪兽不会成为对手的效果对象"}},
        {hint(62368221,3),{Until::Next,"「狱神」连接怪兽每回合各有最多 3 次不会被战斗破坏"}},
        {hint(75047173,1),{Until::Unknown,"双方不能让此效果特召的怪兽回到额外卡组"}},
        {hint(12381100,3),{Until::Turn,"已对怪兽效果发动过无效效果"}},
        {hint(12381100,4),{Until::Turn,"已对魔法效果发动过无效效果"}},
        {hint(12381100,5),{Until::Turn,"已对陷阱效果发动过无效效果"}},
        {hint(18969888,4),{Until::Duel,"已使用③效果"}},
        {hint(82570174,3),{Until::Duel,"已使用②效果"}},
        {hint(65541655,2),{Until::Duel,"已使用①效果"}}
    };
    return table;
}

QString duration(Until until,const DuelState& state,int side,int startTurn) {
    if(until==Until::Duel)return QStringLiteral("至本局结束");
    if(until==Until::Chain)return QStringLiteral("至连锁结束");
    if(!startTurn || state.turn<startTurn)return {};
    const bool current=state.turnPlayer==(side^state.perspectivePlayer);
    const auto now=QStringLiteral("至本回合结束"),next=QStringLiteral("至下回合结束");
    switch(until) {
    case Until::Turn:return state.turn==startTurn?now:QString{};
    case Until::Next:
        if(state.turn==startTurn)return next;
        return state.turn==startTurn+1?now:QString{};
    case Until::NextSelf:
        // 下次自己的回合不包括发动时正在进行的自己回合。
        if(current && state.turn==startTurn)
            return side?QStringLiteral("至对方下个回合结束"):QStringLiteral("至我方下个回合结束");
        return current?now:next;
    case Until::Opponent:return current?next:now;
    default:return {};
    }
}

QString expiryText(const Restriction& rule,const DuelState& state,int side) {
    using R=Restriction;
    const bool own=state.turnPlayer==(side^state.perspectivePlayer);
    const auto now=QStringLiteral("至本回合结束"),next=QStringLiteral("至下回合结束");
    if(rule.endsOnLeave && rule.expiry==R::End && rule.count==1)return "至本回合结束或离场";
    switch(rule.expiry) {
    case R::Field:
        if(rule.tokenCode)return QStringLiteral("衍生物在场期间");
        if(rule.fieldZone==0x200)return QStringLiteral("灵摆区适用期间");
        return QStringLiteral("在场适用期间");
    case R::Duel:return QStringLiteral("至本局结束");
    case R::Chain:return QStringLiteral("至连锁结束");
    case R::NextMain:return "至下次主要阶段 1";
    case R::NextTurnBattle:
    case R::NextBattle:return "至下次战斗阶段";
    case R::NextDraw:return rule.count>1?"至第 2 次抽卡阶段":"至下次抽卡阶段";
    case R::NextStandby:return "至下次准备阶段";
    case R::NextOwn:
        if(!own)return next;
        return side?QStringLiteral("至对方下个回合结束"):QStringLiteral("至我方下个回合结束");
    case R::OwnEnd:case R::OtherEnd: {
        const bool targetOwn=rule.expiry==R::OwnEnd;
        if(rule.count==1)return own==targetOwn?now:next;
        if(rule.count==2 && own==targetOwn)
            return (side==0)==targetOwn?QStringLiteral("至我方下个回合结束"):QStringLiteral("至对方下个回合结束");
        return {};
    }
    case R::End:
        if(rule.count==1)return now;
        if(rule.count==2)return next;
        if(rule.count==3)return QStringLiteral("至下下回合结束");
        return {};
    default:return {};
    }
}

void coreExpiry(Restriction& rule,const DuelState::CoreRestriction& entry) {
    // 核心的重置计数按效果拥有者扣减，可能与受限玩家不同。
    if(!(entry.flags&0x40000000u))return;
    rule.expiry=Restriction::Unknown;
    if((entry.flags&0x3ff)!=0x200 || entry.count<1)return;
    rule.count=entry.count;
    const auto turns=entry.flags&0x30000000u;
    if(turns==0x30000000u)rule.expiry=Restriction::End;
    else if(turns && entry.owner<2)
        rule.expiry=((turns==0x10000000u)==(entry.owner==entry.player))?Restriction::OwnEnd:Restriction::OtherEnd;
}
}

void DuelState::resumePlayerHints(const DuelState& previous,bool sameChain) {
    // 重连查询没有 MSG_PLAYER_HINT。按已有期限保留，不能让上条连锁的墓地限制留到下一条。
    for(int p:{0,1}) {
        const auto& hints=previous.playerHints[p];
        for(auto it=hints.cbegin();it!=hints.cend();++it) {
            const auto id=it.key();
            const auto until=rules().value(id,{Until::Unknown,{}}).until;
            if(until==Until::Chain && !sameChain)continue;
            if(turn!=previous.turn) {
                const int start=it->startTurn;
                bool active=until==Until::Duel || (until==Until::Next && start==previous.turn)
                    || (until==Until::Opponent && previous.turnPlayer==p)
                    || (until==Until::NextSelf && (start==previous.turn || turnPlayer==p));
                if(until==Until::Unknown && restrictionLookup && id>=10000) {
                    for(const auto& rule:restrictionLookup(id>>4)) {
                        if(rule.hint!=id || rule.conditional)continue;
                        active=rule.expiry==Restriction::Duel || (rule.expiry==Restriction::End && start && turn-start<rule.count)
                            || (rule.expiry==Restriction::OwnEnd && previous.turnPlayer!=p)
                            || (rule.expiry==Restriction::OtherEnd && previous.turnPlayer==p)
                            || (rule.expiry==Restriction::NextOwn && (start==previous.turn || turnPlayer==p));
                        if(active)break;
                    }
                }
                if(!active)continue;
            }
            playerHints[p].insert(id,it.value());
        }
        cannotCheckGrave_[p]=playerHints[p].contains(question);
    }
}

void DuelSession::appendPlayerHints(QVariantMap& data,int side) const {
    const int player=state_.perspectivePlayer^side;
    const auto& hints=state_.playerHints[player];
    QStringList lines;
    QVariantList rows;
    auto append=[&](quint32 code,const QString& text,const QString& until,bool inferred=false) {
        if(text.isEmpty() || text=="描述未收录" || text=="效果适用中" || text.contains("尚未识别"))return;
        auto source=cardName && code?cardName(code):QString{};
        if(source.startsWith(QStringLiteral("未收录卡片 ")))source.clear();
        const QVariantMap row{{"source",source},{"text",text},{"duration",until},{"inferred",inferred}};
        if(!rows.contains(row))rows.append(row);
    };
    for(auto it=hints.cbegin();it!=hints.cend();++it) {
        const auto id=it.key();
        const auto label=id==question?QStringLiteral("不能查看墓地"):desc(id);
        lines.append(it->count>1?QStringLiteral("%1 ×%2").arg(label).arg(it->count):label);
        const auto code=id==question?question:(id>=10000?id>>4:0);
        // 旧表还包含双方效果、次数记录与复合收益，仅在自动规则没有完整覆盖时使用。
        const auto legacy=rules().value(id,{Until::Unknown,label});
        auto text=legacy.text,until=duration(legacy.until,state_,side,it->startTurn);
        if(restrictionLookup && code && id!=question) {
            const auto candidates=restrictionLookup(code);
            for(auto rule:candidates) {
                if(rule.hint!=id || rule.text.isEmpty() || rule.expiry==Restriction::Unknown || rule.conditional)continue;
                if(!rules().contains(id) || !legacy.text.contains("。"))text=rule.text;
                if(!it->startTurn)break;
                if(rule.expiry==Restriction::End)rule.count-=state_.turn-it->startTurn;
                if(rule.expiry==Restriction::NextOwn && state_.turn>it->startTurn)rule.expiry=Restriction::OwnEnd;
                if(rule.expiry==Restriction::OwnEnd || rule.expiry==Restriction::OtherEnd) {
                    if(state_.turn>it->startTurn && rule.count>1)break;
                }
                until=expiryText(rule,state_,side);
                break;
            }
        }
        if(state_.coreRestrictions && it->count==1) {
            for(const auto& active:*state_.coreRestrictions) {
                if(active.player!=player || active.description!=id || !active.count)continue;
                Restriction actual;
                coreExpiry(actual,active);
                const auto remaining=expiryText(actual,state_,side);
                if(!remaining.isEmpty())until=remaining;
                break;
            }
        }
        append(code,text,until);
    }
    if(state_.coreRestrictions && restrictionLookup) {
        for(const auto& e:*state_.coreRestrictions) {
            if(e.player!=player || (e.description && hints.contains(e.description)))continue;
            const auto candidates=restrictionLookup(e.code);
            std::optional<Restriction> found;
            for(auto rule:candidates) {
                if(rule.kind!=e.kind || rule.attached!=e.attached || rule.conditional!=e.values.conditional ||
                   (rule.hint && rule.hint!=e.description))continue;
                if(e.extended && !rule.attached && rule.opponent!=e.opponent)continue;
                if(!e.extended && rule.opponent)continue;
                if(rule.guard==Restriction::Unsupported ||
                   (rule.guard==Restriction::SameController && !e.values.sameController) ||
                   (rule.guard==Restriction::SelfSummoned && !e.values.selfSummoned))continue;
                // 同名同类的两次注册可能分别是带标签的选项和无标签的固定限制。
                if(e.extended && e.hasLabel!=rule.labeled)continue;
                rule.text=restrictionText(rule,e.values,cardName);
                if(found && (found->text!=rule.text || found->expiry!=rule.expiry)) {found.reset();break;}
                found=rule;
            }
            if(!found || found->text.isEmpty())continue;
            coreExpiry(*found,e);
            auto until=expiryText(*found,state_,side);
            if(!until.isEmpty())append(e.code,found->text,until);
        }
    } else {
        const auto inferred=state_.visibleRestrictions(player,cardName,originalRace,originalAttribute);
        for(const auto& rule:inferred) {
            auto until=expiryText(rule,state_,side);
            if(!until.isEmpty())append(rule.code,rule.text,until,true);
        }
    }
    if(!lines.isEmpty())data.insert(side?"opponentHints":"ownHints",lines.join("\n"));
    if(!rows.isEmpty() || !lines.isEmpty())data.insert(side?"opponentEffects":"ownEffects",rows);
}
}
