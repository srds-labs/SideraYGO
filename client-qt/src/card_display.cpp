#include "card_display.h"
#include "resource_update.h"
#include <QBuffer>
#include <QCryptographicHash>
#include <QDir>
#include <QFutureWatcher>
#include <QImageReader>
#include <QJsonArray>
#include <QJsonDocument>
#include <QMap>
#include <QNetworkReply>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSettings>
#include <QtConcurrentRun>
#include <QtCore/private/qzipreader_p.h>

namespace sidera {
namespace {
const QStringList languages{"local","sc_name","jp_name","en_name"};
const QStringList images{"local","jp","en","sc","ygopro"};
const QString api = "https://ygocdb.com/api/v0/cards.zip";
constexpr int MiB = 1024*1024;
bool usesEffects(const QString& language) {
    return language=="sc_name" || language=="jp_name" || language=="en_name";
}

// 旧卡文只按卡密存放，无法离线确认归属。重新下载前保留译名，正文沿用本地。
bool needsEffects(const QString& language,const QJsonObject& names,const QJsonObject& source) {
    return usesEffects(language) && (!names.value("cidIncluded").toBool() || source.isEmpty());
}

bool save(const QString& path, const QByteArray& data) {
    try { validateResourceLocation(path); } catch(const std::exception&) { return false; }
    if(!QDir().mkpath(QFileInfo(path).absolutePath())) return false;
    QSaveFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(data)==data.size() && file.commit();
}

QJsonObject load(const QString& path) {
    QFile file(path);
    if(!file.open(QIODevice::ReadOnly) || file.size()>48*MiB) return {};
    return QJsonDocument::fromJson(file.readAll()).object();
}

// 整库解析和压缩为展示字段都在后台完成。只写入完整、可用的缓存。
template<class Parse, class Done>
void prepare(QObject* owner, const QString& path, Parse parse, Done done) {
    auto watcher = new QFutureWatcher<QJsonObject>(owner);
    QObject::connect(watcher,&QFutureWatcherBase::finished,owner,[watcher,done] {
        watcher->deleteLater();
        done(watcher->result());
    });
    watcher->setFuture(QtConcurrent::run([path,parse] {
        auto result = parse();
        if(result.isEmpty() || !save(path,QJsonDocument(result).toJson(QJsonDocument::Compact)))
            return QJsonObject{};
        return result;
    }));
}

QString clean(QString value) {
    // 不执行来源中的标记，效果编号和选项统一另起一行。
    static const QRegularExpression ruby("<rt>[^<]*</rt>|</?ruby>");
    static const QRegularExpression number("(?<!^)(?<!\\n)(?=[①-⑳][：:]|●)");
    return value.remove(ruby).replace("\r","").trimmed().replace(number,"\n");
}
}

QJsonObject CardDisplay::readNames(const QByteArray& zip, const QByteArray& checksum) {
    if(!zip.startsWith("PK\x03\x04")) return {};
    QBuffer input;
    input.setData(zip);
    if(!input.open(QIODevice::ReadOnly)) return {};
    QZipReader reader(&input);
    if(reader.count()!=1) return {};
    const auto entry=reader.entryInfoAt(0);
    if(!entry.isFile || entry.filePath!="cards.json" || entry.size<=0 || entry.size>40*MiB) return {};
    const auto data=reader.fileData(entry.filePath);
    if(data.size()!=entry.size || QCryptographicHash::hash(data,QCryptographicHash::Md5).toHex()!=checksum) return {};
    const auto root=QJsonDocument::fromJson(data).object();
    QJsonObject result;
    for(const auto& row : root) {
        const auto card=row.toObject();
        const int code=card["id"].toInt();
        if(code<=0) continue;
        QJsonObject names;
        // 不再用于展示的译名仍可用于查卡。
        for(auto key : {"cn_name","sc_name","md_name","nwbbs_n","cnocg_n","jp_name","jp_ruby","en_name"}) {
            const auto value=card[key].toString().trimmed();
            if(!value.isEmpty() && value.size()<=256 && !value.contains('<')) names.insert(key,value);
        }
        if(names.isEmpty()) continue;
        if(card["cid"].toInt()>0) names.insert("cid",card["cid"]);
        result.insert(QString::number(code),names);
    }
    if(result.size()<10000) return {};
    result.insert("cidIncluded",true);
    result.insert("md5",QString::fromLatin1(checksum));
    return result;
}

QJsonArray CardDisplay::readEffects(const QByteArray& json) {
    const auto cards=QJsonDocument::fromJson(json).array();
    static const QMap<QString,QString> keys{{"ja","jp_name"},{"en","en_name"},{"zh-CN","sc_name"}};
    QJsonArray result;
    for(const auto& row : cards) {
        const auto card=row.toObject();
        const int code=card["password"].toInt(), cid=card["konami_id"].toInt();
        if(code<=0 && cid<=0) continue;
        QJsonObject names, effects;
        for(const auto& [lang,key] : keys.asKeyValueRange()) {
            const auto name=clean(card["name"][lang].toString());
            if(!name.isEmpty() && name.size()<=256) names.insert(key,name);
            auto text=clean(card["text"][lang].toString());
            const auto pendulum=clean(card["pendulum_effect"][lang].toString());
            if(text.isEmpty() || text.size()>8192 || pendulum.size()>8192) continue;
            if(card.contains("pendulum_effect")) {
                if(pendulum.isEmpty()) continue;
                // 分区标记由 EffectText 隐藏，各语言共用分隔线。
                text="【灵摆效果】\n"+pendulum+"\n【怪兽效果】\n"+text;
            }
            effects.insert(key,text);
        }
        if(!effects.isEmpty())
            result.append(QJsonObject{{"cid",cid},{"code",code},{"names",names},{"effects",effects}});
    }
    return result;
}

QJsonObject CardDisplay::matchEffects(const QJsonObject& names,const QJsonArray& rows) {
    if(rows.isEmpty() || names.isEmpty()) return {};
    // 保留重复键的歧义，不能由下载顺序决定卡文。
    QHash<int,int> byCid, byCode;
    const auto index=[](QHash<int,int>& map,int key,int position) {
        if(key>0) map.insert(key,map.contains(key) ? -1 : position);
    };
    for(int i=0;i<rows.size();++i) {
        index(byCid,rows[i]["cid"].toInt(),i);
        index(byCode,rows[i]["code"].toInt(),i);
    }
    QHash<int,int> cidCounts;
    for(const auto& row : names) {
        const int cid=row.toObject()["cid"].toInt();
        if(cid>0) ++cidCounts[cid];
    }
    QJsonObject result;
    for(auto it=names.constBegin();it!=names.constEnd();++it) {
        if(!it.value().isObject()) continue;
        const auto card=it.value().toObject();
        const int cid=card["cid"].toInt();
        if(cid>0 && cidCounts.value(cid)!=1) continue;
        int pos=byCid.value(cid,-1);
        if(pos<0) {
            // 「融合」等异画可能共用 CID。缺号或多条记录时还要核对唯一卡密和同语种卡名。
            pos=byCode.value(it.key().toInt(),-1);
            if(pos<0) continue;
            const auto other=rows[pos].toObject();
            const int otherCid=other["cid"].toInt();
            if(cid>0 && otherCid>0 && cid!=otherCid) continue;
            if(!otherCid && byCid.contains(cid)) continue;
            // 缺号的译名不能借用已归属其他卡或有歧义的卡文。
            if(!cid && otherCid>0 && (cidCounts.contains(otherCid) || byCid.value(otherCid)<0)) continue;
            const auto aliases=other["names"].toObject();
            bool confirmed=false;
            for(auto key : {"jp_name","en_name","sc_name"}) {
                const auto name=card[key].toString();
                if(!name.isEmpty() && name==aliases[key].toString()) { confirmed=true; break; }
            }
            if(!confirmed) continue;
        }
        result.insert(it.key(),rows[pos]["effects"]);
    }
    return result;
}

void CardDisplay::loadEffects() {
    const auto source=load(directory_+"/effects.json");
    const auto rows=source["rows"].toArray();
    effectSource_=rows.isEmpty() ? QJsonObject{} : source;
    effects_=matchEffects(names_,rows);
}

void CardDisplay::initialize(const QString& directory,bool offline) {
    resetPictures();
    directory_=directory;
    offline_=offline;
    QSettings settings;
    const auto language=settings.value("cards/language").toString();
    const auto pictures=settings.value("cards/pictures").toString();
    if(images.contains(pictures)) pictures_=pictures;
    language_=languages.contains(language) ? language : QStringLiteral("local");
    names_=load(directory_+"/names.json");
    effectSource_={};
    effects_={};
    if(usesEffects(language_)) loadEffects();
    emit changed();
    emit picturesChanged();
    if(needsEffects(language_,names_,effectSource_)) refresh();
}

void CardDisplay::setLanguage(const QString& value) {
    if(!languages.contains(value) || language_==value || busy_) return;
    language_=value;
    if(!directory_.isEmpty()) QSettings().setValue("cards/language",value);
    if(usesEffects(value) && effectSource_.isEmpty() && !directory_.isEmpty()) loadEffects();
    status_.clear();
    emit statusChanged();
    emit changed();
    if(needsEffects(value,names_,effectSource_)) refresh();
}

void CardDisplay::get(const QString& url,int limit,Callback done,const QByteArray& etag) {
    QNetworkRequest request{QUrl(url)};
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute,QNetworkRequest::SameOriginRedirectPolicy);
    request.setTransferTimeout(30000);
    if(!etag.isEmpty()) request.setRawHeader("If-None-Match",etag);
    auto reply=network_.get(request);
    connect(reply,&QNetworkReply::readyRead,reply,[reply,limit] {
        if(reply->bytesAvailable()>limit) reply->abort();
    });
    connect(reply,&QNetworkReply::finished,this,[reply,limit,done] {
        reply->deleteLater();
        const int status=reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if(status==304) return done({},"304");
        if(reply->error()!=QNetworkReply::NoError || status!=200 || reply->bytesAvailable()>limit)
            return done({},{});
        done(reply->readAll(),reply->rawHeader("ETag"));
    });
}

void CardDisplay::refresh() {
    if(busy_ || language_=="local") return;
    if(offline_ || directory_.isEmpty()) {
        status_=QStringLiteral("离线时仅使用本地资料");
        emit statusChanged();
        return;
    }
    busy_=true;
    status_=QStringLiteral("正在更新译名…");
    emit statusChanged();
    get(api+".md5",256,[this](QByteArray data,QByteArray) {
        const auto checksum=data.trimmed().replace("\"","");
        if(checksum.size()!=32 || QByteArray::fromHex(checksum).toHex()!=checksum) return finish(false);
        if(names_.value("cidIncluded").toBool() && names_.value("md5").toString().toLatin1()==checksum) return updateEffects();
        get(api,10*MiB,[this,checksum](QByteArray zip,QByteArray) {
            prepare(this,directory_+"/names.json",[zip,checksum]{return readNames(zip,checksum);},
                [this](QJsonObject names) {
                    if(names.isEmpty()) return finish(false);
                    names_=std::move(names);
                    effects_=matchEffects(names_,effectSource_.value("rows").toArray());
                    updateEffects();
                });
        });
    });
}

void CardDisplay::updateEffects() {
    if(!usesEffects(language_)) return finish(true);
    status_=QStringLiteral("正在更新卡文…");
    emit statusChanged();
    get("https://dawnbrandbots.github.io/yaml-yugi/cards.json",160*MiB,
        [this](QByteArray data,QByteArray tag) {
            if(tag=="304") return finish(!effects_.isEmpty());
            if(data.isEmpty()) return finish(false);
            prepare(this,directory_+"/effects.json",[data,tag] {
                auto rows=readEffects(data);
                if(rows.size()<10000) return QJsonObject{};
                return QJsonObject{{"rows",rows},{"etag",QString::fromLatin1(tag)}};
            },[this](QJsonObject source) {
                if(source.isEmpty()) return finish(false);
                effectSource_=std::move(source);
                effects_=matchEffects(names_,effectSource_.value("rows").toArray());
                finish(true);
            });
        },effectSource_.value("etag").toString().toLatin1());
}

void CardDisplay::finish(bool success) {
    busy_=false;
    status_=success?QString():QStringLiteral("更新未完成，缺失资料沿用本地版本");
    emit changed();
    emit statusChanged();
}

void CardDisplay::resetPictures() {
    ++generation_;
    queue_.clear();
    checks_.clear();
    resolved_.clear();
    requested_.clear();
}

void CardDisplay::setPictures(const QString& value) {
    if(!images.contains(value) || pictures_==value) return;
    resetPictures();
    pictures_=value;
    if(!directory_.isEmpty()) QSettings().setValue("cards/pictures",value);
    emit picturesChanged();
}

QString CardDisplay::path(quint32 code) const {
    return directory_+"/"+pictures_+"/"+QString::number(code)+".webp";
}

// 动画只读内存；磁盘已缓存但从未显示的高清图也经 pictureReady 通知切换。
QString CardDisplay::requestPicture(quint32 code) {
    if(!code || pictures_=="local" || directory_.isEmpty())return {};
    if(requested_.contains(code))return resolved_.value(code);
    requested_.insert(code);
    checks_.enqueue(code);
    checkCache();
    return {};
}

// 空地址可能表示仍在查找，也可能表示已经确认没有可用图。
bool CardDisplay::picturePending(quint32 code) const {
    return requested_.contains(code) && !resolved_.contains(code);
}

void CardDisplay::failPicture(quint32 code) {
    resolved_.insert(code,{});
    emit pictureFailed(code);
}

void CardDisplay::checkCache() {
    if(checking_ || checks_.isEmpty())return;
    checking_=true;
    // 同一时间只派发一个小批次，避免一副卡组同时创建几十个后台任务和回调。
    QList<quint32> batch;
    while(batch.size()<8 && !checks_.isEmpty())batch.append(checks_.dequeue());
    auto watcher=new QFutureWatcher<QSet<quint32>>(this);
    connect(watcher,&QFutureWatcherBase::finished,this,[this,watcher,batch,generation=generation_] {
        const auto found=watcher->result();
        watcher->deleteLater();
        for(const auto code:batch) {
            if(generation!=generation_)break;
            if(found.contains(code)) {
                resolved_.insert(code,QUrl::fromLocalFile(path(code)).toString());
                emit pictureReady(code);
            } else if(!offline_)queue_.enqueue(code);
            else failPicture(code);
        }
        checking_=false;
        checkCache();
        pump();
    });
    watcher->setFuture(QtConcurrent::run([batch,root=directory_+"/"+pictures_+"/"] {
        QSet<quint32> found;
        for(const auto code:batch)
            if(QFileInfo(root+QString::number(code)+".webp").isFile())found.insert(code);
        return found;
    }));
}

QString CardDisplay::picture(quint32 code) {
    if(!code || pictures_=="local" || directory_.isEmpty()) return {};
    const auto file=path(code);
    if(QFileInfo(file).isFile()) return QUrl::fromLocalFile(file).toString();
    if(!offline_ && !requested_.contains(code)) {
        requested_.insert(code);
        queue_.enqueue(code);
        pump();
    }
    return {};
}

void CardDisplay::pump() {
    while(active_<4 && !queue_.isEmpty()) {
        const auto code=queue_.dequeue();
        ++active_;
        get("https://cdn.233.momobako.com/ygoimg/"+pictures_+"/"+QString::number(code)+".webp",3*MiB,
            [this,code,generation=generation_](QByteArray data,QByteArray) {
                if(generation!=generation_ || data.isEmpty()) {
                    --active_;
                    if(generation==generation_)failPicture(code);
                    return pump();
                }
                auto watcher=new QFutureWatcher<bool>(this);
                connect(watcher,&QFutureWatcherBase::finished,this,[this,watcher,generation,code] {
                    --active_;
                    watcher->deleteLater();
                    if(watcher->result() && generation==generation_) {
                        resolved_.insert(code,QUrl::fromLocalFile(path(code)).toString());
                        emit pictureReady(code);
                    } else if(generation==generation_)failPicture(code);
                    pump();
                });
                watcher->setFuture(QtConcurrent::run([data,file=path(code)]() mutable {
                    QBuffer input(&data);
                    input.open(QIODevice::ReadOnly);
                    QImageReader reader(&input,"webp");
                    const auto size=reader.size();
                    return size.width()>0 && size.width()<=1600 && size.height()>0 && size.height()<=2400
                        && !reader.read().isNull() && save(file,data);
                }));
            });
    }
}
}
