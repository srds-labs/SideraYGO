#include "resource_update.h"
#include "replay_scripts.h"
#include <QCoreApplication>
#include <QBuffer>
#include <QtEndian>
#include <QtCore/private/qzipreader_p.h>
#include <QCryptographicHash>
#include <QDir>
#include <QDirIterator>
#include <QEventLoop>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLockFile>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QTemporaryDir>
#include <QTimer>
#include <QUrlQuery>
#include <QUuid>
#include <QXmlStreamReader>
#include <algorithm>
#include <stdexcept>
#include <memory>
#include <archive.h>
#include <archive_entry.h>

namespace sidera {
namespace {
struct DownloadInterrupted : std::runtime_error { using std::runtime_error::runtime_error; };
constexpr int packageIdleMs=30000;
constexpr int maxStalledAttempts=3;

void fail(const QString& text) { throw std::runtime_error(text.toUtf8().constData()); }
void checkCancelled() {
    if (QThread::currentThread()->isInterruptionRequested()) fail(QStringLiteral("下载已取消，可在下次启动时重试。"));
}
bool officialUrl(const QUrl& url) {
    const auto host = url.host().toLower();
    return url.isValid() && url.scheme() == "https" && (host == "moecube.com" || host.endsWith(".moecube.com"))
        && url.userInfo().isEmpty() && (url.port() == -1 || url.port() == 443 || url.port() == 444);
}
void rejectLinks(const QString& path) {
    QFileInfo item(QDir::cleanPath(QFileInfo(path).absoluteFilePath()));
    while (!item.filePath().isEmpty()) {
        if (item.isSymbolicLink() || item.isJunction()) fail(QStringLiteral("资源路径不能经过链接目录：") + item.filePath());
        const auto parent = item.dir().absolutePath();
        if (parent == item.absoluteFilePath()) break;
        item.setFile(parent);
    }
}
QByteArray digest(const QString& path) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) fail(QStringLiteral("无法读取资源：") + path);
    QCryptographicHash hash(QCryptographicHash::Sha256);
    while (!file.atEnd()) { checkCancelled(); const auto bytes=file.read(1024*1024); if(bytes.isEmpty() && file.error()!=QFile::NoError)fail(QStringLiteral("读取资源失败：")+path); hash.addData(bytes); }
    return hash.result().toHex();
}
bool stageVerified(const QString& target,const QByteArray& data,const QByteArray& expected) {
    if(QCryptographicHash::hash(data,QCryptographicHash::Sha256).toHex()!=expected)return false;
    if(!QDir().mkpath(QFileInfo(target).path()))fail(QStringLiteral("无法创建资源目录。"));
    QSaveFile out(target);
    if(!out.open(QIODevice::WriteOnly) || out.write(data)!=data.size() || !out.commit())
        fail(QStringLiteral("无法写入资源文件。"));
    return true;
}
// 只复制清单内的普通文件，来源不可用时继续走官方源。写入的副本还会逐文件校验。
bool copyVerified(const QString& source,const QString& target,const QByteArray& expected,qint64 size=-1) {
    const QFileInfo info(source);
    if(!info.isFile() || info.size()>(size<0?512LL*1024*1024:size) || (size>=0 && info.size()!=size))return false;
    try {rejectLinks(source);} catch(const std::exception&){return false;}
    QFile file(source);
    if(!file.open(QIODevice::ReadOnly))return false;
    // 不同客户端可能整套卡图都不同，小文件先校验再落盘。
    if(info.size()<=2*1024*1024) {
        const auto data=file.read(info.size()+1);
        return data.size()==info.size() && file.error()==QFileDevice::NoError && stageVerified(target,data,expected);
    }
    if(!QDir().mkpath(QFileInfo(target).path()))fail(QStringLiteral("无法创建资源目录。"));
    QSaveFile out(target);
    if(!out.open(QIODevice::WriteOnly))fail(QStringLiteral("无法写入资源文件。"));
    QCryptographicHash hash(QCryptographicHash::Sha256);
    qint64 bytes=0;
    while(!file.atEnd()){
        checkCancelled();
        const auto chunk=file.read(256*1024);
        if(chunk.isEmpty() || (bytes+=chunk.size())>info.size())return false;
        hash.addData(chunk);
        if(out.write(chunk)!=chunk.size())fail(QStringLiteral("磁盘写入失败。"));
    }
    if(bytes!=info.size() || file.error()!=QFileDevice::NoError || hash.result().toHex()!=expected)return false;
    if(!out.commit())fail(QStringLiteral("无法保存资源文件。"));
    return true;
}
// MDPro3 的 ZIP 在解压版本 1.0 / 2.0 的高字节带有 Unix 标记。
// Qt 6.8 能列出文件却拒绝读取。只在内存中修正标准 ZIP 中央目录里的已知标记。
bool prepareMyCardZip(QByteArray& bytes) {
    const auto end=bytes.lastIndexOf("PK\x05\x06");
    if(end<0 || end+22>bytes.size())return false;
    const auto u16=[&](qsizetype at){return qFromLittleEndian<quint16>(bytes.constData()+at);};
    const auto u32=[&](qsizetype at){return qFromLittleEndian<quint32>(bytes.constData()+at);};
    const int count=u16(end+10);
    qsizetype pos=u32(end+16);
    if(count>50000 || u32(end+4)!=0 || u16(end+8)!=count || pos+u32(end+12)!=end ||
       end+22+u16(end+20)!=bytes.size())return false;
    for(int i=0;i<count;++i) {
        if(pos+46>end || u32(pos)!=0x02014b50)return false;
        const auto method=u16(pos+10);
        if((method!=0 && method!=8) || (u16(pos+8)&1) || u32(pos+20)>bytes.size())return false;
        if(u16(pos+6)==0x0314 || (method==0 && u16(pos+6)==0x030a))bytes[pos+7]=0;
        pos+=46+u16(pos+28)+u16(pos+30)+u16(pos+32);
    }
    return pos==end;
}
// MDPro3 的脚本及超先行包是 ZIP。只按官方清单取内容，包内路径不参与生成目标路径。
void reusePackedResources(const QString& path,bool expansion,const QString& stage,
                          const QMap<QString,QByteArray>& manifest,QSet<QString>& missing,
                          const std::function<void(int,int)>& report) {
    const QFileInfo file(path);
    if(!file.isFile() || file.size()<=0 || file.size()>128*1024*1024)return;
    try {rejectLinks(path);} catch(const std::exception&) {return;}
    QFile input(path);
    if(!input.open(QIODevice::ReadOnly))return;
    auto bytes=input.read(file.size()+1);
    if(bytes.size()!=file.size() || !prepareMyCardZip(bytes))return;
    QBuffer buffer(&bytes);
    if(!buffer.open(QIODevice::ReadOnly))return;
    QZipReader zip(&buffer);
    if(zip.status()!=QZipReader::NoError || zip.count()>50000)return;
    const auto entries=zip.fileInfoList();
    qint64 total=0;
    QSet<QString> seen;
    for(const auto& entry:entries) {
        if(entry.isDir)continue;
        if(!entry.isFile || entry.size<0 || entry.size>16*1024*1024 ||
           (total+=entry.size)>256*1024*1024 || seen.contains(entry.filePath))return;
        seen.insert(entry.filePath);
    }
    int checked=0;
    for(const auto& entry:entries) {
        checkCancelled();
        if(missing.isEmpty())break;
        if(++checked%100==0)report(checked,int(entries.size()));
        if(!entry.isFile || !safeResourcePath(entry.filePath))continue;
        if(!expansion && !entry.filePath.startsWith("script/"))continue;
        const auto key=expansion?"expansions/"+entry.filePath:entry.filePath;
        if(!missing.contains(key))continue;
        const auto data=zip.fileData(entry.filePath);
        if(data.size()==entry.size && stageVerified(stage+"/"+key,data,manifest.value(key)))missing.remove(key);
    }
}

void writeAtomic(const QString& path, const QByteArray& bytes) {
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly) || file.write(bytes) != bytes.size() || !file.commit()) fail(QStringLiteral("无法保存资源状态：") + path);
}
QNetworkRequest downloadRequest(const QUrl& url) {
    QNetworkRequest req(url);
    req.setRawHeader("User-Agent", "SideraYGO/0.1 (MyCard resource protocol)");
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute,QNetworkRequest::ManualRedirectPolicy);
    return req;
}
bool matchesRange(QNetworkReply* reply,qint64 first,qint64 last,qint64 total) {
    const QByteArray range="bytes "+QByteArray::number(first)+"-"+QByteArray::number(last)+"/"+QByteArray::number(total);
    return reply->rawHeader("Content-Range").trimmed()==range;
}
// 响应体大小、重定向域名、超时及用户取消均在下载期间检查，不能在读完整包后才限制。
QByteArray request(QNetworkAccessManager& network, QUrl url, qint64 limit, QStringList& trace,
                   QIODevice* output = nullptr, const QByteArray& body = {},
                   std::function<void(qint64)> onBytes = {},const QUrl& alternate = {}) {
    QElapsedTimer requestTime;requestTime.start();
    // 目录很小，可快速切换官方节点。正式版清单约 2.5 MB，单独限制无数据时间和总时间。
    const bool baseManifest=!output && body.isEmpty() && url.path().contains("/checksums/ygopro/");
    const int metadataDeadlineMs=url.path()=="/apps.json"?8000:baseManifest?180000:25000;
    const auto offset=output?output->pos():0;
    bool resume=offset>0;
    for (int redirect=0; redirect<5; ++redirect) {
        checkCancelled();
        if(!output && requestTime.elapsed()>=metadataDeadlineMs)fail(QStringLiteral("检查资源服务器超时。"));
        if (!officialUrl(url)) fail(QStringLiteral("更新源返回了不受支持的下载地址。"));
        auto req=downloadRequest(url);
        if(output)req.setRawHeader("Accept-Encoding","identity");
        if(resume)req.setRawHeader("Range","bytes="+QByteArray::number(offset)+"-");
        // 包请求自行记录无数据超时，避免将 Qt 的所有 OperationCanceledError 都归为超时。
        if(!output && !baseManifest)req.setTransferTimeout(qMin(20000,metadataDeadlineMs));
        if(!body.isEmpty())req.setHeader(QNetworkRequest::ContentTypeHeader,"application/json");
        QElapsedTimer elapsed;elapsed.start();
        auto reply = body.isEmpty() ? network.get(req) : network.post(req,body);
        QEventLoop loop; QTimer cancel,deadline; cancel.setInterval(100);deadline.setSingleShot(true);
        deadline.setTimerType(Qt::PreciseTimer);
        QByteArray result; qint64 received=0,start=0; QString problem;
        qint64 firstByte=-1,lastByte=0;
        QString reason;
        const auto reject=[&](const QString& cause,const QString& message) {
            reason=cause;problem=message;reply->abort();
        };
        // MyCard 增量接口创建新包时返回 201，普通 GET 仍只接受完整的 200 响应。
        const auto accepted=[&](int code){return code==200 || (code==201 && !body.isEmpty() && !output)
            || (code==206 && resume && matchesRange(reply,offset,limit-1,limit));};
        const auto drain=[&] {
            if(!problem.isEmpty() || !reply->isOpen())return;
            const int code=reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            if(!accepted(code)){
                if(code==206)reject("range",QStringLiteral("资源包续传位置不匹配。"));
                else reply->readAll();
                return;
            }
            const auto bytes=reply->readAll();
            if(bytes.isEmpty())return;
            lastByte=elapsed.elapsed();
            if(firstByte<0)firstByte=lastByte;
            if(output)deadline.start(packageIdleMs);
            if(output && received==0) {
                const auto encoding=reply->rawHeader("Content-Encoding").toLower();
                if(!encoding.isEmpty() && encoding!="identity"){reject("encoding",QStringLiteral("资源包编码不支持续传。"));return;}
                if(code==206) {
                    start=offset;
                    qInfo()<<"资源续传起始字节"<<offset;
                }
                else if(offset>0) {
                    // 节点忽略 Range，从零覆盖同一包。保留旧长度，重复的前缀不推进断点。
                    if(!output->seek(0)){reject("write",QStringLiteral("无法写入下载缓存。"));return;}
                }
            }
            received+=bytes.size();
            if(start+received>limit){reject("size",QStringLiteral("下载超过清单声明的大小。"));return;}
            if(output){if(output->write(bytes)!=bytes.size()){reject("write",QStringLiteral("磁盘写入失败。"));return;}}
            else result+=bytes;
            if(onBytes)onBytes(qMax(offset,start+received));
        };
        QObject::connect(reply,&QIODevice::readyRead,&loop,drain);
        QObject::connect(reply,&QNetworkReply::finished,&loop,&QEventLoop::quit);
        QObject::connect(&cancel,&QTimer::timeout,&loop,[&]{
            if(QThread::currentThread()->isInterruptionRequested()){reply->abort();return;}
            // 大清单不支持断点。首字节仍限 20 秒，收到正文后允许短暂断流，
            // 只按实际收到的数据重置等待时间，避免 Qt 中途取消后从零重来。
            if(baseManifest && problem.isEmpty() && elapsed.elapsed()-lastByte >= (firstByte<0?20000:45000))
                reject("manifest-idle",QStringLiteral("检查资源服务器超时。"));
        });
        QObject::connect(&deadline,&QTimer::timeout,&loop,[&]{
            if(output)reject("idle-timeout",QStringLiteral("下载资源时网络超时。"));
            else reject("deadline",QStringLiteral("检查资源服务器超时。"));
        });
        // 下载中途降速时，保持原请求运行，用另一条官方线路实测相同包的有效区间。
        QTimer sampleTimer;
        std::unique_ptr<QNetworkReply> probe;
        qint64 sampleBytes=0,sampleAt=0;
        constexpr qint64 sampleSize=128*1024;
        if(output && officialUrl(alternate)) {
            QObject::connect(&sampleTimer,&QTimer::timeout,&loop,[&]{
                const auto now=elapsed.elapsed();
                const auto speed=(received-sampleBytes)*1000/qMax<qint64>(1,now-sampleAt);
                sampleBytes=received;sampleAt=now;
                const auto first=start+received;
                if(probe || speed>=96*1024 || first<=offset || limit-first<1024*1024)return;
                const auto last=first+sampleSize-1;
                auto test=downloadRequest(alternate);
                test.setRawHeader("Range","bytes="+QByteArray::number(first)+"-"+QByteArray::number(last));
                test.setRawHeader("Accept-Encoding","identity");
                test.setTransferTimeout(4500);
                probe.reset(network.get(test));probe->setReadBufferSize(sampleSize+1);
                QObject::connect(probe.get(),&QNetworkReply::metaDataChanged,&loop,[&]{
                    if(probe->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt()!=206)probe->abort();
                });
                QObject::connect(probe.get(),&QNetworkReply::finished,&loop,[&,first,last,now,speed]{
                    const auto duration=qMax<qint64>(1,elapsed.elapsed()-now);
                    if(!reply->isFinished() && duration<=4500 && limit-start-received>sampleSize &&
                       probe->error()==QNetworkReply::NoError && probe->bytesAvailable()==sampleSize &&
                       probe->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt()==206 &&
                       matchesRange(probe.get(),first,last,limit) &&
                       sampleSize*1000/duration>qMax(speed,(start+received-first)*1000/duration)*3/2)
                        reject("faster-mirror",QStringLiteral("正在切换下载线路。"));
                });
                QTimer::singleShot(4500,probe.get(),[&]{if(probe && !probe->isFinished())probe->abort();});
                QTimer::singleShot(30000,&loop,[&]{probe.reset();});
            });
            sampleTimer.start(6000);
        }
        deadline.start(output?packageIdleMs:qMax(1,metadataDeadlineMs-int(requestTime.elapsed())));
        cancel.start();if(!reply->isFinished())loop.exec();drain();cancel.stop();deadline.stop();sampleTimer.stop();
        if(probe){QObject::disconnect(probe.get(),nullptr,&loop,nullptr);probe.reset();}
        const auto status=reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const auto next=reply->attribute(QNetworkRequest::RedirectionTargetAttribute).toUrl();
        const bool validResponse=accepted(status);
        const auto duration=elapsed.elapsed();
        const bool http2=reply->attribute(QNetworkRequest::Http2WasUsedAttribute).toBool();
        const auto netError=reply->error(); const auto errorText=reply->errorString(); delete reply;
        checkCancelled();
        // 诊断只记录固定的请求类别、官方节点和数值，避免复制本机路径、查询参数或响应正文。
        const auto kind=output?"package":url.path()=="/apps.json"?"catalog":
            url.path().contains("/checksums/")?"manifest":"links";
        const auto host=url.host();
        const bool known=host=="sapi.moecube.com" || host=="cdntx.moecube.com" || host=="cdncf.moecube.com";
        if(reason.isEmpty()) {
            if(netError==QNetworkReply::OperationCanceledError)reason="aborted";
            else if(netError==QNetworkReply::TimeoutError)reason="timeout";
            else if(status>=300 && status<400)reason="redirect";
            else if(status>=400)reason="http";
            else if(netError!=QNetworkReply::NoError)reason="network";
            else if(!validResponse)reason="status";
            else if(output && start+received<limit)reason="short";
            else reason="ok";
        }
        auto line=QStringLiteral("%1 %2:%3 HTTP=%4 Qt=%5 bytes=%6 elapsedMs=%7 firstMs=%8 idleMs=%9 reason=%10")
            .arg(QString::fromLatin1(kind),known?host:QStringLiteral("moecube")).arg(url.port(443))
            .arg(status).arg(int(netError)).arg(received).arg(duration).arg(firstByte).arg(duration-lastByte).arg(reason);
        if(output)line+=QStringLiteral(" offset=%1 total=%2 h2=%3").arg(resume?offset:0).arg(limit).arg(http2);
        trace.append(line);
        if(trace.size()>4)trace.removeFirst();
        if(reason=="idle-timeout" || reason=="faster-mirror")throw DownloadInterrupted(problem.toUtf8().constData());
        if(!problem.isEmpty())fail(problem);
        if(status>=300 && status<400 && !next.isEmpty()){url=url.resolved(next);continue;}
        if(status==416 && resume){resume=false;continue;}
        if(netError!=QNetworkReply::NoError || !validResponse) {
            const auto message=QStringLiteral("连接资源服务器失败（HTTP %1）：%2").arg(status).arg(errorText);
            if(output)throw DownloadInterrupted(message.toUtf8().constData());
            fail(message);
        }
        return result;
    }
    fail(QStringLiteral("下载重定向次数过多。"));return {};
}
void extractPackage(const QString& archivePath,const QString& destination,const QMap<QString,QByteArray>& manifest,
                    QSet<QString>& remaining,const std::function<void()>& onFile={}) {
    std::unique_ptr<archive,decltype(&archive_read_free)> reader(archive_read_new(),archive_read_free);
    if(!reader || archive_read_support_filter_zstd(reader.get())!=ARCHIVE_OK || archive_read_support_format_tar(reader.get())!=ARCHIVE_OK)fail(QStringLiteral("无法初始化资源解包组件。"));
    if(archive_read_set_options(reader.get(),"tar:hdrcharset=UTF-8")!=ARCHIVE_OK)fail(QStringLiteral("无法设置资源包编码。"));
#ifdef Q_OS_WIN
    const int opened=archive_read_open_filename_w(reader.get(),archivePath.toStdWString().c_str(),128*1024);
#else
    const int opened=archive_read_open_filename(reader.get(),QFile::encodeName(archivePath).constData(),128*1024);
#endif
    if(opened!=ARCHIVE_OK)fail(QStringLiteral("无法读取资源包。"));
    QSet<QString> seen;archive_entry* entry=nullptr;qint64 total=0;int count=0;
    for(;;){
        checkCancelled();const int next=archive_read_next_header(reader.get(),&entry);if(next==ARCHIVE_EOF)break;
        if(next!=ARCHIVE_OK)fail(QStringLiteral("资源包目录损坏或编码无效。"));
        if(++count>100000)fail(QStringLiteral("资源包条目过多。"));
        const auto raw=archive_entry_pathname_utf8(entry);if(!raw)fail(QStringLiteral("资源包路径编码无效。"));
        const QByteArray utf8(raw);QString name=QString::fromUtf8(utf8);if(name.toUtf8()!=utf8)fail(QStringLiteral("资源包路径不是 UTF-8。"));
        while(name.startsWith("./"))name.remove(0,2);if(name.endsWith('/'))name.chop(1);
        const auto type=archive_entry_filetype(entry);
        if(archive_entry_hardlink(entry) || archive_entry_symlink(entry) || (type!=AE_IFREG && type!=AE_IFDIR))fail(QStringLiteral("资源包包含链接或特殊文件。"));
        if((name.isEmpty() || name==".") && type==AE_IFDIR)continue;
        if(!safeResourcePath(name) || seen.contains(name.toCaseFolded()))fail(QStringLiteral("资源包包含不安全或重复路径。"));seen.insert(name.toCaseFolded());
        const qint64 size=archive_entry_size(entry);total+=size;
        if(size<0 || size>512LL*1024*1024 || total>8LL*1024*1024*1024)fail(QStringLiteral("资源包展开大小超出限制。"));
        if(type==AE_IFDIR || !manifest.contains(name) || !remaining.contains(name)){
            if(archive_read_data_skip(reader.get())!=ARCHIVE_OK)fail(QStringLiteral("资源包数据不完整。"));continue;
        }
        // 路径验证后由 Qt 写文件，避免外部解包进程的系统代码页及路径处理差异。
        const auto target=QDir(destination).filePath(name);rejectLinks(target);
        if(!QDir().mkpath(QFileInfo(target).path()))fail(QStringLiteral("无法创建资源目录。"));
        // 只向本次新建的暂存目录写入。整份快照校验后才切换，无需为每个小文件单独同步和改名。
        QFile file(target);if(!file.open(QIODevice::WriteOnly|QIODevice::NewOnly))fail(QStringLiteral("无法写入资源文件。"));
        QCryptographicHash hash(QCryptographicHash::Sha256);qint64 copied=0;char buffer[128*1024];
        for(;;){
            checkCancelled();const auto bytes=archive_read_data(reader.get(),buffer,sizeof(buffer));if(bytes==0)break;
            if(bytes<0 || copied+bytes>size)fail(QStringLiteral("资源解包失败。"));
            if(file.write(buffer,bytes)!=bytes)fail(QStringLiteral("磁盘写入失败。"));
            copied+=bytes;hash.addData(QByteArrayView(buffer,bytes));
        }
        if(copied!=size || hash.result().toHex()!=manifest.value(name))fail(QStringLiteral("资源文件校验失败：")+name);
        if(!file.flush())fail(QStringLiteral("磁盘写入失败。"));
        file.close();
        if(file.error()!=QFileDevice::NoError)fail(QStringLiteral("无法保存资源文件。"));
        remaining.remove(name);
        if(onFile)onFile();
    }
}
QString api(const QString& kind,const QString& module,const QString& version) {
    return "https://sapi.moecube.com/release/update/"+kind+"/"+module+"/"+version+"?platform=win32&locale=zh-CN&arch=x64";
}
QList<QUrl> downloadSources(const ResourcePackage& package) {
    auto sources=package.urls;
    // 仅为官方公开的同路径资源包补全另一节点。不转交查询参数或带签名的下载链接。
    for(const auto& url:package.urls) {
        if(url.hasQuery() || url.hasFragment() || url.port(443)!=443 ||
           url.path()!="/apprelease/packages/"+package.name)continue;
        QUrl mirror=url;
        if(url.host()=="cdncf.moecube.com")mirror.setHost("cdntx.moecube.com");
        else if(url.host()=="cdntx.moecube.com")mirror.setHost("cdncf.moecube.com");
        else continue;
        if(!sources.contains(mirror))sources.append(mirror);
    }
    return sources;
}
void validateDatabase(const QString& file) {
    const auto name="resource-verify-"+QUuid::createUuid().toString(QUuid::WithoutBraces);bool ok=false;
    {
        auto db=QSqlDatabase::addDatabase("QSQLITE",name);db.setDatabaseName(file);db.setConnectOptions("QSQLITE_OPEN_READONLY");
        if(db.open()){QSqlQuery query(db);ok=query.exec("PRAGMA quick_check") && query.next() && query.value(0).toString()=="ok";
            ok=ok && query.exec("SELECT count(*) FROM datas INNER JOIN texts USING(id)") && query.next() && query.value(0).toInt()>0;}
        db.close();
    }
    QSqlDatabase::removeDatabase(name);if(!ok)fail(QStringLiteral("下载的卡库无法使用，已保留旧资源。"));
}
}

QList<QUrl> preferredResourceSources(QNetworkAccessManager& network,const ResourcePackage& package,qint64 offset) {
    auto sources=downloadSources(package);
    constexpr qint64 sample=256*1024;
    if(sources.size()<2 || package.size-offset<4*sample)return sources;
    // 两条线路同时取相同区间，比较实际传完小段所需的时间。未响应的节点不阻塞正式下载。
    QEventLoop loop;
    QTimer deadline,cancel;
    deadline.setSingleShot(true);
    QObject::connect(&deadline,&QTimer::timeout,&loop,&QEventLoop::quit);
    QObject::connect(&cancel,&QTimer::timeout,&loop,[&] {
        if(QThread::currentThread()->isInterruptionRequested())loop.quit();
    });
    const auto last=offset+sample-1;
    QList<QNetworkReply*> replies;
    QUrl winner;
    int pending=0;
    for(const auto& url:sources) {
        if(!officialUrl(url))continue;
        auto request=downloadRequest(url);
        request.setRawHeader("Accept-Encoding","identity");
        request.setRawHeader("Range","bytes="+QByteArray::number(offset)+"-"+QByteArray::number(last));
        auto* reply=network.get(request);
        reply->setReadBufferSize(sample+1);
        replies.append(reply);
        ++pending;
        QObject::connect(reply,&QNetworkReply::finished,&loop,[&,reply,url] {
            --pending;
            if(winner.isEmpty() && reply->error()==QNetworkReply::NoError &&
               reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt()==206 &&
               matchesRange(reply,offset,last,package.size) && reply->bytesAvailable()==sample)
                winner=url;
            if(!pending || !winner.isEmpty())loop.quit();
        });
        QObject::connect(reply,&QNetworkReply::metaDataChanged,&loop,[reply] {
            // 测速时不接受整包响应或自动重定向，避免重复下载整包。
            if(reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt()!=206)reply->abort();
        });
        if(replies.size()==2)break;
    }
    deadline.start(4500);cancel.start(100);
    if(pending)loop.exec();
    for(auto* reply:replies) {
        QObject::disconnect(reply,nullptr,&loop,nullptr);
        if(!reply->isFinished())reply->abort();
        delete reply;
    }
    checkCancelled();
    if(!winner.isEmpty()) {
        sources.move(sources.indexOf(winner),0);
        qInfo().noquote()<<"资源测速优先节点"<<winner.host();
    }
    return sources;
}

bool safeResourcePath(const QString& path) {
    if(path.isEmpty() || path.startsWith('/') || path.contains('\\') || path.contains(':') || path.contains(QChar(0)) || path.contains('\n') || path.contains('\r'))return false;
    static const QRegularExpression device("^(con|prn|aux|nul|com[0-9]|lpt[0-9])(?:\\.|$)",QRegularExpression::CaseInsensitiveOption);
    for(const auto& part:path.split('/')) {
        if(part.isEmpty() || part=="." || part==".." || part.endsWith('.') || part.endsWith(' ') || part.startsWith('-') || device.match(part).hasMatch())return false;
        for(auto c:part)if(c.unicode()<32 || QString("<>\"|?*").contains(c))return false;
    }
    return true;
}
bool managedResourcePath(const QString& path) {
    if(!safeResourcePath(path))return false;
    if(path=="cards.cdb" || path=="strings.conf" || path=="lflist.conf")return true;
    const auto prefix=path.section('/',0,0),suffix=QFileInfo(path).suffix().toLower();
    if(prefix=="script")return suffix=="lua";
    if(prefix=="pics" || prefix=="textures")return QStringList{"jpg","jpeg","png","bmp","webp"}.contains(suffix);
    if(prefix=="sound")return QStringList{"wav","ogg","mp3"}.contains(suffix);
    if(prefix=="fonts")return QStringList{"ttf","otf"}.contains(suffix);
    return (prefix=="pack" && suffix=="ydk") || (prefix=="single" && suffix=="lua");
}
static QMap<QString,QByteArray> resourceFiles(const QByteArray& data,bool expansion,bool scriptsOnly=false) {
    QMap<QString,QByteArray> result;QSet<QString> names;
    static const QRegularExpression hash("^[0-9a-f]{64}$");
    for(const auto& raw:data.split('\n')) {
        auto line=raw;if(line.endsWith('\r'))line.chop(1);if(line.isEmpty())continue;
        const auto sep=line.indexOf("  ");if(sep<0)fail(QStringLiteral("资源校验清单格式错误。"));
        auto path=QString::fromUtf8(line.mid(sep+2));const auto sum=line.left(sep);
        if(sum.isEmpty())continue;
        if(!safeResourcePath(path) || !hash.match(QString::fromLatin1(sum)).hasMatch())fail(QStringLiteral("资源清单含有无效路径或校验值。"));
        if(names.contains(path.toCaseFolded()))fail(QStringLiteral("资源清单含有重复路径。"));names.insert(path.toCaseFolded());
        if(!expansion) {
            if(managedResourcePath(path))result.insert(path,sum);
        } else if(path.startsWith("expansions/")) {
            const auto relative=path.mid(11);
            if(relative.startsWith("script/") && managedResourcePath(relative))result.insert(path,sum);
            else if(!scriptsOnly && (relative=="test-release.cdb" || relative=="test-update.cdb" ||
                    relative=="test-strings.conf" || ((relative.startsWith("pics/") || relative.startsWith("pack/"))
                    && managedResourcePath(relative))))result.insert(path,sum);
        }
    }
    if(expansion) {
        const auto script=result.lowerBound("expansions/script/");
        if(result.size()>100000 || script==result.end() || !script.key().startsWith("expansions/script/")
            || (!scriptsOnly && (!result.contains("expansions/test-release.cdb")
                || !result.contains("expansions/test-update.cdb") || !result.contains("expansions/test-strings.conf"))))
            fail(QStringLiteral("超先行资源清单不完整。"));
        return result;
    }
    if(!result.contains("cards.cdb") || !result.contains("strings.conf") || !result.contains("lflist.conf") || !result.contains("script/utility.lua") || result.size()>100000)
        fail(QStringLiteral("资源清单缺少卡库或配套脚本。"));
    return result;
}
QMap<QString,QByteArray> resourceScriptChecksums(const QByteArray& data,bool expansion) {
    const auto files=resourceFiles(data,expansion,true);
    QMap<QString,QByteArray> scripts;
    for(auto it=files.cbegin();it!=files.cend();++it) {
        const auto path=expansion?it.key().mid(11):it.key();
        if(path.startsWith("script/"))scripts.insert(path,it.value());
    }
    return scripts;
}
QMap<QString,QByteArray> parseResourceChecksums(const QByteArray& data) {
    return resourceFiles(data,false);
}
static QList<ResourcePackage> readPackageLinks(const QByteArray& data,QStringList* trace,qsizetype maxPackages=100) {
    // 只复制固定分类，不记录地址、查询参数或 XML 正文。
    const auto invalid=[&](const char* reason,const QString& message) {
        if(trace) {
            trace->append(QStringLiteral("links invalid=")+QString::fromLatin1(reason));
            if(trace->size()>4)trace->removeFirst();
        }
        fail(message);
    };
    QXmlStreamReader xml(data);QList<ResourcePackage> result;QSet<QString> names;
    while(!xml.atEnd()) {
        xml.readNext();if(xml.isDTD() || xml.isEntityReference())invalid("entity",QStringLiteral("下载清单不允许实体声明。"));
        if(!xml.isStartElement() || xml.name()!=u"file")continue;
        if(result.size()>=maxPackages)invalid("count",QStringLiteral("下载清单中的资源包数量异常。"));
        ResourcePackage item;item.name=xml.attributes().value("name").toString();
        if(!safeResourcePath(item.name) || item.name.contains('/') || !item.name.endsWith(".tar.zst") || names.contains(item.name))invalid("name",QStringLiteral("下载包名称无效。"));
        names.insert(item.name);
        while(xml.readNextStartElement()) {
            if(xml.name()==u"size")item.size=xml.readElementText().toLongLong();
            else if(xml.name()==u"hash"){const auto type=xml.attributes().value("type").toString();const auto val=xml.readElementText();if(type=="sha-256")item.sha256=val.toLatin1();}
            else if(xml.name()==u"url"){
                // 同一包可同时列出多条地区线路。只保留允许的来源，不将其他地址交给测速或下载。
                const QUrl url(xml.readElementText().trimmed(),QUrl::StrictMode);
                if(officialUrl(url) && !item.urls.contains(url))item.urls.append(url);
            }
            else xml.skipCurrentElement();
        }
        if(xml.hasError())break;
        if(item.size<=0 || item.size>2LL*1024*1024*1024)invalid("size",QStringLiteral("下载包缺少有效大小。"));
        if(!QRegularExpression("^[0-9a-f]{64}$").match(QString::fromLatin1(item.sha256)).hasMatch())invalid("sha256",QStringLiteral("下载包缺少有效校验值。"));
        if(item.urls.isEmpty())invalid("no-allowed-url",QStringLiteral("下载清单中没有可用的官方地址。"));
        result.append(item);
    }
    if(xml.hasError() || result.isEmpty())invalid("xml",QStringLiteral("下载清单不完整。"));
    return result;
}
QList<ResourcePackage> parseResourcePackages(const QByteArray& data) {
    return readPackageLinks(data,nullptr);
}
static QString moduleVersion(const QByteArray& data,const QString& module) {
    const auto doc=QJsonDocument::fromJson(data);QJsonObject game;
    if(doc.isArray())for(auto value:doc.array()){const auto item=value.toObject();if(item.value("id")==module){game=item;break;}}
    else if(doc.isObject())game=doc.object().value(module).toObject();
    return game.value("version").toObject().value("win32").toString();
}
QString resourceVersion(const QByteArray& data) {
    const auto version=moduleVersion(data,"ygopro");
    if(!QRegularExpression("^1\\.036\\.2-[0-9]+$").match(version).hasMatch())fail(QStringLiteral("官方资源需要另一版本决斗核心，请先更新 Sidera；现有资源保持不变。"));
    return version;
}
static QString snapshotRoot(const QString& home,const QString& key,const QString& folder,const QStringList& requiredFiles) {
    rejectLinks(QDir(home).filePath("active.json"));
    QFile file(QDir(home).filePath("active.json"));if(!file.open(QIODevice::ReadOnly) || file.size()>16384)return {};
    const auto id=QJsonDocument::fromJson(file.readAll()).object().value(key).toString();
    if(!QRegularExpression("^[0-9a-f]{64}$").match(id).hasMatch())return {};
    const auto path=QDir(home).filePath(folder+"/"+id);rejectLinks(path);
    for(const auto& required:requiredFiles) {
        const auto file=path+"/"+required;rejectLinks(file);
        if(!QFileInfo(file).isFile())return {};
    }
    return path;
}
QString activeResourceRoot(const QString& home) {
    return snapshotRoot(home,"snapshot","versions",{"cards.cdb","script/utility.lua","strings.conf","lflist.conf"});
}
QString activeSuperPreRoot(const QString& home) {
    const auto root=snapshotRoot(home,"superPreSnapshot","super-pre",{"expansions/test-release.cdb",
        "expansions/test-update.cdb","expansions/test-strings.conf","manifest.sha256"});
    if(root.isEmpty())return {};
    const auto scripts=root+"/expansions/script";
    rejectLinks(scripts);
    // 超先行脚本随卡包更换，没有固定的入口文件。只检查第一份，避免启动时遍历。
    QDirIterator files(scripts,{"*.lua"},QDir::Files|QDir::NoSymLinks);
    return files.hasNext()?root:QString();
}
QString replayScriptRoot(const QString& home) {
    try {
        return snapshotRoot(home,"replaySnapshot","replay-scripts",{"expansions/script/procedure.lua",
            "expansions/script/c572850.lua","expansions/script/c94977269.lua"});
    } catch(const std::exception&) {return {};}
}
void validateResourceLocation(const QString& home) { rejectLinks(home); }
QString resourceHomeForRuntime(const QString& applicationDirectory) {
    QDir directory(applicationDirectory);
    const auto version=directory.dirName();
    if(QRegularExpression("^[0-9a-f]{32}$").match(version).hasMatch() && directory.cdUp() && directory.dirName()=="versions") {
        directory.cdUp();
        if(QFileInfo(directory.filePath("current.txt")).isFile())return directory.filePath("resources");
    }
    return QDir(applicationDirectory).filePath("resources");
}
ResourceUpdate::ResourceUpdate(QString home,bool verifyInstalled,QObject* parent):QThread(parent),home_(QDir(home).absolutePath()),verifyInstalled_(verifyInstalled){}
QByteArray ResourceUpdate::fetch(QNetworkAccessManager& network,const QUrl& url,qint64 limit,QIODevice* output,const QByteArray& body,std::function<void(qint64)> onBytes) {
    return request(network,url,limit,requestTrace,output,body,onBytes,alternate_);
}
QByteArray ResourceUpdate::metadata(QNetworkAccessManager& network,const QUrl& url,qint64 limit,
                                    const QString& label,const QUrl& mirror,QList<ResourcePackage>* packages) {
    // 优先标准 HTTPS，保留原端口供只读请求回退。
    QUrl fallback=mirror;
    if(fallback.isEmpty() && url.host()=="sapi.moecube.com" && url.port(443)==443) {
        fallback=url;
        fallback.setPort(444);
    }
    for(int attempt=0;attempt<2;++attempt) {
        checkCancelled();
        const auto endpoint=attempt && !fallback.isEmpty()?fallback:url;
        emit progress(!attempt?QStringLiteral("正在检查%1…").arg(label):
            QStringLiteral("正在重新获取%1…").arg(label),-1);
        try {
            const auto data=fetch(network,endpoint,limit);
            // HTTP 200 仍可能没有可用下载源，只读清单在解析通过后才算成功。
            if(packages)*packages=readPackageLinks(data,&requestTrace);
            return data;
        } catch(const std::exception& e) {
            checkCancelled();
            qWarning().noquote()<<"资源请求失败"<<endpoint.authority()+endpoint.path()<<e.what();
        }
    }
    fail(QStringLiteral("暂时无法获取%1，请稍后重试。").arg(label));return {};
}
QList<ResourcePackage> ResourceUpdate::incrementalPackages(QNetworkAccessManager& network,const QString& module,
        const QString& version,const QJsonArray& changed,const QString& label,qint64 limit) {
    const auto body=QJsonDocument(changed).toJson(QJsonDocument::Compact);
    const auto primary=QUrl(api("update",module,version));
    // 官方可能对每张卡图单独返回一个包。整包清单仍沿用原上限。
    const auto maxPackages=qMax<qsizetype>(100,changed.size());
    for(int attempt=0;attempt<3;++attempt) {
        checkCancelled();
        auto endpoint=primary;
        if(attempt==1)endpoint.setPort(444);
        if(attempt) {
            emit progress(QStringLiteral("正在重新获取%1下载信息…").arg(label),-1);
            // 先换端口，两个端口都失败后再给首选线路一次机会。
            for(int i=0;i<(attempt==1?3:10);++i) {
                QThread::msleep(100);
                checkCancelled();
            }
        }
        try {
            const auto data=fetch(network,endpoint,limit,nullptr,body);
            checkCancelled();
            return readPackageLinks(data,&requestTrace,maxPackages);
        } catch(const std::exception&) {
            checkCancelled();
        }
    }
    fail(QStringLiteral("暂时无法获取%1下载信息，请稍后重试。").arg(label));return {};
}

void ResourceUpdate::download(QNetworkAccessManager& network,const ResourcePackage& package,const QString& archive,
                              const QString& label,qint64 completed,qint64 total) {
    if(QFileInfo(archive).size()==package.size && digest(archive)==package.sha256)return;
    QStringList caches;
    for(const auto& entry:installations_)caches.append(QFileInfo(entry.root).absolutePath()+"/downloading");
    if(!library_.directory.isEmpty())caches.append(library_.directory+"/downloading");
    caches.removeDuplicates();
    for(const auto& cache:caches)
        if(copyVerified(cache+"/"+package.name,archive,package.sha256,package.size))return;
    // 按清单摘要区分断点，同一个包切换节点或重启后都可以复用。
    const auto partial=QFileInfo(archive).path()+"/"+QString::fromLatin1(package.sha256)+".part";
    rejectLinks(partial);
    QFile file(partial);
    if(!file.open(QIODevice::ReadWrite))fail(QStringLiteral("无法写入下载缓存。"));
    const auto reset=[&] {
        if(!file.resize(0) || !file.seek(0))fail(QStringLiteral("无法重置下载缓存。"));
    };
    const auto verified=[&] {
        if(file.size()!=package.size)return false;
        if(!file.flush())fail(QStringLiteral("无法保存下载包。"));
        return digest(partial)==package.sha256;
    };
    QElapsedTimer rateTimer;rateTimer.start();
    qint64 lastSize=file.size(),rate=0;
    const auto report=[&](qint64 n) {
        if(rateTimer.elapsed()>=1000) {
            rate=qMax<qint64>(0,n-lastSize)*1000/rateTimer.restart();
            lastSize=n;
        }
        const auto remaining=total-completed-n;
        QString speed;
        if(rate>0 && remaining>0) {
            const auto secs=(remaining+rate-1)/rate;
            speed=QStringLiteral("  ·  %1  ·  约剩 %2").arg(rate<1048576?
                QString::number(qMax<qint64>(1,rate/1024))+" KB/s":QString::number(rate/1048576.0,'f',1)+" MB/s",
                secs<60?QString::number(secs)+" 秒":QString::number((secs+59)/60)+" 分钟");
        }
        emit progress(QStringLiteral("正在下载%1  %2 / %3 MB").arg(label)
            .arg((completed+n)/1048576.0,0,'f',1).arg(total/1048576.0,0,'f',1)+speed,
            double(completed+n)/qMax<qint64>(1,total));
    };
    if(!verified()) {
        if(file.size()>=package.size)reset();
        emit waitingForPackage(label);
        auto sources=preferredResourceSources(network,package,file.size());
        QString error=QStringLiteral("资源包下载不完整。");
        bool valid=false,retriedClean=false;
        qint64 attempt=0;
        int stalled=0;
        while(!sources.isEmpty()) {
            checkCancelled();
            const auto source=sources.takeFirst();
            const auto offset=file.size();
            if(!file.seek(offset))fail(QStringLiteral("无法定位下载缓存。"));
            if(++attempt>1)emit waitingForPackage(label);
            if(offset && attempt==1)report(offset);
            bool retryable=true;
            try {
                alternate_=sources.value(0);
                fetch(network,source,package.size,&file,{},report);
                error=QStringLiteral("网络传输中断，请稍后重试。");
            } catch(const DownloadInterrupted& e) {
                error=QString::fromUtf8(e.what());
            } catch(const std::exception& e) {
                checkCancelled();
                if(file.error()!=QFileDevice::NoError)throw;
                // 不再使用返回非法区间、编码或重定向的来源。
                retryable=false;
                error=QString::fromUtf8(e.what());
            }
            checkCancelled();
            if(!file.flush())fail(QStringLiteral("无法保存下载包。"));
            const auto saved=file.size();
            stalled=saved>offset?0:stalled+1;
            if(!requestTrace.isEmpty() && requestTrace.last().startsWith("package ") && !requestTrace.last().contains(" attempt="))
                requestTrace.last()+=QStringLiteral(" attempt=%1 saved=%2 stalled=%3").arg(attempt).arg(saved).arg(stalled);
            if(saved<package.size) {
                // 只按已保存的新字节重置连续停滞次数。短响应可能没有 Qt 错误。
                if(retryable)sources.append(source);
                if(stalled>=maxStalledAttempts || sources.isEmpty())break;
                // 无进展时稍作退避，退出时不必等完整个间隔。
                for(int i=0;i<stalled*5;++i){checkCancelled();QThread::msleep(50);}
                continue;
            }
            if(verified()){valid=true;break;}
            reset();
            error=QStringLiteral("资源包 SHA-256 校验失败。");
            // 旧断点损坏时，最后一个节点也有一次从头下载的机会。
            if(offset && sources.isEmpty() && !retriedClean){retriedClean=true;sources.append(source);}
        }
        if(!valid)fail(error);
    }
    file.close();
    checkCancelled();
    rejectLinks(archive);
    if(QFileInfo::exists(archive) && !QFile::remove(archive))fail(QStringLiteral("无法替换失效的下载包。"));
    if(!file.rename(archive))fail(QStringLiteral("无法保存下载包。"));
}
void ResourceUpdate::install(QNetworkAccessManager& network,const QString& module,const QString& version,
                             const QByteArray& checksumBytes,const QString& previous,const QString& destination,
                             const QString& label,bool scriptsOnly) {
    if(previous==destination && !verifyInstalled_)return;
    emit progress(QStringLiteral("正在准备%1…").arg(label),-1);
    rejectLinks(destination);
    if(!QDir().mkpath(QFileInfo(destination).path()))fail(QStringLiteral("无法创建资源目录。"));
    const auto manifest=resourceFiles(checksumBytes,module!="ygopro",scriptsOnly);
    if(scriptsOnly && (!manifest.contains("expansions/script/procedure.lua") ||
        !manifest.contains("expansions/script/c572850.lua") || !manifest.contains("expansions/script/c94977269.lua")))
        fail(QStringLiteral("录像兼容脚本清单不完整。"));
    // 先复用上次完成但尚未激活的快照，再查 MyCard 记录和默认目录。
    const bool initial=previous.isEmpty() && !scriptsOnly;
    QList<MyCardInstallation> roots;
    if(initial && QFileInfo(destination).isDir()) {
        // 上次可能在安装超先行包前退出。完整快照校验通过后直接使用，避免重试时重复占盘。
        bool intact=true;
        for(auto it=manifest.cbegin();it!=manifest.cend();++it) {
            checkCancelled();
            const auto path=destination+"/"+it.key();rejectLinks(path);
            if(!QFileInfo(path).isFile() || digest(path)!=it.value()){intact=false;break;}
        }
        if(intact && QFileInfo(destination+"/manifest.sha256").isFile()) {
            rejectLinks(destination+"/manifest.sha256");
            if(digest(destination+"/manifest.sha256")==QFileInfo(destination).fileName().toLatin1())return;
        }
        roots.append({{},destination});
    }
    if(initial)roots.append(installations_);
    QTemporaryDir stage(home_+"/.staging-XXXXXX");if(!stage.isValid())fail(QStringLiteral("无法创建资源暂存目录。"));
    QSet<QString> changedNames;int checked=0;
    for(auto it=manifest.cbegin();it!=manifest.cend();++it){
        checkCancelled();
        const auto target=stage.path()+"/"+it.key();
        bool reused=false;
        if(!previous.isEmpty()) {
            const auto file=previous+"/"+it.key();rejectLinks(file);
            reused=QFileInfo::exists(file) && digest(file)==it.value();
        }
        for(const auto& root:roots) {
            if(copyVerified(root.resourcePath(it.key()),target,it.value())){reused=true;break;}
        }
        if(!reused)changedNames.insert(it.key());
        if(++checked%100==0)emit progress(QStringLiteral("正在核对资源 %1 / %2").arg(checked).arg(manifest.size()),double(checked)/manifest.size());
    }
    if(initial && !changedNames.isEmpty()) {
        for(const auto& entry:installations_) {
            if(entry.id!="mdpro3")continue;
            const bool expansion=module!="ygopro";
            const auto path=entry.root+(expansion?"/Expansions/ygopro-super-pre.ypk":"/Data/script.zip");
            reusePackedResources(path,expansion,stage.path(),manifest,changedNames,[&](int current,int count){
                emit progress(QStringLiteral("正在核对 MDPro3 资源 %1 / %2").arg(current).arg(count),double(current)/count);
            });
        }
    }
    QJsonArray changed;
    for(auto it=manifest.cbegin();it!=manifest.cend();++it)
        if(changedNames.contains(it.key()))changed.append(it.key());
    if(previous==destination && changed.isEmpty())return;
    QList<ResourcePackage> packages;
    if(!changed.isEmpty()) {
        const auto fullList=[&] {
            QList<ResourcePackage> list;
            metadata(network,QUrl(api("metalinks",module,version)),8*1024*1024,label+QStringLiteral("下载信息"),{},&list);
            return list;
        };
        const bool mixed=initial && changed.size()<manifest.size();
        QList<ResourcePackage> full;
        // MyCard 只命中部分文件时，增量包的名字与玩家已下载的整包不同。
        // 整包全部在本地才优先使用；缺包、损坏或整包清单不可用仍可请求增量。
        if(mixed && !QDir(home_+"/downloads").entryList({"*.tar.zst","*.part"},QDir::Files).isEmpty()) {
            try {
                full=fullList();
                const auto available=[&](const ResourcePackage& p) {
                    const auto cached=[&](const QString& name) {
                        const auto path=home_+"/downloads/"+name;
                        if(QFileInfo(path).size()!=p.size)return false;
                        rejectLinks(path);
                        return digest(path)==p.sha256;
                    };
                    return cached(p.name) || cached(QString::fromLatin1(p.sha256)+".part");
                };
                if(std::all_of(full.cbegin(),full.cend(),available))packages=full;
            } catch(const std::exception&) {
                // 缓存只是可选来源，不阻塞增量修复。
                checkCancelled();
            }
        }
        if(packages.isEmpty() && (!initial || mixed)) {
            try {
                packages=incrementalPackages(network,module,version,changed,label,8*1024*1024);
            } catch(const std::exception&) {
                checkCancelled();
                if(!initial)throw;
                // 仅首装在两条线路重试耗尽后回退，已有安装保留原快照。
            }
        }
        if(packages.isEmpty())packages=full.isEmpty()?fullList():full;
    }
    // 主动修复时，完整且未改变的快照在上面直接返回，不额外复制整份资源。
    if(!previous.isEmpty())for(auto it=manifest.cbegin();it!=manifest.cend();++it) {
        checkCancelled();
        if(changedNames.contains(it.key()))continue;
        const auto target=stage.path()+"/"+it.key();
        rejectLinks(previous+"/"+it.key());
        if(!QDir().mkpath(QFileInfo(target).path()) || !QFile::copy(previous+"/"+it.key(),target))
            fail(QStringLiteral("无法准备未变更资源。"));
    }
    qint64 total=0,completed=0;for(const auto& p:packages)total+=p.size;
    // 下载与解包逐包交替。只累计本轮需要解出的文件，不重复计算本地复用项或跨包重复项。
    QElapsedTimer lastReport;
    const auto reportExtraction=[&] {
        const auto done=changed.size()-changedNames.size();
        if(done>1 && done<changed.size() && lastReport.isValid() && lastReport.elapsed()<150)return;
        lastReport.start();
        emit progress(QStringLiteral("正在解包%1  %2 / %3").arg(label).arg(done).arg(changed.size()),
                      double(done)/changed.size());
    };
    for(const auto& package:packages){
        checkCancelled();const auto archive=home_+"/downloads/"+package.name;rejectLinks(archive);
        emit progress(QStringLiteral("正在检查%1压缩包…").arg(label),-1);
        download(network,package,archive,label,completed,total);
        completed+=package.size;
        lastReport.invalidate();
        reportExtraction();
        for(int attempt=1;;++attempt) {
            try {
                extractPackage(archive,stage.path(),manifest,changedNames,reportExtraction);
                break;
            } catch(const std::exception& e) {
                checkCancelled();
                const auto message=QString::fromUtf8(e.what());
                const bool open=message==QStringLiteral("无法读取资源包。");
                if(open && attempt<4){
                    for(int wait=0;wait<attempt*5;++wait){checkCancelled();QThread::msleep(100);}
                    continue;
                }
                const auto reason=open?"open":message.contains("校验")?"checksum":
                    message.contains("路径")?"path":message.contains("写入") || message.contains("保存")?"write":"archive";
                requestTrace.append(QStringLiteral("extract verified=1 reason=%1 attempt=%2 size=%3").arg(reason).arg(attempt).arg(package.size));
                while(requestTrace.size()>4)requestTrace.removeFirst();
                throw;
            }
        }
    }
    emit progress(QStringLiteral("正在校验资源完整性…"),-1);checked=0;
    for(auto it=manifest.cbegin();it!=manifest.cend();++it){checkCancelled();const auto file=stage.path()+"/"+it.key();rejectLinks(file);if(digest(file)!=it.value())fail(QStringLiteral("资源文件校验失败：")+it.key());if(++checked%100==0)emit progress(QStringLiteral("正在校验资源 %1 / %2").arg(checked).arg(manifest.size()),double(checked)/manifest.size());}
    if(module=="ygopro")validateDatabase(stage.path()+"/cards.cdb");
    else if(!scriptsOnly) {
        validateDatabase(stage.path()+"/expansions/test-release.cdb");
        validateDatabase(stage.path()+"/expansions/test-update.cdb");
    }
    checkCancelled();
    writeAtomic(stage.path()+"/manifest.sha256",checksumBytes);
    // 同版本修复保留损坏快照作排障证据。切换仅写一个原子指针，不移动正在使用的资源。
    if(QFileInfo::exists(destination)){
        const auto preserved=destination+".before-repair-"+QUuid::createUuid().toString(QUuid::WithoutBraces);
        if(!QDir().rename(destination,preserved))fail(QStringLiteral("无法保留旧资源快照。"));
        if(!QDir().rename(stage.path(),destination)){QDir().rename(preserved,destination);fail(QStringLiteral("无法安装资源快照。"));}
    }else if(!QDir().rename(stage.path(),destination))fail(QStringLiteral("无法安装资源快照。"));
    stage.setAutoRemove(false);
}
// 旧同调流程只需这一份官方文件。独立于正式和超先行切换，失败留待下次联网启动。
void ResourceUpdate::installReplayProcedure() {
    if(replayScripts::hasProcedure(home_))return;
    const auto destination=replayScripts::procedureFile(home_);
    rejectLinks(destination);
    const auto root=home_+"/replay-scripts/30.8";
    if(!QDir().mkpath(root))fail(QStringLiteral("无法创建录像兼容目录。"));
    const auto reuse=[&](const QString& source) {
        return QFileInfo(source).size()<=1024*1024 && copyVerified(source,destination,replayScripts::procedureHash);
    };
    const auto base=activeResourceRoot(home_),extra=activeSuperPreRoot(home_),legacy=replayScriptRoot(home_);
    if((!base.isEmpty() && reuse(base+"/script/procedure.lua"))
        || (!extra.isEmpty() && reuse(extra+"/"+replayScripts::procedurePath))
        || (!legacy.isEmpty() && reuse(legacy+"/"+replayScripts::procedurePath)))return;
    QNetworkAccessManager network;
    QTimer::singleShot(45000,&network,[this]{requestInterruption();});
    const auto label=QStringLiteral("录像兼容脚本");
    const auto data=metadata(network,QUrl(api("checksums","ygopro-super-pre","30.8")),4*1024*1024,label);
    const auto hashes=resourceFiles(data,true,true);
    const QString name=replayScripts::procedurePath;
    if(hashes.value(name)!=replayScripts::procedureHash)fail(QStringLiteral("旧版同调脚本清单不符。"));
    const auto packages=incrementalPackages(network,"ygopro-super-pre","30.8",QJsonArray{name},label,1024*1024);
    if(packages.size()!=1 || packages.first().size>20*1024*1024)fail(QStringLiteral("录像兼容包大小或数量异常。"));
    const auto& package=packages.first();
    const auto archive=root+"/"+package.name;
    rejectLinks(archive);
    if(!copyVerified(home_+"/downloads/"+package.name,archive,package.sha256,package.size))
        download(network,package,archive,label,0,package.size);
    QTemporaryDir stage(root+"/.staging-XXXXXX");
    if(!stage.isValid())fail(QStringLiteral("无法暂存录像兼容脚本。"));
    QSet<QString> remaining{name};
    extractPackage(archive,stage.path(),hashes,remaining);
    const auto source=stage.filePath(name);
    rejectLinks(destination);
    if(QFileInfo(source).size()>1024*1024 || !copyVerified(source,destination,replayScripts::procedureHash))
        fail(QStringLiteral("旧版同调脚本校验失败。"));
    QFile::remove(archive);
}
void ResourceUpdate::run() {
    deferredBaseCheck=false;prepared.reset();changes.clear();requestTrace.clear();succeeded=false;resultRoot.clear();error.clear();
    try {
        rejectLinks(home_);
        if(compatibilityOnly_) {
            installReplayProcedure();
            succeeded=true;
            return;
        }
        for(const auto& relative:{"downloads","versions","user/deck","user/replay","update.lock","active.json"})rejectLinks(home_+"/"+relative);
        if(!QDir().mkpath(home_+"/downloads") || !QDir().mkpath(home_+"/versions") || !QDir().mkpath(home_+"/user/deck") || !QDir().mkpath(home_+"/user/replay"))fail(QStringLiteral("软件资源目录不可写，请将软件放到可写目录。"));
        QLockFile lock(home_+"/update.lock");lock.setStaleLockTime(0);if(!lock.tryLock())fail(QStringLiteral("另一个 Sidera 正在更新资源，请稍后重试。"));
        QNetworkAccessManager network;
        const auto catalog=metadata(network,QUrl("https://cdntx.moecube.com/apps.json"),16*1024*1024,
                                    QStringLiteral("官方资源版本"),QUrl("https://cdncf.moecube.com/apps.json"));
        const auto version=resourceVersion(catalog);
        const auto superVersion=moduleVersion(catalog,"ygopro-super-pre");
        if(!QRegularExpression(R"(^[0-9]{1,6}(\.[0-9]{1,6}){1,3}$)").match(superVersion).hasMatch())
            fail(QStringLiteral("未能获取超先行资源版本。"));
        const auto checksums=[&](const QString& module,const QString& tag) {
            const QString label=module=="ygopro"?QStringLiteral("正式版资源清单"):
                tag==superVersion?QStringLiteral("超先行卡包清单"):QStringLiteral("录像兼容脚本清单");
            return metadata(network,QUrl(api("checksums",module,tag)),32*1024*1024,label);
        };
        const auto id=[](const QByteArray& bytes) {
            return QString::fromLatin1(QCryptographicHash::hash(bytes,QCryptographicHash::Sha256).toHex());
        };
        const auto previous=activeResourceRoot(home_),previousExtra=activeSuperPreRoot(home_);
        emit packState(2,0);
        const auto extra=checksums("ygopro-super-pre",superVersion);
        const auto extraRoot=home_+"/super-pre/"+id(extra);
        auto compat=replayScriptRoot(home_);
        // 从旧版补装超先行时，已验证的同版本正式版可先用，联网复核留到首页首帧后。
        const auto cachedBase=[&]() -> QByteArray {
            if(verifyInstalled_ || previous.isEmpty())return {};
            QFile state(home_+"/active.json"),manifest(previous+"/manifest.sha256");
            rejectLinks(manifest.fileName());
            if(!state.open(QIODevice::ReadOnly) || QJsonDocument::fromJson(state.read(16384)).object()["version"]!=version
                || !manifest.open(QIODevice::ReadOnly) || manifest.size()>32*1024*1024)return {};
            const auto bytes=manifest.readAll();
            return id(bytes)==QFileInfo(previous).fileName()?bytes:QByteArray();
        };
        emit packState(1,0);
        QByteArray base;
        if(previousExtra.isEmpty() && !checkOnly) {
            base=cachedBase();
            deferredBaseCheck=!base.isEmpty();
        }
        if(base.isEmpty()) {
            try {
                base=checksums("ygopro",version);
            } catch(const std::exception&) {
                checkCancelled();
                if(previousExtra==extraRoot && !compat.isEmpty())throw;
                base=cachedBase();
                if(base.isEmpty())throw;
                qWarning("正式版清单检查失败，复用同版资源");
            }
        }
        const auto destination=home_+"/versions/"+id(base);
        if(previous!=destination)changes.append(QStringLiteral("正式版资源  %1").arg(version));
        if(previousExtra!=extraRoot)changes.append(QStringLiteral("超先行卡包  %1").arg(superVersion));
        if(compat.isEmpty())changes.append(QStringLiteral("录像兼容脚本"));
        if(checkOnly || (changes.isEmpty() && !verifyInstalled_ && !prepareForUse_)) {
            resultRoot=previous;succeeded=true;return;
        }
        installations_.clear();
        if(previous.isEmpty() || previousExtra.isEmpty())installations_=library_.installations();
        install(network,"ygopro",version,base,previous,destination,QStringLiteral("正式版资源"));
        emit packState(2,1);
        install(network,"ygopro-super-pre",superVersion,extra,previousExtra,extraRoot,QStringLiteral("超先行卡包"));
        emit packState(0,2);
        // 30.10 起官方包移除了旧融合流程。仅保留已验证的 30.9 脚本供录像失败时重试。
        if(compat.isEmpty() || verifyInstalled_) {
            try {
                const auto legacy=checksums("ygopro-super-pre","30.9");
                const auto target=home_+"/replay-scripts/"+id(legacy);
                install(network,"ygopro-super-pre","30.9",legacy,compat,target,QStringLiteral("录像兼容脚本"),true);
                compat=target;
            } catch(const std::exception& e) {
                checkCancelled();
                qWarning("录像兼容脚本下载失败: %s",e.what());
            }
        }
        checkCancelled();
        if(prepareForUse_) {
            emit progress(QStringLiteral("正在载入新卡库…"),-1);
            auto next=std::make_unique<LoadedResources>();
            next->root=destination;
            next->superPre=extraRoot;
            next->replayScripts=compat;
            QString problem;
            if(!next->catalog.load(destination,&problem,extraRoot))fail(problem);
            prepared=std::move(next);
            checkCancelled();
        }
        QJsonObject state{{"snapshot",id(base)},{"version",version},{"source","MyCard/ygopro/win32/zh-CN/x64"},
                          {"superPreSnapshot",id(extra)},{"superPreVersion",superVersion}};
        if(!compat.isEmpty())state.insert("replaySnapshot",QFileInfo(compat).fileName());
        try {
            const auto history=replayScripts::preserve(home_,previous,previousExtra,base,extra);
            if(!history.isEmpty())state.insert("replayHistory",history);
        } catch(const std::exception&) {qWarning("无法保留此前的录像脚本，继续安装新资源");}
        checkCancelled();
        writeAtomic(home_+"/active.json",QJsonDocument(state).toJson());
        resultRoot=destination;succeeded=true;emit progress(QStringLiteral("资源更新完成"),1);
    }catch(const std::exception& e){prepared.reset();error=QString::fromUtf8(e.what());emit progress(error,-1);}
}
}
