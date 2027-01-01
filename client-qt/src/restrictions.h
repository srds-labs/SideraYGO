#pragma once
#include <QString>
#include <QList>
#include <functional>

namespace sidera {
// 规则只描述一个注册点。相同卡名、不同选项不能共用生效状态。
struct Restriction {
    enum Expiry { Unknown, End, OwnEnd, OtherEnd, NextOwn, Duel, Chain, Field };
    enum Trigger { None, Cost, Operation };
    quint32 code=0, hint=0, description=0, tokenCode=0;
    int fieldZone=0;
    int kind=0, count=1;
    QString text;
    Expiry expiry=Unknown;
    Trigger trigger=None;
    bool oath=false, attached=false, conditional=false, clientHint=false;
};
using RestrictionLookup=std::function<QList<Restriction>(quint32)>;
QList<Restriction> parseRestrictions(quint32 code,QString script,const QString& cardText,
                                    const std::function<QString(quint16)>& series={});
}
