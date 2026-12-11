#include "client_controller.h"
#include "../../gframe/config.h"
#include "../../gframe/replay.h"
#include <QtTest>
#include <QTcpServer>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QSqlDatabase>
#include <QSqlQuery>
using namespace sidera;
class EngineTest:public QObject {
    Q_OBJECT
private slots:
    void practiceOpeningKeepsPhaseBanners() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root)));client.enableHome();
        auto* service=qobject_cast<EngineService*>(client.engine());auto& session=client.duelSession();
        session.setChainMode(1);session.setPresentationEnabled(true);
        DeckList deck;for(int i=0;i<40;++i)deck.zones[0].append(89631139);
        QList<int> phases,durations,bannerDurations;QList<qint64> times,bannerTimes;QStringList bannerTexts;QElapsedTimer clock;clock.start();
        QList<qint64> firstDrawTimes[2];QList<int> openingDrawDelays[2];
        connect(&session,&DuelSession::animationRequested,this,[&](const QVariantMap& event){
            const auto from=event["from"].toMap(),to=event["to"].toMap();
            if(event["kind"]=="move" && from["location"].toInt()==1 && to["location"].toInt()==2 && session.state().turn==0){
                const int player=from["player"].toInt();firstDrawTimes[player].append(clock.elapsed());openingDrawDelays[player].append(event["delay"].toInt());
            }
            if(event["kind"]=="banner") {bannerDurations.append(event["duration"].toInt());bannerTimes.append(clock.elapsed());bannerTexts.append(event["text"].toString());}
            if(event["kind"]=="banner" && session.state().phase && event["text"]==session.info()["phaseName"]){
                phases.append(session.state().phase);durations.append(event["duration"].toInt());times.append(clock.elapsed());
            }
        });
        QVERIFY(service->startPractice(deck.data()));
        QTRY_VERIFY_WITH_TIMEOUT(!service->busy() && !session.request().isEmpty() && session.state().phase==4,15000);
        QCOMPARE(phases,QList<int>({1,2,4}));
        QCOMPARE(durations,QList<int>({500,500,500}));
        QCOMPARE(firstDrawTimes[0].size(),5);QCOMPARE(firstDrawTimes[1].size(),5);
        QVERIFY2(firstDrawTimes[1][0]-firstDrawTimes[0][0]>=270,"双方开局起手先后播放，五张牌的动画时长缩短为原来一半");
        QCOMPARE(openingDrawDelays[0],openingDrawDelays[1]);
        QCOMPARE(openingDrawDelays[0],QList<int>({0,41,83,124,166}));
        QVERIFY2(times[1]-times[0]>=450 && times[2]-times[1]>=450,"缩短停留后，抽卡与准备阶段仍须完整展示，不能覆盖提示");
        // 执行一个动作再撤销：恢复进度时不能重新播放整场开局。
        const auto initial=session.state().scene(),request=session.request();const auto options=request["options"].toList();int action=-1;
        for(int i=0;i<options.size();++i)if(options[i].toMap()["label"].toString().contains(QStringLiteral("结束回合"))){action=i;break;}
        QVERIFY(action>=0);QVERIFY(session.answer(request["serial"].toInt(),{action}));
        QTRY_VERIFY_WITH_TIMEOUT(session.state().turn>=2 && session.state().phase==4 && !session.request().isEmpty(),15000);
        QVERIFY(bannerTexts.contains(QStringLiteral("第 2 回合")));
        for(int i=0;i<bannerDurations.size();++i) {
            QVERIFY2(bannerDurations[i]>=500,qPrintable(bannerTexts[i]));
            if(i)QVERIFY2(bannerTimes[i]-bannerTimes[i-1]>=475,qPrintable(bannerTexts[i-1]+" -> "+bannerTexts[i]));
        }
        phases.clear();QVERIFY(service->undoPractice());
        QTRY_VERIFY_WITH_TIMEOUT(!service->busy() && !session.request().isEmpty(),15000);
        QCOMPARE(session.state().scene(),initial);QVERIFY(phases.isEmpty());
        service->stopPractice();QTest::qWait(800);QVERIFY(!session.active());QVERIFY(phases.isEmpty());
    }
    void practiceRobotHandAndDamage() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root)));client.enableHome();
        auto* service=qobject_cast<EngineService*>(client.engine());auto& session=client.duelSession();session.setChainMode(1);
        // 强引的番兵削手，火球烧血：通过真实脚本验证机器人并非只显示在界面上。
        for(const quint32 code:{42829885u,46130346u}) {
            DeckList deck;for(int i=0;i<40;++i)deck.zones[0].append(code);
            QVERIFY(service->startCustomPractice(deck.data(),{code}));
            QTRY_VERIFY_WITH_TIMEOUT(!service->busy() && !session.request().isEmpty(),15000);
            QVERIFY2(service->error().isEmpty(),qPrintable(service->error()));
            const auto initial=session.state().scene();
            QCOMPARE(client.scene()["opponentHand"].toList().size(),1);QCOMPARE(client.scene()["opponentDeck"].toList().size(),39);
            QCOMPARE(initial["opponentExtra"].toList().size(),15);
            for(const auto& card:initial["opponentExtra"].toList())QCOMPARE(card.toMap()["code"].toUInt(),23995346u);
            QCOMPARE(session.info()["opponentName"].toString(),QStringLiteral("机器人"));QCOMPARE(session.state().lp[1],8000);
            for(const auto& card:initial["opponentHand"].toList())QCOMPARE(card.toMap()["code"].toUInt(),89631155u);
            for(int step=0;step<16 && session.state().scene()["ownGrave"].toList().isEmpty();++step) {
                QTRY_VERIFY(!service->busy() && !session.request().isEmpty());
                const auto request=session.request();const auto options=request["options"].toList();int selected=0;
                for(int i=0;i<options.size();++i)if(options[i].toMap()["action"]==QStringLiteral("发动效果")){selected=i;break;}
                QVERIFY(session.answer(request["serial"].toInt(),{selected}));
                QTest::qWait(20);QTRY_VERIFY(!service->busy() && !session.request().isEmpty());
                QVERIFY2(service->error().isEmpty(),qPrintable(service->error()));
            }
            QCOMPARE(session.state().scene()["ownGrave"].toList().size(),1);
            if(code==42829885u){QCOMPARE(client.scene()["opponentHand"].toList().size(),0);QCOMPARE(client.scene()["opponentDeck"].toList().size(),40);}
            else QCOMPARE(session.state().lp[1],7500);
            int steps=0;
            while(service->canUndo() && steps++<20){QVERIFY(service->undoPractice());QTest::qWait(20);QTRY_VERIFY(!service->busy() && !session.request().isEmpty());}
            QVERIFY(steps<20);QCOMPARE(session.state().scene(),initial);QCOMPARE(session.state().lp[1],8000);
            service->stopPractice();
        }
    }
    void practiceReplayKeepsOnlyCurrentBranch() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        QTemporaryDir library;QVERIFY(library.isValid());
        ClientController client;client.setManagedUserRoot(library.path());
        QVERIFY(client.loadData(QUrl::fromLocalFile(root)));auto* service=qobject_cast<EngineService*>(client.engine());auto& session=client.duelSession();
        DeckList deck;for(int i=0;i<40;++i)deck.zones[0].append(55144522);
        QVERIFY(service->startCustomPractice(deck.data(),{55144522,55144522,55144522}));
        QTRY_VERIFY_WITH_TIMEOUT(!service->busy() && !session.request().isEmpty(),15000);
        QVERIFY2(service->error().isEmpty(),qPrintable(service->error()));const auto initial=session.state().scene();
        QTemporaryDir temp;const auto start=QUrl::fromLocalFile(temp.filePath("start.yrp")),resolved=QUrl::fromLocalFile(temp.filePath("resolved.yrp")),undone=QUrl::fromLocalFile(temp.filePath("undone.yrp")),branch=QUrl::fromLocalFile(temp.filePath("branch.yrp"));
        QVERIFY(service->savePracticeReplay(start));
        auto activate=[&] {
            const auto request=session.request();const auto options=request["options"].toList();
            for(int i=0;i<options.size();++i)if(options[i].toMap()["action"]==QStringLiteral("发动效果"))return session.answer(request["serial"].toInt(),{i});
            return false;
        };
        for(int step=0;step<12 && session.state().scene()["ownGrave"].toList().isEmpty();++step) {
            QTRY_VERIFY(!service->busy() && !session.request().isEmpty());
            if(!activate()){const auto r=session.request();QVERIFY(session.answer(r["serial"].toInt(),{0}));}
            QTest::qWait(20);QTRY_VERIFY(!service->busy() && !session.request().isEmpty());
        }
        const auto final=session.state().scene();QCOMPARE(final["ownGrave"].toList().size(),1);QVERIFY(service->savePracticeReplay(resolved));
        int count=0;while(service->canUndo() && count++<15){QVERIFY(service->undoPractice());QTest::qWait(20);QTRY_VERIFY(!service->busy() && !session.request().isEmpty());}
        QVERIFY(count<15);QCOMPARE(session.state().scene(),initial);QVERIFY(service->savePracticeReplay(undone));
        QFile startFile(start.toLocalFile()),undoneFile(undone.toLocalFile());QVERIFY(startFile.open(QIODevice::ReadOnly));QVERIFY(undoneFile.open(QIODevice::ReadOnly));
        QCOMPARE(startFile.readAll(),undoneFile.readAll());
        // 撤销后选择另一条分支：盖放一张卡，录像不能混入此前发动并送墓的路径。
        const auto request=session.request();const auto options=request["options"].toList();int set=-1;
        for(int i=0;i<options.size();++i)if(options[i].toMap()["label"].toString().contains(QStringLiteral("盖放"))){set=i;break;}
        QVERIFY(set>=0);QVERIFY(session.answer(request["serial"].toInt(),{set}));QTest::qWait(20);QTRY_VERIFY(!service->busy() && !session.request().isEmpty());
        auto hasSet=[&]{for(const auto& card:session.state().scene()["ownSpells"].toList())if(card.toMap()["code"].toUInt()==55144522)return true;return false;};
        for(int step=0;step<4 && !hasSet();++step) {
            const auto request=session.request();QVERIFY(session.answer(request["serial"].toInt(),{0}));
            QTest::qWait(20);QTRY_VERIFY(!service->busy() && !session.request().isEmpty());
        }
        QVERIFY(hasSet());QVERIFY(session.state().scene()["ownGrave"].toList().isEmpty());
        QVERIFY(!service->savePracticeReplay(QUrl::fromLocalFile(temp.filePath("missing/fail.yrp"))));
        const auto branched=session.state().scene();QVERIFY(service->savePracticeReplay(branch));
        service->stopPractice();QVERIFY(!service->canSavePractice());
        QCOMPARE(client.replayFiles().size(),4);
        const auto external=QUrl::fromLocalFile(temp.filePath("external.yrp"));
        QVERIFY(QFile::copy(start.toLocalFile(),external.toLocalFile()));
        QVERIFY(service->openReplay(external));QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QVERIFY(session.replayMode());session.leave();
        QCOMPARE(client.replayFiles().size(),5);
        QVERIFY(QFile::exists(library.filePath("replay/external.yrp")));
        for(const auto& pair:QList<QPair<QUrl,QVariantMap>>{{start,initial},{resolved,final},{undone,initial},{branch,branched}}) {
            QVERIFY2(service->openReplay(pair.first),qPrintable(service->error()));QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
            QVERIFY2(session.replayMode(),qPrintable(service->error()));session.seekReplay(session.replayLength());
            QCOMPARE(session.state().scene(),pair.second);session.leave();
        }
        QCOMPARE(client.replayFiles().size(),5);
    }
    void standardPracticeReplayOpening_data() {
        QTest::addColumn<int>("mainCount");QTest::addColumn<int>("handCount");
        QTest::newRow("random-40")<<40<<0;
        QTest::newRow("custom-7")<<40<<7;
        QTest::newRow("custom-20-of-60")<<60<<20;
    }
    void standardPracticeReplayOpening() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        QFETCH(int,mainCount);QFETCH(int,handCount);
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root)));
        auto* service=qobject_cast<EngineService*>(client.engine());auto& session=client.duelSession();session.setChainMode(1);
        DeckList deck;for(int i=0;i<mainCount;++i)deck.zones[0].append(i%2?46986414:89631139);deck.zones[1]={23995346};
        QVariantList opening;for(int i=0;i<21;++i)opening.append(deck.zones[0][i]);
        QVERIFY(!service->startCustomPractice(deck.data(),opening));QVERIFY(service->error().contains("20"));QVERIFY(!session.active());
        opening.resize(handCount);
        QVERIFY(handCount?service->startCustomPractice(deck.data(),opening):service->startPractice(deck.data()));
        QTRY_VERIFY_WITH_TIMEOUT(!service->busy() && !session.request().isEmpty(),15000);
        QVERIFY2(service->error().isEmpty(),qPrintable(service->error()));
        const auto initial=session.state().scene();const int expectedHand=handCount?handCount:5;
        QCOMPARE(initial["ownHand"].toList().size(),expectedHand);QCOMPARE(initial["opponentHand"].toList().size(),expectedHand);
        QCOMPARE(initial["ownDeck"].toList().size(),mainCount-expectedHand);QCOMPARE(initial["opponentDeck"].toList().size(),40-expectedHand);
        if(handCount)for(int i=0;i<handCount;++i)QCOMPARE(initial["ownHand"].toList()[i].toMap()["code"].toUInt(),opening[i].toUInt());
        QTemporaryDir temp;const auto start=QUrl::fromLocalFile(temp.filePath("start.yrp")),advanced=QUrl::fromLocalFile(temp.filePath("advanced.yrp"));
        QVERIFY(service->savePracticeReplay(start));
        QFile file(start.toLocalFile());QVERIFY(file.open(QIODevice::ReadOnly));wire::Reader r(file.readAll());
        QCOMPARE(r.u32(),0x31707279u);r.skip(4);QCOMPARE(r.u32(),16u);r.skip(20+80);QCOMPARE(r.u32(),8000u);QCOMPARE(r.u32(),quint32(expectedHand));
        file.close();
        // 使用原版播放器的读取器独立核验，不只依赖新客户端自己读写自己。
        ygo::Replay legacy;QVERIFY(legacy.OpenReplay(start.toLocalFile().toStdWString().c_str()));
        QCOMPARE(legacy.params.start_hand,expectedHand);QCOMPARE(legacy.decks[0].main.size(),size_t(mainCount));
        QCOMPARE(legacy.decks[1].main.size(),size_t(40));
        // 越过机器人回合，标准录像必须包含机器人自动结束回合与拒绝连锁的响应。
        auto endTurn=[&]{const auto request=session.request();const auto options=request["options"].toList();
            for(int i=0;i<options.size();++i)if(options[i].toMap()["label"].toString().contains(QStringLiteral("结束回合")))return session.answer(request["serial"].toInt(),{i});return false;};
        QVERIFY(endTurn());QTest::qWait(30);
        for(int step=0;step<8 && session.state().turn<3;++step){
            QTRY_VERIFY_WITH_TIMEOUT(!service->busy() && !session.request().isEmpty(),15000);
            if(session.state().turn>=3)break;
            const auto request=session.request();QVariantList choices;
            for(int i=0;i<request["min"].toInt();++i)choices.append(i);
            QVERIFY2(session.answer(request["serial"].toInt(),choices),qPrintable(request["title"].toString()));
            QTest::qWait(30);
        }
        QTRY_VERIFY_WITH_TIMEOUT(!service->busy() && session.state().turn>=3 && !session.request().isEmpty(),15000);
        const auto later=session.state().scene();QVERIFY(service->savePracticeReplay(advanced));service->stopPractice();
        for(const auto& pair:QList<QPair<QUrl,QVariantMap>>{{start,initial},{advanced,later}}){
            QVERIFY(service->openReplay(pair.first));QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
            QVERIFY2(session.replayMode(),qPrintable(service->error()));session.seekReplay(session.replayLength());
            QCOMPARE(session.state().scene(),pair.second);session.leave();
        }
    }
    void homePreparesDeckWithoutDealing() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root)));client.enableHome();
        auto* service=qobject_cast<EngineService*>(client.engine());auto* editor=qobject_cast<DeckDocument*>(client.deckEditor());
        QVERIFY(client.homeMode());QVERIFY(!client.duelSession().active());QVERIFY(!service->busy());
        QCOMPARE(client.scene()["ownHand"].toList().size(),0);
        QCOMPARE(client.scene()["ownDeck"].toList().size(),editor->data()["main"].toList().size());
        QCOMPARE(client.scene()["ownExtra"].toList().size(),editor->data()["extra"].toList().size());
        QVERIFY(client.scene()["opponentDeck"].toList().isEmpty());
    }
    void customOpeningCountsAndUndo() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root)));auto* service=qobject_cast<EngineService*>(client.engine());auto& session=client.duelSession();
        DeckList deck;for(int i=0;i<37;++i)deck.zones[0].append(89631139);deck.zones[0]+={14558127,55144522,55144522};deck.zones[1]={23995346};
        QVERIFY(!service->startCustomPractice(deck.data(),{}));
        QVERIFY(!service->startCustomPractice(deck.data(),{14558127,14558127}));
        QVERIFY(!service->startCustomPractice(deck.data(),{23995346}));
        const QVariantList opening{14558127,55144522,55144522,89631139,89631139,89631139,89631139};
        QVERIFY(service->startCustomPractice(deck.data(),opening));QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QVERIFY2(service->error().isEmpty(),qPrintable(service->error()));
        const auto initial=session.state().scene();QCOMPARE(initial["ownHand"].toList().size(),7);QCOMPARE(initial["ownDeck"].toList().size(),33);
        QMap<quint32,int> counts;for(const auto& card:initial["ownHand"].toList())++counts[card.toMap()["code"].toUInt()];
        QCOMPARE(counts[14558127],1);QCOMPARE(counts[55144522],2);QCOMPARE(counts[89631139],4);
        QTRY_VERIFY(!session.request().isEmpty());const auto request=session.request();
        QVERIFY(session.answer(request["serial"].toInt(),{0}));QTest::qWait(20);QTRY_VERIFY(!service->busy());
        QVERIFY(service->canUndo());QVERIFY(service->undoPractice());QTRY_VERIFY(!service->busy());
        QCOMPARE(session.state().scene(),initial);
        QVERIFY(service->startCustomPractice(deck.data(),{14558127}));QTRY_VERIFY(!service->busy());
        QCOMPARE(session.state().scene()["ownHand"].toList().size(),1);QCOMPARE(session.state().scene()["ownDeck"].toList().size(),39);
        QVERIFY(service->startPractice(deck.data()));QTRY_VERIFY(!service->busy());
        QCOMPARE(session.state().scene()["ownHand"].toList().size(),5);QVERIFY(!service->canUndo());
        service->stopPractice();
    }
    void practiceOpeningActionAndUndo() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root)));auto* service=qobject_cast<EngineService*>(client.engine());auto& session=client.duelSession();
        DeckList deck;for(int i=0;i<40;++i)deck.zones[0].append(14558127);
        deck.zones[1]={23995346};
        QVERIFY(service->startPractice(deck.data()));QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QVERIFY2(service->error().isEmpty(),qPrintable(service->error()));QVERIFY(session.practiceMode());
        const auto initial=session.state().scene();QCOMPARE(initial["ownHand"].toList().size(),5);QCOMPARE(initial["ownDeck"].toList().size(),35);
        QTRY_VERIFY(!session.request().isEmpty());
        auto choose=[&](const QString& label){const auto request=session.request();const auto options=request["options"].toList();for(int i=0;i<options.size();++i)if(options[i].toMap()["label"].toString().startsWith(label))return session.answer(request["serial"].toInt(),{i});return false;};
        QVERIFY2(choose(QStringLiteral("通常召唤")),qPrintable(session.request()["title"].toString()));
        QTRY_VERIFY(service->busy());
        QVERIFY(service->hasPracticeReplay());QVERIFY(!service->canSavePractice());
        QVERIFY(service->hasPracticeUndo());QVERIFY(!service->canUndo());
        QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);QVERIFY2(service->error().isEmpty(),qPrintable(service->error()));
        QTRY_VERIFY(service->canUndo());
        bool droppedPractice=false;
        const auto undoObserver=connect(&session,&DuelSession::changed,this,[&]{if(!session.practiceMode() || !session.active())droppedPractice=true;});
        QVERIFY(service->undoPractice());QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        disconnect(undoObserver);
        QVERIFY2(!droppedPractice,"撤销只能更新练习场面，不能先退出练习触发首页和按钮重建");
        QVERIFY2(service->error().isEmpty(),qPrintable(service->error()));QCOMPARE(session.state().scene(),initial);QVERIFY(!service->canUndo());
        service->stopPractice();QVERIFY(!session.active());
    }
    void practiceEffectResolutionAndUndoAll() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root)));auto* service=qobject_cast<EngineService*>(client.engine());auto& session=client.duelSession();
        DeckList deck;for(int i=0;i<40;++i)deck.zones[0].append(55144522); // 强欲之壶：验证实际脚本、抽卡和送墓。
        QVERIFY(service->startPractice(deck.data()));QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QTRY_VERIFY_WITH_TIMEOUT(!session.request().isEmpty() && !service->busy(),15000);
        const auto initial=session.state().scene();
        QSignalSpy refreshes(&session,&DuelSession::stateChanged);QElapsedTimer responseTime;
        for(int step=0;step<15 && session.state().scene()["ownGrave"].toList().isEmpty();++step) {
            QTRY_VERIFY_WITH_TIMEOUT(!session.request().isEmpty() && !service->busy(),15000);
            const auto request=session.request();const auto options=request["options"].toList();int selected=0;
            for(int i=0;i<options.size();++i)if(options[i].toMap()["action"]==QStringLiteral("发动效果")){selected=i;break;}
            refreshes.clear();responseTime.start();
            QVERIFY(session.answer(request["serial"].toInt(),{selected}));
            QTest::qWait(20);QTRY_VERIFY_WITH_TIMEOUT(!service->busy() && !session.request().isEmpty(),15000);
            QVERIFY2(service->error().isEmpty(),qPrintable(service->error()));
            qInfo()<<"practice response ms"<<responseTime.elapsed()<<"scene refreshes"<<refreshes.size();
            QVERIFY2(refreshes.size()<=24,"单次练习响应不应反复刷新大量相同场面");
        }
        QCOMPARE(session.state().scene()["ownGrave"].toList().size(),1);QCOMPARE(session.state().scene()["ownHand"].toList().size(),6);
        int undo=0;
        while(service->canUndo() && undo++<15) {QVERIFY(service->undoPractice());QTest::qWait(20);QTRY_VERIFY_WITH_TIMEOUT(!service->busy() && !session.request().isEmpty(),15000);}
        QVERIFY(undo>0 && undo<15);QCOMPARE(session.state().scene(),initial);service->stopPractice();
    }
    void playbackStepsSeekAndPerspective() {
        QByteArray start;for(int v:{4,0,5})wire::u8(start,v);wire::u32(start,8000);wire::u32(start,8000);
        for(int p=0;p<2;++p){wire::u16(start,40);wire::u16(start,15);}
        QByteArray draw=QByteArray::fromHex("5a0001");wire::u32(draw,89631139);
        QByteArray damage=QByteArray::fromHex("5b00");wire::u32(damage,1200);
        const auto meta=QJsonDocument(QJsonObject{{"players",QJsonArray{"first","second"}}}).toJson();
        QByteArray cache="YGEC1\n";cache+=wire::integer(meta.size());cache+=meta;
        for(const auto& event:{start,draw,damage}){cache+=wire::integer(event.size());cache+=event;}
        DuelSession session;QVERIFY(session.loadReplay(cache));QVERIFY(session.replayMode());QCOMPARE(session.replayPosition(),1);
        session.stepReplay();QCOMPARE(session.state().scene()["ownHand"].toList().size(),1);session.stepReplay();QCOMPARE(session.state().lp[0],6800);
        session.seekReplay(1);QCOMPARE(session.state().scene()["ownHand"].toList().size(),0);QCOMPARE(session.state().lp[0],8000);
        session.seekReplay(3);session.swapReplayView();QCOMPARE(session.info()["ownName"].toString(),QString("second"));QCOMPARE(session.state().scene()["opponentHand"].toList().size(),1);
        QVERIFY(session.request().isEmpty());session.leave();QVERIFY(!session.active());QVERIFY(!session.replayMode());
        QVERIFY(!session.loadReplay(cache.chopped(1)));QVERIFY(!session.active());
    }
    void localMatchAndRecordedReplay() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("显式指定本地卡库后运行真实引擎联机测试");
        QTcpServer reservation;QVERIFY(reservation.listen(QHostAddress::LocalHost,0));const int port=reservation.serverPort();reservation.close();
        ClientController first,second;QVERIFY(first.loadData(QUrl::fromLocalFile(root)));QVERIFY(second.loadData(QUrl::fromLocalFile(root)));
        auto& a=first.duelSession();auto& b=second.duelSession();auto* service=qobject_cast<EngineService*>(first.engine());
        QVERIFY(service->hostRoom(port,"first","test match","",{{"mode",1},{"noShuffle",true},{"time",0}}));
        QTRY_VERIFY_WITH_TIMEOUT(a.joined() || !service->error().isEmpty(),15000);QVERIFY2(a.joined(),qPrintable(service->error()+a.error()));
        QVERIFY(b.join("127.0.0.1",port,"second",""));QTRY_VERIFY(b.joined());
        DeckList deck;
        {auto db=QSqlDatabase::addDatabase("QSQLITE","engine-test-deck");db.setDatabaseName(root+"/cards.cdb");db.setConnectOptions("QSQLITE_OPEN_READONLY");QVERIFY(db.open());
            QSqlQuery query(db);QVERIFY(query.exec("SELECT id FROM datas WHERE type=17 AND alias=0 AND (ot&3)=3 AND (level&255)<=4 AND atk>0 AND atk<2000 ORDER BY id LIMIT 14"));
            while(query.next())for(int n=0;n<3 && deck.zones[0].size()<40;++n)deck.zones[0].append(query.value(0).toUInt());}
        QSqlDatabase::removeDatabase("engine-test-deck");QCOMPARE(deck.zones[0].size(),40);deck.zones[2].append(14558127);
        QVERIFY(a.submitDeckData(deck.data()));QVERIFY(b.submitDeckData(deck.data()));a.setReady(true);b.setReady(true);
        QTRY_VERIFY(a.players()[0].toMap()["ready"].toBool() && a.players()[1].toMap()["ready"].toBool());a.startDuel();
        QVariantMap expectedScene;int expectedLp[2]{},expectedTurn=0;
        for(int game=1;game<=3;++game) {
            QElapsedTimer clock;clock.start();
            while(clock.elapsed()<10000 && (a.info()["gameNumber"].toInt()!=game || b.info()["gameNumber"].toInt()!=game)) {
                for(auto* s:{&a,&b}) {
                    const auto request=s->request();const auto mode=request.value("mode").toString();
                    if(mode=="rps")QVERIFY(s->answer(request["serial"].toInt(),{s==&a?1:0}));
                    else if(mode=="turnOrder")QVERIFY(s->answer(request["serial"].toInt(),{0}));
                }
                QTest::qWait(10);
            }
            QVERIFY2(a.state().started && b.state().started,qPrintable(a.error()+b.error()+service->error()));
            QCOMPARE(a.info()["gameNumber"].toInt(),game);
            QTRY_COMPARE(a.state().scene()["ownHand"].toList().size(),5);
            if(game==1) {
                int actions=0,summons=0,attacks=0;clock.restart();
                while(a.state().turn<4 && clock.elapsed()<10000) {
                    for(auto* s:{&a,&b}) {
                        const auto request=s->request();if(request.isEmpty())continue;
                        const auto options=request["options"].toList();int chosen=0;bool found=false;
                        for(const auto& label:QStringList{QStringLiteral("通常召唤"),QStringLiteral("攻击 ·"),QStringLiteral("进入战斗阶段"),QStringLiteral("结束回合"),QStringLiteral("不连锁")}) {
                            for(int i=0;i<options.size();++i)if(options[i].toMap()["label"].toString().startsWith(label)){chosen=i;found=true;break;}
                            if(found)break;
                        }
                        const auto label=options.value(chosen).toMap()["label"].toString();
                        if(label.startsWith(QStringLiteral("通常召唤")))++summons;
                        if(label.startsWith(QStringLiteral("攻击 ·")))++attacks;
                        QVariantList choices;for(int i=0;i<request["min"].toInt();++i)choices.append(i?i:chosen);
                        QVERIFY2(s->answer(request["serial"].toInt(),choices),qPrintable(request["title"].toString()));++actions;
                    }
                    QTest::qWait(10);
                }
                QVERIFY2(a.error().isEmpty() && b.error().isEmpty(),qPrintable(a.error()+b.error()));
                QVERIFY(a.state().turn>=4);QVERIFY(summons>=2);QVERIFY(attacks>=1);QVERIFY(actions>10);
                qInfo()<<"local gameplay actions"<<actions<<"summons"<<summons<<"attacks"<<attacks<<"turn"<<a.state().turn;
                QTest::qWait(50);expectedScene=a.state().scene();expectedLp[0]=a.state().lp[0];expectedLp[1]=a.state().lp[1];expectedTurn=a.state().turn;
            }
            QVERIFY((game==2?b:a).surrender());
            if(game<3){QTRY_VERIFY(a.siding() && b.siding());QVERIFY(a.submitDeckData(deck.data()));QVERIFY(b.submitDeckData(deck.data()));}
            else {QTRY_VERIFY(!a.inDuel() && !b.inDuel());}
        }
        QTRY_COMPARE(a.replays().size(),3);QCOMPARE(a.info()["ownWins"].toInt(),1);QCOMPARE(a.info()["opponentWins"].toInt(),2);
        QTemporaryDir temp;const auto file=QUrl::fromLocalFile(temp.filePath("match.yrp"));QVERIFY(a.saveReplay(0,file));
        b.leave();a.leave();QTRY_VERIFY(!service->hosting());QTest::qWait(300);
        QVERIFY(service->openReplay(file));QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QVERIFY2(a.replayMode(),qPrintable(service->error()+a.error()));a.seekReplay(a.replayLength());
        QCOMPARE(a.state().turn,expectedTurn);QCOMPARE(a.state().lp[0],expectedLp[0]);QCOMPARE(a.state().lp[1],expectedLp[1]);
        for(const auto& key:expectedScene.keys())QCOMPARE(a.state().scene()[key].toList().size(),expectedScene[key].toList().size());
        for(const auto& key:{"ownMonsters","opponentMonsters","ownGrave","opponentGrave"}) {
            const auto actual=a.state().scene()[key].toList(),expected=expectedScene[key].toList();
            for(int i=0;i<actual.size();++i){QCOMPARE(actual[i].toMap()["code"],expected[i].toMap()["code"]);QCOMPARE(actual[i].toMap()["attack"],expected[i].toMap()["attack"]);}
        }
        a.leave();
    }
    void realReplayReconstruction() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA"),file=qEnvironmentVariable("YGO_ENGINE_TEST_REPLAY");
        if(root.isEmpty() || file.isEmpty())QSKIP("显式指定原版录像后运行兼容性测试");
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root)));auto* service=qobject_cast<EngineService*>(client.engine());
        QVERIFY(service->openReplay(QUrl::fromLocalFile(file)));QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),65000);
        auto& session=client.duelSession();QVERIFY2(session.replayMode(),qPrintable(service->error()+session.error()));
        session.seekReplay(session.replayLength());QVERIFY(session.replayLength()>10);QVERIFY(session.request().isEmpty());
        qInfo()<<"replay events"<<session.replayLength()<<"turn"<<session.state().turn<<"LP"<<session.state().lp[0]<<session.state().lp[1];
    }
};
QTEST_GUILESS_MAIN(EngineTest)
#include "engine_test.moc"
