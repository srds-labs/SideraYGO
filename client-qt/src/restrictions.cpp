#include "restrictions.h"
#include <QHash>
#include <QRegularExpression>
#include <QSet>
#include <QStringList>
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
    {"EFFECT_CANNOT_DRAW",25},{"EFFECT_CANNOT_TO_HAND",65},{"EFFECT_CANNOT_ACTIVATE",6},
    {"EFFECT_CANNOT_BP",185},{"EFFECT_CANNOT_REMOVE",67}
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
        static const QHash<int,QString> direct{{22,"不能特殊召唤"},{20,"不能召唤"},{23,"不能盖放怪兽"},
            {185,"不能进入战斗阶段"},{25,"不能抽卡"},{65,"除抽卡外，不能把卡加入手牌"},{67,"不能除外卡片"}};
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
QString flags(quint32 mask,bool race) {
    static const QStringList races=QStringLiteral("WARRIOR SPELLCASTER FAIRY FIEND ZOMBIE MACHINE AQUA PYRO ROCK WINDBEAST PLANT INSECT THUNDER DRAGON BEAST BEASTWARRIOR DINOSAUR FISH SEASERPENT REPTILE PSYCHO DIVINE CREATORGOD WYRM CYBERSE ILLUSION").split(' ');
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
    if(m.hasMatch())return "只能特召 "+m.captured(1)+" 星、"+m.captured(2)+" 阶或连接 "+m.captured(3)+" 的怪兽";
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
    QString name,fn,host;
    Map setters;
    QStringList resets;
    bool straight=true;
    int start=-1,depth=0;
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
        if(r.attached && condition=="returne:GetHandler():IsControler(e:GetOwnerPlayer())")r.guard=R::SameController;
        if(r.attached && condition=="returne:GetHandler():GetSummonType()==SUMMON_TYPE_SPECIAL+SUMMON_VALUE_SELF")r.guard=R::SelfSummoned;
        if(r.kind==6 && condition=="localtp=e:GetHandlerPlayer()returnDuel.GetCustomActivityCount("+id+",tp,ACTIVITY_CHAIN)~=0") {
            auto filter=QRegularExpression("Duel\\.AddCustomActivityCounter\\("+id+",ACTIVITY_CHAIN,([\\w.]+)\\)").match(registration);
            const auto allowed=functions.value(filter.captured(1));
            if(callback=="1" && allowed=="returnfalse")r.text="每回合只能再发动 1 次卡的效果";
            else {
                auto except=full(allowed,R"(returnre:IsActiveType\(TYPE_MONSTER\)andre:GetHandler\(\):IsRace\((RACE_\w+)\))");
                if(!except.hasMatch() || body!="returnnot("+allowed.mid(6)+")" || !labels.contains(except.captured(1)))return;
                r.activationException=labels.value(except.captured(1))+"怪兽的效果";
                r.text="除"+r.activationException+"外，每回合最多发动 1 次效果";
            }
            r.guard=R::ChainCounter;
            r.parameter=R::Activations;
            return;
        }
    }
    if(r.kind==6 && callback=="1" && !r.conditional)r.text="不能发动卡的效果";
    if(r.kind==6 && callback=="aux.TRUE")r.text="不能发动其他效果";
    if(r.kind==22 && callback=="Auxiliary.DrytronSpSummonLimit" && text.contains("不能通常召唤的怪兽"))
        r.text="只能特召不能通常召唤的怪兽";
    auto m=full(callback,R"(aux\.TargetBoolFunction\(aux\.NOT\(Card\.Is(Race|Attribute|SetCard)\),(\w+)\))");
    if(m.hasMatch())body="returnnotc:Is"+m.captured(1)+"("+m.captured(2)+")";
    m=full(callback,R"(function\(\w+,(\w+)\)returnnot\(\1:IsAttribute\(([\w+|]+)\)\)end)");
    if(m.hasMatch())body="returnnotc:IsAttribute("+m.captured(2)+")";
    m=full(callback,R"(([\w.]+)\(\w+:GetOriginalRace\(\)\))");
    if(r.kind==22 && m.hasMatch() && functions.value(m.captured(1))=="returnfunction(e,c)returnnotc:IsRace(race)end")
        r.text="只能特召与对象怪兽原本种族相同的怪兽";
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
        if(body=="returnc:IsLink(e:GetLabel())" && registration.contains("local"+label+"=tc:GetLink()")) {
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
    if(!r.text.isEmpty())return;
    if(r.kind==6)r.text=extraActivate(body,series,name);
    if(!body.startsWith("return"))return;
    const auto expr=body.mid(6);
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
    if(e.resets.isEmpty()) {
        if((r.oath || r.clientHint) && (cardText.contains("决斗中") || cardText.contains("决斗结束")) &&
           !body.contains(":Reset("))r.expiry=R::Duel;
        return;
    }
    if(e.resets.size()==2) {
        const auto start=e.name+":SetReset(RESET_PHASE+PHASE_END+RESET_SELF_TURN";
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

// 对少数有明确公开凭据的分支，把所需事件绑定到同一环。不能仅凭看到了发动就认定选项成立。
bool publicBranch(R& r,const Effect& e,const QString& body) {
    if(e.start<0 || r.attached)return false;
    auto before=body.left(e.start);
    const auto reg="Duel.RegisterEffect("+e.name+",tp)";
    const auto end=body.indexOf(reg,e.start);
    if(end<0 || body.mid(e.start,end-e.start).contains(QRegularExpression("if|return|else|goto")))return false;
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
void trigger(R& r,const Effect& e,const QList<Effect>& effects,const QString& body) {
    if(r.conditional || r.clientHint || r.expiry==R::Unknown)return;
    if(r.attached ? !r.tokenCode : !e.straight && !publicBranch(r,e,body))return;
    // 相同回调常被克隆后分别绑定召唤和特召成功，只有相同描述对应不同操作才有歧义。
    QHash<quint32,QSet<QString>> uses;
    for(const auto& origin:effects) {
        if(!origin.fn.endsWith(".initial_effect") || origin.host!="c")continue;
        const auto type=origin.get("Type");
        if(!type.contains("ACTIVATE") && !type.contains("IGNITION") && !type.contains("QUICK_") && !type.contains("TRIGGER_"))continue;
        const auto desc=description(origin.get("Description"),r.code);
        if(!desc)continue;
        uses[*desc].insert(origin.get("Cost")+"|"+origin.get("Target")+"|"+origin.get("Operation"));
        const bool declared=r.parameter==R::DeclaredRace && origin.get("Target")==e.fn;
        if(!e.straight && !r.attached && (origin.get("Operation")!=e.fn ||
           (body.contains("e:IsHasType(EFFECT_TYPE_ACTIVATE)") && type!="EFFECT_TYPE_ACTIVATE")))continue;
        if(!declared && origin.get("Cost")!=e.fn && origin.get("Operation")!=e.fn)continue;
        if(r.trigger!=R::None && r.description!=*desc) {r.trigger=R::None;return;}
        r.description=*desc;
        r.trigger=declared || origin.get("Cost")==e.fn?R::Cost:R::Operation;
    }
    if(uses.value(r.description).size()!=1)r.trigger=R::None;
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
        if(v.checkedMark && !v.markedCode)return "不能发动怪兽效果";
        value=named(v.markedCode,name);break;
    case R::Activations:
        if(v.activations<0)return {};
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
    if(!code || script.size()>256*1024 || !script.contains("EFFECT_CANNOT_"))return result;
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
    int depth=0;
    bool early=false;
    for(auto line:source.split('\n')) {
        line=line.trimmed();
        if(line.isEmpty())continue;
        auto def=definition.match(line);
        if(def.hasMatch()) {
            fn=def.captured(1);
            if(functions.contains(fn))return {};
            functions.insert(fn,{});vars.clear();depth=0;early=false;
            continue;
        }
        if(fn.isEmpty())continue;
        auto s=compact(line);
        if(!depth && s=="end") {fn.clear();continue;}
        functions[fn]+=s;
        auto control=branch.globalMatch(line);
        while(control.hasNext()) {
            const auto word=control.next().captured(1);
            if(word=="return" || word=="goto") {
                const auto& prefix=functions[fn];
                if(!prefix.startsWith("ifchk==0thenreturn") || prefix.count("return")>1 || word=="goto")early=true;
            } else if(word=="end" || word=="until")--depth;
            else ++depth;
        }
        auto m=create.match(s);
        if(m.hasMatch()) {
            Effect e;e.name=m.captured(1);e.fn=fn;e.straight=!depth && !early;
            e.start=int(functions[fn].size()-s.size());e.depth=depth;
            vars.insert(e.name,e);continue;
        }
        m=clone.match(s);
        if(m.hasMatch() && vars.contains(m.captured(2))) {
            auto e=vars.value(m.captured(2));e.name=m.captured(1);e.straight=false;e.start=-1;
            vars.insert(e.name,e);continue;
        }
        m=setter.match(s);
        if(m.hasMatch() && vars.contains(m.captured(1))) {
            auto& e=vars[m.captured(1)];
            const auto key=m.captured(2);
            if(depth)e.straight=false;
            if(key=="Reset")e.resets.append(m.captured(3));
            else e.setters.insert(key,m.captured(3));
            continue;
        }
        // 多行或匿名谓词不能按“没有过滤条件”处理。
        if(s.contains(":Set") && vars.contains(s.section(':',0,0))) {
            vars.remove(s.section(':',0,0));continue;
        }
        m=reg.match(s);
        if(!m.hasMatch() || !vars.contains(m.captured(2)))continue;
        auto e=vars.value(m.captured(2));
        e.host=m.captured(1).chopped(1);
        if(e.host=="Duel" && m.captured(3)!="tp")continue;
        e.straight=e.straight && !depth && !early;
        effects.append(e);
    }
    for(const auto& e:effects) {
        const auto prop=e.get("Property");
        const bool opponent=e.get("TargetRange")=="0,1" && e.host=="Duel";
        if(!prop.contains("EFFECT_FLAG_PLAYER_TARGET") || e.get("Type")!="EFFECT_TYPE_FIELD" ||
           (!opponent && e.get("TargetRange")!="1,0" && e.get("AbsoluteRange")!="tp,1,0"))continue;
        R r;
        r.kind=kinds.value(e.get("Code"));
        if(!r.kind)continue;
        r.code=code;r.opponent=opponent;r.labeled=e.setters.contains("Label");
        r.attached=e.host!="Duel";
        r.conditional=e.setters.contains("Condition");
        r.oath=prop.contains("EFFECT_FLAG_OATH");
        r.clientHint=prop.contains("EFFECT_FLAG_CLIENT_HINT");
        if(r.clientHint)r.hint=description(e.get("Description"),code).value_or(0);
        r.text=meaning(r.kind,e.get(r.kind==6?"Value":"Target"),functions,series,cardText,e.get("LabelObject"));
        expiry(r,e,functions.value(e.fn),cardText);
        parameters(r,e,functions,e.get(r.kind==6?"Value":"Target"),cardText,series,name);
        if(opponent && r.parameter!=R::Declaration && r.parameter!=R::CardName)continue;
        if(r.expiry==R::Field && !r.conditional && !r.clientHint) {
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
        const bool counted=r.parameter==R::Summons || r.parameter==R::Specials;
        if(!source.contains("EFFECT_FLAG_CLIENT_HINT") && (!source.contains(":Reset(") ||
           (counted && !functions.value(e.fn).contains(":Reset("))))trigger(r,e,effects,functions.value(e.fn));
        result.append(r);
    }
    return result;
}
}
