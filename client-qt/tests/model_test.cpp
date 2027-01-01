#include "picture_pack_fixture.h"
#include "mycard_library_fixture.h"
#include "card_catalog.h"
#include "app_identity.h"
#include <QSettings>
#include <QCryptographicHash>
#include "client_controller.h"
#include "player_files.h"
#include "replay_setup.h"
#include "replay_events.h"
#include "selection_session.h"
#include <QtTest>
#include <QFile>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QTemporaryDir>
#include <QTcpServer>
#include <QTcpSocket>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>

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
    void tagReplayFormat() {
        QByteArray raw="yrp1";
        for(int n:{0x1362,18,7,0,0,0,0})wire::u32(raw,n);
        for(const auto* name:{"A","B","C","D"})raw+=wire::utf16(name,20);
        for(int n:{8000,1,1,0x50020})wire::u32(raw,n);
        for(int id:{10,20,40,30})for(int n:{1,id,1,id+1})wire::u32(raw,n);
        for(const auto& bytes:{raw,compressedReplay(raw)}) {
            const auto setup=parseReplaySetup(bytes);
            QVERIFY(setup.tag);
            QCOMPARE(setup.players(),(QJsonArray{"A","B","C","D"}));
            QCOMPARE(setup.recordedWinner(),-1);
            const int ids[]={10,40,20,30};
            for(int i=0;i<4;++i) {
                QCOMPARE(setup.decks[i][0].value(0),quint32(ids[i]));
                QCOMPARE(setup.decks[i][1].value(0),quint32(ids[i]+1));
            }
            QVERIFY(setup.actions.isEmpty());
        }
        QVERIFY_THROWS_EXCEPTION(wire::Error,parseReplaySetup(raw.chopped(1)));
        raw[32+4*40+12]=0;
        QVERIFY_THROWS_EXCEPTION(wire::Error,parseReplaySetup(raw));
    }
    void replayEventFileBoundaries() {
        const auto initial=QByteArray::fromHex("040005401f0000401f00000200000002000000");
        const auto own=QByteArray::fromHex("5a000165000000"),hidden=QByteArray::fromHex("5a010100000000");
        const auto turn=QByteArray::fromHex("2800"),win=QByteArray::fromHex("050101");
        QByteArray yrp="yrp1";
        for(int x:{0x1362,16,7,0,0,0,0})wire::u32(yrp,x);
        yrp+=wire::utf16("A",20)+wire::utf16("B",20);
        for(int x:{8000,1,1,5<<16,2,100,101,0,2,200,201,0})wire::u32(yrp,x);
        yrp+=QByteArray::fromHex("0101");
        QTemporaryDir dir;QVERIFY(dir.isValid());
        const auto library=dir.filePath("replay");
        QVERIFY(QDir().mkpath(library));
        const auto file=dir.filePath("replay/events.yrp");
        auto write=[&](const QByteArray& data) {
            QFile f(file);QVERIFY(f.open(QIODevice::WriteOnly));QCOMPARE(f.write(data),data.size());
        };
        write(yrp);QVERIFY(replayEventCache(file).isEmpty());
        QCOMPARE(readReplaySetup(file).actions,QByteArray::fromHex("0101"));
        ReplayIndex index(nullptr);CardCatalog catalog;
        rememberReplayWinner(library,file,0);
        index.scan(library,catalog);QTRY_VERIFY(!index.busy());
        QCOMPARE(index.get(0).value("winner",-1).toInt(),0);
        QVERIFY(index.renameReplay(QUrl::fromLocalFile(file),"review").isEmpty());
        index.scan(library,catalog);QTRY_VERIFY(!index.busy());
        QCOMPARE(index.get(0).value("winner",-1).toInt(),0);
        QVERIFY(index.renameReplay(index.get(0)["file"].toUrl(),"events").isEmpty());
        write(yrp+QByteArray::fromHex("0101"));
        index.scan(library,catalog);QTRY_VERIFY(!index.busy());
        QCOMPARE(index.get(0).value("winner").toInt(),-1);
        ReplayEvents events;
        for(const auto& frame:{initial,own,hidden,turn})events.record(frame);
        QCOMPARE(attachReplayEvents(yrp,events),yrp); // 联机缺终局。
        const auto privateCode=QByteArray::fromHex("d4c3b211");
        for(const auto& request:{QByteArray::fromHex("0f0000010101")+privateCode+QByteArray::fromHex("00010000"),
                QByteArray::fromHex("070001000c00000001000000")+privateCode,
                QByteArray::fromHex("1f000001")+privateCode+QByteArray::fromHex("000100")})
            events.record(request);
        const auto unfinished=events;
        events.record(win);
        const auto tagged=attachReplayEvents(yrp,events);
        QVERIFY(tagged.endsWith(replayEventMagic));write(tagged);
        QCOMPARE(replayEventWinner(parseReplaySetup(tagged),tagged),1);
        index.scan(library,catalog);QTRY_VERIFY(!index.busy());
        QCOMPARE(index.get(0).value("winner",-1).toInt(),1);
        ReplaySetup result;
        for(auto value:{QJsonValue(-1),QJsonValue(3),QJsonValue(0.5),QJsonValue("0")}) {
            result.room["winner"]=value;
            QCOMPARE(result.recordedWinner(),-1);
        }
        const auto cache=replayEventCache(file);
        QVERIFY(!cache.isEmpty());QVERIFY(!cache.contains(privateCode));
        QCOMPARE(readReplaySetup(file).actions,parseReplaySetup(yrp).actions);
        QCOMPARE(attachReplayEvents(tagged,events),tagged);
        const auto start=tagged.indexOf(replayEventMagic);
        QVERIFY(start>32);
        // 篡改正文下的随机种子、摘要、包体、标记、尾部长度和截断均应放弃缓存。
        for(qsizetype pos:QList<qsizetype>{12,start,start+8,tagged.size()-13,tagged.size()-1}) {
            auto broken=tagged;broken[pos]^=1;write(broken);
            QVERIFY(replayEventCache(file).isEmpty());
            QCOMPARE(replayEventWinner(parseReplaySetup(broken),broken),-1);
            QCOMPARE(readReplaySetup(file).actions,parseReplaySetup(yrp).actions);
        }
        auto oversized=tagged;qToLittleEndian<quint32>(0xffffffffu,oversized.data()+oversized.size()-12);
        write(oversized);QVERIFY(replayEventCache(file).isEmpty());
        // 外部文件可以重算摘要。声明超限、无长度、双帧和截断的压缩流仍须拒绝。
        const auto compressed=tagged.mid(start+8,tagged.size()-start-8-32-12);
        for(const auto& packed:{QByteArray::fromHex("28b52ffda001000800010000"),
                QByteArray::fromHex("28b52ffd0000010000"),compressed+compressed,compressed.chopped(1)}) {
            const auto base=tagged.first(start);
            const auto digest=QCryptographicHash::hash(base+packed,QCryptographicHash::Sha256);
            const auto section=replayEventMagic+packed+digest;
            write(base+section+wire::integer(section.size())+replayEventMagic);
            QVERIFY(replayEventCache(file).isEmpty());
            QCOMPARE(readReplaySetup(file).actions,parseReplaySetup(yrp).actions);
        }
        write(tagged.chopped(17));QVERIFY(replayEventCache(file).isEmpty());
        write(QByteArray(replayFileLimit+1,0));QVERIFY(replayEventCache(file).isEmpty());
        for(const auto& malformed:{QByteArray::fromHex("a205"),QByteArray::fromHex("5bff00000000"),
                QByteArray::fromHex("5a00016400000000"),initial,QByteArray(3000,char(90))}) {
            auto invalid=unfinished;invalid.record(malformed);invalid.record(win);
            QCOMPARE(attachReplayEvents(yrp,invalid),yrp);
        }
        auto limit=unfinished;
        for(int n=0;n<17000;++n)limit.record(turn);
        limit.record(win);QCOMPARE(attachReplayEvents(yrp,limit),yrp);
        QVERIFY(limit.matchesOpening(parseReplaySetup(yrp)));
        auto wrongDeck=yrp;wrongDeck[32+96+8]=102;
        QCOMPARE(attachReplayEvents(wrongDeck,events),wrongDeck);
        ReplayEvents missing;
        for(const auto& frame:{initial,own,turn,win})missing.record(frame);
        QCOMPARE(attachReplayEvents(yrp,missing),yrp);
    }
    void replayEventsPracticeReset() {
        QByteArray body=wire::utf16("A",20)+wire::utf16("B",20);
        for(int x:{8000,1,1,5<<16,2,100,101,0,2,200,201,0})wire::u32(body,x);
        QByteArray header="yrp1";
        for(int x:{0x1362,16,7,int(body.size()),0,0,0})wire::u32(header,x);
        const auto special="SYPR1\n"+wire::integer(0)+header+body;
        const auto start=QByteArray::fromHex("040005401f0000401f00000200000002000000");
        const auto draw=QByteArray::fromHex("5a000165000000"),turn=QByteArray::fromHex("2800");
        auto frame=[](const QByteArray& b){return wire::integer(b.size())+b;};
        const auto opening="YQPR1\n"+frame(start)+frame(draw+"DSRC"+wire::integer(500))+frame(turn)
            +frame(QByteArray::fromHex("0d0000000000"));
        const auto delta="YQPD1\n"+frame(QByteArray::fromHex("5b00e8030000"));
        ReplayEvents events;QVERIFY(!events.appendPractice(delta));QVERIFY(events.appendPractice(opening));
        const auto original=attachReplayEvents(special,events);
        auto local=events;
        QVERIFY(local.appendPractice("YQPD1\n"+frame(wire::restrictionHeader)));
        QCOMPARE(attachReplayEvents(special,local),original);
        QCOMPARE(replayEventWinner(parseReplaySetup(original),original),-1);
        auto finished=events;
        QVERIFY(finished.appendPractice("YQPD1\n"+frame(QByteArray::fromHex("050201"))));
        const auto drawGame=attachReplayEvents(special,finished);
        QCOMPARE(replayEventWinner(parseReplaySetup(drawGame),drawGame),2);
        QCOMPARE(original.first(34),special.first(34));QCOMPARE(original.mid(42,body.size()),body);
        QVERIFY_EXCEPTION_THROWN(parseReplaySetup(special+"unmarked"),wire::Error);
        for(int tail:{1,7,16,32})QCOMPARE(parseReplaySetup(original.left(special.size()+tail)).actions,QByteArray{});
        const auto corrupt=original.first(special.size())+QByteArray(original.size()-special.size(),'?');
        QCOMPARE(parseReplaySetup(corrupt).actions,QByteArray{});
        QVERIFY(original.size()>special.size());QVERIFY(events.appendPractice(delta));
        const auto changed=attachReplayEvents(special,events);QVERIFY(changed!=original);
        QTemporaryDir dir;QVERIFY(dir.isValid());QFile f(dir.filePath("practice.syrp"));
        QVERIFY(f.open(QIODevice::WriteOnly));QCOMPARE(f.write(changed),changed.size());f.close();
        QCOMPARE(readReplaySetup(f.fileName()).actions,QByteArray{});
        DuelSession player;QVERIFY(player.loadReplay(replayEventCache(f.fileName())));
        player.seekReplay(player.replayLength());QCOMPARE(player.state().lp[0],7000);
        QVERIFY(events.appendPractice(opening));QCOMPARE(attachReplayEvents(special,events),original);
        QVERIFY(!events.appendPractice(delta.chopped(1)));QCOMPARE(attachReplayEvents(special,events),special);
        const auto takeover=attachReplayChat(header+body,{},{},QJsonObject{{"source","takeover"}});
        const auto prefix="YQPR1\n"+frame(start)+frame(draw)+frame(QByteArray::fromHex("5a0101c9000000"))+frame(turn);
        QVERIFY(events.appendPractice(prefix));const auto branch=attachReplayEvents(takeover,events);
        QVERIFY(branch.size()>takeover.size());QCOMPARE(parseReplaySetup(branch).room["source"].toString(),QString("takeover"));
    }
    void picturePathFollowsResourceSnapshot() {
        QTemporaryDir a,b;
        for(auto dir : {&a,&b}) {
            makeDatabase(dir->filePath("cards.cdb"));
            QVERIFY(QDir().mkpath(dir->filePath("pics")));
        }
        CardCatalog catalog; QString error;
        QVERIFY(catalog.load(a.path(),&error));
        QVERIFY(catalog.contains(89631139));
        QVERIFY(!catalog.contains(0));
        QVERIFY(catalog.card(89631139)["image"].toString().isEmpty());
        QFile image(a.filePath("pics/89631139.jpg"));
        QVERIFY(image.open(QIODevice::WriteOnly));image.close();
        QCOMPARE(catalog.card(89631139)["image"].toString(),QUrl::fromLocalFile(image.fileName()).toString());
        QVERIFY(catalog.load(b.path(),&error));
        QVERIFY(catalog.card(89631139)["image"].toString().isEmpty());
    }
    void cardArtUsesCurrentLanguage() {
        QTemporaryDir base,extra;
        makeDatabase(base.filePath("cards.cdb"));
        QVERIFY(QDir().mkpath(base.filePath("pics")));
        QVERIFY(QDir().mkpath(extra.filePath("expansions/pics")));
        const auto jpg=base.filePath("pics/89631139.jpg");
        for(const auto& path:{jpg,base.filePath("pics/89631139.png"),extra.filePath("expansions/pics/89631139.jpg")}) {
            QFile image(path);
            QVERIFY(image.open(QIODevice::WriteOnly));
        }
        CardCatalog catalog;QString error;
        QVERIFY(catalog.load(base.path(),&error,extra.path()));
        QCOMPARE(catalog.cardArt(89631139)["image"].toString(),QUrl::fromLocalFile(jpg).toString());
        catalog.setDisplay("jp_name",{{"89631139",QJsonObject{{"jp_name","青眼の白龍"}}}},{});
        const auto art=catalog.cardArt(89631139),detail=catalog.card(89631139);
        QVERIFY(!art.contains("text") && !art.contains("stats"));
        QCOMPARE(art["name"].toString(),QStringLiteral("青眼の白龍"));
        for(const auto& key:{"code","name","kind","type","typeLabel","image"})QCOMPARE(art[key],detail[key]);
        QVERIFY(!catalog.cardArt(999).contains("text"));
    }
    void cardPictureAsyncCache() {
        QTemporaryDir dir;
        QCoreApplication::setOrganizationName("SRDS.Tests");
        QCoreApplication::setApplicationName("CardPictureAsync");
        QSettings::setDefaultFormat(QSettings::IniFormat);
        QSettings::setPath(QSettings::IniFormat,QSettings::UserScope,dir.path());
        PicturePackFixture f;
        for(int i=1;i<=12;++i) f.images[i]=f.image(qRgb(i,20,90));
        const auto root=f.folder.path();
        const auto legacy=root+"/ygopro/1.webp";
        QVERIFY(QDir().mkpath(root+"/ygopro"));
        f.write(legacy,f.images[1]);
        QSettings().setValue("cards/pictures","ygopro");
        CardDisplay display;
        auto* pack=display.picturePack();
        f.configure(*pack);
        display.initialize(root,false);
        QCOMPARE(display.pictures(),"local");
        QVERIFY(!display.picturePending(1));
        display.setPictures("ygopro");
        QVERIFY(display.requestPicture(1).isEmpty());
        QCOMPARE(display.pictures(),"local");
        QVERIFY(f.hits.isEmpty());
        auto phase=[&](const QString& source) { return pack->states().value(source).toMap().value("phase").toString(); };
        display.downloadPictures("ygopro");
        display.setPictures("ygopro");
        QCOMPARE(display.pictures(),"local");
        QTRY_COMPARE(phase("ygopro"),"ready");
        QCOMPARE(display.pictures(),"local");
        QCOMPARE(f.hits.value("1.webp"),0);
        QCOMPARE(QSettings().value("cards/pictures").toString(),"local");
        display.setPictures("ygopro");
        QCOMPARE(display.picture(1),QUrl::fromLocalFile(legacy).toString());
        const auto installed=f.hits;
        for(int pass=0;pass<2;++pass) for(int i=1;i<=13;++i) {
            QCOMPARE(display.requestPicture(i),display.picture(i));
            QCOMPARE(display.picture(i).isEmpty(),i==13);
            QVERIFY(!display.picturePending(i));
        }
        QCOMPARE(f.hits,installed);

        display.downloadPictures("jp");
        display.setPictures("jp");
        QCOMPARE(display.pictures(),"ygopro");
        QTRY_COMPARE(phase("jp"),"ready");
        display.setPictures("jp");
        QVERIFY(display.requestPicture(1).contains("/jp/"));
        display.setPictures("local");
        QVERIFY(display.requestPicture(1).isEmpty());
        display.setPictures("ygopro");
        f.hits.clear();
        f.sources.clear();
        display.initialize(root,false);
        QVERIFY(display.picturePending(1));
        QCOMPARE(display.pictureTarget(),"ygopro");
        QTRY_COMPARE(phase("ygopro"),"ready");
        QTRY_COMPARE(phase("jp"),"ready");
        QCOMPARE(f.sources.size(),1);
        QCOMPARE(f.sources.value("ygopro"),1);
        QCOMPARE(f.hits.value("metadata"),1);
        QCOMPARE(display.requestPicture(1),QUrl::fromLocalFile(legacy).toString());
        QVERIFY(!display.picturePending(13));
        const auto rev=display.pictureRevision();
        const auto old=display.picture(2);
        f.images[2]=f.image(qRgb(0,130,80));
        f.hold="2.webp";
        display.checkPictures();
        QTRY_COMPARE(f.hits.value("2.webp"),1);
        QCOMPARE(display.picture(2),old);
        QCOMPARE(display.pictureRevision(),rev);
        pack->pause("ygopro");
        QTRY_COMPARE(phase("ygopro"),"paused");
        f.hold.clear();
        display.downloadPictures("ygopro");
        QTRY_COMPARE(phase("ygopro"),"ready");
        QVERIFY(display.pictureRevision()>rev);
        QVERIFY(display.picture(2)!=old);
        QCOMPARE(display.picture(1),QUrl::fromLocalFile(legacy).toString());
        const auto latest=display.picture(2);
        const auto beforeOffline=f.hits;
        display.initialize(root,true);
        QVERIFY(display.picturePending(2));
        QTRY_COMPARE(phase("ygopro"),"ready");
        QCOMPARE(display.picture(2),latest);
        display.initialize(root,true);
        display.setPictures("local"); // 后到的旧图源结果不能抢回选择。
        QTRY_COMPARE(phase("ygopro"),"ready");
        QCOMPARE(display.pictures(),"local");
        display.setPictures("ygopro");
        QVERIFY(QFile::remove(QUrl(latest).toLocalFile()));
        display.initialize(root,true);
        QTRY_COMPARE(phase("ygopro"),"failed");
        QCOMPARE(display.pictures(),"local");
        QVERIFY(!display.picturePending(1));
        QVERIFY(display.requestPicture(1).isEmpty());
        QVERIFY(QFileInfo::exists(legacy));
        QCOMPARE(f.hits,beforeOffline);
    }
    void cardTranslations() {
        QTemporaryDir dir;
        makeDatabase(dir.filePath("cards.cdb"));
        CardCatalog catalog;
        QString error;
        QVERIFY(catalog.load(dir.path(),&error));
        const QJsonObject names{{"89631139",QJsonObject{{"cnocg_n","蓝眼白龙"},{"en_name","Blue-Eyes White Dragon"},
            {"jp_name","青眼の白龍"},{"jp_ruby","ブルーアイズ・ホワイト・ドラゴン"}}}};
        const auto effects=CardDisplay::matchEffects(names,CardDisplay::readEffects(R"([{"password":89631139,
            "name":{"ja":"青眼の白龍"},
            "text":{"ja":"条件。①：<ruby>白龍<rt>はくりゅう</rt></ruby>の効果。②：次。","en":"Monster.","zh-CN":"说明。①：选择。●甲。●乙。②：抽牌。"},
            "pendulum_effect":{"ja":"①：先。","en":"Pendulum.","zh-CN":"灵摆。"}}])"));
        catalog.setDisplay("jp_name",names,effects);
        const auto info=catalog.cardDetails(89631139);
        QCOMPARE(info["name"].toString(),QStringLiteral("青眼の白龍"));
        QCOMPARE(info["ruby"].toString(),QStringLiteral("ブルーアイズ・ホワイト・ドラゴン"));
        QCOMPARE(info["text"].toString(),QStringLiteral("【灵摆效果】\n①：先。\n【怪兽效果】\n条件。\n①：白龍の効果。\n②：次。"));
        QCOMPARE(catalog.search("blue-eyes").size(),1);
        QCOMPARE(catalog.search("bLuE-eYeS",100,CardCatalog::SearchResult::Summary).size(),1);
        QCOMPARE(catalog.deckSearch("blue-EYES",{}).size(),1);
        QCOMPARE(catalog.declarationSearch("BLUE-eyes",{1}).size(),1);
        QCOMPARE(catalog.search("青眼白龙").size(),1);
        QCOMPARE(catalog.declarationSearch("ブルーアイズ",{1}).size(),1);
        QCOMPARE(catalog.deckSearch("白龍の",{{"effects",true}}).size(),1);
        QCOMPARE(catalog.search("白龍の").size(),1);
        QCOMPARE(catalog.search("先。").size(),1);
        QCOMPARE(catalog.search("中文效果").size(),1);
        catalog.setDisplay("en_name",names,effects);
        QCOMPARE(catalog.cardName(89631139),QStringLiteral("Blue-Eyes White Dragon"));
        QVERIFY(catalog.card(89631139)["text"].toString().contains("Pendulum."));
        QCOMPARE(catalog.search("pendulum.").size(),1);
        QVERIFY(!catalog.card(89631139).contains("ruby"));
        catalog.setDisplay("local",names,effects);
        QCOMPARE(catalog.cardName(89631139),QStringLiteral("青眼白龙"));
        QCOMPARE(catalog.search("蓝眼白龙").size(),1);
        QCOMPARE(catalog.card(89631139)["text"],info["ruleText"]);
        catalog.setDisplay("sc_name",names,effects);
        QCOMPARE(catalog.cardName(89631139),QStringLiteral("青眼白龙"));
        QCOMPARE(catalog.card(89631139)["text"],info["ruleText"]);
        auto official=names;
        official.insert("89631139",QJsonObject{{"sc_name","青眼白龙"}});
        catalog.setDisplay("sc_name",official,effects);
        const auto sc=catalog.cardDetails(89631139);
        QCOMPARE(sc["text"].toString(),QStringLiteral("【灵摆效果】\n灵摆。\n【怪兽效果】\n说明。\n①：选择。\n●甲。\n●乙。\n②：抽牌。"));
        QCOMPARE(sc["ruleText"],info["ruleText"]);
        QCOMPARE(catalog.deckSearch("抽牌",{{"effects",true}}).size(),1);
        catalog.setDisplay("sc_name",official,{});
        QCOMPARE(catalog.card(89631139)["text"],info["ruleText"]);
        QVERIFY(CardDisplay::readNames("invalid","invalid").isEmpty());
    }

    void cardEffectsByCid() {
        const QJsonObject names{
            {"74733322",QJsonObject{{"cid",21465},{"sc_name","神艺学都"}}},
            {"48739627",QJsonObject{{"cid",21466},{"sc_name","无垢预幻视"}}}};
        // 上游两张卡的卡密互换。上游改正后也应保持同一结果。
        const auto swapped=CardDisplay::readEffects(R"([
            {"password":48739627,"konami_id":21465,"text":{"zh-CN":"追加通常召唤","ja":"召喚","en":"Summon"}},
            {"password":74733322,"konami_id":21466,"text":{"zh-CN":"确认牌组顶","ja":"確認","en":"Look"}}
        ])");
        const auto effects=CardDisplay::matchEffects(names,swapped);
        QCOMPARE(effects["74733322"]["sc_name"].toString(),QStringLiteral("追加通常召唤"));
        QCOMPARE(effects["48739627"]["sc_name"].toString(),QStringLiteral("确认牌组顶"));
        QCOMPARE(effects["74733322"]["jp_name"].toString(),QStringLiteral("召喚"));
        QCOMPARE(effects["48739627"]["jp_name"].toString(),QStringLiteral("確認"));
        QCOMPARE(effects["74733322"]["en_name"].toString(),QString("Summon"));
        QCOMPARE(effects["48739627"]["en_name"].toString(),QString("Look"));
        auto field=swapped.at(0).toObject(), spell=swapped.at(1).toObject();
        field["code"]=74733322;
        spell["code"]=48739627;
        QCOMPARE(CardDisplay::matchEffects(names,{spell,field}),effects);
        field=CardDisplay::readEffects(R"([{"konami_id":21465,
            "text":{"zh-CN":"追加通常召唤","ja":"召喚","en":"Summon"}}])").at(0).toObject();
        QCOMPARE(CardDisplay::matchEffects(names,{field,spell}),effects);
        QVERIFY(!CardDisplay::matchEffects(names,{field,field,spell}).contains("74733322"));
        auto duplicate=names;
        duplicate.insert("12",names["74733322"]);
        QCOMPARE(CardDisplay::matchEffects(duplicate,swapped).size(),1);
    }

    void cardEffectPrintsSharingCid() {
        const QJsonObject names{{"24094653",QJsonObject{{"cid",4837},{"jp_name","融合"}}}};
        const auto prints=CardDisplay::readEffects(R"([
            {"password":24094653,"konami_id":4837,"name":{"ja":"融合"},"text":{"ja":"本卡"}},
            {"password":27847700,"konami_id":4837,"name":{"ja":"融合"},"text":{"ja":"异画"}}
        ])");
        const auto result=CardDisplay::matchEffects(names,prints);
        QCOMPARE(result["24094653"]["jp_name"].toString(),QStringLiteral("本卡"));
        QCOMPARE(CardDisplay::matchEffects(names,{prints.at(1),prints.at(0)}),result);
        auto ambiguous=prints;
        ambiguous.append(prints.at(0));
        QVERIFY(CardDisplay::matchEffects(names,ambiguous).isEmpty());
        const QJsonObject wrong{{"24094653",QJsonObject{{"cid",4837},{"jp_name","其他"}}}};
        QVERIFY(CardDisplay::matchEffects(wrong,prints).isEmpty());
    }

    void cardEffectFallback() {
        const QJsonObject names{
            {"1",QJsonObject{{"jp_name","白龍"}}},
            {"2",QJsonObject{{"cid",42},{"sc_name","同名"}}},
            {"3",QJsonObject{{"cid",43},{"en_name","Spell"}}}};
        const auto rows=CardDisplay::readEffects(R"([
            {"password":1,"konami_id":41,"name":{"ja":"<ruby>白龍<rt>はくりゅう</rt></ruby>"},"text":{"ja":"A"}},
            {"password":2,"konami_id":99,"name":{"zh-CN":"同名"},"text":{"ja":"B"}},
            {"password":3,"name":{"en":"Spell"},"text":{"ja":"C"}}
        ])");
        const auto effects=CardDisplay::matchEffects(names,rows);
        QCOMPARE(effects["1"]["jp_name"].toString(),QString("A"));
        QVERIFY(!effects.contains("2"));
        QCOMPARE(effects["3"]["jp_name"].toString(),QString("C"));
        auto wrong=names;
        wrong["1"]=QJsonObject{{"jp_name","别名"}};
        wrong["3"]=QJsonObject{{"cid",43}};
        QVERIFY(CardDisplay::matchEffects(wrong,rows).isEmpty());
        QVERIFY(!CardDisplay::matchEffects(names,{rows.at(2),rows.at(2)}).contains("3"));
        auto taken=names;
        taken["4"]=QJsonObject{{"cid",41}};
        QVERIFY(!CardDisplay::matchEffects(taken,rows).contains("1"));
    }

    void cardEffectCache() {
        QTemporaryDir dir;
        QCoreApplication::setOrganizationName("SRDS.Tests");
        QCoreApplication::setApplicationName("CardEffectCache");
        QSettings::setDefaultFormat(QSettings::IniFormat);
        QSettings::setPath(QSettings::IniFormat,QSettings::UserScope,dir.path());
        QSettings().setValue("cards/language","sc_name");
        const auto rows=CardDisplay::readEffects(R"([
            {"password":48739627,"konami_id":21465,"text":{"zh-CN":"追加通常召唤"}},
            {"password":74733322,"konami_id":21466,"text":{"zh-CN":"确认牌组顶"}}
        ])");
        QFile cache(dir.filePath("effects.json"));
        QVERIFY(cache.open(QIODevice::WriteOnly));
        cache.write(QJsonDocument(QJsonObject{{"rows",rows},{"etag","same"}}).toJson());
        cache.close();
        // 只更新译名缓存，卡文源没变时也按新 CID 重新关联。
        for(int cid : {21466,21465}) {
            QFile names(dir.filePath("names.json"));
            QVERIFY(names.open(QIODevice::WriteOnly));
            names.write(QJsonDocument(QJsonObject{{"cidIncluded",true},
                {"74733322",QJsonObject{{"cid",cid},{"sc_name","神艺学都"}}}}).toJson());
            names.close();
            CardDisplay display;
            display.initialize(dir.path(),true);
            QVERIFY(display.status().isEmpty());
            QCOMPARE(display.effects()["74733322"]["sc_name"].toString(),
                     cid==21465 ? QStringLiteral("追加通常召唤") : QStringLiteral("确认牌组顶"));
        }
    }

    void cardDisplayOffline() {
        QTemporaryDir dir;
        QCoreApplication::setOrganizationName("SRDS.Tests");
        QCoreApplication::setApplicationName("CardDisplayPreferences");
        QSettings::setDefaultFormat(QSettings::IniFormat);
        QSettings::setPath(QSettings::IniFormat,QSettings::UserScope,dir.path());
        makeDatabase(dir.filePath("cards.cdb"));
        QFile names(dir.filePath("names.json"));
        QVERIFY(names.open(QIODevice::WriteOnly));
        names.write(R"({"89631139":{"jp_name":"青眼の白龍","jp_ruby":"ブルーアイズ"}})");
        names.close();
        QFile legacy(dir.filePath("effects.json"));
        QVERIFY(legacy.open(QIODevice::WriteOnly));
        legacy.write(R"({"scIncluded":true,"etag":"old","89631139":{"jp_name":"未经核对的旧卡文"}})");
        legacy.close();
        ClientController first;
        first.cardDisplay()->initialize(dir.path(),true);
        QCOMPARE(first.cardDisplay()->pictures(),QString("local"));
        QVERIFY(first.cardDisplay()->picture(89631139).isEmpty());
        QVERIFY(first.loadData(QUrl::fromLocalFile(dir.path())));
        first.inspectCode(89631139);
        first.cardDisplay()->setLanguage("jp_name");
        first.cardDisplay()->setPictures("jp");
        QCOMPARE(first.detail()["ruby"].toString(),QStringLiteral("ブルーアイズ"));
        QVERIFY(first.detail()["text"].toString().contains("中文"));
        QVERIFY(first.cardDisplay()->picture(89631139).isEmpty());
        CardDisplay second;
        second.initialize(dir.path(),true);
        second.setPictures("../");
        QCOMPARE(second.pictures(),QString("local"));
        QCOMPARE(second.language(),QString("jp_name"));
        for(const auto& retired : {"md_name","nwbbs_n","cnocg_n"}) {
            QSettings().setValue("cards/language",retired);
            CardDisplay migrated;
            migrated.initialize(dir.path(),true);
            QCOMPARE(migrated.language(),QString("local"));
            QCOMPARE(migrated.pictures(),QString("local"));
            migrated.setLanguage(retired);
            QCOMPARE(migrated.language(),QString("local"));
        }
        second.setPictures("local");
        CardDisplay standard;
        standard.initialize(dir.path(),true);
        QCOMPARE(standard.pictures(),QString("local"));
        first.cardDisplay()->setLanguage("local");
        QVERIFY(!first.detail().contains("ruby"));
        QCOMPARE(first.detail()["name"].toString(),QStringLiteral("青眼白龙"));
    }

    void liveCardDisplay() {
        if(!qEnvironmentVariableIsSet("SIDERA_TEST_LIVE_CARD_DISPLAY")) QSKIP("按需联网核对译名和卡文");
        QTemporaryDir dir;
        QCoreApplication::setOrganizationName("SRDS.Tests");
        QCoreApplication::setApplicationName("CardDisplayLive");
        QSettings::setDefaultFormat(QSettings::IniFormat);
        QSettings::setPath(QSettings::IniFormat,QSettings::UserScope,dir.path());
        // 模拟从仅含日英卡文的旧版缓存升级。
        QFile previousNames(dir.filePath("names.json"));
        QVERIFY(previousNames.open(QIODevice::WriteOnly));
        previousNames.write(R"({"89631139":{"sc_name":"青眼白龙"}})");
        previousNames.close();
        QFile cache(dir.filePath("effects.json"));
        QVERIFY(cache.open(QIODevice::WriteOnly));
        cache.write(R"({"etag":"legacy","89631139":{"jp_name":"旧版"}})");
        cache.close();
        CardDisplay display;
        display.initialize(dir.path(),false);
        display.setLanguage("sc_name");
        QTRY_VERIFY_WITH_TIMEOUT(!display.busy(),120000);
        QVERIFY2(display.status().isEmpty(),qPrintable(display.status()));
        QVERIFY(display.effects().contains("24094653"));
        QVERIFY(display.effects().contains("46986414"));
        QCOMPARE(display.names()["74733322"]["cid"].toInt(),21465);
        QCOMPARE(display.names()["48739627"]["cid"].toInt(),21466);
        QVERIFY(display.names()["89631139"]["jp_ruby"].toString().contains("ブルーアイズ"));
        QVERIFY(display.effects()["14558127"]["jp_name"].toString().contains("①"));
        QVERIFY(display.effects()["16178681"]["en_name"].toString().contains("【怪兽效果】"));
        QVERIFY(display.effects()["31425736"]["sc_name"].toString().contains("同步怪兽"));
        QVERIFY(display.effects()["74733322"]["sc_name"].toString().contains("通常召唤"));
        QVERIFY(display.effects()["48739627"]["sc_name"].toString().contains("最上面"));
        QVERIFY(display.effects()["74733322"]["jp_name"].toString().contains("通常召喚"));
        QVERIFY(display.effects()["48739627"]["jp_name"].toString().contains("一番上"));
        QVERIFY(display.effects()["74733322"]["en_name"].toString().contains("Normal Summon"));
        QVERIFY(display.effects()["48739627"]["en_name"].toString().contains("top card"));
        // 真实联网测试只下载文字资料，查看卡片和尝试切源都不触发卡图下载。
        for(const auto& source:{"ygopro","jp","sc","en"}) {
            display.setPictures(source);
            QCOMPARE(display.pictures(),QString("local"));
            QVERIFY(display.picture(31425736).isEmpty());
            QVERIFY(display.requestPicture(89631139).isEmpty());
            QCOMPARE(display.picturePack()->states().value(source).toMap().value("phase").toString(),"idle");
        }
        CardDisplay offline;
        offline.initialize(dir.path(),true);
        QCOMPARE(offline.picture(89631139),display.picture(89631139));
        QCOMPARE(offline.language(),QString("sc_name"));
        QCOMPARE(offline.effects()["31425736"]["sc_name"].toString(),display.effects()["31425736"]["sc_name"].toString());
        QCOMPARE(offline.effects()["74733322"],display.effects()["74733322"]);
        QCOMPARE(offline.effects()["48739627"],display.effects()["48739627"]);
        offline.setPictures("ygopro");
        QCOMPARE(offline.pictures(),QString("local"));
        QVERIFY(offline.picture(31425736).isEmpty());
        offline.setPictures("local");
        QVERIFY(offline.picture(31425736).isEmpty());
        offline.setLanguage("jp_name");
        QVERIFY(offline.effects()["14558127"]["jp_name"].toString().contains("①"));
    }

    void shareEditedDeck() {
        QTemporaryDir dir;
        DeckDocument doc;
        QVERIFY(doc.deckLink().isEmpty());
        DeckList cards;
        cards.zones[0]={89631139,89631139,55144522};
        cards.zones[1]={23995346,84013237};
        cards.zones[2]={53129443};
        const auto path=QUrl::fromLocalFile(dir.filePath("青眼 &测试#1.ydk"));
        QString error;
        QVERIFY(cards.write(path,error));
        QVERIFY(doc.open(path));
        const auto saved=doc.deckLink();
        QCOMPARE(saved,QStringLiteral("http://deck.ourygo.top/?ygotype=deck&v=1&d=AiGqvU0a0lwSktxHpNAfC1WVWHGA&name=%E9%9D%92%E7%9C%BC%20%26%E6%B5%8B%E8%AF%95%231"));
        QVERIFY(doc.remove(0,0));
        QVERIFY(doc.deckLink()!=saved);
        QVERIFY(doc.dirty() && doc.undo());
        QCOMPARE(doc.deckLink(),saved);
        doc.setLibraryDirectory(dir.path());
        QVERIFY(doc.validDeckLink(saved));
        QCOMPARE(doc.importDeckLink(saved),QString());
        QCOMPARE(doc.title(),QStringLiteral("青眼 &测试#1 (2)"));
        QCOMPARE(doc.data(),cards.data());
        QVERIFY(!doc.dirty() && !doc.canUndo());
        QVERIFY(doc.open(doc.file()));
        QCOMPARE(doc.data(),cards.data());
    }
    void importDeckLinkFormats() {
        QTemporaryDir dir;
        DeckDocument doc;doc.setLibraryDirectory(dir.path());
        for(int size=1;size<=60;++size) {
            DeckList cards;
            for(int i=0;i<size;++i)cards.zones[0].append(10000000+i/3);
            for(int i=0;i<size%16;++i)cards.zones[1].append(20000000+i);
            doc.openSnapshot(cards);
            const auto link=doc.deckLink();
            QVERIFY(link.contains("&v=1&"));
            QCOMPARE(doc.importDeckLink(link),QString());
            QCOMPARE(doc.data(),cards.data());
        }
        DeckList legacy;
        legacy.zones[0]={9,9,9,9,134217728};
        legacy.zones[2]={0xffffffffu};
        doc.openSnapshot(legacy);
        auto link=doc.deckLink();
        QVERIFY(link.contains("&v=0&"));
        link.replace("http:","https:");
        QCOMPARE(doc.importDeckLink("  "+link+"&name=..%2Fescape  "),QString());
        QCOMPARE(doc.data(),legacy.data());
        QVERIFY(doc.title().startsWith(QStringLiteral("导入的卡组")));
        QCOMPARE(QFileInfo(doc.file().toLocalFile()).absolutePath(),dir.path());
        doc.beginSide(legacy,legacy);
        QVERIFY(!doc.importDeckLink(link).isEmpty());
        doc.endSide();
    }
    void ydkeDeckLinks() {
        QTemporaryDir dir;
        DeckDocument doc;doc.setLibraryDirectory(dir.path());
        QVERIFY(doc.ydkeLink().isEmpty());
        // ProjectIgnis/ydke.js 的公开示例，避免用同一个编解码器自证。
        const QString link="ydke://o6lXBZyFNAI=!viOnAg==!7ydRAA==!";
        DeckList cards;
        cards.zones[0]={89631139,36996508};
        cards.zones[1]={44508094};
        cards.zones[2]={5318639};
        QVERIFY(doc.validDeckLink(link));
        QCOMPARE(doc.importDeckLink("  "+link+"\n"),QString());
        QCOMPARE(doc.title(),QStringLiteral("导入的卡组"));
        QCOMPARE(doc.data(),cards.data());
        QCOMPARE(doc.ydkeLink(),link);
        QVERIFY(doc.remove(0,0));
        QVERIFY(doc.ydkeLink()!=link);
        QVERIFY(doc.undo());
        QCOMPARE(doc.ydkeLink(),link);
        const QString noSide="ydke://rvTMAhLZoAI=!/WccAA==!!";
        QCOMPARE(doc.importDeckLink(noSide),QString());
        QCOMPARE(doc.title(),QStringLiteral("导入的卡组 (2)"));
        cards.zones[0]={46986414,44095762};
        cards.zones[1]={1861629};
        cards.zones[2].clear();
        QCOMPARE(doc.data(),cards.data());
        QCOMPARE(doc.ydkeLink(),noSide);
        cards.zones[0]={1,0xffffffffu,1,1};
        cards.zones[1].clear();
        cards.zones[2].fill(0xfffffffa,90);
        const auto source=QUrl::fromLocalFile(dir.filePath("ordered.ydk"));
        QString error;
        QVERIFY(cards.write(source,error));
        QVERIFY(doc.open(source));
        const auto full=doc.ydkeLink();
        QVERIFY(full.contains('+') && full.contains('/'));
        QCOMPARE(doc.importDeckLink(full),QString());
        QVERIFY(doc.open(doc.file()));
        QCOMPARE(doc.data(),cards.data());
        doc.beginSide(cards,cards);
        QVERIFY(doc.ydkeLink().isEmpty());
        QVERIFY(!doc.importDeckLink(link).isEmpty());
        doc.endSide();
    }
    void invalidDeckLinkPreservesDraft() {
        QTemporaryDir dir;
        DeckDocument doc;doc.setLibraryDirectory(dir.path());
        DeckList cards;cards.zones[0]={14558127,89631139};
        doc.openSnapshot(cards);
        QCOMPARE(doc.saveAs("已保存"),QString());
        const auto file=doc.file();
        const auto good=doc.deckLink().section("&name=",0,0);
        QVERIFY(doc.remove(0,0));
        const auto draft=doc.data();
        const QString prefix="http://deck.ourygo.top/?ygotype=deck&";
        const QStringList invalid={"", "https://example.com/", good.chopped(1),good+"A",good+"&v=1",
            "ydke://!!!","ydke://AQAAAA==!","ydke://AQAAAA==!!!more","ydke://AQAAAA==!!!!",
            "ydke://AAAAAA==!!!","ydke://AQAAAA==!***!!","ydke://AQAAAA==!!AQID!",
            "ydke://!!"+QString::fromLatin1(QByteArray(91*4,'x').toBase64())+"!",
            prefix+"v=2",prefix+"v=1&d=AAA",prefix+"v=1&d=AAA!",prefix+"v=1&d=AQAAAAAAAA",
            prefix+"v=0&main=1&main=2&extra=&side=",prefix+"v=0&main=1&extra=",
            prefix+"v=0&main=1*91&extra=&side=",prefix+"v=0&main=0&extra=&side=",
            prefix+"v=0&main=1*0&extra=&side=",prefix+"v=0&main=4294967296&extra=&side=",
            prefix+"v=0&main=12_13**2&extra=&side=",prefix+"v=0&main=1&extra=&side=2*4294967295"};
        for(const auto& link:invalid) {
            QVERIFY2(!doc.validDeckLink(link),qPrintable(link));
            QVERIFY(!doc.importDeckLink(link).isEmpty());
            QCOMPARE(doc.file(),file);QCOMPARE(doc.data(),draft);
            QVERIFY(doc.dirty() && doc.canUndo());
        }
        QCOMPARE(QDir(dir.path()).entryList(QDir::Files).size(),1);
        QVERIFY(doc.undo());QCOMPARE(doc.data(),cards.data());
    }
    void soundVolumePreference() {
        QTemporaryDir dir;QVERIFY(dir.isValid());
        QCoreApplication::setOrganizationName("SRDS.Tests");
        QCoreApplication::setApplicationName("SoundVolumePreferences");
        QSettings::setDefaultFormat(QSettings::IniFormat);
        QSettings::setPath(QSettings::IniFormat,QSettings::UserScope,dir.path());
        QFile config(dir.filePath("system.conf"));
        QVERIFY(config.open(QIODevice::WriteOnly));
        config.write("sound_volume = 42\nmusic_volume = 19\n");config.close();
        {
            ClientController client;
            auto* audio=client.audio();
            audio->setRoot(dir.path());
            QCOMPARE(audio->soundVolume(),42);
            QVERIFY(config.open(QIODevice::Append));
            config.write("enable_sound = 0\n");config.close();
            audio->setRoot(dir.path());
            QCOMPARE(audio->soundVolume(),0);
            audio->setSoundVolume(130);
            QCOMPARE(audio->soundVolume(),100);
            audio->setSoundVolume(65);
            audio->setRoot(dir.path());
            QCOMPARE(audio->soundVolume(),65);
        }
        DuelAudio restored;
        restored.setRoot(dir.path());
        QCOMPARE(restored.soundVolume(),65);
        restored.setSoundVolume(-1);
        DuelAudio muted;
        muted.setRoot(dir.path());
        QCOMPARE(muted.soundVolume(),0);
        QCOMPARE(DuelAudio().soundVolume(),100);
    }
    void audioQueueSwitchesWithoutOpeningDevice() {
        QTemporaryDir dir;QVERIFY(dir.isValid());
        QCoreApplication::setOrganizationName("SRDS.Tests");
        QCoreApplication::setApplicationName("SoundQueue");
        QSettings::setDefaultFormat(QSettings::IniFormat);
        QSettings::setPath(QSettings::IniFormat,QSettings::UserScope,dir.path());
        DuelAudio audio;
        audio.setRoot(dir.path());
        audio.setSoundVolume(85);
        for(int i=0;i<100;++i) {
            audio.play({dir.filePath("absent.wav")});
            if(i==30)audio.setScene("duel");
            if(i==50)audio.setRoot(dir.path());
            if(i==70)audio.setScene("advantage");
        }
        // 清空已排队的查询后切到视频混音。无音效文件，不能访问实际播放设备。
        QVERIFY(audio.startOffline());
        QCOMPARE(audio.mixFrames(512),QByteArray(2048,0));
    }
    void liveSoundVolumeMix() {
        // 离线播放固定振幅的单声道 PCM，留出混音器平滑过渡的时间。
        QTemporaryDir dir;QVERIFY(dir.isValid());
        QByteArray wav="RIFF";wire::u32(wav,36+48000);
        wav+="WAVEfmt ";wire::u32(wav,16);wire::u16(wav,1);wire::u16(wav,1);
        wire::u32(wav,48000);wire::u32(wav,96000);wire::u16(wav,2);wire::u16(wav,16);
        wav+="data";wire::u32(wav,48000);
        for(int i=0;i<24000;++i)wire::u16(wav,12000);
        QFile file(dir.filePath("effect.wav"));
        QVERIFY(file.open(QIODevice::WriteOnly));QCOMPARE(file.write(wav),wav.size());file.close();
        DuelAudio audio;QVERIFY(audio.startOffline());
        const auto level=[&] {
            const auto pcm=audio.mixFrames(2048);
            return pcm.size()==8192 ? int(qFromLittleEndian<qint16>(pcm.constData()+8188)) : -1;
        };
        audio.play({file.fileName()});
        const int full=level();QVERIFY(full>1000);
        audio.setSoundVolume(50);
        QVERIFY(qAbs(2*level()-full)<=2);
        audio.setSoundVolume(0);
        audio.play({file.fileName()});
        QCOMPARE(level(),0);
        audio.setSoundVolume(100);
        QCOMPARE(level(),full);
    }
    void personalSoundSelection() {
        QTemporaryDir dir;QVERIFY(dir.isValid());
        makeDatabase(dir.filePath("cards.cdb"));
        ClientController c;
        QVERIFY(c.loadData(QUrl::fromLocalFile(dir.path())));
        const auto user=dir.filePath("user"),packs=user+"/sound-packs/";
        c.setManagedUserRoot(user);
        QCOMPARE(c.soundMode(),QStringLiteral("original"));
        QVERIFY(c.soundPaths("resolve").isEmpty());
        QVERIFY(c.soundPaths("chain").isEmpty());
        QCOMPARE(c.soundPaths("cardpick"),QStringList{dir.filePath("sound/cardpick.wav")});
        QCOMPARE(c.soundPaths("carddrop"),QStringList{dir.filePath("sound/carddrop.wav")});
        QCOMPARE(c.soundPaths("fusion"),QStringList{dir.filePath("sound/specialsummon.wav")});
        QCOMPARE(c.soundPaths("pay"),QStringList{dir.filePath("sound/damage.wav")});
        QVERIFY(QDir().mkpath(packs+"voice"));
        c.setManagedUserRoot(user);
        QCOMPARE(c.soundMode(),QStringLiteral("voice"));
        c.setSoundMode("star");QCOMPARE(c.soundMode(),QStringLiteral("voice"));
        QVERIFY(QDir().mkpath(packs+"star"));
        c.setManagedUserRoot(user);
        c.setSoundMode("star");
        const QStringList expected={packs+"star/synchro.wav",packs+"voice/synchro.wav",
            packs+"voice/specialsummon.wav",dir.filePath("sound/specialsummon.wav")};
        QCOMPARE(c.soundPaths("synchro"),expected);
        QVERIFY(c.soundPaths("../button").isEmpty());
        ClientController restored;restored.setManagedUserRoot(user);
        QCOMPARE(restored.soundMode(),QStringLiteral("star"));
        restored.setSoundMode("original");
        c.setManagedUserRoot(user);
        QCOMPARE(c.soundMode(),QStringLiteral("original"));
        c.setManagedUserRoot({});
        QVERIFY(!c.hasVoice());
    }
    void impermanenceColumns() {
        const auto mask=[](const DuelState& s){return s.info().value("impermanenceColumns").toInt();};
        DuelState initial;
        for(const auto* hex:{"040005401f0000401f000028000f0028000f00","2800",
                "3201000000000000000104000100000000","3222489900000000000008010800000000",
                "35224899000008010801"})
            initial.apply(QByteArray::fromHex(hex));
        const auto resolve=[](DuelState& s){
            for(const auto* hex:{"4622489900000801010008010000000001","530101040001","4701","4801"})
                s.apply(QByteArray::fromHex(hex));
        };
        auto board=initial;
        board.perspectivePlayer=1;
        board.apply(QByteArray::fromHex("020b0000020000")); // 其他区域提示
        QCOMPARE(mask(board),0);
        resolve(board);
        QCOMPARE(mask(board),0);
        board.apply(QByteArray::fromHex("020b0000020000"));
        QCOMPARE(mask(board),8);
        for(const auto* hex:{"4901","4a","3222489900000801010010000100000000","290002"})
            board.apply(QByteArray::fromHex(hex));
        QCOMPARE(mask(board),8); // 入墓和进入结束阶段仍有效
        board.perspectivePlayer=0;
        QCOMPARE(mask(board),2);
        for(const auto* hex:{"4623489900010800010108000000000001","4701","4801","020b0100010000","4901","4a"})
            board.apply(QByteArray::fromHex(hex));
        QCOMPARE(mask(board),18); // 对方最左列映射到我方最右列，兼容异画
        auto resumed=initial;
        resumed.resumeTurn(board);
        QCOMPARE(mask(resumed),18);
        board.apply(QByteArray::fromHex("2801"));
        QCOMPARE(mask(board),0);
        resumed.apply(QByteArray::fromHex("050001"));
        QCOMPARE(mask(resumed),0);

        // 发动方没有收到提示，只接受本环处理后目标的无效状态刷新。
        const auto disabled=QByteArray::fromHex("070104000c0000000000080001000000");
        auto mine=initial;
        resolve(mine);
        mine.apply(QByteArray::fromHex("4901"));
        QCOMPARE(mask(mine),0);
        mine.apply(disabled);
        QCOMPARE(mask(mine),2);
        for(const auto* hex:{"4c01","4b01","3222489900000801010010000100000000",
                             "35010000000104000108","070104000c0000000000080001000000"}) {
            auto failed=initial;
            resolve(failed);
            failed.apply(QByteArray::fromHex(hex));
            failed.apply(QByteArray::fromHex("4901"));
            failed.apply(disabled);
            QCOMPARE(mask(failed),0);
        }
        auto hand=initial;
        hand.apply(QByteArray::fromHex("3222489900000801010002000100000000"));
        hand.apply(QByteArray::fromHex("3222489900000200010008010100000000"));
        resolve(hand);
        hand.apply(QByteArray::fromHex("4901"));
        hand.apply(disabled);
        QCOMPARE(mask(hand),0);
    }
    void summonSoundFollowsOrigin() {
        DuelState initial;
        initial.apply(QByteArray::fromHex("040005401f0000401f000028000f0028000f00"));
        for(auto type:{0x40,0x2000,0x800000,0x4000000}) {
            auto state=initial;
            state.cardType=[type](quint32){return quint32(type);};
            state.apply(QByteArray::fromHex("32010000000040000a0004000100080000"));
            state.apply(QByteArray::fromHex("3e0100000000040001"));
            const QMap<int,QString> expected={{0x40,"fusion"},{0x2000,"synchro"},{0x800000,"xyz"},{0x4000000,"link"}};
            QCOMPARE(state.specialSound,expected.value(type));
            state.apply(QByteArray::fromHex("3201000000000400010010000100040000"));
            state.apply(QByteArray::fromHex("3201000000001000010004000100080000"));
            state.apply(QByteArray::fromHex("3e0100000000040001"));
            QCOMPARE(state.specialSound,QStringLiteral("specialsummon"));
        }
    }
    void specialSummonProcedureNeedsSuccess() {
        DuelState initial;
        for(const auto* hex:{"040005401f0000401f000028000f0028000f00","2800","290400","5a0002c3f61904c3f61904"})
            initial.apply(QByteArray::fromHex(hex));
        const auto start=[](DuelState& state){
            state.apply(QByteArray::fromHex("32c3f619040002000a0004000100080000"));
            state.apply(QByteArray::fromHex("3ec3f6190400040001"));
        };
        const auto used=[](const DuelState& state){
            return state.effectUses(68810435,state.instanceAt(0,2,0),0);
        };
        auto state=initial;
        start(state);
        QVERIFY(used(state).isEmpty());
        auto negated=state;
        negated.apply(QByteArray::fromHex("32c3f61904000400010010000100040000"));
        negated.apply(QByteArray::fromHex("3f"));
        QVERIFY(used(negated).isEmpty());
        state.apply(QByteArray::fromHex("3f"));
        QCOMPARE(used(state).size(),1);
        QCOMPARE(used(state).first().toMap()["summonOrigins"].toInt(),2);
        QVERIFY(state.effectUses(68810435,0,1).isEmpty());
        state.apply(QByteArray::fromHex("2801"));
        QVERIFY(used(state).isEmpty());
        auto grave=initial;
        for(const auto* hex:{"32c3f619040002000a0010000100000000","32c3f61904001000010004000100080000",
                              "3ec3f6190400040001","3f"}) grave.apply(QByteArray::fromHex(hex));
        QCOMPARE(used(grave).size(),1);
        QCOMPARE(used(grave).first().toMap()["summonOrigins"].toInt(),16);
        auto effect=initial;
        effect.apply(QByteArray::fromHex("46e322c00100020101000201302e021c01"));
        effect.apply(QByteArray::fromHex("4701"));
        effect.apply(QByteArray::fromHex("4801"));
        start(effect);
        effect.apply(QByteArray::fromHex("3f"));
        QVERIFY(used(effect).isEmpty());
        for(const auto* hex:{"3201000000000000000008000100000000","3202000000000000000008040100000000"})
            initial.apply(QByteArray::fromHex(hex));
        auto pendulum=initial;
        start(pendulum);
        pendulum.apply(QByteArray::fromHex("3f"));
        QVERIFY(used(pendulum).isEmpty());
        initial.selectHandSummon(initial.instanceAt(0,2,0));
        start(initial);
        initial.apply(QByteArray::fromHex("3f"));
        QCOMPARE(used(initial).size(),1);
    }
    void faceUpHintFollowsOnlyThisCard() {
        DuelState state;
        for(const auto* hex:{"040005401f0000401f000028000f0028000f00","2800",
            "32562d0e05000000000004000100000000","32562d0e05000000000004010100000000",
            "46562d0e050004000100040061d5e25001","a0000400010663d5e250","4701","4901","4a"})
            state.apply(QByteArray::fromHex(hex));
        const auto used=[&](int slot){return state.effectUses(84815190,state.instanceAt(0,4,slot),0);};
        QCOMPARE(used(0).size(),2);
        QCOMPARE(used(1).size(),1);
        state.apply(QByteArray::fromHex("2801"));
        QCOMPARE(used(0).size(),1);
        QVERIFY(used(0).first().toMap()["faceUpHint"].toBool());
        QVERIFY(used(1).isEmpty());
        state.apply(QByteArray::fromHex("a0000400010763d5e250"));
        QVERIFY(used(0).isEmpty());
    }
    void fieldCountsAndHints() {
        DuelState state;
        auto send=[&](const char* frame){state.apply(QByteArray::fromHex(frame));};
        for(auto hex:{"040005401f0000401f000028000f0028000f00","2800","290400",
                     "32562d0e05000000000008050100000000","46562d0e050008050100080561d5e25001",
                     "a0000805010663d5e250","4701","4901","4a"})send(hex);
        const int id=state.instanceAt(0,8,5);
        const auto uses=[&]{return state.effectUses(84815190,id,0);};
        QCOMPARE(uses().size(),2);
        QVERIFY(!uses().first().toMap()["fieldReset"].toBool());
        send("2801");
        QCOMPARE(uses().size(),1);
        QVERIFY(uses().first().toMap()["faceUpHint"].toBool());
        send("a0000805010763d5e250");
        QVERIFY(uses().isEmpty());
        send("46562d0e050008050100080561d5e25001");send("4701");send("4901");send("4a");
        send("35562d0e050008050108");send("35562d0e050008050801");
        QVERIFY(uses().first().toMap()["fieldReset"].toBool());
        send("46562d0e050008050100080561d5e25001");send("4701");send("4901");send("4a");
        QVERIFY(!uses().last().toMap()["fieldReset"].toBool());
        send("32562d0e05000805010010000101000000");
        QVERIFY(uses().last().toMap()["fieldReset"].toBool());
    }
    void spellActivationAndFieldEffect() {
        DuelState state;
        const auto send=[&](const char* frame){state.apply(QByteArray::fromHex(frame));};
        for(const auto* hex:{"040005401f0000401f000028000f0028000f00","2800","290400","5a0001e322c001"})send(hex);
        auto check=[&](bool activation) {
            for(const auto* hex:{"46e322c001000802050008020000000001","4701","4901","4a"})send(hex);
            const auto uses=state.effectUses(29369059,0,0);
            QVERIFY(!uses.isEmpty());
            QCOMPARE(uses.last().toMap()["cardActivation"],QVariant(activation));
            QCOMPARE(uses.last().toMap()["ownTurn"],QVariant(true));
        };
        send("32e322c001000200010008020100000000");
        send("060008");
        state.selectActivation(state.instanceAt(0,8,2),true);
        check(true);
        QCOMPARE(state.effectUses(29369059,0,0).last().toMap()["idleActivation"],QVariant(true));
        check(false);
        QVERIFY(!state.effectUses(29369059,0,0).last().toMap()["idleActivation"].isValid());
        send("35e322c0010008020108");
        send("35e322c0010008020801");
        state.selectActivation(state.instanceAt(0,8,2),false,QStringLiteral("EFFECT_TYPE_TRIGGER_O"));
        check(true);
        QCOMPARE(state.effectUses(29369059,0,0).last().toMap()["idleActivation"],QVariant(false));
        QCOMPARE(state.effectUses(29369059,0,0).last().toMap()["triggerType"].toString(),QStringLiteral("EFFECT_TYPE_TRIGGER_O"));
        state.selectActivation(999,true);
        check(false);
        QVERIFY(!state.effectUses(29369059,0,0).last().toMap()["triggerType"].isValid());
        QVERIFY(!state.effectUses(29369059,0,0).last().toMap()["idleActivation"].isValid());
    }
    void effectTimingSurvivesPhaseChange() {
        DuelState state;
        for(const auto* hex:{"040005401f0000401f000028000f0028000f00","2800","290400",
                "32e322c001000000000008020500040002","a0000802050102000000","46e322c00100080205000802302e021c01",
                "4701","4901","4a","290002"})state.apply(QByteArray::fromHex(hex));
        const auto uses=state.effectUses(29369059,0,0);
        QCOMPARE(uses.size(),1);
        QCOMPARE(state.phase,0x200);
        QCOMPARE(uses.first().toMap()["phase"].toInt(),4);
        QCOMPARE(uses.first().toMap()["chain"].toInt(),1);
        QCOMPARE(uses.first().toMap()["turnCounter"].toInt(),2);
        // 墓地触发后又移到除外区，历史仍保存发动当时的移动来源与原因。
        for(const auto* hex:{"32e322c001000802050010000102000000","46e322c00100100000001000302e021c01",
                "4701","4901","4a","32e322c001001000010020000140000000"})state.apply(QByteArray::fromHex(hex));
        const auto moved=state.effectUses(29369059,0,0).last().toMap();
        QCOMPARE(moved["previousZone"].toInt(),8);
        QCOMPARE(moved["moveReason"].toUInt(),2u);
        QCOMPARE(moved["banishCost"],QVariant(false));
        for(const auto* hex:{"32e322c001002000010010000140000000","46e322c00100100000001000302e021c01",
                "530100100000","32e322c001001000010020000180000000","4701","4901","4a"})
            state.apply(QByteArray::fromHex(hex));
        const auto cost=state.effectUses(29369059,0,0).last().toMap();
        QCOMPARE(cost["banishCost"],QVariant(true));
        QVERIFY(!cost["targeted"].toBool());
    }
    void turnEffectHistoryFollowsReplay() {
        const QByteArray meta=R"({"players":["first","second"]})";
        QByteArray cache="YGEC1\n";wire::u32(cache,meta.size());cache+=meta;
        for(const auto* hex:{"040005401f0000401f000028000f0028000f00","2800",
                "32e322c001000000000008020500040002","46e322c00100080205000802302e021c01",
                "020400322e021c","4701","4b01","4901","4a","2801"}) {
            const auto frame=QByteArray::fromHex(hex);
            wire::u32(cache,frame.size());cache+=frame;
        }
        DuelSession session;
        QVERIFY(session.loadReplay(cache));
        session.seekReplay(5);
        const int id=session.state().instanceAt(0,8,2);
        QVERIFY(id);
        const auto uses=[&]{return session.state().effectUses(29369059,id,0);};
        QVERIFY(uses().isEmpty());
        session.seekReplay(6);
        QCOMPARE(uses().size(),1);
        QVERIFY(uses().first().toMap()["sameInstance"].toBool());
        QVERIFY(!uses().first().toMap()["activationNegated"].toBool());
        QVERIFY(session.state().effectUses(29369059,id,1).isEmpty());
        QVERIFY(!session.state().effectUses(29369059,id+1,0).first().toMap()["sameInstance"].toBool());
        session.seekReplay(9);
        session.swapReplayView();
        QCOMPARE(uses().size(),1);
        QCOMPARE(uses().first().toMap()["selectedOption"].toUInt(),29369059u*16+2);
        QCOMPARE(uses().first().toMap()["location"].toInt(),8);
        QVERIFY(uses().first().toMap()["activationNegated"].toBool());
        session.seekReplay(10);QVERIFY(uses().isEmpty());
        session.seekReplay(9);QCOMPARE(uses().size(),1);
        session.seekReplay(4);QVERIFY(uses().isEmpty());
    }
    void legacyImportMultipleClients() {
        QTemporaryDir temp;QVERIFY(temp.isValid());
        const auto user=temp.filePath("user"),one=temp.filePath("游戏 A"),two=temp.filePath("B"),three=temp.filePath("C");
        const auto library=MyCardLibrary::fromAppData(temp.filePath("roaming"));
        createMyCardRecords(library,{{"ygopro",one},{"ygopro2",two},{"mdpro3",three}});
        auto write=[](const QString& path,const QByteArray& data) {
            QVERIFY(QDir().mkpath(QFileInfo(path).absolutePath()));
            QFile file(path);QVERIFY(file.open(QIODevice::WriteOnly));QCOMPARE(file.write(data),data.size());
        };
        auto read=[](const QString& path) {
            QFile file(path);return file.open(QIODevice::ReadOnly)?file.readAll():QByteArray();
        };
        write(one+"/deck/sub/test.ydk","one");
        write(two+"/deck/sub/test.ydk","two");
        write(two+"/replay/old.yrp","yrp2a");
        write(three+"/Deck/copy.ydk","two");
        write(three+"/Replay/old.yrp","yrp2b");
        write(three+"/Replay/ignored.yrp3d","unsupported");
        write(library.directory+"/ygopro/replay/duplicate.yrp","yrp2a");
        write(library.directory+"/ygopro/deck/default.ydk","fallback");
        const auto database=read(library.database);
        LegacyImport migration;migration.configure(user,library);
        migration.discover();QTRY_VERIFY(!migration.busy());QVERIFY(migration.pending());
        QCOMPARE(migration.decks().size(),3);QCOMPARE(migration.replays().size(),2);
        QVERIFY(migration.decks()[0].startsWith("YGOPro "));
        QVERIFY(migration.decks()[1].startsWith("YGOPro2 "));
        QVERIFY(migration.replays()[1].startsWith("MDPro3 "));
        QVERIFY(!QFileInfo::exists(user+"/deck/sub/test.ydk"));
        migration.confirm({0,1},{0,1});QTRY_VERIFY(!migration.busy());
        QCOMPARE(read(user+"/deck/sub/test.ydk"),"one");QCOMPARE(read(user+"/deck/sub/test (2).ydk"),"two");
        QCOMPARE(read(user+"/replay/old.yrp"),"yrp2a");QCOMPARE(read(user+"/replay/old (2).yrp"),"yrp2b");
        QCOMPARE(read(three+"/Replay/old.yrp"),"yrp2b");QCOMPARE(read(library.database),database);
        migration.discover();QTRY_VERIFY(!migration.busy());QVERIFY(!migration.pending());
        migration.preview();QTRY_VERIFY(!migration.busy());
        QCOMPARE(migration.decks(),QStringList{"default.ydk"});QVERIFY(migration.replays().isEmpty());
        migration.preview(QUrl::fromLocalFile(three+"/Replay"));QTRY_VERIFY(!migration.busy());
        QVERIFY(migration.replays().isEmpty());QVERIFY(migration.decks().isEmpty());
    }
    void legacyImportEmptyLibraries() {
        QTemporaryDir temp;QVERIFY(temp.isValid());
        const auto user=temp.filePath("user"),lib=temp.filePath("MyCardLibrary"),src=lib+"/ygopro";
        auto write=[](const QString& path,const QByteArray& data) {
            QVERIFY(QDir().mkpath(QFileInfo(path).absolutePath()));
            QFile file(path);QVERIFY(file.open(QIODevice::WriteOnly));QCOMPARE(file.write(data),data.size());
        };
        const auto deck=user+"/deck/sub/local.ydk",replay=user+"/replay/sub/local.yrp";
        write(user+"/deck/readme.txt","deck");write(user+"/replay/other.zip","zip");
        QSettings(user+"/import.ini",QSettings::IniFormat).setValue("ygopro/offered",true);
        auto check=[&](bool decks,bool replays) {
            LegacyImport migration;migration.configure(user,{lib,{}});
            migration.discover();QTRY_VERIFY(!migration.busy());
            QCOMPARE(migration.pending(),decks || replays);
            QCOMPARE(migration.decks(),decks?QStringList{"old.ydk"}:QStringList{});
            QCOMPARE(migration.replays(),replays?QStringList{"old.yrp"}:QStringList{});
            if(!decks && !replays)QVERIFY(migration.folder().isEmpty());
            migration.dismiss();
        };
        check(false,false);
        write(src+"/deck/old.ydk","#main\n123\n");write(src+"/replay/old.yrp","yrp1old");
        check(true,true);
        write(deck,"#main\n456\n");
        check(false,true);
        write(replay,"yrp1local");
        check(false,false);
        QVERIFY(QFile::rename(deck,deck+".bak"));
        check(true,false);
        QVERIFY(QFile::rename(replay,replay+".bak"));
        check(true,true);
    }
    void legacyImportPreviewAndSelectiveCopy() {
        QTemporaryDir temp;QVERIFY(temp.isValid());
        const auto user=temp.filePath("user"),lib=temp.filePath("MyCardLibrary"),src=lib+"/ygopro";
        auto write=[](const QString& path,const QByteArray& data) {
            QVERIFY(QDir().mkpath(QFileInfo(path).absolutePath()));
            QFile file(path);QVERIFY(file.open(QIODevice::WriteOnly));QCOMPARE(file.write(data),data.size());
        };
        auto read=[](const QString& path) {
            QFile file(path);return file.open(QIODevice::ReadOnly)?file.readAll():QByteArray();
        };
        const auto deck=QStringLiteral("/deck/比赛/决赛.ydk");
        write(src+deck,"#main\n123\n");write(user+deck,"#main\n456\n");
        write(src+"/replay/a.yrp","yrp1first");write(src+"/replay/b.yrp","yrp1second");
        write(src+"/replay/repeat.yrp","yrp1first");write(user+"/replay/renamed.yrp","yrp1first");
        write(src+"/replay/no.zip","zip");write(src+"/system.conf","ignore");
        LegacyImport migration;migration.configure(user,{lib,{}});
        migration.preview();QTRY_VERIFY(!migration.busy());QVERIFY(!migration.pending());
        QCOMPARE(migration.decks(),QStringList{deck.mid(6)});
        QCOMPARE(migration.replays(),QStringList{"b.yrp"});
        QVERIFY(!QFileInfo::exists(user+"/replay/b.yrp"));
        migration.dismiss();migration.discover();QTRY_VERIFY(!migration.busy());QVERIFY(!migration.pending());
        QVERIFY(migration.folder().isEmpty());
        migration.preview(QUrl::fromLocalFile(src+"/deck"));QTRY_VERIFY(!migration.busy());
        migration.confirm({0,0,-1,20},{});QTRY_VERIFY(!migration.busy());
        const auto target=user+QStringLiteral("/deck/比赛/决赛 (2).ydk");
        QCOMPARE(read(target),"#main\n123\n");QCOMPARE(read(user+deck),"#main\n456\n");
        QCOMPARE(read(src+deck),read(target));
        QCOMPARE(QFileInfo(target).lastModified(),QFileInfo(src+deck).lastModified());
        QVERIFY(!QFileInfo::exists(user+"/replay/b.yrp"));
        migration.preview();QTRY_VERIFY(!migration.busy());QVERIFY(migration.decks().isEmpty());
        write(src+"/replay/b.yrp","yrp1changed");
        migration.confirm({},{0});QTRY_VERIFY(!migration.busy());
        QVERIFY(!migration.message().isEmpty());QVERIFY(!QFileInfo::exists(user+"/replay/b.yrp"));
        migration.preview();QTRY_VERIFY(!migration.busy());
        migration.confirm({},{0});QTRY_VERIFY(!migration.busy());
        QCOMPARE(read(user+"/replay/b.yrp"),"yrp1changed");
        QVERIFY(!QFileInfo::exists(user+"/replay/no.zip"));QVERIFY(!QFileInfo::exists(user+"/system.conf"));
        migration.preview();QTRY_VERIFY(!migration.busy());
        QVERIFY(migration.replays().isEmpty());QVERIFY(migration.decks().isEmpty());
        migration.preview(QUrl::fromLocalFile(user));QTRY_VERIFY(!migration.busy());
        QVERIFY(migration.folder().isEmpty());
        write(lib+"/ygopro2/deck/other.ydk","#main\n999\n");
        migration.preview();QTRY_VERIFY(!migration.busy());QCOMPARE(migration.folder(),lib+"/ygopro2");
        QCOMPARE(migration.decks(),QStringList{"other.ydk"});
    }
    void handMemoryPreferenceSurvivesRestart() {
        QTemporaryDir dir;QVERIFY(dir.isValid());
        QCoreApplication::setOrganizationName("SRDS.Tests");
        QCoreApplication::setApplicationName("HandMemoryPreferences");
        QSettings::setDefaultFormat(QSettings::IniFormat);
        QSettings::setPath(QSettings::IniFormat,QSettings::UserScope,dir.path());
        {
            ClientController client;
            QVERIFY(!client.duelSession().handMemory());
            client.duelSession().setHandMemory(true);
        }
        {
            ClientController restored;
            QVERIFY(restored.duelSession().handMemory());
            restored.duelSession().setHandMemory(false);
        }
        QVERIFY(!ClientController().duelSession().handMemory());
    }
    void autoRpsPreferenceSurvivesRestart() {
        QTemporaryDir dir;QVERIFY(dir.isValid());
        QCoreApplication::setOrganizationName("SRDS.Tests");
        QCoreApplication::setApplicationName("AutoRpsPreferences");
        QSettings::setDefaultFormat(QSettings::IniFormat);
        QSettings::setPath(QSettings::IniFormat,QSettings::UserScope,dir.path());
        {
            ClientController client;
            QVERIFY(!client.autoRps());
            client.setAutoRps(true);
        }
        {
            ClientController restored;
            QVERIFY(restored.autoRps());
            restored.setAutoRps(false);
        }
        QVERIFY(!ClientController().autoRps());
    }
    void replayAutoSavePreferenceSurvivesRestart() {
        QTemporaryDir dir;QVERIFY(dir.isValid());
        QCoreApplication::setOrganizationName("SRDS.Tests");
        QCoreApplication::setApplicationName("ReplayPreferences");
        QSettings::setDefaultFormat(QSettings::IniFormat);
        QSettings::setPath(QSettings::IniFormat,QSettings::UserScope,dir.path());
        {
            ClientController client;
            QVERIFY(!client.autoSaveReplays());
            client.setAutoSaveReplays(true);
        }
        {
            ClientController restored;
            QVERIFY(restored.autoSaveReplays());
            restored.setAutoSaveReplays(false);
        }
        QVERIFY(!ClientController().autoSaveReplays());
    }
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
    void renameDeckKeepsDraftAndSelection() {
        QTemporaryDir dir;QVERIFY(dir.isValid());
        QCoreApplication::setOrganizationName("SRDS.Tests");
        QCoreApplication::setApplicationName("RenameDeck");
        QSettings::setDefaultFormat(QSettings::IniFormat);
        QSettings::setPath(QSettings::IniFormat,QSettings::UserScope,dir.path());
        const auto user=dir.filePath("user");
        const auto folder=user+"/deck/比赛";
        QVERIFY(QDir().mkpath(folder));
        const auto source=QUrl::fromLocalFile(folder+"/原名.ydk");
        const auto target=QUrl::fromLocalFile(folder+"/青眼 A #1.ydk");
        const auto other=QUrl::fromLocalFile(folder+"/另一个.ydk");
        const QByteArray bytes="#created by test\n#main\n89631139\n53129443\n#extra\n23995346\n!side\n14558127\n";
        QFile original(source.toLocalFile());QVERIFY(original.open(QIODevice::WriteOnly));
        QCOMPARE(original.write(bytes),bytes.size());original.close();
        DeckList empty;QString error;QVERIFY(empty.write(other,error));
        ClientController client;client.setManagedUserRoot(user);client.enableHome();
        auto* doc=qobject_cast<DeckDocument*>(client.deckEditor());
        QVERIFY(doc->open(source));
        const auto saved=doc->data();
        QVERIFY(doc->remove(0,0));
        const auto draft=doc->data();
        QVERIFY(!doc->renameDeck(other,"新名").isEmpty());
        for(const auto& name:QStringList{"", "另一个", "../other", "NUL", "a/b"}) {
            QVERIFY(!doc->renameDeck(source,name).isEmpty());
            QCOMPARE(doc->file(),source);QCOMPARE(doc->data(),draft);
        }
        doc->beginSide(empty,empty);QVERIFY(!doc->renameDeck(source,"换备").isEmpty());doc->endSide();
        QCOMPARE(doc->renameDeck(source,"原名"),QString());
        QCOMPARE(doc->renameDeck(source,"青眼 A #1.ydk"),QString());
        QCOMPARE(doc->file(),target);QCOMPARE(client.deckFiles().size(),2);
        QVERIFY(!original.exists());
        QFile renamed(target.toLocalFile());QVERIFY(renamed.open(QIODevice::ReadOnly));
        QCOMPARE(renamed.readAll(),bytes);renamed.close();
        QCOMPARE(doc->data(),draft);QVERIFY(doc->dirty());QVERIFY(doc->canUndo());
        QCOMPARE(QSettings().value("home/deck").toUrl(),target);
        ClientController restored;restored.setManagedUserRoot(user);restored.enableHome();
        QCOMPARE(qobject_cast<DeckDocument*>(restored.deckEditor())->file(),target);
        QVERIFY(doc->undo());QCOMPARE(doc->data(),saved);QVERIFY(!doc->dirty());
        QVERIFY(doc->remove(2,0));QVERIFY(doc->save(doc->file()));QVERIFY(!original.exists());
        DeckList read;QVERIFY(DeckList::read(target,read,error));QCOMPARE(read.data(),doc->data());
        QVERIFY(empty.write(target,error));QVERIFY(!doc->renameDeck(target,"已变动").isEmpty());
        QCOMPARE(doc->file(),target);QVERIFY(renamed.exists());
    }
    void saveDeckCopyAndRecycle() {
        QTemporaryDir dir;QVERIFY(dir.isValid());
        const auto library=dir.filePath("deck");
        QVERIFY(QDir().mkpath(library+"/比赛"));
        const auto source=QUrl::fromLocalFile(library+"/比赛/青眼.ydk");
        DeckList original;QString error;
        original.zones[0]={89631139,53129443,89631139};
        original.zones[1]={23995346,84013237};
        original.zones[2]={14558127,10045474};
        QVERIFY(original.write(source,error));
        DeckDocument doc;doc.setLibraryDirectory(library);
        QVERIFY(doc.open(source));QVERIFY(doc.remove(0,0));
        const auto draft=doc.data();
        for(const auto& name:QStringList{"","青眼.ydk","../other","A:B","NUL","a/b",QString(252,'a')}) {
            QVERIFY(!doc.saveAs(name).isEmpty());
            QCOMPARE(doc.file(),source);QVERIFY(doc.dirty());QVERIFY(doc.canUndo());
        }
        const auto exported=QUrl::fromLocalFile(dir.filePath("export.ydk"));
        QVERIFY(doc.exportFile(exported));QCOMPARE(doc.file(),source);QVERIFY(doc.dirty());
        DeckList read;QVERIFY(DeckList::read(exported,read,error));QCOMPARE(read.data(),draft);
        QVERIFY(!doc.exportFile(source));
        const auto name=doc.suggestedCopyName();
        QVERIFY(doc.saveAs(name+".YDK").isEmpty());
        const auto copy=QUrl::fromLocalFile(library+"/比赛/青眼 - 副本.ydk");
        QCOMPARE(doc.file(),copy);QCOMPARE(doc.data(),draft);QVERIFY(!doc.dirty());QVERIFY(!doc.canUndo());
        QVERIFY(DeckList::read(copy,read,error));QCOMPARE(read.data(),draft);
        QVERIFY(doc.remove(1,0));QVERIFY(doc.save(doc.file()));
        QVERIFY(doc.open(source));QCOMPARE(doc.data(),original.data());
        QVERIFY(doc.suggestedCopyName()!=name);
        QVERIFY(doc.open(copy));QCOMPARE(doc.data()["extra"].toList().size(),1);
        int attempts=0;
        doc.setRecycler([&](const QString& path){
            return ++attempts>1 && QFile::rename(path,dir.filePath("recycled.ydk"));
        });
        doc.beginSide(original,original);
        QVERIFY(!doc.saveAs("side").isEmpty());QVERIFY(!doc.recycleDeck(copy).isEmpty());
        doc.endSide();QVERIFY(doc.remove(2,0));
        QVERIFY(!doc.recycleDeck(source).isEmpty());
        QVERIFY(original.write(copy,error));
        QVERIFY(!doc.recycleDeck(copy).isEmpty());QCOMPARE(attempts,0);
        QVERIFY(doc.open(copy));QVERIFY(doc.remove(2,0));
        QVERIFY(!doc.recycleDeck(copy).isEmpty());QCOMPARE(attempts,1);
        QVERIFY(doc.dirty());QVERIFY(doc.canUndo());QCOMPARE(doc.file(),copy);QVERIFY(QFile::exists(copy.toLocalFile()));
        QVERIFY(doc.recycleDeck(copy).isEmpty());QVERIFY(!QFile::exists(copy.toLocalFile()));
        QVERIFY(doc.file().isEmpty());QVERIFY(!doc.dirty());QVERIFY(!doc.canUndo());
        QVERIFY(DeckList::read(source,read,error));QCOMPARE(read.data(),original.data());
        doc.setLibraryDirectory(library,false);
        QVERIFY(doc.open(exported));QVERIFY(!doc.recycleDeck(exported).isEmpty());QCOMPARE(attempts,2);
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
    void replayTitlesUseMainDeckAndWebsiteRuleOrder() {
        QTemporaryDir dir;QVERIFY(dir.isValid());
        QVERIFY(QDir().mkpath(dir.filePath("replay")));
        QFile names(dir.filePath("mycard-deck-rules.json"));
        QVERIFY(names.open(QIODevice::WriteOnly));
        names.write(R"({"version":1,"rules":[
            {"label":"B","cards":[99]},{"label":"A","cards":[1,11],"match":"all"},
            {"label":"B","cards":[2]},{"label":"A","cards":[11,3]},
            {"label":"C","cards":[4]},{"label":"后缀","cards":[5]}
        ],"hidden_home_art":["后缀"]})");
        names.close();
        QByteArray body=wire::utf16("North",20)+wire::utf16("South",20);
        for(int n:{8000,5,1,5<<16,60,5,11,3,2,2,4,4,4})wire::u32(body,n);
        for(int i=8;i<60;++i)wire::u32(body,8);
        for(int n:{1,99,60})wire::u32(body,n);
        for(int i=0;i<60;++i)wire::u32(body,8);
        for(int n:{1,1})wire::u32(body,n);
        QFile replay(dir.filePath("replay/fixture.yrp"));
        QVERIFY(replay.open(QIODevice::WriteOnly));
        QByteArray header="yrp1";
        for(int n:{0x1362,16,0,int(body.size()),1700000000,0,0})wire::u32(header,n);
        replay.write(header+body);replay.close();
        ReplayIndex index(nullptr);
        index.scan(dir.filePath("replay"),CardCatalog{});
        QTRY_VERIFY(!index.busy());
        QCOMPARE(index.rowCount(),1);
        const auto record=index.get(0);
        QCOMPARE(record["first"].toMap()["series"].toString(),QStringLiteral("60ABC后缀"));
        QCOMPARE(record["second"].toMap()["series"].toString(),QStringLiteral("未识别"));
    }
    void replayWebsiteNamesStayPrivateAndUseRevisionCache() {
        QTemporaryDir dir;
        const auto folder=dir.filePath("replay");
        QVERIFY(QDir().mkpath(folder));
        QByteArray body=wire::utf16("Private",20)+wire::utf16("Other",20);
        for(int n:{8000,2,1,5<<16,3,3,1,3,1,9999,3,1,3,3,0})wire::u32(body,n);
        QByteArray header="yrp1";
        for(int n:{0x1362,16,0,int(body.size()),0,0,0})wire::u32(header,n);
        QFile file(folder+"/secret.yrp");QVERIFY(file.open(QIODevice::WriteOnly));
        file.write(header+body);file.close();
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost));
        int checks=0,requests=0;
        QByteArray revision(64,'a');
        QString name=QStringLiteral("海皇");
        connect(&server,&QTcpServer::newConnection,&server,[&]{
            auto* socket=server.nextPendingConnection();
            connect(socket,&QTcpSocket::readyRead,socket,[&,socket]{
                auto data=socket->property("data").toByteArray()+socket->readAll();
                socket->setProperty("data",data);
                const auto end=data.indexOf("\r\n\r\n");
                if(end<0)return;
                const auto payload=data.mid(end+4);
                QJsonObject response{{"revision",QString::fromLatin1(revision)}};
                if(data.startsWith("POST /names ")) {
                    if(!payload.endsWith('}'))return;
                    QCOMPARE(payload,QByteArray(R"({"decks":[[1,3,3]]})"));
                    ++requests;response["names"]=QJsonArray{name};
                } else {
                    QVERIFY(data.startsWith("GET /names "));++checks;
                }
                QVERIFY(!data.contains("Private") && !data.contains("secret.yrp"));
                const auto json=QJsonDocument(response).toJson(QJsonDocument::Compact);
                socket->write("HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: "+QByteArray::number(json.size())+"\r\n\r\n"+json);
                socket->disconnectFromHost();
            });
        });
        ReplayIndex index(nullptr);
        index.setTitleSource(QUrl(QString("http://127.0.0.1:%1/names").arg(server.serverPort())));
        index.filter(name);
        index.scan(folder,CardCatalog{});
        QTRY_COMPARE(index.rowCount(),1);
        QCOMPARE(index.get(0)["second"].toMap()["series"].toString(),name);
        QCOMPARE(index.deck(0,0).zones[0],QVector<quint32>({3,1,3}));
        QCOMPARE(requests,1);
        index.scan(folder,CardCatalog{});
        QTRY_COMPARE(checks,2);QTRY_COMPARE(index.rowCount(),1);
        QTest::qWait(40);QCOMPARE(requests,1);
        revision.fill('b');name=QStringLiteral("新命名");
        index.scan(folder,CardCatalog{});
        QTRY_COMPARE(requests,2);QTRY_COMPARE(index.rowCount(),0);
        index.clear();
        ReplayIndex offline(nullptr);
        offline.setTitleSource({});
        offline.scan(folder,CardCatalog{});
        QTRY_COMPARE(offline.rowCount(),1);
        QCOMPARE(offline.get(0)["first"].toMap()["series"].toString(),name);
        QCOMPARE(checks,3);
    }
    void replayCardIdsOnlyReplaceMissingTemporaryCodes() {
        QTemporaryDir dir;QVERIFY(dir.isValid());
        makeDatabase(dir.filePath("cards.cdb"));
        CardCatalog catalog;QString error;QVERIFY(catalog.load(dir.path(),&error));
        QVERIFY(QDir().mkpath(dir.filePath("replay")));
        QFile map(dir.filePath("replay-card-ids.json"));
        QVERIFY(loadReplayCardIds(dir.path()).isEmpty());
        QVERIFY(map.open(QIODevice::WriteOnly));
        map.write(R"({"version":1,"pairs":[[101000001,89631139],[101000001,2]]})");map.close();
        QVERIFY(loadReplayCardIds(dir.path()).isEmpty());
        QVERIFY(map.open(QIODevice::WriteOnly|QIODevice::Truncate));
        map.write(R"({"version":1,"pairs":[[101000001,89631139],[101000002,2],[101000003,89631139]]})");map.close();
        const auto ids=loadReplayCardIds(dir.path());QCOMPARE(ids.size(),3);
        QByteArray body=wire::utf16("North",20)+wire::utf16("South",20);
        for(int n:{8000,1,1,5<<16,1,101000001,1,101000002,1,101000003,1,101000001})wire::u32(body,n);
        body.append(QByteArray::fromHex("040120abff"));
        QByteArray bytes="yrp1";
        for(int n:{0x1362,16,0,int(body.size()),1700000000,0,0})wire::u32(bytes,n);
        bytes+=body;
        QFile file(dir.filePath("replay/test.yrp"));QVERIFY(file.open(QIODevice::WriteOnly));file.write(bytes);file.close();
        auto setup=readReplaySetup(file.fileName());
        setup.resolveCardIds(ids,[](quint32 code){return code==89631139 || code==101000003;});
        QCOMPARE(setup.decks[0][0].first(),89631139u);
        QCOMPARE(setup.decks[0][1].first(),101000002u);
        QCOMPARE(setup.decks[1][0].first(),101000003u);
        QCOMPARE(setup.decks[1][1].first(),89631139u);
        QCOMPARE(setup.actions,QByteArray::fromHex("040120abff"));
        ReplayIndex index(nullptr);
        index.scan(dir.filePath("replay"),catalog);QTRY_VERIFY(!index.busy());
        index.filter(QStringLiteral("青眼白龙 101000001 89631139"));QCOMPARE(index.rowCount(),1);
        QCOMPARE(index.get(0)["first"].toMap()["opening"].toList().first().toUInt(),89631139u);
        QCOMPARE(index.deck(0,0).zones[0],QVector<quint32>{89631139});
        QCOMPARE(index.deck(0,1).zones[1],QVector<quint32>{89631139});
        QVERIFY(index.deck(0,0).zones[2].isEmpty());
        QVERIFY(index.deck(0,2).zones[0].isEmpty());
        QVERIFY(index.deck(-1,0).zones[0].isEmpty());
        DeckDocument copy;copy.openSnapshot(index.deck(0,0));
        QVERIFY(!copy.dirty() && !copy.canUndo() && copy.file().isEmpty());
        QVERIFY(copy.remove(0,0));QVERIFY(copy.dirty());QVERIFY(copy.undo());QVERIFY(!copy.dirty());
        const auto saved=QUrl::fromLocalFile(dir.filePath("copy.ydk"));
        QVERIFY(copy.save(saved));
        DeckList restored;QString readError;QVERIFY(DeckList::read(saved,restored,readError));
        QCOMPARE(restored.data(),index.deck(0,0).data());
        QVERIFY(file.open(QIODevice::ReadOnly));QCOMPARE(file.readAll(),bytes);
    }
    void automaticLegacyMatchGrouping() {
        QTemporaryDir dir;QVERIFY(dir.isValid());
        const auto root=dir.filePath("replay");QVERIFY(QDir().mkpath(root));
        const auto saved=QDateTime(QDate(2026,12,23),QTime(19,0,31));
        const auto stamp=[](QDateTime t){return t.toString("yyyy-MM-dd HH-mm-ss");};
        const auto write=[&](QString name,int seconds,QString other="B",bool reverse=false,ReplayGame game={},QJsonObject room={}){
            QByteArray data="yrp1";
            for(int x:{0x1362,16,1,0,int(saved.toSecsSinceEpoch())+seconds,0,0})wire::u32(data,x);
            data+=wire::utf16(reverse?other:QString("A"),20)+wire::utf16(reverse?QString("A"):other,20);
            for(int x:{8000,5,1,0,1,89631139,0,0,0})wire::u32(data,x);
            QFile f(root+"/"+name+".yrp");QVERIFY(f.open(QIODevice::WriteOnly|QIODevice::NewOnly));
            const auto bytes=attachReplayChat(data,{},game,room);
            QCOMPARE(f.write(bytes),bytes.size());
        };
        const auto base=stamp(saved),next=stamp(saved.addSecs(1)),again=stamp(saved.addSecs(1800));
        write(base,-900);write(base+" (2)",-600,"B",true);write(next,-300);
        write(again,300);write(again+" (2)",900);
        QMap<QString,QByteArray> originals;
        for(const auto& name:QDir(root).entryList({"*.yrp"},QDir::Files)) {
            QFile f(root+"/"+name);QVERIFY(f.open(QIODevice::ReadOnly));originals[name]=f.readAll();
        }
        ReplayIndex index(nullptr);
        index.scan(root,CardCatalog{});QTRY_VERIFY(!index.busy());
        QCOMPARE(index.scanned(),5);QCOMPARE(index.rowCount(),2);
        const int row=index.get(0)["name"]==base?0:1;
        QCOMPARE(index.get(row)["games"].toList(),QVariantList({1,2,3}));
        QCOMPARE(index.get(1-row)["games"].toList(),QVariantList({1,2}));
        index.filter("G3");QCOMPARE(index.rowCount(),1);QCOMPARE(index.get(0)["name"].toString(),next);
        for(auto it=originals.cbegin();it!=originals.cend();++it) {
            QFile f(root+"/"+it.key());QVERIFY(f.open(QIODevice::ReadOnly));QCOMPARE(f.readAll(),it.value());
        }
        QVERIFY(index.renameReplay(index.get(0)["file"].toUrl(),"third").isEmpty());
        index.clear();
        ReplayIndex reopened(nullptr);
        reopened.scan(root,CardCatalog{});QTRY_VERIFY(!reopened.busy());
        QCOMPARE(reopened.rowCount(),2);
        reopened.filter("third");QCOMPARE(reopened.get(0)["game"].toInt(),3);
        reopened.filter("");
        // 新对手、漏号、重复开局、跨多秒、已有内嵌局号或损坏时，不猜测其余文件的局次。
        const auto group=[&](int minute){return stamp(saved.addSecs(minute*60));};
        write(group(40),2000);write(group(40)+" (2)",2100,"C");
        write(group(50),2600);write(group(50)+" (3)",2700);
        write(group(60),3300);write(group(60)+" (2)",3300);
        write(group(70),3700);write(stamp(saved.addSecs(4202)),3800);
        write(group(80),4500);write(group(80)+" (2)",4600,"B",false,{QUuid::createUuid(),3});
        write(group(90),4800);write(group(90)+" (2)",5000);
        QFile bad(root+"/"+group(90)+" (3).yrp");QVERIFY(bad.open(QIODevice::WriteOnly));bad.write("yrp");bad.close();
        write(group(100),6100);write(group(100)+" (2)",6200);
        write(group(110),-15000);write(group(110)+" (2)",6500);
        // 同秒保存的两份独立对局已经标明来源，不能推断为同一场比赛。
        write(group(120),6600,"B",false,{},{{"source","ordinary"}});
        write(group(120)+" (2)",6900,"B",false,{},{{"source","mycard-arena"}});
        reopened.scan(root,CardCatalog{});QTRY_VERIFY(!reopened.busy());
        QCOMPARE(reopened.scanned(),24);QCOMPARE(reopened.rowCount(),21);
        reopened.filter("G3");QCOMPARE(reopened.rowCount(),2);
        reopened.filter("G1");QCOMPARE(reopened.rowCount(),2);
        reopened.filter("");
        QVERIFY(QFile::rename(root+"/"+base+" (2).yrp",dir.filePath("away.yrp")));
        reopened.scan(root,CardCatalog{});QTRY_VERIFY(!reopened.busy());
        bool found=false;
        for(int i=0;i<reopened.rowCount();++i)
            if(reopened.get(i)["name"]==base) {
                QCOMPARE(reopened.get(i)["games"].toList(),QVariantList({1,3}));
                found=true;
            }
        QVERIFY(found);
    }
    void legacyMatchAcrossScanBatches() {
        QTemporaryDir dir;QVERIFY(dir.isValid());
        const auto root=dir.filePath("replay");QVERIFY(QDir().mkpath(root));
        QFile cache(root+"/replay-auto-matches.json");QVERIFY(cache.open(QIODevice::WriteOnly));
        cache.write("invalid");cache.close();
        const auto saved=QDateTime(QDate(2026,12,23),QTime(19,0,31));
        for(int i=0;i<67;++i) {
            const auto name=i==0 || i==66?saved.toString("yyyy-MM-dd HH-mm-ss")+(i?"":" (2)"):QString("note-%1").arg(i);
            QFile file(root+"/"+name+".yrp");QVERIFY(file.open(QIODevice::WriteOnly));
            QByteArray data="yrp1";
            for(int x:{0x1362,16,i,0,int(saved.toSecsSinceEpoch())-100-i,0,0})wire::u32(data,x);
            data+=wire::utf16("A",20)+wire::utf16("B",20);
            for(int x:{8000,5,1,0,1,89631139,0,0,0})wire::u32(data,x);
            QCOMPARE(file.write(data),data.size());QVERIFY(file.flush());
            QVERIFY(file.setFileTime(saved.addSecs(-i),QFileDevice::FileModificationTime));
        }
        ReplayIndex index(nullptr);
        index.scan(root,CardCatalog{});QTRY_VERIFY(!index.busy());
        QCOMPARE(index.scanned(),67);QCOMPARE(index.rowCount(),66);
        QCOMPARE(index.get(0)["games"].toList(),QVariantList({1,2}));
        QCOMPARE(index.get(0)["game"].toInt(),1);
        QVERIFY(cache.open(QIODevice::ReadOnly));QCOMPARE(cache.readAll(),QByteArray("invalid"));
    }
    void legacyReplayGroupsRequireMatchingContent() {
        QTemporaryDir dir;QVERIFY(dir.isValid());
        const auto root=dir.filePath("replay");QVERIFY(QDir().mkpath(root));
        const auto match=QUuid::createUuid();
        QJsonArray records;
        for(int n:{1,2,3}) {
            QByteArray data="yrp1";
            const int started=1700000000+n;
            for(int x:{0x1362,16,n,0,started,0,0})wire::u32(data,x);
            data+=wire::utf16("first",20)+wire::utf16("second",20);
            for(int x:{8000,5,1,0,1,100+n,0,0,0})wire::u32(data,x);
            records.append(QJsonObject{{"started",started},{"match",match.toString(QUuid::WithoutBraces)},
                {"game",n},{"sha256",QString::fromLatin1(QCryptographicHash::hash(data,QCryptographicHash::Sha256).toHex())}});
            if(n==2)data[12]=4; // 开局时间相同，种子不同，不能误合并。
            QFile file(root+QString("/renamed-%1.yrp").arg(n));QVERIFY(file.open(QIODevice::WriteOnly));
            QCOMPARE(file.write(data),data.size());
        }
        QFile meta(root+"/replay-matches.json");QVERIFY(meta.open(QIODevice::WriteOnly));
        meta.write(QJsonDocument(records).toJson());meta.close();
        CardCatalog catalog;ReplayIndex index(nullptr);
        index.scan(root,catalog);QTRY_VERIFY(!index.busy());
        QCOMPARE(index.scanned(),3);QCOMPARE(index.rowCount(),2);
        const int row=index.get(0).contains("game")?0:1;
        QCOMPARE(index.get(row)["games"].toList(),QVariantList({1,3}));
        index.selectGame(row,3);QCOMPARE(index.get(row)["name"].toString(),QString("renamed-3"));
        QVERIFY(!index.get(1-row).contains("game"));
    }
    void replayRenameAndSystemRecycle() {
        QTemporaryDir dir;QVERIFY(dir.isValid());
        const auto root=dir.filePath("replay"),recycled=dir.filePath("recycled.yrp");
        QVERIFY(QDir().mkpath(root+"/2026"));
        const auto create=[](const QString& path,const QByteArray& content){
            QFile file(path);QVERIFY(file.open(QIODevice::WriteOnly|QIODevice::NewOnly));
            QCOMPARE(file.write(content),content.size());
        };
        const auto read=[](const QString& path){
            QFile file(path);return file.open(QIODevice::ReadOnly)?file.readAll():QByteArray();
        };
        const auto source=QUrl::fromLocalFile(root+"/2026/one.yrp");
        const auto other=QUrl::fromLocalFile(root+"/2026/two.yrp");
        const auto outside=QUrl::fromLocalFile(dir.filePath("one.yrp"));
        create(source.toLocalFile(),"original");create(other.toLocalFile(),"other");create(outside.toLocalFile(),"outside");
        ReplayIndex index(nullptr);CardCatalog catalog;
        int calls=0;bool available=false;
        index.setRecycler([&](const QString& path){
            ++calls;
            return available && QFile::rename(path,recycled);
        });
        index.scan(root,catalog);QTRY_VERIFY(!index.busy());QCOMPARE(index.rowCount(),2);
        QVERIFY(!index.deleteReplay(outside).isEmpty());QCOMPARE(calls,0);
        for(const auto& bad:QStringList{"", "  ", "../escape", "a/b", "x\\y", "x:stream", "NUL", "com1.test", "two.yrp", "end."})
            QVERIFY2(!index.renameReplay(source,bad).isEmpty(),qPrintable(bad));
        QCOMPARE(read(source.toLocalFile()),"original");
        index.filter("one");QCOMPARE(index.rowCount(),1);
        const auto modified=index.get(0)["mtime"];
        QSignalSpy changed(&index,&ReplayIndex::dataChanged);
        QVERIFY(index.renameReplay(source,"one-final").isEmpty());
        QCOMPARE(changed.size(),1);
        QCOMPARE(index.get(0)["name"].toString(),"2026/one-final");
        QVERIFY(index.renameReplay(index.get(0)["file"].toUrl(),"one").isEmpty());
        QVERIFY(index.renameReplay(source,QStringLiteral(" 决赛 #2.yrp ")).isEmpty());
        QCOMPARE(index.rowCount(),0);QCOMPARE(index.scanned(),2);
        index.filter(QStringLiteral("决赛"));QCOMPARE(index.rowCount(),1);
        const auto renamed=QUrl::fromLocalFile(root+QStringLiteral("/2026/决赛 #2.yrp"));
        QCOMPARE(index.get(0)["file"].toUrl(),renamed);
        QCOMPARE(read(renamed.toLocalFile()),"original");
        QVERIFY(!index.deleteReplay(source).isEmpty());QCOMPARE(calls,0);
        QVERIFY(!index.deleteReplay(renamed).isEmpty());QCOMPARE(calls,1);
        QCOMPARE(read(renamed.toLocalFile()),"original");
        QCOMPARE(index.rowCount(),1);QCOMPARE(index.scanned(),2);
        available=true;
        QVERIFY(index.deleteReplay(renamed).isEmpty());QCOMPARE(calls,2);
        QCOMPARE(index.rowCount(),0);QCOMPARE(index.scanned(),1);
        index.filter("");QCOMPARE(index.get(0)["file"].toUrl(),other);
        QVERIFY(!QFile::exists(renamed.toLocalFile()));
        QVERIFY(!QFileInfo::exists(dir.filePath("replay-trash")));
        QCOMPARE(read(recycled),"original");
        QCOMPARE(QFileInfo(recycled).lastModified().toMSecsSinceEpoch(),modified.toLongLong());
        QVERIFY(!index.deleteReplay(renamed).isEmpty());QCOMPARE(calls,2);
        create(renamed.toLocalFile(),"new");
        QCOMPARE(read(renamed.toLocalFile()),"new");
        QCOMPARE(read(outside.toLocalFile()),"outside");
        index.scan(root,catalog);QTRY_VERIFY(!index.busy());QCOMPARE(index.rowCount(),2);
        QFile replaced(other.toLocalFile());QVERIFY(replaced.open(QIODevice::Append));replaced.write("!");replaced.close();
        QVERIFY(!index.deleteReplay(other).isEmpty());QCOMPARE(calls,2);
        QCOMPARE(read(other.toLocalFile()),"other!");
    }
    void replayFilterKeepsUnchangedMatches() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        for(int i=0;i<130;++i) {
            QFile file(dir.filePath(QString("game-%1.yrp").arg(i)));
            QVERIFY(file.open(QIODevice::WriteOnly));
            file.write("yrp2",4);
        }
        CardCatalog catalog;
        ReplayIndex index(nullptr);
        index.scan(dir.path(),catalog);
        QTRY_VERIFY(!index.busy());
        QSignalSpy resets(&index,&QAbstractItemModel::modelReset);
        for(const auto& text:{"g","ga","Gam","GAME","game-"}) index.filter(text);
        QCOMPARE(index.matched(),130);
        QCOMPARE(resets.size(),0);
        index.filter("game-12");
        QCOMPARE(index.matched(),11);
        index.filter("game-129");
        QCOMPARE(index.matched(),1);
        QCOMPARE(index.get(0)["name"].toString(),QString("game-129"));
        index.filter("game-128");
        QCOMPARE(index.get(0)["name"].toString(),QString("game-128"));
        index.filter("game-1");
        QCOMPARE(index.matched(),41);
        index.filter("game-1 e-129");
        QCOMPARE(index.matched(),1);
        index.filter("game-1","观战");
        QCOMPARE(index.matched(),0);
        index.filter("");
        QCOMPARE(index.matched(),130);
    }
    void replayIndexFiltersDuringScanAndCancelsOldResults() {
        QTemporaryDir dir;QVERIFY(dir.isValid());
        const auto old=dir.filePath("old"),current=dir.filePath("current");
        QVERIFY(QDir().mkpath(old));QVERIFY(QDir().mkpath(current));
        for(int i=0;i<130;++i) {
            QFile f(QDir(i==0?old:current).filePath(QString("game-%1.yrp").arg(i)));
            QVERIFY(f.open(QIODevice::WriteOnly));
            f.write("yrp2",4);
        }
        CardCatalog catalog;ReplayIndex index(nullptr);
        index.scan(old,catalog);
        index.clear();
        index.scan(current,catalog);
        index.filter("GAME-129");
        QTRY_VERIFY(!index.busy());
        QCOMPARE(index.scanned(),129);
        QCOMPARE(index.rowCount(),1);
        QCOMPARE(index.get(0)["name"].toString(),QString("game-129"));
        QVERIFY(!index.get(0)["problem"].toString().isEmpty());
        index.filter("");
        QCOMPARE(index.rowCount(),129);
        index.clear();
        QCOMPARE(index.rowCount(),0);
    }
    void runningBuildUsesOnlyThisProgramDirectory() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QCOMPARE(runningBuild(dir.path()),0);
        QFile file(dir.filePath("release.json"));
        const auto check=[&](const QByteArray& data,int expected) {
            QVERIFY(file.open(QIODevice::WriteOnly|QIODevice::Truncate));
            QCOMPARE(file.write(data),data.size());
            file.close();
            QCOMPARE(runningBuild(dir.path()),expected);
        };
        check("invalid",0);
        check(R"({"build":-1})",0);
        check(R"({"build":1.5})",0);
        check(R"({"build":7})",7);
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
    void homeDeckMatchesLibraryDuringRefresh() {
        QTemporaryDir dir;QVERIFY(dir.isValid());
        QCoreApplication::setOrganizationName("SRDS.Tests");
        QCoreApplication::setApplicationName("HomeDeckOrder");
        QSettings::setDefaultFormat(QSettings::IniFormat);
        QSettings::setPath(QSettings::IniFormat,QSettings::UserScope,dir.path());
        makeDatabase(dir.filePath("cards.cdb"));
        QVERIFY(QDir().mkpath(dir.filePath("deck/sub")));
        for(const auto& name:{"z","sub/b","sub/a"}) {
            QFile file(dir.filePath(QString("deck/%1.ydk").arg(name)));
            QVERIFY(file.open(QIODevice::ReadWrite));
            file.write("#main\n89631139\n#extra\n!side\n");
            QVERIFY(file.setFileTime(QDateTime(QDate(2026,1,QString(name)=="z"?1:2),QTime(12,0)),QFileDevice::FileModificationTime));
        }
        ClientController client;
        QVERIFY(client.loadData(QUrl::fromLocalFile(dir.path())));
        client.enableHome();
        auto* editor=qobject_cast<DeckDocument*>(client.deckEditor());
        const auto selected=editor->file();
        QCOMPARE(selected,QUrl::fromLocalFile(dir.filePath("deck/sub/a.ydk")));
        QCOMPARE(client.deckFiles().first().toMap()["file"].toUrl(),selected);
        QVERIFY(QFile::rename(dir.filePath("deck/sub/b.ydk"),dir.filePath("deck/sub/c.ydk")));
        QCOMPARE(client.deckFiles().at(1).toMap()["name"].toString(),QString("sub/c"));
        QCOMPARE(editor->file(),selected);
    }
    void deckPickerSharesPendingScan() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        for(const auto& folder:{"first","second"}) {
            const QDir root(dir.filePath(folder));
            QVERIFY(root.mkpath("deck"));
            makeDatabase(root.filePath("cards.cdb"));
            QFile f(root.filePath(QString("deck/%1.ydk").arg(folder)));
            QVERIFY(f.open(QIODevice::WriteOnly));
            f.write("#main\n89631139\n#extra\n!side\n");
        }
        ClientController client;
        const auto load=[&](const QString& folder){return client.loadData(QUrl::fromLocalFile(dir.filePath(folder)));};
        QVERIFY(load("first"));
        QSignalSpy ready(&client,&ClientController::deckFilesReady);
        // 在事件循环接收完成通知前重复打开、换目录，不能返回旧目录结果。
        QVERIFY(client.requestDeckFiles().isEmpty());
        QVERIFY(client.requestDeckFiles().isEmpty());
        QVERIFY(load("second"));
        QVERIFY(client.requestDeckFiles().isEmpty());
        QTRY_COMPARE(ready.size(),1);
        const auto list=ready.first().first().toList();
        QCOMPARE(list.size(),1);
        QCOMPARE(list.first().toMap().value("name").toString(),QString("second"));
        QCOMPARE(client.deckFiles(),list);
        const QDir deck(dir.filePath("second/deck"));
        QVERIFY(QFile::rename(deck.filePath("second.ydk"),deck.filePath("new.ydk")));
        QVERIFY(client.requestDeckFiles().isEmpty());
        QTRY_COMPARE(ready.size(),2);
        QCOMPARE(ready.last().first().toList().first().toMap()["name"].toString(),QString("new"));
    }
    void deckBoxesRefreshOnExternalChanges() {
        QTemporaryDir dir;QVERIFY(dir.isValid());
        const auto dbPath=dir.filePath("cards.cdb");
        makeDatabase(dbPath);
        {
            auto db=QSqlDatabase::addDatabase("QSQLITE","deck-box");db.setDatabaseName(dbPath);QVERIFY(db.open());
            QSqlQuery query(db);
            QVERIFY(query.exec("INSERT INTO datas(id,type) VALUES(10045474,33)"));
            QVERIFY(query.exec("INSERT INTO texts VALUES(10045474,'测试','')"));
        }
        QSqlDatabase::removeDatabase("deck-box");
        QVERIFY(QDir().mkpath(dir.filePath("deck")));
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(dir.path())));
        QFile file(dir.filePath("deck/test.ydk"));
        for(int i=0;i<3;++i) {
            QVERIFY(file.open(QIODevice::ReadWrite|QIODevice::Truncate));
            file.write(i==1?"#main\n89631139\n#extra\n!side\n10045474\n":"#main\n10045474\n#extra\n89631139\n!side\n");
            QVERIFY(file.setFileTime(QDateTime(QDate(2026,1,i+1),QTime(12,0)),QFileDevice::FileModificationTime));
            file.close();
            for(int read=0;read<2;++read) {
                const auto files=client.deckFiles();
                QCOMPARE(files.size(),1);
                QCOMPARE(files.first().toMap()["boxKind"].toString(),i==1?QString("normal"):QString("effect"));
                QCOMPARE(files.first().toMap()["counts"].toString(),i==1?QString("1 / 0 / 1"):QString("1 / 1 / 0"));
            }
        }
        QVERIFY(QDir().mkpath(dir.filePath("deck/sub")));
        const auto copy=dir.filePath("deck/sub/copy.ydk");
        QVERIFY(file.copy(copy));
        QCOMPARE(client.deckFiles().size(),2);
        QCOMPARE(client.deckFiles().size(),2);
        QVERIFY(QFile::rename(copy,dir.filePath("deck/sub/renamed.ydk")));
        const auto renamed=client.deckFiles();
        QCOMPARE(renamed.size(),2);
        QVERIFY(std::any_of(renamed.cbegin(),renamed.cend(),[](const QVariant& entry){
            return entry.toMap().value("name").toString()=="sub/renamed";
        }));
        QVERIFY(file.remove());
        QCOMPARE(client.deckFiles().size(),1);
        QVERIFY(QFile::remove(dir.filePath("deck/sub/renamed.ydk")));
        QVERIFY(client.deckFiles().isEmpty());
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
        QVERIFY(doc.add(1));DeckList match;match.zones[0]={2};doc.beginSide(match,match);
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
    void deckSectionsRefreshOnChange() {
        DeckDocument doc;
        int reads=0;
        doc.cardInfo=[&](quint32 code){++reads;return QVariantMap{{"name",QString::number(code)},{"type",17}};};
        QVERIFY(doc.add(123));
        const auto first=doc.sections();
        const int initial=reads;
        QCOMPARE(doc.sections(),first);
        QCOMPARE(reads,initial);
        doc.setBanlists({QVariantMap{{"limits",QVariantMap{{"123",1}}}}});
        const auto main=[&] {return doc.sections().first().toMap()["cards"].toList();};
        QCOMPARE(main().first().toMap()["limit"].toInt(),1);
        QVERIFY(doc.add(456));QCOMPARE(main().size(),2);
        QVERIFY(doc.undo());QCOMPARE(main().size(),1);
        doc.clear();QVERIFY(main().isEmpty());
    }
    void deckEditHistoryAndSingleCopies() {
        QTemporaryDir dir;DeckDocument doc;
        doc.cardInfo=[](quint32 id){return QVariantMap{{"name",QString::number(id)},{"type",id==3?0x2021:0x21},{"alias",id==2?1:0}};};
        const auto file=QUrl::fromLocalFile(dir.filePath("edit.ydk"));
        QVERIFY(doc.add(1));QVERIFY(doc.add(4));QVERIFY(doc.add(2,2));QVERIFY(doc.save(file));
        QVERIFY(doc.open(file));QVERIFY(!doc.canUndo());
        const auto saved=doc.data();
        QVERIFY(doc.duplicateCard(0,0));
        QCOMPARE(doc.data()["main"].toList(),QVariantList({1,1,4}));
        QVERIFY(!doc.duplicateCard(2,0));QVERIFY(doc.dirty());
        QVERIFY(doc.undo());QCOMPARE(doc.data(),saved);QVERIFY(!doc.dirty());QVERIFY(!doc.canUndo());
        QVERIFY(doc.add(3));QVERIFY(doc.duplicateCard(1,0));
        QCOMPARE(doc.data()["extra"].toList(),QVariantList({3,3}));
        QVERIFY(doc.duplicateCard(1,1));
        QCOMPARE(doc.data()["extra"].toList().size(),3);
        QVERIFY(!doc.duplicateCard(1,0));
        QVERIFY(doc.undo());QCOMPARE(doc.data()["extra"].toList().size(),2);
        QVERIFY(doc.undo());QCOMPARE(doc.data()["extra"].toList().size(),1);
        QVERIFY(doc.move(1,0,2));QVERIFY(doc.remove(0,0));
        DeckList match;match.zones[0]={1};doc.beginSide(match,match);
        QVERIFY(!doc.undo());QVERIFY(!doc.duplicateCard(0,0));QVERIFY(doc.move(0,0,2));
        doc.endSide();QVERIFY(doc.undo());QVERIFY(doc.undo());QVERIFY(doc.undo());
        QCOMPARE(doc.data(),saved);QVERIFY(!doc.dirty());
        QVERIFY(doc.remove(0,1));QVERIFY(doc.save(file));QVERIFY(doc.undo());QVERIFY(doc.dirty());
        doc.clear();QVERIFY(!doc.canUndo());
        for(int i=0;i<13;++i)QVERIFY(doc.add(4,2));
        QVERIFY(doc.add(1,2));QVERIFY(doc.duplicateCard(2,13));
        QCOMPARE(doc.data()["side"].toList().size(),15);QVERIFY(!doc.duplicateCard(2,13));
        QVERIFY(doc.undo());QCOMPARE(doc.data()["side"].toList().size(),14);
    }
    void deckSearchKeywordsLimitsAndArrows() {
        QTemporaryDir dir;const auto path=dir.filePath("cards.cdb");makeDatabase(path);
        {
            auto db=QSqlDatabase::addDatabase("QSQLITE","search-combined");db.setDatabaseName(path);QVERIFY(db.open());QSqlQuery q(db);
            QVERIFY(q.exec("ALTER TABLE datas ADD alias INTEGER DEFAULT 0"));
            QVERIFY(q.exec("ALTER TABLE datas ADD setcode INTEGER DEFAULT 0"));
            QVERIFY(q.exec("INSERT INTO datas(id,type,def,alias) VALUES(1,67108897,0x141,0),(2,67108897,0x40,1),(3,33,0x141,0)"));
            QVERIFY(q.exec("INSERT INTO texts VALUES(1,'星-龙','抽卡 魔法'),(2,'星-龙异画','抽卡 陷阱'),(3,'星龙','抽卡 魔法')"));
            QVERIFY(q.exec("WITH RECURSIVE seq(x) AS (SELECT 100 UNION ALL SELECT x+1 FROM seq WHERE x<320) INSERT INTO datas(id,type) SELECT x,2 FROM seq"));
            QVERIFY(q.exec("INSERT INTO texts SELECT id,'星龙支援','星龙' FROM datas WHERE id BETWEEN 100 AND 320"));
        }
        QSqlDatabase::removeDatabase("search-combined");
        CardCatalog c;QString error;QVERIFY(c.load(dir.path(),&error));
        const QVariantMap effects{{"effects",true}},limits{{"1",0},{"3",1},{"89631139",2}};
        // 卡号最大的通常怪兽必须排在前面，不能先按卡号截断再排序。
        const auto firstPage = c.deckSearch("",{});
        QCOMPARE(firstPage.size(),200);
        QCOMPARE(firstPage.first().toMap()["code"].toUInt(),89631139u);
        QCOMPARE(firstPage.last().toMap()["code"].toUInt(),295u);
        for(const auto& query:QStringList{"","星龙","星龙支援","星-龙 抽卡 -陷阱","-陷阱","89631139"}) {
            const auto full=c.deckSearch(query,effects);
            const auto rows=c.deckSearch(query,effects,{},CardCatalog::SearchResult::Summary);
            QCOMPARE(rows.size(),full.size());
            for(int i=0;i<rows.size();++i) {
                const auto row=rows[i].toMap();
                const auto expected=full[i].toMap();
                for(auto key:{"code","name","type","alias","baseRace","baseAttribute","level","attack","defense","leftScale","rightScale"})
                    QCOMPARE(row.value(key),expected.value(key));
                QVERIFY(!row.contains("image"));
            }
        }
        QCOMPARE(c.deckSearch("星-龙 抽卡 -陷阱",effects).size(),1);
        QCOMPARE(c.deckSearch("星+抽卡+-陷阱",effects).size(),2);
        QCOMPARE(c.deckSearch("\"抽卡 魔法\"",effects).size(),2);
        QCOMPARE(c.deckSearch("星龙",effects).first().toMap().value("code").toUInt(),3u);
        QCOMPARE(c.deckSearch("星龙",effects).size(),200);
        QCOMPARE(c.deckSearch("",{{"linkMarkers",0x40}}).size(),2);
        QCOMPARE(c.deckSearch("",{{"linkMarkers",0x140}}).size(),1);
        QCOMPARE(c.deckSearch("",{{"limitMask",1}},limits).size(),2);
        QCOMPARE(c.deckSearch("",{{"limitMask",6}},limits).size(),2);
        QCOMPARE(c.deckSearch("",{{"limitMask",1},{"linkMarkers",0x101}},limits).size(),1);
        QVERIFY(c.deckSearch("",{{"limitMask",1}}).isEmpty());
        // 同名异画沿用原卡限制。未列入禁限表的卡和明确允许三张的卡都属于无限制。
        QVERIFY(c.deckSearch("星-龙",{{"limitMask",8}},limits).isEmpty());
        QCOMPARE(c.deckSearch("星-龙",{{"limitMask",8}}).size(),2);
        QCOMPARE(c.deckSearch("星-龙",{{"limitMask",8}},{{"1",3}}).size(),2);
        QCOMPARE(c.deckSearch("星-龙",{{"limitMask",9}},limits).size(),2);
        QCOMPARE(c.deckSearch("星龙支援",{{"limitMask",8}},limits).size(),200);
    }
    void deckSearchMatchesSubtypeWithinCategory() {
        QTemporaryDir dir;const auto path=dir.filePath("cards.cdb");makeDatabase(path);
        {
            auto db=QSqlDatabase::addDatabase("QSQLITE","search-types");db.setDatabaseName(path);QVERIFY(db.open());QSqlQuery q(db);
            QVERIFY(q.exec("INSERT INTO datas(id,type) VALUES(1,0xA1),(2,0x82),(3,0x20002),(4,0x20004),(5,2),(6,4)"));
            QVERIFY(q.exec("INSERT INTO texts(id,name) SELECT id,'test' FROM datas WHERE id<7"));
        }
        QSqlDatabase::removeDatabase("search-types");
        CardCatalog catalog;QString error;QVERIFY(catalog.load(dir.path(),&error));
        const auto check=[&](int type,int subtype,int code) {
            const auto cards=catalog.deckSearch("",{{"type",type},{"subtype",subtype}});
            QCOMPARE(cards.size(),1);
            QCOMPARE(cards.first().toMap()["code"].toInt(),code);
        };
        check(1,0x80,1);check(2,0x80,2);
        check(2,0x20000,3);check(4,0x20000,4);
        check(2,0,5);check(4,0,6);
        QCOMPARE(catalog.deckSearch("",{{"type",2}}).size(),3);
        QCOMPARE(catalog.deckSearch("",{{"type",2},{"subtypes",QVariantList{0,0x80}}}).size(),2);
    }
    void deckSearchEffectFrameAndLevelRange() {
        QTemporaryDir dir;const auto path=dir.filePath("cards.cdb");makeDatabase(path);
        {
            auto db=QSqlDatabase::addDatabase("QSQLITE","search-frames");db.setDatabaseName(path);QVERIFY(db.open());QSqlQuery q(db);
            QVERIFY(q.exec("INSERT INTO datas(id,type,level) VALUES"
                "(1,0x21,3),(2,0x1021,4),(3,0x200021,6),(4,0x2000021,8),(5,0x21,9),"
                "(6,0xA1,6),(7,0x1000021,6),(8,0x61,6),(9,0x2021,6),(10,0x800021,6),(11,0x4000021,6),"
                "(12,0x1000061,8),(13,0x1201061,8)"));
            QVERIFY(q.exec("INSERT INTO texts(id,name) SELECT id,'test' FROM datas WHERE id<14"));
        }
        QSqlDatabase::removeDatabase("search-frames");
        CardCatalog catalog;QString error;QVERIFY(catalog.load(dir.path(),&error));
        QVariantMap filters{{"type",1},{"subtype",0x20}};
        QCOMPARE(catalog.deckSearch("",filters).size(),5);
        filters["levelMin"]=4;filters["levelMax"]=8;
        const auto matches=catalog.deckSearch("",filters);
        QCOMPARE(matches.size(),3);
        for(int i=0;i<3;++i)QCOMPARE(matches[i].toMap()["code"].toInt(),4-i);
        filters["levelMax"]=4;
        QCOMPARE(catalog.deckSearch("",filters).size(),1);
        filters["levelMax"]=3;
        QVERIFY(catalog.deckSearch("",filters).isEmpty());
        QCOMPARE(catalog.deckSearch("",{{"type",1},{"subtype",0x2000},{"level",6}}).size(),1);
        QVariantMap multi{{"type",1},{"subtypes",QVariantList{0x40,0x1000000}}};
        QCOMPARE(catalog.deckSearch("",multi).size(),4);
        multi["requiredTraits"]=0x1000|0x200000;
        const auto both=catalog.deckSearch("",multi);
        QCOMPARE(both.size(),1);QCOMPARE(both.first().toMap()["code"].toInt(),13);
        multi["subtypes"]=QVariantList{0x20,0x40};multi["requiredTraits"]=0;
        QCOMPARE(catalog.deckSearch("",multi).size(),8);
        multi["requiredTraits"]=0x1000|0x200000;
        QCOMPARE(catalog.deckSearch("",multi).size(),1);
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
        // 这张卡左右刻度为 8 和 1。至少有一侧落在所选范围内才匹配。
        QCOMPARE(c.deckSearch("",{{"scaleMin",0},{"scaleMax",1}}).size(),1);
        QCOMPARE(c.deckSearch("",{{"scaleMin",8},{"scaleMax",13}}).size(),1);
        QCOMPARE(c.deckSearch("",{{"scaleMin",0},{"scaleMax",13}}).size(),1);
        QVERIFY(c.deckSearch("",{{"scaleMin",2},{"scaleMax",7}}).isEmpty());
        QVERIFY(c.deckSearch("",{{"scaleMin",0},{"scaleMax",0}}).isEmpty());
        QVERIFY(c.deckSearch("",{{"scale",0}}).isEmpty());QVERIFY(c.deckSearch("",{{"attackMin",3000},{"attackMax",1000}}).isEmpty());
    }
    void detailUsesNamedSeriesFromCardAndExpansion() {
        QTemporaryDir dir;
        const auto path = dir.filePath("cards.cdb");
        makeDatabase(path);
        {
            auto db = QSqlDatabase::addDatabase("QSQLITE","series-data");
            db.setDatabaseName(path);
            QVERIFY(db.open());
            QSqlQuery q(db);
            QVERIFY(q.exec("ALTER TABLE datas ADD COLUMN alias INTEGER DEFAULT 0"));
            QVERIFY(q.exec("ALTER TABLE datas ADD COLUMN setcode INTEGER DEFAULT 0"));
            QVERIFY(q.exec("UPDATE datas SET setcode=0x00dd000110a200dd"));
            QVERIFY(q.exec("UPDATE texts SET desc='「Other」卡和「Other」怪兽、「old」、「Blue Eyes Dragon」'"));
            QVERIFY(q.exec("INSERT INTO datas(id,type,setcode) VALUES(2,2,0xa2),(3,4,0x33),(4,2,0)"));
            QVERIFY(q.exec("INSERT INTO texts(id,name) VALUES(2,'parent'),(3,'support'),(4,'Blue Eyes')"));
        }
        QSqlDatabase::removeDatabase("series-data");
        QFile base(dir.filePath("strings.conf"));
        QVERIFY(base.open(QIODevice::WriteOnly));
        base.write("!setname 0xdd Blue Eyes\tcomment\n!setname 0x10a2 old\n");
        base.write("!setname 0xa2 Parent\n!setname 0x33 Other\n");
        base.close();
        QVERIFY(QDir(dir.path()).mkdir("expansions"));
        QFile overrideFile(dir.filePath("expansions/names.conf"));
        QVERIFY(overrideFile.open(QIODevice::WriteOnly));
        overrideFile.write("!setname 0x10a2 Dark Magician|alias\n");
        overrideFile.close();
        ClientController c;
        QVERIFY(c.loadData(QUrl::fromLocalFile(dir.path())));
        c.inspectCode(89631139);
        QCOMPARE(c.detail()["series"].toStringList(), (QStringList{"Blue Eyes","Dark Magician"}));
        QCOMPARE(c.detail()["textSeries"].toStringList(), QStringList{"Other"});
        const auto parent = c.deckSearch("",{{"series","Parent"}});
        QCOMPARE(parent.size(),2);
        QCOMPARE(parent.first().toMap().value("code").toUInt(),89631139u);
        QCOMPARE(parent.last().toMap().value("code").toUInt(),2u);
        QCOMPARE(c.deckSearch("",{{"series","Parent"},{"type",2}}).size(),1);
        QCOMPARE(c.deckSearch("",{{"series","Dark Magician"}}).size(),1);
        const auto blue = c.deckSearch("",{{"series","Blue Eyes"}});
        QCOMPARE(blue.size(),1);
        QCOMPARE(blue.first().toMap().value("code").toUInt(),89631139u);
        QCOMPARE(blue.first().toMap().value("textSeries").toStringList(), QStringList{"Other"});
        QVERIFY(c.deckSearch("",{{"series","old"}}).isEmpty());
        c.inspectCode(1);
        QVERIFY(c.detail()["series"].toStringList().isEmpty());
    }
    void practiceHandSearchOrder() {
        QTemporaryDir dir;
        const auto path = dir.filePath("cards.cdb");
        makeDatabase(path,"舍利军贯");
        {
            auto db = QSqlDatabase::addDatabase("QSQLITE","practice-hand");
            db.setDatabaseName(path);
            QVERIFY(db.open());
            QSqlQuery q(db);
            QVERIFY(q.exec("INSERT INTO datas(id,type,level) VALUES(1,2,0),(2,33,4),(3,33,5),(4,4,0),"
                           "(5,65,6),(6,16385,7),(7,33,3),(8,2,0)"));
            QVERIFY(q.exec("INSERT INTO texts VALUES(1,'开饭啦','饭'),(2,'饭纲鞭',''),(3,'饭纲','饭'),"
                           "(4,'饭',''),(5,'饭团融合',''),(6,'饭团衍生物',''),(7,'军贯支援','「舍利军贯」'),"
                           "(8,'餐厅','吃饭')"));
        }
        QSqlDatabase::removeDatabase("practice-hand");
        CardCatalog catalog;
        QString error;
        QVERIFY(catalog.load(dir.path(),&error));
        const QJsonObject names{{"89631139",QJsonObject{{"sc_name","舍利饭军贯"}}}};
        catalog.setDisplay("local",names,{});
        const auto codes = [](const QVariantList& rows) {
            QList<quint32> result;
            for(const auto& row : rows) result.append(row.toMap()["code"].toUInt());
            return result;
        };
        QCOMPARE(codes(catalog.practiceHandSearch(" 饭 ")),QList<quint32>({4,3,2,1}));
        QCOMPARE(codes(catalog.practiceHandSearch("饭",2)),QList<quint32>({4,3}));
        QCOMPARE(codes(catalog.practiceHandSearch("舍利军贯")),QList<quint32>({89631139}));
        QVERIFY(catalog.practiceHandSearch("吃饭").isEmpty());
        QVERIFY(!catalog.search("吃饭").isEmpty());
        QCOMPARE(codes(catalog.practiceHandSearch("89631139")),QList<quint32>({89631139}));
        QVERIFY(catalog.practiceHandSearch("5").isEmpty());
        QVERIFY(catalog.practiceHandSearch("6").isEmpty());
        catalog.setDisplay("sc_name",names,{});
        QCOMPARE(codes(catalog.practiceHandSearch("饭",3)),QList<quint32>({4,89631139,3}));
    }
    void detailResolvesOtherCardNames() {
        QTemporaryDir dir;
        const auto path = dir.filePath("cards.cdb");
        makeDatabase(path,QStringLiteral("原卡"));
        {
            auto db = QSqlDatabase::addDatabase("QSQLITE","card-references");
            db.setDatabaseName(path);
            QVERIFY(db.open());
            QSqlQuery q(db);
            QVERIFY(q.exec("ALTER TABLE datas ADD COLUMN alias INTEGER DEFAULT 0"));
            QVERIFY(q.exec("ALTER TABLE datas ADD COLUMN setcode INTEGER DEFAULT 0"));
            QVERIFY(q.exec("INSERT INTO datas(id,type,alias) VALUES(1,2,2),(2,2,0),(3,2,0),(4,2,0),(5,2,0)"));
            QVERIFY(q.exec("INSERT INTO texts(id,name,desc) VALUES(1,'融合',''),(2,'融合','「原卡」'),"
                           "(3,'融合龙','「融合」'),(4,'系列支援','「融合」魔法卡'),(5,'龙支援','「融合龙」')"));
            QVERIFY(q.exec("UPDATE texts SET desc='「融合」「原卡」「融合」「未收录」「融」' WHERE id=89631139"));
        }
        QSqlDatabase::removeDatabase("card-references");
        QFile strings(dir.filePath("strings.conf"));
        QVERIFY(strings.open(QIODevice::WriteOnly));
        strings.write("!setname 0x46 融合\n");
        strings.close();
        ClientController c;
        QVERIFY(c.loadData(QUrl::fromLocalFile(dir.path())));
        c.inspectCode(89631139);
        const QVariantMap links{{"融合",2u}};
        QCOMPARE(c.detail().value("textCards").toMap(),links);
        QCOMPARE(c.search("原卡").first().toMap().value("textCards").toMap(),links);
        QCOMPARE(c.cardDetails(2).value("textCards").toMap().value("原卡").toUInt(),89631139u);
        const auto codes = [](const QVariantList& rows) {
            QList<quint32> ids;
            for(const auto& row : rows) ids.append(row.toMap().value("code").toUInt());
            return ids;
        };
        QCOMPARE(codes(c.search("融合")),QList<quint32>({2,1,89631139,3,5,4}));
        QCOMPARE(codes(c.search("魔法卡")),QList<quint32>({4}));
        QCOMPARE(codes(c.search("未收录")),QList<quint32>({89631139}));
        QCOMPARE(codes(c.search("原卡")),QList<quint32>({89631139,2}));
        for(const auto& term:{"原卡","融合","魔法卡","89631139","不存在"}) {
            const auto full=c.search(term);
            const auto rows=c.searchRows(term);
            QCOMPARE(rows.size(),full.size());
            for(int i=0;i<rows.size();++i) {
                const auto row=rows[i].toMap(),detail=full[i].toMap();
                for(const auto* key:{"code","name","alias","mentioned","textMatch"})
                    QCOMPARE(row.value(key),detail.value(key));
                QVERIFY(!row.contains("text") && !row.contains("image") && !row.contains("textCards"));
            }
        }
        QCOMPARE(codes(c.cardsMentioning(1)),QList<quint32>({89631139,3}));
        QCOMPARE(codes(c.cardsMentioning(2)),codes(c.cardsMentioning(1)));
        QCOMPARE(codes(c.deckSearch("",{{"referenceCode",2}})),QList<quint32>({2,1,89631139,3}));
        QCOMPARE(codes(c.deckSearch("",{{"referenceCode",1},{"type",2}})),QList<quint32>({1,2,3}));
        QCOMPARE(codes(c.deckSearch("龙",{{"referenceCode",2}})),QList<quint32>({3}));
        QCOMPARE(codes(c.deckSearch("",{{"referenceCode",5}})),QList<quint32>({5}));
        QVERIFY(c.deckSearch("",{{"referenceCode",999}}).isEmpty());
        CardCatalog catalog;
        QString error;
        QVERIFY(catalog.load(dir.path(),&error));
        QCOMPARE(codes(catalog.search("融合",1)),QList<quint32>({2}));
        QCOMPARE(codes(catalog.search("融合",5)),QList<quint32>({2,1,89631139,3,5}));
        QCOMPARE(codes(catalog.search("融",3)),QList<quint32>({1,2,3}));
        QCOMPARE(codes(catalog.search("融",4)),QList<quint32>({1,2,3,89631139}));
        QCOMPARE(codes(catalog.search("",1)),QList<quint32>({89631139}));
        QCOMPARE(codes(catalog.search("原卡",1)),QList<quint32>({89631139}));
        QCOMPARE(c.detail().value("code").toUInt(),89631139u);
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
        doc.beginSide(original,original);QVERIFY(doc.sideValid());QVERIFY(!doc.add(6));QVERIFY(!doc.remove(0,0));QVERIFY(!doc.save(file));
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
        for(auto code:{1u,3u,2u,4u})QVERIFY(doc.add(code));
        const auto original=doc.data();
        QCOMPARE(doc.sortedCodes({1,3,2,4}),(QList<quint32>{4,3,1,2}));
        QCOMPARE(doc.data(),original);
        doc.sort();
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
    void currentNameResetsOnSetAndLeave() {
        DuelState state;
        state.apply(QByteArray::fromHex("040005401f0000401f000028000f0028000f00"));
        state.apply(QByteArray::fromHex("3201000000000000000004000100000000"));
        const auto id=state.instanceAt(0,4,0);
        const auto rename=QByteArray::fromHex("070004000c0000000400000002000000");
        state.apply(rename);
        QCOMPARE(state.card(id)["currentNameCode"].toUInt(),2u);
        state.apply(QByteArray::fromHex("35010000000004000108"));
        QVERIFY(!state.card(id).contains("currentNameCode"));
        state.apply(QByteArray::fromHex("35010000000004000801"));
        QVERIFY(!state.card(id).contains("currentNameCode"));
        state.apply(rename);
        QCOMPARE(state.card(id)["currentNameCode"].toUInt(),2u);
        state.apply(QByteArray::fromHex("3201000000000400010010000100000000"));
        QCOMPARE(state.card(id)["location"].toInt(),16);
        QVERIFY(!state.card(id).contains("currentNameCode"));
    }
    void liveDetailsUseCurrentValuesAndCounterNames() {
        QTemporaryDir dir;
        makeDatabase(dir.filePath("cards.cdb"));
        {
            auto db=QSqlDatabase::addDatabase("QSQLITE","name-change");
            db.setDatabaseName(dir.filePath("cards.cdb"));
            QVERIFY(db.open());
            QSqlQuery q(db);
            QVERIFY(q.exec("ALTER TABLE datas ADD COLUMN alias INTEGER DEFAULT 0"));
            QVERIFY(q.exec("ALTER TABLE datas ADD COLUMN setcode INTEGER DEFAULT 0"));
            QVERIFY(q.exec("UPDATE datas SET alias=89631138"));
            QVERIFY(q.exec("INSERT INTO datas(id,type) VALUES(46986414,17),(89631138,17),(89631140,17)"));
            QVERIFY(q.exec("INSERT INTO texts VALUES(46986414,'黑魔术师',''),(89631138,'规则别名',''),(89631140,'青眼白龙','')"));
        }
        QSqlDatabase::removeDatabase("name-change");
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
        QCOMPARE(c.detail()["counterTotal"].toInt(),3);
        auto changeName=[&](quint32 value) {
            QByteArray data=QByteArray::fromHex("070004000c00000004000000");
            wire::u32(data,value);
            peer->write(wire::packet(1,data));
        };
        for(quint32 original:{89631139u,89631138u,89631140u}) {
            changeName(46986414);
            QTRY_COMPARE(c.detail()["changedName"].toString(),QStringLiteral("黑魔术师"));
            QCOMPARE(c.detail()["code"].toUInt(),89631139u);
            QCOMPARE(c.detail()["name"].toString(),QStringLiteral("青眼白龙"));
            changeName(original);
            QTRY_VERIFY(!c.detail().contains("changedName"));
        }
        changeName(46986414);
        QTRY_COMPARE(c.detail()["changedName"].toString(),QStringLiteral("黑魔术师"));
        peer->write(wire::packet(1,QByteArray::fromHex("070004001400000000000200020000001000030011000200")));
        QTRY_COMPARE(c.detail()["counterTotal"].toInt(),5);
        QCOMPARE(c.detail()["changedName"].toString(),QStringLiteral("黑魔术师"));
        // 隐藏更新必须一并清除数值、指示物和已悬停的详情。
        peer->write(wire::packet(1,QByteArray::fromHex("070004000800000000000000")));
        QTRY_COMPARE(c.detail()["code"].toUInt(),0u);
        QVERIFY(!c.detail().contains("counterText"));
        QVERIFY(!c.detail().contains("changedName"));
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
