#include "client_controller.h"
#include "replay_video.h"
#include "replay_frame_clock.h"
#include "resource_update.h"
#include <QVariantAnimation>
#include <QtEndian>
#include "../../gframe/config.h"
#include "../../gframe/replay.h"
#include <QtTest>
#include <QTcpServer>
#include <algorithm>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QSqlDatabase>
#include <QSqlQuery>
using namespace sidera;
class EngineTest:public QObject {
    Q_OBJECT
private slots:
    void takeoverNeverSkipsEitherPlayersChain() {
        for(int perspective=0;perspective<2;++perspective)for(int player=0;player<2;++player) {
            DuelSession session;session.setChainMode(1);
            QSignalSpy sent(&session,&DuelSession::practiceResponse);
            auto cache=[](const QList<QByteArray>& frames,bool delta) {
                QByteArray result=delta?"YQPD1\n":"YQPR1\n";
                for(const auto& frame:frames){wire::u32(result,frame.size());result+=frame;}return result;
            };
            const QVariantMap takeover{{"perspective",perspective},{"players",QJsonArray{"first","second"}}};
            QVERIFY(session.loadPractice(cache({QByteArray::fromHex("040005401f0000401f00002800000028000000")},false),true,false,{}, {},takeover));
            QByteArray chain;wire::u8(chain,16);wire::u8(chain,player);wire::u8(chain,1);wire::u8(chain,0);
            chain.append(8,'\0');wire::u8(chain,0);wire::u8(chain,0);wire::u32(chain,55144522);
            wire::u8(chain,player);wire::u8(chain,2);wire::u8(chain,0);wire::u8(chain,0);wire::u32(chain,0);
            QVERIFY(session.loadPractice(cache({chain},true),false,false,{}, {},takeover));
            QCOMPARE(sent.size(),0);QCOMPARE(session.request()["message"].toInt(),16);
            QCOMPARE(session.request()["actingPlayer"].toInt(),player^perspective);
            QCOMPARE(session.state().perspectivePlayer,perspective);
            const auto before=session.request();
            session.swapTakeoverView();
            QCOMPARE(sent.size(),0);QCOMPARE(session.request()["serial"],before["serial"]);
            QCOMPARE(session.request()["actingPlayer"].toInt(),player^perspective^1);
            QCOMPARE(session.state().perspectivePlayer,perspective^1);
            const auto option=session.request()["options"].toList().first().toMap();
            QCOMPARE(option["player"].toInt(),player);
            QCOMPARE(option["relativePlayer"].toInt(),player^perspective^1);
            QVERIFY(session.answer(session.request()["serial"].toInt(),{1}));QCOMPARE(sent.size(),1);
            QCOMPARE(sent[0][0].toByteArray(),wire::integer(-1));
        }
    }
    void takeoverViewKeepsSynchroDraft() {
        DuelSession session;
        session.materialInfo=[](quint32 code)->QVariantMap {
            if(code==100)return {{"type",0x2001},{"level",8},{"script","aux.AddSynchroProcedure(c,nil,aux.NonTuner(nil),1)"}};
            return {{"type",code==1?0x1011:0x11},{"level",code==1?2:6}};
        };
        const auto cache=[](const QList<QByteArray>& frames,bool delta) {
            QByteArray result=delta?"YQPD1\n":"YQPR1\n";
            for(const auto& frame:frames){wire::u32(result,frame.size());result+=frame;}return result;
        };
        QList<QByteArray> frames{QByteArray::fromHex("040005401f0000401f00002800000028000000")};
        for(int slot:{0,3,4}) {
            QByteArray move(1,50);wire::u32(move,slot==0?1:4);wire::u32(move,0);
            wire::u8(move,0);wire::u8(move,4);wire::u8(move,slot);wire::u8(move,1);wire::u32(move,0);frames.append(move);
        }
        frames.append(QByteArray::fromHex("0b0000016400000000400000000000000000"));
        const QVariantMap takeover{{"perspective",0},{"players",QJsonArray{"first","second"}}};
        QVERIFY(session.loadPractice(cache(frames,false),true,false,{}, {},takeover));
        QVERIFY(session.answer(session.request()["serial"].toInt(),{0}));
        const auto hint=QByteArray::fromHex("02030000020000");
        QVERIFY(session.loadPractice(cache({hint,QByteArray::fromHex("0f00010101010100000000040000")},true),false));
        QTRY_COMPARE(session.request()["message"].toInt(),15);
        const auto group=session.request()["synchroPlans"].toList().first().toList();
        QSignalSpy sent(&session,&DuelSession::practiceResponse);
        const int serial=session.request()["serial"].toInt();
        session.swapTakeoverView();
        QCOMPARE(session.request()["synchroPlans"].toList().first().toList(),group);
        QVERIFY(session.answerSynchro(serial,group));QCOMPARE(sent.size(),1);
        QByteArray sum=QByteArray::fromHex("17000008000000010101010000000004000200000002");
        for(int slot:{4,3}) {wire::u32(sum,4);sum+=QByteArray::fromHex("0004");wire::u8(sum,slot);wire::u32(sum,6);}
        QVERIFY(session.loadPractice(cache({hint,sum},true),false));
        QTRY_COMPARE(sent.size(),2);
        QCOMPARE(sent.last()[0].toByteArray(),QByteArray::fromHex("020001"));
        QCOMPARE(session.state().perspectivePlayer,1);
    }
    void replayDefersQueriesDuringHandTrapCost() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        QTemporaryDir temp;QVERIFY(temp.isValid());
        QByteArray body=wire::utf16("A",20)+wire::utf16("B",20);
        // 召唤红莲魔兽，场上攻守需要调用 Lua。对方从手牌发动无限泡影，我方用红色重启连锁。
        for(int v:{8000,2,1,5<<16,3,89631139,23002292,36584821,0,3,89631139,89631139,10045475,0})
            wire::u32(body,v);
        for(const auto& action:{wire::integer(0),QByteArray::fromHex("000402"),wire::integer(-1),wire::integer(-1),
                               wire::integer(-1),wire::integer(0),QByteArray::fromHex("010802"),QByteArray::fromHex("0100"),
                               wire::integer(0),QByteArray::fromHex("000802")}) {
            wire::u8(body,action.size());body+=action;
        }
        QByteArray bytes;
        for(quint32 v:{0x31707279u,quint32(PRO_VERSION),16u,12345u,quint32(body.size()),0u})wire::u32(bytes,v);
        bytes.append(8,'\0');bytes+=body;
        QFile file(temp.filePath("hand-trap.yrp"));QVERIFY(file.open(QIODevice::WriteOnly));
        QCOMPARE(file.write(bytes),bytes.size());file.close();
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root)));
        auto* service=qobject_cast<EngineService*>(client.engine());auto& session=client.duelSession();
        QSignalSpy failed(service,&EngineService::replayFailed);
        QVERIFY(service->openReplay(QUrl::fromLocalFile(file.fileName())));
        QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QVERIFY2(failed.isEmpty(),qPrintable(failed.isEmpty()?QString():failed.first().first().toString()));
        QVERIFY(session.replayMode());session.seekReplay(session.replayLength());
        QCOMPARE(session.state().lp[0],4000);QCOMPARE(session.state().lp[1],8000);
        QVERIFY(service->takeOverReplay());QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QVERIFY2(session.takeoverMode(),qPrintable(service->error()));
        QCOMPARE(session.state().lp[0],4000);QCOMPARE(session.state().lp[1],8000);
        service->stopPractice();
    }
    void replayTakeover_data() {
        QTest::addColumn<bool>("modern");QTest::addColumn<int>("perspective");
        QTest::newRow("yrp1-bottom")<<false<<0;
        QTest::newRow("yrp2-top")<<true<<1;
    }
    void replayTakeover() {
        QFETCH(bool,modern);QFETCH(int,perspective);
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        QTemporaryDir temp;QVERIFY(temp.isValid());
        QByteArray body=wire::utf16(QStringLiteral("先攻"),20)+wire::utf16(QStringLiteral("后攻"),20);
        for(int value:{8000,5,1,5<<16})wire::u32(body,value);
        for(int p=0;p<2;++p) {
            wire::u32(body,40);for(int i=0;i<40;++i)wire::u32(body,54652250); // 食人虫，双方都可召唤及盖放。
            wire::u32(body,1);wire::u32(body,23995346);
        }
        QByteArray bytes;
        for(quint32 v:{modern?0x32707279u:0x31707279u,quint32(PRO_VERSION),16u,12345u,quint32(body.size()),0u})wire::u32(bytes,v);
        bytes.append(8,'\0');
        if(modern) {for(int i=0;i<8;++i)wire::u32(bytes,12345+i);for(int i=0;i<4;++i)wire::u32(bytes,0);}
        bytes+=body;
        const auto original=QUrl::fromLocalFile(temp.filePath("original.yrp"));
        QFile source(original.toLocalFile());QVERIFY(source.open(QIODevice::WriteOnly));QCOMPARE(source.write(bytes),bytes.size());source.close();
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root)));
        auto* service=qobject_cast<EngineService*>(client.engine());auto& session=client.duelSession();
        QVERIFY(service->openReplay(original));QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QVERIFY2(session.replayMode(),qPrintable(service->error()));session.seekReplay(1);
        if(perspective)session.swapReplayView();
        session.setReplaySpeed(2);
        const auto originalScene=session.state().scene();
        bool leftTable=false;
        connect(&session,&DuelSession::changed,&session,[&]{if(!session.active())leftTable=true;});
        QVERIFY(service->canTakeOverReplay());QVERIFY(service->takeOverReplay());
        QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QVERIFY2(service->error().isEmpty(),qPrintable(service->error()));QVERIFY(session.takeoverMode());QVERIFY(!session.replayMode());
        QCOMPARE(session.state().perspectivePlayer,perspective);QVERIFY(!service->canUndo());
        const auto initial=session.state().scene();
        auto ready=[&] {
            QElapsedTimer timer;timer.start();
            do {QTest::qWait(10);}while(timer.elapsed()<15000 && (service->busy() || session.request().isEmpty()) && service->error().isEmpty());
            return !service->busy() && !session.request().isEmpty() && service->error().isEmpty();
        };
        auto choose=[&](QString action) {
            if(!ready())return false;
            const auto request=session.request();const auto choices=request["options"].toList();int index=-1;
            for(int i=0;i<choices.size();++i) {
                const auto item=choices[i].toMap();
                if(item["action"].toString()==action || item["label"].toString()==action){index=i;break;}
                if(item["decline"].toBool())index=i;
            }
            if(index<0 && !choices.isEmpty())index=0;
            return index>=0 && session.answer(request["serial"].toInt(),{index});
        };
        for(int i=0;i<20 && session.request()["message"].toInt()!=11;++i)QVERIFY(choose({}));
        QVERIFY(ready());QCOMPARE(session.request()["message"].toInt(),11);
        QCOMPARE(session.request()["actingPlayer"].toInt(),perspective);
        // 先换视角再使用原询问中的召唤选项，落点仍须属于实际操作方。
        QVERIFY(service->swapTakeoverView());
        QVERIFY(choose(QStringLiteral("通常召唤")));
        for(int i=0;i<20 && session.state().instanceAt(0,4,0)==0;++i)QVERIFY(choose({}));
        QVERIFY(ready());QVERIFY(session.state().instanceAt(0,4,0)>0);
        QVERIFY(service->swapTakeoverView());
        // 上方也必须交回用户操作，不能沿用练习机器人的自动跳过。
        for(int i=0;i<30 && !(session.state().turnPlayer==1 && session.request()["message"].toInt()==11);++i)
            QVERIFY(choose(QStringLiteral("结束回合")));
        QVERIFY(ready());QCOMPARE(session.state().turnPlayer,1);QCOMPARE(session.request()["message"].toInt(),11);
        QCOMPARE(session.request()["actingPlayer"].toInt(),1^perspective);QCOMPARE(session.state().perspectivePlayer,perspective);
        QVERIFY(choose(QStringLiteral("通常召唤")));
        for(int i=0;i<20 && !session.state().instanceAt(1,4,0);++i)QVERIFY(choose({}));
        QVERIFY(ready());QVERIFY(session.state().instanceAt(1,4,0)>0);QVERIFY(service->canUndo());
        const auto pending=session.request();
        QVERIFY(service->swapTakeoverView());
        QCOMPARE(session.request()["serial"],pending["serial"]);
        QCOMPARE(session.state().perspectivePlayer,perspective^1);
        QVERIFY(service->canUndo());
        QVERIFY(service->undoPractice());QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QVERIFY2(service->error().isEmpty(),qPrintable(service->error()));QCOMPARE(session.state().perspectivePlayer,perspective^1);
        const auto branch=QUrl::fromLocalFile(temp.filePath("branch.yrp"));QVERIFY(service->savePracticeReplay(branch));
        const auto saved=readReplaySetup(branch.toLocalFile());
        QCOMPARE(saved.origin,ReplayOrigin::Practice);QVERIFY(!saved.practice);
        QCOMPARE(saved.room["source"].toString(),QString("takeover"));
        const auto branchEvents=replayEventCache(branch.toLocalFile());
        QVERIFY(!branchEvents.isEmpty());
        QVERIFY(service->retrySameDeal());QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QVERIFY2(service->error().isEmpty(),qPrintable(service->error()));
        QCOMPARE(session.state().perspectivePlayer,perspective^1);QVERIFY(!service->canUndo());
        QVERIFY(service->swapTakeoverView());QCOMPARE(session.state().scene(),initial);
        const auto retried=QUrl::fromLocalFile(temp.filePath("retried.yrp"));
        QVERIFY(service->savePracticeReplay(retried));
        const auto retryEvents=replayEventCache(retried.toLocalFile());
        QVERIFY(!retryEvents.isEmpty());QVERIFY(retryEvents!=branchEvents);
        QVERIFY(service->swapTakeoverView());
        QVERIFY(service->returnToReplay());QVERIFY(!leftTable);
        QVERIFY(session.replayMode());QVERIFY(!session.takeoverMode());QVERIFY(!session.practiceMode());
        QCOMPARE(session.replayPosition(),1);QCOMPARE(session.replayPerspective(),perspective);
        QCOMPARE(session.replaySpeed(),2.0);QVERIFY(!session.replayPlaying());QCOMPARE(session.state().scene(),originalScene);
        // 返回后可以继续原录像，也可以再次从同一点接管。
        session.stepReplay();QCOMPARE(session.replayPosition(),2);session.seekReplay(1);
        QVERIFY(service->takeOverReplay());QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QVERIFY2(service->error().isEmpty(),qPrintable(service->error()));QCOMPARE(session.state().scene(),initial);
        QVERIFY(service->returnToReplay());QCOMPARE(session.state().scene(),originalScene);
        session.leave();
        QVERIFY(service->openReplay(branch));QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QVERIFY2(session.replayMode(),qPrintable(service->error()));
        session.seekReplay(session.replayLength());if(perspective)session.swapReplayView();
        const auto branchScene=session.state().scene();
        QVERIFY(service->canTakeOverReplay());QVERIFY(service->takeOverReplay());QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QVERIFY2(service->error().isEmpty(),qPrintable(service->error()));QCOMPARE(session.state().scene(),branchScene);
        QVERIFY(!service->canUndo());QCOMPARE(session.state().perspectivePlayer,perspective);
        service->stopPractice();QVERIFY(source.open(QIODevice::ReadOnly));QCOMPARE(source.readAll(),bytes);
        service->setDataRoot(temp.path());
        QVERIFY(service->openReplay(branch));QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QVERIFY(session.replayMode());QVERIFY(!service->canTakeOverReplay());
        session.seekReplay(session.replayLength());QCOMPARE(session.state().turnPlayer,1);
        QVERIFY(session.state().instanceAt(0,4,0)>0);
        session.leave();
        QVERIFY(service->openReplay(retried));QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QVERIFY(session.replayMode());session.seekReplay(session.replayLength());
        QCOMPARE(session.state().turnPlayer,0);QCOMPARE(session.state().instanceAt(0,4,0),0);
    }
    void shadowKeepsSummonHistory() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root)));
        auto& s=client.duelSession();
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto* peer=server.nextPendingConnection();
        const auto game=[](const QByteArray& b){return wire::packet(1,b);};
        const auto msg=[&](const char* hex){return game(QByteArray::fromHex(hex));};
        const auto move=[&](int code,const char* locs) {
            return game(QByteArray(1,50)+wire::integer(code)+QByteArray::fromHex(locs)+wire::integer(0));
        };
        const auto activate=[&](int code,const char* address) {
            return game(QByteArray(1,70)+wire::integer(code)+QByteArray::fromHex(address)
                +wire::integer(0)+char(1))+msg("4701")+msg("4801");
        };
        const auto summon=[&](int code,const char* loc) {
            return game(QByteArray(1,62)+wire::integer(code)+QByteArray::fromHex(loc))+msg("3f");
        };
        peer->write(wire::packet(0x12,QByteArray(20,0))+wire::packet(0x13,QByteArray(1,0))
            +msg("040005401f0000401f000028000f0028000f00")+msg("2801")+msg("290400"));
        QTRY_VERIFY(s.state().started);
        QSignalSpy sent(&s,&DuelSession::packetSent);
        // 增殖的 G 适用后，对方分两次特召到两边。第一只已离场，检索后又洗了手牌。
        peer->write(move(23434538,"0000000000100001")+activate(23434538,"00100000000200")+msg("4901")+msg("4a")
            +move(32807846,"0000000001080001")+activate(32807846,"01080000010800")
            +move(89631139,"0101270001040001")+summon(89631139,"01040001")
            +move(89631139,"0104000101100001")
            +move(27204312,"0000000000040001")+summon(27204312,"00040001")
            +move(0,"0101260001020008")+msg("21010100000000")+msg("4901")
            +msg("a0000400010601000000")+msg("5a00020000000000000000")+msg("4a"));
        QTRY_VERIFY(!s.duelHistory().isEmpty() && s.duelHistory().last().toMap()["kind"]=="draw");
        QTRY_COMPARE(s.duelHistory().last().toMap()["source"].toUInt(),23434538u);
        QCOMPARE(s.state().handSize(1),1);
        // 同样由对方发动，但双方各特召一次。抽卡张数可以排除全由对方召唤的解释。
        peer->write(activate(32807846,"01080000010800")
            +move(89631139,"0110000101040001")+summon(89631139,"01040001")
            +move(89631139,"0000000000040101")+summon(89631139,"00040101")
            +msg("4901")+msg("6501000104000100")+msg("5e01a01c0000")+msg("5a000100000000")+msg("4a"));
        QTRY_COMPARE(s.state().handSize(0),3);
        QTRY_COMPARE(s.duelHistory().last().toMap()["source"].toUInt(),23434538u);
        QCOMPARE(sent.size(),0);
        s.leave();
    }
    void shadowHintRequiresMatchingEvent() {
        DuelState state;
        DuelJournal journal;
        const DuelJournal::CardInfo scripts=[](quint32) {
            return QVariantMap{{"script","Duel.RegisterEffect Duel.Draw EVENT_FREE_CHAIN CATEGORY_DRAW HINT_CARD EVENT_TO_HAND"}};
        };
        const auto send=[&](QByteArray b){state.apply(b);journal.record(b,state,1,&scripts);};
        const auto msg=[&](const char* hex){send(QByteArray::fromHex(hex));};
        msg("040005401f0000401f000028000f0028000f00");msg("2801");msg("290400");
        const auto code=wire::integer(47605577);
        const auto hint=QByteArray::fromHex("020a00")+code;
        send(QByteArray(1,50)+code+QByteArray::fromHex("000000000010000100000000"));
        send(QByteArray(1,70)+code+QByteArray::fromHex("001000000002000000000001"));
        msg("4701");msg("4801");msg("4901");msg("4a");
        const auto source=[&]{return journal.entries().last().toMap()["source"].toUInt();};
        send(hint);msg("5a000100000000");
        QCOMPARE(source(),0u);
        msg("3200000000010127000102000840000000");send(hint);msg("5a00020000000000000000");
        QCOMPARE(source(),0u);
        msg("3200000000010126000102010840000000");send(hint);msg("5a000100000000");
        QCOMPARE(source(),47605577u);
        msg("5a000100000000");
        QCOMPARE(source(),0u);
        // 发动另一张卡时，对方加手、确认和洗牌后触发独立抽卡。
        send(QByteArray(1,70)+wire::integer(24749710)+QByteArray::fromHex("010200000102000000000001"));
        msg("3200000000010125000102020840000000");
        send(QByteArray::fromHex("1f000001")+wire::integer(89631139)+QByteArray::fromHex("010202"));
        msg("210103000000000000000000000000");msg("2001");
        send(hint);msg("5a000100000000");
        QCOMPARE(source(),47605577u);
        QVERIFY(!journal.entries().last().toMap().contains("linkSerial"));
        QCOMPARE(journal.groups().last().toMap()["source"].toUInt(),47605577u);
        msg("4701");msg("4801");msg("5a010100000000");
        QVERIFY(journal.entries().last().toMap().contains("linkSerial"));
    }
    void shadowTracksDelayedAndReplacedDraws() {
        DuelState state;
        DuelJournal journal;
        const DuelJournal::CardInfo scripts=[](quint32 id) {
            if(id==73090586)return QVariantMap{{"script","Duel.ChangeChainOperation Duel.Draw HINT_CARD"}};
            return QVariantMap{{"script","Duel.RegisterEffect Duel.Draw EVENT_FREE_CHAIN CATEGORY_DRAW HINT_CARD EVENT_TO_HAND"}};
        };
        const auto send=[&](QByteArray b){state.apply(b);journal.record(b,state,1,&scripts);};
        const auto msg=[&](const char* hex){send(QByteArray::fromHex(hex));};
        const auto activate=[&](int code) {
            send(QByteArray(1,50)+wire::integer(code)+QByteArray::fromHex("000000000010000100000000"));
            send(QByteArray(1,70)+wire::integer(code)+QByteArray::fromHex("001000000002000000000001"));
            msg("4701");msg("4801");
        };
        msg("040005401f0000401f000028000f0028000f00");msg("2801");msg("290400");
        activate(23434538);
        send(QByteArray::fromHex("020a00")+wire::integer(73090586));
        msg("5a000100000000");msg("4901");msg("4a");
        QVERIFY(journal.lingeringEffects().isEmpty());
        activate(47605577);
        msg("4901");msg("4a");
        QCOMPARE(journal.lingeringEffects().size(),1);
        const auto checkDraw=[&] {
            send(QByteArray::fromHex("020a00")+wire::integer(47605577));
            msg("5a000100000000");
            QCOMPARE(journal.entries().last().toMap()["source"].toUInt(),47605577u);
        };
        // 两个来源区域一起回手，只触发一次。
        msg("3200000000000000000110000100000000");msg("3200000000000000000120000100000000");
        msg("3200000000011000010102000840000000");msg("3200000000012000010102010840000000");
        checkDraw();
        // 相同的移动顺序也可能来自两次独立操作，核对实际抽卡张数。
        msg("3200000000000000000110000100000000");msg("3200000000000000000120000100000000");
        msg("3200000000011000010102020840000000");msg("3200000000012000010102030840000000");
        send(QByteArray::fromHex("020a00")+wire::integer(47605577));
        msg("5a00020000000000000000");
        QCOMPARE(journal.entries().last().toMap()["source"].toUInt(),47605577u);
        // 特召手续中的回手跨越洗牌和双方不同的等待消息。
        msg("3200000000000000000108000800000000");msg("3200000000010800080102040800080000");
        msg("2101050000000000000000000000000000000000000000");msg("02030100000000");
        msg("3200000000010200080104000100080000");msg("3e0000000001040001");msg("03");msg("3f");
        checkDraw();
    }
    void shadowEndPhaseDrawCountsPublicRaces() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root)));
        auto& s=client.duelSession();
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto* peer=server.nextPendingConnection();
        const auto game=[](const QByteArray& b){return wire::packet(1,b);};
        const auto msg=[&](const char* hex){return game(QByteArray::fromHex(hex));};
        const auto place=[&](int code,const char* slot) {
            return game(QByteArray(1,50)+wire::integer(code)+wire::integer(0)+QByteArray::fromHex(slot)+wire::integer(0));
        };
        constexpr int code=97262307;
        // 蕾祸之姬邪眼除外后发动。结束阶段按场上的种族数抽卡，同种族只计一次。
        peer->write(wire::packet(0x12,QByteArray(20,0))+wire::packet(0x13,QByteArray(1,0))
            +msg("040005401f0000401f000028000f0028000f00")+msg("2800")+msg("290400")
            +place(code,"00200001")
            +game(QByteArray(1,70)+wire::integer(code)+QByteArray::fromHex("00200000002000")
                +wire::integer(code*16+1)+char(1))
            +msg("4701")+msg("4801")+msg("4901")+msg("4a")
            +place(23434538,"00040001")+place(4179849,"00040101")+place(13193642,"00040201")
            +msg("290002")+game(QByteArray::fromHex("020a00")+wire::integer(code))
            +msg("5a00020000000000000000"));
        QTRY_COMPARE(s.state().handSize(0),2);
        QTRY_COMPARE(s.duelHistory().last().toMap()["source"].toInt(),code);
        s.leave();
    }
    void shadowUsesOnlySynchronizedCards() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        QTemporaryDir pack;
        QVERIFY(pack.isValid() && QDir(pack.path()).mkpath("expansions/script"));
        // 隔离脚本同时检查不同实例间的引用、服务器覆盖值和洗手后的占位卡。
        QFile script(pack.filePath("expansions/script/c19162134.lua"));
        QVERIFY(script.open(QIODevice::WriteOnly));
        script.write(R"lua(
function c19162134.initial_effect(c)
    local e=Effect.CreateEffect(c)
    e:SetType(EFFECT_TYPE_FIELD+EFFECT_TYPE_CONTINUOUS)
    e:SetRange(LOCATION_FZONE)
    e:SetCode(EVENT_DAMAGE)
    e:SetOperation(function(e,tp,eg,ep,ev)
        local m=Duel.GetFieldCard(0,LOCATION_MZONE,2)
        local eq=Duel.GetFieldCard(0,LOCATION_SZONE,0)
        local h=Duel.GetFieldCard(1,LOCATION_HAND,0)
        if m and eq and h and m:GetOwner()==1 and m:GetLevel()==6 and m:GetAttack()==1777
            and m:GetOverlayCount()==1 and m:GetCounter(1)==3 and e:GetHandler():IsHasCardTarget(m)
            and eq:GetEquipTarget()==m and h:GetOriginalCode()==0
            and Duel.GetCurrentPhase()==PHASE_MAIN1 and Duel.GetTurnPlayer()==1
            and Duel.GetLP(0)==7000 and Duel.GetFieldGroupCount(1,LOCATION_DECK,0)==39
            then Duel.Draw(tp,1,REASON_EFFECT) end
    end)
    c:RegisterEffect(e)
end
)lua");
        script.close();
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root)));
        auto& s=client.duelSession();
        s.setProbeDataRoot(root,pack.path());
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto* peer=server.nextPendingConnection();
        const auto msg=[](const char* hex){return wire::packet(1,QByteArray::fromHex(hex));};
        const auto place=[](int code,const char* loc) {
            return wire::packet(1,QByteArray(1,50)+wire::integer(code)+wire::integer(0)
                +QByteArray::fromHex(loc)+wire::integer(0));
        };
        QSignalSpy sync(&s,&DuelSession::shadowSynchronized);
        peer->write(wire::packet(0x12,QByteArray(20,0))+wire::packet(0x13,QByteArray(1,0))
            +msg("040005401f0000401f000028000f0028000f00")+msg("2801")+msg("290400")
            +wire::packet(1,QByteArray::fromHex("5a0101")+wire::integer(89631139))
            +msg("21010100000000")+place(19162134,"00080501")+place(89631139,"00040201")
            +place(83764718,"00080001")+place(89631139,"00840200")
            +msg("07000402140000001001040006000000f106000001000000")
            +msg("6501000004020300")+msg("5d0008000100040201")+msg("600008050100040201"));
        QTRY_COMPARE(s.state().handSize(1),1);
        QTRY_VERIFY(s.state().instanceAt(0,132,2)!=0);
        QTRY_VERIFY(!sync.isEmpty() && sync.last()[0].toInt()==114 && sync.last()[1].toInt()==110);
        peer->write(msg("5b00e8030000")+msg("5a000100000000"));
        QTRY_COMPARE(s.state().lp[0],7000);
        QTRY_COMPARE(s.duelHistory().last().toMap()["source"].toUInt(),19162134u);
        s.leave();
    }
    void shadowKeepsScriptStateAcrossDamage() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        QTemporaryDir pack;
        QVERIFY(pack.isValid() && QDir(pack.path()).mkpath("expansions/script"));
        QFile script(pack.filePath("expansions/script/c19162134.lua"));
        QVERIFY(script.open(QIODevice::WriteOnly));
        script.write(R"lua(
function c19162134.initial_effect(c)
    local hits=0
    local e=Effect.CreateEffect(c)
    e:SetType(EFFECT_TYPE_FIELD+EFFECT_TYPE_CONTINUOUS)
    e:SetRange(LOCATION_FZONE)
    e:SetCode(EVENT_DAMAGE)
    e:SetOperation(function(e,tp)
        hits=hits+1
        if hits==2 then Duel.Draw(tp,1,REASON_EFFECT) end
    end)
    c:RegisterEffect(e)
end
)lua");
        script.close();
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root)));
        auto& s=client.duelSession();
        s.setProbeDataRoot(root,pack.path());
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto* peer=server.nextPendingConnection();
        const auto msg=[](const char* hex){return wire::packet(1,QByteArray::fromHex(hex));};
        const auto start=msg("040005401f0000401f000028000f0028000f00")+msg("2801")+msg("290400")
            +wire::packet(1,QByteArray(1,50)+wire::integer(19162134)+wire::integer(0)
                +QByteArray::fromHex("00080501")+wire::integer(0));
        const auto damage=msg("5b00e8030000"),draw=msg("5a000100000000");
        QSignalSpy sync(&s,&DuelSession::shadowSynchronized);
        peer->write(wire::packet(0x12,QByteArray(20,0))+wire::packet(0x13,QByteArray(1,0))+start);
        QTRY_VERIFY(s.state().started);
        QSignalSpy sent(&s,&DuelSession::packetSent);
        // 同一批包中第一次受伤不抽，第二次才能抽。普通快照无法还原脚本的局部变量。
        peer->write(damage+msg("03")+damage+draw);
        QTRY_COMPARE(s.state().lp[0],6000);
        QTRY_COMPARE(s.duelHistory().last().toMap()["source"].toUInt(),19162134u);
        sync.clear();
        peer->write(start+damage+draw);
        QTRY_COMPARE(s.state().lp[0],7000);
        QTRY_VERIFY(std::any_of(sync.cbegin(),sync.cend(),[](const auto& args){return args[2].toBool();}));
        QCOMPARE(s.duelHistory().last().toMap()["source"].toUInt(),0u);
        // 第一击的错误抽卡会触发重建。再开一局，让第二击和真正的抽卡跨过普通刷新。
        peer->write(start+damage+msg("03")+damage);
        QTRY_COMPARE(s.state().lp[0],6000);
        QTest::qWait(80);
        peer->write(draw);
        QTRY_COMPARE(s.duelHistory().last().toMap()["source"].toUInt(),19162134u);
        QCOMPARE(sent.size(),0);
        s.leave();
    }
    void shadowUsesOnlySameLinkDisclosure() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root)));
        auto& s=client.duelSession();
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto* peer=server.nextPendingConnection();
        const auto msg=[](const char* hex){return wire::packet(1,QByteArray::fromHex(hex));};
        const auto card=[](int type,int code,const char* loc){
            return wire::packet(1,QByteArray(1,char(type))+wire::integer(code)+QByteArray::fromHex(loc));
        };
        const int bird=42141493,monster=1855886;
        const auto setup=msg("040005401f0000401f000028000f0028000f00")+msg("2801")+msg("290400")
            +card(50,bird,"000000000010000100000000")
            +wire::packet(1,QByteArray(1,70)+wire::integer(bird)+QByteArray::fromHex("00100000000200")
                +wire::integer(bird*16)+char(1))
            +msg("4701")+msg("4801")+msg("4901")+msg("4a")
            +card(50,32807846,"000000000108000100000000")+card(70,32807846,"010800000108000000000001")
            +msg("4701")+msg("4801")+card(50,0,"010127000104000800080000")+card(62,0,"01040008")+msg("3f");
        const auto reveal=wire::packet(1,QByteArray::fromHex("1f000001")+wire::integer(monster)+QByteArray::fromHex("010400"));
        const auto finish=card(50,monster,"010400080110000140000000")+msg("4901")+msg("5a000100000000");
        QSignalSpy sync(&s,&DuelSession::shadowSynchronized);
        peer->write(wire::packet(0x12,QByteArray(20,0))+wire::packet(0x13,QByteArray(1,0)));
        // 里侧特召后在结算前离场。仅离场时看到卡号不能补认，收到同一实例的公开消息才可以。
        for(bool shown:{false,true}) {
            sync.clear();
            peer->write(setup+(shown?reveal:QByteArray{})+finish);
            QTRY_VERIFY(std::any_of(sync.cbegin(),sync.cend(),[](const auto& args){return args[2].toBool();}));
            QCOMPARE(s.duelHistory().last().toMap()["source"].toInt(),shown?bird:0);
        }
        s.leave();
    }
    void shadowContinuousDraws() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root)));
        auto& s=client.duelSession();
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto* peer=server.nextPendingConnection();
        const auto msg=[](const char* hex){return wire::packet(1,QByteArray::fromHex(hex));};
        const auto field=[](int code,int slot) {
            return wire::packet(1,QByteArray(1,50)+wire::integer(code)+wire::integer(0)
                +QByteArray::fromHex("0008")+char(slot)+char(1)+wire::integer(0));
        };
        peer->write(wire::packet(0x12,QByteArray(20,0))+wire::packet(0x13,QByteArray(1,0))
            +msg("040005401f0000401f000028000f0028000f00")+msg("2801")+msg("290400"));
        QTRY_VERIFY(s.state().started);
        QSignalSpy sent(&s,&DuelSession::packetSent);
        QSignalSpy synced(&s,&DuelSession::shadowSynchronized);
        QTRY_VERIFY(!synced.isEmpty());
        QCOMPARE(synced.last()[0].toInt(),110);
        QCOMPARE(synced.last()[1].toInt(),110);
        const auto two=msg("5a00020000000000000000");
        // 娱乐决斗留在场地区，受到伤害后剩 500 LP，常驻脚本自行判断能否抽二。
        peer->write(field(19162134,5)+msg("5b004c1d0000")+msg("020a0000000000")+two);
        QTRY_COMPARE(s.state().lp[0],500);
        QTRY_COMPARE(s.duelHistory().last().toMap()["source"].toUInt(),19162134u);
        // 便乘跨回合。我方控制着对方的怪兽，场面调整时不能多出归还怪兽的选区询问。
        const auto controlled=wire::packet(1,QByteArray(1,50)+wire::integer(89631139)
            +wire::integer(0)+QByteArray::fromHex("00040201")+wire::integer(0));
        peer->write(field(48539234,1)+msg("2800")+msg("290400")
            +controlled+msg("070004020c0000000000040001000000")+msg("5a010100000000")+two);
        QTRY_COMPARE(s.duelHistory().last().toMap()["source"].toUInt(),48539234u);
        QCOMPARE(sent.size(),0);
        s.leave();
    }
    void publicDrawProbeUsesResolvedScripts() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root)));
        auto& s=client.duelSession();
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto* peer=server.nextPendingConnection();
        const auto game=[](const QByteArray& b){return wire::packet(1,b);};
        const auto msg=[&](const char* hex){return game(QByteArray::fromHex(hex));};
        const auto effect=[&](int code,int slot) {
            const auto at=QByteArray::fromHex("0008")+char(slot);
            return game(QByteArray(1,50)+wire::integer(code)+wire::integer(0)+at+char(1)+wire::integer(0))
                +game(QByteArray(1,70)+wire::integer(code)+at+char(0)+at+wire::integer(0)+char(1))
                +msg("4701")+msg("4801");
        };
        const auto add=msg("3200000000010127000102000840000000");
        const auto draw=msg("5a000100000000");
        peer->write(wire::packet(0x12,QByteArray(20,0))+wire::packet(0x13,QByteArray(1,0))
            +msg("040005401f0000401f000028000f0028000f00")+msg("2801")+msg("290400"));
        QTRY_VERIFY(s.state().started);
        QSignalSpy sent(&s,&DuelSession::packetSent);
        // 合乘适用后，对手检索。实际抽卡在检索的连锁环结束后才发生，双方卡号均未知。
        peer->write(effect(1372887,0)+msg("4901")+msg("4a")+effect(32807846,1)
            +add+msg("4901")+msg("020a0000000000")+draw+msg("4a"));
        QTRY_VERIFY(!s.duelHistory().isEmpty() && s.duelHistory().last().toMap()["kind"]=="draw");
        QTRY_COMPARE(s.duelHistory().last().toMap()["source"].toUInt(),1372887u);
        QCOMPARE(s.historyGroups().last().toMap()["source"].toUInt(),1372887u);
        const auto before=s.duelHistory().size();
        QSignalSpy checked(&s,&DuelSession::shadowSynchronized);
        // 同样一次加手，实收两张，与脚本不符时不标注。
        peer->write(msg("3200000000010126000102010840000000")+msg("5a00020000000000000000"));
        QTRY_VERIFY(s.duelHistory().size()>before && s.duelHistory().last().toMap()["count"].toInt()==2);
        QTRY_VERIFY(std::any_of(checked.cbegin(),checked.cend(),[](const auto& args){return args[2].toBool();}));
        QVERIFY(!s.duelHistory().last().toMap().contains("source"));
        // 同一组实际多抽一次，即使第一条已经补过图也要撤回。
        peer->write(msg("3200000000010125000102020840000000")+draw);
        QTRY_COMPARE(s.duelHistory().last().toMap()["source"].toUInt(),1372887u);
        const auto first=s.duelHistory().size()-1;
        peer->write(draw);
        QTRY_VERIFY(s.duelHistory().size()>first+1);
        QVERIFY(!s.duelHistory().at(first).toMap().contains("source"));
        QVERIFY(!s.duelHistory().last().toMap().contains("source"));
        QCOMPARE(sent.size(),0);
        s.leave();
    }
    void summonPreviewRemapsDuplicateCards() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root)));
        auto& s=client.duelSession();
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto* peer=server.nextPendingConnection();
        const auto game=[](QByteArray b){return wire::packet(1,b);};
        const auto monster=wire::integer(58143852),copy=wire::integer(89631139);
        const auto idle=game(QByteArray::fromHex("0b010001")+monster+QByteArray::fromHex("01020000000000000000"));
        peer->write(wire::packet(0x12,QByteArray(20,0))+wire::packet(0x13,QByteArray(1,0))
            +game(QByteArray::fromHex("040105401f0000401f00002800000028000000"))
            +game(QByteArray::fromHex("2801"))+game(QByteArray::fromHex("290400"))
            +game(QByteArray::fromHex("5a0103")+monster+copy+copy)+idle);
        QTRY_COMPARE(s.request()["message"].toInt(),11);
        QSignalSpy sent(&s,&DuelSession::packetSent);
        const auto choose=[&](){return s.answer(s.request()["serial"].toInt(),{0});};
        QVERIFY(choose());
        QVERIFY(s.request()["summonPending"].toBool());
        s.cancelRequest(s.request()["serial"].toInt());
        QCOMPARE(s.request()["message"].toInt(),11);
        QVERIFY(choose());
        QTRY_VERIFY(s.request()["summonPreview"].toBool());
        QVERIFY(s.request()["cancelable"].toBool());
        const int old=s.request()["serial"].toInt();
        s.cancelRequest(old);
        QVERIFY(!s.answer(old,{0}));
        QCOMPARE(s.request()["message"].toInt(),11);
        QCOMPARE(sent.size(),0);
        QVERIFY(choose());
        QTRY_VERIFY(s.request()["summonPreview"].toBool());
        const auto opts=s.request()["options"].toList();
        QCOMPARE(opts.size(),2);
        const auto entry=[&](int i){
            return copy+QByteArray::fromHex("0102")+QByteArray(1,char(opts[i].toMap()["sequence"].toInt()))+QByteArray(1,10);
        };
        const auto hint=game(QByteArray::fromHex("020301f5010000"));
        const auto reordered=game(QByteArray::fromHex("0f0100010102")+entry(1)+entry(0));
        QVERIFY(choose());
        QCOMPARE(sent.size(),1);QCOMPARE(sent[0][1].toByteArray(),wire::integer(1));
        peer->write(hint+reordered);
        QTRY_COMPARE(sent.size(),2);QCOMPARE(sent[1][1].toByteArray(),QByteArray::fromHex("0101"));
        QVERIFY(s.request().isEmpty());
        // 重试、候选变化、换题都不能重发旧选择。
        peer->write(game(QByteArray(1,1)));
        QTRY_COMPARE(s.request()["message"].toInt(),15);
        QCOMPARE(sent.size(),2);QVERIFY(!s.request()["cancelable"].toBool());
        peer->write(idle);
        QTRY_COMPARE(s.request()["message"].toInt(),11);
        QVERIFY(choose());
        QTRY_VERIFY(s.request()["summonPreview"].toBool());
        QVERIFY(choose());
        peer->write(hint+game(QByteArray::fromHex("0f0100010101")+entry(0)));
        QTRY_COMPARE(s.request()["message"].toInt(),15);
        QCOMPARE(sent.size(),3);QVERIFY(!s.request()["cancelable"].toBool());
        peer->write(idle);
        QTRY_COMPARE(s.request()["message"].toInt(),11);
        QVERIFY(choose());
        peer->write(game(QByteArray::fromHex("0d0100000000")));
        QTRY_COMPARE(s.request()["message"].toInt(),13);
        QTest::qWait(150);
        QCOMPARE(s.request()["message"].toInt(),13);QCOMPARE(sent.size(),3);
    }
    void practiceSummonPreviewUndo() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root)));
        auto* engine=qobject_cast<EngineService*>(client.engine());
        auto& s=client.duelSession();s.setChainMode(1);
        DeckList deck;deck.zones[0].append(58143852);
        for(int i=1;i<40;++i)deck.zones[0].append(89631139);
        QVERIFY(engine->startCustomPractice(deck.data(),{58143852,89631139}));
        QTRY_COMPARE_WITH_TIMEOUT(s.request()["message"].toInt(),11,10000);
        const auto idle=s.request();
        int index=-1;
        for(const auto& value:idle["options"].toList()) {
            const auto option=value.toMap();
            if(option["handSummon"].toBool())index=option["index"].toInt();
        }
        QVERIFY(index>=0);
        QSignalSpy sent(&s,&DuelSession::practiceResponse);
        QVERIFY(s.answer(idle["serial"].toInt(),{index}));
        QTRY_VERIFY(s.request()["summonPreview"].toBool());
        s.cancelRequest(s.request()["serial"].toInt());
        QVERIFY(!engine->canUndo());QCOMPARE(sent.size(),0);
        QVERIFY(s.answer(s.request()["serial"].toInt(),{index}));
        QTRY_VERIFY(s.request()["summonPreview"].toBool());
        QVERIFY(s.answer(s.request()["serial"].toInt(),{0}));
        QTRY_COMPARE_WITH_TIMEOUT(s.request()["message"].toInt(),18,10000);
        QCOMPARE(sent.size(),2);
        QVERIFY(sent[0][1].toBool());QVERIFY(!sent[1][1].toBool());
        QVERIFY(engine->undoPractice());
        QTRY_COMPARE_WITH_TIMEOUT(s.request()["message"].toInt(),11,10000);
        QCOMPARE(s.state().handSize(0),2);QVERIFY(!engine->canUndo());
        engine->stopPractice();
    }
    void networkSynchroUsesCurrentLevelAndMaterialScript() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root)));
        auto& s=client.duelSession();
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto* peer=server.nextPendingConnection();
        const auto game=[](QByteArray b){return wire::packet(1,b);};
        // 我方是核心玩家 1。喷气同调士的当前等级改成 3，米迦勒只接受光属性非调整。
        const int tuner=9742784,light=65367484,earth=91152256,target=4779823;
        QByteArray frames=wire::packet(0x12,QByteArray(20,0))+wire::packet(0x13,QByteArray(1,0))
            +game(QByteArray::fromHex("040105401f0000401f000028000f0028000100"));
        int index=0;
        for(int code:{tuner,light,earth}) {
            QByteArray move(1,50);wire::u32(move,code);wire::u32(move,0);
            wire::u8(move,1);wire::u8(move,4);wire::u8(move,index++);wire::u8(move,1);wire::u32(move,0);
            frames+=game(move);
        }
        frames+=game(QByteArray::fromHex("070104000c0000001000000003000000"));
        // 对手未知盖怪只占位，不给它指定身份。
        frames+=game(QByteArray::fromHex("3200000000000000000004000800000000"));
        frames+=game(QByteArray::fromHex("2801"))+game(QByteArray::fromHex("290400"));
        const auto idle=game(QByteArray::fromHex("0b010001")+wire::integer(target)+QByteArray::fromHex("01400000000000000000"));
        const auto selection=game(QByteArray::fromHex("02030100020000"))
            +game(QByteArray::fromHex("0f0101010101")+wire::integer(tuner)+QByteArray::fromHex("01040000"));
        peer->write(frames+idle);
        QTRY_COMPARE(s.request()["message"].toInt(),11);
        QVERIFY(s.answer(s.request()["serial"].toInt(),{0}));
        QSignalSpy sent(&s,&DuelSession::packetSent);
        peer->write(selection);
        QTRY_COMPARE(s.request()["message"].toInt(),15);
        QVERIFY(s.request()["enginePreview"].toBool());
        const auto plans=s.request()["synchroPlans"].toList();
        QCOMPARE(plans.size(),1);
        const auto id=[&](int slot){return s.state().instanceAt(1,4,slot);};
        QCOMPARE(plans.first().toList(),QVariantList({id(0),id(1)}));
        QCOMPARE(s.state().card(s.state().instanceAt(0,4,0))["code"].toInt(),0);
        const int serial=s.request()["serial"].toInt();
        QVERIFY(!s.answerSynchro(serial,{id(0),id(2)}));
        QCOMPARE(sent.size(),0);
        QVERIFY(s.answerSynchro(serial,{id(0),id(1)}));
        QCOMPARE(sent.size(),1);
        const auto sum=QByteArray::fromHex("17000107000000010601")+wire::integer(tuner)
            +QByteArray::fromHex("0104000300000001")+wire::integer(light)+QByteArray::fromHex("01040104000000");
        peer->write(game(QByteArray::fromHex("02030100020000"))+game(sum)+idle);
        QTRY_COMPARE(s.request()["message"].toInt(),11);
        QCOMPARE(sent.size(),2);
        QVERIFY(s.answer(s.request()["serial"].toInt(),{0}));
        // 后一条请求覆盖试算时，迟到的结果不能恢复上一题。
        peer->write(selection+game(QByteArray::fromHex("0d0100000000")));
        QTRY_COMPARE(s.request()["message"].toInt(),13);
        QTest::qWait(180);
        QCOMPARE(s.request()["message"].toInt(),13);
        QCOMPARE(sent.size(),3);
    }
    void practiceOpeningKeepsOrderedPhasePulses() {
        constexpr int phaseMs=400, toleranceMs=10;
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root)));client.enableHome();
        auto* service=qobject_cast<EngineService*>(client.engine());auto& session=client.duelSession();
        session.setChainMode(1);session.setPresentationEnabled(true);
        DeckList deck;for(int i=0;i<40;++i)deck.zones[0].append(89631139);
        QList<int> phases,durations,bannerDurations;QList<qint64> times,bannerTimes;QStringList bannerTexts;QElapsedTimer clock;clock.start();
        QList<int> expectedBannerDurations;
        QList<int> openingTurns,openingPlayers;
        QList<qint64> firstDrawTimes[2];QList<int> openingDrawDelays[2];
        connect(&session,&DuelSession::animationRequested,this,[&](const QVariantMap& event){
            const auto from=event["from"].toMap(),to=event["to"].toMap();
            if(event["kind"]=="move" && from["location"].toInt()==1 && to["location"].toInt()==2 && session.state().turn==0){
                const int player=from["player"].toInt();firstDrawTimes[player].append(clock.elapsed());openingDrawDelays[player].append(event["delay"].toInt());
            }
            if(event["kind"]=="banner") {
                const bool opening=event["text"]==QStringLiteral("决斗开始");
                expectedBannerDurations.append(opening?680:event["style"]=="phase"?phaseMs:500);
                bannerDurations.append(event["duration"].toInt());bannerTimes.append(clock.elapsed());bannerTexts.append(event["text"].toString());
            }
            if(event["kind"]=="banner" && session.state().phase && event["text"]==session.info()["phaseName"]){
                if(event.value("previousPhase",-1).toInt()==0) {
                    openingTurns.append(event.value("turn",-1).toInt());
                    openingPlayers.append(event.value("turnPlayer",-1).toInt());
                }
                phases.append(session.state().phase);durations.append(event["duration"].toInt());times.append(clock.elapsed());
            }
        });
        QVERIFY(service->startPractice(deck.data()));
        QTRY_VERIFY_WITH_TIMEOUT(!service->busy() && !session.request().isEmpty() && session.state().phase==4,15000);
        QCOMPARE(phases,QList<int>({1,2,4}));
        QCOMPARE(durations,QList<int>({phaseMs,phaseMs,phaseMs}));
        QCOMPARE(firstDrawTimes[0].size(),5);QCOMPARE(firstDrawTimes[1].size(),0);
        QVERIFY(openingDrawDelays[1].isEmpty());QCOMPARE(session.state().handSize(1),0);
        QVERIFY2(times[0]>firstDrawTimes[0].last(),"我方起手先于抽卡阶段播报");
        QCOMPARE(openingDrawDelays[0],QList<int>({0,36,72,108,144}));
        QVERIFY2(times[1]-times[0]>=phaseMs-toleranceMs && times[2]-times[1]>=phaseMs-toleranceMs,"抽卡和准备阶段应分别留出阅读时间");
        // 执行一个动作再撤销：恢复进度时不能重新播放整场开局。
        const auto initial=session.state().scene(),request=session.request();const auto options=request["options"].toList();int action=-1;
        for(int i=0;i<options.size();++i)if(options[i].toMap()["label"].toString().contains(QStringLiteral("结束回合"))){action=i;break;}
        QVERIFY(action>=0);QVERIFY(session.answer(request["serial"].toInt(),{action}));
        QTRY_VERIFY_WITH_TIMEOUT(session.state().turn>=2 && session.state().phase==4 && !session.request().isEmpty(),15000);
        // 对手自动跳过操作，再次轮到我方时已是第三回合。每回合只在首个阶段带上归属。
        QCOMPARE(openingTurns,QList<int>({1,2,3}));
        QCOMPARE(openingPlayers,QList<int>({0,1,0}));
        QVERIFY(!bannerTexts.contains(QStringLiteral("第 2 回合")));
        QCOMPARE(bannerTexts.first(),QStringLiteral("决斗开始"));
        QCOMPARE(bannerTexts.count(QStringLiteral("决斗开始")),1);
        for(int i=0;i<bannerDurations.size();++i) {
            QCOMPARE(bannerDurations[i],expectedBannerDurations[i]);
            if(i)QVERIFY2(bannerTimes[i]-bannerTimes[i-1]>=bannerDurations[i-1]-toleranceMs,qPrintable(bannerTexts[i-1]+" -> "+bannerTexts[i]));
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
            QCOMPARE(client.scene()["opponentHand"].toList().size(),0);QCOMPARE(client.scene()["opponentDeck"].toList().size(),40);
            QVERIFY(service->addOpponentHand(89631155));
            QTRY_VERIFY(!service->busy() && session.state().handSize(1)==1);
            QCOMPARE(client.scene()["opponentDeck"].toList().size(),40);
            QCOMPARE(initial["opponentExtra"].toList().size(),15);
            for(const auto& card:initial["opponentExtra"].toList())QCOMPARE(card.toMap()["code"].toUInt(),23995346u);
            QCOMPARE(session.info()["opponentName"].toString(),QStringLiteral("机器人"));QCOMPARE(session.state().lp[1],8000);
            for(const auto& card:client.scene()["opponentHand"].toList())QCOMPARE(card.toMap()["code"].toUInt(),89631155u);
            for(int step=0;step<16 && session.state().scene()["ownGrave"].toList().isEmpty();++step) {
                QTRY_VERIFY(!service->busy() && !session.request().isEmpty());
                const auto request=session.request();const auto options=request["options"].toList();int selected=0;
                for(int i=0;i<options.size();++i)if(options[i].toMap()["action"]==QStringLiteral("发动效果")){selected=i;break;}
                QVERIFY(session.answer(request["serial"].toInt(),{selected}));
                QTest::qWait(20);QTRY_VERIFY(!service->busy() && !session.request().isEmpty());
                QVERIFY2(service->error().isEmpty(),qPrintable(service->error()));
            }
            QCOMPARE(session.state().scene()["ownGrave"].toList().size(),1);
            if(code==42829885u){QCOMPARE(client.scene()["opponentHand"].toList().size(),0);QCOMPARE(client.scene()["opponentDeck"].toList().size(),41);}
            else QCOMPARE(session.state().lp[1],7500);
            int steps=0;
            while(service->canUndo() && steps++<20){QVERIFY(service->undoPractice());QTest::qWait(20);QTRY_VERIFY(!service->busy() && !session.request().isEmpty());}
            QVERIFY(steps<20);QCOMPARE(session.state().scene(),initial);QCOMPARE(session.state().lp[1],8000);
            service->stopPractice();
        }
    }
    void practiceHandTrapRoundTrip() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        QTemporaryDir dir;QVERIFY(dir.isValid());
        ClientController client;client.setManagedUserRoot(dir.path());QVERIFY(client.loadData(QUrl::fromLocalFile(root)));
        auto* service=qobject_cast<EngineService*>(client.engine());auto& s=client.duelSession();
        s.setChainMode(1);
        DeckList deck;deck.zones[0]={32807846,91152256};
        while(deck.zones[0].size()<40)deck.zones[0].append(89631139);
        QVERIFY(service->startCustomPractice(deck.data(),{32807846}));
        auto ready=[&](int msg){return !service->busy() && s.request()["message"].toInt()==msg;};
        QTRY_VERIFY_WITH_TIMEOUT(ready(11),15000);
        const auto initial=s.state().scene();
        QVERIFY(!service->addOpponentHand(23995346));QVERIFY(!service->addOpponentHand(0));
        for(int n=1;n<=2;++n) {
            QVERIFY(service->addOpponentHand(14558127));
            QTRY_VERIFY(ready(11) && s.state().handSize(1)==n);
        }
        QVERIFY(service->undoPractice());QTRY_VERIFY(ready(11) && s.state().handSize(1)==1);
        const auto answer=[&](int i){return s.answer(s.request()["serial"].toInt(),{i});};
        const auto activate=[&](quint32 code){
            const auto options=s.request()["options"].toList();
            for(int i=0;i<options.size();++i)if(options[i].toMap()["code"].toUInt()==code
                && options[i].toMap()["action"]==QStringLiteral("发动效果"))return answer(i);
            return false;
        };
        QVERIFY(activate(32807846));QTRY_VERIFY(ready(18));QVERIFY(answer(2));
        QTRY_VERIFY(ready(16) && s.request()["actingPlayer"].toInt()==1);
        const auto prompt=s.state().scene(),question=s.request();
        QVERIFY(service->addOpponentHand(10045474));
        QTRY_VERIFY(ready(16) && s.state().handSize(1)==2);
        QCOMPARE(s.request()["options"],question["options"]);
        QVERIFY(service->undoPractice());QTRY_VERIFY(ready(16));QCOMPARE(s.state().scene(),prompt);
        QVERIFY(activate(14558127));
        QTRY_VERIFY_WITH_TIMEOUT(ready(11) && s.state().handSize(1)==0,15000);
        const auto resolved=s.state().scene();
        QCOMPARE(resolved["opponentGrave"].toList().first().toMap()["code"].toUInt(),14558127u);
        QCOMPARE(s.state().handSize(0),0);
        QVERIFY(!client.saveLocalReplay(0,"trap").contains("error"));
        const auto path=dir.filePath("replay/trap.syrp");
        const auto record=readReplaySetup(path);
        QVERIFY(record.practice);QCOMPARE(record.additions.size(),1);
        QCOMPARE(record.additions.first().code,14558127u);
        QVERIFY(service->undoPractice());QTRY_VERIFY(ready(16));QCOMPARE(s.state().scene(),prompt);
        const auto choices=s.request()["options"].toList();
        QVERIFY(choices.last().toMap()["decline"].toBool());QVERIFY(answer(choices.size()-1));
        QTRY_VERIFY(ready(15));QCOMPARE(s.state().handSize(1),1);
        QVERIFY(service->retrySameDeal());QTRY_VERIFY(ready(11));QCOMPARE(s.state().scene(),initial);
        service->stopPractice();
        ReplayIndex index(nullptr);index.scan(dir.filePath("replay"),CardCatalog{});QTRY_VERIFY(!index.busy());
        index.filter("14558127",QStringLiteral("练习"));QCOMPARE(index.rowCount(),1);
        QCOMPARE(index.get(0)["second"].toMap()["opening"].toList().size(),0);
        QVERIFY(index.renameReplay(QUrl::fromLocalFile(path),"again").isEmpty());
        QCOMPARE(index.get(0)["name"].toString(),QString("again"));
        QVERIFY(service->openReplay(index.get(0)["file"].toUrl()));QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QVERIFY2(s.replayMode(),qPrintable(service->error()));s.seekReplay(s.replayLength());
        QCOMPARE(s.state().scene(),resolved);
        QVERIFY(service->takeOverReplay());QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QVERIFY2(s.takeoverMode(),qPrintable(service->error()));QCOMPARE(s.state().scene(),resolved);
        QVERIFY(!service->addOpponentHand(14558127));
        QVERIFY(!client.saveLocalReplay(0,"branch").contains("error"));
        QCOMPARE(readReplaySetup(dir.filePath("replay/branch.syrp")).additions.size(),1);
        QVERIFY(!replayEventCache(dir.filePath("replay/branch.syrp")).isEmpty());
        service->stopPractice();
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
        QVERIFY(!service->savePracticeReplay(branch));QVERIFY(service->canSavePractice());
        QTemporaryDir named;QVERIFY(named.isValid());client.setManagedUserRoot(named.path());
        QVERIFY(client.saveLocalReplay(0,"../bad").contains("error"));
        QCOMPARE(client.saveLocalReplay(0,QStringLiteral("练习复盘"))["name"].toString(),QStringLiteral("练习复盘"));
        QFile local(named.filePath(QStringLiteral("replay/练习复盘.syrp"))),original(branch.toLocalFile());
        QVERIFY(local.open(QIODevice::ReadOnly));QVERIFY(original.open(QIODevice::ReadOnly));
        QCOMPARE(local.readAll(),original.readAll());client.setManagedUserRoot(library.path());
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
        // 缺少引擎资源时仍须还原各自的增量与撤销分支，不得借用最后一次正常重建的缓存。
        service->setDataRoot(temp.path());
        for(const auto& pair:QList<QPair<QUrl,QVariantMap>>{{start,initial},{resolved,final},{undone,initial},{branch,branched}}) {
            QVERIFY(service->openReplay(pair.first));QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
            QVERIFY(session.replayMode());QVERIFY(!service->canTakeOverReplay());
            session.seekReplay(session.replayLength());
            const auto scene=session.state().scene();
            for(const auto& key:{"ownGrave","ownHand","ownSpells"}) {
                const auto cards=scene[key].toList(),expected=pair.second.value(key).toList();
                QCOMPARE(cards.size(),expected.size());
                for(int i=0;i<cards.size();++i)QCOMPARE(cards[i].toMap()["code"],expected[i].toMap()["code"]);
            }
            session.leave();
        }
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
        QCOMPARE(initial["ownHand"].toList().size(),expectedHand);QCOMPARE(initial["opponentHand"].toList().size(),0);
        QCOMPARE(initial["ownDeck"].toList().size(),mainCount-expectedHand);QCOMPARE(initial["opponentDeck"].toList().size(),40);
        if(handCount)for(int i=0;i<handCount;++i)QCOMPARE(initial["ownHand"].toList()[i].toMap()["code"].toUInt(),opening[i].toUInt());
        QTemporaryDir temp;const auto start=QUrl::fromLocalFile(temp.filePath("start.yrp")),advanced=QUrl::fromLocalFile(temp.filePath("advanced.yrp"));
        QVERIFY(service->savePracticeReplay(start));
        QFile file(start.toLocalFile());QVERIFY(file.open(QIODevice::ReadOnly));wire::Reader r(file.readAll());
        QCOMPARE(r.take(6),QByteArray("SYPR1\n"));QCOMPARE(r.u32(),0u);
        QCOMPARE(r.u32(),0x31707279u);r.skip(4);QCOMPARE(r.u32(),16u);r.skip(20+80);QCOMPARE(r.u32(),8000u);QCOMPARE(r.u32(),quint32(expectedHand));
        file.close();
        // 专用文件的内层牌表仍由原版读取器独立核验。原版不理解外层的空手规则。
        QFile payload(temp.filePath("payload.yrp"));
        QVERIFY(file.open(QIODevice::ReadOnly));QVERIFY(payload.open(QIODevice::WriteOnly));
        const auto yrp=file.readAll().mid(10);QCOMPARE(payload.write(yrp),yrp.size());payload.close();file.close();
        ygo::Replay legacy;QVERIFY(legacy.OpenReplay(payload.fileName().toStdWString().c_str()));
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
        const auto later=session.state().scene();QVERIFY(service->savePracticeReplay(advanced));
        QVERIFY(!replayEventCache(advanced.toLocalFile()).isEmpty());
        QVariantList codes;
        for(const auto& card:initial["ownHand"].toList())codes.append(card.toMap()["code"]);
        QCOMPARE(service->openingCodes(),codes);
        QVERIFY(service->canUndo());
        QVERIFY(service->retrySameDeal());QVERIFY(!service->retrySameDeal());
        QTRY_VERIFY_WITH_TIMEOUT(!service->busy() && !session.request().isEmpty(),15000);
        QCOMPARE(session.state().scene(),initial);QVERIFY(!service->canUndo());
        // 录像头和牌表逐字节相同，确保随机种子、未抽到的牌序也没有变化。
        const auto retry=QUrl::fromLocalFile(temp.filePath("retry.yrp"));
        QVERIFY(service->savePracticeReplay(retry));
        QFile second(retry.toLocalFile());QVERIFY(second.open(QIODevice::ReadOnly));
        QVERIFY(file.open(QIODevice::ReadOnly));QCOMPARE(second.readAll(),file.readAll());file.close();
        service->stopPractice();
        QVERIFY(service->openingCodes().isEmpty());QVERIFY(!service->retrySameDeal());
        for(const auto& pair:QList<QPair<QUrl,QVariantMap>>{{start,initial},{advanced,later}}){
            QVERIFY(service->openReplay(pair.first));QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
            QVERIFY2(session.replayMode(),qPrintable(service->error()));
            session.seekReplay(1);
            const auto openingScene=client.scene();
            for(const QString side:{"own","opponent"}) {
                auto stack=openingScene[side+"Deck"].toList();
                const auto hand=initial[side+"Hand"].toList();
                const auto rest=initial[side+"Deck"].toList();
                QCOMPARE(stack.size(),hand.size()+rest.size());
                for(const auto& card:hand)QCOMPARE(stack.takeLast().toMap()["code"].toUInt(),card.toMap()["code"].toUInt());
                for(int i=0;i<rest.size();++i)QCOMPARE(stack[i].toMap()["code"].toUInt(),rest[i].toMap()["code"].toUInt());
            }
            session.seekReplay(session.replayLength());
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
        QVERIFY(service->restartCurrentPractice());QTRY_VERIFY(!service->busy());
        QTRY_VERIFY(!session.request().isEmpty());
        QCOMPARE(session.state().scene()["ownHand"].toList(),initial["ownHand"].toList());
        QVERIFY(!service->canUndo());
        QTRY_VERIFY(!session.request().isEmpty());const auto request=session.request();
        QVERIFY(session.answer(request["serial"].toInt(),{0}));
        QCOMPARE(session.request()["message"].toInt(),18);
        QVERIFY(session.request()["cancelable"].toBool());
        QVERIFY(!service->canUndo());
        QVERIFY(session.answer(session.request()["serial"].toInt(),{0}));
        QTRY_VERIFY(!service->busy() && !session.request().isEmpty());
        QTRY_COMPARE(session.state().scene()["ownMonsters"].toList().first().toMap()["code"].toUInt(),14558127u);
        QVERIFY(service->canUndo());QVERIFY(service->undoPractice());QTRY_VERIFY(!service->busy());
        QCOMPARE(session.state().scene(),initial);
        QVERIFY(service->startCustomPractice(deck.data(),{14558127}));QTRY_VERIFY(!service->busy());
        QCOMPARE(session.state().scene()["ownHand"].toList().size(),1);QCOMPARE(session.state().scene()["ownDeck"].toList().size(),39);
        QVERIFY(service->startPractice(deck.data()));QTRY_VERIFY(!service->busy());
        QCOMPARE(session.state().scene()["ownHand"].toList().size(),5);QVERIFY(!service->canUndo());
        QVERIFY(service->restartCurrentPractice());QTRY_VERIFY(!service->busy());
        QTRY_COMPARE(session.state().scene()["ownHand"].toList().size(),5);
        QVERIFY(!service->canUndo());
        service->stopPractice();
        QVERIFY(!service->restartCurrentPractice());
    }
    void practiceAutoFinishDoesNotCreateUndoStep() {
        for(bool more:{false,true}) {
            DuelSession session;
            QSignalSpy sent(&session,&DuelSession::practiceResponse);
            QByteArray cache("YQPR1\n");
            auto frame=[&](const QByteArray& bytes){cache+=wire::integer(int(bytes.size()))+bytes;};
            frame(QByteArray::fromHex("040005401f0000401f000028000f0028000100"));
            auto selection=QByteArray::fromHex("1a0001000102");
            selection+=QByteArray::fromHex(more?"010000000000040100":"00");
            selection+=QByteArray::fromHex("010000000000040000");
            frame(selection);
            QVERIFY(session.loadPractice(cache,true));
            QCOMPARE(sent.size(),0);
            QVERIFY(session.request()["finishable"].toBool());
            session.cancelRequest(session.request()["serial"].toInt());
            QCOMPARE(sent.size(),1);
            QCOMPARE(sent.first().at(0).toByteArray(),wire::integer(-1));
            QCOMPARE(sent.first().at(1).toBool(),more);
        }
    }
    void practiceSynchroDraft() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        ClientController client;
        QVERIFY(client.loadData(QUrl::fromLocalFile(root)));
        auto* service=qobject_cast<EngineService*>(client.engine());
        auto& session=client.duelSession();
        DeckList deck;
        for(int i=0;i<38;++i)deck.zones[0].append(89631139);
        deck.zones[0]+={65367484,87979586};deck.zones[1]={44508094};
        QVERIFY(service->startCustomPractice(deck.data(),{65367484,87979586}));
        // 光子斩击者特召，通常召唤曼陀罗天使号手，二者同调星尘龙。
        const QList<int> commands{65367484,87979586,44508094};
        int action=0;
        bool drafted=false;
        for(int i=0;i<20;++i) {
            QTRY_VERIFY_WITH_TIMEOUT(!service->busy() && !session.request().isEmpty(),10000);
            const auto r=session.request();
            const int msg=r["message"].toInt(),serial=r["serial"].toInt();
            const auto options=r["options"].toList();
            if(msg==11 && action==3)break;
            if(msg==15) {
                QCOMPARE(action,3);
                QVERIFY2(r["enginePreview"].toBool(),"练习应使用独立引擎试选，而非客户端等级估算");
                const auto groups=r["synchroPlans"].toList();
                QVERIFY2(groups.size()==1,qPrintable(QJsonDocument::fromVariant(r).toJson()));
                const auto group=groups.first().toList();
                QCOMPARE(group.size(),2);
                QCOMPARE(session.state().card(group[0].toInt())["code"].toInt(),87979586);
                QCOMPARE(session.state().card(group[1].toInt())["code"].toInt(),65367484);
                QVERIFY(session.answerSynchro(serial,group));
                drafted=true;
                continue;
            }
            QVERIFY2(msg==11 || msg==18 || msg==19 || msg==16,qPrintable(QJsonDocument::fromVariant(r).toJson()));
            int pick=-1;
            for(const auto& opt:options) {
                const auto item=opt.toMap();
                if(msg==11 && (item["code"].toInt()!=commands.at(action)
                    || item["action"]!=(action==1?QStringLiteral("通常召唤"):QStringLiteral("特殊召唤"))))continue;
                if(msg==16 && !item["decline"].toBool())continue;
                pick=item["index"].toInt();break;
            }
            QVERIFY2(pick>=0,qPrintable(QJsonDocument::fromVariant(r).toJson()));
            if(msg==11)++action;
            QVERIFY(session.answer(serial,{pick}));
        }
        QVERIFY(drafted);
        QCOMPARE(session.request()["message"].toInt(),11);
        QCOMPARE(session.state().scene()["ownGrave"].toList().size(),2);
        QCOMPARE(session.state().scene()["ownExtra"].toList().size(),0);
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
        QCOMPARE(session.request()["message"].toInt(),18);
        QVERIFY(session.request()["cancelable"].toBool());
        QVERIFY(!service->busy());QVERIFY(!service->hasPracticeUndo());
        session.cancelRequest(session.request()["serial"].toInt());
        QCOMPARE(session.request()["message"].toInt(),11);
        QCOMPARE(session.state().scene(),initial);QVERIFY(!service->hasPracticeUndo());
        QVERIFY(choose(QStringLiteral("通常召唤")));
        QVERIFY(session.answer(session.request()["serial"].toInt(),{2}));
        QTRY_VERIFY(service->busy());
        QVERIFY(service->hasPracticeReplay());QVERIFY(!service->canSavePractice());
        QVERIFY(service->hasPracticeUndo());QVERIFY(!service->canUndo());
        QTRY_VERIFY_WITH_TIMEOUT(!service->busy() && !session.request().isEmpty(),15000);QVERIFY2(service->error().isEmpty(),qPrintable(service->error()));
        QTRY_VERIFY(service->canUndo());
        bool droppedPractice=false;
        const auto undoObserver=connect(&session,&DuelSession::changed,this,[&]{if(!session.practiceMode() || !session.active())droppedPractice=true;});
        QVERIFY(service->undoPractice());QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        disconnect(undoObserver);
        QVERIFY2(!droppedPractice,"撤销只能更新练习场面，不能先退出练习触发首页和按钮重建");
        QVERIFY2(service->error().isEmpty(),qPrintable(service->error()));QCOMPARE(session.state().scene(),initial);QVERIFY(!service->canUndo());
        service->stopPractice();QVERIFY(!session.active());
    }
    void practiceDeclaredRestriction() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");
        if(root.isEmpty())QSKIP("需要本地引擎资源");
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root)));
        auto* service=qobject_cast<EngineService*>(client.engine());auto& session=client.duelSession();
        if(session.restrictionLookup(64964750).isEmpty())QSKIP("测试卡库没有禁发令");
        DeckList deck;for(int i=0;i<40;++i)deck.zones[0].append(64964750);
        QVERIFY(service->startPractice(deck.data()));
        bool announced=false;
        for(int step=0;step<12;++step) {
            QTRY_VERIFY_WITH_TIMEOUT(!service->busy() && !session.request().isEmpty(),15000);
            if(!session.info()["ownEffects"].toList().isEmpty())break;
            const auto request=session.request();
            const int serial=request["serial"].toInt();
            if(request["mode"]=="declareCard") {
                QVERIFY(session.declareCard(serial,89631139));announced=true;
            } else {
                const auto options=request["options"].toList();int selected=0;
                for(int i=0;i<options.size();++i)if(options[i].toMap()["action"]==QStringLiteral("发动效果")){selected=i;break;}
                QVERIFY(session.answer(serial,{selected}));
            }
            QTest::qWait(25);
        }
        QVERIFY(announced);
        const auto own=session.info()["ownEffects"].toList(),other=session.info()["opponentEffects"].toList();
        QCOMPARE(own.size(),1);QCOMPARE(other.size(),1);
        QCOMPARE(own.first().toMap()["duration"].toString(),QStringLiteral("至本局结束"));
        QCOMPARE(other.first().toMap()["duration"].toString(),QStringLiteral("至本回合结束"));
        QVERIFY(own.first().toMap()["text"].toString().contains("青眼白龙"));
        QCOMPARE(own.first().toMap()["text"],other.first().toMap()["text"]);
        QVERIFY(!own.first().toMap()["inferred"].toBool());
    }
    void practiceRestrictions() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root)));
        auto* service=qobject_cast<EngineService*>(client.engine());auto& session=client.duelSession();
        const auto rules=session.restrictionLookup(44362883);
        QVERIFY(!rules.isEmpty());QVERIFY(rules.first().text.contains("融合怪兽"));
        QCOMPARE(rules.first().trigger,Restriction::Cost);
        auto token=session.restrictionLookup(20001443);
        QVERIFY(!token.isEmpty());QCOMPARE(token.first().expiry,Restriction::Field);
        QVERIFY(token.first().text.contains("同调怪兽"));
        QCOMPARE(token.first().tokenCode,20001444u);QCOMPARE(token.first().trigger,Restriction::Operation);
        auto moon=session.restrictionLookup(47605577);
        if(!moon.isEmpty()) {
            QCOMPARE(moon.size(),2);QCOMPARE(moon.first().expiry,Restriction::Duel);
            QVERIFY(moon.last().text.contains("7 阶超量"));QCOMPARE(moon.last().count,2);
        }
        DeckList deck;for(int i=0;i<40;++i)deck.zones[0].append(98645731);
        QVERIFY(service->startPractice(deck.data()));
        QTRY_VERIFY_WITH_TIMEOUT(!service->busy() && !session.request().isEmpty(),15000);
        QVERIFY(session.state().coreRestrictions.has_value());
        auto rows=[&]{return session.info()["ownEffects"].toList();};
        QVERIFY(rows().isEmpty());
        for(int step=0;step<8 && rows().isEmpty();++step) {
            const auto request=session.request();const auto options=request["options"].toList();int selected=0;
            for(int i=0;i<options.size();++i)if(options[i].toMap()["action"]==QStringLiteral("发动效果")){selected=i;break;}
            QVERIFY(session.answer(request["serial"].toInt(),{selected}));
            QTest::qWait(20);QTRY_VERIFY_WITH_TIMEOUT(!service->busy() && !session.request().isEmpty(),15000);
        }
        QCOMPARE(rows().size(),1);
        const auto row=rows().first().toMap();
        QVERIFY(!row["inferred"].toBool());QCOMPARE(row["text"].toString(),QStringLiteral("不能特殊召唤"));
        QCOMPARE(row["duration"].toString(),QStringLiteral("至本回合结束"));
        QVERIFY(session.state().playerHints[0].isEmpty());
        int n=0;
        while(service->canUndo() && n++<10) {
            QVERIFY(service->undoPractice());QTest::qWait(20);
            QTRY_VERIFY_WITH_TIMEOUT(!service->busy() && !session.request().isEmpty(),15000);
        }
        QVERIFY(rows().isEmpty());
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
        const auto draws=[](const DuelSession& s) {
            QList<quint32> result;
            for(const auto& item:s.duelHistory())if(item.toMap()["kind"]=="draw")result.append(item.toMap()["source"].toUInt());
            return result;
        };
        QCOMPARE(draws(session),QList<quint32>{55144522u});
        QTemporaryDir temp;
        const auto replay=QUrl::fromLocalFile(temp.filePath("draw.yrp"));
        QVERIFY(service->savePracticeReplay(replay));
        int undo=0;
        while(service->canUndo() && undo++<15) {QVERIFY(service->undoPractice());QTest::qWait(20);QTRY_VERIFY_WITH_TIMEOUT(!service->busy() && !session.request().isEmpty(),15000);}
        QVERIFY(undo>0 && undo<15);QCOMPARE(session.state().scene(),initial);service->stopPractice();
        QVERIFY(draws(session).isEmpty());
        QVERIFY(service->openReplay(replay));
        QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QVERIFY(session.replayMode());
        session.seekReplay(session.replayLength());
        QCOMPARE(draws(session),QList<quint32>{55144522u});
        session.seekReplay(1);session.swapReplayView();
        while(session.replayPosition()<session.replayLength())session.stepReplay();
        QCOMPARE(draws(session),QList<quint32>{55144522u});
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
    void localTagRoom_data() {
        QTest::addColumn<int>("order");
        QTest::newRow("first")<<0;
        QTest::newRow("second")<<1;
    }
    void localTagRoom() {
        QFETCH(int,order);
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");
        if(root.isEmpty())QSKIP("需要本地卡库");
        QTcpServer portSource;
        QVERIFY(portSource.listen(QHostAddress::LocalHost,0));
        const auto port=portSource.serverPort();portSource.close();
        ClientController controller;
        QVERIFY(controller.loadData(QUrl::fromLocalFile(root)));
        auto* service=qobject_cast<EngineService*>(controller.engine());
        auto& host=controller.duelSession();
        QTemporaryDir autoLibrary;QVERIFY(autoLibrary.isValid());
        controller.setManagedUserRoot(autoLibrary.path());
        controller.setAutoSaveReplays(true);
        DuelSession mate,guest,partner,watch;
        DuelSession* seats[]={&host,&mate,&guest,&partner,&watch};
        QVariantMap settings{{"mode",2},{"noShuffle",true},{"noCheck",true},{"time",180}};
        if(order)settings["lp"]=12000;
        const int expectedLP=order?12000:16000;
        QVERIFY(service->hostRoom(port,"p0","tag","",settings));
        QTRY_VERIFY_WITH_TIMEOUT(host.joined() || !service->error().isEmpty(),15000);
        QVERIFY2(host.joined(),qPrintable(service->error()+host.error()));
        QTRY_VERIFY(host.players()[0].toMap()["self"].toBool());
        host.changeTagSeat(3);
        QTRY_VERIFY(host.players()[3].toMap()["self"].toBool());
        QCOMPARE(host.tagSeatTarget(),-1);
        host.changeTagSeat(0);
        QTRY_VERIFY(host.players()[0].toMap()["self"].toBool());
        for(int i=1;i<5;++i) {
            QVERIFY(seats[i]->join("127.0.0.1",port,QString("p%1").arg(i),"",i==4));
            QTRY_VERIFY(seats[i]->joined());
            QTRY_COMPARE(seats[i]->observer(),i==4);
        }
        QTRY_COMPARE(host.info()["watchers"].toInt(),1);
        const quint32 cards[]={89631139,53129443,46986414,14558127};
        for(int i=0;i<4;++i) {
            QCOMPARE(seats[i]->players().size(),4);
            QVERIFY(seats[i]->players()[i].toMap()["self"].toBool());
            DeckList deck;
            for(int j=0;j<40+i;++j)deck.zones[0].append(cards[i]);
            for(int j=0;j<i*5;++j)deck.zones[1].append(23995346);
            QVERIFY(seats[i]->submitDeckData(deck.data()));
            seats[i]->setReady(true);
            QTRY_VERIFY(seats[i]->ready());
        }
        QTRY_VERIFY(host.players().last().toMap()["ready"].toBool());
        host.startDuel();
        QSet<int> played;
        QElapsedTimer timer;timer.start();
        while(timer.elapsed()<15000 && played.size()<4) {
            for(int i=0;i<5;++i) {
                auto* s=seats[i];
                QVERIFY2(s->active(),qPrintable(s->error()+service->error()));
                const auto req=s->request();
                if(req.isEmpty())continue;
                QVERIFY(i!=4);
                const auto mode=req["mode"].toString();
                const auto options=req["options"].toList();
                int choice=0;
                if(mode=="rps")choice=i==0?1:0;
                else if(mode=="turnOrder")choice=order;
                else {
                    for(int k=0;k<options.size();++k) {
                        const auto text=options[k].toMap()["label"].toString();
                        if(text.startsWith(QStringLiteral("结束回合"))) {
                            QCOMPARE(s->activeSeat(0),i);
                            QCOMPARE(s->info()["ownName"].toString(),QString("p%1").arg(i));
                            QCOMPARE(s->state().ownDeckSize()+s->state().handSize(s->state().perspectivePlayer),40+i);
                            QCOMPARE(s->state().zoneSize(s->state().perspectivePlayer,64),i*5);
                            played.insert(i);choice=k;break;
                        }
                        if(text.startsWith(QStringLiteral("不连锁")))choice=k;
                    }
                }
                if(played.size()==4)break;
                QVariantList choices;
                for(int j=0;j<req["min"].toInt();++j)choices.append(j?j:choice);
                QVERIFY2(s->answer(req["serial"].toInt(),choices),qPrintable(req["title"].toString()));
            }
            QTest::qWait(10);
        }
        QCOMPARE(played.size(),4);
        for(auto* s:seats)QCOMPARE(s->info()["startLP"].toInt(),expectedLP);
        QTRY_VERIFY(watch.state().turn>=4);
        QCOMPARE(watch.state().scene()["ownHand"].toList().first().toMap()["code"].toUInt(),0u);
        QVERIFY(partner.sendChat("team"));
        QTRY_VERIFY(!guest.chatEntries().isEmpty());
        const auto entry=guest.chatEntries().last().toMap();
        QCOMPARE(entry["author"].toString(),QString("p3"));
        for(auto* s:seats) {
            QTRY_VERIFY(!s->chatEntries().isEmpty());
            const auto info=s->info();
            const auto names=info["tagNames"].toStringList();
            QCOMPARE(names.size(),4);
            QCOMPARE(names.at(info["ownSeat"].toInt()),info["ownName"].toString());
            QCOMPARE(names.at(info["opponentSeat"].toInt()),info["opponentName"].toString());
            QCOMPARE(s->chatEntries().last().toMap()["seat"].toInt(),3);
            QCOMPARE(names.at(3),QString("p3"));
        }
        QCOMPARE(entry["side"].toString(),QString("own"));
        QVERIFY(watch.sendChat(QStringLiteral("加油: 两队都很棒")));
        for(auto* s:seats) {
            QTRY_COMPARE(s->chatEntries().size(),2);
            const auto line=s->chatEntries().last().toMap();
            QCOMPARE(line["observerAccount"].toString(),QString("p4"));
            QCOMPARE(line["author"].toString(),QString("p4"));
            QCOMPARE(line["side"].toString(),QString("observer"));
            QCOMPARE(line["text"].toString(),QStringLiteral("加油: 两队都很棒"));
        }
        QVERIFY(host.surrender());
        QTRY_VERIFY(!mate.chatNotice().isEmpty());
        QVERIFY(mate.surrender());
        for(auto* s:seats)QTRY_VERIFY(s->state().winner>=0);
        QTemporaryDir temp;QVERIFY(temp.isValid());
        const auto file=QUrl::fromLocalFile(temp.filePath("tag.yrp"));
        QTRY_COMPARE(host.replays().size(),1);
        QTRY_COMPARE(watch.replays().size(),1);
        // 手动另存也会在托管录像库留一份副本，先单独核对自动保存。
        const auto automatic=QDir(autoLibrary.filePath("replay")).entryInfoList({"*.yrp"},QDir::Files);
        QCOMPARE(automatic.size(),1);
        const auto autoSetup=readReplaySetup(automatic.first().absoluteFilePath());
        QVERIFY(host.saveReplay(0,file));
        const auto spectator=QUrl::fromLocalFile(temp.filePath("watch.yrp"));
        QVERIFY(watch.saveReplay(0,spectator));
        for(auto* s:seats)s->leave();
        QTRY_VERIFY(!service->hosting());
        const auto setup=readReplaySetup(file.toLocalFile());
        QVERIFY(setup.tag);
        QCOMPARE(setup.lp,expectedLP);
        QCOMPARE(autoSetup.players(),setup.players());
        QCOMPARE(autoSetup.recordedWinner(),setup.recordedWinner());
        ygo::Replay legacy;QVERIFY(legacy.OpenReplay(file.toLocalFile().toStdWString().c_str()));
        QCOMPARE(legacy.decks.size(),size_t(4));
        legacy.SkipInfo();
        QByteArray decoded(setup.actions.size(),0);
        QVERIFY(legacy.ReadData(decoded.data(),decoded.size()));
        QCOMPARE(decoded,setup.actions);
        const int offset=setup.first=="p0"?0:2;
        QCOMPARE(offset,order*2);
        const int winner=offset?0:1;
        QCOMPARE(setup.recordedWinner(),winner);
        QCOMPARE(setup.room["mode"].toInt(),2);
        QCOMPARE(setup.chat.size(),2);
        QCOMPARE(autoSetup.chat,setup.chat);
        QCOMPARE(setup.chat[0].toArray()[4].toInt(),3^offset);
        QCOMPARE(setup.chat[1].toArray()[4].toInt(),7);
        QCOMPARE(setup.chat[1].toArray()[7].toString(),QString("p4"));
        const auto observed=readReplaySetup(spectator.toLocalFile());
        QVERIFY(observed.room["spectator"].toBool());
        QCOMPARE(observed.players(),setup.players());
        QCOMPARE(observed.recordedWinner(),winner);
        QCOMPARE(observed.chat.size(),2);
        QCOMPARE(observed.chat[0].toArray()[4].toInt(),3^offset);
        QCOMPARE(observed.chat[1].toArray()[7].toString(),QString("p4"));
        const auto fallback=replayEventCache(spectator.toLocalFile());
        QVERIFY(!fallback.isEmpty());
        QVERIFY(watch.loadReplay(fallback));
        watch.seekReplay(watch.replayLength());
        QCOMPARE(watch.state().winner,winner);
        QCOMPARE(watch.chatEntries().last().toMap()["observerAccount"].toString(),QString("p4"));
        QCOMPARE(watch.info()["startLP"].toInt(),expectedLP);
        QCOMPARE(watch.info()["ownName"].toString(),QString("p%1").arg(1^offset));
        watch.leave();
        ReplayIndex index(nullptr);CardCatalog catalog;
        index.scan(temp.path(),catalog);
        QTRY_VERIFY(!index.busy());
        index.filter("双打 p0 p1 p2 p3");
        QCOMPARE(index.rowCount(),2);
        const auto row=index.get(0);
        QCOMPARE(row["winner"].toInt(),winner);
        const QStringList keys={"first","second","firstPartner","secondPartner"};
        const int seatsByDeck[]={0,3,1,2};
        for(int i=0;i<4;++i) {
            const int seat=seatsByDeck[i]^offset;
            QCOMPARE(row[keys[i]].toMap()["name"].toString(),QString("p%1").arg(seat));
            QCOMPARE(index.deck(0,i).zones[0].size(),40+seat);
        }
        QVERIFY(service->openReplay(file));
        QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QVERIFY2(host.replayMode(),qPrintable(service->error()+host.error()));
        host.playReplay(false);
        QCOMPARE(host.replayTurnCount(),4);
        for(int turn:{1,2,3,4,2,4}) {
            host.seekReplayTurn(turn);
            for(int team:{0,1}) {
                const int seat=(team?(turn==2 || turn==3?2:3):(turn>=3?1:0))^offset;
                QCOMPARE(host.info()["ownName"].toString(),QString("p%1").arg(seat));
                QCOMPARE(host.info()["ownPartner"].toString(),QString("p%1").arg(seat^1));
                QCOMPARE(host.state().ownDeckSize()+host.state().handSize(team),40+seat);
                const auto hand=host.state().scene()["ownHand"].toList();
                QVERIFY(!hand.isEmpty());
                QCOMPARE(hand.first().toMap()["code"].toUInt(),cards[seat]);
                host.swapReplayView();
            }
        }
        host.seekReplay(host.replayLength()-1);
        QSignalSpy animations(&host,&DuelSession::animationRequested);
        host.stepReplay();
        QCOMPARE(host.state().winner,winner);
        QVERIFY(!animations.isEmpty());
        QCOMPARE(animations.last()[0].toMap()["winnerName"].toString(),winner?QStringLiteral("后攻队"):QStringLiteral("先攻队"));
        QCOMPARE(host.chatEntries().size(),2);
        QCOMPARE(host.chatEntries().first().toMap()["author"].toString(),QString("p3"));
        QCOMPARE(host.chatEntries().first().toMap()["self"].toBool(),winner==0);
        const auto watcher=host.chatEntries().last().toMap();
        QCOMPARE(watcher["observerAccount"].toString(),QString("p4"));
        QCOMPARE(watcher["text"].toString(),QStringLiteral("加油: 两队都很棒"));
        host.swapReplayView();
        QCOMPARE(host.chatEntries().first().toMap()["self"].toBool(),winner==1);
        QCOMPARE(host.chatEntries().last().toMap(),watcher);
        host.seekReplayTurn(3);
        QVERIFY(service->takeOverReplay());
        QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QVERIFY2(host.takeoverMode(),qPrintable(service->error()));
        QCOMPARE(host.info()["ownName"].toString(),QString("p%1").arg(2^offset));
        QVERIFY(service->swapTakeoverView());
        QCOMPARE(host.info()["ownName"].toString(),QString("p%1").arg(1^offset));
        const auto branch=QUrl::fromLocalFile(temp.filePath("branch.yrp"));
        QVERIFY(service->savePracticeReplay(branch));
        const auto saved=readReplaySetup(branch.toLocalFile());
        QCOMPARE(saved.players(),setup.players());
        for(int i=0;i<4;++i)for(int z:{0,1})QCOMPARE(saved.decks[i][z],setup.decks[i][z]);
        QCOMPARE(saved.recordedWinner(),-1);
        QVERIFY(service->returnToReplay());
        QCOMPARE(host.state().turn,3);
        QCOMPARE(host.replayPerspective(),1);
        host.leave();
        QVERIFY(service->openReplay(branch));
        QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QVERIFY2(host.replayMode(),qPrintable(service->error()+host.error()));
        host.seekReplay(host.replayLength());
        QCOMPARE(host.state().turn,3);
        QCOMPARE(host.state().winner,-1);
        QCOMPARE(host.info()["ownName"].toString(),QString("p%1").arg(1^offset));
    }
    void localMatchAndRecordedReplay() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("显式指定本地卡库后运行真实引擎联机测试");
        QTcpServer reservation;QVERIFY(reservation.listen(QHostAddress::LocalHost,0));const int port=reservation.serverPort();reservation.close();
        ClientController first,second;QVERIFY(first.loadData(QUrl::fromLocalFile(root)));QVERIFY(second.loadData(QUrl::fromLocalFile(root)));
        QTemporaryDir autoLibrary;QVERIFY(autoLibrary.isValid());
        second.setManagedUserRoot(autoLibrary.path());
        second.setAutoSaveReplays(true);
        auto& a=first.duelSession();auto& b=second.duelSession();auto* service=qobject_cast<EngineService*>(first.engine());
        QVERIFY(service->hostRoom(port,"first","test match","",{{"mode",1},{"noShuffle",true},{"time",0}}));
        QTRY_VERIFY_WITH_TIMEOUT(a.joined() || !service->error().isEmpty(),15000);QVERIFY2(a.joined(),qPrintable(service->error()+a.error()));
        QVERIFY(b.join("127.0.0.1",port,"second",""));QTRY_VERIFY(b.joined());
        QTRY_VERIFY(a.inLobby() && b.inLobby() && !b.observer());
        b.setObserver(true);
        QTRY_VERIFY(b.observer() && a.info()["watchers"].toInt()==1);
        QCOMPARE(b.info()["watchers"].toInt(),1);
        QVERIFY(b.players()[1].toMap()["name"].toString().isEmpty());
        const QString longChat=QString(246,'a')+QStringLiteral("🌟")+QString(7,'b');
        QVERIFY(b.sendChat(longChat));
        QTRY_COMPARE(a.chatEntries().size(),2);
        const auto firstPart=a.chatEntries()[0].toMap(),secondPart=a.chatEntries()[1].toMap();
        QCOMPARE(firstPart["observerAccount"].toString(),QString("second"));
        QCOMPARE(secondPart["observerAccount"].toString(),QString("second"));
        QCOMPARE(firstPart["text"].toString().size(),246);
        QCOMPARE(firstPart["text"].toString()+secondPart["text"].toString(),longChat);
        b.setObserver(false);
        QTRY_VERIFY(!b.observer() && b.players()[1].toMap()["self"].toBool());
        QTRY_COMPARE(a.info()["watchers"].toInt(),0);
        DeckList deck;
        {auto db=QSqlDatabase::addDatabase("QSQLITE","engine-test-deck");db.setDatabaseName(root+"/cards.cdb");db.setConnectOptions("QSQLITE_OPEN_READONLY");QVERIFY(db.open());
            QSqlQuery query(db);QVERIFY(query.exec("SELECT id FROM datas WHERE type=17 AND alias=0 AND (ot&3)=3 AND (level&255)<=4 AND atk>0 AND atk<2000 ORDER BY id LIMIT 14"));
            while(query.next())for(int n=0;n<3 && deck.zones[0].size()<40;++n)deck.zones[0].append(query.value(0).toUInt());}
        QSqlDatabase::removeDatabase("engine-test-deck");QCOMPARE(deck.zones[0].size(),40);deck.zones[2].append(14558127);
        QVERIFY(b.submitDeckData(deck.data()));b.setReady(true);
        QVERIFY(b.readyPending());QVERIFY(!b.submitDeckData(deck.data()));
        QTRY_VERIFY(b.ready() && !b.readyPending());
        b.setReady(false);QTRY_VERIFY(!b.ready() && !b.readyPending());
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
            const auto line=QStringLiteral("第%1局 &rage").arg(game);
            QVERIFY(a.sendChat(line));
            QTRY_VERIFY(!b.chatEntries().isEmpty() && b.chatEntries().last().toMap()["text"].toString()==line);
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
            const auto reply=QStringLiteral("收到%1").arg(game);
            QVERIFY(b.sendChat(reply));
            QTRY_VERIFY(!a.chatEntries().isEmpty() && a.chatEntries().last().toMap()["text"].toString()==reply);
            QVERIFY((game==2?b:a).surrender());
            QTRY_COMPARE(second.replayFiles().size(),game);
            QCOMPARE(b.unsavedReplayCount(),0);
            QTRY_COMPARE(a.unsavedReplayCount(),game);
            QSet<QString> saved;
            for(const auto& f:QDir(second.replayDirectory().toLocalFile()).entryInfoList({"*.yrp"},QDir::Files)) {
                const auto setup=readReplaySetup(f.absoluteFilePath());
                QCOMPARE(setup.chat.size(),2);
                const auto firstLine=setup.chat.first().toArray(),lastLine=setup.chat.last().toArray();
                QCOMPARE(firstLine[4].toInt(),int(setup.first!="first"));
                QCOMPARE(lastLine[4].toInt(),int(setup.first!="second"));
                saved.insert(firstLine[6].toString());
            }
            QCOMPARE(saved.size(),game);QVERIFY(saved.contains(line));
            if(game<3){QTRY_VERIFY(a.siding() && b.siding());QVERIFY(a.submitDeckData(deck.data()));QVERIFY(b.submitDeckData(deck.data()));}
            else {QTRY_VERIFY(!a.inDuel() && !b.inDuel());}
        }
        QTRY_COMPARE(a.replays().size(),3);QCOMPARE(a.info()["ownWins"].toInt(),1);QCOMPARE(a.info()["opponentWins"].toInt(),2);
        QTemporaryDir temp;const auto file=QUrl::fromLocalFile(temp.filePath("match.yrp"));QVERIFY(a.saveReplay(0,file));
        b.leave();a.leave();QTRY_VERIFY(!service->hosting());QTest::qWait(300);
        const auto withRoom=readReplaySetup(file.toLocalFile());
        QVERIFY(!replayEventCache(file.toLocalFile()).isEmpty());
        QCOMPARE(withRoom.origin,ReplayOrigin::Ordinary);
        QCOMPARE(withRoom.recordedWinner(),withRoom.first=="second"?0:1);
        QCOMPARE(withRoom.room["winReason"].toInt(-1),0);
        QFile full(file.toLocalFile());QVERIFY(full.open(QIODevice::ReadOnly));
        const auto clean=withoutReplayChat(full.readAll());full.close();
        QVERIFY(clean.endsWith("SIDGAME1"));
        QFile stripped(temp.filePath("stripped.bin"));QVERIFY(stripped.open(QIODevice::WriteOnly));
        QCOMPARE(stripped.write(clean),clean.size());stripped.close();
        const auto noChat=readReplaySetup(stripped.fileName());
        QCOMPARE(noChat.room,withRoom.room);QVERIFY(noChat.chat.isEmpty());
        QCOMPARE(noChat.actions,withRoom.actions);QCOMPARE(noChat.game.match,withRoom.game.match);
        QCOMPARE(withRoom.room["mode"].toInt(),1);QCOMPARE(withRoom.room["startLP"].toInt(),8000);
        QCOMPARE(withRoom.room["game"].toInt(),1);QVERIFY(withRoom.room.contains("started"));
        QVERIFY(!withRoom.room.contains("password"));QVERIFY(!withRoom.room.contains("address"));
        ygo::Replay reader;QVERIFY(reader.OpenReplay(file.toLocalFile().toStdWString().c_str()));
        reader.SkipInfo();
        QByteArray decoded(withRoom.actions.size(),0);
        QVERIFY(reader.ReadData(decoded.data(),decoded.size()));QCOMPARE(decoded,withRoom.actions);
        char extra=0;QVERIFY(!reader.ReadData(&extra,1));
        // 用本机房间写出的压缩 YRP2 核对列表，无需播放或猜测对战顺序。
        ReplayIndex index(nullptr);CardCatalog catalog;
        index.scan(temp.path(),catalog);
        QTRY_VERIFY(!index.busy());
        QCOMPARE(index.rowCount(),1);
        const auto record=index.get(0);
        QVERIFY(!record.value("started").toString().isEmpty());
        QCOMPARE(record.value("winner",-1).toInt(),withRoom.recordedWinner());
        const auto opener=record.value("first").toMap();
        QCOMPARE(opener["opening"].toList().size(),5);
        QCOMPARE(opener["mainCount"].toInt(),40);
        QVERIFY(service->openReplay(file));QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QVERIFY2(a.replayMode(),qPrintable(service->error()+a.error()));QVERIFY(service->canTakeOverReplay());
        a.seekReplay(a.replayLength()-1);
        QCOMPARE(a.state().winner,-1);
        a.stepReplay();
        QCOMPARE(a.state().winner,withRoom.recordedWinner());
        QCOMPARE(a.chatEntries().size(),2);
        QCOMPARE(a.chatEntries().last().toMap()["author"].toString(),QString("second"));
        QCOMPARE(a.chatEntries().last().toMap()["text"].toString(),QStringLiteral("收到1"));
        a.seekReplay(1);QVERIFY(a.chatEntries().isEmpty());
        a.seekReplayTurn(2);QCOMPARE(a.chatEntries().size(),1);
        QCOMPARE(a.chatEntries().first().toMap()["author"].toString(),QString("first"));
        a.seekReplay(a.replayLength());
        QCOMPARE(a.state().turn,expectedTurn);QCOMPARE(a.state().lp[0],expectedLp[0]);QCOMPARE(a.state().lp[1],expectedLp[1]);
        for(const auto& key:expectedScene.keys())QCOMPARE(a.state().scene()[key].toList().size(),expectedScene[key].toList().size());
        for(const auto& key:{"ownMonsters","opponentMonsters","ownGrave","opponentGrave"}) {
            const auto actual=a.state().scene()[key].toList(),expected=expectedScene[key].toList();
            for(int i=0;i<actual.size();++i){QCOMPARE(actual[i].toMap()["code"],expected[i].toMap()["code"]);QCOMPARE(actual[i].toMap()["attack"],expected[i].toMap()["attack"]);}
        }
        a.leave();
        service->setDataRoot(temp.path());
        QVERIFY(service->openReplay(file));QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QVERIFY(a.replayMode());QVERIFY(!service->canTakeOverReplay());
        a.seekReplay(a.replayLength());
        QCOMPARE(a.chatEntries().size(),2);QCOMPARE(a.state().turn,expectedTurn);
        QCOMPARE(a.state().lp[0],expectedLp[0]);QCOMPARE(a.state().lp[1],expectedLp[1]);
        a.leave();
    }
    void cardTypeScriptCompatibility() {
        // Run on core update PRs too, without a downloaded card pack or player replay.
        QTemporaryDir pack;
        QVERIFY(pack.isValid() && QDir(pack.path()).mkpath("script"));
        {
            auto db=QSqlDatabase::addDatabase("QSQLITE","card-type-fixture");
            db.setDatabaseName(pack.filePath("cards.cdb"));QVERIFY(db.open());
            QSqlQuery query(db);
            QVERIFY(query.exec("CREATE TABLE datas(id,ot,alias,setcode,type,atk,def,level,race,attribute,category)"));
            QVERIFY(query.exec("INSERT INTO datas VALUES(14558127,3,0,0,33,0,0,3,1,1,0),"
                               "(89631155,3,0,0,17,0,0,8,1,1,0),(23995346,3,0,0,81,0,0,12,1,1,0)"));
        }
        QSqlDatabase::removeDatabase("card-type-fixture");
        for(const auto name:{"utility.lua","procedure.lua"}) {
            QFile file(pack.filePath(QStringLiteral("script/")+name));
            QVERIFY(file.open(QIODevice::WriteOnly));file.write("\n");
        }
        QFile constants(pack.filePath("script/constant.lua"));
        QVERIFY(constants.open(QIODevice::WriteOnly));
        constants.write("TYPE_MONSTER=1 TYPE_SPELL=2 TYPE_FUSION=64 EFFECT_TYPE_SINGLE=1\n"
                        "EFFECT_FLAG_INITIAL=1 EFFECT_FLAG_SINGLE_RANGE=0x20000 EFFECT_CHANGE_TYPE=117\n"
                        "EFFECT_ADD_CARD_TYPE=377 EFFECT_REMOVE_CARD_TYPE=378 EFFECT_CHANGE_CARD_TYPE=379\n");
        constants.close();
        QFile script(pack.filePath("script/c14558127.lua"));
        QVERIFY(script.open(QIODevice::WriteOnly));
        // The previous copy has a controller by now, so its single effects are active.
        script.write(R"lua(
local previous
function c14558127.initial_effect(c)
    if previous then
        assert(previous:IsAllCardTypes(TYPE_MONSTER+TYPE_FUSION))
        assert(not previous:IsCardType(TYPE_SPELL))
    end
    previous=c
    assert(c:IsCardType(TYPE_MONSTER+TYPE_SPELL))
    assert(not c:IsAllCardTypes(TYPE_MONSTER+TYPE_SPELL))
    local function apply(code,value)
        local e=Effect.CreateEffect(c)
        e:SetType(EFFECT_TYPE_SINGLE)
        e:SetCode(code)
        e:SetValue(value)
        c:RegisterEffect(e)
    end
    apply(EFFECT_CHANGE_TYPE,TYPE_SPELL)
    apply(EFFECT_CHANGE_CARD_TYPE,TYPE_MONSTER)
    apply(EFFECT_ADD_CARD_TYPE,TYPE_FUSION)
    apply(EFFECT_REMOVE_CARD_TYPE,TYPE_MONSTER)
    apply(EFFECT_ADD_CARD_TYPE,function(e,tc)
        assert(tc:GetCardType()==TYPE_FUSION)
        return TYPE_MONSTER
    end)
end
)lua");
        script.close();
        DuelSession session;EngineService service(session);
        service.setDataRoot(pack.path());
        DeckList deck;for(int i=0;i<40;++i)deck.zones[0].append(14558127);
        QVERIFY(service.startPractice(deck.data()));
        QTRY_VERIFY_WITH_TIMEOUT(!service.busy(),15000);
        QVERIFY2(!session.request().isEmpty(),qPrintable(service.error()));
        const auto replay=QUrl::fromLocalFile(pack.filePath("compat.yrp"));
        QVERIFY(service.savePracticeReplay(replay));
        service.stopPractice();
        QSignalSpy failed(&service,&EngineService::replayFailed);
        QVERIFY(service.openReplay(replay));
        QTRY_VERIFY_WITH_TIMEOUT(!service.busy(),15000);
        QVERIFY2(session.replayMode(),failed.isEmpty()?"Replay failed":qPrintable(failed.first().first().toString()));
    }
    void replayRetriesWithIsolatedScripts() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");if(root.isEmpty())QSKIP("需要本地引擎资源");
        ClientController client;QVERIFY(client.loadData(QUrl::fromLocalFile(root)));
        auto* service=qobject_cast<EngineService*>(client.engine());auto& session=client.duelSession();
        DeckList deck;for(int i=0;i<40;++i)deck.zones[0].append(55144522);
        QVERIFY(service->startPractice(deck.data()));
        QTRY_VERIFY_WITH_TIMEOUT(!service->busy() && !session.request().isEmpty(),15000);
        QTemporaryDir temp;const auto replay=QUrl::fromLocalFile(temp.filePath("practice.yrp"));
        QVERIFY(service->savePracticeReplay(replay));service->stopPractice();
        QFile source(replay.toLocalFile());QVERIFY(source.open(QIODevice::ReadOnly));const auto original=source.readAll();source.close();
        const auto extra=temp.filePath("super-pre");
        QVERIFY(QDir().mkpath(extra+"/expansions/script"));
        QFile incompatible(extra+"/expansions/script/c55144522.lua");
        QVERIFY(incompatible.open(QIODevice::WriteOnly));incompatible.write("error('incompatible fixture')");incompatible.close();
        service->setDataRoot(root,extra);
        QSignalSpy engineErrors(service,&EngineService::engineFailed);
        QSignalSpy failed(service,&EngineService::replayFailed),loaded(service,&EngineService::replayAvailable);
        bool retried=false;
        connect(service,&EngineService::changed,this,[&]{if(service->busy() && service->status().contains(QStringLiteral("匹配")))retried=true;});
        QVERIFY(service->openReplay(replay));QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),15000);
        QVERIFY(retried);QCOMPARE(failed.size(),0);QCOMPARE(loaded.size(),1);
        QCOMPARE(engineErrors.size(),0);
        QVERIFY(session.replayMode());QVERIFY(service->canTakeOverReplay());session.leave();
        QVERIFY(source.open(QIODevice::ReadOnly));QCOMPARE(source.readAll(),original);
    }
    void replayMatchesStoredScriptAndReusesItForTakeover() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA");
        if(root.isEmpty() || !QFileInfo::exists(root+"/script/c55144522.lua"))QSKIP("需要本地引擎脚本");
        QTemporaryDir temp;
        DuelSession session;
        EngineService service(session);
        service.setDataRoot(root);
        DeckList deck;
        for(int i=0;i<40;++i)deck.zones[0].append(55144522);
        QVERIFY(service.startPractice(deck.data()));
        QTRY_VERIFY_WITH_TIMEOUT(!service.busy() && !session.request().isEmpty(),15000);
        const auto replay=QUrl::fromLocalFile(temp.filePath("history.yrp"));
        QVERIFY(service.savePracticeReplay(replay));service.stopPractice();
        const auto recorded=QUrl::fromLocalFile(temp.filePath("recorded.syrp"));
        QVERIFY(QFile::copy(replay.toLocalFile(),recorded.toLocalFile()));
        QVERIFY(!replayEventCache(recorded.toLocalFile()).isEmpty());
        // 固定为没有扩展事件的旧练习文件，只保留无加牌的 SYPR1 头与未压缩 YRP1 本体。
        QFile recording(replay.toLocalFile());
        QVERIFY(recording.open(QIODevice::ReadWrite));
        const auto header=recording.read(42);
        QCOMPARE(header.size(),42);
        QVERIFY(header.startsWith("SYPR1\n"));
        QCOMPARE(qFromLittleEndian<quint32>(header.constData()+6),0u);
        QCOMPARE(qFromLittleEndian<quint32>(header.constData()+18),16u);
        const auto end=42LL+qFromLittleEndian<quint32>(header.constData()+26);
        QVERIFY(recording.size()>=end);QVERIFY(recording.resize(end));
        QVERIFY(recording.seek(34));QCOMPARE(recording.write(QByteArray(8,0)),8);recording.close();
        QVERIFY(replayEventCache(replay.toLocalFile()).isEmpty());

        // 只改变超先行覆盖层。当前版和纯正式都无法执行，必须命中上次启用的脚本。
        auto write=[](const QString& path,const QByteArray& bytes) {
            QFile file(path);
            return QDir().mkpath(QFileInfo(path).path()) && file.open(QIODevice::WriteOnly) && file.write(bytes)==bytes.size();
        };
        auto sha=[](const QByteArray& data){return QCryptographicHash::hash(data,QCryptographicHash::Sha256).toHex();};
        auto id=[&](const QByteArray& data){return QString::fromLatin1(sha(data));};
        const QByteArray broken="error('incompatible script')";
        const QByteArray card="script/c55144522.lua";
        QFile file(root+"/"+card);QVERIFY(file.open(QIODevice::ReadOnly));
        const auto script=file.readAll();
        QByteArray formal=sha(broken)+"  "+card+"\n";
        for(const auto& name:{"cards.cdb","script/utility.lua","strings.conf","lflist.conf"}) {
            QFile source(root+"/"+name);QVERIFY(source.open(QIODevice::ReadOnly));
            formal+=sha(source.readAll())+"  "+name+"\n";
        }
        const auto base=temp.filePath("versions/"+id(formal));
        QVERIFY(write(base+"/manifest.sha256",formal));
        QVERIFY(write(base+"/"+card,broken));
        // 练习机器人额外卡组固定含青眼究极龙，恢复原局也要加载这张卡的脚本。
        for(const auto& name:{"cards.cdb","script/constant.lua","script/utility.lua","script/procedure.lua","script/c23995346.lua"})
            QVERIFY(QFile::copy(root+"/"+name,base+"/"+name));
        const auto before=sha(script)+"  expansions/"+card+"\n";
        const auto after=sha(broken)+"  expansions/"+card+"\n";
        const auto old=temp.filePath("super-pre/"+id(before)),extra=temp.filePath("super-pre/"+id(after));
        QVERIFY(write(old+"/manifest.sha256",before));
        QVERIFY(write(old+"/expansions/"+card,script));
        QVERIFY(write(extra+"/manifest.sha256",after));
        QVERIFY(write(extra+"/expansions/"+card,broken));
        const auto active=temp.filePath("active.json");
        QJsonObject state{{"snapshot",id(formal)},{"superPreSnapshot",id(before)}};
        QVERIFY(write(active,QJsonDocument(state).toJson()));
        const auto history=replayScripts::preserve(temp.path(),base,old,formal,after);
        QVERIFY(!history.isEmpty());
        state.insert("replayHistory",history);
        state.insert("superPreSnapshot",id(after));
        QVERIFY(write(active,QJsonDocument(state).toJson()));

        service.setDataRoot(base,extra);
        QSignalSpy failed(&service,&EngineService::replayFailed);
        QVERIFY(service.openReplay(replay));QTRY_VERIFY_WITH_TIMEOUT(!service.busy(),15000);
        QVERIFY2(failed.isEmpty(),failed.isEmpty()?"":qPrintable(failed.first().first().toString()));
        QVERIFY(session.replayMode());
        // 后续资源指针变化，不应破坏本次已选中的成功脚本。
        QVERIFY(write(active,"{}"));
        QVERIFY(service.takeOverReplay());QTRY_VERIFY_WITH_TIMEOUT(!service.busy(),15000);
        QVERIFY2(session.takeoverMode(),qPrintable(service.error()));
        QVERIFY(service.returnToReplay());session.leave();

        // 缓存失效后只报告一次失败，不使用上次成功的目录或旧播放缓存。
        QVERIFY(service.openReplay(replay));QTRY_VERIFY_WITH_TIMEOUT(!service.busy(),15000);
        QCOMPARE(failed.size(),1);QVERIFY(!session.replayMode());
        QSignalSpy engineErrors(&service,&EngineService::engineFailed),loaded(&service,&EngineService::replayAvailable);
        QVERIFY(service.openReplay(recorded));QTRY_VERIFY_WITH_TIMEOUT(!service.busy(),15000);
        QCOMPARE(failed.size(),1);QCOMPARE(engineErrors.size(),0);QCOMPARE(loaded.size(),1);
        QVERIFY(session.replayPlaying());QVERIFY(!service.canTakeOverReplay());
        session.seekReplay(session.replayLength());QCOMPARE(session.state().handSize(0),5);
    }
    void recordedReplayAfterEngineFailure() {
        QTemporaryDir dir;QVERIFY(dir.isValid());
        // 合成一次带聊天的两人对局。空目录没有卡库，不能用引擎重建。
        QByteArray base="yrp1";
        for(int x:{0x1362,16,7,0,0,0,0})wire::u32(base,x);
        base+=wire::utf16("A",20)+wire::utf16("B",20);
        for(int x:{8000,1,1,5<<16,2,100,101,0,2,200,201,0})wire::u32(base,x);
        ReplayEvents events;
        for(const auto* hex:{"040005401f0000401f00000200000002000000","5a000165000000","5a010100000000",
                            "2800","290400","5b00e8030000","050101"})events.record(QByteArray::fromHex(hex));
        QJsonArray chat;
        chat.append(QJsonArray{1,1,91,1,0,150,"test"});
        const auto tagged=attachReplayEvents(attachReplayChat(base,chat),events);
        const auto path=dir.filePath("round.yrp");
        QFile recording(path);
        auto write=[&](const QByteArray& data) {
            QVERIFY(recording.open(QIODevice::WriteOnly));
            QCOMPARE(recording.write(data),data.size());recording.close();
        };
        write(tagged);
        QCOMPARE(readReplaySetup(path).chat.size(),1);
        const auto cache=replayEventCache(path);
        QVERIFY(!cache.isEmpty());
        DuelSession session;EngineService service(session);service.setDataRoot(dir.path());
        QSignalSpy failed(&service,&EngineService::replayFailed),errors(&service,&EngineService::engineFailed);
        QSignalSpy loaded(&service,&EngineService::replayAvailable);
        bool leakedError=false;
        connect(&service,&EngineService::changed,&service,[&]{
            if(session.replayMode() && !service.error().isEmpty())leakedError=true;
        });
        QFile output(service.replayCachePath()),marks(output.fileName()+".decisions");
        QVERIFY(output.open(QIODevice::WriteOnly));output.write("stale");output.close();
        QVERIFY(marks.open(QIODevice::WriteOnly));marks.write(R"([{"step":1,"response":0}])");marks.close();
        QVERIFY(service.openReplay(QUrl::fromLocalFile(path)));QTRY_VERIFY_WITH_TIMEOUT(!service.busy(),15000);
        QCOMPARE(loaded.size(),1);QCOMPARE(loaded.first().first().toUrl().toLocalFile(),path);
        QVERIFY(service.error().isEmpty());QVERIFY(failed.isEmpty());QVERIFY(errors.isEmpty());
        QVERIFY(session.replayPlaying());QVERIFY(!service.canTakeOverReplay());QVERIFY(!service.takeOverReplay());
        QVERIFY(!marks.exists());QVERIFY(output.open(QIODevice::ReadOnly));QCOMPARE(output.readAll(),cache);output.close();
        session.seekReplay(1);QVERIFY(session.chatEntries().isEmpty());
        session.seekReplay(session.replayLength());QCOMPARE(session.state().lp[0],7000);
        QCOMPARE(session.state().winner,1);QCOMPARE(session.chatEntries().size(),1);
        const auto line=session.chatEntries().first().toMap();
        QCOMPARE(line["text"].toString(),QString("test"));
        QVERIFY(line["self"].toBool());
        session.swapReplayView();QCOMPARE(session.replayPerspective(),1);
        QCOMPARE(session.chatEntries().first().toMap()["text"],line["text"]);
        QVERIFY(!session.chatEntries().first().toMap()["self"].toBool());
        QVERIFY(service.saveCleanReplay(QUrl::fromLocalFile(dir.path())));session.leave();
        const auto clean=dir.filePath(QStringLiteral("round（无聊天）.yrp"));
        QVERIFY(service.openReplay(QUrl::fromLocalFile(clean)));QTRY_VERIFY_WITH_TIMEOUT(!service.busy(),15000);
        QCOMPARE(loaded.size(),2);QVERIFY(session.replayMode());QVERIFY(!session.hasReplayChat());
        QVERIFY(!leakedError);
        QVERIFY(output.open(QIODevice::ReadOnly));QCOMPARE(output.readAll(),replayEventCache(clean));output.close();
        session.leave();
        auto broken=tagged;broken[12]^=1;
        for(const auto& invalid:{broken,base}) {
            write(invalid);QVERIFY(service.openReplay(QUrl::fromLocalFile(path)));
            QTRY_VERIFY_WITH_TIMEOUT(!service.busy(),15000);
            QVERIFY(!session.active());QVERIFY(!output.exists());QCOMPARE(loaded.size(),2);
        }
        QCOMPARE(failed.size(),2);QCOMPARE(errors.size(),2);
        write(tagged);
        QVERIFY(service.openReplay(QUrl::fromLocalFile(path)));
        service.cancel();
        QTest::qWait(100);
        QVERIFY(!session.active());QVERIFY(!service.busy());
        QCOMPARE(loaded.size(),2);QCOMPARE(failed.size(),2);QCOMPARE(errors.size(),2);
    }
    void managedReplayHistory() {
        const auto home=qEnvironmentVariable("SIDERA_TEST_REPLAY_HOME");
        const auto path=qEnvironmentVariable("YGO_ENGINE_TEST_REPLAY");
        if(home.isEmpty() || path.isEmpty())QSKIP("显式指定隔离资源副本及历史录像后验证");
        const auto base=activeResourceRoot(home),extra=activeSuperPreRoot(home),compat=replayScriptRoot(home);
        QVERIFY(!base.isEmpty());QVERIFY(!extra.isEmpty());QVERIFY(!compat.isEmpty());
        QTemporaryDir player;
        ClientController client;
        client.setManagedUserRoot(player.path());
        QVERIFY(client.loadResources(QUrl::fromLocalFile(base),extra,compat));
        auto* service=qobject_cast<EngineService*>(client.engine());
        auto& session=client.duelSession();
        const auto original=readReplaySetup(path);
        wire::Reader actions(original.actions);
        int responses=0;
        while(actions.left()){actions.skip(actions.u8());++responses;}
        QVERIFY(responses>0);
        QSignalSpy failed(service,&EngineService::replayFailed),loaded(service,&EngineService::replayAvailable);
        ResourceUpdate preparation(home);
        if(qEnvironmentVariableIsSet("SIDERA_TEST_LIVE_REPLAY_SCRIPTS")) {
            service->setReplayPreparation(&preparation);
            preparation.startReplayCompatibility();
        }
        QElapsedTimer timer;timer.start();
        const bool started=service->openReplay(QUrl::fromLocalFile(path));
        while(preparation.isRunning())QTest::qWait(20);
        QVERIFY(started);
        if(qEnvironmentVariableIsSet("SIDERA_TEST_LIVE_REPLAY_SCRIPTS"))QVERIFY2(preparation.succeeded,qPrintable(preparation.error));
        QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),65000);
        QCOMPARE(failed.size(),0);QCOMPARE(loaded.size(),1);QVERIFY(session.replayMode());
        session.seekReplay(session.replayLength());QVERIFY(session.request().isEmpty());
        QFile marks(service->replayCachePath()+".decisions");QVERIFY(marks.open(QIODevice::ReadOnly));
        const auto decisions=QJsonDocument::fromJson(marks.readAll()).array();
        QVERIFY(!decisions.isEmpty());
        QCOMPARE(decisions.last().toObject()["response"].toInt(),responses);
        qInfo()<<"matched in ms"<<timer.elapsed()<<"events"<<session.replayLength()<<"responses"<<responses;
        while(session.replayPosition()>1 && !service->canTakeOverReplay())session.seekReplay(session.replayPosition()-1);
        QVERIFY(service->canTakeOverReplay());
        const auto position=session.replayPosition();
        QVERIFY(service->takeOverReplay());QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),65000);
        QVERIFY2(session.takeoverMode(),qPrintable(service->error()));QVERIFY(!session.request().isEmpty());
        QVERIFY(service->returnToReplay());QCOMPARE(session.replayPosition(),position);
        QCOMPARE(readReplaySetup(path).actions,original.actions);
        qInfo()<<"takeover and return at"<<position;
    }
    void realReplayReconstruction() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA"),file=qEnvironmentVariable("YGO_ENGINE_TEST_REPLAY");
        if(root.isEmpty() || file.isEmpty())QSKIP("显式指定原版录像后运行兼容性测试");
        ClientController client;
        QVERIFY(client.loadResources(QUrl::fromLocalFile(root),qEnvironmentVariable("YGO_TEST_SUPER_PRE"),qEnvironmentVariable("YGO_TEST_REPLAY_SCRIPTS")));
        auto* service=qobject_cast<EngineService*>(client.engine());
        QVERIFY(service->openReplay(QUrl::fromLocalFile(file)));QTRY_VERIFY_WITH_TIMEOUT(!service->busy(),65000);
        auto& session=client.duelSession();QVERIFY2(session.replayMode(),qPrintable(service->error()+session.error()));
        session.seekReplay(session.replayLength());QVERIFY(session.replayLength()>10);QVERIFY(session.request().isEmpty());
        qInfo()<<"replay events"<<session.replayLength()<<"turn"<<session.state().turn<<"LP"<<session.state().lp[0]<<session.state().lp[1];
    }
#ifdef Q_OS_WIN
    void replayVideoAnimationAfterIdle() {
        video::FrameClock clock;
        QVariantAnimation animation;
        animation.setStartValue(0.);
        animation.setEndValue(1.);
        const auto tick=[&](int ms){clock.tick(ms);video::processFrameEvents();};
        // 两次攻击后显示胜负。中间没有其他动效也要保留每段的中间帧。
        for(int base:{0,2000,4000}) {
            const int duration=base==4000?1000:160;
            animation.setDuration(duration);
            tick(base);
            animation.start();
            video::processFrameEvents();
            for(int ms=40;ms<2000;ms+=40) {
                tick(base+ms);
                if(ms==80)QVERIFY(qAbs(animation.currentTime()-ms)<=1);
            }
            QCOMPARE(animation.state(),QAbstractAnimation::Stopped);
        }
    }
    void replayVideoQualityBudget() {
        // 短选段按自己的时长保留细节，即使它来自很长的对局。
        const auto qp=[](int ms){return video::maxQuantizer(video::bitrateForDuration(ms));};
        QVERIFY(qp(3300)>0 && qp(3300)<qp(15200));
        QVERIFY(qp(15200)<qp(21000) && qp(21000)<qp(30000));
        QCOMPARE(qp(65000),0);
        struct Sample {int seconds,width,fps;};
        for(const auto [seconds,width,fps]:{Sample{3,1920,60},{15,1920,60},{33,1920,60},
                                           {65,1920,60},{115,1920,30},{150,1280,30},{300,1280,30},{400,960,30}}) {
            const auto rate=video::bitrateForDuration(seconds*1000);
            QCOMPARE(video::frameSize(rate),QSize(width,width*9/16));
            QCOMPARE(video::frameRate(rate),fps);
            QVERIFY((rate+96000)*qint64(seconds)/8<video::limit);
        }
    }
    void replayChatRoundTrip() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA"),file=qEnvironmentVariable("YGO_ENGINE_TEST_REPLAY");
        if(root.isEmpty() || file.isEmpty())QSKIP("需要指定测试录像与本地资源");
        QTemporaryDir temp;
        QFile source(file);QVERIFY(source.open(QIODevice::ReadOnly));
        const auto original=source.readAll();
        const QJsonArray chat{QJsonArray{0,0,4,1,0,30,"hello"},QJsonArray{0,0,4,1,1,55,"&rage"},
            QJsonArray{0,0,4,1,7,60,"hello","watcher"},QJsonArray{0,0,4,1,7,70,"hey",""}};
        const auto withChat=attachReplayChat(original,chat);
        QVERIFY(withChat.endsWith("SIDCHAT1"));
        QCOMPARE(attachReplayChat(original,{}),original);
        QCOMPARE(attachReplayChat(withoutReplayChat(withChat),chat),withChat);
        const auto path=temp.filePath("with.yrp");
        QFile output(path);QVERIFY(output.open(QIODevice::WriteOnly));output.write(withChat);output.close();
        QCOMPARE(readReplaySetup(path).actions,readReplaySetup(file).actions);
        QCOMPARE(readReplaySetup(path).chat,chat);
        ygo::Replay legacy;QVERIFY(legacy.OpenReplay(path.toStdWString().c_str()));
        legacy.SkipInfo();
        const auto actions=readReplaySetup(file).actions;
        QByteArray decoded(actions.size(),0);
        QVERIFY(legacy.ReadData(decoded.data(),decoded.size()));
        QCOMPARE(decoded,actions);char extra=0;QVERIFY(!legacy.ReadData(&extra,1));
        ClientController client;
        QVERIFY(client.loadResources(QUrl::fromLocalFile(root),qEnvironmentVariable("YGO_TEST_SUPER_PRE"),qEnvironmentVariable("YGO_TEST_REPLAY_SCRIPTS")));
        auto* engine=qobject_cast<EngineService*>(client.engine());
        QVERIFY(engine->openReplay(QUrl::fromLocalFile(path)));
        QTRY_VERIFY_WITH_TIMEOUT(!engine->busy(),65000);
        auto& s=client.duelSession();QVERIFY(s.hasReplayChat());
        QCOMPARE(s.chatEntries().size(),4);
        QCOMPARE(s.chatEntries()[2].toMap()["observerAccount"].toString(),QString("watcher"));
        QCOMPARE(s.chatEntries()[3].toMap()["author"].toString(),QStringLiteral("观战者"));
        ReplayVideo video(client,temp.path(),QCoreApplication::applicationDirPath()+"/SideraYGO.exe");
        const auto image=QStringLiteral("data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=");
        QStringList faces;
        for(int i=0;i<s.seatCount();++i)faces.append(image);
        // 即使四个座位都在等，也不能漏掉排在后面的观战者。
        video.start(1,1,1.5,true,{},{},true);
        const auto batch=video.pendingPortraits();
        QVERIFY(!batch.isEmpty() && batch.size()<=4);
        if(!batch.contains("watcher")) {
            QCOMPARE(batch.size(),4);
            video.providePortrait(2,batch[2],image);
            QCOMPARE(video.pendingPortraits()[2],QString("watcher"));
        }
        video.cancel();
        QVERIFY(!video.busy());
        // 关闭聊天或选段外的发言都不应触发头像等待。
        video.start(2,2,1.5,true,faces,{},true);
        QVERIFY(video.pendingPortraits().isEmpty());
        video.cancel();
        QTRY_VERIFY_WITH_TIMEOUT(!video.busy(),10000);
        video.start(1,1,1.5,false,faces,{},true);
        QVERIFY(video.pendingPortraits().isEmpty());
        video.cancel();
        QTRY_VERIFY_WITH_TIMEOUT(!video.busy(),10000);
        video.start(1,1,1.5,true,faces,{{"unrelated",image}},true);
        QCOMPARE(video.pendingPortraits(),QStringList{"watcher"});
        video.providePortrait(0,"unrelated",image);
        QCOMPARE(video.pendingPortraits(),QStringList{"watcher"});
        video.providePortrait(0,"watcher",image);
        QVERIFY(video.pendingPortraits().isEmpty());
        QVERIFY(video.busy());
        QDir folder(temp.filePath("Sidera YGO"));
        const auto jobs=folder.entryList(QDir::Dirs|QDir::Hidden|QDir::NoDotAndDotDot);
        QCOMPARE(jobs.size(),1);
        QFile snapshots(folder.filePath(jobs.first()+"/observers.json"));
        QVERIFY(snapshots.open(QIODevice::ReadOnly));
        const auto images=QJsonDocument::fromJson(snapshots.readAll()).object();
        snapshots.close();
        QCOMPARE(images.size(),1);
        QCOMPARE(images["watcher"].toString(),image);
        QTRY_VERIFY_WITH_TIMEOUT(!video.busy(),60000);
        QVERIFY2(video.error().isEmpty(),qPrintable(video.error()));
        QVERIFY(engine->saveCleanReplay(QUrl::fromLocalFile(temp.path())));
        const auto clean=readReplaySetup(temp.filePath(QStringLiteral("with（无聊天）.yrp")));
        QVERIFY(clean.chat.isEmpty());QCOMPARE(clean.actions,readReplaySetup(file).actions);
        QVERIFY(output.open(QIODevice::WriteOnly));output.write(withChat.chopped(1));output.close();
        QVERIFY(readReplaySetup(path).chat.isEmpty());
        QCOMPARE(readReplaySetup(path).actions,clean.actions);
    }
    void exportReplayVideo() {
        const auto root=qEnvironmentVariable("YGO_ENGINE_TEST_DATA"),file=qEnvironmentVariable("YGO_ENGINE_TEST_REPLAY");
        if(root.isEmpty() || file.isEmpty())QSKIP("需要指定测试录像与本地资源");
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        ClientController client;
        QVERIFY(client.loadResources(QUrl::fromLocalFile(root),qEnvironmentVariable("YGO_TEST_SUPER_PRE"),qEnvironmentVariable("YGO_TEST_REPLAY_SCRIPTS")));
        auto* engine=qobject_cast<EngineService*>(client.engine());
        QVERIFY(engine->openReplay(QUrl::fromLocalFile(file)));
        QTRY_VERIFY_WITH_TIMEOUT(!engine->busy(),65000);
        auto& s=client.duelSession();
        QVERIFY(s.replayMode());
        s.seekReplay(4);
        s.swapReplayView();
        ReplayVideo video(client,temp.path(),QCoreApplication::applicationDirPath()+"/SideraYGO.exe");
        video.start(1,s.replayLength(),1.5,false,{},{},true);
        QVERIFY(video.busy());
        const auto info=s.info();
        const auto expected=s.tagDuel()?info["tagNames"].toStringList()
            :QStringList{info["ownName"].toString(),info["opponentName"].toString()};
        auto names=expected;
        names.removeIf([](const QString& name){return name.trimmed().isEmpty();});
        names.removeDuplicates();
        QCOMPARE(video.pendingPortraits(),names);
        video.cancel();
        QTRY_VERIFY_WITH_TIMEOUT(!video.busy(),10000);
        QVERIFY(video.pendingPortraits().isEmpty());
        video.start(1,s.replayLength(),1.5);
        QVERIFY(video.busy());
        video.cancel();
        QTRY_VERIFY_WITH_TIMEOUT(!video.busy(),10000);
        QVERIFY(video.error().isEmpty() && video.result().isEmpty());
        QVERIFY(video.savedPath().isEmpty());
        QVERIFY(!video.revealVideo());
        QDir folder(temp.filePath("Sidera YGO"));
        QVERIFY(folder.entryList(QDir::AllEntries|QDir::Hidden|QDir::NoDotAndDotDot).isEmpty());
        const auto original=folder.filePath(QFileInfo(file).completeBaseName().left(90)+" (2-4).mp4");
        QFile existing(original);
        QVERIFY(existing.open(QIODevice::WriteOnly));
        existing.write("original");existing.close();
        // 另一方没有头像时仍保留原来的位置，退出回放也不影响本次导出。
        QStringList portraits{QString(),QStringLiteral("data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")};
        if(s.tagDuel())portraits.append(QStringList{portraits.last(),QString()});
        auto partial=portraits;
        const auto delayed=partial[1];
        if(!expected[1].trimmed().isEmpty())partial[1].clear();
        QStringList missing;
        for(int i=0;i<expected.size();++i) {
            if(!partial[i].isEmpty() || expected[i].trimmed().isEmpty())continue;
            if(!missing.contains(expected[i]))missing.append(expected[i]);
            if(expected[i]==expected[1])portraits[i]=delayed;
        }
        video.start(2,4,1.5,false,partial,{},true);
        QVERIFY(video.busy());
        QCOMPARE(video.pendingPortraits(),missing);
        s.swapReplayView();
        s.leave();
        const auto pending=video.pendingPortraits();
        for(int i=0;i<pending.size();++i) {
            QVERIFY(video.busy());
            video.providePortrait(i,pending[i],pending[i]==expected[1]?delayed:QString());
        }
        QVERIFY(video.pendingPortraits().isEmpty());
        const auto jobs=folder.entryList(QDir::Dirs|QDir::Hidden|QDir::NoDotAndDotDot);
        QCOMPARE(jobs.size(),1);
        QFile snapshot(folder.filePath(jobs.first()+"/portraits.json"));
        QVERIFY(snapshot.open(QIODevice::ReadOnly));
        QCOMPARE(QJsonDocument::fromJson(snapshot.readAll()).array(),QJsonArray::fromStringList(portraits));
        snapshot.close();
        QTRY_VERIFY_WITH_TIMEOUT(!video.busy(),60000);
        QVERIFY2(video.error().isEmpty(),qPrintable(video.error()));
        QVERIFY(video.progress()>0);
        QVERIFY(existing.open(QIODevice::ReadOnly));
        QCOMPARE(existing.readAll(),QByteArray("original"));
        QFile output(video.result().toLocalFile());
        QCOMPARE(video.savedPath(),QDir::toNativeSeparators(
            folder.filePath(QFileInfo(original).completeBaseName()+" (2).mp4")));
        QVERIFY(output.open(QIODevice::ReadOnly));
        QVERIFY(output.size()>1024 && output.size()<=30000000);
        const auto bytes=output.readAll();
        QCOMPARE(bytes.mid(4,4),QByteArray("ftyp"));
        QVERIFY(bytes.contains("avc1") && bytes.contains("mp4a") && bytes.contains("moov"));
        // 读取视频轨的 AVC 样本描述，检查实际写入的短片分辨率。
        const auto stsd=bytes.indexOf("stsd");
        QVERIFY(stsd>=0);
        const auto avc=bytes.indexOf("avc1",stsd);
        QVERIFY(avc>=0);
        QCOMPARE(bytes.mid(avc+28,4),QByteArray::fromHex("07800438")); // 1920 × 1080
        // 从视频轨时间单位和第一个样本间隔确认成片帧率。
        const auto mdhd=bytes.lastIndexOf("mdhd",avc),stts=bytes.indexOf("stts",avc);
        QVERIFY(mdhd>=0 && mdhd+28<bytes.size() && stts>=0 && stts+20<=bytes.size());
        const auto scale=qFromBigEndian<quint32>(bytes.constData()+mdhd+(bytes.at(mdhd+4)==1?24:16));
        const auto delta=qFromBigEndian<quint32>(bytes.constData()+stts+16);
        QVERIFY(delta>0);
        QCOMPARE(qRound(double(scale)/delta),60);
    }
#endif
};
QTEST_GUILESS_MAIN(EngineTest)
#include "engine_test.moc"
