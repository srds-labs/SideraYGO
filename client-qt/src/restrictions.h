#pragma once
#include <QString>
#include <QList>
#include <functional>

namespace sidera {
// 规则只描述一个注册点。相同卡名、不同选项不能共用生效状态。
struct Restriction {
    enum Expiry { Unknown, End, OwnEnd, OtherEnd, NextOwn, Duel, Chain, Field, NextBattle, NextDraw, NextStandby, NextMain, NextTurnBattle };
    enum Trigger { None, Cost, Operation, SummonSuccess, LeaveField };
    enum Parameter { Fixed, CardName, Declaration, Race, DeclaredRace, Attribute, Link,
                     Summons, Specials, Activations, MarkedMonster };
    enum Evidence { Direct, SpecialSuccess, ConfirmedHand, GraveMove,
        PendulumIgnition, FieldDeclaration, Granted, SelectedOption, EmptyFieldBanish,
        SummonedName, SummonedAttribute, AddedOrSummoned, Equipped, ReturnedTarget, GraveCondition,
        TargetAttribute, TargetRaces, TargetOriginalRace, FaceUpMonsterRace, SecondSummonRace, DeckGrave, DeckSet,
        DeckReveals, ReleasedLink, ConditionalRelease, ExtraCarrier, SelfCarrier, FollowNormal, OpponentTribute,
        LinkSummon, SynchroSummon, HandProcedure, ExtraProcedure, FieldLink, PublicHand, PublicGrave, CarrierSummons,
        OpposingProcedure, SelfAttack, TargetAttack, SummonAttack, FirstAttacker, MissingField, DrawLock, HandOrSpecial, DeckEquip,
        CardNotice, OneMaterialXyz, XyzSummon, AnySpecial, PublicDraw, SourcePresent, AnnouncedChoice, FamilyCount, ControlTaken, PublicSet, AnyHand,
        AnyCarrier, TokenCarrier, DeckPlacement, WhileNamedCard, EquippedRace, EquippedOrSummoned, FromDeckPair,
        GroupToHand, SummonedPair, AbsentOnActivation };
    Evidence evidence=Direct;
    QList<quint32> otherDescriptions;
    quint32 relatedCode=0,option=0, requiredHint=0, createdToken=0;
    int fromZones=0, materialCount=0;
    bool needsOverlay=false, checkActivation=false, activationOnly=false, resetsOnControl=false, unaffectedByDisable=false;
    int originZones=0;
    enum Guard { Always, SameController, SelfSummoned, ChainCounter, Unsupported, HasMonsters, MoreMonsters, HasSetMonster, NotForbidden, NextTurnOnly };
    Parameter parameter=Fixed;
    Guard guard=Always;
    QString format;
    int allowance=1;
    bool granted=false, bothPlayers=false, opponent=false, endsOnLeave=false, labeled=false;
    QString activationException;
    quint32 exemptRace=0;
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
