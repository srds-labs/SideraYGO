#include "card_catalog.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>
#include <QSqlDatabase>
#include <QSqlError>
#include <QSqlQuery>
#include <QTextStream>
#include <QUuid>
#include <QUrl>
#include <algorithm>
#include "../../ocgcore/card_data.h"

namespace sidera {

bool CardCatalog::load(const QString& root, QString* error) {
    root_ = QDir(root).absolutePath();
    cards_.clear();
    order_.clear();
    strings_.clear();
    counterNames_.clear();
    victoryReasons_.clear();
    effects_.clear();
    if(error) error->clear();
    if(!readDatabase(QDir(root_).filePath("cards.cdb"), error)) {
        cards_.clear();
        return false;
    }
    const QDir expansions(QDir(root_).filePath("expansions"));
    for(const auto& name : expansions.entryList({"*.cdb"}, QDir::Files, QDir::Name)) {
        if(!readDatabase(expansions.filePath(name), error)) {
            cards_.clear();
            return false;
        }
    }
    // 原版读取扩展目录的所有 .conf；更新包不一定命名为 strings.conf。
    QStringList stringFiles{QDir(root_).filePath("strings.conf")};
    for(const auto& name : expansions.entryList({"*.conf"}, QDir::Files, QDir::Name))
        stringFiles.append(expansions.filePath(name));
    for(const QString& path : stringFiles) {
        QFile file(path);
        if(!file.open(QIODevice::ReadOnly | QIODevice::Text)) continue;
        QTextStream stream(&file);
        const QRegularExpression pattern("^!system\\s+(\\d+)\\s+(.+)$");
        const QRegularExpression counterPattern("^!counter\\s+([0-9a-fA-FxX]+)\\s+(.+)$");
        const QRegularExpression victoryPattern("^!victory\\s+([0-9a-fA-FxX]+)\\s+(.+)$");
        while(!stream.atEnd()) {
            const auto line = stream.readLine();
            const auto match = pattern.match(line);
            if(match.hasMatch()) strings_.insert(match.captured(1).toInt(), match.captured(2));
            const auto counter = counterPattern.match(line);
            if(counter.hasMatch()) {
                bool valid = false;
                const auto type = counter.captured(1).toUInt(&valid, 16);
                if(valid) counterNames_.insert(type, counter.captured(2));
            }
            const auto victory=victoryPattern.match(line);
            if(victory.hasMatch()) {bool valid=false;const auto id=victory.captured(1).toUInt(&valid,16);if(valid)victoryReasons_[id]=victory.captured(2);}
        }
    }
    order_ = cards_.keys().toVector();
    std::sort(order_.begin(), order_.end());
    return true;
}

bool CardCatalog::readDatabase(const QString& path, QString* error) {
    if(!QFileInfo::exists(path)) {
        if(error) *error = QStringLiteral("找不到卡库：%1").arg(path);
        return false;
    }
    const QString connection = QUuid::createUuid().toString();
    bool success = false;
    {
        auto db = QSqlDatabase::addDatabase("QSQLITE", connection);
        db.setDatabaseName(path);
        db.setConnectOptions("QSQLITE_OPEN_READONLY");
        if(!db.open()) {
            if(error) *error = QStringLiteral("无法读取卡库 %1：%2").arg(path, db.lastError().text());
        } else {
            QSqlQuery query(db);
            if(query.exec("SELECT d.id,t.name,t.desc,d.type,d.atk,d.def,d.level,d.race,d.attribute "
                          "FROM datas d INNER JOIN texts t ON d.id=t.id")) {
                while(query.next()) {
                    CardRecord record;
                    record.code = query.value(0).toUInt();
                    record.name = query.value(1).toString();
                    record.text = query.value(2).toString();
                    record.type = query.value(3).toULongLong();
                    record.attack = query.value(4).toInt();
                    record.defense = query.value(5).toInt();
                    record.level = query.value(6).toInt() & 0xff;
                    record.leftScale = (query.value(6).toUInt() >> 24) & 0xff;
                    record.rightScale = (query.value(6).toUInt() >> 16) & 0xff;
                    record.race = query.value(7).toULongLong();
                    record.attribute = query.value(8).toULongLong();
                    cards_.insert(record.code, record);
                }
                success = !query.lastError().isValid();
            }
            if(!success && error)
                *error = QStringLiteral("卡库格式或查询错误 %1：%2").arg(path, query.lastError().text());
            QSqlQuery effects(db);
            QSqlQuery metadata(db);
            if(success && metadata.exec("SELECT id,alias,setcode FROM datas")) {
                while(metadata.next()) {
                    auto it=cards_.find(metadata.value(0).toUInt());
                    if(it!=cards_.end()) {it->alias=metadata.value(1).toUInt();it->setcode=metadata.value(2).toULongLong();}
                }
            }
            if(success && effects.exec("SELECT id,str1,str2,str3,str4,str5,str6,str7,str8,str9,str10,str11,str12,str13,str14,str15,str16 FROM texts")) {
                while(effects.next()) {
                    QStringList texts;
                    for(int i=1;i<=16;++i) texts.append(effects.value(i).toString());
                    effects_.insert(effects.value(0).toUInt(),texts);
                }
            }
        }
    }
    QSqlDatabase::removeDatabase(connection);
    return success;
}

QString CardCatalog::flags(quint64 value, int firstString) const {
    QStringList result;
    for(int bit = 0; bit < 63; ++bit) {
        if(value & (quint64(1) << bit)) {
            const auto label = strings_.value(firstString + bit);
            if(!label.isEmpty()) result.append(label);
        }
    }
    return result.join(QStringLiteral(" / "));
}

QString CardCatalog::imagePath(quint32 code) const {
    for(const auto& folder : {"pics", "expansions/pics"}) {
        for(const auto& extension : {"jpg", "png"}) {
            const auto path = QDir(root_).filePath(QString("%1/%2.%3").arg(folder).arg(code).arg(extension));
            if(QFileInfo::exists(path)) return QUrl::fromLocalFile(path).toString();
        }
    }
    return {};
}

QString CardCatalog::texture(const QString& name) const {
    const auto path = QDir(root_).filePath("textures/" + name);
    return QFileInfo(path).isFile() ? QUrl::fromLocalFile(path).toString() : QString();
}

QString CardCatalog::description(quint32 id) const {
    if(strings_.contains(int(id))) return strings_.value(int(id));
    const auto effects=effects_.value(id>>4);
    if(int(id&15)<effects.size()&&!effects[int(id&15)].isEmpty()) return effects[int(id&15)];
    return {};
}

QString CardCatalog::counterName(quint32 type) const {
    return counterNames_.value(type, QStringLiteral("指示物 0x%1").arg(type, 0, 16));
}

QVariantMap CardCatalog::card(quint32 code) const {
    const auto found = cards_.constFind(code);
    if(found == cards_.cend())
        return {{"code", code}, {"name", QStringLiteral("未收录卡片 %1").arg(code)},
                {"text", QStringLiteral("当前卡库没有这张卡的资料。")}, {"kind", "unknown"}, {"image", ""}};
    const auto& c = found.value();
    QString kind = "monster";
    QString type = QStringLiteral("怪兽");
    if(c.type & 0x2) { kind = "spell"; type = QStringLiteral("魔法"); }
    else if(c.type & 0x4) { kind = "trap"; type = QStringLiteral("陷阱"); }
    else if(c.type & 0x4000000) { kind = "link"; type = QStringLiteral("连接怪兽"); }
    else if(c.type & 0x800000) { kind = "xyz"; type = QStringLiteral("超量怪兽"); }
    else if(c.type & 0x2000) { kind = "synchro"; type = QStringLiteral("同调怪兽"); }
    else if(c.type & 0x40) { kind = "fusion"; type = QStringLiteral("融合怪兽"); }
    const QString attack = c.attack < 0 ? "?" : QString::number(c.attack);
    const QString defense = c.defense < 0 ? "?" : QString::number(c.defense);
    const QString stats = (c.type & 1) ? ((c.type & 0x4000000)
        ? QString("ATK %1 · LINK %2").arg(attack).arg(c.level)
        : QString("ATK %1 / DEF %2").arg(attack, defense)) : QString();
    return {{"code", c.code}, {"name", c.name}, {"text", c.text}, {"kind", kind}, {"typeLabel", type},
            {"attribute", flags(c.attribute, 1010)}, {"race", flags(c.race, 1020)},
            {"baseRace",c.race},{"baseAttribute",c.attribute},
            {"type",c.type},{"attack",c.attack},{"defense",c.defense},{"baseAttack",c.attack},{"baseDefense",c.defense},
            {"printedAttack",c.attack},{"printedDefense",c.defense},
            {"level", c.level}, {"rank",c.level},{"link",c.level},{"alias",c.alias},
            {"leftScale",c.leftScale},{"rightScale",c.rightScale},{"stats", stats}, {"image", imagePath(code)}};
}

bool CardCatalog::declarable(quint32 code,const QVariantList& opcodes) const {
    const auto it=cards_.constFind(code);
    if(it==cards_.cend() || (it->type&TYPE_TOKEN) || (it->alias && !second_code.count(code))) return false;
    const auto& c=*it;QVector<qint32> stack;
    for(const auto& value:opcodes) {
        const auto op=value.toUInt();
        if(op>=OPCODE_ADD && op<=OPCODE_OR) {
            if(stack.size()<2) return false;
            const qint64 rhs=stack.takeLast(),lhs=stack.takeLast();qint64 result=0;
            switch(op) {
            case OPCODE_ADD:result=lhs+rhs;break;case OPCODE_SUB:result=lhs-rhs;break;
            case OPCODE_MUL:result=lhs*rhs;break;case OPCODE_DIV:if(!rhs)return false;result=lhs/rhs;break;
            case OPCODE_AND:result=lhs&&rhs;break;case OPCODE_OR:result=lhs||rhs;break;
            }
            stack.append(qint32(quint32(result)));
        } else if(op==OPCODE_NEG || op==OPCODE_NOT || (op>=OPCODE_ISCODE && op<=OPCODE_ISATTRIBUTE)) {
            if(stack.isEmpty()) return false;
            const auto operand=stack.takeLast();quint32 result=0;
            switch(op) {
            case OPCODE_NEG:result=quint32(-qint64(operand));break;case OPCODE_NOT:result=!operand;break;
            case OPCODE_ISCODE:result=c.code==quint32(operand);break;
            case OPCODE_ISSETCARD:
                for(auto sets=c.setcode;sets;sets>>=16) if(check_setcode(quint16(sets),quint32(operand))) {result=1;break;}
                // 原版对这两张多字段卡补充了超过 CDB 四段容量的字段。
                if(c.code==8512558u || c.code==55088578u)
                    for(quint16 set:{0x8f,0x54,0x59,0x82,0x13a}) if(check_setcode(set,quint32(operand))) result=1;
                break;
            case OPCODE_ISTYPE:result=quint32(c.type)&quint32(operand);break;
            case OPCODE_ISRACE:result=quint32(c.race)&quint32(operand);break;
            case OPCODE_ISATTRIBUTE:result=quint32(c.attribute)&quint32(operand);break;
            }
            stack.append(qint32(result));
        } else stack.append(qint32(op));
    }
    return stack.size()==1 && stack.last()!=0;
}
QVariantList CardCatalog::declarationSearch(const QString& text,const QVariantList& opcodes) const {
    QVariantList result;const auto needle=text.trimmed();bool numeric=false;const auto exact=needle.toUInt(&numeric);
    if(numeric && declarable(exact,opcodes)) result.append(card(exact));
    for(const auto code:order_) {
        if(result.size()>=100) break;
        if(numeric && code==exact) continue;
        if(cards_[code].name.contains(needle,Qt::CaseInsensitive) && declarable(code,opcodes)) result.append(card(code));
    }
    return result;
}
QVariantList CardCatalog::deckSearch(const QString& text,const QVariantMap& filters) const {
    QVariantList result;const auto needle=text.trimmed();
    const auto type=filters.value("type").toUInt(),attribute=filters.value("attribute").toUInt(),race=filters.value("race").toUInt();
    const int level=filters.value("level",-1).toInt();
    const int scale=filters.value("scale",-1).toInt();
    const auto inRange=[&](int value,const QString& key) {
        if(filters.value(key+"Unknown").toBool())return value<0;
        if(!filters.contains(key+"Min") && !filters.contains(key+"Max"))return true;
        return value>=0 && (!filters.contains(key+"Min") || value>=filters.value(key+"Min").toInt())
            && (!filters.contains(key+"Max") || value<=filters.value(key+"Max").toInt());
    };
    for(auto id:order_) {
        const auto& c=cards_[id];
        if(c.type&0x4000 || (type && !(c.type&type)) || (attribute && !(c.attribute&attribute)) || (race && !(c.race&race)) || (level>=0 && c.level!=level))continue;
        if(scale>=0 && (!(c.type&0x1000000) || (c.leftScale!=scale && c.rightScale!=scale)))continue;
        if((filters.contains("attackMin") || filters.contains("attackMax") || filters.value("attackUnknown").toBool()) && !(c.type&1))continue;
        if((filters.contains("defenseMin") || filters.contains("defenseMax") || filters.value("defenseUnknown").toBool()) && (!(c.type&1) || (c.type&0x4000000)))continue;
        if(!inRange(c.attack,"attack") || !inRange(c.defense,"defense"))continue;
        if(!needle.isEmpty() && QString::number(id)!=needle && !c.name.contains(needle,Qt::CaseInsensitive)
           && !(filters.value("effects").toBool() && c.text.contains(needle,Qt::CaseInsensitive)))continue;
        result.append(card(id));if(result.size()==200)break;
    }
    return result;
}
QVariantList CardCatalog::search(const QString& text, int limit) const {
    QVariantList result;
    const QString needle = text.trimmed();
    if(limit <= 0) return result;
    bool isCode = false;
    const auto code = needle.toUInt(&isCode);
    if(isCode && cards_.contains(code)) result.append(card(code));
    for(auto id : order_) {
        if(result.size() >= limit) break;
        if(isCode && id == code) continue;
        const auto& c = cards_[id];
        if(needle.isEmpty() || c.name.contains(needle, Qt::CaseInsensitive)) result.append(card(id));
    }
    return result;
}

}
