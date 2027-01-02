#pragma once
#include "duel_state.h"
#include <QJsonArray>
#include <memory>
#include <optional>
#include <utility>

namespace sidera {
// 只记录该视角当时已知的卡号，不保存手牌推测，也不按当前位置回查历史。
class DuelJournal {
public:
    using CardInfo=std::function<QVariantMap(quint32)>;
    void record(const QByteArray& message,const DuelState& state,int game,const CardInfo* scripts=nullptr,quint32 localSource=0);
    void recordSelection(int side,const QString& text,bool announcedNumber=false) {
        QVariantMap row{{"kind","selection"},{"side",side},{"label",text}};
        if(announcedNumber && resolving_)row["announcedNumber"]=true;
        append(row);
    }
    struct DrawTrial {
        QJsonObject input;
        QList<int> serials;
        QJsonArray predictions;
    };
    std::shared_ptr<DrawTrial> pendingTrial() const {return trial_;}
    QJsonArray lingeringEffects() const {return effects_;}
    // 供持续模拟在收到抽卡消息前处理已经闭合的事件组。
    QJsonObject shadowEvents() const {
        if(resolving_ || declaring_ || trial_)return {};
        return {{"events",events_},{"link",eventLink_}};
    }
    void applyTrial(const DrawTrial& trial);
    void resetDrawEffects();
    bool takeChange() {return std::exchange(changed_,false);}
    const QVariantList& entries() const { return rows_; }
    QVariantList groups() const;
private:
    int append(QVariantMap row);
    QVariantMap* find(int serial);
    void setDrawSource(QVariantMap& row,quint32 code);
    QVariantList rows_;
    // QML 遍历属性时会多次调用 getter。只在记录被追加或原位修改后重新分组。
    mutable std::optional<QVariantList> grouped_;
    void markChanged() { changed_=true; grouped_.reset(); }
    int next_=1, declaring_=0, resolving_=0, attack_=0;
    QMap<int,int> links_;
    struct PendingTarget {quint32 code; int side,instance;};
    QList<PendingTarget> pendingTargets_;
    // 发动时指定的对象和处理时选中的卡共用消息，但只有后者需要等本环的实际结果。
    struct ResolutionCard {quint32 code; int side,instance,firstResult; bool applied;};
    QList<ResolutionCard> resolutionCards_;
    void noteResolutionCard(const DuelState& state,int p,int l,int s,int sub,bool applied);
    void finishResolution();
    QMap<int,int> summons_;
    struct Arrival {int zone=0,player=-1;};
    QMap<int,Arrival> arrivals_;
    QMap<int,QPair<int,int>> handMoves_;
    QMap<int,int> pendingSets_;
    // 按生效顺序记录，玩家编号不随录像视角变化。
    struct DrawEffect {
        quint32 code;
        int player;
        int count=0;
        int serial=0;
    };
    QList<DrawEffect> drawEffects_;
    void matchDraw(int player,int count,int serial);
    QJsonArray effects_,events_;
    std::shared_ptr<DrawTrial> trial_;
    int eventLink_=0;
    int drawHint_=0,flipped_[2]={};
    int hintedDraw(int player,int count) const;
    int move_=0,turn_=0;
    bool battle_=false,damageStep_=false,changed_=true;
};
}
