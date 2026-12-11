#include "deck_document.h"
#include "player_files.h"
#include <QFile>
#include <QFileInfo>
#include <QSaveFile>
#include <QSet>
#include <QTextStream>
#include <algorithm>
#include <QDateTime>

namespace sidera {
namespace { const QStringList keys={"main","extra","side"}; }
void DeckDocument::setBanlists(const QVariantList& lists) {
    banlists_=lists;banlistIndex_=0;
    limits_=lists.isEmpty()?QVariantMap{}:lists.first().toMap().value("limits").toMap();
    emit changed();
}
void DeckDocument::setBanlistIndex(int index) {
    if(index<0 || index>=banlists_.size() || index==banlistIndex_)return;
    banlistIndex_=index;limits_=banlists_[index].toMap().value("limits").toMap();emit changed();
}
int DeckDocument::cardLimit(quint32 code) const {
    const auto card=cardInfo?cardInfo(code):QVariantMap{};
    const auto alias=card.value("alias").toUInt();
    return limits_.value(QString::number(alias?alias:code),3).toInt();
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
bool DeckList::write(const QUrl& url,QString& error) const {
    if(!url.isLocalFile()) {error=QStringLiteral("请选择本地保存位置");return false;}
    QSaveFile file(url.toLocalFile());
    if(!file.open(QIODevice::WriteOnly)) {error=QStringLiteral("无法保存卡组：%1").arg(file.errorString());return false;}
    QByteArray bytes="#created by Sidera YGO\n";
    for(int z=0;z<3;++z) {bytes+=(z==0?"#main\n":z==1?"#extra\n":"!side\n");for(auto id:zones[z])bytes+=QByteArray::number(id)+'\n';}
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
    QVariantList result;
    for(int z=0;z<3;++z) {
        QVariantList cards;for(auto id:deck_.zones[z]) {
            auto card=cardInfo?cardInfo(id):QVariantMap{};
            card["code"]=id;if(card.value("name").toString().isEmpty())card["name"]=QStringLiteral("未收录卡片 %1").arg(id);
            card["limit"]=cardLimit(id);
            cards.append(card);
        }
        result.append(QVariantMap{{"name",QStringList{QStringLiteral("主卡组"),QStringLiteral("额外卡组"),QStringLiteral("副卡组")}[z]},{"cards",cards},{"zone",z}});
    }
    return result;
}
QString DeckDocument::title() const {return siding_?QStringLiteral("换备"):file_.isEmpty()?QStringLiteral("未命名卡组"):QFileInfo(file_.toLocalFile()).completeBaseName();}
QVariantMap DeckDocument::fileTimes() const {
    const QFileInfo info(file_.toLocalFile());if(!info.isFile())return {};
    return {{"created",info.birthTime().toLocalTime().toString("yyyy-MM-dd HH:mm")},{"modified",info.lastModified().toLocalTime().toString("yyyy-MM-dd HH:mm")},{"modifiedAt",info.lastModified().toMSecsSinceEpoch()}};
}
void DeckDocument::edited() {dirty_=true;error_.clear();emit changed();}
bool DeckDocument::open(const QUrl& file) {
    if(siding_) return false;
    DeckList next;if(!DeckList::read(file,next,error_)) {emit changed();return false;}
    const auto local=keepPlayerFile(libraryDirectory_,file,"ydk",error_);
    if(local.isEmpty()) {emit changed();return false;}
    deck_=next;file_=local;dirty_=false;
    const auto modified=QFileInfo(file.toLocalFile()).lastModified().date();QDate best;int selected=-1;
    for(int i=0;i<banlists_.size();++i) {
        const auto list=banlists_[i].toMap();const auto date=QDate::fromString(list["effectiveDate"].toString(),Qt::ISODate);
        if(list["ocg"].toBool() && date.isValid() && date<=modified && (!best.isValid() || date>best)){best=date;selected=i;}
    }
    if(selected>=0)setBanlistIndex(selected);
    emit changed();return true;
}
bool DeckDocument::writeLocal(const DeckList& deck,const QUrl& target,QUrl& current) {
    if(!deck.write(target,error_)) return false;
    const auto local=keepPlayerFile(libraryDirectory_,target,"ydk",error_);
    if(local.isEmpty()) {
        error_=QStringLiteral("已保存到所选位置。")+error_;
        return false;
    }
    current=local;
    return true;
}
bool DeckDocument::save(const QUrl& file) {
    if(siding_) return false;
    if(!writeLocal(deck_,file,file_)) {emit changed();return false;}
    dirty_=false;emit changed();return true;
}
bool DeckDocument::saveDraft(const QUrl& file) {
    if(!siding_)return save(file);
    if(!writeLocal(draft_,file,draftFile_)) {emit changed();return false;}
    draftDirty_=false;emit changed();return true;
}
void DeckDocument::clear() {if(siding_)return;deck_={};file_={};edited();}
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
    deck_.zones[zone].append(code);edited();return true;
}
bool DeckDocument::remove(int zone,int index) {
    if(siding_ || zone<0 || zone>2 || index<0 || index>=deck_.zones[zone].size())return false;
    deck_.zones[zone].removeAt(index);edited();return true;
}
bool DeckDocument::move(int from,int index,int to,int before) {
    if(from<0 || from>2 || to<0 || to>2 || index<0 || index>=deck_.zones[from].size())return false;
    const auto id=deck_.zones[from][index];
    if(!accepts(id,to) || (from!=to && deck_.zones[to].size()>=(siding_?90:to==0?60:15)))return false;
    deck_.zones[from].removeAt(index);
    if(from==to && before>index)--before;
    if(before<0 || before>deck_.zones[to].size())before=int(deck_.zones[to].size());
    deck_.zones[to].insert(before,id);edited();return true;
}
void DeckDocument::sort() {
    QMap<quint32,QVariantMap> cards;
    for(const auto& zone:deck_.zones)for(auto id:zone)if(!cards.contains(id))cards[id]=cardInfo?cardInfo(id):QVariantMap{};
    // 与原版 DataManager::deck_sort_lv 一致：类型、等级、攻守，最后卡号。
    const auto less=[&](quint32 a,quint32 b){
        const auto& left=cards[a];const auto& right=cards[b];
        const auto x=left.value("type").toUInt(),y=right.value("type").toUInt();
        if((x&7)!=(y&7))return (x&7)<(y&7);
        if((x&7)==1) {
            const auto tx=(x&0x48020c0)?(x&0x48020c1):(x&0x31),ty=(y&0x48020c0)?(y&0x48020c1):(y&0x31);
            if(tx!=ty)return tx<ty;
            for(const auto* key:{"level","attack","defense"})if(left.value(key).toInt()!=right.value(key).toInt())return left.value(key).toInt()>right.value(key).toInt();
        } else if((x&0xfffffff8)!=(y&0xfffffff8))return (x&0xfffffff8)<(y&0xfffffff8);
        return a<b;
    };
    for(auto& zone:deck_.zones)std::stable_sort(zone.begin(),zone.end(),less);edited();
}
void DeckDocument::beginSide(const DeckList& deck) {
    // 换备是本场比赛的临时副本，保留玩家可能尚未保存的编辑稿。
    if(!siding_) {draft_=deck_;draftFile_=file_;draftDirty_=dirty_;}
    baseline_=deck_=deck;siding_=true;dirty_=false;error_.clear();emit changed();
}
void DeckDocument::endSide() {
    if(siding_) {siding_=false;deck_=draft_;file_=draftFile_;dirty_=draftDirty_;error_.clear();emit changed();}
}
void DeckDocument::resetSide() {if(siding_){deck_=baseline_;dirty_=false;error_.clear();emit changed();}}
}
