#pragma once

#include <QFuture>
#include <QHash>
#include <QJsonObject>
#include <QString>
#include <QVariantMap>
#include <QVector>

namespace sidera {

struct CardRecord {
    quint32 code = 0;
    QString name;
    QString text;
    quint64 type = 0;
    int attack = 0;
    int defense = 0;
    int level = 0;
    int leftScale = 0, rightScale = 0;
    quint64 race = 0;
    quint64 attribute = 0;
    quint32 alias = 0;
    quint64 setcode = 0;
};

class CardCatalog {
public:
    bool load(const QString& root, QString* error, const QString& superPre = {});
    int size() const { return cards_.size(); }
    bool contains(quint32 code) const { return cards_.contains(code); }
    QVariantMap card(quint32 code) const { return cardData(code,false); }
    QVariantMap cardArt(quint32 code) const { return cardData(code,true); }
    quint32 scriptCode(quint32 code) const {
        // 沿用核心 is_alternative 的异画规则，不能按相同译名或规则同名合并。
        const auto it=cards_.constFind(code);
        if(it==cards_.cend() || code==5405695 || !it->alias || qAbs(qint64(code)-it->alias)>=20) return code;
        return it->alias;
    }
    quint32 originalAttribute(quint32 code) const {
        const auto it=cards_.constFind(code);
        return it==cards_.cend()?0:quint32(it->attribute);
    }
    quint32 originalRace(quint32 code) const {
        const auto it=cards_.constFind(code);
        return it==cards_.cend()?0:quint32(it->race);
    }
    quint32 cardType(quint32 code) const {
        const auto it=cards_.constFind(code);
        return it==cards_.cend()?0:quint32(it->type);
    }
    enum class SearchResult { Full, Summary };
    QVariantList search(const QString& text, int limit = 100, SearchResult format=SearchResult::Full) const;
    QVariantList practiceHandSearch(const QString& text, int limit = 100) const;
    QVariantList cardsMentioning(quint32 code) const;
    QVariantList deckSearch(const QString& text,const QVariantMap& filters,const QVariantMap& limits={},
                            SearchResult format=SearchResult::Full) const;
    bool declarable(quint32 code, const QVariantList& opcodes) const;
    QVariantList declarationSearch(const QString& text, const QVariantList& opcodes) const;
    QString texture(const QString& name) const;
    QString description(quint32 id) const;
    QString raceName(quint64 value) const { return flags(value, 1020); }
    QString attributeName(quint64 value) const { return flags(value, 1010); }
    void setDisplay(const QString& language, const QJsonObject& names, const QJsonObject& effects);
    QString cardName(quint32 code) const {
        const auto display=display_.constFind(code);
        if(display!=display_.cend()) return display->name;
        return originalName(code);
    }
    QString originalName(quint32 code) const {
        const auto it=cards_.constFind(code);
        return it==cards_.cend()?QString():it->name;
    }
    QString seriesName(quint16 id) const { return setNames_.value(id); }
    QStringList seriesNames(quint32 code) const;
    void addDetailLinks(QVariantMap& data) const;
    QVariantMap cardDetails(quint32 code) const;
    QString counterName(quint32 type) const;
    QString victoryReason(quint32 value) const {return victoryReasons_.value(value);}
private:
    struct Translation {
        QString name, ruby, text;
        QStringList aliases;
    };
    QHash<quint32,Translation> display_;
    QHash<QString,quint32> displayCodes_;
    int nameMatch(quint32 code,const QString& needle,Qt::CaseSensitivity sensitivity) const;
    bool textMatch(const CardRecord& card,const QString& needle,Qt::CaseSensitivity sensitivity) const;
    bool readDatabase(const QString& path, QString* error);
    QString flags(quint64 value, int firstString) const;
    QVariantMap cardData(quint32 code, bool artOnly) const;
    QString imagePath(quint32 code) const;
    QString root_, expansionRoot_;
    // 只交接完整索引。后台任务不引用 CardCatalog，切换快照时旧任务不能写回。
    struct LocalImages {
        QHash<quint32,QString> paths;
        bool snapshot = false;
    };
    mutable QFuture<LocalImages> indexing_;
    mutable LocalImages images_;
    QHash<quint32, CardRecord> cards_;
    QHash<QString, quint32> cardCodesByName_;
    QHash<QString, QVector<quint32>> mentionsByName_;
    QVector<quint32> order_;
    QVector<quint32> searchOrder_;
    QHash<int, QString> strings_;
    QHash<quint16, QString> setNames_;
    QMultiHash<QString, quint16> seriesCodes_;
    QHash<quint32, QString> counterNames_;
    QHash<quint32, QString> victoryReasons_;
    QHash<quint32, QStringList> effects_;
};

// 后台构造，完成后交给界面线程一次性替换。只传递已读出的数据，不跨线程共享 SQLite 连接。
struct LoadedResources {
    CardCatalog catalog;
    QString root, superPre, replayScripts;
};

}
