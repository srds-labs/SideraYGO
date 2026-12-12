#pragma once
#include "duel_protocol.h"
#include <QMap>
#include <QVariantMap>
#include <QVector>
#include <QSet>
#include <functional>
#include <optional>

namespace sidera {
struct DuelCard {
    int id = 0;
    quint32 code = 0;
    // 洗手后只记卡名和份数。空值表示不参与推测，0 表示仍可放置记忆的未知位置。
    std::optional<quint32> handGuess;
    int position = 8;
    bool reversed = false;
    QVariantMap values;
    QVector<DuelCard> overlays;
};

// 仅保存服务器授予当前连接的状态；不从卡组顺序推测未公开卡片。
class DuelState {
public:
    using Zone = QVector<DuelCard>;
    void apply(const QByteArray& message);
    QVariantMap scene() const;
    QVariantMap info() const;
    QVariantMap card(int id) const;
    QVariantMap locationOf(int id) const;
    int instanceAt(int player, int location, int sequence, int sub = 0) const;
    void confirmIdentity(int player, int location, int sequence, int sub, quint32 code);
    std::function<quint32(quint32)> cardType;
    bool rememberOpponentHand = false; // 仅在实战开局后启用，录像按原始帧重建。
    int perspectivePlayer = 0;
    bool started = false;
    int turn = 0, turnPlayer = 0, phase = 0, rule = 5;
    int lp[2] = {0, 0};
    int chainCount = 0;
    int winner = -1, winReason = 0;
    bool deckReversed = false;
    quint32 disabledField = 0;
private:
    bool cannotCheckGrave_[2] = {};
    void parse(wire::Reader& r);
    Zone& zone(int player, int location);
    const Zone& zone(int player, int location) const;
    DuelCard& at(int p, int l, int s, int sub = 0);
    DuelCard remove(int p, int l, int s, int sub);
    void insert(int p, int l, int s, int sub, DuelCard card);
    DuelCard create();
    void query(DuelCard& card, int player, int location, const QByteArray& bytes);
    bool tracksHand(int player) const { return rememberOpponentHand && player != perspectivePlayer; }
    void reveal(int player, DuelCard& card, quint32 code);
    void forgetHand(int player);
    bool fitsSet(quint32 code, int location, int sequence) const;
    void inferSet(int player, DuelCard& card, int location, int sequence);
    QVariantMap present(const DuelCard& card, int location) const;
    void clearRelations(int id);
    int packedInstance(quint32 address) const;
    QMap<int,int> chainCards_;
    QMap<int,QVariantMap> chainLinks_;
    QMap<int,QSet<int>> chainTargets_, cardTargets_;
    QMap<int,int> equipTargets_;
    int activeEffect_ = 0;
    bool resolvingEffect_ = false;
    QMap<int, Zone> zones_;
    int nextId_ = 1000;
};
}
