#include "card_catalog.h"
#include "card_order.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>
#include <QSet>
#include <QSqlDatabase>
#include <QSqlError>
#include <QSqlQuery>
#include <QTextStream>
#include <QUuid>
#include <QUrl>
#include <QtConcurrentRun>
#include <algorithm>
#include <limits>
#include "../../ocgcore/card_data.h"

namespace sidera {

// 与 EffectText.layout 的同名系列判断一致。「融合」魔法卡中的「融合」指系列。
static const QRegularExpression quotedName(QStringLiteral(
    R"(「([^「」\r\n]+)」(卡|魔法|陷阱|系列|(?:通常|效果|融合|同调|超量|连接|仪式|灵摆)?怪兽)?)"));

bool CardCatalog::load(const QString& root, QString* error, const QString& superPre) {
    root_ = QDir(root).absolutePath();
    indexing_ = {};
    images_ = {};
    display_.clear();
    displayCodes_.clear();
    cards_.clear();
    cardCodesByName_.clear();
    mentionsByName_.clear();
    order_.clear();
    searchOrder_.clear();
    strings_.clear();
    setNames_.clear();
    seriesCodes_.clear();
    counterNames_.clear();
    victoryReasons_.clear();
    effects_.clear();
    if(error) error->clear();
    if(!readDatabase(QDir(root_).filePath("cards.cdb"), error)) {
        cards_.clear();
        return false;
    }
    expansionRoot_=QDir(superPre.isEmpty()?root_:superPre).filePath("expansions");
    // 只读文件名，不逐张打开图片。优先正式目录，其次扩展，同一目录 JPG 优先。
    indexing_=QtConcurrent::run([base=root_,extra=expansionRoot_,superPre] {
        LocalImages result;
        result.snapshot=!superPre.isEmpty() && QFileInfo::exists(base+"/manifest.sha256")
            && QFileInfo::exists(superPre+"/manifest.sha256");
        for(const auto& folder : {base,extra}) {
            const QDir pics(folder+"/pics");
            const auto names=pics.entryList({"*.jpg","*.png"},QDir::Files,QDir::Name|QDir::IgnoreCase);
            for(const auto& name:names) {
                const auto stem=name.chopped(4);
                const auto code=stem.toUInt();
                if(!code || result.paths.contains(code) || QString::number(code)!=stem)continue;
                result.paths.insert(code,QUrl::fromLocalFile(pics.absoluteFilePath(name)).toString());
            }
        }
        return result;
    });
    const QDir expansions(expansionRoot_);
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
        // 系列名允许空格，制表符之后是注释，竖线之后是检索别名。
        const QRegularExpression setPattern(R"(^!setname\s+([0-9a-fA-FxX]+)\s+([^\t|]+))");
        const QRegularExpression pattern("^!system\\s+(\\d+)\\s+(.+)$");
        const QRegularExpression counterPattern("^!counter\\s+([0-9a-fA-FxX]+)\\s+(.+)$");
        const QRegularExpression victoryPattern("^!victory\\s+([0-9a-fA-FxX]+)\\s+(.+)$");
        while(!stream.atEnd()) {
            const auto line = stream.readLine();
            const auto set = setPattern.match(line);
            if(set.hasMatch()) {
                bool valid = false;
                const auto id = set.captured(1).toUShort(&valid, 16);
                if(valid) setNames_.insert(id, set.captured(2).trimmed());
            }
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
    // 等所有扩展覆盖完名称再建立反查表，避免旧名称继续命中。
    for(auto it = setNames_.cbegin(); it != setNames_.cend(); ++it)
        if(it.key() && !it.value().isEmpty()) seriesCodes_.insert(it.value(), it.key());
    order_ = cards_.keys().toVector();
    std::sort(order_.begin(), order_.end());
    // 扩展卡库覆盖完成后再索引。同名异画优先选原版，其余按卡号稳定取第一张。
    for(const auto code : order_) {
        const auto& card = cards_.constFind(code).value();
        if(card.name.isEmpty()) continue;
        const auto previous = cardCodesByName_.value(card.name);
        if(!previous || (!card.alias && cards_.constFind(previous)->alias))
            cardCodesByName_.insert(card.name,code);
    }
    // 检索在截取数量前按组卡顺序遍历。原卡解析和宣言仍沿用卡号顺序。
    searchOrder_ = order_;
    const auto key = [this](quint32 code) {
        const auto& c = cards_.constFind(code).value();
        return CardOrderKey{code,c.type,c.level,c.attack,c.defense};
    };
    std::sort(searchOrder_.begin(),searchOrder_.end(),[&](quint32 a,quint32 b) {
        return key(a) < key(b);
    });
    // 同名异画共用反查结果，同一张卡多次记述只收录一次。
    for(const auto code : searchOrder_) {
        const auto& card = cards_.constFind(code).value();
        auto matches = quotedName.globalMatch(card.text);
        while(matches.hasNext()) {
            const auto match = matches.next();
            const auto name = match.captured(1);
            if(name == card.name || !cardCodesByName_.contains(name)
               || (match.hasCaptured(2) && seriesCodes_.contains(name))) continue;
            auto& ids = mentionsByName_[name];
            if(ids.isEmpty() || ids.last() != code) ids.append(code);
        }
    }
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
            // 三次整表读取均只向前遍历，不在 SQL 驱动中再缓存一份卡库。
            query.setForwardOnly(true);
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
            metadata.setForwardOnly(true);
            effects.setForwardOnly(true);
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

QStringList CardCatalog::seriesNames(quint32 code) const {
    const auto card = cards_.constFind(code);
    if(card == cards_.cend()) return {};
    QStringList names;
    for(auto bits = card->setcode; bits; bits >>= 16) {
        const auto name = setNames_.value(quint16(bits));
        if(!name.isEmpty() && !names.contains(name)) names.append(name);
    }
    return names;
}

void CardCatalog::setDisplay(const QString& language,const QJsonObject& names,const QJsonObject& effects) {
    display_.clear();
    displayCodes_.clear();
    if(names.isEmpty()) return;
    for(const auto code : order_) {
        const auto& source=cards_.constFind(code).value();
        // 仅同名异画继承原卡，规则上同名的另一张卡仍保留自己的资料。
        const bool alternate=source.alias && originalName(source.alias)==source.name;
        const auto id=QString::number(alternate?source.alias:code);
        const auto row=names.value(id).toObject();
        if(row.isEmpty()) continue;
        Translation entry;
        for(const auto& value : row) if(value.isString()) entry.aliases.append(value.toString());
        entry.aliases.removeDuplicates();
        entry.name=row.value(language).toString();
        // zh-CN 还收录了其他中文译文，只对有简中官方译名的卡启用。
        const bool officialChinese=language=="sc_name" && !entry.name.isEmpty();
        if(entry.name.isEmpty()) entry.name=source.name;
        else if(language=="jp_name" && entry.name!=row.value("jp_ruby").toString())
            entry.ruby=row.value("jp_ruby").toString();
        if(officialChinese || language=="jp_name" || language=="en_name")
            entry.text=effects.value(id).toObject().value(language).toString();
        if(!alternate) displayCodes_.insert(entry.name,code);
        display_.insert(code,std::move(entry));
    }
}

// 纯汉字、假名和数字不涉及大小写映射。仅对这些范围使用直接匹配，混合检索仍按原规则。
static Qt::CaseSensitivity searchSensitivity(QStringView word) {
    for(const auto ch:word) {
        const auto u=ch.unicode();
        if((u>='0' && u<='9') || (u>=0x3040 && u<=0x30ff) || (u>=0x4e00 && u<=0x9fff))continue;
        return Qt::CaseInsensitive;
    }
    return Qt::CaseSensitive;
}

int CardCatalog::nameMatch(quint32 code,const QString& needle,Qt::CaseSensitivity sensitivity) const {
    const auto& name=cards_.constFind(code)->name;
    if(!name.compare(needle,sensitivity)) return 2;
    bool partial=name.contains(needle,sensitivity);
    const auto it=display_.constFind(code);
    if(it!=display_.cend()) {
        for(const auto& alias : it->aliases) {
            if(!alias.compare(needle,sensitivity)) return 2;
            partial=partial || alias.contains(needle,sensitivity);
        }
    }
    return partial?1:0;
}

bool CardCatalog::textMatch(const CardRecord& card,const QString& needle,Qt::CaseSensitivity sensitivity) const {
    if(card.text.contains(needle,sensitivity)) return true;
    const auto translated=display_.constFind(card.code);
    return translated!=display_.cend() && translated->text.contains(needle,sensitivity);
}

QVariantMap CardCatalog::cardDetails(quint32 code) const {
    auto data = card(code);
    addDetailLinks(data);
    return data;
}

void CardCatalog::addDetailLinks(QVariantMap& data) const {
    const auto code = data.value("code").toUInt();
    if(!code || !data.value("known",true).toBool() || data.value("kind") == "hidden") return;
    data.insert("series", seriesNames(code));
    // 只匹配完整引文。卡名和系列名可能相同，保留两种候选供卡文按上下文选择。
    const auto text = data.value("text").toString();
    const auto ownName = data.value("name").toString();
    QStringList references;
    QVariantMap cards;
    const bool translated=data.contains("ruleText");
    static const QRegularExpression translatedQuotes(QStringLiteral(R"re([「“"]([^「」“”"\r\n]+)[」”"])re"));
    auto matches = (translated?translatedQuotes:quotedName).globalMatch(text);
    while(matches.hasNext()) {
        const auto name = matches.next().captured(1);
        if(!translated && seriesCodes_.contains(name) && !references.contains(name)) references.append(name);
        if(const auto target = cardCodesByName_.value(name); !translated && target && name != originalName(code))
            cards.insert(name, target);
        if(const auto target=displayCodes_.value(name); translated && target && name!=ownName)
            cards.insert(name,target);
    }
    data.insert("textSeries", references);
    data.insert("textCards", cards);
}

QString CardCatalog::imagePath(quint32 code) const {
    if(indexing_.isValid() && indexing_.isFinished()) {
        images_=indexing_.result();
        indexing_={};
    }
    const auto cached=images_.paths.constFind(code);
    if(cached!=images_.paths.cend())return cached.value();
    // 正式快照内容固定。首屏索引尚未就绪或外部资源目录后补卡图时，仍可即时命中。
    if(images_.snapshot)return {};
    for(const auto& folder : {root_, expansionRoot_}) {
        for(const auto& extension : {"jpg", "png"}) {
            const auto path = QDir(folder).filePath(QString("pics/%1.%2").arg(code).arg(extension));
            if(QFileInfo::exists(path)) {
                const auto url=QUrl::fromLocalFile(path).toString();
                images_.paths.insert(code,url);
                return url;
            }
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

QVariantMap CardCatalog::cardData(quint32 code, bool artOnly) const {
    const auto found = cards_.constFind(code);
    if(found == cards_.cend()) {
        QVariantMap missing{{"code", code}, {"name", QStringLiteral("未收录卡片 %1").arg(code)}, {"kind", "unknown"}, {"image", ""}};
        if(!artOnly)missing["text"]=QStringLiteral("当前卡库没有这张卡的资料。");
        return missing;
    }
    const auto& c = found.value();
    QString kind = "monster";
    QString type = QStringLiteral("怪兽");
    if(c.type & 0x2) { kind = "spell"; type = QStringLiteral("魔法"); }
    else if(c.type & 0x4) { kind = "trap"; type = QStringLiteral("陷阱"); }
    else if(c.type & 0x4000000) { kind = "link"; type = QStringLiteral("连接怪兽"); }
    else if(c.type & 0x800000) { kind = "xyz"; type = QStringLiteral("超量怪兽"); }
    else if(c.type & 0x2000) { kind = "synchro"; type = QStringLiteral("同调怪兽"); }
    else if(c.type & 0x40) { kind = "fusion"; type = QStringLiteral("融合怪兽"); }
    if(artOnly)return {{"code",code},{"name",cardName(code)},{"kind",kind},{"type",c.type},{"typeLabel",type},{"image",imagePath(code)}};
    const QString attack = c.attack < 0 ? "?" : QString::number(c.attack);
    const QString defense = c.defense < 0 ? "?" : QString::number(c.defense);
    const QString stats = (c.type & 1) ? ((c.type & 0x4000000)
        ? QString("ATK %1 · LINK %2").arg(attack).arg(c.level)
        : QString("ATK %1 / DEF %2").arg(attack, defense)) : QString();
    QVariantMap result{{"code", c.code}, {"name", c.name}, {"text", c.text}, {"kind", kind}, {"typeLabel", type},
            {"attribute", flags(c.attribute, 1010)}, {"race", flags(c.race, 1020)},
            {"baseRace",c.race},{"baseAttribute",c.attribute},
            {"type",c.type},{"attack",c.attack},{"defense",c.defense},{"baseAttack",c.attack},{"baseDefense",c.defense},
            {"printedAttack",c.attack},{"printedDefense",c.defense},
            {"level", c.level}, {"rank",c.level},{"link",c.level},{"alias",c.alias},
            {"leftScale",c.leftScale},{"rightScale",c.rightScale},{"stats", stats}, {"image", imagePath(code)}};
    const auto display=display_.constFind(code);
    if(display!=display_.cend()) {
        result["name"]=display->name;
        if(!display->ruby.isEmpty()) result["ruby"]=display->ruby;
        if(!display->text.isEmpty()) {
            result["ruleText"]=c.text;
            result["text"]=display->text;
        }
    }
    return result;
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
    const auto sensitivity=searchSensitivity(needle);
    if(numeric && declarable(exact,opcodes)) result.append(cardDetails(exact));
    for(const auto code:order_) {
        if(result.size()>=100) break;
        if(numeric && code==exact) continue;
        if(nameMatch(code,needle,sensitivity) && declarable(code,opcodes)) result.append(cardDetails(code));
    }
    return result;
}
QVariantList CardCatalog::deckSearch(const QString& text,const QVariantMap& filters,const QVariantMap& limits,
                                     SearchResult format) const {
    struct Term {QString word;bool exclude;qint64 code;Qt::CaseSensitivity sensitivity;};
    QList<Term> terms;
    static const QRegularExpression token(QStringLiteral(R"term((-?)"([^"]+)"|(-?)([^\s+]+))term"));
    const auto query=text.trimmed();
    const auto sensitivity=searchSensitivity(query);
    auto matches=token.globalMatch(query);
    while(matches.hasNext()) {
        const auto match=matches.next();
        const int group=match.hasCaptured(2)?2:4;
        const auto word=match.captured(group);
        const qint64 code=word.toUInt();
        terms.append({word,!match.captured(group-1).isEmpty(),QString::number(code)==word?code:-1,searchSensitivity(word)});
    }
    const bool effects=filters.value("effects").toBool();
    const int arrows=filters.value("linkMarkers").toInt();
    const int limitMask=filters.value("limitMask").toInt();
    QList<quint32> exact,other;
    const auto series = filters.value("series").toString();
    const auto sets = seriesCodes_.values(series);
    if(!series.isEmpty() && sets.isEmpty()) return {};
    const auto type=filters.value("type").toUInt(),attribute=filters.value("attribute").toUInt(),race=filters.value("race").toUInt();
    // 同组卡框或魔陷子类取并集，勾选的怪兽特性则必须全部具备。
    auto subtypes=filters.value("subtypes").toList();
    if(filters.value("subtype",-1).toInt()>=0)subtypes.append(filters.value("subtype"));
    quint32 frameMask=0;
    bool includePlain=false;
    for(const auto& value:subtypes) {
        const auto bit=value.toUInt();
        if(bit)frameMask|=bit;
        else includePlain=true;
    }
    const auto requiredTraits=filters.value("requiredTraits").toUInt();
    const int level=filters.value("level",-1).toInt();
    const int levelMin=filters.value("levelMin",level).toInt();
    const int levelMax=filters.value("levelMax",level).toInt();
    // 「效果」对应主卡组的橙色卡框。调整、反转等效果怪兽也可以属于这个范围。
    constexpr auto otherFrames=TYPE_RITUAL|TYPE_PENDULUM|TYPE_FUSION|TYPE_SYNCHRO|TYPE_XYZ|TYPE_LINK;
    const int scale=filters.value("scale",-1).toInt();
    const int scaleMin=filters.value("scaleMin",scale).toInt();
    const int scaleMax=filters.value("scaleMax",scale).toInt();
    const auto matchesScale=[&](int value) {
        return (scaleMin<0 || value>=scaleMin) && (scaleMax<0 || value<=scaleMax);
    };
    // 一次查询只解析一次攻守条件，避免对整张卡表逐条拼接键名、查询 QVariantMap。
    struct StatRange {
        bool active,unknown;
        int low,high;
        bool matches(int value) const {
            return unknown ? value<0 : value>=0 && value>=low && value<=high;
        }
    };
    const auto range=[&](const QString& key) {
        const bool unknown=filters.value(key+"Unknown").toBool();
        return StatRange{unknown || filters.contains(key+"Min") || filters.contains(key+"Max"),unknown,
            filters.value(key+"Min",0).toInt(),filters.value(key+"Max",std::numeric_limits<int>::max()).toInt()};
    };
    const auto attack=range("attack"),defense=range("defense");
    // 卡名链接先列出所点卡和同名异画，再按组卡顺序列出明确记述它的卡。
    const auto reference = filters.value("referenceCode").toUInt();
    QVector<quint32> related;
    if(reference) {
        const auto name = originalName(reference);
        if(name.isEmpty()) return {};
        related.append(reference);
        for(auto id : searchOrder_)
            if(id != reference && cards_.constFind(id)->name == name) related.append(id);
        related.append(mentionsByName_.value(name));
    }
    // 系列和卡名链接都展示全部候选，仍可叠加普通筛选。
    const bool limited = !reference && sets.isEmpty();
    const auto& candidates = reference ? related : searchOrder_;
    for(auto id:candidates) {
        const auto& c=*cards_.constFind(id);
        if(c.type&TYPE_TOKEN || (type && !(c.type&type)) || (attribute && !(c.attribute&attribute)) || (race && !(c.race&race)))continue;
        if(arrows && (!(c.type&TYPE_LINK) || (c.defense&arrows)!=arrows))continue;
        if(limitMask) {
            const int limit=limits.value(QString::number(c.alias?c.alias:id),3).toInt();
            if(limit<0 || limit>3 || !(limitMask&(1<<limit)))continue;
        }
        if(!sets.isEmpty() && std::none_of(sets.cbegin(), sets.cend(), [&](quint16 set) {
            for(auto bits = c.setcode; bits; bits >>= 16)
                if(check_setcode(quint16(bits), set)) return true;
            return false;
        })) continue;
        if((levelMin>=0 && c.level<levelMin) || (levelMax>=0 && c.level>levelMax))continue;
        if((c.type&requiredTraits)!=requiredTraits)continue;
        if(!subtypes.isEmpty()) {
            auto matched=c.type&frameMask;
            if(type==TYPE_MONSTER && (c.type&otherFrames))matched&=~quint64(TYPE_EFFECT);
            // 通常魔法和通常陷阱只有大类位，永续、仪式等子类型位与大类一起检查。
            if(!matched && !(includePlain && c.type==type))continue;
        }
        if((scaleMin>=0 || scaleMax>=0) && (!(c.type&TYPE_PENDULUM)
            || (!matchesScale(c.leftScale) && !matchesScale(c.rightScale))))continue;
        if(attack.active && (!(c.type&TYPE_MONSTER) || !attack.matches(c.attack)))continue;
        if(defense.active && (!(c.type&TYPE_MONSTER) || (c.type&TYPE_LINK) || !defense.matches(c.defense)))continue;
        // 先判断全部条件，再截取候选。完整卡名不能被前 200 条卡文命中挤掉。
        // 带空格、加号或连字符的完整卡名也可直接粘贴搜索。
        const bool literal=terms.size()>1 && nameMatch(id,query,sensitivity)==2;
        bool accepted=true,fullName=literal;
        for(const auto& term:terms) {
            if(literal)break;
            const int name=nameMatch(id,term.word,term.sensitivity);
            // 单关键词的普通命中已满时，只有完整卡名还能挤入前 200 名。
            if(limited && other.size()>=200 && terms.size()==1 && name!=2) {accepted=false;break;}
            const bool hit=name || id==term.code || (effects && textMatch(c,term.word,term.sensitivity));
            if(hit==term.exclude) {accepted=false;break;}
            if(name==2 && !term.exclude)fullName=true;
        }
        if(!accepted)continue;
        if(fullName)exact.append(id);
        else if(!limited || other.size()<200)other.append(id);
        if(limited && (exact.size()==200 || (terms.isEmpty() && other.size()==200)))break;
    }
    exact.append(other);
    QVariantList result;
    for(auto id:exact) {
        // 组卡器只给进入视口的候选取卡图，避免每次检索同步探测整页的图片文件。
        if(format==SearchResult::Summary) {
            const auto& c=*cards_.constFind(id);
            result.append(QVariantMap{{"code",id},{"name",cardName(id)},{"type",c.type},{"alias",c.alias},
                {"baseRace",c.race},{"baseAttribute",c.attribute},{"level",c.level},
                {"attack",c.attack},{"defense",c.defense},{"leftScale",c.leftScale},{"rightScale",c.rightScale}});
        } else result.append(limited?card(id):cardDetails(id));
        if(limited && result.size()==200)break;
    }
    return result;
}
QVariantList CardCatalog::cardsMentioning(quint32 code) const {
    QVariantList result;
    for(auto id : mentionsByName_.value(originalName(code))) result.append(cardDetails(id));
    return result;
}

QVariantList CardCatalog::practiceHandSearch(const QString& text, int limit) const {
    const auto needle = text.trimmed();
    if(needle.isEmpty() || limit <= 0) return {};
    const auto eligible = [this](quint32 id) {
        const auto type = cardType(id);
        return type && !(type & (TYPE_TOKEN | TYPES_EXTRA_DECK));
    };
    bool numeric = false;
    const auto code = needle.toUInt(&numeric);
    if(numeric && cards_.contains(code)) return eligible(code) ? QVariantList{cardDetails(code)} : QVariantList{};

    // 练习加牌只匹配当前显示的卡名。完整卡名优先，其余沿用组卡顺序。
    QVariantList result;
    QVector<quint32> partial;
    for(auto id : searchOrder_) {
        if(!eligible(id)) continue;
        const auto name = cardName(id);
        if(!name.compare(needle,Qt::CaseInsensitive)) {
            result.append(cardDetails(id));
            if(result.size() == limit) return result;
        } else if(partial.size() < limit && name.contains(needle,Qt::CaseInsensitive)) partial.append(id);
    }
    for(auto id : partial) {
        result.append(cardDetails(id));
        if(result.size() == limit) break;
    }
    return result;
}

QVariantList CardCatalog::search(const QString& text, int limit, SearchResult format) const {
    QVariantList result;
    const QString needle = text.trimmed();
    if(limit <= 0) return result;
    QSet<quint32> seen;
    const auto append = [&](quint32 id, const char* matchFlag = nullptr) {
        if(!id || seen.contains(id) || result.size() >= limit) return;
        seen.insert(id);
        // 查卡弹窗只需名字和原卡关系来合并异画，详情和图片等进入视口再取。
        auto row = format==SearchResult::Summary
            ? QVariantMap{{"code",id},{"name",cardName(id)},{"alias",cards_.constFind(id)->alias}}
            : cardDetails(id);
        if(matchFlag) row.insert(matchFlag,true);
        result.append(row);
    };
    bool isCode = false;
    const auto code = needle.toUInt(&isCode);
    if(isCode && cards_.contains(code)) { append(code); return result; }
    // 在截取上限前排好优先级，短卡名也能先看到本卡、异画和直接记述。
    const auto sensitivity=searchSensitivity(needle);
    QVector<quint32> partialNames;
    QSet<quint32> exactMentions, partialMentions;
    for(const auto id : searchOrder_) {
        const auto& name = cards_.constFind(id)->name;
        const int match=nameMatch(id,needle,sensitivity);
        if(!match) continue;
        const bool exact=match==2;
        const auto original = cardCodesByName_.value(name);
        if(exact) {
            append(original);
            append(id);
        } else partialNames.append(id);
        if(!needle.isEmpty() && id == original) {
            auto& mentions = exact ? exactMentions : partialMentions;
            for(auto ref : mentionsByName_.value(name)) mentions.insert(ref);
        }
    }
    // 多个卡名的记述合并后仍按同一顺序展示，不按被记述的卡名分段。
    const auto appendMentions = [&](const QSet<quint32>& mentions) {
        if(mentions.isEmpty()) return;
        for(auto id : searchOrder_) {
            if(result.size() >= limit) break;
            if(mentions.contains(id)) append(id,"mentioned");
        }
    };
    appendMentions(exactMentions);
    for(auto id : partialNames) append(id);
    appendMentions(partialMentions);
    // 系列名、灵摆效果等普通卡文命中只补足剩余位置，保留卡名与记述的优先级。
    for(auto id : searchOrder_) {
        if(result.size() >= limit) break;
        if(!seen.contains(id) && textMatch(cards_.constFind(id).value(),needle,sensitivity))
            append(id,"textMatch");
    }
    return result;
}

}
