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
    static const QRegularExpression test(R"(^c:Is(Type|Race|Attribute|SetCard|Level|Rank|LevelAbove|RankAbove|LevelBelow|RankBelow)\(([\w+|,]+)\)$)");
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
        } else if(field.startsWith("Level") || field.startsWith("Rank")) {
            if(!arg.toUInt() || args.size()!=1)return {};
            name=arg+(field.startsWith("Rank")?" 阶":" 星");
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

struct Effect {
    QString name,fn,host;
    Map setters;
    QStringList resets;
    bool straight=true;
    QString get(const QString& key) const {return setters.value(key);}
};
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

// 只允许从唯一的发动描述推断必经注册。目标函数、带提前返回的处理、可选分支仅供核心匹配。
void trigger(R& r,const Effect& e,const QList<Effect>& effects) {
    if(r.conditional || r.clientHint || r.expiry==R::Unknown)return;
    if(r.attached ? !r.tokenCode : !e.straight)return;
    // 相同回调常被克隆后分别绑定召唤和特召成功，只有相同描述对应不同操作才有歧义。
    QHash<quint32,QSet<QString>> uses;
    for(const auto& origin:effects) {
        if(!origin.fn.endsWith(".initial_effect") || origin.host!="c")continue;
        const auto type=origin.get("Type");
        if(!type.contains("ACTIVATE") && !type.contains("IGNITION") && !type.contains("QUICK_") && !type.contains("TRIGGER_"))continue;
        const auto desc=description(origin.get("Description"),r.code);
        if(!desc)continue;
        uses[*desc].insert(origin.get("Cost")+"|"+origin.get("Operation"));
        if(origin.get("Cost")!=e.fn && origin.get("Operation")!=e.fn)continue;
        if(r.trigger!=R::None && r.description!=*desc) {r.trigger=R::None;return;}
        r.description=*desc;
        r.trigger=origin.get("Cost")==e.fn?R::Cost:R::Operation;
    }
    if(uses.value(r.description).size()!=1)r.trigger=R::None;
}
}

QList<Restriction> parseRestrictions(quint32 code,QString script,const QString& cardText,const Series& series) {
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
            vars.insert(e.name,e);continue;
        }
        m=clone.match(s);
        if(m.hasMatch() && vars.contains(m.captured(2))) {
            auto e=vars.value(m.captured(2));e.name=m.captured(1);e.straight=false;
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
        if(!prop.contains("EFFECT_FLAG_PLAYER_TARGET") || e.get("Type")!="EFFECT_TYPE_FIELD" ||
           (e.get("TargetRange")!="1,0" && e.get("AbsoluteRange")!="tp,1,0"))continue;
        R r;
        r.kind=kinds.value(e.get("Code"));
        if(!r.kind)continue;
        r.code=code;
        r.attached=e.host!="Duel";
        r.conditional=e.setters.contains("Condition");
        r.oath=prop.contains("EFFECT_FLAG_OATH");
        r.clientHint=prop.contains("EFFECT_FLAG_CLIENT_HINT");
        if(r.clientHint)r.hint=description(e.get("Description"),code).value_or(0);
        r.text=meaning(r.kind,e.get(r.kind==6?"Value":"Target"),functions,series,cardText,e.get("LabelObject"));
        expiry(r,e,functions.value(e.fn),cardText);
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
        if(!source.contains("EFFECT_FLAG_CLIENT_HINT") && !source.contains(":Reset("))trigger(r,e,effects);
        result.append(r);
    }
    return result;
}
}
