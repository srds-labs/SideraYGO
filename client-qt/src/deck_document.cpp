#include "../../gframe/deck_manager.h"
#include "../../gframe/deck_share.h"
#include "deck_document.h"
#include "card_order.h"
#include "player_files.h"
#include "resource_update.h"
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSaveFile>
#include <QSet>
#include <QTextStream>
#include <QUrlQuery>
#include <QtEndian>
#include <algorithm>
#include <utility>
#include <QDateTime>

namespace sidera {
namespace { const QStringList keys={"main","extra","side"}; }
void DeckDocument::setBanlists(const QVariantList& lists) {
    banlists_=lists;banlistIndex_=0;
    limits_=lists.isEmpty()?QVariantMap{}:lists.first().toMap().value("limits").toMap();
    notifyChanged();
}
void DeckDocument::setBanlistIndex(int index) {
    if(index<0 || index>=banlists_.size() || index==banlistIndex_)return;
    banlistIndex_=index;limits_=banlists_[index].toMap().value("limits").toMap();notifyChanged();
}
int DeckDocument::cardLimit(quint32 code) const {
    const auto card=cardInfo?cardInfo(code):QVariantMap{};
    const auto alias=card.value("alias").toUInt();
    return cardLimit(code,alias);
}
QStringList DeckDocument::problems() const {
    QStringList result;
    if(deck_.zones[0].size()<40 || deck_.zones[0].size()>60)result.append(QStringLiteral("主卡组需为 40–60 张（当前 %1 张）").arg(deck_.zones[0].size()));
    if(deck_.zones[1].size()>15)result.append(QStringLiteral("额外卡组不能超过 15 张"));
    if(deck_.zones[2].size()>15)result.append(QStringLiteral("副卡组不能超过 15 张"));
    QMap<quint32,int> counts;QMap<quint32,QString> names;QSet<quint32> unknown;
    for(int z=0;z<3;++z)for(auto code:deck_.zones[z]) {
        const auto card=cardInfo?cardInfo(code):QVariantMap{};
        if(card.isEmpty() || card.value("kind")=="unknown") {
            if(!unknown.contains(code))result.append(QStringLiteral("未收录卡片 %1，无法检查").arg(code));
            unknown.insert(code);continue;
        }
        const auto type=card.value("type").toUInt();const auto name=card.value("name").toString();
        if(type&0x4000)result.append(QStringLiteral("%1：衍生物不能加入卡组").arg(name));
        else if(!accepts(code,z))result.append(QStringLiteral("%1：所在区域不正确").arg(name));
        const auto alias=card.value("alias").toUInt();const auto id=alias?alias:code;
        ++counts[id];names[id]=name;
    }
    for(auto it=counts.cbegin();it!=counts.cend();++it) {
        const int limit=limits_.value(QString::number(it.key()),3).toInt();
        if(it.value()>limit)result.append(QStringLiteral("%1：合计 %2 张，限 %3 张").arg(names.value(it.key())).arg(it.value()).arg(limit));
    }
    return result;
}
QVariantMap DeckList::data() const {
    QVariantMap result;
    for(int z=0;z<3;++z) {QVariantList ids;for(auto id:zones[z]) ids.append(id);result[keys[z]]=ids;}
    return result;
}
bool DeckList::fromData(const QVariantMap& data,DeckList& result,QString& error) {
    DeckList next;
    for(int z=0;z<3;++z) {
        const auto list=data.value(keys[z]).toList();
        if(list.size()>90) {error=QStringLiteral("卡组张数超出范围");return false;}
        for(const auto& value:list) {
            bool ok=false;const auto id=value.toULongLong(&ok);
            if(!ok || !id || id>0xffffffffu) {error=QStringLiteral("卡组包含无效卡号");return false;}
            next.zones[z].append(quint32(id));
        }
    }
    result=next;error.clear();return true;
}
bool DeckList::read(const QUrl& url,DeckList& result,QString& error) {
    if(!url.isLocalFile()) {error=QStringLiteral("请选择本地 YDK 文件");return false;}
    QFile file(url.toLocalFile());
    if(!file.open(QIODevice::ReadOnly|QIODevice::Text) || file.size()>65536) {error=QStringLiteral("无法读取卡组文件");return false;}
    DeckList next;int zone=0;QTextStream stream(&file);
    while(!stream.atEnd()) {
        auto line=stream.readLine().trimmed();
        if(line=="#main") zone=0;else if(line=="#extra") zone=1;else if(line=="!side") zone=2;
        else if(!line.isEmpty() && !line.startsWith('#')) {
            bool ok=false;const auto id=line.toUInt(&ok);
            if(!ok || !id || next.zones[zone].size()>=90) {error=QStringLiteral("卡组包含无效卡号或过多卡片");return false;}
            next.zones[zone].append(id);
        }
    }
    result=next;error.clear();return true;
}
QByteArray DeckList::toYdk() const {
    QByteArray bytes="#created by Sidera YGO\n";
    for(int z=0;z<3;++z) {bytes+=(z==0?"#main\n":z==1?"#extra\n":"!side\n");for(auto id:zones[z])bytes+=QByteArray::number(id)+'\n';}
    return bytes;
}
bool DeckList::write(const QUrl& url,QString& error) const {
    if(!url.isLocalFile()) {error=QStringLiteral("请选择本地保存位置");return false;}
    QSaveFile file(url.toLocalFile());
    if(!file.open(QIODevice::WriteOnly)) {error=QStringLiteral("无法保存卡组：%1").arg(file.errorString());return false;}
    const auto bytes=toYdk();
    if(file.write(bytes)!=bytes.size() || !file.commit()) {error=QStringLiteral("保存失败，原文件未替换");return false;}
    error.clear();return true;
}
QString DeckList::validate(const DeckList* original) const {
    if(zones[0].isEmpty() || zones[0].size()>60 || zones[1].size()>15 || zones[2].size()>15)
        return QStringLiteral("主卡组需为 1–60 张，额外与副卡组各不超过 15 张；具体规则由房间校验。");
    if(original) {
        for(int z=0;z<3;++z) if(zones[z].size()!=original->zones[z].size())
            return QStringLiteral("换备后须恢复为主卡组 %1、额外 %2、副卡组 %3 张。").arg(original->zones[0].size()).arg(original->zones[1].size()).arg(original->zones[2].size());
        QMap<quint32,int> before,after;
        for(int z=0;z<3;++z) {for(auto id:original->zones[z])++before[id];for(auto id:zones[z])++after[id];}
        if(before!=after)return QStringLiteral("换备不能增加或移除整套卡组中的卡片。");
    }
    return {};
}
QString DeckList::boxKind(const std::function<quint32(quint32)>& typeOf) const {
    // 同数量先看主卡组，仍相同则优先灵摆、仪式；副卡组不参与。
    const quint32 masks[]={0x1000000,0x80,0x40,0x2000,0x800000,0x4000000};
    const QString names[]={"pendulum","ritual","fusion","synchro","xyz","link"};
    int total[6]={},main[6]={};bool effect=false,spell=false,trap=false;
    for(int zone=0;zone<2;++zone)for(auto code:zones[zone]) {
        const auto type=typeOf(code);
        effect|=(type&0x21)==0x21;spell|=bool(type&2);trap|=bool(type&4);
        if(!(type&1))continue;
        for(int i=0;i<6;++i)if(type&masks[i]){++total[i];if(zone==0)++main[i];}
    }
    int best=-1;
    for(int i=0;i<6;++i)if(total[i]>0 && (best<0 || total[i]>total[best] || (total[i]==total[best] && main[i]>main[best])))best=i;
    return best>=0?names[best]:effect?QString("effect"):spell?QString("spell"):trap?QString("trap"):QString("normal");
}
QVariantList DeckDocument::sections() const {
    if(!sectionsCache_.isEmpty())return sectionsCache_;
    QVariantList result;
    for(int z=0;z<3;++z) {
        QVariantList cards;for(auto id:deck_.zones[z]) {
            auto card=cardInfo?cardInfo(id):QVariantMap{};
            card["code"]=id;if(card.value("name").toString().isEmpty())card["name"]=QStringLiteral("未收录卡片 %1").arg(id);
            const auto alias=card.value("alias").toUInt();
            card["limit"]=cardLimit(id,alias);
            cards.append(card);
        }
        QVariantMap section{{"name",QStringList{QStringLiteral("主卡组"),QStringLiteral("额外卡组"),QStringLiteral("副卡组")}[z]},{"cards",cards},{"zone",z}};
        if(siding_)section["targetCount"]=int(baseline_.zones[z].size());
        result.append(section);
    }
    sectionsCache_=result;
    return result;
}
static bool emptyDeck(const DeckList& deck) {
    return deck.zones[0].isEmpty() && deck.zones[1].isEmpty() && deck.zones[2].isEmpty();
}
QString DeckDocument::deckLink() const {
    if(siding_ || emptyDeck(deck_)) return {};
    ygo::DeckArray cards;
    const auto copyZone = [](const auto& zone) { return std::vector<uint32_t>(zone.begin(),zone.end()); };
    cards.main=copyZone(deck_.zones[0]);
    cards.extra=copyZone(deck_.zones[1]);
    cards.side=copyZone(deck_.zones[2]);
    return QString::fromStdString(ygo::ExportDeckLink(cards, file_.isEmpty() ? std::string{} : title().toStdString()));
}
QString DeckDocument::ydkeLink() const {
    if(siding_ || emptyDeck(deck_))return {};
    QByteArray link="ydke://";
    for(const auto& zone:deck_.zones) {
        QByteArray bytes(zone.size()*4,Qt::Uninitialized);
        if(!zone.isEmpty())qToLittleEndian<quint32>(zone.constData(),zone.size(),bytes.data());
        link+=bytes.toBase64();
        link+='!';
    }
    return QString::fromLatin1(link);
}
namespace {
struct SharedDeck {
    DeckList cards;
    QString name;
};

bool appendCopies(QVector<quint32>& zone, quint32 code, uint copies) {
    if(!code || !copies || copies>90-zone.size())return false;
    for(uint i=0;i<copies;++i)zone.append(code);
    return true;
}

// 对应 ExportDeckLink 的 v1。前两个字节是各区条目数，每条为 2 位数量和 27 位卡号。
bool readCompactDeck(const QString& payload, DeckList& deck) {
    const auto encoded=payload.toLatin1();
    const auto bytes=QByteArray::fromBase64(encoded,QByteArray::Base64UrlEncoding|QByteArray::AbortOnBase64DecodingErrors);
    if(bytes.size()<2 || bytes.toBase64(QByteArray::Base64UrlEncoding|QByteArray::OmitTrailingEquals)!=encoded)return false;
    const int counts[]={quint8(bytes[0]),quint8(bytes[1])>>4,quint8(bytes[1])&15};
    const int bits=16+29*(counts[0]+counts[1]+counts[2]);
    if(bytes.size()!=(bits+7)/8)return false;
    int offset=16;
    auto read=[&](int width) {
        quint32 value=0;
        for(int i=0;i<width;++i,++offset)
            value=(value<<1)|((quint8(bytes[offset/8])>>(7-offset%8))&1);
        return value;
    };
    for(int z=0;z<3;++z)for(int i=0;i<counts[z];++i) {
        const auto copies=read(2);
        if(!appendCopies(deck.zones[z],read(27),copies))return false;
    }
    return read((8-bits%8)%8)==0;
}

// YDKe 的首段是区分大小写的标准 Base64，不能让 QUrl 按主机名处理。
bool readYdke(const QString& payload, DeckList& deck) {
    auto parts=payload.split('!');
    if(parts.size()==4 && parts.last().isEmpty())parts.removeLast();
    if(parts.size()!=3)return false;
    for(int z=0;z<3;++z) {
        const auto encoded=parts[z].toLatin1();
        if(encoded.isEmpty())continue;
        const auto bytes=QByteArray::fromBase64(encoded,QByteArray::AbortOnBase64DecodingErrors);
        if(bytes.size()%4 || bytes.size()>90*4 || bytes.toBase64()!=encoded)return false;
        auto& zone=deck.zones[z];
        zone.resize(bytes.size()/4);
        qFromLittleEndian<quint32>(bytes.constData(),zone.size(),zone.data());
        if(zone.contains(0))return false;
    }
    return true;
}

std::optional<SharedDeck> parseDeckLink(const QString& text) {
    if(text.size()>16384)return {};
    const auto link=text.trimmed();
    if(link.startsWith("ydke://",Qt::CaseInsensitive)) {
        SharedDeck result;
        if(!readYdke(link.mid(7),result.cards) || emptyDeck(result.cards))return {};
        result.name=QStringLiteral("导入的卡组");
        return result;
    }
    const QUrl url(link,QUrl::StrictMode);
    if(!url.isValid() || (url.scheme()!="http" && url.scheme()!="https") || url.host()!="deck.ourygo.top"
       || !url.userInfo().isEmpty() || (!url.path().isEmpty() && url.path()!="/"))return {};
    const QUrlQuery query(url);
    auto field=[&](const QString& key) {
        const auto items=query.allQueryItemValues(key,QUrl::FullyDecoded);
        return items.size()==1 ? items.first() : QString{};
    };
    if(field("ygotype")!="deck")return {};
    SharedDeck result;
    const auto version=field("v");
    if(version=="1") {
        if(!readCompactDeck(field("d"),result.cards))return {};
    } else if(version=="0") {
        // v0 用下划线分隔卡号，重复数量写在星号后面。空区域也要保留。
        for(int z=0;z<3;++z) {
            const auto section=field(keys[z]);
            if(section.isNull())return {};
            if(section.isEmpty())continue;
            for(const auto& entry:section.split('_')) {
                const auto pair=entry.split('*');
                if(pair.size()>2)return {};
                for(const auto& part:pair)
                    if(part.isEmpty() || !std::all_of(part.cbegin(),part.cend(),[](QChar c){return c>='0' && c<='9';}))return {};
                if(!appendCopies(result.cards.zones[z],pair.first().toUInt(),pair.size()==2?pair.last().toUInt():1))return {};
            }
        }
    } else return {};
    if(emptyDeck(result.cards))return {};
    result.name=playerFileBaseName(field("name"),".ydk");
    if(result.name.isEmpty() || result.name.size()>230)result.name=QStringLiteral("导入的卡组");
    return result;
}
}

std::optional<DeckList> DeckDocument::sharedList(const QString& text) {
    const auto incoming=parseDeckLink(text);
    if(!incoming)return {};
    return incoming->cards;
}

bool DeckDocument::validDeckLink(const QString& text) const {
    return parseDeckLink(text).has_value();
}

QString DeckDocument::importDeckLink(const QString& text) {
    if(siding_ || libraryDirectory_.isEmpty())return QStringLiteral("暂时无法导入卡组。");
    const auto incoming=parseDeckLink(text);
    if(!incoming)return QStringLiteral("请粘贴有效的卡组链接。");
    const QDir folder(libraryDirectory_);
    QString base=incoming->name;
    for(int n=2;folder.exists(base+".ydk");++n)base=incoming->name+QString(" (%1)").arg(n);
    return createLibraryDeck(incoming->cards,libraryDirectory_,base);
}

QString DeckDocument::title() const {return siding_?QStringLiteral("换备"):file_.isEmpty()?QStringLiteral("未命名卡组"):QFileInfo(file_.toLocalFile()).completeBaseName();}
QVariantMap DeckDocument::fileTimes() const {
    const QFileInfo info(file_.toLocalFile());if(!info.isFile())return {};
    return {{"created",info.birthTime().toLocalTime().toString("yyyy-MM-dd HH:mm")},{"modified",info.lastModified().toLocalTime().toString("yyyy-MM-dd HH:mm")},{"modifiedAt",info.lastModified().toMSecsSinceEpoch()}};
}
static bool sameDeck(const DeckList& a,const DeckList& b) {
    return std::equal(std::begin(a.zones),std::end(a.zones),std::begin(b.zones));
}
void DeckDocument::edited(const DeckList& previous) {
    if(sameDeck(previous,deck_))return;
    if(!siding_) {
        // 三个 QVector 共享未改动的数据，一次操作只保存一个撤销点。
        if(history_.size()>=100)history_.removeFirst();
        history_.append(previous);
    }
    dirty_=siding_ || !saved_ || !sameDeck(*saved_,deck_);
    error_.clear();notifyChanged();
}
bool DeckDocument::undo() {
    if(!canUndo())return false;
    deck_=history_.takeLast();
    dirty_=!saved_ || !sameDeck(*saved_,deck_);
    error_.clear();notifyChanged();return true;
}
bool DeckDocument::open(const QUrl& file) {
    if(siding_) return false;
    DeckList next;if(!DeckList::read(file,next,error_)) {notifyChanged();return false;}
    const auto local=importExternal_?keepPlayerFile(libraryDirectory_,file,"ydk",error_):file;
    if(local.isEmpty()) {notifyChanged();return false;}
    deck_=next;file_=local;dirty_=false;saved_=deck_;history_.clear();
    const auto modified=QFileInfo(file.toLocalFile()).lastModified().date();QDate best;int selected=-1;
    for(int i=0;i<banlists_.size();++i) {
        const auto list=banlists_[i].toMap();const auto date=QDate::fromString(list["effectiveDate"].toString(),Qt::ISODate);
        if(list["ocg"].toBool() && date.isValid() && date<=modified && (!best.isValid() || date>best)){best=date;selected=i;}
    }
    if(selected>=0)setBanlistIndex(selected);
    notifyChanged();return true;
}
bool DeckDocument::writeLocal(const DeckList& deck,const QUrl& target,QUrl& current) {
    if(!deck.write(target,error_)) return false;
    const auto local=importExternal_?keepPlayerFile(libraryDirectory_,target,"ydk",error_):target;
    if(local.isEmpty()) {
        error_=QStringLiteral("已保存到所选位置。")+error_;
        return false;
    }
    current=local;
    return true;
}
bool DeckDocument::save(const QUrl& file) {
    if(siding_) return false;
    if(!writeLocal(deck_,file,file_)) {notifyChanged();return false;}
    saved_=deck_;dirty_=false;notifyChanged();return true;
}
bool DeckDocument::exportFile(const QUrl& file) {
    if(siding_)return false;
    if(!file_.isEmpty() && QFileInfo(file.toLocalFile())==QFileInfo(file_.toLocalFile())) {
        error_=QStringLiteral("请选择其他文件，或直接保存当前卡组。");
        notifyChanged();return false;
    }
    const bool ok=deck_.write(file,error_);
    notifyChanged();return ok;
}
QString DeckDocument::saveDirectory() const {
    // 库内的卡组沿用原文件夹，外部文件和未命名的牌表存到库根目录。
    return inPlayerDirectory(libraryDirectory_,file_)?QFileInfo(file_.toLocalFile()).absolutePath():libraryDirectory_;
}
QString DeckDocument::suggestedCopyName() const {
    if(file_.isEmpty() || libraryDirectory_.isEmpty())return {};
    const QDir folder(saveDirectory());
    const auto base=title()+QStringLiteral(" - 副本");
    auto name=base;
    for(int n=2;folder.exists(name+".ydk");++n)name=base+QString(" (%1)").arg(n);
    return name;
}
static QString deckNameError(const QString& base) {
    if(base.isEmpty())return QStringLiteral("请输入有效的卡组名，不能包含路径或保留字符。");
    if(base.size()>251)return QStringLiteral("卡组名过长，请缩短后再试。");
    return {};
}
QString DeckDocument::saveAs(const QString& name) {
    if(siding_ || libraryDirectory_.isEmpty())return QStringLiteral("暂时无法保存到卡组库。");
    const auto base=playerFileBaseName(name,".ydk");
    if(const auto problem=deckNameError(base);!problem.isEmpty())return problem;
    return createLibraryDeck(deck_,saveDirectory(),base);
}
QString DeckDocument::createLibraryDeck(const DeckList& cards,const QString& directory,const QString& base) {
    const QDir folder(directory);
    const auto path=folder.filePath(base+".ydk");
    try {validateResourceLocation(path);}
    catch(const std::exception&){return QStringLiteral("不能保存到链接目录或链接文件。");}
    if(QFileInfo::exists(path))return QStringLiteral("已有同名卡组，请换一个名字。");
    const auto target=QUrl::fromLocalFile(path);
    if(!folder.mkpath(".") || !writeNewPlayerFile(target,cards.toYdk()))
        return QStringLiteral("无法新建卡组，请检查名称和目录权限。");
    deck_=cards;file_=target;saved_=deck_;dirty_=false;history_.clear();error_.clear();
    notifyChanged();return {};
}
QString DeckDocument::checkLibraryFile(const QUrl& expected) const {
    const QFileInfo info(file_.toLocalFile());
    if(siding_ || file_!=expected || !saved_ || info.suffix().compare("ydk",Qt::CaseInsensitive)
       || !inPlayerDirectory(libraryDirectory_,file_) || !info.isFile())
        return QStringLiteral("只能操作当前卡组库中的卡组。");
    const auto path=info.absoluteFilePath();
    try {validateResourceLocation(path);}
    catch(const std::exception&){return QStringLiteral("不能操作链接文件或链接目录中的卡组。");}
    // 核对上次打开或保存的牌表，避免移动其他窗口刚写入的版本。
    DeckList disk;QString error;
    if(!DeckList::read(file_,disk,error) || !sameDeck(disk,*saved_))
        return QStringLiteral("卡组文件已变动，请重新打开后再试。");
    return {};
}
QString DeckDocument::renameDeck(const QUrl& expected,const QString& name) {
    if(const auto problem=checkLibraryFile(expected);!problem.isEmpty())return problem;
    const auto base=playerFileBaseName(name,".ydk");
    if(const auto problem=deckNameError(base);!problem.isEmpty())return problem;
    const QFileInfo source(file_.toLocalFile());
    if(base==source.completeBaseName())return {};
    const QFileInfo target(source.dir(),base+"."+source.suffix());
    if(target.isSymLink() || target.isJunction() || (target.exists() && target!=source))
        return QStringLiteral("已有同名卡组，请换一个名字。");
    if(!QFile::rename(source.absoluteFilePath(),target.absoluteFilePath()))
        return QStringLiteral("无法重命名，请检查文件名或卡组是否被占用。");
    // 只更新文件位置，保留尚未保存的编辑、撤销记录和原来的保存点。
    file_=QUrl::fromLocalFile(target.absoluteFilePath());
    error_.clear();notifyChanged();return {};
}
QString DeckDocument::recycleDeck(const QUrl& expected) {
    if(const auto problem=checkLibraryFile(expected);!problem.isEmpty())return problem;
    const auto path=QFileInfo(file_.toLocalFile()).absoluteFilePath();
    if(!(recycler_?recycler_(path):QFile::moveToTrash(path)))
        return QStringLiteral("无法移到回收站，请检查卡组文件是否被占用。");
    openSnapshot({});
    return {};
}
bool DeckDocument::saveDraft(const QUrl& file) {
    if(!siding_)return save(file);
    if(!writeLocal(draft_,file,draftFile_)) {notifyChanged();return false;}
    saved_=draft_;draftDirty_=false;notifyChanged();return true;
}
void DeckDocument::clear() {
    if(siding_)return;
    history_.clear();saved_.reset();deck_={};file_={};dirty_=true;error_.clear();notifyChanged();
}
bool DeckDocument::accepts(quint32 code,int zone) const {
    const auto card=cardInfo?cardInfo(code):QVariantMap{};
    const auto type=card.value("type").toUInt();
    if(type&0x4000) return false;
    return zone==2 || !type || ((type&(0x40|0x2000|0x800000|0x4000000))?zone==1:zone==0);
}
bool DeckDocument::add(quint32 code,int zone) {
    if(siding_ || !cardInfo || cardInfo(code).value("name").toString().isEmpty()) return false;
    if(zone<0)zone=accepts(code,0)?0:1;
    if(zone>2 || !accepts(code,zone) || deck_.zones[zone].size()>=(zone==0?60:15))return false;
    const auto previous=deck_;
    deck_.zones[zone].append(code);edited(previous);return true;
}
bool DeckDocument::duplicateCard(int zone,int index) {
    if(siding_ || !cardInfo || zone<0 || zone>2 || index<0 || index>=deck_.zones[zone].size())return false;
    if(deck_.zones[zone].size()>=(zone==0?60:15))return false;
    const auto code=deck_.zones[zone].at(index);
    const auto info=cardInfo(code);
    if(info.value("name").toString().isEmpty() || info.value("kind")=="unknown" || !accepts(code,zone))return false;
    const auto identity=[&](quint32 id) {
        const auto alias=cardInfo(id).value("alias").toUInt();
        return alias?alias:id;
    };
    const auto target=identity(code);
    int count=0;
    for(const auto& pile:deck_.zones)for(auto id:pile)
        if(identity(id)==target && ++count>=3)return false;
    const auto previous=deck_;
    deck_.zones[zone].insert(index+1,code);
    edited(previous);return true;
}
bool DeckDocument::remove(int zone,int index) {
    if(siding_ || zone<0 || zone>2 || index<0 || index>=deck_.zones[zone].size())return false;
    const auto previous=deck_;
    deck_.zones[zone].removeAt(index);edited(previous);return true;
}
bool DeckDocument::move(int from,int index,int to,int before) {
    if(from<0 || from>2 || to<0 || to>2 || index<0 || index>=deck_.zones[from].size())return false;
    const auto id=deck_.zones[from][index];
    if(!accepts(id,to) || (from!=to && deck_.zones[to].size()>=(siding_?90:to==0?60:15)))return false;
    const auto previous=deck_;
    deck_.zones[from].removeAt(index);
    if(from==to && before>index)--before;
    if(before<0 || before>deck_.zones[to].size())before=int(deck_.zones[to].size());
    deck_.zones[to].insert(before,id);edited(previous);return true;
}
void DeckDocument::openSnapshot(const DeckList& deck) {
    deck_=deck;
    sortCards();
    file_={};saved_=deck_;dirty_=false;
    history_.clear();error_.clear();notifyChanged();
}
void DeckDocument::sort() {
    const auto previous=deck_;
    sortCards();
    edited(previous);
}
void DeckDocument::sortCards() {
    for(auto& zone:deck_.zones)zone=sortedCodes(zone);
}
QList<quint32> DeckDocument::sortedCodes(QList<quint32> codes) const {
    if(codes.size()<2)return codes;
    QHash<quint32,CardOrderKey> keysByCode;
    for(auto id : std::as_const(codes)) {
        if(keysByCode.contains(id)) continue;
        const auto card = cardInfo ? cardInfo(id) : QVariantMap{};
        keysByCode.insert(id,{id,card.value("type").toULongLong(),card.value("level").toInt(),
                              card.value("attack").toInt(),card.value("defense").toInt()});
    }
    std::stable_sort(codes.begin(),codes.end(),[&](quint32 a,quint32 b) {
        return keysByCode.value(a) < keysByCode.value(b);
    });
    return codes;
}
void DeckDocument::beginSide(const DeckList& currentDeck,const DeckList& matchDeck) {
    // 换备是本场比赛的临时副本，保留玩家可能尚未保存的编辑稿。
    if(!siding_) {draft_=deck_;draftFile_=file_;draftDirty_=dirty_;}
    // 从上一局牌表继续换备，重置和校验始终以本场首局为准。
    deck_=currentDeck;baseline_=matchDeck;
    siding_=true;dirty_=false;error_.clear();notifyChanged();
}
void DeckDocument::endSide() {
    if(siding_) {siding_=false;deck_=draft_;file_=draftFile_;dirty_=draftDirty_;error_.clear();notifyChanged();}
}
void DeckDocument::resetSide() {if(siding_){deck_=baseline_;dirty_=false;error_.clear();notifyChanged();}}
}
