#include "replay_index.h"
#include "replay_setup.h"
#include "replay_events.h"
#include "player_files.h"
#include "resource_update.h"
#include "card_catalog.h"
#include "duel_protocol.h"
#include <QDirIterator>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QCryptographicHash>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QSaveFile>
#include <QPromise>
#include <QRegularExpression>
#include <utility>
#include <QThreadPool>
#include <QTimeZone>
#include <QUrl>
#include <algorithm>

namespace sidera {
namespace {
constexpr const char* playerKeys[]={"first","second","firstPartner","secondPartner"};
constexpr int resultLimit=4*1024*1024;
bool readResults(const QString& path,QJsonObject& results) {
    QFile file(path);
    if(!file.exists())return true;
    if(!file.open(QIODevice::ReadOnly) || file.size()>resultLimit)return false;
    const auto doc=QJsonDocument::fromJson(file.read(resultLimit+1));
    if(!doc.isObject())return false;
    results=doc.object();
    return true;
}
}
// 旧录像只在成功重建后记入独立索引。改名不丢结果，换成同名的另一局也不会串局。
void rememberReplayWinner(const QString& directory,const QString& file,int winner) {
    if(winner<0 || winner>2)return;
    const auto path=QDir(directory).filePath("replay-results.json");
    QByteArray source;
    try {
        validateResourceLocation(path);
        if(readReplaySetup(file,&source).recordedWinner()>=0)return;
    } catch(const std::exception&) {return;}
    const auto key=QString::fromLatin1(QCryptographicHash::hash(source,QCryptographicHash::Sha256).toHex());
    QJsonObject results;
    if(!readResults(path,results) || results.value(key).toInt(-1)==winner)return;
    results.insert(key,winner);
    const auto data=QJsonDocument(results).toJson(QJsonDocument::Compact);
    QSaveFile out(path);
    if(data.size()<=resultLimit && out.open(QIODevice::WriteOnly) && out.write(data)==data.size())out.commit();
}
QVariantList listReplayFiles(const QString& path) {
    const QDir folder(path);
    QDirIterator files(folder.path(),{"*.yrp","*.syrp"},QDir::Files|QDir::NoSymLinks,QDirIterator::Subdirectories);
    QList<QFileInfo> entries;
    while(files.hasNext())entries.append(files.nextFileInfo());
    std::sort(entries.begin(),entries.end(),[](const QFileInfo& a,const QFileInfo& b){
        const auto left=a.lastModified(QTimeZone::UTC),right=b.lastModified(QTimeZone::UTC);
        return left!=right?left>right:a.filePath()<b.filePath();
    });
    QVariantList result;
    result.reserve(entries.size());
    for(const auto& info:entries) {
        result.append(QVariantMap{{"name",folder.relativeFilePath(info.filePath()).chopped(info.suffix().size()+1)},
            {"size",info.size()},{"mtime",info.lastModified().toMSecsSinceEpoch()},
            {"file",QUrl::fromLocalFile(info.filePath())},{"modified",info.lastModified().toString("yyyy-MM-dd HH:mm")}});
    }
    return result;
}
namespace {
// 规则按网站顺序保存，异画及临时编号已在导出时按网站卡片主库展开。
struct DeckNaming {
    struct Rule { QString label; QSet<quint32> cards; };
    QList<Rule> rules;
    QSet<QString> trailing;

    static DeckNaming load(const QString& directory) {
        QFile file(QDir::cleanPath(QDir(directory).filePath("../mycard-deck-rules.json")));
        if(!file.open(QIODevice::ReadOnly) || file.size()>1024*1024)return {};
        const auto root=QJsonDocument::fromJson(file.read(1024*1024)).object();
        if(root["version"].toInt()!=1)return {};
        DeckNaming naming;
        for(const auto& entry:root["rules"].toArray()) {
            const auto data=entry.toObject();
            Rule rule{data["label"].toString().trimmed(),{}};
            for(const auto& card:data["cards"].toArray()) {
                const int code=card.toInt();
                if(code<=0)return {};
                rule.cards.insert(quint32(code));
            }
            if(rule.label.isEmpty() || rule.cards.isEmpty())return {};
            naming.rules.append(std::move(rule));
        }
        for(const auto& label:root["hidden_home_art"].toArray())naming.trailing.insert(label.toString());
        return naming;
    }

    QString title(const QVector<quint32>& main) const {
        QHash<quint32,int> copies;
        for(auto code:main)++copies[code];
        // 同一标签可能有多条规则。以首次命中为准，同一张实卡只计一次。
        QStringList labels;
        QHash<QString,QSet<quint32>> evidence;
        QHash<QString,int> counts;
        for(const auto& rule:rules)for(auto code:rule.cards) {
            const int n=copies.value(code);
            if(!n || evidence[rule.label].contains(code))continue;
            if(!counts.contains(rule.label))labels.append(rule.label);
            evidence[rule.label].insert(code);
            counts[rule.label]+=n;
        }
        if(labels.isEmpty())return QStringLiteral("未识别");
        std::stable_sort(labels.begin(),labels.end(),[&](const QString& a,const QString& b){
            if(trailing.contains(a)!=trailing.contains(b))return trailing.contains(b);
            return counts.value(a)<counts.value(b);
        });
        return (main.size()==60 ? QStringLiteral("60") : QString())+labels.join(QString());
    }
};

// 已改名的旧录像保持原始字节。只给有对应开局时间且内容完全一致的文件补上局次。
using LegacyGames=QHash<quint32,QHash<QByteArray,ReplayGame>>;
constexpr int matchIndexLimit=8*1024*1024;
bool loadLegacyGames(const QString& path,LegacyGames& games,QJsonArray& records) {
    QFile file(path);
    if(!file.exists())return true;
    if(!file.open(QIODevice::ReadOnly) || file.size()>matchIndexLimit)return false;
    const auto bytes=file.read(matchIndexLimit+1);
    if(bytes.size()!=file.size() || bytes.size()>matchIndexLimit)return false;
    const auto doc=QJsonDocument::fromJson(bytes);
    if(!doc.isArray())return false;
    records=doc.array();
    for(const auto& value:std::as_const(records)) {
        const auto item=value.toObject();
        const auto match=QUuid(item.value("match").toString());
        const int number=item.value("game").toInt();
        const auto hash=QByteArray::fromHex(item.value("sha256").toString().toLatin1());
        const auto start=item.value("started").toInteger();
        if(!match.isNull() && number>0 && number<=3 && hash.size()==32 && start>0 && start<=0xffffffffLL)
            games[quint32(start)].insert(hash,{match,number});
    }
    return true;
}

// 旧版按收包时刻命名，重名从 (2) 开始。候选按文件名排列，列表仍按修改时间分批返回。
struct SaveBatch {
    qint64 saved;
    QList<int> files;
};
QHash<int,SaveBatch> oldSaveBatches(const QVariantList& files) {
    static const QRegularExpression pattern(
        R"(^([0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}-[0-9]{2}-[0-9]{2})(?: \(([0-9]+)\))?$)");
    QMap<qint64,QMap<int,int>> times;
    for(int i=0;i<files.size();++i) {
        const auto match=pattern.match(files[i].toMap().value("name").toString());
        if(!match.hasMatch())continue;
        const auto stamp=QDateTime::fromString(match.captured(1),"yyyy-MM-dd HH-mm-ss");
        if(!stamp.isValid())continue;
        const auto suffix=match.captured(2);
        int n=suffix.isEmpty()?1:suffix.toInt();
        if(!suffix.isEmpty() && (n<2 || suffix!=QString::number(n)))n=0; // 异常后缀使整批失效。
        auto& names=times[stamp.toSecsSinceEpoch()];
        names.insert(names.contains(n)?0:n,i);
    }
    QHash<int,SaveBatch> batches;
    for(auto it=times.cbegin();it!=times.cend();) {
        SaveBatch batch{it.key(),{}};
        bool valid=true;
        qint64 last;
        do {
            last=it.key();
            const auto& names=it.value();
            if(names.firstKey()!=1 || names.lastKey()!=names.size())valid=false;
            batch.files.append(names.values());
            ++it;
        } while(it!=times.cend() && it.key()==last+1);
        if(valid && last-batch.saved<=1 && batch.files.size()>=2 && batch.files.size()<=3) {
            const int first=*std::min_element(batch.files.cbegin(),batch.files.cend());
            batches.insert(first,batch);
        }
    }
    return batches;
}

class LegacyMatches {
    LegacyGames games;
    QJsonArray records;
    QString cache;
    bool writable=false,changed=false;
    QJsonObject results;
    QHash<int,int> winners;
    QHash<int,ReplaySetup> pending;
    const QVariantList& files;
    const QHash<int,SaveBatch> batches;

    ReplaySetup load(int i,QByteArray* digest=nullptr) {
        QByteArray source;
        auto setup=readReplaySetup(files[i].toMap().value("file").toUrl().toLocalFile(),&source);
        int winner=setup.recordedWinner();
        if(winner<0 && setup.metadataOffset-setup.bodyEnd>8)winner=replayEventWinner(setup,source);
        const bool match=setup.game.match.isNull() && (digest || games.contains(setup.startTime));
        if(match || (winner<0 && !results.isEmpty())) {
            const auto hash=QCryptographicHash::hash(source,QCryptographicHash::Sha256);
            if(match)setup.game=games.value(setup.startTime).value(hash);
            if(digest)*digest=hash;
            if(winner<0)winner=results.value(QString::fromLatin1(hash.toHex())).toInt(-1);
        }
        if(winner>=0 && winner<=2)winners.insert(i,winner);
        return setup;
    }
    void recognize(const SaveBatch& batch) {
        QStringList players;
        quint32 previous=0;
        QList<QByteArray> hashes;
        for(int i:batch.files) {
            QByteArray hash;
            auto setup=load(i,&hash);
            setup.actions.clear();
            setup.chat={};
            pending.insert(i,setup);
            QStringList pair{setup.first.trimmed(),setup.second.trimmed()};
            pair.sort();
            // 最后一局也必须在整批开始落盘前开局。新格式、已整理或有歧义时整批不推断。
            if(setup.tag || setup.origin!=ReplayOrigin::Unknown || !setup.room.isEmpty() || !setup.game.match.isNull()
               || pair.first().isEmpty() || pair.first()==pair.last()
               || (!players.isEmpty() && pair!=players) || setup.startTime<=previous
               || setup.startTime>batch.saved || batch.saved-setup.startTime>4*3600)return;
            players=pair;
            previous=setup.startTime;
            hashes.append(hash);
        }
        const auto match=QUuid::createUuid();
        for(int n=0;n<batch.files.size();++n) {
            auto& setup=pending[batch.files[n]];
            setup.game={match,n+1};
            games[setup.startTime].insert(hashes[n],setup.game);
            records.append(QJsonObject{{"started",qint64(setup.startTime)},{"match",match.toString(QUuid::WithoutBraces)},
                {"game",n+1},{"sha256",QString::fromLatin1(hashes[n].toHex())}});
        }
        changed=true;
    }
public:
    LegacyMatches(const QString& directory,const QVariantList& list)
        :cache(QDir(directory).filePath("replay-auto-matches.json")),files(list),batches(oldSaveBatches(list)) {
        readResults(QDir(directory).filePath("replay-results.json"),results);
        writable=loadLegacyGames(cache,games,records);
        QJsonArray manual;
        loadLegacyGames(QDir(directory).filePath("replay-matches.json"),games,manual);
    }
    int winner(int i) const {return winners.value(i,-1);}
    ReplaySetup read(int i) {
        const auto batch=batches.constFind(i);
        if(batch!=batches.cend()) {
            // 同场的文件可能分属不同扫描批次。损坏的文件留给自己的列表行报告错误。
            try {recognize(batch.value());} catch(const wire::Error&) {}
        }
        return pending.contains(i)?pending.take(i):load(i);
    }
    void save() const {
        if(!changed || !writable)return;
        try {validateResourceLocation(cache);} catch(const std::exception&) {return;}
        const auto data=QJsonDocument(records).toJson(QJsonDocument::Compact);
        QSaveFile file(cache);
        if(data.size()<=matchIndexLimit && file.open(QIODevice::WriteOnly) && file.write(data)==data.size())file.commit();
    }
};

QVariantMap summarizePlayer(const ReplaySetup& setup,int seat,const CardCatalog& catalog,
                            const DeckNaming& naming,QStringList& keywords) {
    const QString* names[]={&setup.first,&setup.second,&setup.firstPartner,&setup.secondPartner};
    const auto name=names[seat]->simplified();
    keywords.append(name);
    const auto& deck=setup.decks[seat];
    QSet<quint32> seen;
    for(const auto& zone:deck)for(auto code:zone) {
        if(seen.contains(code))continue;
        seen.insert(code);
        keywords<<QString::number(code)<<catalog.cardName(code)<<catalog.seriesNames(code);
    }
    const auto title=naming.rules.isEmpty()?QString():naming.title(deck[0]);
    QVariantList opening;
    for(int i=0;i<setup.openingCount(seat) && i<deck[0].size();++i)
        opening.append(deck[0].at(deck[0].size()-1-i));
    return {{"name",name},{"series",title},{"mainCount",deck[0].size()},
        {"extraCount",deck[1].size()},{"opening",opening}};
}
}

ReplayIndex::~ReplayIndex() {
    if(watcher_)watcher_->cancel();
    saveTitles();
}

void ReplayIndex::clear() {
    if(reply_) {
        reply_->disconnect(this);
        reply_->abort();
        reply_->deleteLater();
        reply_=nullptr;
    }
    saveTitles();
    titles_={};pendingTitles_.clear();titleRevision_.clear();
    if(watcher_) {
        watcher_->cancel();
        delete watcher_;
        watcher_=nullptr;
    }
    beginResetModel();
    entries_.clear();visible_.clear();matchRows_.clear();matchedIds_.clear();directory_.clear();
    endResetModel();
    emit progressChanged();
}

void ReplayIndex::scan(const QString& directory,const CardCatalog& catalog) {
    clear();
    directory_=QDir(directory).absolutePath();
    if(websiteTitles_) {
        cachePath_=QDir::cleanPath(directory_+"/../mycard-deck-names.json");
        QFile cache(cachePath_);
        if(cache.open(QIODevice::ReadOnly) && cache.size()<=8*1024*1024)
            titles_=QJsonDocument::fromJson(cache.readAll()).object();
    }
    // 后台任务只持有卡库的隐式共享副本，不访问控制器和当前对局。
    QPromise<Batch> promise;
    promise.start();
    watcher_=new QFutureWatcher<Batch>(this);
    connect(watcher_,&QFutureWatcher<Batch>::resultReadyAt,this,[this](int i){
        append(watcher_->resultAt(i));
    });
    connect(watcher_,&QFutureWatcher<Batch>::finished,this,[this]{
        watcher_->deleteLater();
        watcher_=nullptr;
        if(!titleUrl_.isEmpty() && !entries_.isEmpty())requestTitles();
        emit progressChanged();
    });
    watcher_->setFuture(promise.future());
    emit progressChanged();
    QThreadPool::globalInstance()->start([directory,catalog,website=websiteTitles_,work=std::move(promise)]() mutable {
        const auto files=listReplayFiles(directory);
        LegacyMatches legacy(directory,files);
        const auto naming=website?DeckNaming{}:DeckNaming::load(directory);
        const auto ids=loadReplayCardIds(QDir(directory).absoluteFilePath(".."));
        Batch batch;
        for(int i=0;i<files.size();++i) {
            if(work.isCanceled())break;
            Entry entry;
            auto& record=entry.record;
            record=files[i].toMap();
            QStringList keywords{record["modified"].toString()};
            try {
                auto setup=legacy.read(i);
                record["winner"]=legacy.winner(i);
                QString label;
                switch(setup.origin) {
                case ReplayOrigin::Practice: label=QStringLiteral("练习");break;
                case ReplayOrigin::Ordinary: label=QStringLiteral("普通");keywords<<QStringLiteral("普通对局");break;
                case ReplayOrigin::Arena: label=QStringLiteral("竞技");keywords<<"mca"<<"mycard"<<QStringLiteral("竞技匹配");break;
                default: label=QStringLiteral("对局");keywords<<QStringLiteral("其他对局");break;
                }
                record["origin"]=label;
                keywords<<label;
                entry.playerCount=setup.playerCount();
                record["tagReplay"]=setup.tag;
                if(setup.tag)keywords<<QStringLiteral("双打")<<"2v2";
                const bool spectator=setup.room.value("spectator").toBool();
                record["spectator"]=spectator;
                if(spectator)keywords<<QStringLiteral("观战录像");
                for(const auto& edit:setup.additions)keywords<<catalog.cardName(edit.code)<<QString::number(edit.code);
                // 网站负责旧卡密与异画归一。只提取原始主卡，打散起手顺序，保留投入张数。
                if(website)for(int seat=0;seat<entry.playerCount;++seat) {
                    auto& main=entry.mains[seat];
                    main=setup.decks[seat][0];
                    if(main.isEmpty() || std::any_of(main.cbegin(),main.cend(),[](quint32 n){return !n || n>=1u<<27;}))continue;
                    std::sort(main.begin(),main.end());
                    entry.keys[seat]=QString::fromLatin1(QCryptographicHash::hash(
                        QByteArrayView(reinterpret_cast<const char*>(main.constData()),main.size()*sizeof(quint32)),
                        QCryptographicHash::Sha256).toHex());
                }
                const auto oldCodes=setup.resolveCardIds(ids,[&](quint32 code){return !catalog.cardName(code).isEmpty();});
                for(auto code:oldCodes)keywords<<QString::number(code);
                entry.match={setup.game.match,spectator};
                entry.number=setup.game.number;
                if(entry.number)keywords<<QStringLiteral("G%1").arg(entry.number);
                if(setup.startTime) {
                    const auto time=QDateTime::fromSecsSinceEpoch(setup.startTime).toString("yyyy-MM-dd HH:mm:ss");
                    record.insert("started",time);
                    keywords<<time;
                }
                for(int seat=0;seat<entry.playerCount;++seat)
                    record.insert(playerKeys[seat],summarizePlayer(setup,seat,catalog,naming,keywords));
                // 留下和起手、卡组名相同的修复后牌表，不缓存录像响应，也不传给每个列表项。
                for(int seat=0;seat<entry.playerCount;++seat)for(int zone=0;zone<2;++zone)
                    entry.decks[seat].zones[zone]=std::move(setup.decks[seat][zone]);
            } catch(const wire::Error& e) {
                record.insert("problem",QString::fromUtf8(e.what()));
            }
            entry.keywords=keywords.join('\n').toLower();
            batch.append(std::move(entry));
            if(batch.size()==64) {
                work.addResult(std::move(batch));
                batch.clear();
            }
        }
        if(!work.isCanceled())legacy.save();
        if(!batch.isEmpty() && !work.isCanceled())work.addResult(std::move(batch));
        work.finish();
    });
}

bool ReplayIndex::matches(const Entry& entry) const {
    if(origin_==QStringLiteral("观战")) {
        if(!entry.record.value("spectator").toBool())return false;
    } else if(!origin_.isEmpty() && entry.record.value("origin").toString()!=origin_)return false;
    for(const auto& term:terms_) {
        if(entry.keywords.contains(term) || entry.record.value("name").toString().contains(term,Qt::CaseInsensitive))continue;
        if(std::none_of(playerKeys,playerKeys+entry.playerCount,[&](const char* key) {
            return entry.record.value(key).toMap().value("series").toString().contains(term,Qt::CaseInsensitive);
        }))return false;
    }
    return true;
}

QString ReplayIndex::renameReplay(const QUrl& file,const QString& name) {
    return changeFile(file,Action::Rename,name.trimmed());
}

QString ReplayIndex::deleteReplay(const QUrl& file) {
    return changeFile(file,Action::Delete,{});
}

QString ReplayIndex::changeFile(const QUrl& file,Action action,QString name) {
    // 编辑期间列表可能重排，按原 URL 找回当前可见项，不能沿用行号。
    const auto stale=QStringLiteral("录像已变动，请重新打开录像库后再试。");
    const QDir root(directory_);
    if(directory_.isEmpty() || root.dirName()!="replay")return stale;
    const auto it=std::find_if(visible_.cbegin(),visible_.cend(),[&](const Row& row){
        return entries_.at(row.current()).record.value("file").toUrl()==file;
    });
    if(it==visible_.cend())return stale;
    const int row=int(it-visible_.cbegin()),id=it->current();
    const auto& record=entries_.at(id).record;
    const QFileInfo src(file.toLocalFile());
    if(!src.isFile() || (src.suffix().compare("yrp",Qt::CaseInsensitive) && src.suffix().compare("syrp",Qt::CaseInsensitive)) || !inPlayerDirectory(directory_,file)
        || src.size()!=record.value("size").toLongLong()
        || src.lastModified().toMSecsSinceEpoch()!=record.value("mtime").toLongLong())return stale;

    const auto path=src.absoluteFilePath();
    try {
        validateResourceLocation(path);
    } catch(const std::exception&) {
        return QStringLiteral("不能操作链接目录中的录像。");
    }
    if(action==Action::Delete) {
        // 回收失败时保留原文件和索引，不降级为永久删除。
        if(!(recycler_?recycler_(path):QFile::moveToTrash(path)))
            return QStringLiteral("删除失败，请检查录像是否被占用。");
    } else {
        name=replayBaseName(name);
        if(name.isEmpty())return QStringLiteral("请输入有效的录像名，不能使用路径或文件名保留字符。");
        if(name==src.completeBaseName())return {};
        const auto target=src.dir().filePath(name+"."+src.suffix());
        if(QFileInfo::exists(target) || QFileInfo(target).isSymLink())
            return QStringLiteral("同一目录已有这个名字的录像，请换一个名字。");
        if(!QFile::rename(path,target))return QStringLiteral("重命名失败，请检查文件名或录像是否被占用。");
        auto& entry=entries_[id];
        entry.record["name"]=root.relativeFilePath(target).chopped(src.suffix().size()+1);
        entry.record["file"]=QUrl::fromLocalFile(target);
        if(matches(entry)) {
            emit dataChanged(index(row),index(row),{Qt::UserRole});
            return {};
        }
    }
    beginResetModel();
    if(action==Action::Delete)entries_.removeAt(id);
    rebuildRows();
    endResetModel();
    emit progressChanged();
    return {};
}

void ReplayIndex::append(const Batch& batch) {
    const int first=scanned();
    for(auto entry:batch) {
        if(websiteTitles_)for(int seat=0;seat<entry.playerCount;++seat) {
            const auto name=titles_.value(entry.keys[seat]).toObject().value("name").toString();
            if(name.isEmpty())continue;
            const auto side=playerKeys[seat];
            auto player=entry.record.value(side).toMap();
            player["series"]=name;entry.record[side]=player;
        }
        entries_.append(entry);
    }
    const int firstMatch=matched();
    for(int i=first;i<scanned();++i)if(matches(entries_.at(i)))matchedIds_.append(i);
    addRows(firstMatch,true);
    emit progressChanged();
}

void ReplayIndex::rebuildRows() {
    visible_.clear();matchRows_.clear();matchedIds_.clear();
    for(int i=0;i<scanned();++i)if(matches(entries_.at(i)))matchedIds_.append(i);
    addRows(0,false);
}

void ReplayIndex::addRows(int firstMatch,bool notify) {
    // 同一场可跨扫描批次，甚至按 G3、G1、G2 保存。首行位置沿用最近保存时间。
    const int existing=rowCount();
    QList<Row> added;
    QSet<int> changed;
    for(int i=firstMatch;i<matched();++i) {
        const int id=matchedIds_.at(i);
        const auto& entry=entries_.at(id);
        const auto match=entry.match;
        const int number=entry.number;
        int row=matchRows_.value(match,-1);
        auto at=[&](int i)->Row& {return i<existing?visible_[i]:added[i-existing];};
        // 重复保存的同一小局保留为独立副本，不覆盖任何文件。
        if(row<0 || at(row).games.contains(number)) {
            const int next=existing+int(added.size());
            if(row<0 && !match.first.isNull())matchRows_.insert(match,next);
            row=next;
            added.append(Row{});
        }
        auto& group=at(row);
        group.games.insert(number,id);
        const int choice=choices_.value(match);
        group.selected=group.games.contains(choice)?choice:group.games.firstKey();
        if(row<existing)changed.insert(row);
    }
    if(!added.isEmpty()) {
        if(notify)beginInsertRows({},existing,existing+int(added.size())-1);
        visible_.append(added);
        if(notify)endInsertRows();
    }
    for(int row:changed)emit dataChanged(index(row),index(row),{Qt::UserRole});
}

void ReplayIndex::selectGame(int row,int number) {
    if(row<0 || row>=rowCount())return;
    auto& group=visible_[row];
    if(!group.games.contains(number) || !number)return;
    group.selected=number;
    choices_.insert(entries_.at(group.current()).match,number);
    emit dataChanged(index(row),index(row),{Qt::UserRole});
}

void ReplayIndex::saveTitles() {
    if(!titlesDirty_)return;
    titlesDirty_=false;
    const auto data=QJsonDocument(titles_).toJson(QJsonDocument::Compact);
    QSaveFile file(cachePath_);
    if(data.size()<=8*1024*1024 && file.open(QIODevice::WriteOnly) && file.write(data)==data.size())file.commit();
}

void ReplayIndex::applyTitles(const QSet<QString>& keys) {
    bool changed=false,refilter=false;
    for(int i=0;i<entries_.size();++i) {
        auto& entry=entries_[i];
        if(std::none_of(entry.keys,entry.keys+entry.playerCount,[&](const auto& key){return keys.contains(key);}))continue;
        const bool before=matches(entry);
        for(int seat=0;seat<entry.playerCount;++seat) {
            if(!keys.contains(entry.keys[seat]))continue;
            const auto name=titles_.value(entry.keys[seat]).toObject().value("name").toString();
            const auto side=playerKeys[seat];
            auto player=entry.record.value(side).toMap();
            if(player.value("series")==name)continue;
            player["series"]=name;entry.record[side]=player;
            changed=true;
        }
        if(before!=matches(entry))refilter=true;
    }
    if(refilter) {
        beginResetModel();rebuildRows();endResetModel();
        emit progressChanged();
    } else if(changed && rowCount())emit dataChanged(index(0),index(rowCount()-1),{Qt::UserRole});
}

void ReplayIndex::requestTitles() {
    if(!network_)network_=new QNetworkAccessManager(this);
    QNetworkRequest request(titleUrl_);
    request.setTransferTimeout(15000);
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute,QNetworkRequest::ManualRedirectPolicy);
    request.setAttribute(QNetworkRequest::CookieLoadControlAttribute,QNetworkRequest::Manual);
    request.setAttribute(QNetworkRequest::CookieSaveControlAttribute,QNetworkRequest::Manual);
    QStringList keys;
    if(titleRevision_.isEmpty()) {
        reply_=network_->get(request);
    } else {
        if(pendingTitles_.isEmpty()) {saveTitles();return;}
        QJsonArray decks;
        while(!pendingTitles_.isEmpty() && keys.size()<128) {
            const auto item=pendingTitles_.dequeue();
            keys.append(item.first);
            QJsonArray cards;
            for(auto code:item.second)cards.append(int(code));
            decks.append(cards);
        }
        request.setHeader(QNetworkRequest::ContentTypeHeader,"application/json");
        reply_=network_->post(request,QJsonDocument(QJsonObject{{"decks",decks}}).toJson(QJsonDocument::Compact));
    }
    connect(reply_,&QNetworkReply::readyRead,this,[reply=reply_]{
        if(reply->bytesAvailable()>512*1024)reply->abort();
    });
    connect(reply_,&QNetworkReply::finished,this,[this,keys] {
        auto* reply=reply_;
        reply_=nullptr;
        reply->deleteLater();
        if(reply->error()!=QNetworkReply::NoError || reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt()!=200
           || reply->bytesAvailable()>512*1024) {saveTitles();return;}
        const auto result=QJsonDocument::fromJson(reply->readAll()).object();
        const auto revision=result.value("revision").toString();
        if(revision.size()!=64)return;
        if(keys.isEmpty()) {
            titleRevision_=revision;
            // 按主卡组摘要去重并打散录像顺序，不传文件、玩家、额外或两人配对关系。
            QMap<QString,QVector<quint32>> missing;
            for(const auto& entry:std::as_const(entries_))for(int seat=0;seat<entry.playerCount;++seat) {
                const auto& key=entry.keys[seat];
                if(key.isEmpty())continue;
                const auto cached=titles_.value(key).toObject();
                if(cached.value("revision")!=revision || cached.value("name").toString().isEmpty())
                    missing.insert(key,entry.mains[seat]);
            }
            for(auto it=missing.cbegin();it!=missing.cend();++it)pendingTitles_.enqueue({it.key(),it.value()});
        } else {
            const auto names=result.value("names").toArray();
            if(revision!=titleRevision_ || names.size()!=keys.size())return;
            for(const auto& value:names) {
                const auto name=value.toString();
                if(name.trimmed().isEmpty() || name.size()>512 || name.contains('\n'))return;
            }
            for(int i=0;i<keys.size();++i)
                titles_.insert(keys[i],QJsonObject{{"name",names[i].toString()},{"revision",revision}});
            titlesDirty_=true;
            applyTitles(QSet<QString>(keys.cbegin(),keys.cend()));
        }
        if(!titleRevision_.isEmpty() && !reply_)requestTitles();
    });
}

void ReplayIndex::filter(const QString& text,const QString& origin) {
    const auto terms=text.simplified().toLower().split(' ',Qt::SkipEmptyParts);
    if(terms==terms_ && origin==origin_)return;
    // 增补搜索词只会缩小候选范围。退格、改词或换来源时重新检查全库。
    const bool narrowing=origin==origin_ && terms.size()>=terms_.size()
        && std::equal(terms_.cbegin(),terms_.cend(),terms.cbegin(),
                      [](const QString& old,const QString& current){return current.startsWith(old);});
    terms_=terms;origin_=origin;
    QList<int> next;
    if(narrowing) {
        for(int id:std::as_const(matchedIds_))if(matches(entries_.at(id)))next.append(id);
    } else {
        for(int id=0;id<scanned();++id)if(matches(entries_.at(id)))next.append(id);
    }
    // 查询变化但命中的是同一批文件时，不销毁可见行及其起手卡图。
    if(next==matchedIds_)return;
    beginResetModel();
    matchedIds_=std::move(next);
    visible_.clear();matchRows_.clear();
    addRows(0,false);
    endResetModel();
    emit progressChanged();
}

QVariantMap ReplayIndex::get(int row) const {
    if(row<0 || row>=rowCount())return {};
    const auto& group=visible_.at(row);
    auto record=entries_.at(group.current()).record;
    if(group.selected) {
        QVariantList games;
        for(int number:group.games.keys())games.append(number);
        record.insert("games",games);
        record.insert("game",group.selected);
    }
    return record;
}

DeckList ReplayIndex::deck(int row,int seat) const {
    if(row<0 || row>=rowCount() || seat<0)return {};
    const auto& entry=entries_.at(visible_.at(row).current());
    return seat<entry.playerCount?entry.decks[seat]:DeckList{};
}

QVariant ReplayIndex::data(const QModelIndex& index,int role) const {
    return role==Qt::UserRole?get(index.row()):QVariant();
}
}
