#pragma once

#include <QHash>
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
    bool load(const QString& root, QString* error);
    int size() const { return cards_.size(); }
    QVariantMap card(quint32 code) const;
    QVariantList search(const QString& text, int limit = 100) const;
    QVariantList deckSearch(const QString& text,const QVariantMap& filters) const;
    bool declarable(quint32 code, const QVariantList& opcodes) const;
    QVariantList declarationSearch(const QString& text, const QVariantList& opcodes) const;
    QString texture(const QString& name) const;
    QString description(quint32 id) const;
    QString raceName(quint64 value) const { return flags(value, 1020); }
    QString attributeName(quint64 value) const { return flags(value, 1010); }
    QString counterName(quint32 type) const;
    QString victoryReason(quint32 value) const {return victoryReasons_.value(value);}
private:
    bool readDatabase(const QString& path, QString* error);
    QString flags(quint64 value, int firstString) const;
    QString imagePath(quint32 code) const;
    QString root_;
    QHash<quint32, CardRecord> cards_;
    QVector<quint32> order_;
    QHash<int, QString> strings_;
    QHash<quint32, QString> counterNames_;
    QHash<quint32, QString> victoryReasons_;
    QHash<quint32, QStringList> effects_;
};

}
