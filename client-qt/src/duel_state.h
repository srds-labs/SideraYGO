#pragma once
#include "duel_protocol.h"
#include "restrictions.h"
#include <QMap>
#include <QJsonObject>
#include <QVariantMap>
#include <QVector>
#include <QSet>
#include <functional>
#include <optional>

namespace sidera {
struct DuelCard {
    int id = 0;
    quint32 code = 0;
    // 仅供对局记录。按玩家保留能确定属于这个实例的身份，不参与场面显示或试算。
    quint32 historyCodes[2] = {};
    void forgetHistory() { historyCodes[0]=historyCodes[1]=0; }
    // 洗手或重连后只记卡名和份数。空值表示不参与推测，0 表示仍可放置记忆的未知位置。
    std::optional<quint32> handGuess;
    int position = 8;
    bool reversed = false;
    QVariantMap values;
    QVector<DuelCard> overlays;
    int previousZone = 0;
    int owner = -1, previousPlayer = -1, previousSlot = 0, previousPosition = 0;
    quint32 reason = 0;
    int reasonCard = 0, summonedBy = -1, summonKind = 0, summonTurn = 0;
    bool fromFaceUpExtra = false;
    bool flippedFromSet = false;
    bool unchangedSinceSummon = false;
};

// 仅保存服务器授予当前连接的状态；不从卡组顺序推测未公开卡片。
class DuelState {
public:
    using Zone = QVector<DuelCard>;
    void apply(const QByteArray& message);
    void applyCached(const QByteArray& frame);
    struct CoreRestriction {
        int player=0,kind=0,count=0,owner=0;
        quint32 code=0,description=0,flags=0;
        bool attached=false,extended=false,hasLabel=false,opponent=false;
        RestrictionValues values;
    };
    struct InferredRestriction {
        int player=0,link=0;
        Restriction rule;
        int carrier=0,marked=0;
        RestrictionValues values;
        int registeredTurn=0;
    };
    RestrictionLookup restrictionLookup;
    std::optional<QList<CoreRestriction>> coreRestrictions;
    QList<InferredRestriction> inferredRestrictions;
    QList<Restriction> visibleRestrictions(int player,const RestrictionName& name={},
                                           const std::function<quint32(quint32)>& race={},
                                           const std::function<quint32(quint32)>& attribute={}) const;
    void recordDeclaration(int player,int type,quint32 value);
    void resumeTurn(const DuelState& previous,bool receivedFieldMask=false);
    bool isImpermanenceHint(int player, quint32 mask) const;
    bool selectChainOption(int player, quint32 option);
    void recordChainChoice(int player, const QString& label);
    void beginFreeAction() {afterChain_.reset();batch_={};}
    void selectHandSummon(int instance) { selectedHandSummon_=instance; }
    void selectActivation(int instance, bool idle, const QString& triggerType = {}) {
        activationInstance_=instance;
        idleActivation_=idle;
        triggerType_=triggerType;
    }
    void clearAttackDeclaration() { attack_={}; }
    QVariantList effectUses(quint32 code, int instance, int player,
                            const std::function<quint32(quint32)>& scriptCode = {}) const;
    int declaringSource(int player) const;
    bool isPendingTarget(int instance) const {return pendingTargets_.contains(instance);}
    QVariantMap scene() const;
    QJsonObject synchroSnapshot(quint32 target,int extra) const;
    QJsonObject shadowSnapshot() const;
    QVariantMap info() const;
    QVariantMap card(int id) const;
    QVariantMap locationOf(int id) const;
    int instanceAt(int player, int location, int sequence, int sub = 0) const;
    int zoneSize(int player,int location) const {return int(zone(player,location).size());}
    int handSize(int player) const {return zoneSize(player,2);}
    int ownDeckSize() const {return zoneSize(perspectivePlayer,1);}
    QMap<quint32,int> remainingMain(const QList<quint32>& submitted) const;
    void confirmIdentity(int player, int location, int sequence, int sub, quint32 code);
    std::function<quint32(quint32)> cardType;
    bool rememberOpponentHand = false; // 仅在实战开局后启用，录像按原始帧重建。
    void setHandInference(bool enabled);
    // 同一描述可能由多个效果维持。协议只有增减，没有效果实例或到期时间。
    struct PlayerHint { int count=0, startTurn=0; };
    QMap<quint32,PlayerHint> playerHints[2]; // 按核心玩家编号保存，随回放和撤销重建。
    QList<quint32> publicCodes[2]; // 按引擎玩家编号保存，随录像跳转、练习撤销重建。
    DuelState replayHistoryView() const;
    bool seesPrivateCards(int player) const {return !spectator_ && (sharedHistory_ || player==perspectivePlayer);}
    quint32 lastMoveCode() const {
        const auto code=lastMoveCodes_[perspectivePlayer];
        return code || !sharedHistory_ ? code : lastMoveCodes_[perspectivePlayer^1];
    }
    quint32 historyCode(int player,int location,int sequence,int sub=0) const;
    // 每队当前使用哪位玩家的牌组。后攻队开局由第二席应对，第二回合才轮到第一席。
    int tagPartner[2] = {0, 1};
    int perspectivePlayer = 0;
    bool started = false;
    int turn = 0, turnPlayer = 0, phase = 0, rule = 5;
    int startLP = 0;
    int lp[2] = {0, 0};
    int chainCount = 0;
    QString specialSound;
    int winner = -1, winReason = 0;
    bool deckReversed = false;
    quint32 disabledField = 0;
private:
    struct AttackDeclaration {
        int attacker=0, defender=0;
        // 回卷询问只发给攻击方。进入伤害步骤前，双方都要跟踪防守方怪兽的进出和控制权交换。
        int defendingPlayer=-1;
        bool tracksZone(int player,int location) const { return location==4 && player==defendingPlayer; }
        bool involves(int id) const { return id && (attacker==id || defender==id); }
        bool invalidatedByMove(int p,int l,int np,int nl,int id,int swapped=0) const {
            if(!attacker || (p==np && l==nl))return false;
            return involves(id) || involves(swapped) || tracksZone(p,l) || tracksZone(np,nl);
        }
    } attack_;
    bool cannotCheckGrave_[2] = {};
    bool spectator_=false;
    bool sharedHistory_=false;
    quint32 lastMoveCodes_[2]={};
    quint32 historyCode(const DuelCard& card,int player,int location,int view) const;
    void parse(wire::Reader& r);
    Zone& zone(int player, int location);
    const Zone& zone(int player, int location) const;
    DuelCard& at(int p, int l, int s, int sub = 0);
    DuelCard remove(int p, int l, int s, int sub);
    void insert(int p, int l, int s, int sub, DuelCard card);
    DuelCard create();
    void query(DuelCard& card, int player, int location, const QByteArray& bytes);
    bool tracksHand(int player) const { return rememberOpponentHand && player != perspectivePlayer; }
    bool inferHand_ = false;
    void reveal(int player, DuelCard& card, quint32 code);
    void recordPublic(int player, quint32 code, DuelCard* card);
    void forgetHand(int player);
    void resumeOpponentMemory(const DuelState& previous);
    QMap<int,int> resumeCards(const DuelState& previous);
    bool fieldUnchanged(const DuelState& previous) const;
    void resumeRestrictions(const DuelState& previous,const QMap<int,int>& ids,const QSet<int>& continued);
    void resumePlayerHints(const DuelState& previous,bool sameChain);
    int setPriority(quint32 code, int location, int sequence) const;
    void inferSet(int player, DuelCard& card, int location, int sequence);
    QVariantMap present(const DuelCard& card, int location) const;
    void clearRelations(int id);
    int packedInstance(quint32 address) const;
    QMap<int,int> chainCards_;
    QMap<int,QVariantMap> chainLinks_;
    // 以 0 号玩家从左到右的五列保存，切换视角只改变显示顺序。
    int impermanenceColumns_ = 0;
    struct PendingImpermanence {
        int target = 0, column = 0;
    } pendingImpermanence_;
    void checkImpermanenceResolution(int link);
    QVector<QVariantMap> turnEffects_;
    QMap<quint32,int> procedureOrigins_[2];
    int selectedHandSummon_ = 0;
    // 从手卡放入魔陷区或翻开盖卡后，下一环才会携带发动信息。
    int openingSpell_ = 0;
    int activationInstance_ = 0;
    bool idleActivation_ = false;
    QString triggerType_;
    struct SummonAttempt {
        int instance = 0, origin = 0;
        bool announced = false;
    } summonAttempt_;
    bool mayPendulumSummon(int player) const;
    void resetTurnUses();
    // 只在本环处理期间保留证据，不写入回合记录或录像。实例跨区时随即解除对象关系。
    struct Summon {
        int id=0,player=-1,from=0,owner=-1;
        quint32 code=0,reason=0;
    };
    struct Resolution {
        int link=0,player=-1,target=0,hand=0,sets=0,setInstance=0;
        quint32 attribute=0,races=0,targetCode=0,linkValue=0,returned=0,equipped=0;
        quint32 banished=0,grave=0,option=0,added=0,publicHand=0,publicGrave=0,deckEquip=0;
        bool drew=false,pendulumPlaced=false;
        int deckMoves=0,equipments=0;
        quint32 placed=0;
        int handZone=0,deckToHand[2]={},taken=0;
        quint32 targetType=0;
        bool released=false,uncertainRelease=false,opponentMaterial=false;
        int selected=0;
        Summon normal;
        QList<Summon> summons;
        QList<quint32> revealed[2];
    } resolution_;
    struct Batch {
        quint32 method=0;
        int materials=0,procedure=0,overlaid=0;
        bool tribute[2]={};
        QList<Summon> announced;
    } batch_;
    std::optional<InferredRestriction> afterChain_;
    // 对象离场会断开关联，但不会改写取对象时已公开的原本连接值。
    struct ChainEvidence {
        int selected=0;
        quint32 linkValue=0,activeType=0;
        bool counted=false;
    };
    QMap<int,ChainEvidence> chainEvidence_;
    struct Activity {
        quint32 exemptRace=0;
        struct Count { int minimum=0,maximum=0; } used[2];
    };
    QMap<quint32,Activity> activities_;
    void registerActivity(const Restriction& rule);
    void updateActivity(int link,const DuelCard* source,int location,bool undo);
    void rememberTarget(int link);
    void beginResolution(int link);
    void restrictionMove(const DuelCard& card,int p,int l,int np,int nl,int pos,quint32 code,quint32 reason);
    void restrictionSuccess(bool special);
    bool observeRestriction(InferredRestriction& entry,const QVariantMap& item);
    void countActivation(int link,bool undo);
    void inferRestrictions(int link,Restriction::Trigger trigger);
    void countRestrictionSummon(bool special);
    int summoningPlayer_=-1;
    void finishRestrictionTurn(int endingTurn,int endingPlayer);
    void startRestrictionTurn();
    void updateRestrictionPhase();
    void resetFieldCounts(int instance);
    QMap<int,QSet<int>> chainTargets_, cardTargets_;
    QSet<int> pendingTargets_;
    QMap<int,int> equipTargets_;
    int activeEffect_ = 0;
    bool resolvingEffect_ = false;
    QMap<int, Zone> zones_;
    int nextId_ = 1000;
};
}
