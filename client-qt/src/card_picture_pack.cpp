#include "card_picture_pack.h"

#include <QBuffer>
#include <QCryptographicHash>
#include <QDir>
#include <QElapsedTimer>
#include <QEventLoop>
#include <QFutureWatcher>
#include <QImageReader>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLockFile>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QRegularExpression>
#include <QSaveFile>
#include <QMutex>
#include <QScopeGuard>
#include <QThread>
#include <QThreadPool>
#include <QTimer>
#include <QtConcurrentRun>

namespace sidera {
namespace {
const QStringList sources{"ygopro","sc","jp","en"};
constexpr int maxMetadata = 8*1024*1024;
constexpr int maxPicture = 3*1024*1024;
const QString activeFile = "/active.pack";
const QString pendingFile = "/pending.pack";
enum StopReason { Running, Closing, Paused };

struct Entry {
    quint32 code;
    int bytes;
    QByteArray md5;
    QString name() const { return QString::number(code)+".webp"; }
    QString file(bool legacy) const {
        return legacy ? name() : QString::number(code)+"-"+QString::fromLatin1(md5)+".webp";
    }
};

struct Manifest {
    QByteArray raw;
    QList<Entry> entries;
    qint64 bytes = 0;
};

Manifest parse(const QByteArray& raw, int minimum) {
    if(raw.isEmpty() || raw.size()>maxMetadata || !raw.endsWith('\n')
       || raw.count('\n')<minimum || raw.count('\n')>100000) return {};
    static const QRegularExpression row(
        R"(\A(0|[1-9][0-9]{0,9})\.webp:([1-9][0-9]{0,6}),[1-9][0-9]{0,10},([a-f0-9]{32})\r?\z)");
    Manifest result;
    QSet<quint32> seen;
    result.raw=raw;
    for(const auto& line:raw.chopped(1).split('\n')) {
        auto match=row.match(QString::fromLatin1(line));
        if(!match.hasMatch()) return {};
        bool ok=false;
        const auto code=match.capturedView(1).toUInt(&ok);
        const int size=match.capturedView(2).toInt();
        if(!ok || seen.contains(code) || size>maxPicture) return {};
        seen.insert(code);
        result.entries.append({code,size,match.captured(3).toLatin1()});
        result.bytes+=size;
    }
    return seen.contains(0) ? result : Manifest{};
}

bool linked(const QFileInfo& file) {
    return file.isSymLink() || file.isJunction();
}

QByteArray read(const QString& path, int limit) {
    const QFileInfo info(path);
    QFile file(path);
    if(linked(info) || !info.isFile() || info.size()>limit || !file.open(QIODevice::ReadOnly)) return {};
    return file.read(limit+1);
}

bool save(const QString& path, const QByteArray& bytes) {
    QSaveFile file(path);
    return !linked(QFileInfo(path)) && file.open(QIODevice::WriteOnly)
        && file.write(bytes)==bytes.size() && file.commit();
}

QByteArray digest(const QByteArray& bytes, QCryptographicHash::Algorithm algorithm) {
    return QCryptographicHash::hash(bytes,algorithm).toHex();
}

bool validImage(const Entry& entry, QByteArray bytes) {
    if(bytes.size()!=entry.bytes || digest(bytes,QCryptographicHash::Md5)!=entry.md5) return false;
    QBuffer input(&bytes);
    input.open(QIODevice::ReadOnly);
    QImageReader reader(&input,"webp");
    reader.setAutoDetectImageFormat(false);
    const auto size=reader.size();
    return !size.isEmpty() && size.width()<=1600 && size.height()<=2400 && !reader.read().isNull();
}

// 清单是唯一启用指针。负数时间戳表示沿用旧版只读缓存，不复制、覆盖或改名。
struct Snapshot {
    Manifest manifest;
    QJsonArray stamps;
    QByteArray serialize(const QString& source) const {
        QJsonObject data{{"source",source},{"metadata",QString::fromLatin1(manifest.raw)},{"stamps",stamps}};
        const auto body=QJsonDocument(data).toJson(QJsonDocument::Compact);
        return digest(body,QCryptographicHash::Sha256)+body;
    }
    static Snapshot load(const QString& path, const QString& source, int minimum) {
        const auto data=read(path,2*maxMetadata);
        const auto body=data.mid(64);
        if(data.size()<64 || digest(body,QCryptographicHash::Sha256)!=data.left(64)) return {};
        const auto object=QJsonDocument::fromJson(body).object();
        if(object.value("source")!=source) return {};
        Snapshot snapshot{parse(object.value("metadata").toString().toLatin1(),minimum),
                          object.value("stamps").toArray()};
        return snapshot.manifest.entries.size()==snapshot.stamps.size() ? snapshot : Snapshot{};
    }
};

using Index = QHash<quint32,QString>;
struct Update {
    QString phase;
    QString error;
    int done=0, total=0;
    qint64 doneBytes=0, totalBytes=0;
    Index index;
    bool invalidate=false;
    QVariantMap state(bool ready) const {
        return {{"phase",phase},{"ready",ready},{"done",done},{"total",total},
                {"doneBytes",doneBytes},{"totalBytes",totalBytes},{"error",error}};
    }
};

struct Job {
    QString root, source, endpoint;
    int minimum;
    bool restore, automatic, online;
    std::shared_ptr<std::atomic_int> stop;
    QPromise<Update>& progress;
    Update status;
    QElapsedTimer notify;

    void report(const QString& phase, bool force=false) {
        if(!force && phase==status.phase && notify.isValid() && notify.elapsed()<150) return;
        status.phase=phase;
        progress.addResult(status);
        status.index.clear();
        status.invalidate=false;
        notify.start();
    }

    // 网络事件循环、摘要和解码都留在后台。每源串行，四源共用请求频率上限和响应体。
    QByteArray fetch(QNetworkAccessManager& network, const QString& name, int limit) {
        static QMutex rate;
        static QElapsedTimer request;
        {
            QMutexLocker guard(&rate);
            while(request.isValid() && request.elapsed()<125 && !*stop) QThread::msleep(10);
            if(*stop) return {};
            request.start();
        }
        QNetworkRequest req(QUrl(endpoint+source+"/"+name));
        req.setAttribute(QNetworkRequest::RedirectPolicyAttribute,QNetworkRequest::ManualRedirectPolicy);
        req.setRawHeader("Accept-Encoding","identity");
        req.setTransferTimeout(15000);
        const std::unique_ptr<QNetworkReply> reply(network.get(req));
        reply->setReadBufferSize(limit+1);
        QEventLoop loop;
        QTimer cancel;
        QObject::connect(&cancel,&QTimer::timeout,&loop,[&] { if(*stop) reply->abort(); });
        cancel.start(75);
        QObject::connect(reply.get(),&QNetworkReply::readyRead,&loop,[&] {
            if(reply->bytesAvailable()>limit) reply->abort();
        });
        QObject::connect(reply.get(),&QNetworkReply::finished,&loop,&QEventLoop::quit);
        QTimer::singleShot(30000,reply.get(),&QNetworkReply::abort);
        if(!reply->isFinished()) loop.exec();
        if(*stop || reply->error()!=QNetworkReply::NoError || reply->url()!=req.url()
           || reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt()!=200
           || reply->hasRawHeader("Content-Range")) return {};
        auto data=reply->read(limit+1);
        const auto length=reply->rawHeader("Content-Length");
        if(data.size()>limit || (!length.isEmpty() && length.toLongLong()!=data.size())) return {};
        if(name=="metadata") {
            const auto tag=reply->rawHeader("ETag").toLower();
            static const QRegularExpression md5(R"re(\A"[a-f0-9]{32}"\z)re");
            if(md5.match(QString::fromLatin1(tag)).hasMatch()) {
                if(tag!="\""+digest(data,QCryptographicHash::Md5)+"\"") return {};
            } else if(length.isEmpty()) return {};
        }
        return data;
    }

    void count(const Entry& e) {
        ++status.done;
        status.doneBytes+=e.bytes;
    }

    // 快照中的文件已逐张验过。启动只查目录信息，变更过的文件重新校验。
    bool restoreIndex(const Snapshot& current) {
        const auto& manifest=current.manifest;
        status.total=int(manifest.entries.size());
        status.totalBytes=manifest.bytes;
        if(!status.total) return false;
        Index index;
        for(int i=0;i<status.total;++i) {
            if(*stop) return false;
            const auto& e=manifest.entries[i];
            const auto stamp=current.stamps[i].toInteger();
            const auto path=root+"/"+e.file(stamp<0);
            const QFileInfo info(path);
            if(!info.isFile() || linked(info) || info.size()!=e.bytes
               || (info.lastModified().toMSecsSinceEpoch()!=(stamp<0 ? -stamp : stamp)
                   && !validImage(e,read(path,e.bytes)))) return false;
            index.insert(e.code,path);
            count(e);
        }
        status.index=index;
        return true;
    }

    QString install(const Snapshot& current, bool intact) {
        QNetworkAccessManager network;
        Manifest manifest;
        for(int attempt=0;attempt<3 && !*stop && manifest.entries.isEmpty();++attempt) {
            if(attempt) backoff(attempt);
            manifest=parse(fetch(network,"metadata",maxMetadata),minimum);
        }
        if(*stop) return {};
        if(manifest.entries.isEmpty() || manifest.entries.size()<current.manifest.entries.size())
            return "卡图清单不完整，请稍后重试";
        if(intact && manifest.raw==current.manifest.raw) {
            QFile::remove(root+pendingFile);
            return {};
        }
        Snapshot next{manifest,{}};
        status={};
        status.total=int(manifest.entries.size());
        status.totalBytes=manifest.bytes;
        report("checking");
        if(!save(root+pendingFile,source.toUtf8())) return "无法保存下载进度";
        QHash<quint32,int> installed;
        if(intact) {
            for(int i=0;i<current.manifest.entries.size();++i)
                installed.insert(current.manifest.entries[i].code,i);
        }
        QList<int> missing;
        for(int i=0;i<status.total;++i) {
            if(*stop) return {};
            const auto& e=manifest.entries[i];
            const int previous=installed.value(e.code,-1);
            qint64 stamp=0;
            if(previous>=0 && e.md5==current.manifest.entries[previous].md5
               && e.bytes==current.manifest.entries[previous].bytes) {
                stamp=current.stamps[previous].toInteger();
            } else {
                for(bool legacy:{false,true}) {
                    const auto path=root+"/"+e.file(legacy);
                    if(validImage(e,read(path,e.bytes))) {
                        stamp=QFileInfo(path).lastModified().toMSecsSinceEpoch()*(legacy?-1:1);
                        break;
                    }
                }
            }
            if(stamp) count(e);
            else missing.append(i);
            next.stamps.append(stamp);
            report("checking");
        }
        // 安装记录还在而目录已被清空时，不能把整套重下当成日常增量。
        if(automatic && (missing.size()*5>status.total || status.totalBytes-status.doneBytes>256*1024*1024)) {
            save(root+pendingFile,"paused");
            return "需要下载较多卡图，请手动下载";
        }
        for(const int i:missing) {
            report("downloading",true);
            const auto& e=manifest.entries[i];
            const auto path=root+"/"+e.file(false);
            bool saved=false;
            for(int attempt=0;attempt<3 && !*stop;++attempt) {
                if(attempt) backoff(attempt);
                auto data=fetch(network,e.name(),e.bytes);
                if(!validImage(e,data)) continue;
                if(!save(path,data)) return "无法保存卡图，请检查磁盘空间";
                next.stamps[i]=QFileInfo(path).lastModified().toMSecsSinceEpoch();
                count(e);
                saved=true;
                break;
            }
            if(*stop) return {};
            if(!saved) return "卡图下载失败，请稍后重试";
        }
        // 下载过程可能持续很久，切换前再核对所有文件是否仍在。
        status.done=0;
        status.doneBytes=0;
        if(!restoreIndex(next) || *stop || !save(root+activeFile,next.serialize(source))) {
            status.index.clear();
            return "卡图保存不完整，请重试";
        }
        QFile::remove(root+pendingFile);
        return {};
    }

    void backoff(int attempt) const {
        for(int i=0;i<attempt*10 && !*stop;++i) QThread::msleep(50);
    }

    void run(const Index& previous) {
        QLockFile lock(root+"/picture.lock");
        lock.setStaleLockTime(0);
        const bool exclusive=online && !linked(QFileInfo(lock.fileName())) && lock.tryLock();
        // 只有玩家主动暂停才阻止已安装图源下次启动时自动重试。
        const auto rememberPause=qScopeGuard([&] {
            if(exclusive && *stop==Paused && status.index.isEmpty()) save(root+pendingFile,"paused");
        });
        const bool pending=QFileInfo::exists(root+pendingFile);
        const auto current=Snapshot::load(root+activeFile,source,minimum);
        const bool installed=!current.manifest.entries.isEmpty();
        const bool intact=restoreIndex(current);
        if(*stop) { status.phase="paused"; status.index.clear(); return; }
        // 另一窗口可能在本次检查前已完成切换。相同索引不重复触发刷新。
        if(!restore && status.index==previous) status.index.clear();
        status.invalidate=!intact;
        const bool paused=pending && (!installed || read(root+pendingFile,16)=="paused");
        if(automatic && (!installed || !online || paused)) {
            if(paused) status.phase="paused";
            else if(intact) status.phase="ready";
            else if(installed || QFileInfo::exists(root+activeFile)) {
                status.phase="failed";
                status.error="卡图不完整，请重新下载";
            } else status.phase="idle";
            return;
        }
        if(!exclusive) {
            status.phase="failed";
            status.error="卡图目录忙，请稍后重试";
            return;
        }
        report("checking",true);
        status.error=install(current,intact);
        if(*stop && status.index.isEmpty()) {
            status.error.clear();
            status.phase="paused";
        } else status.phase=status.error.isEmpty() ? "ready" : "failed";
    }
};
}

CardPicturePack::CardPicturePack(QObject* parent):QObject(parent) {}
CardPicturePack::~CardPicturePack() { stop(); }

void CardPicturePack::stop() {
    for(const auto& flag:std::as_const(jobs_)) {
        int running=Running;
        flag->compare_exchange_strong(running,Closing);
    }
    jobs_.clear();
}

void CardPicturePack::initialize(const QString& directory, bool offline, const QString& preferredSource) {
    stop();
    pictures_.clear();
    directory_=directory.isEmpty() ? QString{} : QDir(directory).absolutePath();
    offline_=offline;
    for(const auto& source:sources) {
        Update initial;
        initial.phase="idle";
        states_[source]=initial.state(false);
        const auto root=directory_+"/"+source;
        if(!directory_.isEmpty() && (QFileInfo::exists(root+activeFile) || QFileInfo::exists(root+pendingFile)))
            start(source,source==preferredSource ? Action::RestoreAndCheck : Action::Restore);
    }
    emit changed();
}

bool CardPicturePack::ready(const QString& source) const {
    return pictures_.contains(source);
}

QString CardPicturePack::picture(const QString& source, quint32 code) const {
    if(!code) return {};
    const auto path=pictures_.value(source).value(code);
    return path.isEmpty() ? QString{} : QUrl::fromLocalFile(path).toString();
}

void CardPicturePack::download(const QString& source) {
    if(!offline_) start(source,Action::Download);
}

void CardPicturePack::pause(const QString& source) {
    if(auto flag=jobs_.value(source);flag && states_.value(source).toMap().value("phase")!="restoring")
        *flag=Paused;
}

void CardPicturePack::check(const QString& source) {
    if(!offline_ && ready(source)) start(source,Action::Check);
}

void CardPicturePack::start(const QString& source, Action action) {
    if(directory_.isEmpty() || !sources.contains(source) || jobs_.contains(source)) return;
    const bool restore=action==Action::Restore || action==Action::RestoreAndCheck;
    const bool online=!offline_ && action!=Action::Restore;
    auto flag=std::make_shared<std::atomic_int>(Running);
    jobs_.insert(source,flag);
    auto state=states_.value(source).toMap();
    state["phase"]=restore ? "restoring" : "checking";
    state["error"]=QString{};
    states_[source]=state;
    auto watcher=new QFutureWatcher<Update>(this);
    auto apply=[this,source,flag](const Update& result, bool finished) {
        if(jobs_.value(source)!=flag) return;
        if(finished) jobs_.remove(source);
        const bool removed=result.invalidate && pictures_.remove(source);
        if(!result.index.isEmpty()) pictures_[source]=result.index;
        states_[source]=result.state(ready(source));
        emit changed();
        if(removed || !result.index.isEmpty()) emit packChanged(source);
    };
    connect(watcher,&QFutureWatcherBase::resultReadyAt,this,[watcher,apply](int i) {
        const auto result=watcher->resultAt(i);
        if(result.phase=="checking" || result.phase=="downloading") apply(result,false);
    });
    connect(watcher,&QFutureWatcherBase::finished,this,[watcher,apply] {
        watcher->deleteLater();
        apply(watcher->resultAt(watcher->future().resultCount()-1),true);
    });
    // 下载可能持续几十分钟，不占用卡库和首页等任务的共用线程池。
    static QThreadPool transfers;
    transfers.setMaxThreadCount(4);
    const auto previous=pictures_.value(source);
    watcher->setFuture(QtConcurrent::run(&transfers,[=,dir=directory_,url=endpoint_,minimum=minimumRows_](QPromise<Update>& results) {
        const auto root=dir+"/"+source;
        Job job{root,source,url,minimum,restore,action!=Action::Download,online,flag,results};
        if(linked(QFileInfo(dir)) || linked(QFileInfo(root)) || !QDir().mkpath(root)) {
            job.status.invalidate=true;
            job.status.phase="failed";
            job.status.error="无法打开卡图目录";
        } else job.run(previous);
        results.addResult(job.status);
    }));
    if(!restore) emit changed();
}
}
