#include "restrictions.h"
#include <QHash>
#include <QRegularExpression>
#include <QSet>
#include <QStringList>
#include <algorithm>
#include <optional>

namespace sidera {
namespace {
using R=Restriction;
using Series=std::function<QString(quint16)>;
using Map=QHash<QString,QString>;
const Map labels{
    {"TYPE_SYNCHRO","同调"},{"TYPE_XYZ","超量"},{"TYPE_LINK","连接"},{"TYPE_FUSION","融合"},
    {"TYPE_PENDULUM","灵摆"},{"TYPE_RITUAL","仪式"},{"TYPE_NORMAL","通常"},{"TYPE_EFFECT","效果"},
    {"TYPE_TUNER","调整"},{"TYPE_TOKEN","衍生物"},{"TYPE_MONSTER","怪兽"},{"TYPE_SPELL","魔法"},{"TYPE_TRAP","陷阱"},
    {"ATTRIBUTE_EARTH","地属性"},{"ATTRIBUTE_WATER","水属性"},{"ATTRIBUTE_FIRE","炎属性"},
    {"ATTRIBUTE_WIND","风属性"},{"ATTRIBUTE_LIGHT","光属性"},{"ATTRIBUTE_DARK","暗属性"},{"ATTRIBUTE_DIVINE","神属性"},
    {"RACE_WARRIOR","战士族"},{"RACE_SPELLCASTER","魔法师族"},{"RACE_FAIRY","天使族"},{"RACE_FIEND","恶魔族"},
    {"RACE_ZOMBIE","不死族"},{"RACE_MACHINE","机械族"},{"RACE_AQUA","水族"},{"RACE_PYRO","炎族"},
    {"RACE_ROCK","岩石族"},{"RACE_WINDBEAST","鸟兽族"},{"RACE_PLANT","植物族"},{"RACE_INSECT","昆虫族"},
    {"RACE_THUNDER","雷族"},{"RACE_DRAGON","龙族"},{"RACE_BEAST","兽族"},{"RACE_BEASTWARRIOR","兽战士族"},
    {"RACE_DINOSAUR","恐龙族"},{"RACE_FISH","鱼族"},{"RACE_SEASERPENT","海龙族"},{"RACE_REPTILE","爬虫类族"},
    {"RACE_PSYCHO","念动力族"},{"RACE_DIVINE","幻神兽族"},{"RACE_CREATORGOD","创造神族"},
    {"RACE_WYRM","幻龙族"},{"RACE_CYBERSE","电子界族"},{"RACE_ILLUSION","幻想魔族"}
};
const QHash<QString,int> kinds{
    {"EFFECT_CANNOT_SPECIAL_SUMMON",22},{"EFFECT_CANNOT_SUMMON",20},{"EFFECT_CANNOT_MSET",23},
    {"EFFECT_CANNOT_SSET",24},{"EFFECT_CANNOT_DRAW",25},{"EFFECT_CANNOT_TO_HAND",65},{"EFFECT_CANNOT_ACTIVATE",6},
    {"EFFECT_CANNOT_FLIP_SUMMON",21},{"EFFECT_CANNOT_TURN_SET",69},{"EFFECT_CANNOT_ATTACK",85},
    {"EFFECT_CANNOT_ATTACK_ANNOUNCE",86},{"EFFECT_CANNOT_DIRECT_ATTACK",73},{"EFFECT_SKIP_BP",183},
    {"EFFECT_DRAW_COUNT",271},{"EFFECT_CANNOT_EP",187},{"EFFECT_SKIP_M1",182},{"EFFECT_SKIP_DP",180},{"EFFECT_SKIP_SP",181},{"EFFECT_LIMIT_SPECIAL_SUMMON_POSITION",368},
    {"EFFECT_SPSUMMON_COUNT_LIMIT",330},{"EFFECT_CANNOT_BP",185},{"EFFECT_CANNOT_REMOVE",67}
};
QString compact(QString s) {
    static const QRegularExpression space(R"(\s+)");
    return s.remove(space);
}
QString describe(QString term,const Series& series) {
    static const QRegularExpression test(R"(^c:Is(Type|Race|Attribute|SetCard|Level|Rank|Link|LinkAbove|LinkBelow|LevelAbove|RankAbove|LevelBelow|RankBelow)\(([\w+|,]+)\)$)");
    auto m=test.match(term);
    if(!m.hasMatch())return {};
    const auto field=m.captured(1);
    QStringList names;
    const auto args=m.captured(2).replace('|','+').split(field=="SetCard"?',':'+');
    for(const auto& arg:args) {
        QString name;
        if(field=="SetCard") {
            bool ok=false;
            const auto id=arg.toUShort(&ok,0);
            if(ok && series)name=series(id);
            if(!name.isEmpty())name="「"+name+"」";
        } else if(field.startsWith("Level") || field.startsWith("Rank") || field.startsWith("Link")) {
            if(!arg.toUInt() || args.size()!=1)return {};
            name=field.startsWith("Link")?"连接 "+arg:arg+(field.startsWith("Rank")?" 阶":" 星");
            if(field.endsWith("Above"))name+="以上";
            if(field.endsWith("Below"))name+="以下";
        } else if(arg.startsWith(field.toUpper()+"_"))name=labels.value(arg);
        if(name.isEmpty())return {};
        names.append(name);
    }
    return names.size()>1?"（"+names.join("或")+"）":names.first();
}

// 只在括号外分割，无法完整解释的条件整体留空，尤其不能丢弃否定和例外。
QStringList split(const QString& s,const QString& op) {
    int depth=0,begin=0;
    QStringList result;
    for(int i=0;i<s.size();++i) {
        if(s[i]=='(')++depth;
        else if(s[i]==')')--depth;
        else if(!depth && !(i>=5 && QStringView(s).mid(i-5,5)=="bit.b") && QStringView(s).mid(i).startsWith(op)) {
            result.append(s.mid(begin,i-begin));
            begin=i+int(op.size());
        }
    }
    result.append(s.mid(begin));
    return result;
}
QString summon(QString expr,const Series& series) {
    static const QRegularExpression getter(R"(^c:Get(Race|Attribute)\(\)~=(\w+)$)");
    static const QRegularExpression summonType(R"(^bit\.band\(\w+,SUMMON_TYPE_(\w+)\)(==|~=)SUMMON_TYPE_\1$)");
    auto parts=split(expr,"and");
    QString from,action="特召";
    const Map zones{{"LOCATION_EXTRA","额外卡组"},{"LOCATION_HAND","手牌"},{"LOCATION_DECK","卡组"},{"LOCATION_GRAVE","墓地"},{"LOCATION_REMOVED","除外状态"}};
    for(auto it=zones.cbegin();it!=zones.cend();++it) {
        const auto test="c:IsLocation("+it.key()+")";
        if(parts.removeOne(test))from="从"+it.value();
        else if(parts.removeOne("not"+test))from="除从"+it.value()+"特召外，";
    }
    for(int i=0;i<parts.size();++i) {
        auto type=summonType.match(parts[i]);
        if(!type.hasMatch())continue;
        auto label=labels.value("TYPE_"+type.captured(1));
        if(label.isEmpty())return {};
        action=label+"召唤";
        if(type.captured(2)=="~=")return parts.size()==1?from+"只能"+action:QString{};
        parts.removeAt(i);break;
    }
    if(parts.isEmpty())return from.startsWith("除")?"只能"+from.mid(1,from.size()-3):"不能"+from+action;
    if(parts.size()!=1)return {};
    auto t=parts.first();
    if(t=="c:GetOriginalType()&TYPE_TUNER==0")return from+"只能"+action+"原本为调整的怪兽";
    auto match=getter.match(t);
    if(match.hasMatch())t="notc:Is"+match.captured(1)+"("+match.captured(2)+")";
    t.replace("c:IsNon","notc:Is");
    bool only=t.startsWith("not");
    if(only)t.remove(0,3);
    if(t.startsWith('(') && t.endsWith(')'))t=t.mid(1,t.size()-2);
    auto terms=split(t,"and");
    bool either=terms.size()==1;
    if(either)terms=split(t,"or");
    QStringList tags;
    for(const auto& term:terms) {
        const auto tag=describe(term,series);
        if(tag.isEmpty())return {};
        if(!either && (term.startsWith("c:IsRank") || term.startsWith("c:IsLevel")))tags.prepend(tag);
        else tags.append(tag);
    }
    const auto kind=tags.join(either?"或":"");
    return from+(only?"只能":"不能")+action+(kind.front().isDigit()?" ":"")+kind+(kind.endsWith("怪兽") || kind=="衍生物"?"":"怪兽");
}
QString activate(QString expr,const Series& series) {
    expr.replace("re:GetHandler():","rc:");
    QString type,where,origin,kind;
    bool card=false,special=false;
    const Map places{{"LOCATION_HAND","在手牌"},{"LOCATION_MZONE","在场上"},{"LOCATION_GRAVE","在墓地"},{"LOCATION_REMOVED","在除外状态"}};
    for(auto term:split(expr,"and")) {
        if(term=="re:IsHasType(EFFECT_TYPE_ACTIVATE)") {card=true;continue;}
        if(term=="rc:IsSummonType(SUMMON_TYPE_SPECIAL)") {special=true;continue;}
        if(term=="rc:IsSummonLocation(LOCATION_EXTRA)") {origin="从额外卡组特召的";continue;}
        if(term=="rc:IsSummonLocation(LOCATION_DECK+LOCATION_EXTRA)") {origin="从卡组或额外卡组特召的";continue;}
        if(term.startsWith("re:IsActiveType(") && term.endsWith(')')) {
            type=labels.value(term.sliced(16).chopped(1));
            if(type.isEmpty())return {};
            continue;
        }
        bool matched=false;
        for(auto it=places.cbegin();it!=places.cend();++it)
            if(term=="rc:IsLocation("+it.key()+")" || term=="re:GetActivateLocation()=="+it.key()) {
                where=it.value();matched=true;break;
            }
        if(matched)continue;
        term.replace("rc:IsNon","notrc:Is");
        bool neg=term.startsWith("not");
        if(neg)term.remove(0,3);
        if(!kind.isEmpty() || !term.startsWith("rc:"))return {};
        auto tag=describe(term.mid(1),series);
        if(tag.isEmpty())return {};
        kind=(neg?"非":QString{})+tag;
    }
    if(special && origin.isEmpty())origin="特殊召唤的";
    if(type=="怪兽" && !card)return kind.isEmpty() && origin.isEmpty()?"不能"+where+"发动怪兽效果":origin+kind+"怪兽不能"+where+"发动效果";
    if(!origin.isEmpty() || !where.isEmpty())return {};
    if(type.isEmpty() && !kind.isEmpty())return "不能发动"+kind+"卡的效果";
    if(type!="魔法" && type!="陷阱")return {};
    return "不能发动"+kind+type+(card?"卡":"卡的效果");
}
QString meaning(int kind,QString callback,const Map& functions,const Series& series,const QString& text,const QString& labelObject) {
    if(callback.isEmpty() || callback=="aux.TRUE") {
        static const QHash<int,QString> direct{{22,"不能特殊召唤"},{20,"不能召唤"},{23,"不能盖放怪兽"},{24,"不能盖放魔法、陷阱卡"},
            {21,"不能反转召唤"},{69,"不能把卡转为盖放"},{85,"不能攻击"},{86,"不能宣言攻击"},{73,"不能直接攻击"},
            {182,"跳过自己下回合的主要阶段 1"},{180,"跳过下次抽卡阶段"},{181,"跳过下次准备阶段"},{183,"跳过下次战斗阶段"},{185,"不能进入战斗阶段"},{25,"不能抽卡"},{65,"除抽卡外，不能把卡加入手牌"},{67,"不能除外卡片"}};
        return direct.value(kind);
    }
    if(callback=="aux.TargetBoolFunction(Card.IsLocation,LOCATION_DECK)" && kind==65)
        return "除抽卡外，不能从卡组加手";
    auto body=functions.value(callback);
    static const QRegularExpression helper(R"(^aux.TargetBoolFunction\(Card.(Is\w+),(\w+)\)$)");
    const auto match=helper.match(callback);
    if(match.hasMatch())body="returnc:"+match.captured(1)+"("+match.captured(2)+")";
    if(body.startsWith("localrc=re:GetHandler()"))body.remove(0,QStringLiteral("localrc=re:GetHandler()").size());
    static const QRegularExpression exception(R"(^if(c:IsSetCard\([\w,]+\))thenreturnfalseendreturn(.+)$)");
    auto except=exception.match(body);
    if(except.hasMatch())body="returnnot"+except.captured(1)+"and"+except.captured(2);
    if(!body.startsWith("return"))return {};
    auto expr=body.mid(6);
    if(kind==24 && expr=="c:IsLocation(LOCATION_HAND)")return "不能从手牌盖放魔法、陷阱卡";
    if(kind==24 && expr=="c:IsType(TYPE_FIELD)")return "不能盖放场地魔法卡";
    if(kind==22 || kind==368) {
        if(expr=="bit.band(sumpos,POS_FACEDOWN)~=0" || expr=="bit.band(sumpos,POS_FACEDOWN)>0")
            return "不能以里侧表示特召";
        if(expr=="(sumpos&POS_FACEUP)>0")return "只能以里侧表示特召";
    }
    if(kind==22) {
        if(expr=="c:IsLevel(0)" && text.contains("持有等级"))return "只能特召持有等级的怪兽";
        if(expr=="c:IsLocation(LOCATION_EXTRA)andaux.ExtraDeckSummonCountLimit[sump]<=0" &&
           text.contains("只能有1次从额外卡组"))return "从额外卡组最多特召 1 次";
        if(expr=="c:GetOriginalRace()&e:GetLabel()==0" && text.contains("原本种族和作为对象的怪兽相同"))
            return "只能特召与对象怪兽原本种族相同的怪兽";
        if(expr=="c:IsCode(id)andbit.band(sumtype,SUMMON_TYPE_LINK)==SUMMON_TYPE_LINK" ||
           expr=="c:IsCode(id)andsumtype&SUMMON_TYPE_LINK==SUMMON_TYPE_LINK")
            return "不能再连接召唤此同名卡";
        static const QRegularExpression atk(R"(^c:IsLocation\(LOCATION_EXTRA\)andnot\(c:IsRace\((RACE_\w+)\)andc:GetTextAttack\(\)>=0andc:GetTextAttack\(\)<=(\d+)\)$)");
        const auto limit=atk.match(expr);
        if(limit.hasMatch() && labels.contains(limit.captured(1)))
            return "从额外卡组只能特召原本攻击力 "+limit.captured(2)+" 以下的"+labels.value(limit.captured(1))+"怪兽";
        if((expr=="e:GetLabelObject()~=se" || expr=="se~=e:GetLabelObject()") && labelObject=="e")
            return "除本效果外，不能特殊召唤";
        if(expr=="e:GetHandler()~=se:GetHandler()")return "只能用这张卡的效果特召";
        if(expr=="sumtype~=SUMMON_TYPE_XYZande:GetLabelObject()~=se" && labelObject=="e")
            return "除本效果外，只能超量召唤";
        if(expr=="c:IsCode(id)")return "不能特殊召唤这张卡及同名卡";
    }
    // 标签所指的对象由处理过程选出，不从隐藏区域反查。仅在卡文明确限定对象时描述同名范围。
    if(expr=="c:IsCode(e:GetLabel())" || expr=="re:GetHandler():IsCode(e:GetLabel())" ||
       expr=="re:GetHandler():IsCode(e:GetLabel())andre:IsActiveType(TYPE_MONSTER)") {
        if(!text.contains("同名") || text.contains("同名怪兽以外"))return {};
        QString target;
        if(text.contains("这个效果加入手卡的"))target="此效果加入手牌的卡及同名卡";
        else if(text.contains("这个效果送去墓地的"))target="此效果送墓的卡及同名卡";
        else if(text.contains("那张装备的怪兽卡"))target="该装备怪兽及同名卡";
        else if(text.contains("这个效果回到手卡的"))target="此效果回到手牌的卡及同名卡";
        else return {};
        if(kind==6)return "不能发动"+target+(expr.endsWith("(TYPE_MONSTER)")?"的怪兽效果":"的效果");
        if(kind==20 || kind==22 || kind==23)return "不能"+QString(kind==20?"召唤":kind==22?"特召":"盖放")+target;
    }
    if(kind==22)return summon(expr,series);
    if(kind==6) {
        if(expr=="re:IsActiveType(TYPE_FIELD)andre:IsHasType(EFFECT_TYPE_ACTIVATE)")return "不能发动场地魔法卡";
        return activate(expr,series);
    }
    if((kind==20 || kind==23) && expr.startsWith("notc:Is")) {
        const auto tag=describe(expr.mid(3),series);
        if(!tag.isEmpty())return "只能"+QString(kind==20?"召唤":"盖放")+tag+"怪兽";
    }
    if((kind==20 || kind==23) && expr.startsWith("c:Is")) {
        const auto tag=describe(expr,series);
        if(!tag.isEmpty())return "不能"+QString(kind==20?"召唤":"盖放")+tag+"怪兽";
    }
    return {};
}

// 所有补充规则都匹配完整表达式，常量和被调用的函数不能解析时不生成局部结论。
QString area(QString input) {
    static const Map zones{{"LOCATION_EXTRA","额外卡组"},{"LOCATION_HAND","手牌"},{"LOCATION_DECK","卡组"},
        {"LOCATION_GRAVE","墓地"},{"LOCATION_REMOVED","除外状态"},{"LOCATION_MZONE","怪兽区"}};
    QStringList names;
    for(const auto& part:input.replace('|','+').split('+')) {
        if(!zones.contains(part))return {};
        names<<zones.value(part);
    }
    return names.join("、");
}
QString named(quint32 id,const RestrictionName& name) {
    if(!name || !id)return {};
    auto n=name(id);
    return n.isEmpty() || n.startsWith("未收录卡片 ")?QString{}:"「"+n+"」";
}
const QStringList races=QStringLiteral("WARRIOR SPELLCASTER FAIRY FIEND ZOMBIE MACHINE AQUA PYRO ROCK WINDBEAST PLANT INSECT THUNDER DRAGON BEAST BEASTWARRIOR DINOSAUR FISH SEASERPENT REPTILE PSYCHO DIVINE CREATORGOD WYRM CYBERSE ILLUSION").split(' ');
QString flags(quint32 mask,bool race) {
    static const QStringList attrs=QStringLiteral("EARTH WATER FIRE WIND LIGHT DARK DIVINE").split(' ');
    const auto& keys=race?races:attrs;
    if(!mask || (mask>>keys.size()))return {};
    QStringList result;
    for(int i=0;i<keys.size();++i)if(mask&(1u<<i))result<<labels.value((race?"RACE_":"ATTRIBUTE_")+keys[i]);
    return result.join("或");
}
QRegularExpressionMatch full(const QString& s,const QString& pattern) {
    return QRegularExpression(QRegularExpression::anchoredPattern(pattern)).match(s);
}

QString extraSummon(QString expr,const Map& functions,const Series& series,const RestrictionName& name,
                    const QString& registration,const QString& object) {
    const auto tag=[&](const QString& method,const QString& value){return describe("c:Is"+method+"("+value+")",series);};
    const auto set=[&](const QString& value){return tag("SetCard",value);};
    if(expr=="c~=e:GetHandler()")return "除这张卡外，不能特殊召唤";
    if(expr=="notse:GetHandler():IsType(TYPE_SPELL)")return "只能用魔法卡的效果特召";
    if(expr=="e:GetLabel()~=se:GetLabel()andnotc:IsLocation(LOCATION_EXTRA)" && registration.contains(":SetLabel(fid)"))
        return "除本效果外，只能从额外卡组特召";
    if(expr=="sumtype~=SUMMON_TYPE_SYNCHROore:GetOwner():GetRealFieldID()~=e:GetLabel()ore:GetOwner():IsFacedown()" &&
       registration.contains("EFFECT_MUST_BE_SMATERIAL"))return "只能进行同调召唤，且必须用这张卡作素材";
    if(expr=="sumtype~=SUMMON_TYPE_XYZ") {
        auto mat=QRegularExpression(R"(EFFECT_CANNOT_BE_XYZ_MATERIAL\).*?:SetTarget\(([\w.]+)\)\w+:SetValue\(([\w.]+)\))").match(registration);
        auto cond=full(functions.value(mat.captured(1)),R"(returnnotc:IsSetCard\((\w+)\))");
        if(cond.hasMatch() && functions.value(mat.captured(2)).contains("GetControler()==e:GetOwnerPlayer()") && !set(cond.captured(1)).isEmpty())
            return "只能进行超量召唤，素材仅限"+set(cond.captured(1))+"怪兽";
    }
    auto m=full(expr,R"(e:GetLabelObject\(\)~=seandc:IsLevelAbove\((\d+)\))");
    if(m.hasMatch() && object=="e")return "除本效果外，不能特召 "+m.captured(1)+" 星以上怪兽";
    m=full(expr,R"(c:GetOriginalType\(\)&(TYPE_\w+|0x81)~=\1)");
    if(m.hasMatch()) {
        const auto label=m.captured(1)=="0x81"?QString("仪式"):labels.value(m.captured(1));
        if(!label.isEmpty())return "只能特召原本为"+label+"的怪兽";
    }
    m=full(expr,R"(c:IsAttribute\((0x[0-9a-fA-F]+)\))");
    if(m.hasMatch()) {
        bool ok=false;
        auto value=flags(0x7fu^m.captured(1).toUInt(&ok,0),false);
        if(ok && !value.isEmpty())return "只能特召"+value+"怪兽";
    }
    m=full(expr,R"(notc:IsLevel\((\d+)\)andnotc:IsRank\((\d+)\)andnotc:IsLink\((\d+)\))");
    if(m.hasMatch())return "只能特召"+m.captured(1)+"星、"+m.captured(2)+"阶或连接"+m.captured(3)+"的怪兽";
    m=full(expr,R"(c:IsLevel\((\d+(?:,\d+)+)\))");
    if(m.hasMatch())return "不能特召 "+m.captured(1).replace(",","、")+" 星怪兽";
    m=full(expr,R"(notc:IsType\((TYPE_\w+)\)andc:IsLocation\((\w+)\)ornotc:IsAttribute\(([\w+|]+)\))");
    if(m.hasMatch()) {
        auto type=labels.value(m.captured(1)),zone=area(m.captured(2)),attr=tag("Attribute",m.captured(3));
        if(!type.isEmpty() && !zone.isEmpty() && !attr.isEmpty())return "只能特召"+attr+"怪兽，从"+zone+"特召还须是"+type+"怪兽";
    }
    m=full(expr,R"(not\(c:IsRace\((\w+)\)andc:IsType\((\w+)\)\)andnotc:IsSetCard\((\w+)\))");
    if(m.hasMatch()) {
        auto race=tag("Race",m.captured(1)),type=tag("Type",m.captured(2)),group=set(m.captured(3));
        if(!race.isEmpty() && !type.isEmpty() && !group.isEmpty())return "只能特召"+race+type+"怪兽或"+group+"怪兽";
    }
    m=full(expr,R"(not\(c:IsSetCard\((\w+)\)orc:IsCode\((\d+)\)\)andnotc:IsLocation\((\w+)\))");
    if(m.hasMatch()) {
        auto group=set(m.captured(1)),card=named(m.captured(2).toUInt(),name),zone=area(m.captured(3));
        if(!group.isEmpty() && !card.isEmpty() && !zone.isEmpty())return "除从"+zone+"特召外，只能特召"+group+"怪兽或"+card;
    }
    m=full(expr,R"((?:se==nilor)?notse:GetHandler\(\):IsCode\((\d+)\))");
    if(m.hasMatch()) {
        auto card=named(m.captured(1).toUInt(),name);
        if(!card.isEmpty())return "只能用"+card+"的效果特召";
    }
    m=full(expr,R"(sumtype==SUMMON_TYPE_(\w+)andDuel.IsExistingMatchingCard\(([\w.]+),e:GetHandlerPlayer\(\),LOCATION_ONFIELD,0,1,nil,c:GetCode\(\)\))");
    if(m.hasMatch() && functions.value(m.captured(2))=="returnc:IsFaceup()andc:IsCode(code)" && labels.contains("TYPE_"+m.captured(1)))
        return "不能"+labels.value("TYPE_"+m.captured(1))+"召唤自己场上已有表侧同名卡的怪兽";

    // 只在顶层分离区域和召唤方式。A and B or C 不能把 A 误当作整个限制的范围。
    m=full(expr,R"(c:IsLocation\((\w+)\)orc:IsLocation\((\w+)\))");
    if(m.hasMatch())expr="c:IsLocation("+m.captured(1)+"+"+m.captured(2)+")";
    QString from,verb="特召";
    auto parts=split(expr,"or").size()==1?split(expr,"and"):QStringList{expr};
    for(int i=parts.size()-1;i>=0;--i) {
        m=full(parts[i],R"(c:IsLocation\(([\w+|]+)\))");
        if(m.hasMatch()) {
            const auto z=area(m.captured(1));
            if(z.isEmpty() || !from.isEmpty())return {};
            from="从"+z;parts.removeAt(i);continue;
        }
        m=full(parts[i],R"((?:bit\.band\(\w+,SUMMON_TYPE_(\w+)\)|\w+&SUMMON_TYPE_(\w+))(==|~=)SUMMON_TYPE_(\w+))");
        if(!m.hasMatch())continue;
        const auto method=m.captured(4);
        auto type=method=="SPECIAL"?QString("特殊"):labels.value("TYPE_"+method);
        if(method!=m.captured(1)+m.captured(2) || type.isEmpty() || verb!="特召")return {};
        verb=type+"召唤";
        if(m.captured(3)=="~=")return parts.size()==1 && from.isEmpty()?"只能进行"+verb:QString{};
        parts.removeAt(i);
    }
    if(parts.isEmpty())return "不能"+from+verb;
    expr=parts.join("and");
    m=full(expr,R"((?:c:IsType\(TYPE_LINK\)and)?c:IsLink(Above|Below)\((\d+)\))");
    if(m.hasMatch())return "不能"+from+verb+"连接 "+m.captured(2)+(m.captured(1)=="Above"?" 以上":" 以下")+"的怪兽";
    m=full(expr,R"((not)?c:IsCode\((\d+)\))");
    if(m.hasMatch()) {
        auto card=named(m.captured(2).toUInt(),name);
        if(!card.isEmpty())return from+(m.captured(1).isEmpty()?"不能":"只能")+verb+card;
    }
    m=full(expr,R"(notc:Is(Race|Type|Attribute|SetCard)\(([\w+|]+)\))");
    if(m.hasMatch()) {
        auto t=tag(m.captured(1),m.captured(2));
        if(!t.isEmpty())return from+"只能"+verb+t+"怪兽";
    }
    m=full(expr,R"(not\(c:IsRace\((\w+)\)andc:IsAttackBelow\((\d+)\)\))");
    if(m.hasMatch() && labels.contains(m.captured(1)))
        return from+"只能"+verb+"攻击力 "+m.captured(2)+" 以下的"+labels.value(m.captured(1))+"怪兽";
    m=full(expr,R"(notse:GetHandler\(\):IsSetCard\((\w+)\))");
    if(m.hasMatch() && !set(m.captured(1)).isEmpty())return from+verb+"时只能用"+set(m.captured(1))+"的效果";
    m=full(expr,R"(not([\w.]+)\(c\))");
    if(m.hasMatch()) {
        auto body=functions.value(m.captured(1));
        auto helper=full(body,R"(returnaux\.IsCodeOrListed\(c,(\d+)\))");
        auto card=named(helper.captured(1).toUInt(),name);
        if(!card.isEmpty())return from+"只能"+verb+card+"或记述该卡名的怪兽";
        helper=full(body,R"(returnc:IsType\(TYPE_XYZ\)andc:IsSetCard\((\w+)\)andaux.GetXyzNumber\(c\))");
        if(helper.hasMatch() && !set(helper.captured(1)).isEmpty())return from+"只能"+verb+"有编号的"+set(helper.captured(1))+"超量怪兽";
        helper=full(body,R"(returnc:IsSetCard\((\w+)\)or\(c:IsSetCard\((\w+)\)andc:IsType\((\w+)\)\)orc:IsSetCard\((\w+)\))");
        if(helper.hasMatch()) {
            auto a=set(helper.captured(1)),b=set(helper.captured(2)),c=set(helper.captured(4)),type=labels.value(helper.captured(3));
            if(!a.isEmpty() && !b.isEmpty() && !c.isEmpty() && !type.isEmpty())
                return from+"只能"+verb+a+"怪兽、"+b+type+"怪兽或"+c+"怪兽";
        }
    }
    if(expr.startsWith('(') && expr.endsWith(')'))expr=expr.mid(1,expr.size()-2);
    m=full(expr,R"(notc:Is(Race|Attribute)\(([\w+|]+)\)ornotc:Is(Race|Attribute)\(([\w+|]+)\))");
    if(m.hasMatch() && m.captured(1)!=m.captured(3)) {
        auto a=tag(m.captured(1),m.captured(2)),b=tag(m.captured(3),m.captured(4));
        if(m.captured(1)=="Race")a.swap(b);
        if(!a.isEmpty() && !b.isEmpty())return from+"只能"+verb+a+"的"+b+"怪兽";
    }
    return {};
}

QString extraActivate(QString body,const Series& series,const RestrictionName& name) {
    auto local=full(body,R"(local(\w+)=re:GetHandler\(\)return(.+))");
    if(local.hasMatch())body="return"+local.captured(2).replace(local.captured(1)+":","c:");
    if(!body.startsWith("return"))return {};
    auto expr=body.mid(6).replace("re:GetHandler():","c:");
    if(expr=="re:IsActiveType(TYPE_SPELL+TYPE_TRAP)")return "不能发动魔法、陷阱卡的效果";
    if(expr=="re:IsActiveType(TYPE_MONSTER)andnotc:IsSummonType(SUMMON_TYPE_SPECIAL)andc:IsLocation(LOCATION_MZONE)")
        return "不能发动场上非特殊召唤怪兽的效果";
    if(expr=="re:IsActiveType(TYPE_MONSTER)andc:IsSummonType(SUMMON_TYPE_SPECIAL)andc:IsLocation(LOCATION_MZONE)andc:GetPreviousControler()==tpandc:IsSummonLocation(LOCATION_HAND)")
        return "不能发动场上从自己手牌特召的怪兽的效果";
    auto m=full(expr,R"(re:IsHasType\(EFFECT_TYPE_ACTIVATE\)andc:IsCode\((\d+)\))");
    if(m.hasMatch()) {
        auto n=named(m.captured(1).toUInt(),name);
        if(!n.isEmpty())return "不能发动"+n;
    }
    m=full(expr,R"(notc:IsCode\((\d+)\)andre:IsActiveType\(TYPE_SPELL\+TYPE_TRAP\))");
    if(m.hasMatch()) {
        auto n=named(m.captured(1).toUInt(),name);
        if(!n.isEmpty())return "除"+n+"外，不能发动魔法、陷阱卡的效果";
    }
    m=full(expr,R"(c:IsOnField\(\)andc:IsCode\((\d+)\)andre:GetActiveType\(\)==TYPE_PENDULUM\+TYPE_SPELL)");
    if(m.hasMatch()) {
        auto n=named(m.captured(1).toUInt(),name);
        if(!n.isEmpty())return "不能发动"+n+"的灵摆效果";
    }
    m=full(expr,R"(re:GetActivateLocation\(\)&\(([\w|+]+)\)~=0andre:IsActiveType\(TYPE_MONSTER\))");
    if(m.hasMatch() && !area(m.captured(1)).isEmpty())return "不能发动"+area(m.captured(1))+"的怪兽效果";
    m=full(expr,R"((c:IsAttribute\([\w+|]+\))andre:IsActiveType\(TYPE_MONSTER\))");
    if(m.hasMatch() && !describe(m.captured(1),series).isEmpty())return "不能发动"+describe(m.captured(1),series)+"怪兽的效果";
    m=full(expr,R"((?:re:IsActiveType\(TYPE_MONSTER\)and)?not(c:Is(?:Race|SetCard)\(\w+\))(?:andre:IsActiveType\(TYPE_MONSTER\))?andc:IsLocation\(([\w+|]+)\))");
    if(m.hasMatch() && expr.count("re:IsActiveType")==1) {
        auto tag=describe(m.captured(1),series),where=area(m.captured(2));
        if(!tag.isEmpty() && !where.isEmpty())return where+"的怪兽中，只能发动"+tag+"怪兽的效果";
    }
    m=full(expr,R"(re:IsActiveType\(TYPE_MONSTER\)andc:IsOnField\(\)andc:IsSummonLocation\((\w+)\)andnot(c:IsSetCard\(\w+\)))");
    if(m.hasMatch()) {
        auto tag=describe(m.captured(2),series),where=area(m.captured(1));
        if(!tag.isEmpty() && !where.isEmpty())return "从"+where+"特召的非"+tag+"怪兽不能在场上发动效果";
    }
    m=full(expr,R"(re:IsActiveType\(TYPE_MONSTER\)andnot\((c:IsRace\(\w+\))and(c:IsSetCard\(\w+\))\))");
    if(m.hasMatch()) {
        auto race=describe(m.captured(1),series),group=describe(m.captured(2),series);
        if(!race.isEmpty() && !group.isEmpty())return "只能发动"+race+group+"怪兽的效果";
    }
    return {};
}

struct Effect {
    QString name,fn,host,resetOwner;
    Map setters;
    QStringList resets;
    bool straight=true,unconditional=false;
    int start=-1,depth=0,outerStart=-1;
    QString get(const QString& key) const {return setters.value(key);}
};

// 仅把赋值来源和使用方式都已知的标签解释为卡号、种族或计数。
// 不能把场上实例 ID、任意数字或未知条件当成卡号。
void parameters(R& r,const Effect& e,const Map& functions,const QString& callback,
                const QString& text,const Series& series,const RestrictionName& name) {
    auto body=functions.value(callback);
    const auto registration=functions.value(e.fn),label=e.get("Label"),condition=functions.value(e.get("Condition"));
    const auto id=QString::number(r.code);
    if(r.conditional) {
        r.guard=R::Unsupported;
        if(r.attached && condition=="returnnote:GetHandler():IsForbidden()")r.guard=R::NotForbidden;
        if(r.kind>=180 && r.kind<=183 && condition=="returnDuel.GetTurnCount()~=e:GetLabel()" && r.expiry>=R::NextBattle)r.guard=R::Always;
        if(r.attached && condition=="returne:GetHandler():GetControler()==e:GetLabel()" && label=="tp")r.guard=R::SameController;
        if(r.attached && condition=="returne:GetHandlerPlayer()==e:GetOwnerPlayer()")r.guard=R::SameController;
        if(r.attached && condition=="returnDuel.GetFieldGroupCount(e:GetHandlerPlayer(),LOCATION_MZONE,0)>0")r.guard=R::HasMonsters;
        if(r.attached && condition=="localtp=e:GetHandler():GetControler()returnDuel.GetFieldGroupCount(tp,LOCATION_MZONE,0)>Duel.GetFieldGroupCount(tp,0,LOCATION_MZONE)")r.guard=R::MoreMonsters;
        if(r.attached && condition=="localtp=e:GetHandlerPlayer()returnDuel.IsExistingMatchingCard(Card.IsFacedown,tp,LOCATION_MZONE,0,1,nil)")r.guard=R::HasSetMonster;
        if(condition=="returnDuel.GetTurnCount()~=e:GetLabel()andDuel.GetTurnPlayer()==e:GetHandlerPlayer()" && label=="Duel.GetTurnCount()")
            r.guard=R::NextTurnOnly;
        if(r.attached && condition=="returne:GetHandler():IsControler(e:GetOwnerPlayer())")r.guard=R::SameController;
        if(r.attached && condition=="returne:GetHandler():GetSummonType()==SUMMON_TYPE_SPECIAL+SUMMON_VALUE_SELF")r.guard=R::SelfSummoned;
        if(r.kind==6 && condition=="localtp=e:GetHandlerPlayer()returnDuel.GetCustomActivityCount("+id+",tp,ACTIVITY_CHAIN)~=0") {
            auto filter=QRegularExpression("Duel\\.AddCustomActivityCounter\\("+id+",ACTIVITY_CHAIN,([\\w.]+)\\)").match(registration);
            const auto allowed=functions.value(filter.captured(1));
            if(callback=="1" && allowed=="returnfalse")r.text="每回合只能再发动 1 次卡的效果";
            else {
                auto except=full(allowed,R"(returnre:IsActiveType\(TYPE_MONSTER\)andre:GetHandler\(\):IsRace\((RACE_\w+)\))");
                if(!except.hasMatch() || body!="returnnot("+allowed.mid(6)+")" || !labels.contains(except.captured(1)))return;
                const auto bit=races.indexOf(except.captured(1).mid(5));
                if(bit<0)return;
                r.exemptRace=1u<<bit;
                r.activationException=labels.value(except.captured(1))+"怪兽效果";
                r.text="除"+r.activationException+"外，每回合最多发动 1 次效果";
            }
            r.guard=R::ChainCounter;
            r.parameter=R::Activations;
            return;
        }
    }
    if(r.kind==20 && body=="returnc:IsAttribute(0x6f)")r.text="只能召唤光属性怪兽";
    if(r.kind==20 && body=="returnc:IsLevel(3,4)")r.text="不能召唤 3 星、4 星怪兽";
    if(r.kind==20 && body.startsWith("returnnotc:IsCode(")) {
        auto one=full(body,R"(returnnotc:IsCode\((\d+)\))");
        auto card=named(one.captured(1).toUInt(),name);
        if(!card.isEmpty())r.text="只能召唤"+card;
    }
    if(r.kind==271 && e.get("Value")=="0")r.text="不能进行通常抽卡";
    if(r.kind==187 && callback.isEmpty())r.text="不能进入结束阶段";
    if((r.kind==25 || r.kind==271) && r.attached && r.conditional) {
        const auto test=functions.value(condition.section("return",1,1).section('(',0,0));
        const auto predicate=test.section("Duel.IsExistingMatchingCard(",1,1).section(',',0,0);
        auto check=full(functions.value(predicate),R"(returnc:IsFaceup\(\)andc:IsCode\((\d+)\))");
        if(check.hasMatch() && condition.endsWith("andDuel.GetCurrentPhase()==PHASE_DRAW") && test.contains(",tp,LOCATION_ONFIELD,0,1,nil)")) {
            r.guard=R::Always;r.evidence=R::DrawLock;r.relatedCode=check.captured(1).toUInt();
            r.text=r.kind==25?"抽卡阶段不能抽卡":"不能进行通常抽卡";
        }
    }
    // 计次型场效直接说明合计上限，未看到本回合全部操作时不推算剩余次数。
    if(r.attached && r.conditional && e.fn.endsWith(".initial_effect") && r.kind==6 &&
       condition=="returne:GetHandler():GetFlagEffect("+id+")~=0" && body=="returnre:IsActiveType(TYPE_MONSTER)" &&
       registration.contains(":SetCode(EVENT_CHAINING)") && text.contains("只能有1次把怪兽的效果发动")) {
        r.guard=R::Always;r.bothPlayers=true;r.text="在场期间，每回合只能发动 1 次怪兽效果";
    }
    if(r.attached && r.conditional && e.fn.endsWith(".initial_effect") && r.kind==24 &&
       body=="returnc:IsLocation(LOCATION_HAND)" && condition=="returnDuel.GetFlagEffect(e:GetHandlerPlayer(),"+id+")>0" &&
       registration.contains(":SetCode(EVENT_SSET)") && text.contains("1张魔法")) {
        r.guard=R::Always;r.bothPlayers=true;r.text="每回合只能从手牌盖放 1 张魔法、陷阱卡";
    }
    if(r.kind==22 && label.endsWith(":GetOriginalCodeRule()") && registration.contains("Duel.MoveToField(tc,tp,tp,LOCATION_SZONE,POS_FACEUP,true)") &&
       condition.endsWith(",e:GetHandlerPlayer(),LOCATION_ONFIELD,0,1,nil,e)") &&
       functions.value(condition.section("Duel.IsExistingMatchingCard(",1,1).section(',',0,0))=="returnc:IsOriginalCodeRule(e:GetLabel())andc:IsFaceup()") {
        r.guard=R::Always;r.evidence=R::WhileNamedCard;
    }
    if(r.kind==330 && e.get("Value")=="1")r.text="最多特殊召唤 1 次";
    if(r.kind==6 && r.conditional && condition.startsWith("returnDuel.GetFlagEffect(e:GetHandlerPlayer(),") &&
       condition.endsWith(")~=0") && registration.contains(":SetCode(EVENT_CHAINING)") && registration.contains("e:IsHasType(EFFECT_TYPE_ACTIVATE)")) {
        if(r.text=="不能发动陷阱卡" && registration.contains(":SetCode(EVENT_CHAIN_NEGATED)")) {
            r.guard=R::Always;r.text="发动后，本回合合计只能发动 1 张陷阱卡";
        }
        if(r.text=="不能在墓地发动怪兽效果") {
            r.guard=R::Always;r.text="发动后，本回合合计只能在墓地发动 1 次怪兽效果";
        }
    }
    auto tribute=full(body,R"(returnbit.band\(sumtp,SUMMON_TYPE_ADVANCE\)==SUMMON_TYPE_ADVANCEandc:GetRace\(\)~=(RACE_\w+))");
    if((r.kind==20 || r.kind==23) && labels.contains(tribute.captured(1)))
        r.text="只能上级召唤"+labels.value(tribute.captured(1))+"怪兽";
    if(r.kind==6 && body=="returnre:GetHandler():IsType(TYPE_FIELD)andre:IsHasType(EFFECT_TYPE_ACTIVATE)")
        r.text="不能发动场地魔法卡";
    if(r.kind==22 && body=="returnbit.band(sumtp,SUMMON_TYPE_SYNCHRO)==SUMMON_TYPE_SYNCHROorbit.band(sumtp,SUMMON_TYPE_XYZ)==SUMMON_TYPE_XYZ")
        r.text="不能同调召唤、超量召唤";
    if(r.kind==67 && !label.isEmpty()) {
        if(full(body,R"(returnc:IsAttribute\(e:GetLabel\(\)\)andreandre:IsActiveType\(TYPE_MONSTER\)andre:GetHandler\(\):IsCode\((?:id|\d+)\)andr==REASON_COST)").hasMatch()) {
            r.parameter=R::Attribute;r.text="不能再为此同名卡的效果除外相同属性的怪兽";
            r.format="不能再为此同名卡的效果除外%1怪兽";
        } else if(body=="returnc:GetLink()==e:GetLabel()andreandre:GetHandler():IsCode(id)andr&REASON_COST~=0") {
            r.parameter=R::Link;r.text="不能再为此同名卡的效果除外相同连接值的怪兽";
            r.format="不能再为此同名卡的效果除外连接 %1 的怪兽";
        } else if(body=="returnc:GetOriginalCode()==e:GetLabel()andreandre:GetLabel()==idandr&REASON_EFFECT~=0")
            r.text="此效果不能再除外原本卡名相同的怪兽";
    }
    if(r.kind==6 && body=="returnte:IsActiveType(TYPE_MONSTER)andte:GetHandler():IsCode(e:GetLabel())")
        body="returnre:GetHandler():IsCode(e:GetLabel())andre:IsActiveType(TYPE_MONSTER)";
    if(r.kind==6 && callback=="1" && !r.conditional)r.text="不能发动卡的效果";
    if(r.kind==6 && callback=="aux.TRUE")r.text="不能发动其他效果";
    if(r.kind==22 && callback=="Auxiliary.DrytronSpSummonLimit" && text.contains("不能通常召唤的怪兽"))
        r.text="只能特召不能通常召唤的怪兽";
    auto m=full(callback,R"(aux\.TargetBoolFunction\(aux\.NOT\(Card\.Is(Race|Attribute|SetCard)\),(\w+)\))");
    if(m.hasMatch())body="returnnotc:Is"+m.captured(1)+"("+m.captured(2)+")";
    m=full(callback,R"(function\(\w+,(\w+)\)returnnot\(\1:IsAttribute\(([\w+|]+)\)\)end)");
    if(m.hasMatch())body="returnnotc:IsAttribute("+m.captured(2)+")";
    m=full(callback,R"(([\w.]+)\(\w+:GetOriginalRace\(\)\))");
    if(r.kind==22 && m.hasMatch() && functions.value(m.captured(1))=="returnfunction(e,c)returnnotc:IsRace(race)end") {
        r.parameter=R::Race;r.format="只能特召%1怪兽";
        r.text="只能特召与对象怪兽原本种族相同的怪兽";
    }
    if(body.startsWith("ifnotcthenreturnfalseend"))body.remove(0,QStringLiteral("ifnotcthenreturnfalseend").size());
    if(r.kind==6 && body=="localc=re:GetHandler()returne:GetLabel()~=c:GetFieldID()" &&
       registration.contains("localc=e:GetHandler()") && label=="c:GetFieldID()")r.text="除这张卡外，不能发动其他卡的效果";
    if(r.kind==22 && r.guard==R::SelfSummoned && body=="returnnotc:IsAttribute(e:GetHandler():GetAttribute())")
        r.text="只能特召与这张卡属性相同的怪兽";
    if(r.kind==6 && body=="localrc=re:GetHandler()returnre:IsActiveType(TYPE_MONSTER)andrc:GetFlagEffect("+id+")==0" &&
       registration.contains(":RegisterFlagEffect("+id+",")) {
        r.parameter=R::MarkedMonster;
        r.text="只能发动本效果特召的那只场上怪兽的效果";
        r.format="只能发动本效果特召的那只%1的效果";
    }
    if(r.kind==22 && body=="returnse~=e:GetLabelObject()andc:GetFlagEffect("+id+")==0" && e.get("LabelObject")=="e")
        r.text="只能用这张卡的效果特殊召唤";
    if(r.kind==6 && body=="localac=e:GetLabel()returnre:GetHandler():IsOriginalCodeRule(ac)" &&
       label=="ac" && registration.contains("localac=Duel.GetChainInfo(0,CHAININFO_TARGET_PARAM)") &&
       text.contains("宣言")) {
        r.parameter=R::Declaration;
        r.text="不能发动原本卡名与宣言相同的卡的效果";
        r.format="不能发动原本卡名为%1的卡的效果";
        if(!r.opponent && e.resets.isEmpty() && text.contains("决斗中") && !registration.contains(":Reset("))r.expiry=R::Duel;
    }
    const bool summon=r.kind==20 || r.kind==22;
    if(summon && body=="returnc:GetRace()~=e:GetLabel()" && !label.isEmpty() &&
       registration.contains("local"+label+"=Duel.AnnounceRace(tp,1,")) {
        r.parameter=R::DeclaredRace;
        r.text="只能召唤、特召宣言种族的怪兽";
        r.format="只能召唤、特召%1怪兽";
    }
    m=full(body,R"(return([\w.]+)\(sump\)>(e:GetLabel\(\)|\(e:GetLabel\(\)\+1\)))");
    if(summon && m.hasMatch() && label==m.captured(1)+"(tp)") {
        const auto count=functions.value(m.captured(1));
        if(count=="returnDuel.GetActivityCount(tp,ACTIVITY_SPSUMMON)")r.parameter=R::Specials;
        else if(count=="returnDuel.GetActivityCount(tp,ACTIVITY_SUMMON)+Duel.GetActivityCount(tp,ACTIVITY_SPSUMMON)")r.parameter=R::Summons;
        else return;
        r.allowance=m.captured(2).startsWith('(')?2:1;
        r.text=r.parameter==R::Summons?"召唤、特殊召唤合计最多 1 次":"最多特殊召唤 1 次";
        return;
    }
    if(r.kind==22 && !label.isEmpty()) {
        if(body=="returnc:IsLink(e:GetLabel())" && full(label,R"(\w+)").hasMatch() &&
           registration.contains(QRegularExpression("local"+label+R"(=\w+:GetLink\(\))"))) {
            r.parameter=R::Link;r.text="不能特召与对象怪兽连接值相同的怪兽";r.format="不能特召连接 %1 的怪兽";
        }
        if(body=="returnnotc:IsRace(e:GetLabel())" && label.endsWith(":GetOriginalRace()")) {
            r.parameter=R::Race;r.text="只能特召与送墓怪兽原本种族相同的怪兽";r.format="只能特召%1怪兽";
        }
        if(body=="returnc:GetOriginalRace()&e:GetLabel()==0" && label.endsWith(":GetOriginalRace()")) {
            r.parameter=R::Race;r.format="只能特召原本种族为%1的怪兽";
            if(r.text.isEmpty())r.text="只能特召与本效果召唤的怪兽原本种族相同的怪兽";
        }
        if(body=="returnc:IsLocation(LOCATION_EXTRA)andnotc:IsRace(e:GetLabel())" && registration.contains("GetRace()")) {
            r.parameter=R::Race;r.text="从额外卡组只能特召与对象种族相同的怪兽";r.format="从额外卡组只能特召%1怪兽";
        }
        if(body=="returnseandse:GetHandler():IsCode("+id+")andc:GetOriginalAttribute()==e:GetLabel()" &&
           label.endsWith(":GetOriginalAttribute()")) {
            r.parameter=R::Attribute;r.text="不能再用此卡及同名卡特召原本属性相同的怪兽";
            r.format="不能用此卡及同名卡特召原本为%1的怪兽";
        }
    }
    if(r.kind==65 && !label.isEmpty() && body=="returnc:IsAttribute(e:GetLabel())andreandre:GetHandler():IsCode("+id+")") {
        r.parameter=R::Attribute;r.text="不能再用此卡及同名卡将相同属性的怪兽加手";r.format="不能用此卡及同名卡将%1怪兽加手";
    }
    if(label.endsWith(":GetCode()") || label.endsWith(":GetOriginalCodeRule()") ||
       (label=="code" && registration.contains(":GetCode()"))) {
        QString pattern,relative="该卡及同名卡";
        if(r.kind==23 && body=="returnc:IsCode(e:GetLabel())")pattern="不能盖放%1及同名怪兽";
        if(summon && (body=="returnc:IsCode(e:GetLabel())" || body=="returnnotc:IsCode(e:GetLabel())")) {
            const bool only=body.startsWith("returnnot");
            const auto verb=QString(r.kind==20?"召唤":"特召");
            pattern=(only?"只能":"不能")+verb+"%1";
            relative=only?"本效果加入手牌的怪兽及同名怪兽":"对象怪兽及同名怪兽";
        }
        if(r.kind==22 && body=="localsc=se:GetHandler()returnscandsc:IsCode("+id+")andc:IsOriginalCodeRule(e:GetLabel())") {
            pattern="不能再用此卡及同名卡特召原本卡名为%1的怪兽";relative="本效果特召怪兽原本卡名";
        }
        if(r.kind==6) {
            if(body=="returnre:GetHandler():IsCode(e:GetLabel())" || body=="localtc=e:GetLabelObject()returnre:GetHandler():IsCode(e:GetLabel())")
                pattern="不能发动%1的效果";
            if(body=="returnre:GetHandler():IsCode(e:GetLabel())andre:IsActiveType(TYPE_MONSTER)")
                pattern="不能发动%1的怪兽效果";
            if(body=="returnre:IsHasType(EFFECT_TYPE_ACTIVATE)andre:GetHandler():IsCode(e:GetLabel())")
                pattern=text.contains("灵摆区域")?"不能在灵摆区发动%1":"不能发动%1";
            if(body=="returnre:GetOwner():IsOriginalCodeRule(table.unpack{e:GetLabel()})") {
                pattern="不能发动原本卡名为%1的卡的效果";relative="本效果除外卡片原本卡名";
            }
        }
        if(!pattern.isEmpty()) {
            r.parameter=R::CardName;r.format=pattern;
            if(r.text.isEmpty())r.text=pattern.arg(relative);
            if(pattern.contains("原本卡名为"))r.text=r.kind==22?
                "不能再用此卡及同名卡特召原本卡名相同的怪兽":"不能发动与除外卡片原本卡名相同的卡的效果";
        }
    }
    if(r.kind==73 || r.kind==85 || r.kind==86) {
        const QString action=r.kind==73?"直接攻击":r.kind==85?"攻击":"宣言攻击";
        auto codeFilter=full(callback,R"(aux\.TargetBoolFunction\(Card.IsCode,(\d+)\))");
        if(!codeFilter.hasMatch())codeFilter=full(body,R"(returnc:IsCode\((\d+)\))");
        if(codeFilter.hasMatch()) {
            const auto card=named(codeFilter.captured(1).toUInt(),name);
            if(!card.isEmpty())r.text=card+"不能"+action;
        } else if(body=="returne:GetLabel()~=c:GetFieldID()" || body=="returnc:GetFieldID()~=e:GetLabel()") {
            if(label.isEmpty() && r.conditional && registration.contains(":SetCode(EVENT_ATTACK_ANNOUNCE)") &&
               registration.contains(":SetLabelObject("+e.name+")") && condition.contains("Duel.GetFlagEffect(") &&
               functions.value(registration.section(":SetCode(EVENT_ATTACK_ANNOUNCE)",1,1).section(":SetOperation(",1,1).section(')',0,0)).contains("eg:GetFirst():GetFieldID()")) {
                r.guard=R::Always;r.parameter=R::MarkedMonster;r.evidence=R::FirstAttacker;
                r.text="只能用 1 只怪兽宣言攻击";r.format="只有那只%1能宣言攻击";return;
            }
            if(label=="e:GetHandler():GetFieldID()" || (label=="c:GetFieldID()" && registration.contains("localc=e:GetHandler()")))
                r.evidence=R::SelfAttack;
            else if((label.endsWith(":GetFieldID()") || (label=="fid" && registration.contains("fid=tc:GetFieldID()"))) &&
                    registration.contains("Duel.SpecialSummon("))r.evidence=R::SummonAttack;
            else if(label.endsWith(":GetFieldID()") && (registration.contains("Duel.GetFirstTarget()") ||
                    registration.contains("Duel.SelectTarget(")))r.evidence=R::TargetAttack;
            else return;
            r.parameter=R::MarkedMonster;r.text="只有指定的那只怪兽能"+action;r.format="只有那只%1能"+action;
        } else if(body=="returnc~=e:GetHandler()" || body=="returnc~=e:GetOwner()")r.text="只有这只怪兽能"+action;
        else if(body.startsWith("returnnotc:Is") || body.startsWith("returnc:Is")) {
            const bool except=body.startsWith("returnnot");
            const auto tag=describe(body.mid(except?9:6),series);
            if(!tag.isEmpty())r.text=except?"只有"+tag+"怪兽能"+action:tag+"怪兽不能"+action;
        }
    }
    if(!r.text.isEmpty())return;
    if(r.kind==6)r.text=extraActivate(body,series,name);
    if(!body.startsWith("return"))return;
    const auto expr=body.mid(6);
    if((r.kind==20 || r.kind==21) && r.text.isEmpty()) {
        auto result=meaning(22,callback,functions,series,text,e.get("LabelObject"));
        if(result.isEmpty())result=extraSummon(expr,functions,series,name,registration,e.get("LabelObject"));
        if(result.contains("特召") && !result.contains("额外卡组"))
            r.text=result.replace("特召",r.kind==21?"反转召唤":"召唤");
    }
    if(r.kind==22)r.text=extraSummon(expr,functions,series,name,registration,e.get("LabelObject"));
    if(r.kind==20 && full(expr,R"(notc:Is(Race|Attribute)\(([\w+|]+)\)ornotc:Is(Race|Attribute)\(([\w+|]+)\))").hasMatch())
        r.text=extraSummon(expr,functions,series,name,registration,e.get("LabelObject")).replace("特召","召唤");
    if(r.kind==20 && expr.startsWith("notc:Is")) {
        auto tag=describe(expr.mid(3),series);
        if(!tag.isEmpty())r.text="只能召唤"+tag+"怪兽";
    }
}

std::optional<quint32> description(QString s,quint32 code) {
    if(s.isEmpty())return 0;
    static const QRegularExpression pattern(R"(^aux\.Stringid\((id|\d+),(\d+)\)$)");
    auto match=pattern.match(s);
    if(!match.hasMatch() || (match.captured(1)!="id" && match.captured(1).toUInt()!=code))return {};
    const auto slot=match.captured(2).toUInt();
    if(slot>15)return {};
    return code*16+slot;
}
void expiry(R& r,const Effect& e,const QString& body,const QString& cardText) {
    if(r.attached) {
        if(e.get("Range")=="LOCATION_SZONE" && e.resets==QStringList{"RESET_EVENT+RESETS_STANDARD+RESET_PHASE+PHASE_END"}) {
            r.endsOnLeave=true;r.expiry=R::End;return;
        }
        static const QSet<QString> zones{"LOCATION_MZONE","LOCATION_PZONE","LOCATION_SZONE","LOCATION_FZONE"};
        if(zones.contains(e.get("Range")) && (e.resets.isEmpty() ||
           (e.resets.size()==1 && e.resets.first().contains("RESET_EVENT") && !e.resets.first().contains("RESET_PHASE"))))
            r.expiry=R::Field;
        return;
    }
    if(r.kind>=180 && r.kind<=183 && !e.resets.isEmpty()) {
        const QString selfEnd="RESET_PHASE+PHASE_END+RESET_SELF_TURN";
        if(e.resets==QStringList{selfEnd+",2",selfEnd+",1"} && e.get("Label")=="Duel.GetTurnCount()") {
            r.expiry=r.kind==180?R::NextDraw:r.kind==182?R::NextMain:R::NextTurnBattle;
            if(r.kind==183)r.text="跳过自己下回合的战斗阶段";
            return;
        }
        if(r.kind==180 && e.resets==QStringList{selfEnd+",2"} && cardText.contains("下次")) {
            r.expiry=R::NextDraw;return;
        }
        const QString phase=r.kind==180?"DRAW":r.kind==181?"STANDBY":"BATTLE";
        const auto prefix="RESET_PHASE+PHASE_"+phase+"+RESET_SELF_TURN";
        if(r.kind==180 && e.resets==QStringList{"RESET_PHASE+PHASE_END,5"} && cardText.contains("2次")) {
            r.expiry=R::NextDraw;r.count=2;r.text="跳过接下来 2 次抽卡阶段";return;
        }
        if(e.resets.last()==prefix || e.resets.last()==prefix+",1") {
            r.expiry=r.kind==180?R::NextDraw:r.kind==181?R::NextStandby:R::NextBattle;
            return;
        }
    }
    if(r.kind==271 && e.resets==QStringList{"RESET_PHASE+PHASE_DRAW"}) {r.expiry=R::End;return;}
    if(e.resets.isEmpty()) {
        if((r.oath || r.clientHint) && (cardText.contains("决斗中") || cardText.contains("决斗结束")) &&
           !body.contains(":Reset("))r.expiry=R::Duel;
        return;
    }
    if(e.resets.size()==2) {
        const auto start=e.resetOwner+":SetReset(RESET_PHASE+PHASE_END+RESET_SELF_TURN";
        if(body.contains("ifDuel.GetTurnPlayer()==tpthen"+start+",2)else"+start+")end") ||
           body.contains("ifDuel.GetTurnPlayer()==tpthen"+start+",2)else"+start+",1)end"))r.expiry=R::NextOwn;
        return;
    }
    const auto parts=e.resets.first().split(',');
    if(parts.size()>2)return;
    if(parts.size()==2 && parts.first()=="RESET_PHASE+PHASE_END+RESET_SELF_TURN") {
        const auto n=parts.last();
        if(body.contains("local"+n+"=(Duel.GetTurnPlayer()==tp)and2or1") ||
           body.contains("local"+n+"=1ifDuel.GetTurnPlayer()==tpthen"+n+"=2end")) {
            r.expiry=R::NextOwn;return;
        }
    }
    if(parts.size()==2)r.count=parts.last().toInt();
    if(r.count<1 || r.count>99)return;
    auto flags=QString(parts.first()).replace('|','+').split('+');
    if(flags==QStringList{"RESET_CHAIN"}) {r.expiry=R::Chain;return;}
    if(!flags.removeOne("RESET_PHASE") || !flags.removeOne("PHASE_END"))return;
    if(flags.isEmpty())r.expiry=R::End;
    else if(flags==QStringList{"RESET_SELF_TURN"})r.expiry=R::OwnEnd;
    else if(flags==QStringList{"RESET_OPPO_TURN"})r.expiry=R::OtherEnd;
}

bool directRegistration(const Effect& e,const QString& body) {
    const auto end=body.indexOf("Duel.RegisterEffect("+e.name+",tp)",e.start);
    return end>=0 && !body.mid(e.start,end-e.start).contains(QRegularExpression("if|return|else|goto"));
}

// 对少数有明确公开凭据的分支，把所需事件绑定到同一环。不能仅凭看到了发动就认定选项成立。
bool publicBranch(R& r,const Effect& e,const QString& body) {
    if(e.start<0 || r.attached)return false;
    if(!directRegistration(e,body)) {
        if(r.expiry==R::NextBattle && e.depth==1 && body.startsWith("ife:IsHasType(EFFECT_TYPE_ACTIVATE)thenlocalph=Duel.GetCurrentPhase()") &&
           !body.contains("return") && body.endsWith("Duel.RegisterEffect("+e.name+",tp)end"))return true;
        if(r.expiry!=R::NextOwn || e.resets.size()!=2)return false;
    }
    auto before=body.left(e.start);
    if(e.depth==1 && before.endsWith("ife:IsHasType(EFFECT_TYPE_ACTIVATE)then") && !before.contains("return"))return true;
    if(e.depth==0 && before.endsWith("ifnote:IsHasType(EFFECT_TYPE_ACTIVATE)thenreturnend")) {
        if(before.count("return")==1)return true;
        if(before.count("return")==2 && before.startsWith("ifDuel.GetLocationCount(tp,LOCATION_MZONE)<=0thenreturnend") &&
           before.count("Duel.SpecialSummon(")==1) {
            r.evidence=R::SpecialSuccess;return true;
        }
    }
    if(e.depth==1 && r.parameter==R::CardName && before.count("Duel.SendtoHand(")==1 &&
       before.contains("ifg:GetCount()>0thenDuel.SendtoHand(g,nil,REASON_EFFECT)Duel.ConfirmCards(1-tp,g)") &&
       (before.endsWith("Duel.ConfirmCards(1-tp,g)") || before.endsWith("localcode=g:GetFirst():GetCode()"))) {
        r.evidence=R::ConfirmedHand;return true;
    }
    if(e.depth==2 && r.parameter==R::Race && before.count("Duel.SendtoGrave(")==1 &&
       before.endsWith("Duel.SendtoGrave(g,REASON_EFFECT)~=0andg:GetFirst():IsLocation(LOCATION_GRAVE)then")) {
        r.evidence=R::GraveMove;return true;
    }
    return false;
}
// 用赋值、来源区域和处理顺序识别公开分支。这里只选择要核对的证据，不据此宣告生效。
bool eventBranch(R& r,const Effect& e,const QString& body) {
    if(e.start<0)return false;
    const auto before=body.left(e.start);
    const auto label=e.get("Label");
    const auto requiresEvent=[&](R::Evidence evidence){r.evidence=evidence;return true;};
    if(r.guard==R::SameController && e.get("Range")=="LOCATION_MZONE" &&
       before.contains("LOCATION_EXTRA") && before.contains("Duel.SpecialSummon("+e.host+",")) {
        r.needsOverlay=before.contains("Duel.Overlay("+e.host+",");
        return requiresEvent(R::ExtraCarrier);
    }
    if(r.attached)return false;
    if(r.parameter==R::CardName) {
        if(before.contains("Duel.SSet(tp,tc)~=0") && before.contains("LOCATION_DECK,0,1,1,") && label=="tc:GetCode()") {
            r.text="不能发动本效果盖放的卡及同名卡的效果";
            return requiresEvent(R::DeckSet);
        }
        if(before.contains("Duel.Equip(tp,tc,sc)") && before.contains("Duel.SpecialSummon(sc,") && label=="tc:GetCode()")
            return requiresEvent(R::Equipped);
        if(before.contains("Duel.SendtoHand(tc,nil,REASON_EFFECT)") && label=="tc:GetCode()") {
            if(before.contains("Duel.GetFirstTarget()") && before.contains("tc:IsRelateToEffect(e)")) {
                if(before.endsWith("LOCATION_GRAVE,0,1,nil,TYPE_SPELL+TYPE_TRAP)then"))return requiresEvent(R::GraveCondition);
                if(before.endsWith("Duel.SendtoHand(tc,nil,REASON_EFFECT)>0then"))return requiresEvent(R::ReturnedTarget);
            }
            if(before.contains("Duel.SpecialSummon(tc,0,tp,tp,") && before.contains("Duel.ConfirmCards(1-tp,tc)")) {
                if(before.contains("LOCATION_DECK+LOCATION_GRAVE,0,1,1,"))r.fromZones=1|16;
                else if(before.contains("LOCATION_DECK,0,1,1,"))r.fromZones=1;
                if(r.fromZones)return requiresEvent(R::AddedOrSummoned);
            }
        }
        if(before.contains("Duel.SpecialSummon(g,0,tp,tp,") && before.contains("LOCATION_HAND+LOCATION_GRAVE,0,1,1,")
           && label=="g:GetFirst():GetOriginalCodeRule()") {
            r.fromZones=2|16;
            return requiresEvent(R::SummonedName);
        }
        if(before.contains("Duel.Remove(tc,POS_FACEUP,REASON_EFFECT)") && before.contains("LOCATION_HAND,0,1,1,")
           && before.endsWith("ife:GetLabel()==1ande:IsHasType(EFFECT_TYPE_ACTIVATE)then") && label=="tc:GetOriginalCodeRule()")
            return requiresEvent(R::EmptyFieldBanish);
        if(before.contains("Duel.SendtoGrave(g,REASON_EFFECT)") && before.contains("LOCATION_DECK,0,1,1,") &&
           before.contains("g:GetFirst():IsLocation(LOCATION_GRAVE)andc:IsFaceup()") && label=="g:GetFirst():GetCode()")
            return requiresEvent(R::DeckGrave);
        if(before.contains("Duel.ConfirmCards(1-tp,g1)Duel.ConfirmCards(tp,g2)") && before.count("LOCATION_DECK,0,1,1,")==2 &&
           before.contains("localtc1=g1:GetFirst()localtc2=g2:GetFirst()") && label==(r.opponent?"tc2:GetCode()":"tc1:GetCode()"))
            return requiresEvent(R::DeckReveals);
    }
    if(r.parameter==R::Attribute) {
        if(before.contains("Duel.SpecialSummon(g,0,tp,tp,") && before.contains("LOCATION_HAND,0,1,1,") &&
           label=="g:GetFirst():GetOriginalAttribute()")return requiresEvent(R::SummonedAttribute);
        if(before.contains("local"+label+"=tc:GetAttribute()") && before.contains("Duel.GetFirstTarget()") &&
           before.endsWith("Duel.ConfirmCards(1-tp,g)"))return requiresEvent(R::TargetAttribute);
    }
    if(r.parameter==R::Race) {
        if(before.contains("Duel.GetTargetsRelateToChain():Filter(Card.IsFaceup,nil)") &&
           before.contains(label+"="+label+"|tc:GetRace()"))return requiresEvent(R::TargetRaces);
        if(before.contains("Duel.SpecialSummonStep(tc,0,tp,1-tp,") && before.contains("Duel.SpecialSummonStep(sc,0,tp,tp,") &&
           before.contains("LOCATION_DECK,0,nil,") && before.contains("localsc=g:Select(tp,1,1,nil)") && label=="sc:GetOriginalRace()")return requiresEvent(R::SecondSummonRace);
        // 唯一早退是对象校验，检索分支结束后才注册。允许分支内回跳重选。
        static const QRegularExpression guard(R"(local(\w+)=Duel\.GetFirstTarget\(\)ifnot\1:IsRelateToEffect\(e\)ornot\1:IsFaceup\(\)ornot\1:IsType\(TYPE_MONSTER\)thenreturnend)");
        const auto target=guard.match(before);
        if(target.hasMatch() && before.count("return")==1 && e.depth==1 && e.outerStart>=0 &&
           before.mid(e.outerStart)=="ife:IsHasType(EFFECT_TYPE_ACTIVATE)then" &&
           e.get("Target").endsWith("("+target.captured(1)+":GetOriginalRace())") && directRegistration(e,body)) {
            static const QRegularExpression jump(R"(goto(\w+?)end)");
            const auto back=jump.match(before);
            if(!before.contains("goto") || (before.count("goto")==1 && back.hasMatch() &&
               before.left(back.capturedStart()).contains("::"+back.captured(1)+"::")))
                return requiresEvent(R::FaceUpMonsterRace);
        }
        if(before.contains("Duel.GetFirstTarget()") && before.contains("Duel.ConfirmCards(1-tp,g)") &&
           e.get("Target").endsWith("(tc:GetOriginalRace())"))return requiresEvent(R::TargetOriginalRace);
    }
    if(r.parameter==R::Link && before.contains(QRegularExpression(R"(for\w+=1,)"+label+"do")) &&
       before.contains("Duel.SpecialSummonComplete()")) {
        static const QRegularExpression linkSource(R"(local(\w+)=Duel\.GetFirstTarget\(\)local(\w+)=\1:GetLink\(\))");
        const auto binding=linkSource.match(before);
        const auto target=binding.captured(1);
        if(!binding.hasMatch() || binding.captured(2)!=label || !before.contains("Duel.Release("+target+",REASON_EFFECT)"))return false;
        r.createdToken=before.section("Duel.CreateToken(tp,",1,1).section(')',0,0).toUInt();
        // 解放失败会绕过整个分支，只有解放成功后才可能因空位等条件提前结束。
        if(!r.createdToken)return false;
        const auto guard="if"+target+":IsRelateToEffect(e)andnot"+target+
                         ":IsImmuneToEffect(e)andDuel.Release("+target+",REASON_EFFECT)>0then";
        if(!e.depth && binding.capturedStart()==0 && binding.capturedEnd()==e.outerStart && directRegistration(e,body) &&
           before.mid(e.outerStart).startsWith(guard) &&
           before.endsWith("Duel.SpecialSummonComplete()end") && !before.contains("else") && !before.contains("goto"))
            return requiresEvent(R::ConditionalRelease);
        return requiresEvent(R::ReleasedLink);
    }
    if(e.depth==1 && before.contains("ifop==1then") && !before.section("ifop==1then",1).contains("elseif")) {
        const auto match=QRegularExpression(R"(op=Duel\.SelectOption\(tp,(aux\.Stringid\(\w+,\d+\)),aux\.Stringid\(\w+,\d+\)\)\+1)").match(before);
        if(match.hasMatch() && before.contains("op=Duel.SelectOption(tp,"+match.captured(1)+")+1")) {
            r.option=description(match.captured(1),r.code).value_or(0);
            return r.option && requiresEvent(R::SelectedOption);
        }
    }
    return false;
}

// 连锁外只接受确定的成功事件与召唤手续。连续效果本身没有 MSG_CHAINING。
// 只在同一环有唯一可核实的公开结果时跨过提前退出或选择分支。
bool observedBranch(R& r,const Effect& e,const QString& body) {
    if(e.start<0)return false;
    const auto before=body.left(e.start);
    if(r.attached) {
        if(e.get("Range")!="LOCATION_MZONE" || r.expiry!=R::Field || e.fn.endsWith(".initial_effect"))return false;
        if(e.get("AbsoluteRange")!="tp,1,0" && r.guard!=R::SameController)return false;
        if(r.guard==R::SameController && before.contains("Duel.GetControl("+e.host+",tp)")) {
            r.evidence=R::ControlTaken;return true;
        }
        const auto summon=before.contains("Duel.SpecialSummon("+e.host+",") || before.contains("Duel.SpecialSummonStep("+e.host+",");
        if(summon && e.host=="c" && before.contains("localc=e:GetHandler()"))r.evidence=R::CarrierSummons;
        else if(summon && before.contains("local"+e.host+"=Duel.CreateToken(tp,"))r.evidence=R::TokenCarrier;
        else if(summon && body.contains("Duel.SpecialSummonStep(") && before.contains("Duel.GetFirstTarget()") &&
                body.count("Duel.SpecialSummonComplete()")==2) {
            r.fromZones=16;r.evidence=R::AnyCarrier;
        } else if(summon && body.count("Duel.SpecialSummon(")+body.count("Duel.SpecialSummonStep(")==1)r.evidence=R::AnyCarrier;
        else return false;
        return true;
    }
    if(r.evidence==R::WhileNamedCard && e.depth==1 && directRegistration(e,body))return true;
    if(r.expiry==R::NextOwn && e.resets.size()==2) {
        if(!e.depth && !before.contains("return"))return true;
        if(r.parameter==R::CardName && before.count("Duel.SendtoHand(")==1 && before.endsWith(":IsLocation(LOCATION_HAND)then")) {
            r.evidence=R::PublicHand;return true;
        }
        if(e.depth==1 && before.endsWith("ife:IsHasType(EFFECT_TYPE_ACTIVATE)then") && before.contains("aux.NecroValleyNegateCheck(")) {
            r.evidence=R::HandOrSpecial;return true;
        }
        if(e.depth==1 && before.endsWith("ife:IsHasType(EFFECT_TYPE_ACTIVATE)then") && before.contains("Duel.SpecialSummonComplete()")) {
            r.evidence=R::SpecialSuccess;return true;
        }
    }
    if(r.expiry>=R::NextBattle && e.resets.size()==2 && body.contains("Duel.RegisterEffect("+e.name+",tp)")) {
        if(!e.depth && !before.contains("return"))return true;
        if(before.startsWith("localop=e:GetLabel()") && e.depth==1) {
            r.evidence=R::AnnouncedChoice;
            r.option=r.code*16+(r.kind==180?0:r.kind==182?1:2);
            return true;
        }
        if(before.count("Duel.SendtoHand(")==1 && before.endsWith("Duel.ConfirmCards(1-tp,g)")) {
            r.evidence=R::AnyHand;return true;
        }
    }
    if(!directRegistration(e,body))return false;
    if(e.depth==1 && before.contains("Duel.MoveToField(sc,tp,tp,LOCATION_PZONE,POS_FACEUP,true)") &&
       before.contains("Duel.SelectYesNo(")) {r.evidence=R::DeckPlacement;return true;}
    if(e.depth==1 && before.endsWith("ife:IsHasType(EFFECT_TYPE_ACTIVATE)then") &&
       r.parameter==R::Race && before.contains("Duel.Equip(tp,ec,tc)") && before.contains("if#g<2thenreturnend") &&
       e.get("Label")=="tc:GetOriginalRace()") {r.evidence=R::EquippedRace;return true;}
    if(!e.depth && before.contains("Duel.SpecialSummon(tc,") && before.contains("Duel.Equip(tp,tc,ec)")) {
        r.evidence=R::EquippedOrSummoned;return true;
    }
    if(!e.depth && before.count("Duel.SpecialSummonComplete()")==1 &&
       (before.contains("ifog:FilterCount(Card.IsLocation,nil,LOCATION_MZONE)<2thenreturnend") ||
        before.endsWith("ifnote:IsHasType(EFFECT_TYPE_ACTIVATE)thenreturnend"))) {
        r.evidence=R::SummonedPair;return true;
    }
    if(!e.depth && before.contains("Duel.Remove(tc,POS_FACEUP,REASON_EFFECT)returnend") &&
       before.contains("Duel.SendtoGrave(sg1,REASON_EFFECT)") && before.contains("Duel.Remove(sg1,POS_FACEUP,REASON_EFFECT)")) {
        r.evidence=R::FromDeckPair;return true;
    }
    if(e.depth==1 && e.get("Label")=="table.unpack(code_table)" && before.contains("Duel.ConfirmCards(1-tp,tg)") &&
       before.contains("Duel.SendtoHand(g,nil,REASON_EFFECT)") && before.contains("table.insert(code_table,codes[i])")) {
        r.evidence=R::GroupToHand;return true;
    }
    if((r.kind==330 || r.kind==22) && e.depth==1 && before.contains("localsp=Duel.GetActivityCount(tp,ACTIVITY_SPSUMMON)") &&
       before.contains("ifsp==0then") && body.contains(":SetCode(EFFECT_SPSUMMON_COUNT_LIMIT)") &&
       body.contains("elselocal"+e.name+"=Effect.CreateEffect(") && body.contains(":SetCode(EFFECT_CANNOT_SPECIAL_SUMMON)")) {
        // 两支的合计上限相同，不假设本回合已经特召了几次。
        r.text="本回合合计最多特殊召唤 1 次";return true;
    }
    if(r.kind==6 && r.text.startsWith("发动后，本回合合计") && e.depth==1 &&
       before.mid(e.outerStart).startsWith("ife:IsHasType(EFFECT_TYPE_ACTIVATE)then") && !before.contains("return"))return true;
    if(e.depth==1 && before.endsWith("ife:IsHasType(EFFECT_TYPE_ACTIVATE)thenlocalct=(Duel.GetTurnPlayer()==tp)and2or1")
        && !before.contains("return"))return true;
    if(!e.depth && before.endsWith("ifnote:IsHasType(EFFECT_TYPE_ACTIVATE)thenreturnend") &&
       before.contains("ifchk==0then") && !before.section("ifchk==0then",0,0).contains("return") &&
       before.section("endlocal",-1).count("return")==1)return true;
    if(r.parameter==R::MarkedMonster && r.kind!=6)return r.evidence!=R::Direct;
    if(e.depth==1 && r.parameter==R::Race && before.startsWith("localtc=Duel.GetFirstTarget()") &&
       e.get("Label")=="tc:GetOriginalRace()" && before.endsWith("ife:IsHasType(EFFECT_TYPE_ACTIVATE)then") &&
       !before.contains("return")) {r.evidence=R::TargetOriginalRace;return true;}
    if(e.depth==1 && before.mid(e.outerStart).startsWith("ife:IsHasType(EFFECT_TYPE_ACTIVATE)then") &&
       !before.contains("return") && before.endsWith("Duel.RegisterEffect(e1,tp)end"))return true;
    if(r.kind==185 && before.contains("Duel.SkipPhase(tp,PHASE_BATTLE,") && before.count("Duel.SendtoHand(")==1) {
        r.evidence=R::AnyHand;return true;
    }
    if(e.depth==1 && !before.contains("return")) {
        auto environment=QRegularExpression(R"(ifnotDuel.IsEnvironment\((\d+),PLAYER_ALL,LOCATION_FZONE\)then$)").match(before);
        if(environment.hasMatch()) {
            r.evidence=R::MissingField;r.relatedCode=environment.captured(1).toUInt();return true;
        }
    }
    if(!e.depth && before.startsWith("localc=e:GetHandler()ifnotc:IsRelateToEffect(e)thenreturnend") &&
       before.count("return")==1) {r.evidence=R::SourcePresent;return true;}
    if(!e.depth && before.contains("ifnote:IsHasType(EFFECT_TYPE_ACTIVATE)thenreturnend") && before.count("return")==1)return true;
    if(before.startsWith("localct=Duel.Draw(tp,") && before.contains("ifct==0thenreturnend") && !e.depth) {
        r.evidence=R::PublicDraw;return true;
    }
    if(e.depth==1 && before.contains("Duel.SpecialSummon(") && (before.endsWith("==0thenreturnendc:SetCardTarget(tc)") ||
       before.contains("elseifop==2then"))) {
        r.evidence=R::SpecialSuccess;return true;
    }
    if(r.parameter==R::CardName) {
        if(before.count("Duel.SendtoHand(")==1 && (before.contains(":IsLocation(LOCATION_HAND)") ||
           before.contains("Duel.ConfirmCards(1-tp,")) && !before.contains("Duel.SelectOption(")) {
            r.evidence=R::PublicHand;return true;
        }
        if(before.count("Duel.SendtoGrave(")==1 && before.contains(":IsLocation(LOCATION_GRAVE)") &&
           !before.contains("andnottc:IsSetCard(")) {
            r.evidence=R::PublicGrave;return true;
        }
        if(before.contains("localres=sc:IsLocation(LOCATION_DECK)") && before.contains("Duel.Equip(tp,sc,tc)") &&
           before.endsWith("ifresthen")) {r.evidence=R::DeckEquip;return true;}
        return false;
    }
    if(r.parameter!=R::Fixed || before.contains("Duel.SelectOption(") || before.contains("ifokthen"))return false;
    if(e.depth>0 && !(e.depth==1 && before.endsWith("ife:IsHasType(EFFECT_TYPE_ACTIVATE)then"))) {
        if(before.endsWith("Duel.ConfirmCards(1-tp,sg)") && before.count("Duel.SendtoHand(")==1) {
            r.evidence=R::AnyHand;return true;
        }
        return false;
    }
    if(before.count("Duel.SpecialSummon(")==1 && !before.section("Duel.SpecialSummon(",1).contains("return")) {
        r.evidence=R::SpecialSuccess;return true;
    }
    if(before.count("Duel.SSet(")==1 && !before.section("Duel.SSet(",1).contains("return")) {
        r.evidence=R::PublicSet;return true;
    }
    if(before.count("Duel.SendtoHand(")==1 && !before.section("Duel.SendtoHand(",1).contains("return")) {
        r.evidence=R::AnyHand;return true;
    }
    if(before.count("Duel.Draw(")==1 && !before.section("Duel.Draw(",1).contains("return")) {
        r.evidence=R::PublicDraw;return true;
    }
    return false;
}

bool summonTrigger(R& r,const Effect& e,const QList<Effect>& effects,const Map& functions) {
    const auto body=functions.value(e.fn);
    for(const auto& origin:effects) {
        if(origin.get("Operation")!=e.fn)continue;
        const auto event=origin.get("Code"),condition=functions.value(origin.get("Condition"));
        if(event=="EVENT_SUMMON_SUCCESS" && origin.host=="Duel" && functions.value(origin.fn).contains("Duel.Summon(tp,")) {
            if(r.parameter==R::Race && e.get("Label").endsWith(":GetOriginalRace()") && body.contains("eg:GetFirst()"))
                r.evidence=R::FollowNormal;
            else if(r.guard==R::ChainCounter && body.contains(":GetMaterial()") &&
                    functions.value(body.section(":IsExists(",1,1).section(',',0,0))=="returnc:IsPreviousControler(1-tp)")
                r.evidence=R::OpponentTribute;
            else continue;
            return true;
        }
        if(!origin.fn.endsWith(".initial_effect") || origin.host!="c" || !e.straight)continue;
        if(event=="EVENT_SPSUMMON_SUCCESS" && origin.get("Type").contains("EFFECT_TYPE_CONTINUOUS")) {
            if(origin.get("Type").contains("EFFECT_TYPE_SINGLE") && !r.attached) {
                if(condition=="returne:GetHandler():IsSummonType(SUMMON_TYPE_LINK)" ||
                   condition=="returnbit.band(e:GetHandler():GetSummonType(),SUMMON_TYPE_LINK)==SUMMON_TYPE_LINK")r.evidence=R::LinkSummon;
                if(condition=="returne:GetHandler():IsSummonType(SUMMON_TYPE_XYZ)")r.evidence=R::XyzSummon;
                if(!origin.setters.contains("Condition"))r.evidence=R::AnySpecial;
                const auto alt=QRegularExpression(R"(aux\.AddXyzProcedure\(c,nil,\d+,2,[\w.]+,aux\.Stringid\(id,\d+\),2,([\w.]+)\))").match(functions.value(origin.fn));
                if(condition=="returne:GetHandler():GetFlagEffect(id)>0" &&
                   functions.value(alt.captured(1)).contains("e:GetHandler():RegisterFlagEffect(id,"))
                    r.evidence=R::OneMaterialXyz;
                if(condition=="returne:GetHandler():IsSummonType(SUMMON_TYPE_SYNCHRO)")r.evidence=R::SynchroSummon;
            } else if(r.endsOnLeave && origin.get("Range")=="LOCATION_SZONE" &&
                      condition.endsWith(",1,nil,tp)") && functions.value(condition.section("eg:IsExists(",1,1).section(',',0,0))==
                      "returnc:IsSummonType(SUMMON_TYPE_LINK)andc:IsSummonPlayer(tp)") {
                // 只有另一侧也有对称的过滤和注册时才可同时追踪双方。
                for(const auto& other:effects) {
                    if(other.fn!=origin.fn || other.get("Code")!=event ||
                       functions.value(other.get("Condition"))!=QString(condition).replace(",nil,tp)",",nil,1-tp)"))continue;
                    if(functions.value(other.get("Operation"))==QString(body).replace(":SetTargetRange(1,0)",":SetTargetRange(0,1)"))
                        r.evidence=R::FieldLink;
                }
            }
        } else if(event=="EFFECT_SPSUMMON_COST" || (event=="EFFECT_SPSUMMON_PROC" && origin.get("Range")=="LOCATION_HAND")) {
            for(const auto& proc:effects)
                if(proc.fn==origin.fn && proc.get("Range")=="LOCATION_HAND" && proc.get("Code")=="EFFECT_SPSUMMON_PROC" &&
                   (proc.get("TargetRange").isEmpty() || proc.get("TargetRange")=="POS_FACEUP,1"))
                    r.evidence=proc.get("TargetRange").isEmpty()?R::HandProcedure:R::OpposingProcedure;
        }
        else if(event=="EFFECT_SPSUMMON_PROC" && origin.get("Range")=="LOCATION_EXTRA" &&
                origin.get("TargetRange")=="POS_FACEUP,1" && body.contains("Duel.SendtoGrave(g,REASON_SPSUMMON)") &&
                r.parameter==R::Specials && r.allowance==2) {
            auto size=QRegularExpression(R"(:CheckSubGroup\([\w.]+,(\d+),\1,tp,c\))").match(condition);
            r.materialCount=size.captured(1).toInt();
            if(r.materialCount>0)r.evidence=R::ExtraProcedure;
        }
        if(r.evidence!=R::Direct) {r.trigger=R::SummonSuccess;return true;}
    }
    return false;
}

int originZone(const Effect& origin) {
    static const QHash<QString,int> zones{{"LOCATION_HAND",2},{"LOCATION_MZONE",4},{"LOCATION_SZONE",8},
        {"LOCATION_GRAVE",16},{"LOCATION_REMOVED",32},{"LOCATION_EXTRA",64},{"LOCATION_PZONE",8},{"LOCATION_FZONE",8}};
    if(origin.get("Type").contains("ACTIVATE"))return 8;
    int mask=0;
    for(const auto& zone:QString(origin.get("Range")).replace('|','+').split('+'))mask|=zones.value(zone);
    if(mask)return mask;
    const auto event=origin.get("Code");
    if(event=="EVENT_TO_GRAVE")return 16;
    if(event=="EVENT_REMOVE")return 32;
    if(event=="EVENT_RELEASE" || event=="EVENT_BE_MATERIAL" || event=="EVENT_DESTROYED")return 16|32|64;
    if(event=="EVENT_BE_BATTLE_TARGET")return 4;
    if(event.endsWith("SUMMON_SUCCESS") && origin.get("Type").contains("SINGLE"))return 4;
    return 0xff;
}

void trigger(R& r,const Effect& e,const QList<Effect>& effects,const Map& functions,const QList<QString>& callers) {
    if(r.guard==R::Unsupported || r.clientHint || r.expiry==R::Unknown)return;
    const auto body=functions.value(e.fn);
    // 只在公开选项与脚本保存的分支编号一致时采用第二个选项。
    if(r.expiry==R::NextOwn && e.depth==1 && body.mid(e.outerStart).startsWith("ife:GetLabel()==0then") &&
       body.left(e.start).contains("else") && !body.left(e.start).contains("return") &&
       body.endsWith("Duel.RegisterEffect("+e.name+",tp)end")) {
        for(const auto& origin:effects) {
            if(origin.get("Operation")!=e.fn || !origin.fn.endsWith(".initial_effect"))continue;
            const auto target=functions.value(origin.get("Target"));
            const auto pick=QRegularExpression(R"(op=Duel\.SelectOption\(tp,aux\.Stringid\(\w+,\d+\),(aux\.Stringid\(\w+,\d+\))\))").match(target);
            auto second=description(pick.captured(1),r.code);
            if(second && *second && target.contains("op=Duel.SelectOption(tp,"+pick.captured(1)+")+1ende:SetLabel(op)")) {
                r.evidence=R::AnnouncedChoice;r.option=*second;
            }
        }
    }
    if(e.depth==1 && body.left(e.start).endsWith("ife:GetLabel()==1then") && directRegistration(e,body)) {
        for(const auto& origin:effects) {
            if(origin.get("Operation")!=e.fn || !origin.fn.endsWith(".initial_effect"))continue;
            const auto target=functions.value(origin.get("Target"));
            auto check=QRegularExpression(R"(ifnotDuel.IsExistingMatchingCard\(([\w.]+),tp,LOCATION_ONFIELD,0,1,nil\)thene:SetLabel\(1\)end$)").match(target);
            const auto predicate=full(functions.value(check.captured(1)),R"(returnc:IsFaceup\(\)andc:IsCode\((\d+)\))");
            if(predicate.hasMatch() && target.contains("e:SetLabel(0)")) {
                r.evidence=R::AbsentOnActivation;r.relatedCode=predicate.captured(1).toUInt();
            }
        }
    }
    const bool follow=r.evidence==R::Direct && summonTrigger(r,e,effects,functions);
    if(r.trigger==R::SummonSuccess)return;
    if(r.guard==R::SelfSummoned && e.fn.endsWith(".initial_effect") && e.host=="c")r.evidence=R::SelfCarrier;
    else if(!follow && r.guard!=R::ChainCounter && r.evidence!=R::AbsentOnActivation &&
            r.evidence!=R::AnnouncedChoice && !r.tokenCode && (r.attached || !e.straight) &&
            !eventBranch(r,e,body) && !publicBranch(r,e,body) && !observedBranch(r,e,body))return;
    if(r.guard==R::ChainCounter && !follow &&
       (e.depth || !body.contains("ifnote:IsHasType(EFFECT_TYPE_ACTIVATE)thenreturnend") || body.count("return")!=1))return;
    QHash<quint32,QSet<QString>> uses,ignitions,matched;
    QHash<quint32,QHash<QString,int>> zones,activation;
    QList<quint32> matches;
    for(const auto& origin:effects) {
        const auto type=origin.get("Type"),operation=origin.get("Operation");
        const auto desc=description(origin.get("Description"),r.code);
        if(!desc)continue;
        if(!origin.fn.endsWith(".initial_effect") || origin.host!="c") {
            if(*desc && operation==e.fn && origin.host!="Duel" && type.contains("TRIGGER_") &&
               origin.get("Code")=="EVENT_SPSUMMON_SUCCESS" && functions.value(origin.fn).contains(":RegisterEffect("+origin.name+",true)")) {
                r.trigger=R::Operation;r.description=*desc;r.granted=true;return;
            }
            if(*desc && operation==e.fn && origin.host!="Duel" && type=="EFFECT_TYPE_IGNITION" &&
               origin.get("Range")=="LOCATION_MZONE" && e.get("Label")=="c:GetFieldID()" &&
               functions.value(origin.get("Cost")).contains("Duel.PayLPCost(tp,math.floor(Duel.GetLP(tp)/2))")) {
                const auto hint=functions.value(origin.fn).section("EFFECT_FLAG_CLIENT_HINT,1,0,",1,1).section("))",0,0)+")";
                r.requiredHint=description(hint,r.code).value_or(0);
                if(r.requiredHint) {
                    r.trigger=R::Operation;r.description=*desc;r.evidence=R::Granted;
                    r.text="只能发动获得本效果的那只怪兽的效果";
                    return;
                }
            }
            continue;
        }
        if(!type.contains("ACTIVATE") && !type.contains("IGNITION") && !type.contains("QUICK_") && !type.contains("TRIGGER_") && !type.contains("TYPE_FLIP"))continue;
        const auto callbacks=origin.get("Cost")+"|"+origin.get("Target")+"|"+operation;
        uses[*desc].insert(callbacks);
        zones[*desc][callbacks]|=originZone(origin);
        activation[*desc][callbacks]|=type.contains("ACTIVATE")?1:2;
        if(type=="EFFECT_TYPE_IGNITION")ignitions[*desc].insert(callbacks);
        bool cost=origin.get("Cost")==e.fn || origin.get("Target")==e.fn || callers.contains(origin.get("Cost"));
        if(follow) {
            bool found=false;
            for(const auto& handler:effects)
                if(handler.fn==operation && handler.get("Operation")==e.fn && handler.get("Code")=="EVENT_SUMMON_SUCCESS")found=true;
            if(!found)continue;
        } else if(r.evidence==R::SelfCarrier) {
            if(type!="EFFECT_TYPE_ACTIVATE" || !functions.value(operation).contains("Duel.SpecialSummon(c,SUMMON_VALUE_SELF,tp,tp,"))continue;
        } else if(!cost && operation!=e.fn && !callers.contains(operation))continue;
        if(body.contains("e:IsHasType(EFFECT_TYPE_ACTIVATE)") && type!="EFFECT_TYPE_ACTIVATE")continue;
        if(r.evidence==R::EmptyFieldBanish && !functions.value(origin.get("Target")).contains(
           "ifDuel.GetFieldGroupCount(tp,0,LOCATION_ONFIELD)==0thene:SetLabel(1)elsee:SetLabel(0)end"))continue;
        if(type=="EFFECT_TYPE_IGNITION" && origin.get("Range")=="LOCATION_PZONE" && cost)r.evidence=R::PendulumIgnition;
        if(type=="EFFECT_TYPE_IGNITION" && origin.get("Range")=="LOCATION_FZONE" &&
           functions.value(origin.get("Cost")).contains("Duel.DiscardHand(") && body.contains("CHAININFO_TARGET_PARAM"))
            r.evidence=R::FieldDeclaration;
        const auto timing=cost?R::Cost:R::Operation;
        if(r.trigger!=R::None && r.trigger!=timing) {r.trigger=R::None;return;}
        r.trigger=timing;
        if(origin.get("Granted")=="1")r.granted=true;
        matched[*desc].insert(callbacks);
        if(!matches.contains(*desc))matches.append(*desc);
    }
    // 共用费用可以对应多个描述。冲突编号不借用其他编号的生效状态。
    const bool zoneIgnition=r.evidence==R::PendulumIgnition || r.evidence==R::FieldDeclaration;
    matches.removeIf([&](quint32 id){
        const auto all=(zoneIgnition?ignitions:uses).value(id);
        if(all==matched.value(id))return false;
        if(zoneIgnition || matches.size()!=1)return true;
        int here=0,other=0,ours=0,theirs=0;
        for(const auto& callback:all) {
            const bool match=matched[id].contains(callback);
            (match?here:other)|=zones[id].value(callback);
            (match?ours:theirs)|=activation[id].value(callback);
        }
        if(here==8 && !(ours&theirs)) {
            r.originZones=8;r.checkActivation=true;r.activationOnly=ours==1;
            return false;
        }
        if(!(here&other)) {r.originZones=here;return false;}
        if(r.evidence==R::Direct && body.count("Duel.SendtoHand(")==1) {
            for(const auto& callback:all)
                if(!matched[id].contains(callback) && functions.value(callback.section('|',-1)).contains("Duel.SendtoHand("))return true;
            r.evidence=R::AnyHand;r.originZones=here;return false;
        }
        if(r.evidence==R::CarrierSummons ||
           (r.evidence==R::Direct && r.trigger==R::Operation && body.count("Duel.SpecialSummon(")==1)) {
            for(const auto& callback:all)
                if(!matched[id].contains(callback) && functions.value(callback.section('|',-1)).contains("Duel.SpecialSummon"))return true;
            if(r.evidence==R::Direct)r.evidence=R::SpecialSuccess;
            r.originZones=here;return false;
        }
        r.originZones=here&~other;
        return !r.originZones;
    });
    if(matches.isEmpty())r.trigger=R::None;
    else {r.description=matches.takeFirst();r.otherDescriptions=matches;}
}
}

QString restrictionText(const Restriction& r,const RestrictionValues& v,const RestrictionName& name) {
    QString value;
    switch(r.parameter) {
    case R::Fixed:return r.text;
    case R::CardName:case R::Declaration:value=named(v.label,name);break;
    case R::Race:case R::DeclaredRace:case R::Attribute:value=flags(v.label,r.parameter!=R::Attribute);break;
    case R::Link:if(v.label>=1 && v.label<=8)value=QString::number(v.label);break;
    case R::MarkedMonster:
        if(v.checkedMark && !v.markedCode)return r.kind==73?"不能直接攻击":r.kind==85?"不能攻击":
            r.kind==86?"不能宣言攻击":"不能发动怪兽效果";
        value=named(v.markedCode,name);break;
    case R::Activations:
        if(v.activations<0)return r.text;
        if(!r.activationException.isEmpty())return v.activations?"本回合只能发动"+r.activationException:
            "除"+r.activationException+"外，本回合还可发动 1 次效果";
        return v.activations?"不能再发动卡的效果":"本回合还可发动 1 次卡的效果";
    case R::Summons:case R::Specials: {
        const auto both=r.parameter==R::Summons;
        if(v.specials<0 || (both && v.summons<0) || v.label>510)return r.text;
        const auto left=int(v.label)+r.allowance-v.specials-(both?v.summons:0);
        if(left>1)return r.text;
        if(both)return left>0?"召唤、特殊召唤合计还可进行 1 次":"不能再召唤、特殊召唤";
        return left>0?"还可特殊召唤 1 次":"不能再特殊召唤";
    }
    }
    return value.isEmpty()?r.text:r.format.arg(value);
}

QList<Restriction> parseRestrictions(quint32 code,QString script,const QString& cardText,const Series& series,const RestrictionName& name) {
    QList<R> result;
    if(!code || script.size()>256*1024)return result;
    if(!script.contains("EFFECT_CANNOT_") && !script.contains("EFFECT_SKIP_") &&
       !script.contains("EFFECT_DRAW_COUNT") && !script.contains("EFFECT_LIMIT_SPECIAL_SUMMON_POSITION") && !script.contains("EFFECT_SPSUMMON_COUNT_LIMIT") &&
       !script.contains("EnableMulcharmyGlobalCheck(") && !script.contains("SpSummonEffect(") && !script.contains("RegisterSynchroMaterialRequire("))return result;
    static const QRegularExpression literal(R"lua(\[=*\[|--[^\n]*|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')lua");
    // 忽略行注释与字符串里的伪代码。长括号可能吞掉整个函数，宁可不推断。
    QString source;
    qsizetype pos=0;
    auto iter=literal.globalMatch(script);
    while(iter.hasNext()) {
        auto m=iter.next();
        if(m.captured().startsWith('[') || m.captured().startsWith("--[[") || m.captured().startsWith("--[="))return {};
        source+=script.mid(pos,m.capturedStart()-pos);
        if(!m.captured().startsWith("--"))source+="?";
        pos=m.capturedEnd();
    }
    source+=script.mid(pos);
    static const QRegularExpression definition(R"(^function\s+(\w+\.\w+)\s*\([^)]*\)\s*$)");
    static const QRegularExpression create(R"(^(?:local)?(\w+)=Effect\.CreateEffect\(.+\)$)");
    static const QRegularExpression clone(R"(^(?:local)?(\w+)=(\w+):Clone\(\)$)");
    static const QRegularExpression setter(R"(^(\w+):Set(\w+)\((.*)\)$)");
    static const QRegularExpression reg(R"(^(Duel\.|\w+:)RegisterEffect\((\w+)(?:,(\w+))?\)$)");
    static const QRegularExpression branch(R"(\b(if|do|function|repeat|end|until|return|goto)\b)");
    QHash<QString,Effect> vars;
    QList<Effect> effects;
    Map functions;
    QString fn;
    int depth=0,outerStart=-1;
    bool early=false,checking=false;
    // 只跨越必经的委托调用。选项、循环或提前退出之后的调用不计入。
    QMultiHash<QString,QString> calls;
    for(auto line:source.split('\n')) {
        line=line.trimmed();
        if(line.isEmpty())continue;
        auto def=definition.match(line);
        if(def.hasMatch()) {
            fn=def.captured(1);
            if(functions.contains(fn))return {};
            functions.insert(fn,{});vars.clear();depth=0;outerStart=-1;early=false;checking=false;
            continue;
        }
        if(fn.isEmpty())continue;
        auto s=compact(line);
        if(!depth && s=="end") {fn.clear();continue;}
        s.replace(":GetFirst():RegisterEffect(",":RegisterEffect(");
        if(!depth && (!early || functions[fn].count("return")==functions[fn].count(s+"return"))) {
            static const QRegularExpression delegate(R"(^(\w+\.\w+)\(e,tp(?:,eg,ep,ev,re,r,rp(?:,1)?)?\)$)");
            auto call=delegate.match(s);
            if(call.hasMatch())calls.insert(call.captured(1),fn);
        }
        functions[fn]+=s;
        // 单行匿名谓词的 return 属于内层函数，不会中断外层注册。
        static const QRegularExpression predicate(R"(^\w+:Set(?:Target|Value)\(function\([^)]*\)return[^;]+end\)$)");
        auto control=branch.globalMatch(predicate.match(s).hasMatch()?QString{}:line);
        while(control.hasNext()) {
            const auto word=control.next().captured(1);
            if(word=="return" || word=="goto") {
                if(!checking || word=="goto")early=true;
            } else if(word=="end" || word=="until") {
                --depth;
                if(!depth)checking=false;
            }
            else {
                // 记录最近的最外层分支。分支内的 return 只会截断走进该分支的路径。
                if(!depth) {
                    outerStart=int(functions[fn].size()-s.size());
                    checking=word=="if" && s.startsWith("ifchk==0then");
                }
                ++depth;
            }
        }
        auto m=create.match(s);
        if(m.hasMatch()) {
            Effect e;e.name=m.captured(1);e.fn=fn;e.straight=!depth && !early;
            e.start=int(functions[fn].size()-s.size());e.depth=depth;e.outerStart=outerStart;
            vars.insert(e.name,e);continue;
        }
        m=clone.match(s);
        if(m.hasMatch() && vars.contains(m.captured(2))) {
            auto e=vars.value(m.captured(2));e.name=m.captured(1);
            e.straight=e.straight && !depth && !early;
            vars.insert(e.name,e);continue;
        }
        m=setter.match(s);
        if(m.hasMatch() && vars.contains(m.captured(1))) {
            auto& e=vars[m.captured(1)];
            const auto key=m.captured(2);
            if(depth)e.straight=false;
            if(key=="Reset") {e.resets.append(m.captured(3));e.resetOwner=e.name;}
            else e.setters.insert(key,m.captured(3));
            continue;
        }
        // 多行或匿名谓词不能按“没有过滤条件”处理。
        if(s.contains(":Set") && vars.contains(s.section(':',0,0))) {
            vars.remove(s.section(':',0,0));continue;
        }
        if(s.startsWith("Duel.RegisterEffect(") && s.endsWith(",c:GetControler())") &&
           functions[fn].contains("Duel.Release(g,REASON_SPSUMMON)"))s.replace(",c:GetControler())",",tp)");
        m=reg.match(s);
        if(!m.hasMatch() || !vars.contains(m.captured(2)))continue;
        auto e=vars.value(m.captured(2));
        e.host=m.captured(1).chopped(1);
        if(e.get("Type").contains("EFFECT_TYPE_GRANT") && vars.contains(e.get("LabelObject"))) {
            auto granted=vars.value(e.get("LabelObject"));
            granted.host="c";granted.setters.insert("Granted","1");effects.append(granted);
        }
        if(e.host=="Duel" && m.captured(3)!="tp") {
            const auto& body=functions[fn];
            const bool controller=m.captured(3)=="effp" && body.contains("localeffp=e:GetHandler():GetControler()");
            const bool targeted=m.captured(3)=="p" && body.startsWith("localp=Duel.GetChainInfo(0,CHAININFO_TARGET_PLAYER)") &&
                std::any_of(effects.cbegin(),effects.cend(),[&](const auto& origin){
                    return origin.get("Operation")==fn && functions.value(origin.get("Target")).contains("Duel.SetTargetPlayer(tp)");
                });
            if(!controller && !targeted)continue;
        }
        e.straight=e.straight && !depth && !early;
        effects.append(e);
    }
    for(const auto& e:effects) {
        const auto prop=e.get("Property");
        const bool opponent=e.get("TargetRange")=="0,1" && e.host=="Duel";
        R r;
        r.kind=kinds.value(e.get("Code"));
        r.bothPlayers=e.get("TargetRange")=="1,1" && prop.contains("EFFECT_FLAG_PLAYER_TARGET");
        const bool attackers=(r.kind==85 || r.kind==86 || r.kind==73) && e.get("TargetRange")=="LOCATION_MZONE,0";
        if(e.get("Type")!="EFFECT_TYPE_FIELD" || (!attackers && (!prop.contains("EFFECT_FLAG_PLAYER_TARGET") ||
           (!r.bothPlayers && !opponent && e.get("TargetRange")!="1,0" && e.get("AbsoluteRange")!="tp,1,0"))))continue;
        if(!r.kind || (r.kind==271 && e.get("Value")!="0"))continue;
        r.code=code;r.opponent=opponent;r.labeled=e.setters.contains("Label");
        r.attached=e.host!="Duel";
        r.resetsOnControl=e.resets.join(',').contains("RESET_CONTROL");
        r.unaffectedByDisable=prop.contains("EFFECT_FLAG_CANNOT_DISABLE");
        r.conditional=e.setters.contains("Condition");
        r.oath=prop.contains("EFFECT_FLAG_OATH");
        r.clientHint=prop.contains("EFFECT_FLAG_CLIENT_HINT");
        if(r.clientHint)r.hint=description(e.get("Description"),code).value_or(0);
        r.text=meaning(r.kind,e.get(r.kind==6?"Value":"Target"),functions,series,cardText,e.get("LabelObject"));
        expiry(r,e,functions.value(e.fn),cardText);
        parameters(r,e,functions,e.get(r.kind==6?"Value":"Target"),cardText,series,name);
        if(r.clientHint && r.attached && r.hint && e.get("AbsoluteRange")=="tp,1,0" && r.expiry==R::Field &&
           e.get("Range")=="LOCATION_MZONE" && !r.conditional && !r.text.isEmpty())r.evidence=R::CardNotice;
        if(opponent && r.parameter!=R::Declaration && r.parameter!=R::CardName)continue;
        if(r.expiry==R::Field && r.guard!=R::Unsupported && !r.clientHint) {
            if(e.fn.endsWith(".initial_effect") && e.host=="c" && e.straight && e.resets.isEmpty()) {
                static const QHash<QString,int> zones{{"LOCATION_MZONE",4},{"LOCATION_SZONE",8},
                    {"LOCATION_FZONE",0x100},{"LOCATION_PZONE",0x200}};
                r.fieldZone=zones.value(e.get("Range"));
            } else if(e.get("Range")=="LOCATION_MZONE" && e.get("AbsoluteRange")=="tp,1,0") {
                const auto body=functions.value(e.fn);
                const auto createToken="local"+e.host+"=Duel.CreateToken(tp,";
                if(body.count(createToken)==1 && body.contains("Duel.SpecialSummonStep("+e.host+",")) {
                    const auto argument=body.section(createToken,1,1).section(')',0,0);
                    r.tokenCode=argument.toUInt();
                }
            }
        }
        const auto body=functions.value(e.fn);
        // 其他回调的提示或清除操作不能否决本效果。保留同一处理内的提示优先级。
        if(!body.contains(e.name+":Reset(") && (r.attached || !body.contains("EFFECT_FLAG_CLIENT_HINT") ||
           !std::any_of(effects.cbegin(),effects.cend(),[&](const auto& other){
               return other.fn==e.fn && other.host=="Duel" && other.get("Property").contains("EFFECT_FLAG_CLIENT_HINT");
           })))
            trigger(r,e,effects,functions,calls.values(e.fn));
        if(r.expiry==R::NextTurnBattle && r.guard==R::Always &&
           body.startsWith("ife:GetHandler():IsFacedown()thenreturnendlocaleffp=e:GetHandler():GetControler()") &&
           std::any_of(effects.cbegin(),effects.cend(),[&](const auto& origin){
               return origin.fn.endsWith(".initial_effect") && origin.get("Code")=="EVENT_LEAVE_FIELD_P" &&
                      origin.get("Operation")==e.fn && !origin.setters.contains("Condition");
           }))r.trigger=R::LeaveField;
        result.append(r);
    }
    // 公共脚本定义的费用与处理。卡片本身只传入过滤器或后续处理，描述号仍从调用处读取。
    for(auto it=functions.cbegin();it!=functions.cend();++it) {
        if(it.key().endsWith(".initial_effect")) {
            if(it.value().contains("aux.EnableMulcharmyGlobalCheck()")) {
                for(const auto& effect:effects) {
                    auto d=description(effect.get("Description"),code);
                    if(effect.fn!=it.key() || !d || !*d || !functions.value(effect.get("Condition")).contains("GetFlagEffect(tp,") ||
                       !functions.value(effect.get("Condition")).endsWith(")<=1"))continue;
                    R r;r.code=code;r.description=*d;r.kind=6;r.expiry=R::End;r.trigger=R::Cost;r.evidence=R::FamilyCount;
                    r.text="本回合还可发动 1 次「欢聚友伴」怪兽效果";
                    result.append(r);
                }
            }
            static const QRegularExpression helper(R"(local(\w+)=aux\.Add(Drytron|Ursarctic)SpSummonEffect\(c(?:,[\w.]+)?\)\1:SetDescription\((aux\.Stringid\(\w+,\d+\))\))");
            auto matches=helper.globalMatch(it.value());
            while(matches.hasNext()) {
                const auto m=matches.next();
                auto d=description(m.captured(3),code);
                if(!d || !*d)continue;
                R r;r.code=code;r.kind=22;r.expiry=R::End;r.description=*d;
                r.oath=m.captured(2)=="Drytron";
                r.trigger=r.oath?R::Cost:R::Operation;
                r.originZones=r.oath?(2|16):2;
                r.text=r.oath?"只能特召不能通常召唤的怪兽":"只能特召持有等级的怪兽";
                result.append(r);
            }
        }
        static const QRegularExpression require(R"(aux\.RegisterSynchroMaterialRequire\(c,tp,([\w.]+),RESET_PHASE\+PHASE_END\)$)");
        auto m=require.match(it.value());
        if(!m.hasMatch() || it.value().contains("return"))continue;
        const auto filter=full(functions.value(m.captured(1)),R"(return(c:Is(?:Level|SetCard)\(\w+\))andc:IsType\(TYPE_TUNER\))");
        const auto label=describe(filter.captured(1),series);
        if(label.isEmpty())continue;
        Effect e;e.fn=it.key();e.straight=true;e.host="Duel";
        R r;r.code=code;r.kind=22;r.expiry=R::End;r.text="从额外卡组只能用"+label+"调整作素材进行同调召唤";
        trigger(r,e,effects,functions,{});
        result.append(r);
    }
    return result;
}
}
