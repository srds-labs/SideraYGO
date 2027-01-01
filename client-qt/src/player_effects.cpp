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
}

void DuelSession::appendPlayerHints(QVariantMap& data,int side) const {
    const auto& hints=state_.playerHints[state_.perspectivePlayer^side];
    if(hints.isEmpty())return;
    QStringList lines;
    QVariantList rows;
    for(auto it=hints.cbegin();it!=hints.cend();++it) {
        const auto id=it.key();
        const auto label=id==question?QStringLiteral("不能查看墓地"):desc(id);
        // 保留旧接口的原文和份数。记分牌每条描述只显示一次，最后一份移除时才消失。
        lines.append(it->count>1?QStringLiteral("%1 ×%2").arg(label).arg(it->count):label);
        const auto rule=rules().value(id,{Until::Unknown,label});
        const auto code=id==question?question:id>>4;
        auto source=cardName && id>=10000?cardName(code):QString{};
        if(source.startsWith(QStringLiteral("未收录卡片 ")))source.clear();
        rows.append(QVariantMap{{"source",source},{"text",rule.text},
            {"duration",duration(rule.until,state_,side,it->startTurn)}});
    }
    data.insert(side?"opponentHints":"ownHints",lines.join("\n"));
    data.insert(side?"opponentEffects":"ownEffects",rows);
}
}
