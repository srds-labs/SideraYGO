#include "resource_update.h"
#include <QCoreApplication>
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
#include <stdexcept>
#include <memory>
#include <archive.h>
#include <archive_entry.h>

namespace sidera {
namespace {
void fail(const QString& text) { throw std::runtime_error(text.toUtf8().constData()); }
void checkCancelled() {
    if (QThread::currentThread()->isInterruptionRequested()) fail(QStringLiteral("下载已取消，可在下次启动时重试。"));
}
bool officialUrl(const QUrl& url) {
    const auto host = url.host().toLower();
    return url.scheme() == "https" && (host == "moecube.com" || host.endsWith(".moecube.com"))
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
void writeAtomic(const QString& path, const QByteArray& bytes) {
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly) || file.write(bytes) != bytes.size() || !file.commit()) fail(QStringLiteral("无法保存资源状态：") + path);
}
// 响应体大小、重定向域名、超时及用户取消均在下载期间检查，不能在读完整包后才限制。
QByteArray request(QNetworkAccessManager& network, QUrl url, qint64 limit,
                   QIODevice* output = nullptr, const QByteArray& body = {},
                   std::function<void(qint64)> onBytes = {}) {
    QElapsedTimer requestTime;requestTime.start();
    constexpr int metadataDeadlineMs=8000;
    for (int redirect=0; redirect<5; ++redirect) {
        checkCancelled();
        if(!output && requestTime.elapsed()>=metadataDeadlineMs)fail(QStringLiteral("检查资源服务器超时。"));
        if (!officialUrl(url)) fail(QStringLiteral("更新源返回了不受支持的下载地址。"));
        QNetworkRequest req(url);
        req.setRawHeader("User-Agent", "SideraYGO/0.1 (MyCard resource protocol)");
        req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
        req.setTransferTimeout(output?30000:metadataDeadlineMs);
        if(!body.isEmpty())req.setHeader(QNetworkRequest::ContentTypeHeader,"application/json");
        auto reply = body.isEmpty() ? network.get(req) : network.post(req,body);
        QEventLoop loop; QTimer cancel,deadline; cancel.setInterval(100);deadline.setSingleShot(true);
        QByteArray result; qint64 received=0; QString problem;
        const auto drain=[&] {
            if(reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt()!=200){reply->readAll();return;}
            const auto bytes=reply->readAll(); received+=bytes.size();
            if(received>limit){problem=QStringLiteral("下载超过清单声明的大小。");reply->abort();return;}
            if(output){if(output->write(bytes)!=bytes.size()){problem=QStringLiteral("磁盘写入失败。");reply->abort();return;}}
            else result+=bytes;
            if(onBytes)onBytes(received);
        };
        QObject::connect(reply,&QIODevice::readyRead,&loop,drain);
        QObject::connect(reply,&QNetworkReply::finished,&loop,&QEventLoop::quit);
        QObject::connect(&cancel,&QTimer::timeout,&loop,[&]{if(QThread::currentThread()->isInterruptionRequested())reply->abort();});
        QObject::connect(&deadline,&QTimer::timeout,&loop,[&]{problem=QStringLiteral("检查资源服务器超时。");reply->abort();});
        if(!output)deadline.start(qMax(1,metadataDeadlineMs-int(requestTime.elapsed())));
        cancel.start();loop.exec();drain();cancel.stop();deadline.stop();
        const auto status=reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const auto next=reply->attribute(QNetworkRequest::RedirectionTargetAttribute).toUrl();
        const auto netError=reply->error(); const auto errorText=reply->errorString(); delete reply;
        checkCancelled();
        if(!problem.isEmpty())fail(problem);
        if(status>=300 && status<400 && !next.isEmpty()){url=url.resolved(next);continue;}
        if(netError!=QNetworkReply::NoError || status!=200)fail(QStringLiteral("连接资源源失败（HTTP %1）：%2").arg(status).arg(errorText));
        return result;
    }
    fail(QStringLiteral("下载重定向次数过多。"));return {};
}
void extractPackage(const QString& archivePath,const QString& destination,const QMap<QString,QByteArray>& manifest,const QSet<QString>& wanted) {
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
    QElapsedTimer elapsed;elapsed.start();
    for(;;){
        checkCancelled();const int next=archive_read_next_header(reader.get(),&entry);if(next==ARCHIVE_EOF)break;
        if(next!=ARCHIVE_OK)fail(QStringLiteral("资源包目录损坏或编码无效。"));
        if(++count>100000 || elapsed.elapsed()>300000)fail(QStringLiteral("资源包条目过多或解包超时。"));
        const auto raw=archive_entry_pathname_utf8(entry);if(!raw)fail(QStringLiteral("资源包路径编码无效。"));
        const QByteArray utf8(raw);QString name=QString::fromUtf8(utf8);if(name.toUtf8()!=utf8)fail(QStringLiteral("资源包路径不是 UTF-8。"));
        while(name.startsWith("./"))name.remove(0,2);if(name.endsWith('/'))name.chop(1);
        const auto type=archive_entry_filetype(entry);
        if(archive_entry_hardlink(entry) || archive_entry_symlink(entry) || (type!=AE_IFREG && type!=AE_IFDIR))fail(QStringLiteral("资源包包含链接或特殊文件。"));
        if((name.isEmpty() || name==".") && type==AE_IFDIR)continue;
        if(!safeResourcePath(name) || seen.contains(name.toCaseFolded()))fail(QStringLiteral("资源包包含不安全或重复路径。"));seen.insert(name.toCaseFolded());
        const qint64 size=archive_entry_size(entry);total+=size;
        if(size<0 || size>512LL*1024*1024 || total>8LL*1024*1024*1024)fail(QStringLiteral("资源包展开大小超出限制。"));
        if(type==AE_IFDIR || !manifest.contains(name) || !wanted.contains(name)){
            if(archive_read_data_skip(reader.get())!=ARCHIVE_OK)fail(QStringLiteral("资源包数据不完整。"));continue;
        }
        // 路径验证后由 Qt 写文件，避免外部解包进程的系统代码页及路径处理差异。
        const auto target=QDir(destination).filePath(name);rejectLinks(target);
        if(!QDir().mkpath(QFileInfo(target).path()))fail(QStringLiteral("无法创建资源目录。"));
        QSaveFile file(target);if(!file.open(QIODevice::WriteOnly))fail(QStringLiteral("无法写入资源文件。"));
        QCryptographicHash hash(QCryptographicHash::Sha256);qint64 copied=0;char buffer[128*1024];
        for(;;){
            checkCancelled();const auto bytes=archive_read_data(reader.get(),buffer,sizeof(buffer));if(bytes==0)break;
            if(bytes<0 || copied+bytes>size || file.write(buffer,bytes)!=bytes)fail(QStringLiteral("资源解包或磁盘写入失败。"));
            copied+=bytes;hash.addData(QByteArrayView(buffer,bytes));
        }
        if(copied!=size || hash.result().toHex()!=manifest.value(name))fail(QStringLiteral("资源文件校验失败：")+name);
        if(!file.commit())fail(QStringLiteral("无法保存资源文件。"));
    }
}
QString api(const QString& kind,const QString& version) {
    return "https://sapi.moecube.com:444/release/update/"+kind+"/ygopro/"+version+"?platform=win32&locale=zh-CN&arch=x64";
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
QMap<QString,QByteArray> parseResourceChecksums(const QByteArray& data) {
    QMap<QString,QByteArray> result;QSet<QString> names;
    static const QRegularExpression hash("^[0-9a-f]{64}$");
    for(const auto& raw:data.split('\n')) {
        auto line=raw;if(line.endsWith('\r'))line.chop(1);if(line.isEmpty())continue;
        const auto sep=line.indexOf("  ");if(sep<0)fail(QStringLiteral("资源校验清单格式错误。"));
        auto path=QString::fromUtf8(line.mid(sep+2));const auto sum=line.left(sep);
        if(sum.isEmpty())continue;
        if(!safeResourcePath(path) || !hash.match(QString::fromLatin1(sum)).hasMatch())fail(QStringLiteral("资源清单含有无效路径或校验值。"));
        if(names.contains(path.toCaseFolded()))fail(QStringLiteral("资源清单含有重复路径。"));names.insert(path.toCaseFolded());
        if(managedResourcePath(path))result.insert(path,sum);
    }
    if(!result.contains("cards.cdb") || !result.contains("strings.conf") || !result.contains("lflist.conf") || !result.contains("script/utility.lua") || result.size()>100000)
        fail(QStringLiteral("资源清单缺少卡库或配套脚本。"));
    return result;
}
QList<ResourcePackage> parseResourcePackages(const QByteArray& data) {
    QXmlStreamReader xml(data);QList<ResourcePackage> result;QSet<QString> names;
    while(!xml.atEnd()) {
        xml.readNext();if(xml.isDTD() || xml.isEntityReference())fail(QStringLiteral("下载清单不允许实体声明。"));
        if(!xml.isStartElement() || xml.name()!=u"file")continue;
        ResourcePackage item;item.name=xml.attributes().value("name").toString();
        if(!safeResourcePath(item.name) || item.name.contains('/') || !item.name.endsWith(".tar.zst") || names.contains(item.name))fail(QStringLiteral("下载包名称无效。"));
        names.insert(item.name);
        while(xml.readNextStartElement()) {
            if(xml.name()==u"size")item.size=xml.readElementText().toLongLong();
            else if(xml.name()==u"hash"){const auto type=xml.attributes().value("type").toString();const auto val=xml.readElementText();if(type=="sha-256")item.sha256=val.toLatin1();}
            else if(xml.name()==u"url"){QUrl url(xml.readElementText());if(!officialUrl(url))fail(QStringLiteral("下载清单含有非官方地址。"));item.urls.append(url);}
            else xml.skipCurrentElement();
        }
        if(item.size<=0 || item.size>2LL*1024*1024*1024 || !QRegularExpression("^[0-9a-f]{64}$").match(QString::fromLatin1(item.sha256)).hasMatch() || item.urls.isEmpty())fail(QStringLiteral("下载包缺少大小、校验值或地址。"));
        result.append(item);
    }
    if(xml.hasError() || result.isEmpty() || result.size()>100)fail(QStringLiteral("下载清单不完整。"));return result;
}
QString resourceVersion(const QByteArray& data) {
    const auto doc=QJsonDocument::fromJson(data);QJsonObject game;
    if(doc.isArray())for(auto value:doc.array()){const auto item=value.toObject();if(item.value("id")=="ygopro"){game=item;break;}}
    else if(doc.isObject())game=doc.object().value("ygopro").toObject();
    const auto version=game.value("version").toObject().value("win32").toString();
    if(!QRegularExpression("^1\\.036\\.2-[0-9]+$").match(version).hasMatch())fail(QStringLiteral("官方资源需要另一版本决斗核心，请先更新 Sidera；现有资源保持不变。"));
    return version;
}
QString activeResourceRoot(const QString& home) {
    rejectLinks(QDir(home).filePath("active.json"));
    QFile file(QDir(home).filePath("active.json"));if(!file.open(QIODevice::ReadOnly) || file.size()>16384)return {};
    const auto id=QJsonDocument::fromJson(file.readAll()).object().value("snapshot").toString();
    if(!QRegularExpression("^[0-9a-f]{64}$").match(id).hasMatch())return {};
    const auto path=QDir(home).filePath("versions/"+id);rejectLinks(path);
    for(const auto& required:{"cards.cdb","script/utility.lua","strings.conf","lflist.conf"}) {
        const auto file=path+"/"+required;rejectLinks(file);
        if(!QFileInfo(file).isFile())return {};
    }
    return path;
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
    return request(network,url,limit,output,body,onBytes);
}
void ResourceUpdate::run() {
    succeeded=false;resultRoot.clear();error.clear();
    try {
        rejectLinks(home_);
        for(const auto& relative:{"downloads","versions","user/deck","user/replay","update.lock","active.json"})rejectLinks(home_+"/"+relative);
        if(!QDir().mkpath(home_+"/downloads") || !QDir().mkpath(home_+"/versions") || !QDir().mkpath(home_+"/user/deck") || !QDir().mkpath(home_+"/user/replay"))fail(QStringLiteral("软件资源目录不可写，请将软件放到可写目录。"));
        QLockFile lock(home_+"/update.lock");lock.setStaleLockTime(0);if(!lock.tryLock())fail(QStringLiteral("另一个 Sidera 正在更新资源，请稍后重试。"));
        QNetworkAccessManager network;
        emit progress(QStringLiteral("正在检查官方资源版本…"),-1);
        const auto version=resourceVersion(fetch(network,QUrl("https://cdntx.moecube.com/apps.json"),16*1024*1024));
        const auto checksumBytes=fetch(network,QUrl(api("checksums",version)),32*1024*1024);
        const auto id=QString::fromLatin1(QCryptographicHash::hash(checksumBytes,QCryptographicHash::Sha256).toHex());
        const auto previous=activeResourceRoot(home_),destination=home_+"/versions/"+id;
        emit versionCheckFinished();
        // 指针仅在完整校验成功后写入；清单未变时复用快照，不遍历或读取所有资源。
        if(previous==destination && !verifyInstalled_){resultRoot=previous;succeeded=true;emit progress(QStringLiteral("资源已是最新版本"),1);return;}
        const auto manifest=parseResourceChecksums(checksumBytes);
        // 仅新清单、缺少关键文件或主动修复时核对本地摘要。
        QJsonArray changed;QSet<QString> changedNames;int checked=0;
        for(auto it=manifest.cbegin();it!=manifest.cend();++it){
            checkCancelled();const auto file=previous+"/"+it.key();rejectLinks(file);
            if(previous.isEmpty() || !QFileInfo::exists(file) || digest(file)!=it.value()){changed.append(it.key());changedNames.insert(it.key());}
            if(++checked%100==0)emit progress(QStringLiteral("正在核对资源 %1 / %2").arg(checked).arg(manifest.size()),double(checked)/manifest.size());
        }
        if(previous==destination && changed.isEmpty()){resultRoot=previous;succeeded=true;emit progress(QStringLiteral("资源已是最新版本"),1);return;}
        // 完整初始化与增量修复都使用官方返回的同一份包清单及摘要。
        QList<ResourcePackage> packages;
        if(!changed.isEmpty())packages=parseResourcePackages(fetch(network,QUrl(api(previous.isEmpty()?"metalinks":"update",version)),8*1024*1024,nullptr,previous.isEmpty()?QByteArray():QJsonDocument(changed).toJson(QJsonDocument::Compact)));
        QTemporaryDir stage(home_+"/.staging-XXXXXX");if(!stage.isValid())fail(QStringLiteral("无法创建资源暂存目录。"));
        for(auto it=manifest.cbegin();it!=manifest.cend();++it){
            if(changedNames.contains(it.key()))continue;checkCancelled();const auto target=stage.path()+"/"+it.key();
            if(!QDir().mkpath(QFileInfo(target).path()) || !QFile::copy(previous+"/"+it.key(),target))fail(QStringLiteral("无法准备未变更资源。"));
        }
        qint64 total=0,completed=0;for(const auto& p:packages)total+=p.size;
        for(const auto& package:packages){
            checkCancelled();const auto archive=home_+"/downloads/"+package.name;rejectLinks(archive);
            bool valid=QFileInfo(archive).size()==package.size && QFileInfo::exists(archive) && digest(archive)==package.sha256;
            if(!valid){
                QString lastError;
                for(const auto& url:package.urls){
                    try {
                        QSaveFile output(archive);if(!output.open(QIODevice::WriteOnly))fail(QStringLiteral("无法写入下载缓存。"));
                        fetch(network,url,package.size,&output,{},[&](qint64 n){emit progress(QStringLiteral("正在下载资源 %1 / %2 MB").arg((completed+n)/1048576).arg(total/1048576),double(completed+n)/qMax<qint64>(1,total));});
                        if(output.size()!=package.size)fail(QStringLiteral("资源包下载不完整。"));
                        if(!output.commit())fail(QStringLiteral("无法保存下载包。"));
                        if(digest(archive)!=package.sha256)fail(QStringLiteral("资源包 SHA-256 校验失败。"));
                        valid=true;break;
                    }catch(const std::exception& e){lastError=QString::fromUtf8(e.what());checkCancelled();}
                }
                if(!valid)fail(lastError);
            }
            completed+=package.size;emit progress(QStringLiteral("正在验证并解包资源…"),-1);
            extractPackage(archive,stage.path(),manifest,changedNames);
        }
        emit progress(QStringLiteral("正在校验资源完整性…"),-1);checked=0;
        for(auto it=manifest.cbegin();it!=manifest.cend();++it){const auto file=stage.path()+"/"+it.key();rejectLinks(file);if(digest(file)!=it.value())fail(QStringLiteral("资源文件校验失败：")+it.key());if(++checked%100==0)emit progress(QStringLiteral("正在校验资源 %1 / %2").arg(checked).arg(manifest.size()),double(checked)/manifest.size());}
        validateDatabase(stage.path()+"/cards.cdb");checkCancelled();
        writeAtomic(stage.path()+"/manifest.sha256",checksumBytes);
        // 同版本修复保留损坏快照作排障证据。切换仅写一个原子指针，不移动正在使用的资源。
        if(QFileInfo::exists(destination)){
            const auto preserved=destination+".before-repair-"+QUuid::createUuid().toString(QUuid::WithoutBraces);
            if(!QDir().rename(destination,preserved))fail(QStringLiteral("无法保留旧资源快照。"));
            if(!QDir().rename(stage.path(),destination)){QDir().rename(preserved,destination);fail(QStringLiteral("无法安装资源快照。"));}
        }else if(!QDir().rename(stage.path(),destination))fail(QStringLiteral("无法安装资源快照。"));
        stage.setAutoRemove(false);
        writeAtomic(home_+"/active.json",QJsonDocument(QJsonObject{{"snapshot",id},{"version",version},{"source","MyCard/ygopro/win32/zh-CN/x64"}}).toJson());
        resultRoot=destination;succeeded=true;emit progress(QStringLiteral("资源更新完成"),1);
    }catch(const std::exception& e){error=QString::fromUtf8(e.what());emit progress(error,-1);}
}
}
