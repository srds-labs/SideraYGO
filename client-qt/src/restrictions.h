#pragma once
#include <QString>
#include <QList>
#include <functional>

namespace sidera {
// 规则只描述一个注册点。相同卡名、不同选项不能共用生效状态。
struct Restriction {
    enum Expiry { Unknown, End, OwnEnd, OtherEnd, NextOwn, Duel, Chain, Field };
    enum Trigger { None, Cost, Operation };
    enum Parameter { Fixed, CardName, Declaration, Race, DeclaredRace, Attribute, Link,
                     Summons, Specials, Activations, MarkedMonster };
    enum Evidence { Direct, SpecialSuccess, ConfirmedHand, GraveMove };
    Evidence evidence=Direct;
    enum Guard { Always, SameController, SelfSummoned, ChainCounter, Unsupported };
    Parameter parameter=Fixed;
    Guard guard=Always;
    QString format;
    int allowance=1;
    bool opponent=false, endsOnLeave=false, labeled=false;
    QString activationException;
    quint32 code=0, hint=0, description=0, tokenCode=0;
    int fieldZone=0;
    int kind=0, count=1;
    QString text;
    Expiry expiry=Unknown;
    Trigger trigger=None;
    bool oath=false, attached=false, conditional=false, clientHint=false;
};
using RestrictionName=std::function<QString(quint32)>;
struct RestrictionValues {
    quint32 label=0, markedCode=0;
    int summons=-1, specials=-1, activations=-1;
    bool checkedMark=false, sameController=false, selfSummoned=false, conditional=false;
};
QString restrictionText(const Restriction& rule,const RestrictionValues& values,const RestrictionName& name);
using RestrictionLookup=std::function<QList<Restriction>(quint32)>;
QList<Restriction> parseRestrictions(quint32 code,QString script,const QString& cardText,
                                    const std::function<QString(quint16)>& series={},const RestrictionName& name={});
}
