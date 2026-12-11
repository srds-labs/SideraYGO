#include "resource_update.h"
#include "client_controller.h"
#include <QTest>
#include <QTemporaryDir>
#include <QFile>
#include <QJsonDocument>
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
    explicit TrickleReply(const QNetworkRequest& request,QObject* parent):QNetworkReply(parent) {
        setRequest(request);setUrl(request.url());setAttribute(QNetworkRequest::HttpStatusCodeAttribute,200);open(QIODevice::ReadOnly);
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
protected:
    QNetworkReply* createRequest(Operation,const QNetworkRequest& request,QIODevice*) override {
        auto* reply=new TrickleReply(request,this);
        QTimer::singleShot(10000,reply,&QNetworkReply::abort);return reply;
    }
};
class RequestProbe : public sidera::ResourceUpdate {
public:
    using ResourceUpdate::ResourceUpdate;
    using ResourceUpdate::fetch;
};

class FixtureUpdate:public sidera::ResourceUpdate {
public:
    using ResourceUpdate::ResourceUpdate;
    QByteArray checksums,archive,metalink,lastChanges;
    bool offline=false,corrupt=false,cancelOnDownload=false;
    int downloads=0;
    ~FixtureUpdate(){requestInterruption();wait();}
protected:
    QByteArray fetch(QNetworkAccessManager&,const QUrl& url,qint64 limit,QIODevice* output,const QByteArray& body,std::function<void(qint64)>) override {
        if(offline)throw std::runtime_error("fixture offline");
        QByteArray bytes;
        if(url.path().endsWith("apps.json"))bytes=R"([{"id":"ygopro","version":{"win32":"1.036.2-20"}}])";
        else if(url.path().contains("checksums"))bytes=checksums;
        else if(url.path().contains("metalinks") || url.path().contains("/update/update/")){bytes=metalink;lastChanges=body;}
        else {bytes=archive;++downloads;if(corrupt)bytes[0]=char(bytes[0]^1);if(cancelOnDownload)requestInterruption();}
        if(bytes.size()>limit)throw std::runtime_error("fixture response exceeds limit");
        if(output){if(output->write(bytes)!=bytes.size())throw std::runtime_error("fixture write failed");return {};}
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
            QVERIFY(query.exec("CREATE TABLE datas(id INTEGER PRIMARY KEY)"));QVERIFY(query.exec("CREATE TABLE texts(id INTEGER PRIMARY KEY)"));
            QVERIFY(query.exec("INSERT INTO datas VALUES(1)"));QVERIFY(query.exec("INSERT INTO texts VALUES(1)"));db.close();
        }
        QSqlDatabase::removeDatabase("fixture");
        for(const auto& name:{"strings.conf","lflist.conf","script/utility.lua","pics/123.jpg","pack/中文卡包.ydk"}){
            QFile file(source+"/"+name);QVERIFY(file.open(QIODevice::WriteOnly));file.write(QByteArray(name)+QByteArray::number(revision));
        }
        update.checksums.clear();QStringList files{"cards.cdb","strings.conf","lflist.conf","script/utility.lua","pics/123.jpg","pack/中文卡包.ydk"};
        for(const auto& name:files){QFile file(source+"/"+name);QVERIFY(file.open(QIODevice::ReadOnly));update.checksums+=QCryptographicHash::hash(file.readAll(),QCryptographicHash::Sha256).toHex()+"  "+name.toUtf8()+"\n";}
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
    void failedDownloadDoesNotActivateOrDamageOldResources() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"));prepareFixture(update,temp.path());execute(update);QVERIFY(update.succeeded);
        const auto first=update.resultRoot;prepareFixture(update,temp.path(),2);update.corrupt=true;execute(update);
        QVERIFY(!update.succeeded);QCOMPARE(sidera::activeResourceRoot(update.home()),first);
        QFile old(first+"/strings.conf");QVERIFY(old.open(QIODevice::ReadOnly));QCOMPARE(old.readAll(),QByteArray("strings.conf1"));
        update.offline=true;execute(update);QVERIFY(!update.succeeded);QCOMPARE(sidera::activeResourceRoot(update.home()),first);
    }
    void repairsMissingFileUsingVerifiedDownloadCache() {
        QTemporaryDir temp;FixtureUpdate update(temp.filePath("resources"),true);prepareFixture(update,temp.path());execute(update);QVERIFY(update.succeeded);
        const auto root=update.resultRoot;QVERIFY(QFile::remove(root+"/pics/123.jpg"));execute(update);
        QVERIFY2(update.succeeded,qPrintable(update.error));QVERIFY(QFileInfo::exists(root+"/pics/123.jpg"));QCOMPARE(update.downloads,1);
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
