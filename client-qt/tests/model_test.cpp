#include "card_catalog.h"
#include "app_identity.h"
#include <QSettings>
#include "client_controller.h"
#include "player_files.h"
#include "selection_session.h"
#include <QtTest>
#include <QFile>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QTemporaryDir>
#include <QTcpServer>

using namespace sidera;

class ModelTest : public QObject {
    Q_OBJECT
private:
    static void makeDatabase(const QString& path, const QString& name = QStringLiteral("青眼白龙")) {
        const QString connection = path;
        {
            auto db = QSqlDatabase::addDatabase("QSQLITE", connection);
            db.setDatabaseName(path);
            QVERIFY(db.open());
            QSqlQuery q(db);
            QVERIFY(q.exec("CREATE TABLE datas(id INTEGER,type INTEGER,atk INTEGER,def INTEGER,level INTEGER,race INTEGER,attribute INTEGER)"));
            QVERIFY(q.exec("CREATE TABLE texts(id INTEGER,name TEXT,desc TEXT)"));
            QVERIFY(q.exec("INSERT INTO datas VALUES(89631139,17,3000,2500,8,8192,16)"));
            q.prepare("INSERT INTO texts VALUES(89631139,?,?)");
            q.addBindValue(name);
            q.addBindValue(QStringLiteral("中文效果文本\n第二行"));
            QVERIFY(q.exec());
        }
        QSqlDatabase::removeDatabase(connection);
    }
private slots:
    void localDeckSurvivesRestartAndResourceSwitch() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QCoreApplication::setOrganizationName("SRDS.Tests");
        QCoreApplication::setApplicationName("LocalDeck");
        QSettings::setDefaultFormat(QSettings::IniFormat);
        QSettings::setPath(QSettings::IniFormat,QSettings::UserScope,dir.path());
        const auto user=dir.filePath("user");
        const auto source=QUrl::fromLocalFile(dir.filePath("青眼.ydk"));
        DeckList original;original.zones[0]={89631139};QString error;
        QVERIFY(original.write(source,error));
        for(const auto& name:{"first","second"}) {
            QVERIFY(QDir().mkpath(dir.filePath(name)));
            makeDatabase(dir.filePath(QString(name)+"/cards.cdb"));
        }
        const auto local=QUrl::fromLocalFile(dir.filePath("user/deck/青眼.ydk"));
        QSettings().setValue("home/deck",source);
        {
            ClientController client;client.setManagedUserRoot(user);
            QVERIFY(client.loadData(QUrl::fromLocalFile(dir.filePath("first"))));
            client.enableHome();
            auto* editor=qobject_cast<DeckDocument*>(client.deckEditor());
            QVERIFY(editor->file().isEmpty()); // 旧外部路径不能触发自动导入
            QVERIFY2(editor->open(source),qPrintable(editor->error()));
            QCOMPARE(editor->file(),local);
            QVERIFY(editor->open(source));QCOMPARE(client.deckFiles().size(),1);
            QVERIFY(editor->add(89631139));
            QVERIFY(editor->save(editor->file()));
            DeckList unchanged;QVERIFY(DeckList::read(source,unchanged,error));
            QCOMPARE(unchanged.data(),original.data());
            QVERIFY(editor->open(source));QCOMPARE(editor->title(),QStringLiteral("青眼 (2)"));
            QVERIFY(editor->open(source));QCOMPARE(client.deckFiles().size(),2);
            QVERIFY(editor->open(local));
            QCOMPARE(editor->data()["main"].toList().size(),2);
            const auto bad=QUrl::fromLocalFile(dir.filePath("invalid.ydk"));
            QFile invalid(bad.toLocalFile());QVERIFY(invalid.open(QIODevice::WriteOnly));invalid.write("invalid");invalid.close();
            QVERIFY(!editor->open(bad));QCOMPARE(editor->file(),local);QCOMPARE(client.deckFiles().size(),2);
        }
        QVERIFY(QFile::rename(source.toLocalFile(),dir.filePath("moved.ydk")));
        for(bool oldPath:{false,true}) {
            if(oldPath)QSettings().setValue("home/deck",source);
            ClientController restored;restored.setManagedUserRoot(user);
            QVERIFY(restored.loadData(QUrl::fromLocalFile(dir.filePath("second"))));
            restored.enableHome();
            const auto editor=qobject_cast<DeckDocument*>(restored.deckEditor());
            QCOMPARE(editor->file(),local);
            QCOMPARE(editor->data()["main"].toList().size(),2);
            QCOMPARE(QSettings().value("home/deck").toUrl(),local);
        }
    }
    void localSaveAsAndReplayLibrary() {
        QTemporaryDir dir;QVERIFY(dir.isValid());
        const auto root=dir.filePath("user");
        const auto exported=QUrl::fromLocalFile(dir.filePath("new.ydk"));
        ClientController client;client.setManagedUserRoot(root);
        auto* editor=qobject_cast<DeckDocument*>(client.deckEditor());
        QVERIFY(editor->save(exported));
        QVERIFY(QFile::exists(exported.toLocalFile()));
        QCOMPARE(editor->file().toLocalFile(),dir.filePath("user/deck/new.ydk"));
        const auto replay=QUrl::fromLocalFile(dir.filePath("测试.yrp"));
        QString error;
        for(int i=1;i<=2;++i) {
            QFile file(replay.toLocalFile());QVERIFY(file.open(QIODevice::WriteOnly));
            file.write(QByteArray(100,char(i)));
            QVERIFY(file.setFileTime(QDateTime(QDate(2025,8,i),QTime(12,0)),QFileDevice::FileModificationTime));
            file.close();
            const auto local=keepPlayerFile(client.replayDirectory().toLocalFile(),replay,"yrp",error);
            QVERIFY2(!local.isEmpty(),qPrintable(error));
            QCOMPARE(keepPlayerFile(client.replayDirectory().toLocalFile(),replay,"yrp",error),local);
        }
        QVERIFY(QDir().mkpath(dir.filePath("user/replay/旧版")));
        QVERIFY(QFile::copy(replay.toLocalFile(),dir.filePath("user/replay/旧版/archive.yrp3d")));
        ClientController restored;restored.setManagedUserRoot(root);
        const auto files=restored.replayFiles();
        QCOMPARE(files.size(),2);
        QCOMPARE(files.first().toMap()["name"].toString(),QStringLiteral("测试 (2)"));
        QCOMPARE(files.last().toMap()["modified"].toString(),QString("2025-08-01 12:00"));
        const auto blocked=dir.filePath("blocked");
        QFile obstacle(blocked);QVERIFY(obstacle.open(QIODevice::WriteOnly));obstacle.close();
        QVERIFY(keepPlayerFile(blocked,replay,"yrp",error).isEmpty());QVERIFY(!error.isEmpty());
    }
    void legacyProfileMigratesOnceWithoutReplacingNewData() {
        QTemporaryDir dir;QSettings previous(dir.filePath("old.ini"),QSettings::IniFormat),current(dir.filePath("new.ini"),QSettings::IniFormat);
        previous.setValue("home/deck","old.ydk");QDir().mkpath(dir.filePath("old"));
        QFile old(dir.filePath("old/mycard-session.bin"));QVERIFY(old.open(QIODevice::WriteOnly));old.write("opaque-encrypted-fixture");old.close();
        QVERIFY(migrateLegacyProfile(previous,current,dir.filePath("old"),dir.filePath("new")));
        QCOMPARE(current.value("home/deck").toString(),QString("old.ydk"));
        QFile saved(dir.filePath("new/mycard-session.bin"));QVERIFY(saved.open(QIODevice::ReadOnly));QCOMPARE(saved.readAll(),QByteArray("opaque-encrypted-fixture"));saved.close();
        QVERIFY(QFile::exists(old.fileName()));QVERIFY(saved.remove());current.setValue("home/deck","new.ydk");
        QVERIFY(migrateLegacyProfile(previous,current,dir.filePath("old"),dir.filePath("new")));
        QVERIFY(!QFile::exists(saved.fileName()));QCOMPARE(current.value("home/deck").toString(),QString("new.ydk"));
        // 已有新账号文件时首次迁移也不能覆盖。
        current.remove("migration/sideraYgoV1");QVERIFY(saved.open(QIODevice::WriteOnly));saved.write("new-account");saved.close();
        QVERIFY(migrateLegacyProfile(previous,current,dir.filePath("old"),dir.filePath("new")));
        QVERIFY(saved.open(QIODevice::ReadOnly));QCOMPARE(saved.readAll(),QByteArray("new-account"));
    }
    void consecutiveBrandMigrationKeepsNewestAccountAndLogout() {
        QTemporaryDir dir;
        QSettings original(dir.filePath("original.ini"),QSettings::IniFormat),intermediate(dir.filePath("intermediate.ini"),QSettings::IniFormat);
        const auto originalDir=dir.filePath("original"),intermediateDir=dir.filePath("intermediate");
        QDir().mkpath(originalDir);QDir().mkpath(intermediateDir);
        original.setValue("home/deck","original.ydk");
        QFile old(QDir(originalDir).filePath("mycard-session.bin"));QVERIFY(old.open(QIODevice::WriteOnly));old.write("original-cipher");old.close();
        // 没有使用过中间版本时，直接从最早版本继承。
        QSettings direct(dir.filePath("direct.ini"),QSettings::IniFormat);
        QVERIFY(migratePreviousProfiles(original,intermediate,direct,originalDir,intermediateDir,dir.filePath("direct")));
        QCOMPARE(direct.value("home/deck").toString(),QString("original.ydk"));
        QFile directFile(dir.filePath("direct/mycard-session.bin"));QVERIFY(directFile.open(QIODevice::ReadOnly));QCOMPARE(directFile.readAll(),QByteArray("original-cipher"));directFile.close();
        intermediate.setValue("home/deck","intermediate.ydk");intermediate.setValue("migration/ygoproQuickV1",true);
        QFile middle(QDir(intermediateDir).filePath("mycard-session.bin"));QVERIFY(middle.open(QIODevice::WriteOnly));middle.write("intermediate-cipher");middle.close();
        QSettings current(dir.filePath("current.ini"),QSettings::IniFormat);
        QVERIFY(migratePreviousProfiles(original,intermediate,current,originalDir,intermediateDir,dir.filePath("current")));
        QCOMPARE(current.value("home/deck").toString(),QString("intermediate.ydk"));
        QFile newest(dir.filePath("current/mycard-session.bin"));QVERIFY(newest.open(QIODevice::ReadOnly));QCOMPARE(newest.readAll(),QByteArray("intermediate-cipher"));newest.close();
        // 在最终品牌退出后不重新导入仍存在的中间账号。
        QVERIFY(newest.remove());QVERIFY(migratePreviousProfiles(original,intermediate,current,originalDir,intermediateDir,dir.filePath("current")));
        QVERIFY(!QFile::exists(newest.fileName()));
        // 中间版本已经退出，即使旧版本仍有密文，也不能把旧账号复活。
        QVERIFY(middle.remove());intermediate.remove("home/deck");
        QSettings loggedOut(dir.filePath("logout.ini"),QSettings::IniFormat);
        QVERIFY(migratePreviousProfiles(original,intermediate,loggedOut,originalDir,intermediateDir,dir.filePath("logout")));
        QVERIFY(!QFile::exists(dir.filePath("logout/mycard-session.bin")));QVERIFY(!loggedOut.contains("home/deck"));
        QVERIFY(QFile::exists(old.fileName()));
    }
    void deckBoxColorFollowsSummoningAndMainDeckTies() {
        // 测试编号本身用作卡片类型，隔离卡库和图片加载。
        const auto type=[](quint32 value){return value;};DeckList deck;
        QCOMPARE(deck.boxKind(type),QString("normal"));
        deck.zones[0]={17};QCOMPARE(deck.boxKind(type),QString("normal"));
        deck.zones[0]={4,17};QCOMPARE(deck.boxKind(type),QString("trap"));
        deck.zones[0]={2,4};QCOMPARE(deck.boxKind(type),QString("spell"));
        deck.zones[0]={33,2,4};QCOMPARE(deck.boxKind(type),QString("effect"));
        deck.zones[0]={0x81,0x81};deck.zones[1]={0x2041,0x41};
        QCOMPARE(deck.boxKind(type),QString("ritual"));
        deck.zones[1].append(0x41);QCOMPARE(deck.boxKind(type),QString("fusion"));
        deck.zones[0]={0x1000021,0x1000021};deck.zones[1]={0x4000001,0x4000001};
        deck.zones[2].fill(0x41,15);QCOMPARE(deck.boxKind(type),QString("pendulum"));
        deck.zones[0]={33};deck.zones[1]={0x2001,0x2001,0x800001};QCOMPARE(deck.boxKind(type),QString("synchro"));
        deck.zones[1]={0x800001,0x800001,0x4000001};QCOMPARE(deck.boxKind(type),QString("xyz"));
        deck.zones[1]={0x4000001};QCOMPARE(deck.boxKind(type),QString("link"));
    }
    void decksSortByModificationAndChooseDatedBanlist() {
        QTemporaryDir root;QVERIFY(root.isValid());makeDatabase(root.filePath("cards.cdb"));QDir().mkpath(root.filePath("deck"));
        const auto old=root.filePath("deck/z-old.ydk"),recent=root.filePath("deck/a-new.ydk");
        for(const auto& path:{old,recent}) {QFile file(path);QVERIFY(file.open(QIODevice::ReadWrite));file.write("#main\n89631139\n#extra\n!side\n");QVERIFY(file.setFileTime(QDateTime(QDate(path==old?2025:2026,8,2),QTime(12,0)),QFileDevice::FileModificationTime));}
        QFile lists(root.filePath("lflist.conf"));QVERIFY(lists.open(QIODevice::WriteOnly));lists.write("!2026.10\n89631139 0\n!2026.7 TCG\n89631139 1\n!2026.7\n89631139 2\n!2025.7\n89631139 3\n");lists.close();
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root.path())));
        const auto files=client.deckFiles();QCOMPARE(files.size(),2);QCOMPARE(files[0].toMap()["name"].toString(),QString("a-new"));QVERIFY(files[0].toMap()["displayName"].toString().contains("2026-08-02"));
        auto* editor=qobject_cast<DeckDocument*>(client.deckEditor());QVERIFY(editor->open(QUrl::fromLocalFile(recent)));QCOMPARE(editor->banlistIndex(),2);QCOMPARE(editor->cardLimit(89631139),2);
        QVERIFY(!editor->fileTimes()["modified"].toString().isEmpty());QVERIFY(editor->open(QUrl::fromLocalFile(old)));QCOMPARE(editor->banlistIndex(),3);
        const auto before=editor->file();const auto preview=client.previewDeck(QUrl::fromLocalFile(recent));
        QCOMPARE(preview.size(),3);QCOMPARE(preview[0].toMap()["cards"].toList().size(),1);
        QCOMPARE(editor->file(),before);QCOMPARE(files[0].toMap()["boxKind"].toString(),QString("normal"));
    }
    void savingDraftDuringSideDeckingDoesNotOverwriteMatchDeck() {
        QTemporaryDir dir;DeckDocument doc;doc.cardInfo=[](quint32 id){return QVariantMap{{"name",QString::number(id)},{"type",17}};};
        QVERIFY(doc.add(1));DeckList match;match.zones[0]={2};doc.beginSide(match);
        QVERIFY(doc.hasUnsavedDraft());const auto current=doc.data();
        QVERIFY(!doc.saveDraft(QUrl::fromLocalFile(dir.filePath("missing/deck.ydk"))));QVERIFY(doc.hasUnsavedDraft());
        const auto file=QUrl::fromLocalFile(dir.filePath("draft.ydk"));QVERIFY(doc.saveDraft(file));
        QVERIFY(!doc.hasUnsavedDraft());QCOMPARE(doc.data(),current);QVERIFY(doc.siding());
        DeckList saved;QString error;QVERIFY(DeckList::read(file,saved,error));QCOMPARE(saved.zones[0],QVector<quint32>{1});
        doc.endSide();QCOMPARE(doc.data(),saved.data());QVERIFY(!doc.dirty());QCOMPARE(doc.file(),file);
    }
    void deckLimitsCountAliasesAcrossAllSectionsAndKeepDraftsSavable() {
        DeckDocument doc;doc.cardInfo=[](quint32 id){return QVariantMap{{"name",QStringLiteral("卡%1").arg(id)},{"type",id==3?0x2001:17},{"alias",id==2?1:0}};};
        doc.setBanlists({QVariantMap{{"name","test"},{"limits",QVariantMap{{"1",1},{"3",0}}}},QVariantMap{{"name","unlimited"}}});
        QCOMPARE(doc.cardLimit(2),1);QCOMPARE(doc.cardLimit(3),0);
        QVERIFY(doc.add(1));QVERIFY(doc.add(2,2));QVERIFY(doc.add(3));
        const auto problems=doc.problems().join('\n');QVERIFY(problems.contains(QStringLiteral("合计 2 张，限 1 张")));QVERIFY(problems.contains(QStringLiteral("限 0 张")));
        QTemporaryDir dir;QVERIFY(doc.save(QUrl::fromLocalFile(dir.filePath("draft.ydk"))));
        doc.setBanlistIndex(1);QCOMPARE(doc.cardLimit(2),3);QCOMPARE(doc.problems().size(),1);QVERIFY(!doc.dirty());
        QVERIFY(doc.add(1,2));QVERIFY(doc.add(2,2));QVERIFY(doc.problems().join('\n').contains(QStringLiteral("合计 4 张，限 3 张")));
    }
    void banlistLoaderKeepsLimitsAndOriginalHash() {
        QTemporaryDir dir;makeDatabase(dir.filePath("cards.cdb"));QFile file(dir.filePath("lflist.conf"));QVERIFY(file.open(QIODevice::WriteOnly));
        file.write("!Test\n89631139 1\n100 0\n101 2\n102 3\n!Other\n100 2\n");file.close();
        ClientController c;QVERIFY(c.loadData(QUrl::fromLocalFile(dir.path())));const auto lists=c.banlists();QCOMPARE(lists.size(),3);
        const auto limits=lists[0].toMap()["limits"].toMap();QCOMPARE(limits.size(),3);QCOMPARE(limits["89631139"].toInt(),1);
        quint32 hash=0x7dfcee6a;for(const auto pair: {qMakePair(89631139u,1),qMakePair(100u,0),qMakePair(101u,2)})hash^=((pair.first<<18)|(pair.first>>14))^((pair.first<<(27+pair.second))|(pair.first>>(5-pair.second)));
        QCOMPARE(lists[0].toMap()["hash"].toUInt(),hash);QCOMPARE(lists[1].toMap()["limits"].toMap().size(),1);
    }
    void advancedDeckSearchSeparatesUnknownStatsLinksAndPendulumScales() {
        QTemporaryDir dir;const auto path=dir.filePath("cards.cdb");makeDatabase(path);
        {
            auto db=QSqlDatabase::addDatabase("QSQLITE","search-stats");db.setDatabaseName(path);QVERIFY(db.open());QSqlQuery q(db);
            QVERIFY(q.exec("INSERT INTO datas VALUES(1,67108865,2300,0,3,8192,16),(2,16777249,1800,1000,134283268,8192,16),(3,33,-2,-2,1,8192,16),(4,2,0,0,0,0,0)"));
            QVERIFY(q.exec("INSERT INTO texts VALUES(1,'link',''),(2,'pendulum',''),(3,'unknown',''),(4,'spell','')"));
        }
        QSqlDatabase::removeDatabase("search-stats");CardCatalog c;QString error;QVERIFY(c.load(dir.path(),&error));
        QCOMPARE(c.deckSearch("",{{"attackMin",2000},{"attackMax",2400}}).size(),1);
        QVERIFY(c.deckSearch("link",{{"defenseMin",0}}).isEmpty());QVERIFY(c.deckSearch("spell",{{"attackMin",0}}).isEmpty());
        QCOMPARE(c.deckSearch("",{{"attackUnknown",true}}).size(),1);QVERIFY(c.deckSearch("unknown",{{"attackMin",0}}).isEmpty());
        QCOMPARE(c.deckSearch("",{{"scale",8}}).size(),1);QCOMPARE(c.deckSearch("",{{"scale",1}}).size(),1);
        QVERIFY(c.deckSearch("",{{"scale",0}}).isEmpty());QVERIFY(c.deckSearch("",{{"attackMin",3000},{"attackMax",1000}}).isEmpty());
    }
    void expansionStringFilesMatchOriginalLoadingRules() {
        QTemporaryDir dir;makeDatabase(dir.filePath("cards.cdb"));
        QVERIFY(QDir(dir.path()).mkpath("expansions"));
        const auto write=[&](const QString& path,const QByteArray& data) {
            QFile file(dir.filePath(path));QVERIFY(file.open(QIODevice::WriteOnly));
            QCOMPARE(file.write(data),data.size());
        };
        write("strings.conf","!system 1605 base\n!counter 1234 base counter\n");
        write("expansions/test-strings.conf","!system 1605 expansion\n!system 2000 extra prompt\n!counter 1234 expansion counter\n!victory 42 extra victory\n");
        write("expansions/ignored.txt","!system 1605 wrong\n");
        CardCatalog catalog;QString error;QVERIFY(catalog.load(dir.path(),&error));
        QCOMPARE(catalog.description(1605),QStringLiteral("expansion"));
        QCOMPARE(catalog.description(2000),QStringLiteral("extra prompt"));
        QCOMPARE(catalog.counterName(0x1234),QStringLiteral("expansion counter"));
        QCOMPARE(catalog.victoryReason(0x42),QStringLiteral("extra victory"));
        QFile::remove(dir.filePath("expansions/test-strings.conf"));
        QVERIFY(catalog.load(dir.path(),&error));
        QCOMPARE(catalog.description(1605),QStringLiteral("base"));
        QVERIFY(catalog.description(2000).isEmpty());
    }
    void deckEditingPreservesFilesAndDraftAcrossSideDecking() {
        QTemporaryDir dir;DeckDocument doc;
        doc.cardInfo=[](quint32 code){return QVariantMap{{"name",QString::number(code)},{"type",code==2?0x2001:code==4?0x4001:17}};};
        QVERIFY(doc.add(1));QVERIFY(doc.add(2));QVERIFY(doc.add(3,2));QVERIFY(!doc.add(4));
        QVERIFY(!doc.move(1,0,0));
        const auto file=QUrl::fromLocalFile(dir.filePath("deck.ydk"));QVERIFY(doc.save(file));QVERIFY(!doc.dirty());
        DeckList original;QString error;QVERIFY(DeckList::read(file,original,error));
        QCOMPARE(original.zones[0],QVector<quint32>{1});QCOMPARE(original.zones[1],QVector<quint32>{2});
        QVERIFY(doc.add(5));const auto draft=doc.data();
        doc.beginSide(original);QVERIFY(doc.sideValid());QVERIFY(!doc.add(6));QVERIFY(!doc.remove(0,0));QVERIFY(!doc.save(file));
        QVERIFY(doc.move(0,0,2));QVERIFY(!doc.sideValid());QVERIFY(doc.move(2,0,0));QVERIFY(doc.sideValid());
        QCOMPARE(doc.data()["main"].toList(),QVariantList{3u});doc.resetSide();QCOMPARE(doc.data(),original.data());
        doc.endSide();QCOMPARE(doc.data(),draft);QVERIFY(doc.dirty());QCOMPARE(doc.file(),file);
        QFile broken(dir.filePath("broken.ydk"));QVERIFY(broken.open(QIODevice::WriteOnly));broken.write("#main\n123\ninvalid\n");broken.close();
        QVERIFY(!doc.open(QUrl::fromLocalFile(broken.fileName())));QCOMPARE(doc.data(),draft);
        QVERIFY(doc.open(file));QCOMPARE(doc.data(),original.data());
        // 未收录卡号也应无损保存；不会借编辑器静默删除用户卡组中的卡。
        original.zones[2].append(4294967294u);QVERIFY(original.write(file,error));
        QVERIFY(doc.open(file));QVERIFY(doc.save(file));DeckList reread;QVERIFY(DeckList::read(file,reread,error));QCOMPARE(reread.data(),original.data());
        DeckList changed=original;changed.zones[2][0]=99;QVERIFY(!changed.validate(&original).isEmpty());
    }
    void deckSearchCombinesFilters() {
        QTemporaryDir dir;makeDatabase(dir.filePath("cards.cdb"));CardCatalog c;QString error;QVERIFY(c.load(dir.path(),&error));
        QCOMPARE(c.deckSearch("青眼",{{"type",1},{"race",8192},{"attribute",16},{"level",8}}).size(),1);
        QVERIFY(c.deckSearch("青眼",{{"attribute",32}}).isEmpty());
        QVERIFY(c.deckSearch("第二行",{}).isEmpty());QCOMPARE(c.deckSearch("第二行",{{"effects",true}}).size(),1);
    }
    void deckSortUsesLegacyTypeAndLevelOrder() {
        DeckDocument doc;doc.cardInfo=[](quint32 code){return QVariantMap{{"name",QString::number(code)},{"type",code==1?2:code==2?4:17},{"level",code==3?4:8}};};
        for(auto code:{1u,3u,2u,4u})QVERIFY(doc.add(code));doc.sort();
        QCOMPARE(doc.data()["main"].toList(),(QVariantList{4u,3u,1u,2u}));
    }
    void cardDeclarationFiltersTokensAliasesAndServerExpressions() {
        QTemporaryDir dir;const auto path=dir.filePath("cards.cdb");makeDatabase(path);
        {
            auto db=QSqlDatabase::addDatabase("QSQLITE","declaration-data");db.setDatabaseName(path);QVERIFY(db.open());QSqlQuery q(db);
            QVERIFY(q.exec("ALTER TABLE datas ADD COLUMN alias INTEGER DEFAULT 0"));
            QVERIFY(q.exec("ALTER TABLE datas ADD COLUMN setcode INTEGER DEFAULT 0"));
            QVERIFY(q.exec("UPDATE datas SET setcode=12324"));
            for(int id:{1,2}) {
                QVERIFY(q.exec(QString("INSERT INTO datas SELECT %1,%2,atk,def,level,race,attribute,%3,setcode FROM datas WHERE id=89631139").arg(id).arg(id==1?16401:17).arg(id==2?89631139:0)));
                QVERIFY(q.exec(QString("INSERT INTO texts VALUES(%1,'同名测试','')").arg(id)));
            }
        }
        QSqlDatabase::removeDatabase("declaration-data");CardCatalog c;QString error;QVERIFY(c.load(dir.path(),&error));
        QVERIFY(c.declarable(89631139,{1,0x40000102u}));
        QVERIFY(!c.declarable(89631139,{2,0x40000102u}));
        QVERIFY(c.declarable(89631139,{8192,0x40000103u,16,0x40000104u,0x40000004u}));
        QVERIFY(c.declarable(89631139,{0x1024,0x40000101u}));
        QVERIFY(!c.declarable(89631139,{0x4024,0x40000101u}));
        QVERIFY(c.declarable(89631139,{89631139,0x40000100u}));
        QVERIFY(!c.declarable(89631139,{1,0,0x40000003u}));
        QVERIFY(!c.declarable(89631139,{0x40000004u}));
        QVERIFY(!c.declarable(1,{1}));QVERIFY(!c.declarable(2,{1}));
        QCOMPARE(c.declarationSearch("",{1}).size(),1);
    }
    void missingEffectDescriptionDoesNotExposeWireId() {
        QTemporaryDir dir;makeDatabase(dir.filePath("cards.cdb"));
        CardCatalog catalog;QString error;QVERIFY(catalog.load(dir.path(),&error));
        QVERIFY(catalog.description(196259664).isEmpty());
    }
    void liveDetailsUseCurrentValuesAndCounterNames() {
        QTemporaryDir dir;
        makeDatabase(dir.filePath("cards.cdb"));
        QFile strings(dir.filePath("strings.conf"));
        QVERIFY(strings.open(QIODevice::WriteOnly));
        strings.write(QStringLiteral("!system 1014 光\n!system 1015 暗\n!system 1020 战士\n!system 1033 龙\n!counter 10 基础指示物\n").toUtf8());
        strings.close();
        QVERIFY(QDir(dir.path()).mkdir("expansions"));
        QFile expansion(dir.filePath("expansions/strings.conf"));
        QVERIFY(expansion.open(QIODevice::WriteOnly));
        expansion.write(QStringLiteral("!counter 10 测试指示物\n").toUtf8());
        expansion.close();
        CardCatalog catalog;QString error;
        QVERIFY(catalog.load(dir.path(),&error));
        QCOMPARE(catalog.counterName(0x10),QStringLiteral("测试指示物"));
        QCOMPARE(catalog.counterName(0x11),QStringLiteral("指示物 0x11"));
        ClientController c;
        QVERIFY(c.loadData(QUrl::fromLocalFile(dir.path())));
        c.inspectCode(89631139);
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        QVERIFY(c.duelSession().join("127.0.0.1",server.serverPort(),"tester","",false));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        QByteArray start=QByteArray::fromHex("040005");
        wire::u32(start,8000);wire::u32(start,8000);
        for(int i=0;i<4;++i)wire::u16(start,0);
        peer->write(wire::packet(0x12,QByteArray(20,'\0'))+wire::packet(0x13,QByteArray(1,'\0'))+wire::packet(1,start));
        QTRY_VERIFY(c.liveMode());
        QVERIFY(c.detail().isEmpty()); // 联机后不残留预览/搜索卡片。
        QByteArray move(1,char(50));wire::u32(move,89631139);
        move+=QByteArray::fromHex("0000000000040001");wire::u32(move,0);
        QByteArray record;wire::u32(record,0x40|0x80|0x100|0x200|0x20000);
        for(quint32 value:{32u,1u,3500u,2000u,1u,0x00030010u})wire::u32(record,value);
        QByteArray query=QByteArray::fromHex("07000400");wire::u32(query,record.size()+4);query+=record;
        peer->write(wire::packet(1,move)+wire::packet(1,query));
        QTRY_COMPARE(c.scene()["ownMonsters"].toList()[0].toMap()["attack"].toInt(),3500);
        const auto card=c.scene()["ownMonsters"].toList()[0].toMap();
        c.hoverCard(card["instance"].toInt());
        QCOMPARE(c.detail()["race"].toString(),QStringLiteral("战士"));
        QCOMPARE(c.detail()["attribute"].toString(),QStringLiteral("暗"));
        QCOMPARE(c.detail()["stats"].toString(),QStringLiteral("ATK 3500 / DEF 2000"));
        QCOMPARE(c.detail()["changesText"].toString(),QStringLiteral("战士 · 暗"));
        peer->write(wire::packet(1,QByteArray::fromHex("070004000c0000008000000000200000")));
        QTRY_COMPARE(c.detail()["changesText"].toString(),QStringLiteral("暗"));
        peer->write(wire::packet(1,QByteArray::fromHex("070004000c0000004000000010000000")));
        QTRY_COMPARE(c.detail()["changesText"].toString(),QString());
        QCOMPARE(c.detail()["counterText"].toString(),QStringLiteral("测试指示物：3"));
        // 隐藏更新必须一并清除数值、指示物和已悬停的详情。
        peer->write(wire::packet(1,QByteArray::fromHex("070004000800000000000000")));
        QTRY_COMPARE(c.detail()["code"].toUInt(),0u);
        QVERIFY(!c.detail().contains("counterText"));
        QVERIFY(!c.detail().contains("changesText"));
        QVERIFY(!c.detail().contains("stats"));
        QByteArray graveMove(1,char(50));wire::u32(graveMove,89631139);
        graveMove+=QByteArray::fromHex("0004000100100001");wire::u32(graveMove,0);
        peer->write(wire::packet(1,graveMove));
        QTRY_COMPARE(c.scene()["ownGrave"].toList().size(),1);
        QCOMPARE(c.scene()["ownGrave"].toList()[0].toMap()["name"].toString(),QStringLiteral("青眼白龙"));
        QVERIFY(c.scene()["ownMonsters"].toList()[0].toMap()["empty"].toBool());
    }
    void selectionBoundsAndInstances() {
        SelectionSession s;
        QVERIFY(s.begin({11, 12, 13}, 2, 2));
        QVERIFY(!s.canConfirm());
        QVERIFY(!s.toggle(99));
        QVERIFY(!s.confirm());
        QVERIFY(s.toggle(12));
        QVERIFY(!s.canConfirm());
        QVERIFY(s.toggle(11));
        QVERIFY(s.canConfirm());
        QVERIFY(!s.toggle(13));
        const auto result = s.confirm();
        QVERIFY(result.has_value());
        QVERIFY(*result == std::vector<int>({11, 12}));
        QVERIFY(!s.active());
        QVERIFY(!s.confirm());
    }
    void selectionCancellationAndInvalidRequests() {
        SelectionSession s;
        QVERIFY(s.begin({1, 2}, 1, 2));
        QVERIFY(s.toggle(1));
        QVERIFY(s.toggle(1));
        QCOMPARE(s.count(), 0);
        QVERIFY(!s.begin({1, 1}, 1, 2));
        QVERIFY(!s.active());
        QVERIFY(!s.begin({1}, 2, 2));
        QVERIFY(!s.begin({1}, -1, 1));
        QVERIFY(s.begin({}, 0, 0));
        QVERIFY(s.confirm().has_value());
    }
    void missingDatabaseIsNotCreated() {
        QTemporaryDir dir;
        CardCatalog catalog;
        QString error;
        QVERIFY(!catalog.load(dir.path(), &error));
        QVERIFY(!error.isEmpty());
        QVERIFY(!QFile::exists(dir.filePath("cards.cdb")));
    }
    void catalogReadOnlyAndSearch() {
        QTemporaryDir dir;
        const auto path = dir.filePath("cards.cdb");
        makeDatabase(path);
        QFile file(path);
        QVERIFY(file.open(QIODevice::ReadOnly));
        const auto original = file.readAll();
        file.close();
        CardCatalog catalog;
        QString error;
        QVERIFY2(catalog.load(dir.path(), &error), qPrintable(error));
        QCOMPARE(catalog.size(), 1);
        QCOMPARE(catalog.card(89631139).value("name").toString(), QStringLiteral("青眼白龙"));
        QCOMPARE(catalog.search(QStringLiteral("白龙")).size(), 1);
        QCOMPARE(catalog.search("89631139").size(), 1);
        QCOMPARE(catalog.search("' OR 1=1 --").size(), 0);
        QCOMPARE(catalog.search("", 0).size(), 0);
        QVERIFY(file.open(QIODevice::ReadOnly));
        QCOMPARE(file.readAll(), original);
    }
    void expansionOverridesAndMalformedDatabase() {
        QTemporaryDir dir;
        makeDatabase(dir.filePath("cards.cdb"));
        QVERIFY(QDir(dir.path()).mkdir("expansions"));
        makeDatabase(dir.filePath("expansions/update.cdb"), QStringLiteral("更新名称"));
        CardCatalog catalog;
        QString error;
        QVERIFY(catalog.load(dir.path(), &error));
        QCOMPARE(catalog.card(89631139).value("name").toString(), QStringLiteral("更新名称"));
        QFile malformed(dir.filePath("expansions/broken.cdb"));
        QVERIFY(malformed.open(QIODevice::WriteOnly));
        malformed.write("not sqlite");
        malformed.close();
        QVERIFY(!catalog.load(dir.path(), &error));
        QCOMPARE(catalog.size(), 0);
        QVERIFY(!error.isEmpty());
    }
    void controllerHiddenCardsAndSameNameSelection() {
        QTemporaryDir dir;
        makeDatabase(dir.filePath("cards.cdb"));
        ClientController c;
        QVERIFY(c.loadData(QUrl::fromLocalFile(dir.path())));
        c.activateCard(105);
        QCOMPARE(c.detail().value("code").toUInt(), 0u);
        QVERIFY(c.detail().value("image").toString().isEmpty());
        QCOMPARE(c.detail().value("known").toBool(), false);
        const auto hidden = c.scene().value("opponentHand").toList();
        for(const auto& entry : hidden) {
            QCOMPARE(entry.toMap().value("code").toUInt(), 0u);
            QVERIFY(entry.toMap().value("image").toString().isEmpty());
        }
        c.beginSelection();
        c.activateCard(33);
        QCOMPARE(c.selectedCount(), 0);
        c.activateCard(12);
        c.activateCard(11);
        QCOMPARE(c.selectedCount(), 2);
        QVERIFY(c.canConfirm());
        QVERIFY(c.confirmSelection());
        QVERIFY(!c.selecting());
        QVERIFY(c.feedback().contains(QStringLiteral("青眼白龙、青眼白龙")));
        c.beginSelection();
        c.activateCard(11);
        c.cancelSelection();
        QCOMPARE(c.selectedCount(), 0);
        QVERIFY(!c.canConfirm());
    }
};

QTEST_GUILESS_MAIN(ModelTest)
#include "model_test.moc"
