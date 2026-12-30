#include "resource_update.h"
#include "mycard_library_fixture.h"
#include "replay_scripts.h"
#include "client_controller.h"
#include <QTest>
#include <QTemporaryDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonArray>
#include <QJsonObject>
#include <QSettings>
#include <QSignalSpy>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QCryptographicHash>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QTimer>
#include <QElapsedTimer>
#include <stdexcept>
#include <archive.h>
#include <archive_entry.h>

class TrickleReply : public QNetworkReply {
    QByteArray pending_;
    QTimer pulse_;
public:
    explicit TrickleReply(const QNetworkRequest& request,QObject* parent,int status=200):QNetworkReply(parent) {
        setRequest(request);setUrl(request.url());setAttribute(QNetworkRequest::HttpStatusCodeAttribute,status);open(QIODevice::ReadOnly);
        if(status==201) {
            QTimer::singleShot(0,this,[this]{pending_="metalink";emit readyRead();setFinished(true);emit finished();});
            return;
        }
        connect(&pulse_,&QTimer::timeout,this,[this]{pending_+="x";emit readyRead();});pulse_.start(10);
    }
    void abort() override {if(isFinished())return;pulse_.stop();setError(OperationCanceledError,"fixture aborted");setFinished(true);emit finished();}
    qint64 bytesAvailable() const override {return pending_.size()+QNetworkReply::bytesAvailable();}
protected:
    qint64 readData(char* data,qint64 maximum) override {
        const auto size=qMin(maximum,qint64(pending_.size()));if(!size)return isFinished()?-1:0;
        std::memcpy(data,pending_.constData(),size);pending_.remove(0,size);return size;
    }
};
class TrickleNetwork : public QNetworkAccessManager {
public:
    int status=200;
protected:
    QNetworkReply* createRequest(Operation,const QNetworkRequest& request,QIODevice*) override {
        auto* reply=new TrickleReply(request,this,status);
        QTimer::singleShot(10000,reply,&QNetworkReply::abort);return reply;
    }
};
class RequestProbe : public sidera::ResourceUpdate {
public:
    using ResourceUpdate::ResourceUpdate;
    using ResourceUpdate::fetch;
    using ResourceUpdate::alternate_;
};

class RangeReply final : public QNetworkReply {
    QByteArray data_;
public:
    RangeReply(const QNetworkRequest& request, QObject* parent, int status, QByteArray range,
               QByteArray data, int delay, bool interrupted=false) : QNetworkReply(parent) {
        setRequest(request);setUrl(request.url());
        setAttribute(QNetworkRequest::HttpStatusCodeAttribute,status);
        if(!range.isEmpty())setRawHeader("Content-Range",range);
        open(QIODevice::ReadOnly);
        QTimer::singleShot(delay,this,[this,data,interrupted] {
            if(isFinished())return;
            data_=data;emit readyRead();
            if(interrupted)abort();
            if(!isFinished()){setFinished(true);emit finished();}
        });
    }
    void abort() override {
        if(isFinished())return;
        setError(OperationCanceledError,"cancelled");setFinished(true);emit finished();
    }
    qint64 bytesAvailable() const override {return data_.size()+QNetworkReply::bytesAvailable();}
protected:
    qint64 readData(char* target,qint64 max) override {
        const auto count=qMin(max,qint64(data_.size()));
        if(!count)return isFinished()?-1:0;
        std::memcpy(target,data_.constData(),count);data_.remove(0,count);return count;
    }
};

class SlowNetwork final : public QNetworkAccessManager {
protected:
    QNetworkReply* createRequest(Operation,const QNetworkRequest& request,QIODevice*) override {
        if(request.url().host()=="cdncf.moecube.com") {
            auto* reply=new TrickleReply(request,this);
            QTimer::singleShot(11000,reply,&QNetworkReply::abort);
            return reply;
        }
        const auto range=request.rawHeader("Range").mid(6);
        return new RangeReply(request,this,206,"bytes "+range+"/2097152",QByteArray(128*1024,'x'),10);
    }
};

class RangeNetwork final : public QNetworkAccessManager {
public:
    int status=206;
    QByteArray responseRange="bytes 3-5/6",payload="def";
    QList<QByteArray> requested;
    QList<int> transferLimits;
    QString fastHost;
    bool interrupted=false;
protected:
    QNetworkReply* createRequest(Operation,const QNetworkRequest& request,QIODevice*) override {
        requested.append(request.rawHeader("Range"));
        transferLimits.append(request.transferTimeout());
        if(status==416 && requested.last().isEmpty())
            return new RangeReply(request,this,200,{},payload,1);
        const int delay=fastHost.isEmpty() || request.url().host()==fastHost?1:100;
        return new RangeReply(request,this,status,responseRange,payload,delay,interrupted);
    }
};

class FixtureUpdate:public sidera::ResourceUpdate {
public:
    using ResourceUpdate::ResourceUpdate;
    QByteArray checksums,extraChecksums,archive,metalink,lastChanges;
    QByteArray firstDelta;
    bool deltaUnavailable=false,cancelDelta=false;
    int deltaFailures=0;
    QList<int> deltaPorts,extraDeltaPorts;
    QList<QByteArray> deltaBodies;
    QByteArray deltaLinks;
    bool invalidFirstDelta=false;
    QMap<QString,QByteArray> splitArchives;
    bool baseUnavailable=false,primaryUnavailable=false;
    QStringList catalogHosts;
    bool primaryApiDown=false,primaryPackageDown=false;
    QByteArray primaryLinks;
    bool disconnect=false;
    QList<int> chunks;
    bool ignoreRange=false,shortSuccess=false;
    QList<qint64> offsets;
    QList<int> basePorts,linkPorts;
    QStringList packageHosts;
    int extraFailures=0,baseChecks=0,extraChecks=0;
    bool offline=false,corrupt=false,cancelOnDownload=false,diskFull=false;
    int downloads=0,extraRequests=0;
    ~FixtureUpdate(){requestInterruption();wait();}
protected:
    QByteArray fetch(QNetworkAccessManager&,const QUrl& url,qint64 limit,QIODevice* output,const QByteArray& body,std::function<void(qint64)>) override {
        if(url.path().endsWith("apps.json")) {
            catalogHosts.append(url.host());
            if(primaryUnavailable && url.host()=="cdntx.moecube.com")throw std::runtime_error("catalog timeout");
        }
        if(url.path().contains("checksums/ygopro/")) {
            ++baseChecks;
            basePorts.append(url.port(443));
            if(primaryApiDown && url.port(443)==443)throw std::runtime_error("blocked port");
            if(baseUnavailable)throw std::runtime_error("base timeout");
        }
        if(url.path().contains("/update/update/ygopro/")) {
            firstDelta=body;
            deltaPorts.append(url.port(443));
            deltaBodies.append(body);
            if(cancelDelta)requestInterruption();
            if(deltaUnavailable || deltaPorts.size()<=deltaFailures || cancelDelta)throw std::runtime_error("no delta endpoint");
            if(invalidFirstDelta && deltaPorts.size()==1)return "<metalink/>";
            if(!deltaLinks.isEmpty())return deltaLinks;
        }
        if(url.path().contains("/update/update/ygopro-super-pre/"))extraDeltaPorts.append(url.port(443));
        if(url.path().contains("metalinks/ygopro/")) {
            linkPorts.append(url.port(443));
            if(primaryApiDown && url.port(443)==443)throw std::runtime_error("blocked port");
            if(url.port(443)==443 && !primaryLinks.isEmpty())return primaryLinks;
        }
        if(output){
            packageHosts.append(url.host());
            if(primaryPackageDown && url.host()=="cdncf.moecube.com")throw std::runtime_error("unavailable CDN");
        }
        if(url.path().contains("checksums/ygopro-super-pre/30.10") && ++extraChecks<=extraFailures)
            throw std::runtime_error("extra timeout");
        if(offline)throw std::runtime_error("fixture offline");
        QByteArray bytes;
        if(url.path().endsWith("apps.json"))bytes=R"([{"id":"ygopro","version":{"win32":"1.036.2-20"}},{"id":"ygopro-super-pre","version":{"win32":"30.10"}}])";
        else if(url.path().contains("checksums"))bytes=url.path().contains("ygopro-super-pre")?extraChecksums:checksums;
        else if(url.path().contains("ygopro-super-pre")){bytes=metalink;++extraRequests;}
        else if(url.path().contains("metalinks") || url.path().contains("/update/update/")){bytes=metalink;lastChanges=body;}
        else {bytes=splitArchives.value(url.fileName(),archive);++downloads;if(corrupt)bytes[0]=char(bytes[0]^1);if(cancelOnDownload)requestInterruption();}
        if(bytes.size()>limit)throw std::runtime_error("fixture response exceeds limit");
        if(output && diskFull)throw std::runtime_error("fixture disk full");
        if(output){
            offsets.append(output->pos());
            if(!chunks.isEmpty()){
                RangeNetwork net;
                const auto offset=ignoreRange?0:output->pos();
                net.status=offset?206:200;
                net.responseRange=offset?"bytes "+QByteArray::number(offset)+"-"+QByteArray::number(limit-1)+"/"+QByteArray::number(limit):QByteArray();
                net.payload=bytes.mid(offset,chunks.takeFirst());
                net.interrupted=!shortSuccess;
                return ResourceUpdate::fetch(net,url,limit,output);
            }
            bytes.remove(0,output->pos());
            const bool drop=disconnect && offsets.size()==1;
            if(drop)bytes.truncate(bytes.size()/2);
            if(output->write(bytes)!=bytes.size())throw std::runtime_error("fixture write failed");
            if(drop)throw std::runtime_error("fixture disconnected");
            return {};
        }
        return bytes;
    }
};

class ResourceTest:public QObject {
    Q_OBJECT
    QByteArray manifest() {
        QByteArray result;
        for(const auto& path:{"cards.cdb","strings.conf","lflist.conf","script/utility.lua","pics/123.jpg","deck/private.ydk","replay/private.yrp","ygopro.exe","system.conf"})result+=QByteArray(64,'a')+"  "+path+"\n";
        return result;
    }
    void prepareFixture(FixtureUpdate& update,const QString& base,int revision=1,const QString& unsafeEntry={},bool link=false) {
        const auto source=base+"/source";QDir().mkpath(source+"/script");QDir().mkpath(source+"/pics");QDir().mkpath(source+"/pack");
        const auto database=source+"/cards.cdb";QFile::remove(database);
        {
            auto db=QSqlDatabase::addDatabase("QSQLITE","fixture");db.setDatabaseName(database);QVERIFY(db.open());QSqlQuery query(db);
            QVERIFY(query.exec("CREATE TABLE datas(id INTEGER PRIMARY KEY,type INTEGER,atk INTEGER,def INTEGER,level INTEGER,race INTEGER,attribute INTEGER)"));
            QVERIFY(query.exec("CREATE TABLE texts(id INTEGER PRIMARY KEY,name TEXT,desc TEXT)"));
            QVERIFY(query.exec("INSERT INTO datas VALUES(1,17,500,300,4,1,1)"));
            QVERIFY(query.exec(QString("INSERT INTO texts VALUES(1,'card-%1','text')").arg(revision)));
            db.close();
        }
        QSqlDatabase::removeDatabase("fixture");
        for(const auto& name:{"strings.conf","lflist.conf","script/utility.lua","pics/123.jpg","pack/中文卡包.ydk"}){
            QFile file(source+"/"+name);QVERIFY(file.open(QIODevice::WriteOnly));file.write(QByteArray(name)+QByteArray::number(revision));
        }
        update.checksums.clear();QStringList files{"cards.cdb","strings.conf","lflist.conf","script/utility.lua","pics/123.jpg","pack/中文卡包.ydk"};
        for(const auto& name:files){QFile file(source+"/"+name);QVERIFY(file.open(QIODevice::ReadOnly));update.checksums+=QCryptographicHash::hash(file.readAll(),QCryptographicHash::Sha256).toHex()+"  "+name.toUtf8()+"\n";}
        update.extraChecksums.clear();
        for(const QString& path:QStringList{"test-release.cdb","test-update.cdb","test-strings.conf","script/c572850.lua",
                                           "script/c94977269.lua","script/procedure.lua","pics/234.jpg","loader.exe"}) {
            const auto name="expansions/"+path;
            QDir().mkpath(QFileInfo(source+"/"+name).path());
            QFile::remove(source+"/"+name);
            QVERIFY(QFile::copy(path.endsWith(".cdb")?database:source+"/strings.conf",source+"/"+name));
            QFile file(source+"/"+name);QVERIFY(file.open(QIODevice::ReadOnly));
            update.extraChecksums+=QCryptographicHash::hash(file.readAll(),QCryptographicHash::Sha256).toHex()+"  "+name.toUtf8()+"\n";
            files.append(name);
        }
        const auto archivePath=base+"/fixture.tar.zst";
        auto writer=archive_write_new();QCOMPARE(archive_write_set_format_pax_restricted(writer),ARCHIVE_OK);QCOMPARE(archive_write_add_filter_zstd(writer),ARCHIVE_OK);
        QCOMPARE(archive_write_open_filename_w(writer,archivePath.toStdWString().c_str()),ARCHIVE_OK);
        for(const auto& name:files){
            QFile input(source+"/"+name);QVERIFY(input.open(QIODevice::ReadOnly));const auto data=input.readAll();
            auto entry=archive_entry_new();archive_entry_set_pathname_utf8(entry,name.toUtf8().constData());archive_entry_set_filetype(entry,AE_IFREG);archive_entry_set_perm(entry,0644);archive_entry_set_size(entry,data.size());
            QCOMPARE(archive_write_header(writer,entry),ARCHIVE_OK);QCOMPARE(archive_write_data(writer,data.constData(),data.size()),data.size());archive_entry_free(entry);
        }
        if(!unsafeEntry.isEmpty()){
            auto entry=archive_entry_new();archive_entry_set_pathname_utf8(entry,unsafeEntry.toUtf8().constData());archive_entry_set_filetype(entry,link?AE_IFLNK:AE_IFREG);archive_entry_set_perm(entry,0644);archive_entry_set_size(entry,0);
            if(link)archive_entry_set_symlink(entry,"../../outside");QCOMPARE(archive_write_header(writer,entry),ARCHIVE_OK);archive_entry_free(entry);
        }
        QCOMPARE(archive_write_close(writer),ARCHIVE_OK);QCOMPARE(archive_write_free(writer),ARCHIVE_OK);
        QFile file(archivePath);QVERIFY(file.open(QIODevice::ReadOnly));update.archive=file.readAll();
        const auto hash=QCryptographicHash::hash(update.archive,QCryptographicHash::Sha256).toHex();
        update.metalink="<metalink><file name=\""+hash+".tar.zst\"><size>"+QByteArray::number(update.archive.size())+"</size><hash type=\"sha-256\">"+hash+"</hash><url>https://cdncf.moecube.com/fixture.tar.zst</url></file></metalink>";
    }
    void execute(FixtureUpdate& update) {QSignalSpy finished(&update,&QThread::finished);update.start();QVERIFY(finished.wait(30000));update.wait();}
private slots:
    void extractionReportsVerifiedFiles() {
        QTemporaryDir t;FixtureUpdate u(t.path()+"/home");prepareFixture(u,t.path());
        // 两个压缩包都包含同一批文件，已有的文件不应覆盖或重复计数。
        auto duplicate=u.metalink;
        duplicate.replace(".tar.zst","-second.tar.zst");
        u.primaryLinks=u.metalink+duplicate;
        u.primaryLinks.replace("</metalink><metalink>","");
        QSignalSpy events(&u,&sidera::ResourceUpdate::progress);
        execute(u);QVERIFY2(u.succeeded,qPrintable(u.error));
        QCOMPARE(u.downloads,2);
        double last=-1;bool partial=false;
        for(const auto& event:events) {
            const auto text=event[0].toString();
            if(!text.startsWith("正在解包正式版资源"))continue;
            const double fraction=event[1].toDouble();
            QVERIFY2(fraction>=0 && fraction>=last && fraction<=1,qPrintable(text));
            const auto done=qRound(fraction*6);
            QCOMPARE(text,QStringLiteral("正在解包正式版资源  %1 / 6").arg(done));
            QCOMPARE(fraction,done/6.0);
            if(fraction>0 && fraction<1)partial=true;
            last=fraction;
        }
        QVERIFY(partial);QCOMPARE(last,1.0);
    }
    void cancellingExtractionKeepsCacheForRetry() {
        QTemporaryDir t;FixtureUpdate u(t.path()+"/home");prepareFixture(u,t.path());
        const auto cancel=connect(&u,&sidera::ResourceUpdate::progress,this,[&](const QString& text,double fraction) {
            if(text.startsWith("正在解包正式版资源") && fraction>0 && fraction<1)u.requestInterruption();
        },Qt::DirectConnection);
        execute(u);disconnect(cancel);
        QVERIFY(!u.succeeded);QVERIFY(sidera::activeResourceRoot(u.home()).isEmpty());
        QVERIFY(QDir(u.home()).entryList({".staging-*"},QDir::Dirs|QDir::Hidden).isEmpty());
        const auto count=u.downloads;
        execute(u);QVERIFY2(u.succeeded,qPrintable(u.error));QCOMPARE(u.downloads,count);
    }
    void recordedInstallationsAndFallback() {
        QTemporaryDir t;QVERIFY(t.isValid());
        const auto lib=sidera::MyCardLibrary::fromAppData(t.path());
        const auto custom=t.filePath("游戏 目录"),fallback=lib.directory+"/ygopro";
        QVERIFY(QDir().mkpath(custom));QVERIFY(QDir().mkpath(fallback));
        QCOMPARE(lib.installations().size(),1);
        QVERIFY(!QFile::exists(lib.database));
        createMyCardRecords(lib,{{"ygopro",custom},{"ygopro2",QString()},{"mdpro3",t.filePath("gone")},{"other",t.path()}});
        const auto entries=lib.installations();
        QCOMPARE(entries.size(),2);QCOMPARE(entries.first().root,custom);QCOMPARE(entries.last().root,fallback);
        QVERIFY(QDir().rename(custom,t.filePath("moved")));
        QCOMPARE(lib.installations().size(),1);
        QFile broken(lib.database);QVERIFY(broken.open(QIODevice::WriteOnly));broken.write("invalid");broken.close();
        QCOMPARE(lib.installations().first().root,fallback);
        QVERIFY(sidera::MyCardLibrary::fromAppData({}).installations().isEmpty());
    }
    void firstInstallFromOtherClients() {
        QTemporaryDir t;QVERIFY(t.isValid());
        FixtureUpdate u(t.filePath("home"));prepareFixture(u,t.path());
        const auto lib=sidera::MyCardLibrary::fromAppData(t.path());
        const auto two=t.filePath("other"),three=t.filePath("unity"),base=lib.directory+"/ygopro";
        createMyCardRecords(lib,{{"ygopro","relative"},{"ygopro2",two},{"mdpro3",three}});
        const auto put=[&](const QString& from,const QString& to){
            QVERIFY(QDir().mkpath(QFileInfo(to).path()));
            QVERIFY(QFile::copy(t.filePath("source/"+from),to));
        };
        put("cards.cdb",two+"/cdb/cards.cdb");put("strings.conf",two+"/config/strings.conf");
        put("strings.conf",two+"/config/lflist.conf"); // 不匹配的副本应继续查找
        put("lflist.conf",three+"/Data/lflist.conf");put("pics/123.jpg",two+"/picture/card/123.jpg");
        put("pack/中文卡包.ydk",base+"/pack/中文卡包.ydk");
        auto pack=[&](const QString& path,const QStringList& names,bool expansion){
            QVERIFY(QDir().mkpath(QFileInfo(path).path()));
            auto writer=archive_write_new();QCOMPARE(archive_write_set_format_zip(writer),ARCHIVE_OK);
            QCOMPARE(archive_write_set_options(writer,"zip:compression=store"),ARCHIVE_OK);
            QCOMPARE(archive_write_open_filename_w(writer,path.toStdWString().c_str()),ARCHIVE_OK);
            for(const auto& name:names) {
                QFile input(t.filePath((expansion?"source/expansions/":"source/")+name));
                QVERIFY(input.open(QIODevice::ReadOnly));const auto data=input.readAll();
                auto entry=archive_entry_new();archive_entry_set_pathname_utf8(entry,name.toUtf8().constData());
                archive_entry_set_filetype(entry,AE_IFREG);archive_entry_set_perm(entry,0644);archive_entry_set_size(entry,data.size());
                QCOMPARE(archive_write_header(writer,entry),ARCHIVE_OK);
                QCOMPARE(archive_write_data(writer,data.constData(),data.size()),data.size());archive_entry_free(entry);
            }
            QCOMPARE(archive_write_close(writer),ARCHIVE_OK);archive_write_free(writer);
            // 实际 MDPro3 包的「解压所需版本」写作 0x030a 或 0x0314，Qt 默认只列出文件却读不到内容。
            QFile file(path);QVERIFY(file.open(QIODevice::ReadWrite));
            auto bytes=file.readAll();
            for(const auto& signature:{QByteArray("PK\x03\x04"),QByteArray("PK\x01\x02")}) {
                qsizetype pos=0;int count=0;
                while((pos=bytes.indexOf(signature,pos))>=0) {
                    pos+=signature[2]==3?4:6;
                    bytes[pos]=expansion?0x14:0x0a;bytes[pos+1]=3;++count;
                }
                QCOMPARE(count,names.size());
            }
            QVERIFY(file.seek(0));QCOMPARE(file.write(bytes),bytes.size());
        };
        pack(three+"/Data/script.zip",{"script/utility.lua"},false);
        pack(three+"/Expansions/ygopro-super-pre.ypk",{"test-release.cdb","test-update.cdb","test-strings.conf",
            "script/c572850.lua","script/c94977269.lua","script/procedure.lua","pics/234.jpg","loader.exe"},true);
        u.setLocalLibrary(lib);execute(u);QVERIFY2(u.succeeded,qPrintable(u.error));
        QVERIFY(u.firstDelta.isEmpty());QVERIFY(u.linkPorts.isEmpty());QCOMPARE(u.extraRequests,1);
        QVERIFY(!QFileInfo::exists(sidera::activeSuperPreRoot(u.home())+"/expansions/loader.exe"));
    }
    void customLibraryCacheAndInvalidScriptPack() {
        QTemporaryDir t;QVERIFY(t.isValid());
        FixtureUpdate u(t.filePath("home"));prepareFixture(u,t.path());
        const auto lib=sidera::MyCardLibrary::fromAppData(t.path());
        const auto root=t.filePath("自选游戏库/mdpro3");
        createMyCardRecords(lib,{{"mdpro3",root}});
        QVERIFY(QDir().mkpath(root+"/Data"));
        QVERIFY(QDir().mkpath(root+"/Picture/Art"));
        QVERIFY(QFile::copy(t.filePath("source/pics/123.jpg"),root+"/Picture/Art/123.jpg"));
        QFile broken(root+"/Data/script.zip");QVERIFY(broken.open(QIODevice::WriteOnly));
        broken.write("not an archive");broken.close();
        const auto cache=t.filePath("自选游戏库/downloading");
        QVERIFY(QDir().mkpath(cache));
        const auto package=sidera::parseResourcePackages(u.metalink).first();
        QVERIFY(QFile::copy(t.filePath("fixture.tar.zst"),cache+"/"+package.name));
        u.setLocalLibrary(lib);execute(u);QVERIFY2(u.succeeded,qPrintable(u.error));
        QCOMPARE(u.downloads,0);
        QVERIFY(u.firstDelta.contains("script/utility.lua"));QVERIFY(!u.firstDelta.contains("pics/123.jpg"));
        QVERIFY(QFileInfo::exists(cache+"/"+package.name));
        QVERIFY(QFileInfo::exists(u.resultRoot+"/script/utility.lua"));
    }
    void firstInstallReusesOnlyVerifiedLocalFiles() {
        QTemporaryDir t;QVERIFY(t.isValid());
        FixtureUpdate u(t.path()+"/home");prepareFixture(u,t.path());
        QVERIFY(QDir().rename(t.path()+"/source",t.path()+"/ygopro"));
        u.setLocalLibrary({t.path(),{}});
        execute(u);QVERIFY2(u.succeeded,qPrintable(u.error));
        QCOMPARE(u.basePorts.size(),1);
        QCOMPARE(u.linkPorts.size(),0);
        QCOMPARE(u.extraRequests,1); // 旧版录像脚本仍取指定版本
        QVERIFY(!QFileInfo::exists(sidera::activeSuperPreRoot(u.home())+"/expansions/loader.exe"));
        QVERIFY(QFileInfo::exists(t.path()+"/ygopro/expansions/loader.exe"));
    }
    void localMismatchFallsBackWithoutModifyingSource() {
        QTemporaryDir t;QVERIFY(t.isValid());
        FixtureUpdate u(t.path()+"/home");prepareFixture(u,t.path());
        QVERIFY(QDir().rename(t.path()+"/source",t.path()+"/ygopro"));
        QFile old(t.path()+"/ygopro/strings.conf");QVERIFY(old.open(QIODevice::WriteOnly));old.write("old");old.close();
        u.setLocalLibrary({t.path(),{}});execute(u);QVERIFY2(u.succeeded,qPrintable(u.error));
        QVERIFY(old.open(QIODevice::ReadOnly));QCOMPARE(old.readAll(),QByteArray("old"));
        QFile fixed(u.resultRoot+"/strings.conf");QVERIFY(fixed.open(QIODevice::ReadOnly));
        QCOMPARE(fixed.readAll(),QByteArray("strings.conf1"));
        QCOMPARE(u.firstDelta,QByteArray("[\"strings.conf\"]"));
        QCOMPARE(u.downloads,1);
    }
    void mixedInstallUsesCompleteCacheBeforeDelta_data() {
        QTest::addColumn<bool>("valid");
        QTest::addColumn<bool>("partial");
        QTest::newRow("complete")<<true<<false;
        QTest::newRow("complete-part")<<true<<true;
        QTest::newRow("wrong-digest")<<false<<false;
    }
    void mixedInstallUsesCompleteCacheBeforeDelta() {
        QFETCH(bool,valid);QFETCH(bool,partial);
        QTemporaryDir t;FixtureUpdate u(t.path()+"/home");prepareFixture(u,t.path());
        QVERIFY(QDir().rename(t.path()+"/source",t.path()+"/ygopro"));
        QVERIFY(QFile::remove(t.path()+"/ygopro/strings.conf"));
        QVERIFY(QDir().mkpath(u.home()+"/downloads"));
        const auto pack=sidera::parseResourcePackages(u.metalink).first();
        const auto name=partial?QString::fromLatin1(pack.sha256)+".part":pack.name;
        QFile cached(u.home()+"/downloads/"+name);QVERIFY(cached.open(QIODevice::WriteOnly));
        auto bytes=u.archive;if(!valid)bytes[0]=char(bytes[0]^1);
        QCOMPARE(cached.write(bytes),bytes.size());cached.close();
        u.setLocalLibrary({t.path(),{}});execute(u);QVERIFY2(u.succeeded,qPrintable(u.error));
        QCOMPARE(u.firstDelta,valid?QByteArray():QByteArray("[\"strings.conf\"]"));
        QCOMPARE(u.downloads,valid?0:1);
        QVERIFY(QFileInfo::exists(u.resultRoot+"/strings.conf"));
    }
    void verifiedArchiveOpenFailure_data() {
        QTest::addColumn<bool>("temporary");
        QTest::newRow("recovers")<<true;
        QTest::newRow("reports-stage")<<false;
    }
    void verifiedArchiveOpenFailure() {
        QFETCH(bool,temporary);
        QTemporaryDir t;FixtureUpdate u(t.path()+"/home");prepareFixture(u,t.path());
        const auto path=u.home()+"/downloads/"+sidera::parseResourcePackages(u.metalink).first().name;
        const auto held=path+".held";
        bool moved=false;
        // 在摘要通过后暂时移走文件，模拟解包组件无法再次打开它。
        connect(&u,&sidera::ResourceUpdate::progress,this,[&](const QString& text,double) {
            if(moved || !text.startsWith("正在解包正式版资源"))return;
            moved=QFile::rename(path,held);
            if(temporary && moved)QTimer::singleShot(200,this,[path,held]{QFile::rename(held,path);});
        },Qt::DirectConnection);
        execute(u);QVERIFY(moved);
        if(!temporary) {
            QVERIFY(!u.succeeded);QVERIFY(sidera::activeResourceRoot(u.home()).isEmpty());
            QVERIFY(u.requestTrace.join(' ').contains("extract verified=1 reason=open attempt=4"));
            QVERIFY(!u.requestTrace.join(' ').contains(t.path()));
            QVERIFY(QFile::rename(held,path));execute(u);
        }
        QVERIFY2(u.succeeded,qPrintable(u.error));QCOMPARE(u.downloads,1);
    }
    void manySmallDeltaPackagesAvoidFullDownload() {
        QTemporaryDir t;FixtureUpdate u(t.path()+"/home");prepareFixture(u,t.path());
        QVERIFY(QDir().rename(t.path()+"/source",t.path()+"/ygopro"));
        // MyCard 可以给每张缺失卡图单独生成一个包。原有正式版文件全部命中。
        u.deltaLinks="<metalink>";
        for(int i=0;i<163;++i) {
            const auto id=QByteArray::number(5000+i);
            const auto path="pics/"+id+".jpg",name=id+".tar.zst";
            u.checksums+=QCryptographicHash::hash(id,QCryptographicHash::Sha256).toHex()+"  "+path+"\n";
            QByteArray bytes(16384,0);size_t written=0;
            auto writer=archive_write_new();
            QCOMPARE(archive_write_set_format_pax_restricted(writer),ARCHIVE_OK);
            QCOMPARE(archive_write_add_filter_zstd(writer),ARCHIVE_OK);
            QCOMPARE(archive_write_open_memory(writer,bytes.data(),size_t(bytes.size()),&written),ARCHIVE_OK);
            auto entry=archive_entry_new();archive_entry_set_pathname(entry,path.constData());
            archive_entry_set_filetype(entry,AE_IFREG);archive_entry_set_perm(entry,0644);archive_entry_set_size(entry,id.size());
            QCOMPARE(archive_write_header(writer,entry),ARCHIVE_OK);
            QCOMPARE(archive_write_data(writer,id.constData(),id.size()),id.size());archive_entry_free(entry);
            QCOMPARE(archive_write_close(writer),ARCHIVE_OK);archive_write_free(writer);
            bytes.resize(qsizetype(written));
            u.splitArchives.insert(QString::fromLatin1(name),bytes);
            u.deltaLinks+="<file name=\""+name+"\"><size>"+QByteArray::number(bytes.size())+"</size><hash type=\"sha-256\">"
                +QCryptographicHash::hash(bytes,QCryptographicHash::Sha256).toHex()+"</hash><url>https://cdncf.moecube.com/"+name+"</url></file>";
        }
        u.deltaLinks+="</metalink>";
        QVERIFY_EXCEPTION_THROWN(sidera::parseResourcePackages(u.deltaLinks),std::runtime_error);
        u.setLocalLibrary({t.path(),{}});execute(u);
        QCOMPARE(QJsonDocument::fromJson(u.firstDelta).array().size(),163);
        QVERIFY(u.linkPorts.isEmpty());
        QVERIFY2(u.succeeded,qPrintable(u.error));
        QCOMPARE(u.deltaPorts,QList<int>{443});
        QCOMPARE(u.extraDeltaPorts,QList<int>{443});
        QCOMPARE(u.downloads,164); // 另有旧录像兼容脚本
        QVERIFY(QFileInfo::exists(u.resultRoot+"/pics/5162.jpg"));
    }
    void retryOnlyMissingFiles_data() {
        QTest::addColumn<int>("failures");
        QTest::newRow("invalid-links")<<-1;
        QTest::newRow("alternate")<<1;
        QTest::newRow("retry-primary")<<2;
    }
    void retryOnlyMissingFiles() {
        QFETCH(int,failures);
        QTemporaryDir t;FixtureUpdate u(t.path()+"/home");prepareFixture(u,t.path());
        QVERIFY(QDir().rename(t.path()+"/source",t.path()+"/ygopro"));
        QVERIFY(QFile::remove(t.path()+"/ygopro/pics/123.jpg"));
        u.invalidFirstDelta=failures<0;
        u.deltaFailures=qMax(failures,0);
        u.setLocalLibrary({t.path(),{}});execute(u);QVERIFY2(u.succeeded,qPrintable(u.error));
        QVERIFY(u.linkPorts.isEmpty());
        QCOMPARE(u.deltaPorts,QList<int>({443,444,443}).mid(0,qAbs(failures)+1));
        for(const auto& body:u.deltaBodies)QCOMPARE(body,QByteArray("[\"pics/123.jpg\"]"));
        QVERIFY(QFileInfo::exists(u.resultRoot+"/pics/123.jpg"));
    }
    void cancelDuringDeltaDoesNotRetryOrDownloadFull() {
        QTemporaryDir t;FixtureUpdate u(t.path()+"/home");prepareFixture(u,t.path());
        QVERIFY(QDir().rename(t.path()+"/source",t.path()+"/ygopro"));
        QVERIFY(QFile::remove(t.path()+"/ygopro/pics/123.jpg"));
        u.cancelDelta=true;
        u.setLocalLibrary({t.path(),{}});execute(u);
        QVERIFY(!u.succeeded);QCOMPARE(u.deltaPorts,QList<int>{443});QVERIFY(u.linkPorts.isEmpty());
        QCOMPARE(u.downloads,0);QVERIFY(sidera::activeResourceRoot(u.home()).isEmpty());
    }
    void cancelDeltaBackoffKeepsLocalFiles() {
        QTemporaryDir t;FixtureUpdate u(t.path()+"/home");prepareFixture(u,t.path());
        QVERIFY(QDir().rename(t.path()+"/source",t.path()+"/ygopro"));
        QVERIFY(QFile::remove(t.path()+"/ygopro/pics/123.jpg"));
        u.deltaUnavailable=true;
        connect(&u,&sidera::ResourceUpdate::progress,this,[&](const QString& text,double){
            if(text.startsWith("正在重新获取"))u.requestInterruption();
        },Qt::DirectConnection);
        u.setLocalLibrary({t.path(),{}});execute(u);
        QVERIFY(!u.succeeded);QCOMPARE(u.deltaPorts,QList<int>{443});QVERIFY(u.linkPorts.isEmpty());
        QCOMPARE(u.downloads,0);QVERIFY(QFileInfo::exists(t.filePath("ygopro/cards.cdb")));
    }
    void installedDeltaFailureKeepsActiveSnapshot() {
        QTemporaryDir t;FixtureUpdate u(t.path()+"/home");prepareFixture(u,t.path());execute(u);
        QVERIFY2(u.succeeded,qPrintable(u.error));
        const auto previous=u.resultRoot;
        u.linkPorts.clear();u.deltaUnavailable=true;
        prepareFixture(u,t.path(),2);execute(u);
        QVERIFY(!u.succeeded);QCOMPARE(u.deltaPorts,QList<int>({443,444,443}));
        QVERIFY(u.linkPorts.isEmpty());QCOMPARE(sidera::activeResourceRoot(u.home()),previous);
    }
    void localDeltaUnavailableUsesFullList() {
        QTemporaryDir t;FixtureUpdate u(t.path()+"/home");prepareFixture(u,t.path());
        QVERIFY(QDir().rename(t.path()+"/source",t.path()+"/ygopro"));
        QVERIFY(QFile::remove(t.path()+"/ygopro/pics/123.jpg"));
        u.deltaUnavailable=true;
        u.setLocalLibrary({t.path(),{}});execute(u);QVERIFY2(u.succeeded,qPrintable(u.error));
        QCOMPARE(u.firstDelta,QByteArray("[\"pics/123.jpg\"]"));
        QCOMPARE(u.deltaPorts,QList<int>({443,444,443}));
        QCOMPARE(u.linkPorts.size(),1);
        QVERIFY(QFileInfo::exists(u.resultRoot+"/pics/123.jpg"));
    }
    void verifiedLibraryArchiveCanSkipNetwork() {
        QTemporaryDir t;QVERIFY(t.isValid());
        FixtureUpdate u(t.path()+"/home");prepareFixture(u,t.path());
        QVERIFY(QDir().mkpath(t.path()+"/downloading"));
        const auto package=sidera::parseResourcePackages(u.metalink).first();
        QVERIFY(QFile::copy(t.path()+"/fixture.tar.zst",t.path()+"/downloading/"+package.name));
        u.setLocalLibrary({t.path(),{}});execute(u);QVERIFY2(u.succeeded,qPrintable(u.error));
        QCOMPARE(u.downloads,0);
        QVERIFY(QFileInfo::exists(u.home()+"/downloads/"+package.name));
    }
    void slowTransferSwitchesOnlyAfterVerifiedFasterSample() {
        QTemporaryDir temp;RequestProbe update(temp.path());SlowNetwork network;
        update.alternate_=QUrl("https://cdntx.moecube.com/fixture.tar.zst");
        QFile file(temp.filePath("test.part"));QVERIFY(file.open(QIODevice::ReadWrite));
        QVERIFY_EXCEPTION_THROWN(update.fetch(network,QUrl("https://cdncf.moecube.com/fixture.tar.zst"),2097152,&file),std::runtime_error);
        QVERIFY(file.size()>0);
        QVERIFY2(update.requestTrace.last().contains("reason=faster-mirror"),qPrintable(update.requestTrace.last()));
    }
    void fasterNodeWins() {
        RangeNetwork network;
        network.payload=QByteArray(256*1024,'x');
        network.responseRange="bytes 1024-263167/2097152";
        sidera::ResourcePackage package;
        package.name="fixture.tar.zst";package.size=2097152;
        package.urls={QUrl("https://cdncf.moecube.com/apprelease/packages/fixture.tar.zst")};
        for(const auto& host:QStringList{"cdntx.moecube.com","cdncf.moecube.com"}) {
            network.fastHost=host;
            const auto ranked=sidera::preferredResourceSources(network,package,1024);
            QCOMPARE(ranked.first().host(),host);
            QCOMPARE(network.requested,QList<QByteArray>({"bytes=1024-263167","bytes=1024-263167"}));
            network.requested.clear();
        }
        network.fastHost="cdntx.moecube.com";
        network.responseRange="bytes 0-262143/2097152";
        QCOMPARE(sidera::preferredResourceSources(network,package,1024).first(),package.urls.first());
    }
    void resumeUsesMatchingRangeOrRestartsWithFullBody() {
        QTemporaryDir temp;RequestProbe update(temp.path());RangeNetwork network;
        const QUrl url("https://cdncf.moecube.com/fixture.tar.zst");
        QFile output(temp.filePath("download.part"));QVERIFY(output.open(QIODevice::ReadWrite));
        QCOMPARE(output.write("abc"),3);
        network.responseRange="bytes 2-4/6";
        QVERIFY_EXCEPTION_THROWN(update.fetch(network,url,6,&output),std::runtime_error);
        QCOMPARE(output.size(),3);
        network.responseRange="bytes 3-5/7";
        QVERIFY_EXCEPTION_THROWN(update.fetch(network,url,6,&output),std::runtime_error);
        QCOMPARE(output.size(),3);
        network.responseRange="bytes 3-5/6";
        qint64 progress=0;
        update.fetch(network,url,6,&output,{},[&](qint64 n){progress=n;});
        QCOMPARE(network.requested.last(),QByteArray("bytes=3-"));
        QCOMPARE(progress,6);
        QVERIFY(output.seek(0));QCOMPARE(output.readAll(),QByteArray("abcdef"));
        QVERIFY(output.resize(3));QVERIFY(output.seek(3));
        network.status=200;network.responseRange.clear();network.payload="uvwxyz";
        update.fetch(network,url,6,&output);
        QVERIFY(output.seek(0));QCOMPARE(output.readAll(),QByteArray("uvwxyz"));
        QVERIFY(output.resize(3));QVERIFY(output.seek(3));
        network.status=416;network.requested.clear();network.payload="123456";
        update.fetch(network,url,6,&output);
        QCOMPARE(network.requested,QList<QByteArray>({"bytes=3-",""}));
        QVERIFY(output.seek(0));QCOMPARE(output.readAll(),QByteArray("123456"));
    }
    void interruptedPackageResumesAcrossLaunches() {
        QTemporaryDir temp;const auto home=temp.filePath("resources");
        FixtureUpdate first(home);prepareFixture(first,temp.path());first.disconnect=true;
        execute(first);QVERIFY(!first.succeeded);QVERIFY(sidera::activeResourceRoot(home).isEmpty());
        FixtureUpdate second(home);
        second.checksums=first.checksums;second.extraChecksums=first.extraChecksums;
        second.archive=first.archive;second.metalink=first.metalink;
        execute(second);QVERIFY2(second.succeeded,qPrintable(second.error));
        QCOMPARE(second.offsets,QList<qint64>({first.archive.size()/2}));
        QCOMPARE(second.basePorts,QList<int>({443}));
        QCOMPARE(second.linkPorts,QList<int>({443}));
        QVERIFY(QDir(home+"/downloads").entryList({"*.part"},QDir::Files).isEmpty());
    }
    void corruptPrefixRetriesWithoutRange() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path());
        update.disconnect=true;update.corrupt=true;
        execute(update);QVERIFY(!update.succeeded);
        update.disconnect=false;update.corrupt=false;update.offsets.clear();
        execute(update);QVERIFY2(update.succeeded,qPrintable(update.error));
        QCOMPARE(update.offsets,QList<qint64>({update.archive.size()/2,0}));
    }
    void firstInstallCanSwitchOfficialEndpoints() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path());
        update.primaryApiDown=true;
        execute(update);
        QVERIFY2(update.succeeded,qPrintable(update.error));
        QCOMPARE(update.basePorts,QList<int>({443,444}));
        QCOMPARE(update.linkPorts,QList<int>({443,444}));
        QVERIFY(!sidera::activeSuperPreRoot(update.home()).isEmpty());
    }
    void interruptedPackageContinuesOnMirror() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path());
        const auto name=QCryptographicHash::hash(update.archive,QCryptographicHash::Sha256).toHex()+".tar.zst";
        update.metalink.replace("fixture.tar.zst","apprelease/packages/"+name);
        update.disconnect=true;
        execute(update);QVERIFY2(update.succeeded,qPrintable(update.error));
        QCOMPARE(update.packageHosts,QStringList({"cdncf.moecube.com","cdntx.moecube.com"}));
        QCOMPARE(update.offsets,QList<qint64>({0,update.archive.size()/2}));
    }
    void resumesPastBothInterruptedNodes() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path());
        const auto name=QCryptographicHash::hash(update.archive,QCryptographicHash::Sha256).toHex()+".tar.zst";
        update.metalink.replace("fixture.tar.zst","apprelease/packages/"+name);
        update.chunks={32,64,48,16};
        execute(update);QVERIFY2(update.succeeded,qPrintable(update.error));
        QCOMPARE(update.offsets,QList<qint64>({0,32,96,144,160}));
        const QString a="cdncf.moecube.com",b="cdntx.moecube.com";
        QCOMPARE(update.packageHosts,QStringList({a,b,a,b,a}));
        QCOMPARE(update.requestTrace.size(),4);
        const auto line=update.requestTrace.last();
        QVERIFY2(line.contains("HTTP=206 Qt=5 bytes=16"),qPrintable(line));
        QVERIFY(line.contains("offset=144") && line.contains("saved=160") && line.contains("attempt=4"));
        QVERIFY(line.contains("elapsedMs=") && line.contains("idleMs=") && line.contains("reason=aborted"));
        QVERIFY(!sidera::activeResourceRoot(update.home()).isEmpty());
    }
    void shortBodyWithoutNetworkErrorStillResumes() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path());
        update.shortSuccess=true;update.chunks={16,32,64};
        execute(update);QVERIFY2(update.succeeded,qPrintable(update.error));
        QCOMPARE(update.offsets,QList<qint64>({0,16,48,112}));
        QVERIFY(update.requestTrace.last().contains("reason=short"));
    }
    void onlyConsecutiveStallsStopDownload() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path());
        update.metalink.replace("fixture.tar.zst","fixture.tar.zst?private=test");
        update.chunks={32,0,0,16,0,0,0};
        execute(update);QVERIFY(!update.succeeded);
        QCOMPARE(update.offsets,QList<qint64>({0,32,32,32,48,48,48}));
        QVERIFY(sidera::activeResourceRoot(update.home()).isEmpty());
        QCOMPARE(update.requestTrace.size(),4);
        QVERIFY(update.requestTrace.first().contains("stalled=0"));
        QVERIFY(update.requestTrace.last().contains("stalled=3"));
        QVERIFY(!update.requestTrace.join(" ").contains("private"));
        QVERIFY(!update.requestTrace.join(" ").contains("fixture"));
        execute(update);QVERIFY2(update.succeeded,qPrintable(update.error));
        QCOMPARE(update.offsets.last(),48);
    }
    void repeatedFullResponsesCannotFakeProgress() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path());
        update.ignoreRange=true;update.chunks={96,32,64,96};
        execute(update);QVERIFY(!update.succeeded);
        QCOMPARE(update.offsets,QList<qint64>({0,96,96,96}));
        QVERIFY(sidera::activeResourceRoot(update.home()).isEmpty());
        update.ignoreRange=false;
        execute(update);QVERIFY2(update.succeeded,qPrintable(update.error));
        QCOMPARE(update.offsets.last(),96);
    }
    void unavailablePackageUsesVerifiedOfficialMirror() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path());
        const auto name=QCryptographicHash::hash(update.archive,QCryptographicHash::Sha256).toHex()+".tar.zst";
        update.metalink.replace("fixture.tar.zst","apprelease/packages/"+name);
        update.primaryPackageDown=true;
        execute(update);
        QVERIFY2(update.succeeded,qPrintable(update.error));
        QCOMPARE(update.packageHosts,QStringList({"cdncf.moecube.com","cdntx.moecube.com"}));
        QVERIFY(!sidera::activeResourceRoot(update.home()).isEmpty());
    }
    void rejectedMirrorCannotActivate() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path());
        const auto name=QCryptographicHash::hash(update.archive,QCryptographicHash::Sha256).toHex()+".tar.zst";
        update.metalink.replace("fixture.tar.zst","apprelease/packages/"+name);
        update.primaryPackageDown=true;update.corrupt=true;
        execute(update);
        QCOMPARE(update.packageHosts.size(),2);
        QVERIFY(!update.succeeded && sidera::activeResourceRoot(update.home()).isEmpty());
    }
    void packageQueryIsNotSentToAnotherHost() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path());
        const auto name=QCryptographicHash::hash(update.archive,QCryptographicHash::Sha256).toHex()+".tar.zst";
        update.metalink.replace("fixture.tar.zst","apprelease/packages/"+name+"?fixture=1");
        update.primaryPackageDown=true;
        execute(update);
        QVERIFY(!update.succeeded);
        QCOMPARE(update.packageHosts,QStringList({"cdncf.moecube.com"}));
    }
    void catalogTimeoutUsesOfficialMirror() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path());
        update.primaryUnavailable=true;execute(update);
        QVERIFY2(update.succeeded,qPrintable(update.error));
        QCOMPARE(update.catalogHosts,QStringList({"cdntx.moecube.com","cdncf.moecube.com"}));
    }
    void transientManifestFailureRetriesOnlyOnce() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path());
        update.extraFailures=1;execute(update);QVERIFY2(update.succeeded,qPrintable(update.error));
        QCOMPARE(update.extraChecks,2);
        update.extraChecks=0;update.extraFailures=3;execute(update);
        QVERIFY(!update.succeeded);QCOMPARE(update.extraChecks,2);
        QVERIFY(update.error.contains(QStringLiteral("超先行")));
    }
    void supplementSkipsOnlyVerifiedSameVersionManifest() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path());execute(update);
        QVERIFY(update.succeeded);
        auto formalOnly=[&]{
            QFile file(update.home()+"/active.json");
            if(!file.open(QIODevice::ReadOnly))return false;
            auto state=QJsonDocument::fromJson(file.readAll()).object();file.close();
            state.remove("superPreSnapshot");state.remove("superPreVersion");
            return file.open(QIODevice::WriteOnly) && file.write(QJsonDocument(state).toJson())>0;
        };
        QVERIFY(formalOnly());update.baseChecks=0;execute(update);
        QVERIFY(update.succeeded);QCOMPARE(update.baseChecks,0);QVERIFY(update.deferredBaseCheck);
        QVERIFY(!sidera::activeSuperPreRoot(update.home()).isEmpty());
        QVERIFY(formalOnly());QFile file(update.resultRoot+"/manifest.sha256");
        QVERIFY(file.open(QIODevice::WriteOnly));file.write("bad");file.close();
        update.baseUnavailable=true;execute(update);
        QVERIFY(!update.succeeded);QVERIFY(update.baseChecks>0);
        QVERIFY(sidera::activeSuperPreRoot(update.home()).isEmpty());
    }
    void incrementalPostAcceptsCreatedWithoutRelaxingGet() {
        QTemporaryDir temp;RequestProbe update(temp.path());TrickleNetwork network;network.status=201;
        const QUrl url("https://sapi.moecube.com:444/release/update/update/ygopro-super-pre/30.9?private=fixture");
        QCOMPARE(update.fetch(network,url,1024,nullptr,"[]"),QByteArray("metalink"));
        QVERIFY_EXCEPTION_THROWN(update.fetch(network,url,1024),std::runtime_error);
        QCOMPARE(update.requestTrace.size(),2);
        QVERIFY(update.requestTrace.last().contains("sapi.moecube.com:444 HTTP=201"));
        QVERIFY(!update.requestTrace.join(' ').contains("private"));
        QVERIFY(!update.requestTrace.join(' ').contains("/release/"));
    }
    void onlyBaseManifestUsesProgressBasedTimeout() {
        QTemporaryDir temp;RequestProbe update(temp.path());RangeNetwork network;network.status=200;
        for(const auto path:{"checksums/ygopro/1.036.2-20","checksums/ygopro-super-pre/30.21","metalinks/ygopro/1.036.2-20"}){
            const auto url=QUrl(QStringLiteral("https://sapi.moecube.com/release/update/")+path);
            QCOMPARE(update.fetch(network,url,1024),network.payload);
        }
        QCOMPARE(network.transferLimits,QList<int>({0,20000,20000}));
    }
    void metadataHasTotalDeadlineEvenWithContinuousTraffic() {
        QTemporaryDir temp;RequestProbe update(temp.path());TrickleNetwork network;QElapsedTimer elapsed;elapsed.start();QString error;
        try{update.fetch(network,QUrl("https://cdntx.moecube.com/apps.json"),1024*1024);}catch(const std::exception& e){error=QString::fromUtf8(e.what());}
        QVERIFY2(error.contains(QStringLiteral("超时")),qPrintable(error));QVERIFY(elapsed.elapsed()<9500);
    }
    void rejectsTraversalAndWindowsAliases() {
        for(const auto& path:{"../cards.cdb","pics/../../x","C:/x","//host/x","pics\\x","pics/x:ads","pics/NUL.jpg","pics/COM1.png","pics/x.","pics/x ","pics/./x","pics/-x","pics/a\nb"})QVERIFY2(!sidera::safeResourcePath(path),path);
        QVERIFY(sidera::safeResourcePath(QStringLiteral("pics/field/123.jpg")));
    }
    void preservesPlayerFilesAndExecutable() {
        auto parsed=sidera::parseResourceChecksums(manifest());QCOMPARE(parsed.size(),5);
        QVERIFY(!parsed.contains("deck/private.ydk"));QVERIFY(!parsed.contains("ygopro.exe"));QVERIFY(!parsed.contains("system.conf"));
        QVERIFY(!sidera::managedResourcePath("pics/loader.exe"));
    }
    void malformedAndIncompleteManifest() {
        QVERIFY_EXCEPTION_THROWN(sidera::parseResourceChecksums("bad"),std::runtime_error);
        QVERIFY_EXCEPTION_THROWN(sidera::parseResourceChecksums(manifest()+QByteArray(64,'b')+"  CARDS.cdb\n"),std::runtime_error);
        QVERIFY_EXCEPTION_THROWN(sidera::parseResourceChecksums(manifest()+QByteArray(64,'b')+"  ../evil\n"),std::runtime_error);
        QVERIFY_EXCEPTION_THROWN(sidera::parseResourceChecksums(QByteArray(64,'a')+"  cards.cdb\n"),std::runtime_error);
    }
    void acceptsOnlyCurrentCoreFamily() {
        QCOMPARE(sidera::resourceVersion(R"([{"id":"ygopro","version":{"win32":"1.036.2-20"}}])"),QString("1.036.2-20"));
        QVERIFY_EXCEPTION_THROWN(sidera::resourceVersion(R"([{"id":"ygopro","version":{"win32":"1.036.3-1"}}])"),std::runtime_error);
    }
    void regionalMetalinkFiltersEachPackageIndependently() {
        // 模拟三个包各增加一条地区线路。域名是占位符，只有响应长度来自故障报告。
        QByteArray xml="<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<metalink xmlns=\"urn:ietf:params:xml:ns:metalink\">\n";
        for(char id:QByteArray("abc")) {
            const auto name=QByteArray(128,id)+".tar.zst";
            xml+="    <file name=\""+name+"\">\n      <size>298871773</size>\n";
            xml+="      <hash type=\"sha-256\">"+QByteArray(64,id)+"</hash>\n";
            for(const auto& source:QList<QByteArray>{"1\">https://regional-cache.example.org","2\">https://cdncf.moecube.com"}) {
                auto address=source+"/apprelease/packages/"+name;
                xml+="      <url priority=\""+address.replace("/","&#x2F;")+"</url>\n";
            }
            xml+="    </file>\n";
        }
        xml+="</metalink>\n";
        QCOMPARE(xml.size(),2442);
        const auto packages=sidera::parseResourcePackages(xml);
        QCOMPARE(packages.size(),3);
        for(const auto& package:packages)
            QCOMPARE(package.urls,QList<QUrl>({QUrl("https://cdncf.moecube.com/apprelease/packages/"+package.name)}));
    }
    void mixedDownloadSourcesInstallFromOfficialNode() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path());
        update.metalink.replace("<url>",R"(<url priority="1">https:&#x2F;&#x2F;regional-cache.example.org/fixture.tar.zst</url><url priority="2">)");
        update.metalink.replace("</file>","<url>http://cdntx.moecube.com/fixture.tar.zst</url></file>");
        execute(update);
        QVERIFY2(update.succeeded,qPrintable(update.error));
        QCOMPARE(update.packageHosts,QStringList({"cdncf.moecube.com"}));
        QCOMPARE(update.linkPorts,QList<int>({443}));
        QVERIFY(!sidera::activeSuperPreRoot(update.home()).isEmpty());
    }
    void invalidDownloadInfoRetriesReadOnlyEndpoint() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path());
        update.primaryLinks=update.metalink;
        update.primaryLinks.replace("cdncf.moecube.com/fixture.tar.zst","unsupported.example/fixture.tar.zst?private=test");
        execute(update);
        QVERIFY2(update.succeeded,qPrintable(update.error));
        QCOMPARE(update.linkPorts,QList<int>({443,444}));
        QCOMPARE(update.packageHosts,QStringList({"cdncf.moecube.com"}));
        QVERIFY(!update.requestTrace.join(' ').contains("private"));
        update.metalink=update.primaryLinks;
        QTemporaryDir other;FixtureUpdate blocked(other.filePath("resources"));
        blocked.checksums=update.checksums;blocked.extraChecksums=update.extraChecksums;
        blocked.metalink=update.metalink;
        execute(blocked);
        QVERIFY(!blocked.succeeded && blocked.packageHosts.isEmpty());
        QVERIFY(blocked.requestTrace.join(' ').contains("no-allowed-url"));
        QVERIFY(!blocked.requestTrace.join(' ').contains("private"));
    }
    void validatesPackages() {
        const auto good=QByteArray("<metalink><file name=\"bundle.tar.zst\"><size>123</size><hash type=\"sha-256\">")+QByteArray(64,'a')+"</hash><url>https://cdncf.moecube.com/apprelease/packages/bundle.tar.zst</url></file></metalink>";
        QCOMPARE(sidera::parseResourcePackages(good).size(),1);
        auto bad=good;bad.replace("https://cdncf.moecube.com","https://evil.example");QVERIFY_EXCEPTION_THROWN(sidera::parseResourcePackages(bad),std::runtime_error);
        bad=good;bad.replace("bundle.tar.zst","../bundle.tar.zst");QVERIFY_EXCEPTION_THROWN(sidera::parseResourcePackages(bad),std::runtime_error);
        QVERIFY_EXCEPTION_THROWN(sidera::parseResourcePackages("<metalink>"),std::runtime_error);
    }
    void pointerCannotEscapeStore() {
        QTemporaryDir temp;QFile pointer(temp.filePath("active.json"));QVERIFY(pointer.open(QIODevice::WriteOnly));pointer.write("{\"snapshot\":\"../../outside\"}");pointer.close();
        QVERIFY(sidera::activeResourceRoot(temp.path()).isEmpty());
    }
    void userDataIsSeparateFromVersion() {
        QTemporaryDir temp;sidera::ClientController controller;controller.setManagedUserRoot(temp.filePath("user"));
        controller.loadData(QUrl::fromLocalFile(temp.filePath("versions/first")));
        QCOMPARE(controller.deckDirectory().toLocalFile(),temp.filePath("user/deck"));
        controller.loadData(QUrl::fromLocalFile(temp.filePath("versions/second")));
        QCOMPARE(controller.replayDirectory().toLocalFile(),temp.filePath("user/replay"));
    }
    void programVersionsShareResourceHome() {
        QTemporaryDir temp;const auto id=QString(32,'a');QDir().mkpath(temp.filePath("versions/"+id));
        QFile pointer(temp.filePath("current.txt"));QVERIFY(pointer.open(QIODevice::WriteOnly));pointer.write(id.toUtf8());pointer.close();
        QCOMPARE(sidera::resourceHomeForRuntime(temp.filePath("versions/"+id)),temp.filePath("resources"));
        QCOMPARE(sidera::resourceHomeForRuntime(temp.path()),temp.filePath("resources"));
    }
    void installsIncrementallyAndKeepsUserData() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path());execute(update);
        QVERIFY2(update.succeeded,qPrintable(update.error));const auto first=update.resultRoot;QCOMPARE(update.downloads,1);
        QVERIFY(QFileInfo::exists(first+QStringLiteral("/pack/中文卡包.ydk")));
        QFile deck(temp.filePath("resources/user/deck/mine.ydk"));QVERIFY(deck.open(QIODevice::WriteOnly));deck.write("player data");deck.close();
        execute(update);QVERIFY(update.succeeded);QCOMPARE(update.downloads,1);QCOMPARE(update.resultRoot,first);
        prepareFixture(update,temp.path(),2);execute(update);QVERIFY2(update.succeeded,qPrintable(update.error));QCOMPARE(update.downloads,2);
        QVERIFY(!update.lastChanges.isEmpty());QVERIFY(update.resultRoot!=first);QVERIFY(QFileInfo::exists(first+"/cards.cdb"));
        QVERIFY(deck.open(QIODevice::ReadOnly));QCOMPARE(deck.readAll(),QByteArray("player data"));
    }
    void superPreCheckDefersDownloadAndSwitchesOnlyAfterVerification() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path());execute(update);
        QVERIFY2(update.succeeded,qPrintable(update.error));
        const auto original=sidera::activeSuperPreRoot(update.home()),base=update.resultRoot;
        QVERIFY(!original.isEmpty());QVERIFY(QFileInfo::exists(original+"/expansions/pics/234.jpg"));
        QVERIFY(!QFileInfo::exists(original+"/expansions/loader.exe"));
        const auto compat=sidera::replayScriptRoot(update.home());QVERIFY(!compat.isEmpty());
        QVERIFY(!QFileInfo::exists(compat+"/expansions/test-release.cdb"));
        update.baseUnavailable=true;execute(update);QVERIFY(!update.succeeded);
        const auto formal=update.checksums;
        prepareFixture(update,temp.path(),2);update.checksums=formal;
        update.checkOnly=true;
        const int requests=update.extraRequests;
        execute(update);QVERIFY(update.succeeded);QCOMPARE(update.changes,QStringList{QStringLiteral("超先行卡包  30.10")});
        QCOMPARE(update.extraRequests,requests);QCOMPARE(sidera::activeSuperPreRoot(update.home()),original);
        update.checkOnly=false;update.corrupt=true;execute(update);QVERIFY(!update.succeeded);
        QCOMPARE(sidera::activeSuperPreRoot(update.home()),original);
        update.corrupt=false;execute(update);QVERIFY2(update.succeeded,qPrintable(update.error));
        QVERIFY(sidera::activeSuperPreRoot(update.home())!=original);QCOMPARE(update.resultRoot,base);
        QCOMPARE(update.extraDeltaPorts.last(),443);
        QCOMPARE(sidera::replayScriptRoot(update.home()),compat);
        update.baseUnavailable=false;update.checkOnly=true;execute(update);QVERIFY(update.succeeded);QVERIFY(update.changes.isEmpty());
    }
    void liveInstallationSwapsCatalogAndScriptsWithoutOpeningDeckAgain() {
        QTemporaryDir temp;
        FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path());execute(update);
        QVERIFY2(update.succeeded,qPrintable(update.error));
        sidera::ClientController client;client.setManagedUserRoot(temp.filePath("resources/user"));
        const auto base=update.resultRoot;
        QVERIFY(client.loadResources(QUrl::fromLocalFile(base),sidera::activeSuperPreRoot(update.home()),{}));
        client.enableHome();
        auto* deck=qobject_cast<sidera::DeckDocument*>(client.deckEditor());
        QVERIFY(deck->add(1));QVERIFY(deck->canUndo());QVERIFY(deck->dirty());
        const auto draft=deck->data();
        const auto formal=update.checksums;
        prepareFixture(update,temp.path(),2);update.checksums=formal;
        update.installPending();QVERIFY(update.wait(30000));QVERIFY2(update.succeeded,qPrintable(update.error));
        QVERIFY(update.prepared);QCOMPARE(update.prepared->root,base);
        QCOMPARE(update.prepared->superPre,sidera::activeSuperPreRoot(update.home()));
        QCOMPARE(update.prepared->replayScripts,sidera::replayScriptRoot(update.home()));
        const auto versions = client.resourceVersions();
        QCOMPARE(versions.value("base").toString(),QString("1.036.2-20"));
        QCOMPARE(versions.value("superPre").toString(),QString("30.10"));
        client.queueResourceUpdate(std::move(update.prepared));
        QCOMPARE(client.resourceVersions(),versions);
        QCOMPARE(client.cardInfo(1)["name"].toString(),QString("card-1"));
        QSignalSpy published(&client,&sidera::ClientController::catalogChanged);
        QVERIFY(client.applyResourceUpdate());QVERIFY(!client.applyResourceUpdate());
        QCOMPARE(client.resourceVersions(),versions);
        QCOMPARE(published.size(),1);QCOMPARE(client.cardInfo(1)["name"].toString(),QString("card-2"));
        QCOMPARE(deck->data(),draft);QVERIFY(deck->dirty());QVERIFY(deck->canUndo());QVERIFY(deck->undo());
        QVERIFY(!deck->dirty());
    }
    void failedDownloadDoesNotActivateOrDamageOldResources() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path());execute(update);QVERIFY(update.succeeded);
        const auto first=update.resultRoot;prepareFixture(update,temp.path(),2);
        update.diskFull=true;execute(update);
        QVERIFY(!update.succeeded);QVERIFY(update.error.contains("disk full"));
        QCOMPARE(sidera::activeResourceRoot(update.home()),first);
        update.diskFull=false;update.corrupt=true;execute(update);
        QVERIFY(!update.succeeded);QCOMPARE(sidera::activeResourceRoot(update.home()),first);
        QFile old(first+"/strings.conf");QVERIFY(old.open(QIODevice::ReadOnly));QCOMPARE(old.readAll(),QByteArray("strings.conf1"));
        update.offline=true;execute(update);QVERIFY(!update.succeeded);QCOMPARE(sidera::activeResourceRoot(update.home()),first);
    }
    void repairsMissingFileUsingVerifiedDownloadCache() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"),true);prepareFixture(update,temp.path());execute(update);QVERIFY(update.succeeded);
        const auto root=update.resultRoot;QVERIFY(QFile::remove(root+"/pics/123.jpg"));execute(update);
        QVERIFY2(update.succeeded,qPrintable(update.error));QVERIFY(QFileInfo::exists(root+"/pics/123.jpg"));QCOMPARE(update.downloads,1);
    }
    void replayHistoryFollowsEachResourceAndKeepsDistinctVersions() {
        using namespace sidera;
        QTemporaryDir temp;
        FixtureUpdate update(temp.filePath("resources"));
        auto history=[&]{return replayScripts::prepare(update.resultRoot,activeSuperPreRoot(update.home()),{});};
        auto script=[](const replayScripts::Overlay& overlay,const QString& name) {
            QFile file(overlay->filePath("expansions/script/"+name+".lua"));
            return file.open(QIODevice::ReadOnly)?file.readAll():QByteArray{};
        };
        prepareFixture(update,temp.path(),1);execute(update);
        QVERIFY2(update.succeeded,qPrintable(update.error));QVERIFY(history().isEmpty());
        const auto extra=update.extraChecksums;
        prepareFixture(update,temp.path(),2);update.extraChecksums=extra;execute(update);
        QVERIFY2(update.succeeded,qPrintable(update.error));
        auto prior=history();
        QCOMPARE(prior.size(),1);
        QCOMPARE(script(prior[0],"utility"),QByteArray("script/utility.lua1"));
        QVERIFY(script(prior[0],"procedure").isEmpty());

        const auto base=update.checksums;
        prepareFixture(update,temp.path(),3);update.checksums=base;execute(update);
        QVERIFY2(update.succeeded,qPrintable(update.error));
        prior=history();
        QCOMPARE(prior.size(),2);
        QVERIFY(script(prior[0],"utility").isEmpty());
        QCOMPARE(script(prior[0],"procedure"),QByteArray("strings.conf1"));
        QCOMPARE(script(prior[1],"utility"),QByteArray("script/utility.lua1"));
        QCOMPARE(script(prior[1],"procedure"),QByteArray("strings.conf1"));

        // 只有清单字节变化，脚本相同。不能新增重试或丢失上一个版本。
        update.checksums+="\n";execute(update);QVERIFY(update.succeeded);
        QCOMPARE(history().size(),2);
        prepareFixture(update,temp.path(),1);execute(update);QVERIFY(update.succeeded);
        QCOMPARE(history().size(),2);
        for(int revision=4;revision<13;++revision) {
            prepareFixture(update,temp.path(),revision);execute(update);
            QVERIFY2(update.succeeded,qPrintable(update.error));
        }
        prior=history();
        QCOMPARE(prior.size(),replayScripts::maxVersions);
        QCOMPARE(script(prior[0],"utility"),QByteArray("script/utility.lua11"));
        QCOMPARE(script(prior.last(),"procedure"),QByteArray("strings.conf6"));
        const QDir directory(update.home()+"/replay-scripts");
        QCOMPARE(directory.entryList({"history-*.json"},QDir::Files).size(),2);
        for(const auto& name:directory.entryList({"history-*.json"},QDir::Files)) {
            QFile file(directory.filePath(name));
            QVERIFY(file.open(QIODevice::Append));QVERIFY(file.write(" ")==1);
        }
        QVERIFY(history().isEmpty());
        prepareFixture(update,temp.path(),13);execute(update);
        QVERIFY2(update.succeeded,qPrintable(update.error));
        QCOMPARE(history().size(),1);
    }
    void replayHistoryIgnoresUnlistedAndDamagedFiles() {
        using namespace sidera;
        QTemporaryDir temp;
        FixtureUpdate update(temp.filePath("resources"));
        prepareFixture(update,temp.path(),1);execute(update);
        QVERIFY(update.succeeded);
        const auto legacy=replayScriptRoot(update.home());
        QVERIFY(!legacy.isEmpty());
        prepareFixture(update,temp.path(),2);execute(update);
        QVERIFY(update.succeeded);
        const auto extra=activeSuperPreRoot(update.home());
        auto history=[&]{return replayScripts::prepare(update.resultRoot,extra,legacy);};
        QFile injected(legacy+"/expansions/script/c999999.lua");
        QVERIFY(injected.open(QIODevice::WriteOnly));injected.write("error()");injected.close();
        auto prior=history();
        QCOMPARE(prior.size(),2);
        for(const auto& overlay:prior)QVERIFY(!QFile::exists(overlay->filePath("expansions/script/c999999.lua")));
        QFile tampered(legacy+"/expansions/script/c572850.lua");
        QVERIFY(tampered.open(QIODevice::Append));tampered.write("error()");tampered.close();
        QCOMPARE(history().size(),1);
        const auto fake=replayScripts::procedureFile(update.home());
        QVERIFY(QDir().mkpath(QFileInfo(fake).path()));
        QFile invalid(fake);QVERIFY(invalid.open(QIODevice::WriteOnly));invalid.write("error()");invalid.close();
        QVERIFY(!replayScripts::hasProcedure(update.home()));
        QCOMPARE(history().size(),1);
        QFile old(update.resultRoot+"/script/utility.lua");
        QVERIFY(old.open(QIODevice::Append));old.write("untrusted");old.close();
        prepareFixture(update,temp.path(),3);execute(update);
        QVERIFY2(update.succeeded,qPrintable(update.error));
        QVERIFY(history().isEmpty());
    }
    void optionalReplayDownloadRejectsWrongScriptWithoutChangingResources() {
        using namespace sidera;
        QTemporaryDir temp;
        FixtureUpdate update(temp.filePath("resources"));
        prepareFixture(update,temp.path());execute(update);QVERIFY(update.succeeded);
        QFile state(update.home()+"/active.json");QVERIFY(state.open(QIODevice::ReadOnly));
        const auto before=state.readAll();state.close();
        const auto normal=update.resultRoot;
        const auto requests=update.extraRequests;
        update.startReplayCompatibility();QVERIFY(update.wait(10000));
        QVERIFY(!update.succeeded);QCOMPARE(update.extraRequests,requests);
        update.extraChecksums=QByteArray(replayScripts::procedureHash)+"  "+replayScripts::procedurePath+"\n";
        update.startReplayCompatibility();QVERIFY(update.wait(10000));
        QVERIFY(!update.succeeded);QCOMPARE(update.extraRequests,requests+1);
        QCOMPARE(update.extraDeltaPorts.last(),443);
        QVERIFY(!replayScripts::hasProcedure(update.home()));
        QVERIFY(!QFileInfo::exists(replayScripts::procedureFile(update.home())));
        QCOMPARE(activeResourceRoot(update.home()),normal);
        QVERIFY(state.open(QIODevice::ReadOnly));QCOMPARE(state.readAll(),before);
    }
    void unchangedManifestSkipsResourceScan() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path());execute(update);QVERIFY(update.succeeded);
        const auto root=update.resultRoot;QVERIFY(QFile::remove(root+"/pics/123.jpg"));update.lastChanges.clear();execute(update);
        QVERIFY2(update.succeeded,qPrintable(update.error));QCOMPARE(update.resultRoot,root);QCOMPARE(update.downloads,1);
        QVERIFY(update.lastChanges.isEmpty());QVERIFY(!QFileInfo::exists(root+"/pics/123.jpg"));
    }
    void missingCriticalFileTriggersRepair() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path());execute(update);QVERIFY(update.succeeded);
        const auto root=update.resultRoot;QVERIFY(QFile::remove(root+"/strings.conf"));execute(update);
        QVERIFY2(update.succeeded,qPrintable(update.error));QVERIFY(QFileInfo::exists(root+"/strings.conf"));QCOMPARE(update.downloads,1);
    }
    void cancelledUpdateKeepsOldResourcesAndCanRetry() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path());execute(update);QVERIFY(update.succeeded);
        const auto first=update.resultRoot;prepareFixture(update,temp.path(),2);update.cancelOnDownload=true;execute(update);
        QVERIFY(!update.succeeded);QCOMPARE(sidera::activeResourceRoot(update.home()),first);
        update.cancelOnDownload=false;execute(update);QVERIFY2(update.succeeded,qPrintable(update.error));QVERIFY(update.resultRoot!=first);
    }
    void rejectsArchiveTraversalBeforeActivation() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path(),1,"../outside");execute(update);
        QVERIFY(!update.succeeded);QVERIFY(sidera::activeResourceRoot(update.home()).isEmpty());QVERIFY(!QFileInfo::exists(temp.filePath("outside")));
    }
    void rejectsArchiveSymlinksBeforeActivation() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path(),1,"pics/link.jpg",true);execute(update);
        QVERIFY(!update.succeeded);QVERIFY(sidera::activeResourceRoot(update.home()).isEmpty());
    }
};
QTEST_GUILESS_MAIN(ResourceTest)
#include "resource_test.moc"
