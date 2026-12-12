#include "duel_session.h"
#include "client_controller.h"
#include <QtTest>
#include <QTcpServer>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QFile>
#include <tuple>

using namespace sidera;
namespace {
QByteArray start(int player=0) {
    QByteArray b; wire::u8(b,4);wire::u8(b,player);wire::u8(b,5);
    wire::u32(b,8000);wire::u32(b,8000);
    for(int p=0;p<2;++p){wire::u16(b,40);wire::u16(b,15);}
    return b;
}
QByteArray draw(int p,quint32 code) {QByteArray b;wire::u8(b,90);wire::u8(b,p);wire::u8(b,1);wire::u32(b,code);return b;}
QByteArray shuffleHand(int player,int count) {
    QByteArray b;wire::u8(b,33);wire::u8(b,player);wire::u8(b,count);b.append(count*4,'\0');return b;
}
QByteArray confirmHand(int player,int slot,quint32 code) {
    QByteArray b=QByteArray::fromHex("1f000101");wire::u32(b,code);
    wire::u8(b,player);wire::u8(b,2);wire::u8(b,slot);return b;
}
QByteArray move(int p,int l,int s,int np,int nl,int ns,int pos,quint32 code) {
    QByteArray b;wire::u8(b,50);wire::u32(b,code);
    for(int v:{p,l,s,0,np,nl,ns,pos})wire::u8(b,v);wire::u32(b,0);return b;
}
QByteArray room(int type) {return wire::packet(0x12,QByteArray(20,'\0'))+wire::packet(0x13,QByteArray(1,char(type)));}
QByteArray replayCache(const QList<QByteArray>& frames) {
    const QByteArray metadata="{\"players\":[\"first\",\"second\"]}";
    QByteArray cache="YGEC1\n";wire::u32(cache,metadata.size());cache+=metadata;
    for(const auto& frame:frames){wire::u32(cache,frame.size());cache+=frame;}return cache;
}
}
class NetworkTest:public QObject {
    Q_OBJECT
private slots:
    void replayTurnNavigation() {
        const auto first=QByteArray::fromHex("2800"),second=QByteArray::fromHex("2801");
        const auto refresh=QByteArray::fromHex("060004"),endPhase=QByteArray::fromHex("290002");
        DuelSession s;
        QVERIFY(s.loadReplay(replayCache({start(),refresh,first,draw(0,89631139),endPhase,second,refresh,draw(1,89631139),first})));
        QCOMPARE(s.replayTurnCount(),3);
        s.setReplaySpeed(4);s.swapReplayView();
        QSignalSpy sounds(&s,&DuelSession::soundRequested);
        s.seekReplayTurn(2);
        QCOMPARE(s.replayPosition(),5);QCOMPARE(s.state().turn,2);QCOMPARE(s.state().phase,0);
        QCOMPARE(s.state().scene()["opponentHand"].toList().size(),1);
        QVERIFY(s.replayPlaying());QCOMPARE(s.replaySpeed(),4.0);
        QCOMPARE(sounds.size(),1);QCOMPARE(sounds.takeFirst()[0].toString(),QStringLiteral("nextturn"));
        s.seekReplay(6);
        s.seekReplayTurn(1);
        QVERIFY(!s.replayPlaying());QCOMPARE(s.replayPosition(),2);QCOMPARE(s.state().turn,1);
        QVERIFY(s.state().scene()["opponentHand"].toList().isEmpty());
        s.seekReplayTurn(0);QCOMPARE(s.replayPosition(),2);
        s.seekReplayTurn(3);QCOMPARE(s.replayPosition(),7);
        s.seekReplayTurn(4);QCOMPARE(s.replayPosition(),7);QVERIFY(sounds.isEmpty());
        s.leave();QCOMPARE(s.replayTurnCount(),0);
        QVERIFY(s.loadReplay(replayCache({start()})));s.seekReplayTurn(1);QCOMPARE(s.replayPosition(),1);
    }
    void replayPerspectiveFollowsCurrentPlayer() {
        QByteArray hint=QByteArray::fromHex("a50006");wire::u32(hint,38723936);
        QByteArray chain(1,char(70));wire::u32(chain,100);chain+=QByteArray::fromHex("00080000000800");wire::u32(chain,0);wire::u8(chain,1);
        DuelSession s;
        QVERIFY(s.loadReplay(replayCache({start(),move(0,0,0,0,8,0,1,100),hint,chain})));
        s.seekReplay(4);
        const auto chainSide=[&]{return s.info()["chainLinks"].toList().first().toMap()["player"].toInt();};
        QCOMPARE(chainSide(),0);QVERIFY(s.info()["cannotCheckGrave"].toBool());
        s.swapReplayView();
        QCOMPARE(chainSide(),1);QVERIFY(!s.info()["cannotCheckGrave"].toBool());
        s.seekReplay(3);s.stepReplay();
        QCOMPARE(chainSide(),1);QVERIFY(!s.info()["cannotCheckGrave"].toBool());
        s.swapReplayView();
        QCOMPARE(chainSide(),0);QVERIFY(s.info()["cannotCheckGrave"].toBool());
    }
    void singleStepReplayStaysAtEnd() {
        DuelSession s;QVERIFY(s.loadReplay(replayCache({start()})));
        QCOMPARE(s.replayPosition(),1);QVERIFY(!s.replayPlaying());
        s.swapReplayView();QVERIFY(!s.replayPlaying());
    }
    void fastReplayScalesDrawsAndIdleGaps() {
        DuelSession s;s.setReplaySpeed(4);
        QVERIFY(s.loadReplay(replayCache({start(),draw(0,89631139),draw(0,89631139),draw(0,89631139)})));
        QList<int> durations;QList<qint64> times;QElapsedTimer clock;clock.start();
        connect(&s,&DuelSession::animationRequested,this,[&](const QVariantMap& event){
            if(event["kind"]=="move" && event["from"].toMap()["location"].toInt()==1){durations.append(event["duration"].toInt());times.append(clock.elapsed());}
        });
        QVERIFY(s.replayPlaying());QTRY_COMPARE(durations.size(),3);
        QCOMPARE(durations,QList<int>({30,30,30}));
        for(int i=1;i<times.size();++i){QVERIFY(times[i]-times[i-1]>=durations[i-1]-5);QVERIFY2(times[i]-times[i-1]<=durations[i-1]+45,"短动画结束后不能仍按固定 160 ms 留空等待");}
    }
    void replaySpeedScalesAllPresentations() {
        QByteArray hint=QByteArray::fromHex("020a00");wire::u32(hint,89631139);
        QByteArray draws=QByteArray::fromHex("5a0002");wire::u32(draws,89631139);wire::u32(draws,89631139);
        for(double speed:{0.5,1.0,2.0,4.0}) {
            DuelSession s;s.setReplaySpeed(speed);
            QSignalSpy animations(&s,&DuelSession::animationRequested);
            QVERIFY(s.loadReplay(replayCache({start(),hint,QByteArray::fromHex("290400"),draws,
                QByteArray::fromHex("5b00b0040000"),QByteArray::fromHex("5e00401f0000")})));
            s.playReplay(false);
            while(s.replayPosition()<s.replayLength())s.stepReplay();
            const QList<int> normal{500,500,500,120,120,383,167};
            QCOMPARE(animations.size(),normal.size());
            for(int i=0;i<normal.size();++i)
                QCOMPARE(animations[i][0].toMap()["duration"].toInt(),qRound(normal[i]/speed));
            QCOMPARE(animations[4][0].toMap()["delay"].toInt(),qRound(41/speed));
        }
    }
    void defaultAnimationsFollowLegacyQuickTiming() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start()));QTRY_VERIFY(s.state().started);
        QSignalSpy animations(&s,&DuelSession::animationRequested);
        QByteArray position;wire::u8(position,53);wire::u32(position,89631139);position+=QByteArray::fromHex("0004000104");
        QByteArray attack=QByteArray::fromHex("6e0004000401000000");
        peer->write(wire::packet(1,move(0,1,39,0,4,0,1,89631139))+wire::packet(1,position)+wire::packet(1,attack)+wire::packet(1,QByteArray::fromHex("2000")));
        QTRY_VERIFY(animations.size()>=4);
        QMap<QString,int> durations;for(const auto& args:animations){const auto event=args[0].toMap();durations[event["kind"].toString()]=event["duration"].toInt();}
        QCOMPARE(durations["move"],167);QCOMPARE(durations["position"],167);QCOMPARE(durations["attack"],200);
        QCOMPARE(durations["shuffle"],500); // 原版五组短洗牌动作仍完整播放。
    }
    void drawsStaySequentialAtDoubleSpeed() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start()));QTRY_VERIFY(s.state().started);s.setPresentationEnabled(true);
        QList<qint64> times;QList<int> players,durations,delays;QElapsedTimer clock;clock.start();
        connect(&s,&DuelSession::animationRequested,this,[&](const QVariantMap& event){
            const auto from=event["from"].toMap(),to=event["to"].toMap();
            if(event["kind"]=="move" && from["location"].toInt()==1 && to["location"].toInt()==2){times.append(clock.elapsed());players.append(from["player"].toInt());durations.append(event["duration"].toInt());delays.append(event["delay"].toInt());}
        });
        const auto opening=[](int player){QByteArray b;wire::u8(b,90);wire::u8(b,player);wire::u8(b,5);for(int i=0;i<5;++i)wire::u32(b,player?0:89631139);return b;};
        peer->write(wire::packet(1,opening(0))+wire::packet(1,opening(1))+wire::packet(1,QByteArray::fromHex("2800")));
        QTRY_COMPARE(times.size(),10);QCOMPARE(players[0],0);QCOMPARE(players[5],1);QVERIFY(times[5]-times[0]>=270);
        QCOMPARE(delays.mid(0,5),QList<int>({0,41,83,124,166}));QCOMPARE(delays.mid(5,5),delays.mid(0,5));
        for(int duration:durations)QCOMPARE(duration,120);
        QTest::qWait(100);QCOMPARE(s.state().turn,0); // 等双方抽牌结束，再进入回合提示。
        QTRY_COMPARE(s.state().turn,1);
        peer->write(wire::packet(1,draw(0,89631139))+wire::packet(1,draw(1,0)));
        QTRY_COMPARE(times.size(),12);QVERIFY(times[11]-times[10]>=110);
        QCOMPARE(durations[10],120);QCOMPARE(durations[11],120);
    }
    void centralCardPresentationKeepsReadableDisplayCycle() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;s.quickAnimation=true;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start()));QTRY_VERIFY(s.state().started);s.setPresentationEnabled(true);
        QSignalSpy animations(&s,&DuelSession::animationRequested);QList<qint64> times;QElapsedTimer clock;clock.start();
        connect(&s,&DuelSession::animationRequested,this,[&](const QVariantMap& event){if(event["kind"]=="showCard")times.append(clock.elapsed());});
        QByteArray hint;wire::u8(hint,2);wire::u8(hint,10);wire::u8(hint,0);wire::u32(hint,89631139);
        peer->write(wire::packet(1,hint)+wire::packet(1,hint));
        QTRY_COMPARE(animations.size(),1);QCOMPARE(animations[0][0].toMap()["duration"].toInt(),500);
        QTest::qWait(60);QCOMPARE(animations.size(),1);
        QTRY_COMPARE(animations.size(),2);QVERIFY(times[1]-times[0]>=490);
    }
    void replaySelectionSurvivesListRollover() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        const auto replay=[](int number){QByteArray bytes=QByteArray::fromHex("79727031");bytes.append(28,'\0');wire::u32(bytes,number);return bytes;};
        QByteArray packets=room(0);for(int i=0;i<100;++i)packets+=wire::packet(0x17,replay(i));
        peer->write(packets);QTRY_COMPARE(s.replays().size(),100);
        const auto selected=s.replays()[1].toMap(),oldest=s.replays()[0].toMap();
        peer->write(wire::packet(0x17,replay(100)));QTRY_COMPARE(s.messages().count(QStringLiteral("本局录像已收到，可在录像列表保存。")),101);
        QTemporaryDir dir;const auto file=QUrl::fromLocalFile(dir.filePath("selected.yrp"));
        QVERIFY(s.saveReplayById(selected["id"].toULongLong(),file));
        QFile saved(file.toLocalFile());QVERIFY(saved.open(QIODevice::ReadOnly));QCOMPARE(saved.readAll(),replay(1));
        saved.close();QVERIFY(!s.saveReplayById(oldest["id"].toULongLong(),file));
        QVERIFY(saved.open(QIODevice::ReadOnly));QCOMPARE(saved.readAll(),replay(1));
        QCOMPARE(s.unsavedReplayCount(),99);QVERIFY(s.replays()[0].toMap()["saved"].toBool());
    }
    void duelHistoryKeepsPublicActionsWithoutOpponentHandIdentity() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        s.cardName=[](quint32 code){return code==123?QStringLiteral("公开怪兽"):QStringLiteral("隐藏手牌");};
        s.description=[](quint32 id){return QMap<quint32,QString>{{1603,QStringLiteral("通常召唤 %ls")},{1612,QStringLiteral("对方抽卡 %d")},{1613,QStringLiteral("受到伤害 %d")}}.value(id);};
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        QByteArray summon;wire::u8(summon,60);wire::u32(summon,123);summon+=QByteArray::fromHex("00040001");
        QByteArray damage=QByteArray::fromHex("5b00");wire::u32(damage,500);
        peer->write(room(0)+wire::packet(1,start())+wire::packet(1,QByteArray::fromHex("2800"))
            +wire::packet(1,draw(1,999))+wire::packet(1,move(0,0,0,0,4,0,1,123))
            +wire::packet(1,summon)+wire::packet(1,damage));
        QTRY_VERIFY(s.messages().contains(QStringLiteral("受到伤害 500")));
        const auto history=s.messages();
        QVERIFY(history.contains(QStringLiteral("G1 · T1")));
        QVERIFY(history.contains(QStringLiteral("对方抽卡 1")));
        QVERIFY(history.contains(QStringLiteral("通常召唤 公开怪兽")));
        QVERIFY(!history.join('\n').contains(QStringLiteral("隐藏手牌")));
        QVERIFY(!history.join('\n').contains("999"));
    }
    void matchSideDeckingKeepsConnectionAndValidatesEntireDeck() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        QByteArray host(20,'\0');host[5]=1;peer->write(wire::packet(0x12,host)+wire::packet(0x13,QByteArray(1,'\0')));QTRY_VERIFY(s.joined());
        DeckList deck;deck.zones[0]={10,11};deck.zones[1]={20};deck.zones[2]={12,21};
        QVERIFY(s.submitDeckData(deck.data()));QSignalSpy sent(&s,&DuelSession::packetSent),side(&s,&DuelSession::sideStarted);
        peer->write(wire::packet(0x15)+wire::packet(1,start()));QTRY_COMPARE(s.info()["gameNumber"].toInt(),1);
        peer->write(wire::packet(1,draw(0,10))+wire::packet(1,QByteArray::fromHex("050001")));QTRY_COMPARE(s.info()["ownWins"].toInt(),1);
        const auto completed=s.state().scene();
        peer->write(wire::packet(7));QTRY_VERIFY(s.siding());QCOMPARE(side.size(),1);QVERIFY(s.active());QVERIFY(!s.inDuel());QCOMPARE(s.state().scene(),completed);
        auto invalid=deck;invalid.zones[0][0]=99;QVERIFY(!s.submitDeckData(invalid.data()));QCOMPARE(sent.size(),0);
        auto swapped=deck;std::swap(swapped.zones[0][0],swapped.zones[2][0]);
        QVERIFY(s.submitDeckData(swapped.data()));QVERIFY(s.sideSubmitted());QVERIFY(!s.submitDeckData(deck.data()));
        QByteArray expected;wire::u32(expected,3);wire::u32(expected,2);for(const auto& z:swapped.zones)for(auto code:z)wire::u32(expected,code);
        QCOMPARE(sent.last()[0].toInt(),2);QCOMPARE(sent.last()[1].toByteArray(),expected);
        peer->write(wire::packet(2,QByteArray::fromHex("0300000000000000")));QTRY_VERIFY(!s.sideSubmitted());QVERIFY(s.siding());QVERIFY(s.submitDeckData(swapped.data()));
        peer->write(wire::packet(0x15)+wire::packet(1,start(1)));QTRY_COMPARE(s.info()["gameNumber"].toInt(),2);
        QVERIFY(!s.siding());QCOMPARE(s.deck().data(),swapped.data());QCOMPARE(s.state().scene()["ownHand"].toList().size(),0);
        peer->write(wire::packet(1,QByteArray::fromHex("050001")));QTRY_COMPARE(s.info()["opponentWins"].toInt(),1);
        peer->write(wire::packet(7));QTRY_VERIFY(s.siding());QVERIFY(s.submitDeckData(deck.data()));
        peer->write(wire::packet(0x15)+wire::packet(1,start())+wire::packet(1,QByteArray::fromHex("050001")));QTRY_COMPARE(s.info()["ownWins"].toInt(),2);
        QCOMPARE(s.info()["gameNumber"].toInt(),3);QVERIFY(s.active());
    }
    void createRoomUsesOriginalHostPacketAndHostOnlyKick() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;QSignalSpy sent(&s,&DuelSession::packetSent);
        QVERIFY(s.createRoom("127.0.0.1",server.serverPort(),"tester","test room","test-pass",{{"mode",1},{"lp",12000},{"time",240}}));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();QByteArray incoming;
        QTRY_VERIFY_WITH_TIMEOUT((incoming+=peer->readAll()).size()>=150,3000);
        QByteArray create;while(incoming.size()>=2){const auto size=qFromLittleEndian<quint16>(incoming.constData());if(incoming.size()<size+2)break;if(quint8(incoming[2])==0x11)create=incoming.mid(3,size-1);incoming.remove(0,size+2);}
        QCOMPARE(create.size(),100);QCOMPARE(quint8(create[4]),4);QCOMPARE(quint8(create[5]),1);QCOMPARE(quint8(create[6]),5);
        QCOMPARE(qFromLittleEndian<quint32>(create.constData()+12),12000u);QCOMPARE(qFromLittleEndian<quint16>(create.constData()+18),240);
        QCOMPARE(wire::text(create.mid(20,40)),QString("test room"));QCOMPARE(wire::text(create.mid(60,40)),QString("test-pass"));
        for(const auto& event:sent)QVERIFY(event[0].toInt()!=0x11);
        auto player=wire::utf16("guest",20);player.append(char(1));peer->write(room(0x10)+wire::packet(0x20,player));QTRY_VERIFY(s.host());
        sent.clear();s.kickPlayer(0);QCOMPARE(sent.size(),0);s.kickPlayer(1);QCOMPARE(sent.size(),1);QCOMPARE(sent[0][0].toInt(),0x24);QCOMPARE(sent[0][1].toByteArray(),QByteArray(1,char(1)));
    }
    void replaySavePreservesRawBytesAcrossLeave() {
        QTemporaryDir library;QVERIFY(library.isValid());
        ClientController client;client.setManagedUserRoot(library.path());
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));auto& s=client.duelSession();
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        QByteArray replay=QByteArray::fromHex("79727031");replay.append(28,'\0');replay+=QByteArray::fromHex("01020304");
        peer->write(room(0)+wire::packet(0x17,replay));QTRY_COMPARE(s.replays().size(),1);
        QCOMPARE(s.unsavedReplayCount(),1);QVERIFY(!s.replays()[0].toMap()["saved"].toBool());
        QTemporaryDir failedDir;QVERIFY(!s.saveReplay(0,QUrl::fromLocalFile(failedDir.filePath("missing/test.yrp"))));QCOMPARE(s.unsavedReplayCount(),1);
        peer->write(wire::packet(0x17,QByteArray("invalid")));QTRY_VERIFY(s.messages().join("").contains(QStringLiteral("不完整")));QVERIFY(s.active());
        s.leave();QTemporaryDir dir;auto path=dir.filePath("saved.yrp");QVERIFY(s.saveReplay(0,QUrl::fromLocalFile(path)));
        QFile file(path);QVERIFY(file.open(QIODevice::ReadOnly));QCOMPARE(file.readAll(),replay);
        QCOMPARE(client.replayFiles().size(),1);
        QFile copy(library.filePath("replay/saved.yrp"));QVERIFY(copy.open(QIODevice::ReadOnly));QCOMPARE(copy.readAll(),replay);
        QCOMPARE(s.unsavedReplayCount(),0);QVERIFY(s.replays()[0].toMap()["saved"].toBool());
    }
    void declarationCarriesConstraintsAndValidatesResponse() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        s.declarable=[](quint32 code,const QVariantList& ops){return code==89631139 && ops==QVariantList{1,0x40000102u};};
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        QByteArray prompt=QByteArray::fromHex("8e0002");wire::u32(prompt,1);wire::u32(prompt,0x40000102);
        peer->write(room(0)+wire::packet(1,start())+wire::packet(1,prompt));QTRY_COMPARE(s.request()["mode"].toString(),QString("declareCard"));
        const int serial=s.request()["serial"].toInt();QSignalSpy sent(&s,&DuelSession::packetSent);
        QVERIFY(!s.declareCard(serial,1));QVERIFY(!s.declareCard(serial+1,89631139));QVERIFY(!s.answer(serial,{}));QCOMPARE(sent.size(),0);
        QVERIFY(s.declareCard(serial,89631139));QCOMPARE(sent.size(),1);QCOMPARE(sent[0][1].toByteArray(),wire::integer(89631139));
        QVERIFY(!s.declareCard(serial,89631139));
        QByteArray missed=QByteArray::fromHex("78");wire::u32(missed,0);wire::u32(missed,89631139);
        peer->write(wire::packet(1,missed));QTRY_VERIFY(s.messages().join("").contains(QStringLiteral("错过发动时点")));
    }
    void countersValidateAllocationsAndSendOriginalWireFormat() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start()));QTRY_VERIFY(s.state().started);
        QByteArray prompt=QByteArray::fromHex("1600");wire::u16(prompt,0x10);wire::u16(prompt,3);wire::u8(prompt,2);
        for(int i=0;i<2;++i) {wire::u32(prompt,89631139);wire::u8(prompt,0);wire::u8(prompt,4);wire::u8(prompt,i);wire::u16(prompt,i?4:2);}
        peer->write(wire::packet(1,prompt));QTRY_COMPARE(s.request()["mode"].toString(),QString("counters"));
        const int serial=s.request()["serial"].toInt();QSignalSpy sent(&s,&DuelSession::packetSent);
        QVERIFY(!s.answer(serial,{}));QVERIFY(!s.answerCounters(serial,{3,0}));QVERIFY(!s.answerCounters(serial,{-1,4}));
        QVERIFY(!s.answerCounters(serial,{1,1}));QVERIFY(!s.answerCounters(serial+1,{1,2}));QCOMPARE(sent.size(),0);
        QVERIFY(s.answerCounters(serial,{1,2}));QCOMPARE(sent.size(),1);QCOMPARE(sent[0][1].toByteArray(),QByteArray::fromHex("01000200"));
        QVERIFY(!s.answerCounters(serial,{1,2}));
        peer->write(wire::packet(0x15));QTRY_VERIFY(s.inDuel());
        QVERIFY(s.surrender());QCOMPARE(sent.last()[0].toInt(),0x14);QVERIFY(s.active());
    }
    void selectedDeckCardKeepsIdentityDuringHiddenSetMove() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start()));QTRY_VERIFY(s.state().started);
        QByteArray prompt=QByteArray::fromHex("0f0000010101");wire::u32(prompt,48680970);prompt+=QByteArray::fromHex("00010a08");
        peer->write(wire::packet(1,prompt));QTRY_COMPARE(s.request()["message"].toInt(),15);
        QVERIFY(s.answer(s.request()["serial"].toInt(),{0}));
        QSignalSpy animations(&s,&DuelSession::animationRequested);
        peer->write(wire::packet(1,move(0,1,10,0,8,0,10,0)));
        QTRY_COMPARE(animations.size(),1);
        const auto card=animations[0][0].toMap()["card"].toMap();
        QCOMPARE(card["code"].toUInt(),48680970u);QVERIFY(card["known"].toBool());QVERIFY(card["faceDown"].toBool());
    }
    void placeHintDoesNotLeakIntoFollowingOption() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        s.description=[](quint32 id){return id==((29369059u<<4)|2)?QStringLiteral("特殊召唤"):QString();};
        s.cardName=[](quint32){return QStringLiteral("盖放卡片");};
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        QByteArray hint=QByteArray::fromHex("020300");wire::u32(hint,29369059);
        peer->write(room(0)+wire::packet(1,start())+wire::packet(1,hint)+wire::packet(1,QByteArray::fromHex("120001fffeffff")));
        QTRY_COMPARE(s.request()["message"].toInt(),18);
        QVERIFY(s.answer(s.request()["serial"].toInt(),{0}));
        QByteArray option=QByteArray::fromHex("0e0001");wire::u32(option,(29369059u<<4)|2);
        peer->write(wire::packet(1,option));QTRY_COMPARE(s.request()["message"].toInt(),14);
        QCOMPARE(s.request()["title"].toString(),QStringLiteral("选择效果或选项"));
        QCOMPARE(s.request()["options"].toList()[0].toMap()["label"].toString(),QStringLiteral("特殊召唤"));
    }
    void effectHighlightFollowsShuffledHandIdentity() {
        DuelState s;s.apply(start());s.apply(draw(0,100));s.apply(draw(0,200));
        const int source=s.instanceAt(0,2,0);
        QByteArray chain=QByteArray::fromHex("46");wire::u32(chain,100);
        chain+=QByteArray::fromHex("00020000000200");wire::u32(chain,0);wire::u8(chain,1);s.apply(chain);
        QByteArray shuffle=QByteArray::fromHex("210002");wire::u32(shuffle,200);wire::u32(shuffle,100);s.apply(shuffle);
        s.apply(QByteArray::fromHex("4801"));s.apply(draw(0,300));
        QCOMPARE(s.card(source)["code"].toUInt(),100u);
        QCOMPARE(s.instanceAt(0,2,1),source);
        QVERIFY(s.card(source)["effectActive"].toBool());
        QVERIFY(!s.card(s.instanceAt(0,2,0))["effectActive"].toBool());
        // 对手手牌洗切后无法确认身份时，不能把发动标记移交给原位置的新卡。
        shuffle=QByteArray::fromHex("210003");for(int i=0;i<3;++i)wire::u32(shuffle,0);s.apply(shuffle);
        s.apply(QByteArray::fromHex("4801"));
        for(const auto& value:s.scene()["ownHand"].toList())QVERIFY(!value.toMap()["effectActive"].toBool());
    }
    void missingOptionDescriptionsKeepResponseIndices() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        s.description=[](quint32){return QString();};
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start()));QTRY_VERIFY(s.state().started);
        QByteArray prompt=QByteArray::fromHex("0e0002");wire::u32(prompt,196259664);wire::u32(prompt,196259665);
        peer->write(wire::packet(1,prompt));QTRY_COMPARE(s.request()["message"].toInt(),14);
        const auto options=s.request()["options"].toList();
        QCOMPARE(options[0].toMap()["label"].toString(),QStringLiteral("选项 1（描述未收录）"));
        QCOMPARE(options[1].toMap()["label"].toString(),QStringLiteral("选项 2（描述未收录）"));
        QSignalSpy sent(&s,&DuelSession::packetSent);QVERIFY(s.answer(s.request()["serial"].toInt(),{1}));
        QCOMPARE(sent[0][1].toByteArray(),wire::integer(1));
    }
    void gameNumberAdvancesOnlyWhenNewDuelStarts() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start()));QTRY_COMPARE(s.info()["gameNumber"].toInt(),1);
        peer->write(wire::packet(1,QByteArray::fromHex("2800")));QTRY_COMPARE(s.info()["turn"].toInt(),1);
        QCOMPARE(s.info()["gameNumber"].toInt(),1);
        peer->write(wire::packet(1,start()));QTRY_COMPARE(s.info()["gameNumber"].toInt(),2);
        QCOMPARE(s.info()["turn"].toInt(),0);
    }
    void xyzMaterialsGatherOnFieldBeforeExtraDeckHostMoves() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start())+wire::packet(1,move(0,0,0,0,4,0,1,100))
            +wire::packet(1,move(0,0,0,0,4,1,1,200)));
        QTRY_VERIFY(s.state().instanceAt(0,4,1)>0);
        const int materialA=s.state().instanceAt(0,4,0),materialB=s.state().instanceAt(0,4,1);
        QSignalSpy animations(&s,&DuelSession::animationRequested);
        peer->write(wire::packet(1,move(0,4,0,0,192,0,0,100))+wire::packet(1,move(0,4,1,0,192,0,1,200)));
        QTRY_COMPARE(animations.size(),2);
        for(const auto& args:animations) {
            const auto e=args[0].toMap();QCOMPARE(e["kind"].toString(),QStringLiteral("overlayHold"));
            QCOMPARE(e["from"].toMap(),e["to"].toMap());QCOMPARE(e["duration"].toInt(),0);
        }
        animations.clear();peer->write(wire::packet(1,move(0,64,0,0,4,2,1,300)));
        QTRY_COMPARE(animations.size(),3);
        const auto host=animations[0][0].toMap();QVERIFY(host["delay"].toInt()>=167);
        for(int i=1;i<3;++i) {
            const auto e=animations[i][0].toMap();QCOMPARE(e["card"].toMap()["instance"].toInt(),i==1?materialA:materialB);
            QCOMPARE(e["from"].toMap()["location"].toInt(),4);
            QCOMPARE(e["to"].toMap()["location"].toInt(),132);QCOMPARE(e["to"].toMap()["sequence"].toInt(),2);
            QVERIFY(e["duration"].toInt()<=host["delay"].toInt());
        }
    }
    void selectionKeepsKnownGraveIdentityWhenPromptOmitsCode() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        s.cardName=[](quint32 code){return code==89631139?QStringLiteral("青眼白龙"):QString::number(code);};
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start())+wire::packet(1,move(1,0,0,1,16,0,1,89631139)));
        QTRY_COMPARE(s.state().scene()["opponentGrave"].toList().size(),1);
        QByteArray prompt=QByteArray::fromHex("0f0000010102");
        prompt+=QByteArray::fromHex("0000000001100000");
        prompt+=QByteArray::fromHex("0000000001010000");
        peer->write(wire::packet(1,prompt));QTRY_COMPARE(s.request()["message"].toInt(),15);
        const auto options=s.request()["options"].toList();
        QCOMPARE(options[0].toMap()["code"].toUInt(),89631139u);
        QCOMPARE(options[0].toMap()["label"].toString(),QStringLiteral("青眼白龙"));
        QCOMPARE(options[1].toMap()["code"].toUInt(),0u);
        QSignalSpy sent(&s,&DuelSession::packetSent);
        QVERIFY(s.answer(s.request()["serial"].toInt(),{0}));QCOMPARE(sent[0][1].toByteArray(),QByteArray::fromHex("0100"));
    }
    void knownOpponentSetSurvivesHiddenRefreshButNotShuffle() {
        DuelState state;state.apply(start());state.apply(draw(1,89631139));
        state.apply(move(1,2,0,1,8,1,8,0));
        const int id=state.instanceAt(1,8,1);
        QCOMPARE(state.card(id)["code"].toUInt(),89631139u);
        state.apply(QByteArray::fromHex("070108010800000000000000"));
        QCOMPARE(state.card(id)["code"].toUInt(),89631139u);
        state.apply(QByteArray::fromHex("2408010108010800000000"));
        QCOMPARE(state.card(id)["code"].toUInt(),0u);
        state.apply(QByteArray::fromHex("070108010800000000000000"));
        QCOMPARE(state.card(id)["code"].toUInt(),0u);
    }
    void defaultsToAvailableTiming() {
        DuelSession s;QCOMPARE(s.chainMode(),3);
        s.setChainMode(1);QCOMPARE(s.chainMode(),1);
    }
    void readableRpsDelaysTurnChoiceEvenInQuickMode() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        s.quickAnimation=true;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0));QTRY_VERIFY(s.joined());s.setPresentationEnabled(true);
        QSignalSpy animations(&s,&DuelSession::animationRequested);
        peer->write(wire::packet(5,QByteArray::fromHex("0103"))+wire::packet(4,{}));
        QTRY_COMPARE(animations.size(),1);
        QCOMPARE(animations[0][0].toMap()["duration"].toInt(),1000);
        QTest::qWait(400);QVERIFY(s.request().isEmpty());
        QTRY_COMPARE_WITH_TIMEOUT(s.request()["mode"].toString(),QStringLiteral("turnOrder"),1200);
    }
    void knownOwnSetDoesNotFlashUnknownBack() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start())+wire::packet(1,draw(0,89631139)));QTRY_COMPARE(s.state().scene()["ownHand"].toList().size(),1);
        QSignalSpy animations(&s,&DuelSession::animationRequested);
        peer->write(wire::packet(1,move(0,2,0,0,4,1,8,0)));
        QTRY_COMPARE(animations.size(),1);
        const auto card=animations[0][0].toMap()["card"].toMap();
        QCOMPARE(card["code"].toUInt(),89631139u);QVERIFY(card["faceDown"].toBool());
        peer->write(wire::packet(1,QByteArray::fromHex("360000000000040108"))+wire::packet(1,draw(0,100)));
        QTRY_COMPARE(s.state().scene()["ownHand"].toList().size(),1);
        QCOMPARE(s.state().card(card["instance"].toInt())["code"].toUInt(),89631139u);
        animations.clear();
        peer->write(wire::packet(1,move(1,0,0,1,8,0,8,0)));
        QTRY_COMPARE(animations.size(),1);QCOMPARE(animations[0][0].toMap()["card"].toMap()["code"].toUInt(),0u);
    }
    void xyzHostMoveAlsoAnimatesMaterials() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start())+wire::packet(1,move(0,0,0,0,4,1,1,100))
            +wire::packet(1,move(0,0,0,0,132,1,0,200)));
        QTRY_COMPARE(s.state().card(s.state().instanceAt(0,4,1))["overlayCount"].toInt(),1);
        const int material=s.state().instanceAt(0,132,1,0);
        QSignalSpy animations(&s,&DuelSession::animationRequested);
        peer->write(wire::packet(1,move(0,4,1,0,4,2,1,100)));
        QTRY_COMPARE(animations.size(),2);
        QCOMPARE(animations[1][0].toMap()["card"].toMap()["instance"].toInt(),material);
        QCOMPARE(animations[1][0].toMap()["to"].toMap()["sub"].toInt(),0);
    }
    void imageChoicesPreserveProtocol() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start()));QTRY_VERIFY(s.state().started);
        QSignalSpy sent(&s,&DuelSession::packetSent);
        for(int opcode:{3,1}) for(int i=0;i<3;++i) {
            peer->write(wire::packet(quint8(opcode),opcode==3?QByteArray():QByteArray::fromHex("8400")));
            QTRY_COMPARE(s.request()["mode"].toString(),QStringLiteral("rps"));
            sent.clear();QVERIFY(s.answer(s.request()["serial"].toInt(),{i}));QCOMPARE(sent.size(),1);
            QCOMPARE(sent[0][0].toInt(),opcode);
            QCOMPARE(sent[0][1].toByteArray(),opcode==3?QByteArray(1,char(i+1)):wire::integer(i+1));
        }
        for(int mask:{5,9,15,1,2,4,8}) {
            QByteArray prompt=QByteArray::fromHex("1300");wire::u32(prompt,89631139);wire::u8(prompt,mask);
            sent.clear();peer->write(wire::packet(1,prompt));
            if((mask&(mask-1))==0) {
                QTRY_COMPARE(sent.size(),1);QVERIFY(s.request().isEmpty());
                QCOMPARE(sent[0][1].toByteArray(),wire::integer(mask));
            } else {
                QTRY_COMPARE(s.request()["mode"].toString(),QStringLiteral("position"));
                const auto options=s.request()["options"].toList();int index=0;
                for(int bit:{1,2,4,8}) if(mask&bit) {
                    QCOMPARE(options[index].toMap()["position"].toInt(),bit);
                    QCOMPARE(options[index++].toMap()["code"].toUInt(),89631139u);
                }
                QCOMPARE(options.size(),index);
                QVERIFY(s.answer(s.request()["serial"].toInt(),{index-1}));
                QCOMPARE(sent.size(),1);QCOMPARE(sent[0][1].toByteArray(),wire::integer(options.last().toMap()["position"].toInt()));
            }
        }
    }
    void graveRestrictionAlsoBlocksHoverDetails() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));ClientController client;auto& s=client.duelSession();
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start())+wire::packet(1,move(0,0,0,0,16,0,1,100)));
        QTRY_COMPARE(s.state().scene()["ownGrave"].toList().size(),1);const int id=s.state().instanceAt(0,16,0);
        client.hoverCard(id);QCOMPARE(client.detail()["code"].toUInt(),100u);
        QByteArray hint=QByteArray::fromHex("a50006");wire::u32(hint,38723936);peer->write(wire::packet(1,hint));
        QTRY_VERIFY(s.info()["cannotCheckGrave"].toBool());QVERIFY(client.detail().isEmpty());
        client.hoverCard(id);QVERIFY(client.detail().isEmpty());client.activateCard(id);QVERIFY(client.detail().isEmpty());
    }
    void localNoticesBlockFollowingPromptWithoutSendingResponse() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start()));QTRY_VERIFY(s.state().started);
        QSignalSpy sent(&s,&DuelSession::packetSent);
        QByteArray hint=QByteArray::fromHex("020200");wire::u32(hint,123);
        peer->write(wire::packet(1,hint)+wire::packet(3,{}));QTRY_VERIFY(s.request()["localOnly"].toBool());
        const int serial=s.request()["serial"].toInt();QVERIFY(!s.answer(serial,{1}));QVERIFY(s.answer(serial,{0}));
        QTRY_COMPARE(s.request()["title"].toString(),QStringLiteral("选择猜拳"));
        QCOMPARE(sent.size(),0);
    }
    void revealCounterHintsAndGraveRestriction() {
        DuelState s;s.apply(start());s.apply(move(0,0,0,0,16,0,1,100));
        const int id=s.instanceAt(0,16,0);
        QByteArray hint=QByteArray::fromHex("a50006");wire::u32(hint,38723936);s.apply(hint);
        QVERIFY(s.card(id)["viewLocked"].toBool());QVERIFY(s.info()["cannotCheckGrave"].toBool());
        hint[2]=7;s.apply(hint);QVERIFY(!s.card(id)["viewLocked"].toBool());
        QByteArray turn=QByteArray::fromHex("a00010000001");wire::u32(turn,3);s.apply(turn);
        QCOMPARE(s.card(id)["hintValue"].toInt(),3);
        QByteArray query=QByteArray::fromHex("07001000");wire::u32(query,16);wire::u32(query,0x800000);wire::u32(query,2);wire::u32(query,0x82);s.apply(query);
        QCOMPARE(s.card(id)["linkMarkers"].toUInt(),0x82u);
    }
    void battleEventsDoNotMislabelAttackDisabled() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start())+wire::packet(1,QByteArray::fromHex("70")));
        QTRY_COMPARE(s.eventText(),QStringLiteral("攻击被无效"));
        peer->write(wire::packet(1,QByteArray::fromHex("71"))+wire::packet(1,QByteArray::fromHex("72")));
        QTest::qWait(30);QVERIFY(s.active());QCOMPARE(s.eventText(),QStringLiteral("攻击被无效"));
    }
    void presentationOrdersBoardButDoesNotDelayChat() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start()));QTRY_VERIFY(s.state().started);
        s.setPresentationEnabled(true);
        QByteArray chat;wire::u16(chat,8);chat+=wire::utf16("now",4);
        peer->write(wire::packet(1,draw(0,100))+wire::packet(1,move(0,2,0,0,16,0,1,100))+wire::packet(3,{})+wire::packet(0x19,chat));
        QTRY_COMPARE(s.chatMessages().size(),1);
        QCOMPARE(s.state().scene()["ownHand"].toList().size(),1);QVERIFY(s.request().isEmpty());
        QTRY_COMPARE(s.state().scene()["ownGrave"].toList().size(),1);
        QTRY_VERIFY(!s.request().isEmpty());QVERIFY(s.active());
        s.leave();QVERIFY(!s.active());
    }
    void legacyRelationsFollowInstancesAndClearAtEnd() {
        DuelState s;s.apply(start());s.apply(move(0,0,0,0,8,0,1,100));s.apply(move(1,0,0,1,4,1,1,200));
        const int source=s.instanceAt(0,8,0),target=s.instanceAt(1,4,1);
        s.apply(QByteArray::fromHex("5d0008000001040100"));
        QVERIFY(s.card(source)["equipRelated"].toList().contains(target));
        QVERIFY(s.card(target)["equipRelated"].toList().contains(source));
        QVERIFY(s.card(source)["targetSources"].toList().isEmpty());
        QCOMPARE(s.card(target)["targetSources"].toList(),QVariantList{source});
        s.apply(QByteArray::fromHex("600008000001040100"));
        QVERIFY(s.card(target)["targetRelated"].toList().contains(source));
        QCOMPARE(s.card(target)["targetSources"].toList(),QVariantList{source});
        s.apply(QByteArray::fromHex("600104010000080000"));
        QCOMPARE(s.card(source)["targetSources"].toList(),QVariantList{target});
        s.apply(QByteArray::fromHex("610104010000080000"));
        QVERIFY(s.card(source)["targetSources"].toList().isEmpty());
        s.apply(QByteArray::fromHex("610008000001040100"));
        QVERIFY(s.card(target)["targetRelated"].toList().isEmpty());
        QByteArray chain(1,char(70));wire::u32(chain,100);chain+=QByteArray::fromHex("00080000000800");wire::u32(chain,0);wire::u8(chain,1);s.apply(chain);
        s.apply(QByteArray::fromHex("4701"));s.apply(QByteArray::fromHex("530101040100"));
        QVERIFY(s.card(target)["chainRelated"].toList().contains(source));
        QCOMPARE(s.info()["chainLinks"].toList().size(),1);
        s.apply(move(0,8,0,0,16,0,1,100));
        QVERIFY(s.card(target)["equipRelated"].toList().isEmpty());
        QVERIFY(s.card(target)["chainRelated"].toList().contains(source));
        QCOMPARE(s.card(target)["targetSources"].toList(),QVariantList{source});
        s.apply(QByteArray::fromHex("4a"));QVERIFY(s.card(target)["chainRelated"].toList().isEmpty());
        QVERIFY(s.card(target)["targetSources"].toList().isEmpty());
    }
    void legacyStateMessagesContinueAndPreserveIdentity() {
        DuelState s;s.apply(start());
        s.apply(move(0,0,0,0,4,0,8,100));s.apply(move(0,0,0,0,4,1,8,200));
        const int a=s.instanceAt(0,4,0),b=s.instanceAt(0,4,1);
        // 洗切后只能保留服务器明确给出的对应关系，不能保留旧卡名。
        const auto shuffle=QByteArray::fromHex("24040200040000000401000004010000040000");
        try {s.apply(shuffle);} catch(const wire::Error& e) {QFAIL(e.what());}
        QCOMPARE(s.instanceAt(0,4,0),b);QCOMPARE(s.instanceAt(0,4,1),a);
        QCOMPARE(s.card(a)["code"].toUInt(),0u);
        const auto snapshot=s.scene();
        QVERIFY_EXCEPTION_THROWN(s.apply(shuffle.chopped(1)),wire::Error);QCOMPARE(s.scene(),snapshot);
        s.apply(QByteArray::fromHex("25"));QVERIFY(s.info()["deckReversed"].toBool());
        QByteArray top=QByteArray::fromHex("260000");wire::u32(top,0x80000064u);s.apply(top);
        QVERIFY(s.scene()["ownDeck"].toList().last().toMap()["faceDown"].toBool());
        s.apply(QByteArray::fromHex("25"));
        QVERIFY(!s.scene()["ownDeck"].toList().last().toMap()["faceDown"].toBool());
        s.apply(QByteArray::fromHex("3801000002"));
        QCOMPARE(s.info()["disabledField"].toUInt(),0x02000001u);
        QVERIFY(s.scene()["ownMonsters"].toList()[0].toMap()["zoneDisabled"].toBool());
        QVERIFY(s.scene()["opponentSpells"].toList()[1].toMap()["zoneDisabled"].toBool());
        s.apply(move(0,0,0,0,16,0,1,300));s.apply(move(0,0,0,0,16,1,1,400));
        QByteArray query=QByteArray::fromHex("07001001");wire::u32(query,12);wire::u32(query,8);wire::u32(query,0x40);s.apply(query);
        const int fusion=s.instanceAt(0,16,1),normal=s.instanceAt(0,16,0);
        s.apply(QByteArray::fromHex("2300"));
        QCOMPARE(s.scene()["ownGrave"].toList().size(),40);QCOMPARE(s.scene()["ownDeck"].toList().size(),1);
        QCOMPARE(s.instanceAt(0,1,0),normal);QCOMPARE(s.scene()["ownExtra"].toList().size(),16);
        QVERIFY(s.card(fusion)["faceDown"].toBool());QCOMPARE(s.card(fusion)["location"].toInt(),64);
    }
    void legacyBattleStatsAndExtraConfirmation() {
        DuelState s;s.apply(start());s.apply(move(0,0,0,0,4,0,1,100));s.apply(move(1,0,0,1,4,0,1,200));
        QByteArray battle(1,char(111));
        for(int p:{0,1}) {for(int v:{p,4,0,1})wire::u8(battle,v);wire::u32(battle,2100+p);wire::u32(battle,1200+p);wire::u8(battle,0);}
        s.apply(battle);QCOMPARE(s.card(s.instanceAt(0,4,0))["attack"].toInt(),2100);
        QCOMPARE(s.card(s.instanceAt(1,4,0))["defense"].toInt(),1201);
        s.apply(move(0,0,0,0,64,15,1,500));
        QByteArray confirm=QByteArray::fromHex("2a0001");wire::u32(confirm,600);confirm.append(QByteArray::fromHex("00400e"));s.apply(confirm);
        QCOMPARE(s.scene()["ownExtra"].toList()[14].toMap()["code"].toUInt(),600u);
        QCOMPARE(s.scene()["ownExtra"].toList()[15].toMap()["code"].toUInt(),500u);
    }
    void materialCompletionKeepsOptionalExtraMaterials() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0));QTRY_VERIFY(s.joined());
        struct Case {int target;QList<quint32> values;QVariantList selected;bool valid,complete;};
        const Case cases[]={
            {8,{4,4,3},{0},false,false},
            {8,{4,4,3},{0,1},true,true},
            {8,{8,4,4},{0},true,true},
            {8,{quint32(8<<16)|4,2,2},{0},true,false},
            {8,{quint32(8<<16)|4,2,2},{0,1,2},true,true}
        };
        for(const auto& c:cases) {
            QByteArray b=QByteArray::fromHex("170000");wire::u32(b,c.target);
            for(int v:{1,int(c.values.size()),0,int(c.values.size())})wire::u8(b,v);
            for(int i=0;i<c.values.size();++i) {wire::u32(b,89631139);for(int v:{0,4,i})wire::u8(b,v);wire::u32(b,c.values[i]);}
            const int previous=s.request()["serial"].toInt();peer->write(wire::packet(1,b));
            QTRY_VERIFY(s.request()["serial"].toInt()!=previous);
            const int serial=s.request()["serial"].toInt();
            QCOMPARE(s.sumSelectionValid(serial,c.selected),c.valid);
            QCOMPARE(s.materialSelectionComplete(serial,c.selected),c.complete);
            QVERIFY(!s.materialSelectionComplete(serial-1,c.selected));
        }
    }
    void effectHighlightFollowsChainAndMovedInstance() {
        DuelState s;s.apply(start());
        s.apply(move(0,0,0,0,4,0,1,89631139));s.apply(move(1,0,0,1,4,2,1,46986414));
        const int own=s.instanceAt(0,4,0), opponent=s.instanceAt(1,4,2);
        const auto chaining=[](int p,int sequence,int link,quint32 code) {
            QByteArray b(1,char(70));wire::u32(b,code);
            for(int v:{p,4,sequence,0,p,4,sequence})wire::u8(b,v);
            wire::u32(b,0);wire::u8(b,link);return b;
        };
        s.apply(chaining(0,0,1,89631139));
        QVERIFY(s.card(own)["effectActive"].toBool());QVERIFY(!s.card(own)["effectResolving"].toBool());
        s.apply(move(0,4,0,0,16,0,1,89631139));
        QCOMPARE(s.instanceAt(0,16,0),own);QVERIFY(s.card(own)["effectActive"].toBool());
        s.apply(chaining(1,2,2,46986414));
        QVERIFY(!s.card(own)["effectActive"].toBool());QVERIFY(s.card(opponent)["effectActive"].toBool());
        s.apply(QByteArray::fromHex("4802"));QVERIFY(s.card(opponent)["effectResolving"].toBool());
        s.apply(QByteArray::fromHex("4902"));QVERIFY(!s.card(opponent)["effectActive"].toBool());
        s.apply(QByteArray::fromHex("4801"));QVERIFY(s.card(own)["effectActive"].toBool());
        QVERIFY(s.scene()["ownGrave"].toList()[0].toMap()["effectActive"].toBool());
        s.apply(QByteArray::fromHex("4a"));QVERIFY(!s.card(own)["effectActive"].toBool());
        s.apply(chaining(1,2,1,46986414));s.apply(QByteArray::fromHex("4b01"));
        QVERIFY(!s.card(opponent)["effectActive"].toBool());
        s.apply(QByteArray::fromHex("4801"));QVERIFY(!s.card(opponent)["effectActive"].toBool());
        s.apply(QByteArray::fromHex("4a"));s.apply(chaining(1,2,1,46986414));
        s.apply(QByteArray::fromHex("050000"));QVERIFY(!s.card(opponent)["effectActive"].toBool());
    }
    void chatNamesFollowTurnOrder_data() {
        QTest::addColumn<int>("seat");QTest::addColumn<bool>("swapped");
        for(int seat:{0,1,7}) for(bool swapped:{false,true})
            QTest::newRow(qPrintable(QString("seat-%1-swapped-%2").arg(seat).arg(swapped)))<<seat<<swapped;
    }
    void chatIdentityDuringQueuedStart_data() { chatNamesFollowTurnOrder_data(); }
    void chatIdentityDuringQueuedStart() {
        QFETCH(int,seat);QFETCH(bool,swapped);
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester","",seat==7));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        auto a=wire::utf16("Alice",20);wire::u8(a,0);auto b=wire::utf16("Bob",20);wire::u8(b,1);
        const auto chat=[](int player) {QByteArray b;wire::u16(b,player);b+=wire::utf16("hello",6);return wire::packet(0x19,b);};
        peer->write(room(seat)+wire::packet(0x20,a)+wire::packet(0x20,b));QTRY_VERIFY(s.joined());
        s.setPresentationEnabled(true);
        const int perspective=(seat==1?1:0)^int(swapped);
        // 猜拳演出尚未结束：开局消息排队，但聊天必须立即以新的编号显示。
        peer->write(wire::packet(5,QByteArray::fromHex("0102"))+chat(0)+chat(1)
            +wire::packet(1,start((seat==7?0x10:0)|perspective))+chat(0)+chat(1));
        QTRY_COMPARE(s.chatEntries().size(),4);
        QVERIFY(!s.state().started);
        QCOMPARE(s.chatMessages()[0],QStringLiteral("Alice：hello"));
        QCOMPARE(s.chatMessages()[1],QStringLiteral("Bob：hello"));
        QCOMPARE(s.chatMessages()[2],swapped?QStringLiteral("Bob：hello"):QStringLiteral("Alice：hello"));
        QCOMPARE(s.chatMessages()[3],swapped?QStringLiteral("Alice：hello"):QStringLiteral("Bob：hello"));
        QCOMPARE(s.chatEntries()[2].toMap()["self"].toBool(),seat<2&&int(swapped)==seat);
        QTRY_VERIFY(s.state().started);
        // 换备通知同样可能排队；服务器已经还原房间座位，聊天不能沿用上一局编号。
        peer->write(wire::packet(1,draw(0,100))+wire::packet(seat==7?8:7,{})+chat(0)+chat(1));
        QTRY_COMPARE(s.chatEntries().size(),6);
        QVERIFY(s.state().started);
        QCOMPARE(s.chatMessages()[4],QStringLiteral("Alice：hello"));
        QCOMPARE(s.chatMessages()[5],QStringLiteral("Bob：hello"));
        QTRY_VERIFY(!s.inDuel());
        QVERIFY(s.state().started); // 换备保留上一局的可查看场面。
    }
    void chatNamesFollowTurnOrder() {
        QFETCH(int,seat);QFETCH(bool,swapped);
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester","",seat==7));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        auto a=wire::utf16("Alice",20);a.append(char(0));auto b=wire::utf16("Bob",20);b.append(char(1));
        const auto chat=[](int player) {QByteArray b;wire::u16(b,player);b+=wire::utf16("hello",6);return wire::packet(0x19,b);};
        peer->write(room(seat)+wire::packet(0x20,a)+wire::packet(0x20,b)+chat(0)+chat(1));
        QTRY_COMPARE(s.chatMessages().size(),2);
        QCOMPARE(s.chatMessages(),QStringList({"Alice：hello","Bob：hello"}));
        const int perspective=(seat==1?1:0)^int(swapped);
        peer->write(wire::packet(0x15,{})+wire::packet(1,start((seat==7?0x10:0)|perspective))+chat(0)+chat(1));
        QTRY_COMPARE(s.chatMessages().size(),4);
        QCOMPARE(s.chatMessages()[2],swapped?QStringLiteral("Bob：hello"):QStringLiteral("Alice：hello"));
        QCOMPARE(s.chatMessages()[3],swapped?QStringLiteral("Alice：hello"):QStringLiteral("Bob：hello"));
        QCOMPARE(s.chatEntries().size(),4);
        for(int index=2;index<4;++index) {
            const auto entry=s.chatEntries()[index].toMap();
            const int authorSeat=(index-2)^int(swapped);
            QCOMPARE(entry["seat"].toInt(),authorSeat);
            QCOMPARE(entry["self"].toBool(),seat<2&&authorSeat==seat);
            QCOMPARE(entry["side"].toString(),authorSeat==(seat==1?1:0)?QStringLiteral("own"):QStringLiteral("opponent"));
            QCOMPARE(entry["text"].toString(),QStringLiteral("hello"));
            QCOMPARE(entry["role"].toString(),seat==7?QStringLiteral("玩家 %1").arg(authorSeat+1)
                :authorSeat==seat?QStringLiteral("我方"):QStringLiteral("对方"));
        }
        QCOMPARE(s.info()["ownName"].toString(),seat==1?QStringLiteral("Bob"):QStringLiteral("Alice"));
        // 单局结束时服务器尚未恢复座位编号，聊天仍沿用该局的编号。
        peer->write(wire::packet(0x16,{})+chat(0)+chat(1)+chat(7)+chat(8));
        QTRY_COMPARE(s.chatMessages().size(),8);
        QCOMPARE(s.chatMessages()[4],s.chatMessages()[2]);QCOMPARE(s.chatMessages()[5],s.chatMessages()[3]);
        QCOMPARE(s.chatMessages()[6],QStringLiteral("观战者：hello"));QCOMPARE(s.chatMessages()[7],QStringLiteral("系统：hello"));
        QCOMPARE(s.chatEntries()[6].toMap()["side"].toString(),QStringLiteral("observer"));
        QCOMPARE(s.chatEntries()[7].toMap()["side"].toString(),QStringLiteral("system"));
    }
    void chatAndTipUseLegacyWireFormat() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(!s.sendChat(QStringLiteral("离线消息")));
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0));QTRY_VERIFY(s.joined());
        QTRY_VERIFY(peer->bytesAvailable()>0);peer->readAll();
        QSignalSpy sent(&s,&DuelSession::packetSent);
        QVERIFY(!s.sendChat("   "));QVERIFY(!s.sendChat(QString(256,'x')));QVERIFY(!s.sendChat(QString(QChar(0))));
        QCOMPARE(sent.size(),0);
        for(const QString& message:{QStringLiteral("你好，测试聊天！"),QStringLiteral("/tip"),QString(255,'x')}) {
            QVERIFY(s.sendChat(message));
            const auto expected=wire::packet(0x16,wire::utf16(message,int(message.size())+1));
            QTRY_COMPARE(peer->bytesAvailable(),expected.size());
            QCOMPARE(peer->readAll(),expected);
        }
        QVERIFY(s.chatMessages().isEmpty()); // 不用本地回显伪装服务端接收成功。
        QByteArray echoed;wire::u16(echoed,0);echoed+=wire::utf16(QStringLiteral("已收到"),4);
        peer->write(wire::packet(0x19,echoed));QTRY_COMPARE(s.chatMessages().size(),1);
        s.leave();QVERIFY(!s.sendChat("/tip"));
    }
    void sumSelectionVariants() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        QSignalSpy sent(&s,&DuelSession::packetSent);
        peer->write(room(0));QTRY_VERIFY(s.joined());
        for(const auto& packet:sent) QVERIFY(packet[0].toInt()!=0x21); // 默认加入决斗席位。
        struct Case {int mode,target,min,max;QList<quint32> values;QVariantList choices;bool valid;};
        const Case cases[]={
            {0,8,2,2,{3,quint32(5<<16)|4},{0,1},true},
            {0,8,2,2,{3,4},{0,1},false},
            {0,8,2,2,{8,1},{0},false},
            {0,8,1,2,{4,4},{0,0},false},
            {0,100000,1,1,{0x800186a0u},{0},true},
            {1,8,0,0,{5,4},{0,1},true},
            {1,8,0,0,{5,4,4},{0,1,2},false},
            {1,8,0,0,{3,quint32(5<<16)|4},{0,1},true}
        };
        for(const auto& c:cases) {
            QByteArray b;for(int v:{23,c.mode,1})wire::u8(b,v);wire::u32(b,c.target);
            for(int v:{c.min,c.max,0,int(c.values.size())})wire::u8(b,v);
            for(int i=0;i<c.values.size();++i) {wire::u32(b,89631139);for(int v:{1,4,i})wire::u8(b,v);wire::u32(b,c.values[i]);}
            const int oldSerial=s.request()["serial"].toInt();peer->write(wire::packet(1,b));
            QTRY_VERIFY(!s.active() || (!s.request().isEmpty() && s.request()["serial"].toInt()!=oldSerial));
            QVERIFY2(s.active(),qPrintable(s.error()));sent.clear();
            QCOMPARE(s.sumSelectionValid(s.request()["serial"].toInt(),c.choices),c.valid);
            QCOMPARE(s.answer(s.request()["serial"].toInt(),c.choices),c.valid);
            QCOMPARE(sent.size(),c.valid?1:0);
            if(c.valid) {
                QByteArray expected(1,char(c.choices.size()));for(const auto& choice:c.choices)expected.append(char(choice.toInt()));
                QCOMPARE(sent.last()[1].toByteArray(),expected);
            }
        }
    }
    void chatIsSeparateFromConnectionLog() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        auto name=wire::utf16("Alice",20);wire::u8(name,1);
        QByteArray chat;wire::u16(chat,1);chat+=wire::utf16(QStringLiteral("你好 <b>测试</b>"),32);
        peer->write(room(0)+wire::packet(0x20,name)+wire::packet(0x19,chat));
        QTRY_COMPARE(s.chatMessages().size(),1);
        QCOMPARE(s.chatMessages().first(),QStringLiteral("Alice：你好 <b>测试</b>"));
        QCOMPARE(s.chatEntries().first().toMap()["text"].toString(),QStringLiteral("你好 <b>测试</b>"));
        QVERIFY(s.messages().isEmpty());
        s.leave();QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QVERIFY(s.chatMessages().isEmpty());
        QVERIFY(s.chatEntries().isEmpty());
    }
    void sumSelectionKeepsConnectionAlive() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester","",false));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0));QTRY_VERIFY(s.joined());
        // 消息 23 的模式字节在玩家字节之前。必选调整 3，加可选素材 4/5，合计 8。
        QByteArray b=QByteArray::fromHex("170000");wire::u32(b,8);
        b+=QByteArray::fromHex("010101");
        wire::u32(b,89631139);b+=QByteArray::fromHex("000400");wire::u32(b,3);
        wire::u8(b,2);
        for(int i=0;i<2;++i) {wire::u32(b,46986414);wire::u8(b,0);wire::u8(b,4);wire::u8(b,i+1);wire::u32(b,i+4);}
        peer->write(wire::packet(1,b));
        QTRY_VERIFY(!s.request().isEmpty() || !s.active());
        QVERIFY2(s.active(),qPrintable(s.error()));
        QCOMPARE(s.request()["message"].toInt(),23);
        QSignalSpy sent(&s,&DuelSession::packetSent);
        QVERIFY(!s.answer(s.request()["serial"].toInt(),{0}));
        QCOMPARE(sent.size(),0);
        QVERIFY(s.answer(s.request()["serial"].toInt(),{1}));
        QCOMPARE(sent.last()[1].toByteArray(),QByteArray::fromHex("020001"));
        peer->write(wire::packet(1,QByteArray::fromHex("290400")));
        QTRY_COMPARE(s.state().phase,4);
        QVERIFY(s.active());
    }
    void visualEventsKeepHiddenDrawsPrivate() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester","",false));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start()));QTRY_VERIFY(s.state().started);
        QSignalSpy animations(&s,&DuelSession::animationRequested);
        peer->write(wire::packet(1,draw(1,0))+wire::packet(1,draw(0,89631139)));
        QTRY_COMPARE(animations.size(),2);
        QCOMPARE(animations[0][0].toMap()["card"].toMap()["code"].toUInt(),0u);
        QVERIFY(!animations[0][0].toMap()["card"].toMap()["known"].toBool());
        QCOMPARE(animations[1][0].toMap()["from"].toMap()["location"].toInt(),1);
        QCOMPARE(animations[1][0].toMap()["to"].toMap()["location"].toInt(),2);
        const auto instance=animations[1][0].toMap()["card"].toMap()["instance"].toInt();
        peer->write(wire::packet(1,move(0,2,0,0,16,0,1,89631139)));
        QTRY_COMPARE(animations.size(),3);
        QCOMPARE(animations[2][0].toMap()["card"].toMap()["instance"].toInt(),instance);
        QCOMPARE(animations[2][0].toMap()["to"].toMap()["location"].toInt(),16);
        QCOMPARE(s.state().scene()["ownGrave"].toList().size(),1);
        QCOMPARE(s.state().info()["firstPlayer"].toInt(),0);
        peer->write(wire::packet(1,QByteArray::fromHex("290400")));
        QTRY_COMPARE(animations.size(),4);
        QCOMPARE(animations[3][0].toMap()["kind"].toString(),QStringLiteral("banner"));
    }
    void turnOrderDoesNotSwapDisplayedNames() {
        for(int seat:{0,1,7}) {
            QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
            QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester","",seat==7));
            QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
            auto a=wire::utf16("Alice",20);a.append(char(0));auto b=wire::utf16("Bob",20);b.append(char(1));
            peer->write(room(seat)+wire::packet(0x20,a)+wire::packet(0x20,b)
                +wire::packet(1,start(seat==7?0x11:seat^1)));
            QTRY_VERIFY(s.state().started);
            QCOMPARE(s.info()["ownName"].toString(),seat==1?QStringLiteral("Bob"):QStringLiteral("Alice"));
            QCOMPARE(s.info()["opponentName"].toString(),seat==1?QStringLiteral("Alice"):QStringLiteral("Bob"));
        }
    }
    void timingModesMatchLegacyRules() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester","",false));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0));QTRY_VERIFY(s.joined());QSignalSpy sent(&s,&DuelSession::packetSent);
        struct Case {int mode,count,special;bool forced,ask;};
        const Case cases[]={{0,0,0,false,false},{0,1,0,false,false},{0,1,1,false,true},
            {1,1,1,false,false},{2,0,0,false,true},{2,1,0,false,true},{3,0,0,false,false},{3,1,0,false,true},
            {1,1,0x7f,false,true},{1,1,0,true,true},{0,1,0,true,true}};
        for(const auto& c:cases) {
            s.setChainMode(c.mode);sent.clear();
            QByteArray b;for(int v:{16,0,c.count,c.special})wire::u8(b,v);b.append(8,'\0');
            for(int i=0;i<c.count;++i) {wire::u8(b,0);wire::u8(b,c.forced);wire::u32(b,89631139);b+=QByteArray::fromHex("00020000");wire::u32(b,0);}
            peer->write(wire::packet(1,b));
            if(c.ask) {QTRY_VERIFY(!s.request().isEmpty());QCOMPARE(sent.size(),0);QVERIFY(s.answer(s.request()["serial"].toInt(),{0}));}
            else {QTRY_COMPARE(sent.size(),1);QVERIFY(s.request().isEmpty());QCOMPARE(sent[0][1].toByteArray(),wire::integer(-1));}
        }
        // 显示时点也不在召唤无效窗口显示无可发动卡片的空询问。
        peer->write(wire::packet(1,start())+wire::packet(1,move(0,0,0,0,4,0,1,89631139)));
        QByteArray summoning(1,char(60));wire::u32(summoning,89631139);summoning+=QByteArray::fromHex("00040001");
        peer->write(wire::packet(1,summoning));s.setChainMode(2);sent.clear();
        peer->write(wire::packet(1,QByteArray::fromHex("10000000")+QByteArray(8,'\0')));
        QTRY_COMPARE(sent.size(),1);QCOMPARE(sent[0][1].toByteArray(),wire::integer(-1));QVERIFY(s.request().isEmpty());
    }
    void eventContextAndRealtimeCardValues() {
        DuelState state;state.apply(start(1));state.apply(move(0,0,0,1,4,0,1,89631139));
        QCOMPARE(state.info()["winner"].toInt(),-1);
        state.apply(move(0,0,0,1,8,0,1,123));
        state.apply(QByteArray::fromHex("5d0108000001040000"));
        QVERIFY(state.scene()["ownSpells"].toList()[0].toMap()["equipped"].toBool());
        state.apply(QByteArray::fromHex("5f01080000"));
        QVERIFY(!state.scene()["ownSpells"].toList()[0].toMap()["equipped"].toBool());
        QByteArray record;wire::u32(record,0x80000|0x10|0x20|0x100|0x200|0x400|0x800|0x20000|0x200000|0x400000|0x800000);
        for(quint32 v:{7u,4u,3300u,2000u,3000u,2500u,1u,0x30001u,1u,2u,8u,3u,0x42u})wire::u32(record,v);
        QByteArray query=QByteArray::fromHex("07010400");wire::u32(query,record.size()+4);query+=record;state.apply(query);
        const auto card=state.scene()["ownMonsters"].toList()[0].toMap();
        QCOMPARE(card["attack"].toInt(),3300);QCOMPARE(card["baseAttack"].toInt(),3000);QCOMPARE(card["level"].toInt(),7);
        QCOMPARE(card["rank"].toInt(),4);QCOMPARE(card["link"].toInt(),3);QCOMPARE(card["lscale"].toInt(),2);
        QCOMPARE(card["counters"].toMap()["1"].toInt(),3);
        state.apply(QByteArray::fromHex("6601000104000100"));
        QCOMPARE(state.scene()["ownMonsters"].toList()[0].toMap()["counters"].toMap()["1"].toInt(),2);
        state.apply(QByteArray::fromHex("050101"));QVERIFY(state.info()["finished"].toBool());QCOMPARE(state.info()["winner"].toInt(),0);
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        s.description=[](quint32 id){return id==777?QStringLiteral("战斗阶段结束时"):QString::number(id);};s.setChainMode(2);
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester","",false));QTRY_VERIFY(server.hasPendingConnections());
        auto peer=server.nextPendingConnection();peer->write(room(0));QTRY_VERIFY(s.joined());
        QByteArray hint=QByteArray::fromHex("020100");wire::u32(hint,777);
        QByteArray chain=QByteArray::fromHex("10000101")+QByteArray(8,'\0')+QByteArray::fromHex("0000");
        wire::u32(chain,89631139);chain+=QByteArray::fromHex("00020000");wire::u32(chain,0);
        peer->write(wire::packet(1,hint)+wire::packet(1,chain));QTRY_VERIFY(!s.request().isEmpty());
        QVERIFY(s.request()["title"].toString().startsWith(QStringLiteral("战斗阶段结束时\n")));
    }
    void destroyingConnectedSessionDoesNotPublishState() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        auto s=new DuelSession;
        QVERIFY(s->join("127.0.0.1",server.serverPort(),"tester","",false));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0));QTRY_VERIFY(s->joined());
        int teardownSignals=0;
        connect(s,&DuelSession::changed,this,[&]{++teardownSignals;});
        connect(s,&DuelSession::requestChanged,this,[&]{++teardownSignals;});
        delete s;
        QCOMPARE(teardownSignals,0);
    }
    void knownHandIsNotAlwaysPublic() {
        DuelState s;s.apply(start());s.apply(draw(1,89631139));
        const auto hand=[&]{return s.scene()["opponentHand"].toList().first().toMap();};
        QVERIFY(hand()["known"].toBool());
        QVERIFY(!hand()["publicHand"].toBool());
        s.apply(QByteArray::fromHex("070102000c0000000200000001020005"));
        QVERIFY(hand()["publicHand"].toBool());
        s.apply(QByteArray::fromHex("070102000c000000020000000102000a"));
        QVERIFY(!hand()["publicHand"].toBool());
        s.apply(start());s.apply(draw(1,89631139u | 0x80000000u));
        QVERIFY(hand()["publicHand"].toBool());
        QCOMPARE(hand()["code"].toUInt(),89631139u);
    }
    void handQueryDoesNotMeanSetCard() {
        DuelState s; s.apply(start()); s.apply(draw(0,89631139));
        // core 可以给手牌写入里侧位置；它不是场上的盖放标记。
        QByteArray update=QByteArray::fromHex("07000200");
        wire::u32(update,12);wire::u32(update,2);wire::u32(update,0x08000200);
        s.apply(update);
        const auto card=s.scene()["ownHand"].toList().first().toMap();
        QVERIFY(!card["faceDown"].toBool());
        QVERIFY(!s.card(card["instance"].toInt())["faceDown"].toBool());
    }
    void effectQuestionFormatsLocationAndCard() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        s.cardName=[](quint32){return QStringLiteral("奶油蛋糕杯猫☆味美喵");};
        s.description=[](quint32 id){
            if(id==221) return QStringLiteral("是否在[%ls]发动[%ls]的诱发类效果？");
            if(id==1001) return QStringLiteral("手卡");
            if(id==223) return QStringLiteral("稍后将询问其他可以发动的效果。");
            return QStringLiteral("是否发动[%ls]的效果？");
        };
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester","",false));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0));QTRY_VERIFY(s.joined());
        QByteArray question=QByteArray::fromHex("0c00");wire::u32(question,123);
        question+=QByteArray::fromHex("00020000");wire::u32(question,221);
        peer->write(wire::packet(1,question));QTRY_VERIFY(!s.request().isEmpty());
        QCOMPARE(s.request()["title"].toString(),QStringLiteral("是否在[手卡]发动[奶油蛋糕杯猫☆味美喵]的诱发类效果？\n稍后将询问其他可以发动的效果。"));
    }
    void chainMetadataKeepsOriginalResponse() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester","",false));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(0x15,{})+wire::packet(1,start())+wire::packet(1,draw(0,89631139)));
        QTRY_VERIFY(s.inDuel());QSignalSpy sent(&s,&DuelSession::packetSent);
        for(bool forced:{false,true}) {
            QByteArray chain=QByteArray::fromHex("10000201");chain.append(8,'\0');
            for(int i=0;i<2;++i) {
                wire::u8(chain,i==0?1:0);wire::u8(chain,forced);wire::u32(chain,89631139);
                chain+=QByteArray::fromHex("00020000");wire::u32(chain,0);
            }
            peer->write(wire::packet(1,chain));QTRY_VERIFY(!s.request().isEmpty());
            const auto options=s.request()["options"].toList();
            QCOMPARE(options.size(),forced?2:3);
            QCOMPARE(options[0].toMap()["instance"],s.state().scene()["ownHand"].toList()[0].toMap()["instance"]);
            QVERIFY(options[0].toMap()["operationEffect"].toBool());
            QVERIFY(!options[1].toMap()["operationEffect"].toBool());
            QCOMPARE(options[1].toMap()["action"].toString(),QStringLiteral("发动效果"));
            if(!forced) QVERIFY(options[2].toMap()["decline"].toBool());
            QVERIFY(s.answer(s.request()["serial"].toInt(),{forced?1:2}));
            QCOMPARE(sent.last()[1].toByteArray(),wire::integer(forced?1:-1));
        }
    }
    // 只在显式指定隔离旧版房间时运行，不访问线上服务或用户账号。
    void legacyGuiOpponent() {
        if(!qEnvironmentVariableIsSet("YGO_GUI_OPPONENT")) QSKIP("未启用可见客户端对手夹具");
        const int port=qEnvironmentVariableIntValue("YGO_TEST_PORT");QVERIFY(port>0);
        DuelSession s;QVERIFY(s.join("127.0.0.1",port,"QtOpponent","",false));
        QTRY_VERIFY_WITH_TIMEOUT(s.joined()&&!s.observer(),5000);
        QVERIFY(s.submitDeck(QUrl::fromLocalFile(qEnvironmentVariable("YGO_TEST_OPPONENT_DECK"))));s.setReady(true);
        QTRY_VERIFY_WITH_TIMEOUT(s.ready(),5000);qInfo("GUI opponent ready");
        QTRY_VERIFY_WITH_TIMEOUT(s.inDuel(),120000);
        bool summoned=false;int actions=0;QElapsedTimer timer;timer.start();
        while(timer.elapsed()<420000 && s.state().winner<0) {
            QTest::qWait(20);QVERIFY2(s.active(),qPrintable(s.error()));
            const auto request=s.request();if(request.isEmpty()) continue;
            const auto options=request["options"].toList();int chosen=0;
            if(request["title"]==QStringLiteral("选择猜拳")) chosen=1;
            else {
                const QStringList priorities=summoned?QStringList{QStringLiteral("结束回合"),QStringLiteral("不连锁")}
                    :QStringList{QStringLiteral("通常召唤"),QStringLiteral("结束回合"),QStringLiteral("不连锁")};
                bool found=false;
                for(const auto& priority:priorities) {
                    for(int i=0;i<options.size();++i) if(options[i].toMap()["label"].toString().startsWith(priority)) {chosen=i;found=true;break;}
                    if(found) break;
                }
            }
            QVariantList choices;for(int i=0;i<request["min"].toInt();++i)choices.append(i?i:chosen);
            QVERIFY2(s.answer(request["serial"].toInt(),choices),qPrintable(s.error()));++actions;
            if(options[chosen].toMap()["label"].toString().startsWith(QStringLiteral("通常召唤")))summoned=true;
        }
        QVERIFY(s.state().winner>=0);QVERIFY(s.info()["finished"].toBool());
        qInfo("GUI GAME PASS: turn=%d, winner=%d, LP=%d/%d, opponent actions=%d",s.state().turn,s.state().winner,s.state().lp[0],s.state().lp[1],actions);
        QTest::qWait(15000);s.leave();
    }
    void legacyRoomIntegration() {
        const int port=qEnvironmentVariableIntValue("YGO_TEST_PORT");
        if(!port) QSKIP("未指定隔离旧版房间");
        const QUrl deck=QUrl::fromLocalFile(qEnvironmentVariable("YGO_TEST_DECK"));
        const auto opponentPath=qEnvironmentVariable("YGO_TEST_OPPONENT_DECK");
        const QUrl opponentDeck=opponentPath.isEmpty()?deck:QUrl::fromLocalFile(opponentPath);
        DuelSession a,b,watch;
        QVERIFY(a.join("127.0.0.1",port,"QtTestA","",false));
        QTRY_VERIFY_WITH_TIMEOUT(a.joined()&&!a.observer(),5000);
        QVERIFY(b.join("127.0.0.1",port,"QtTestB","",false));
        QTRY_VERIFY_WITH_TIMEOUT(b.joined()&&!b.observer(),5000);
        QVERIFY(watch.join("127.0.0.1",port,"QtWatch","",true));
        QTRY_VERIFY_WITH_TIMEOUT(watch.joined()&&watch.observer(),5000);
        QVERIFY(a.submitDeck(deck)); QVERIFY(b.submitDeck(opponentDeck));
        a.setReady(true); b.setReady(true);
        QTRY_VERIFY_WITH_TIMEOUT(a.ready()&&b.ready(),5000);
        qInfo("测试玩家已准备，请在隔离旧版房间点击开始");
        QTRY_VERIFY_WITH_TIMEOUT(a.inDuel()&&b.inDuel(),120000);
        int actions=0; bool sawSummon=false, sawGrave=false, bSummoned=false;
        QElapsedTimer timer; timer.start();
        while(timer.elapsed()<180000) {
            QTest::qWait(30);
            QVERIFY2(a.active(),qPrintable(a.error())); QVERIFY2(b.active(),qPrintable(b.error()));
            for(auto* s:{&a,&b}) {
                const auto request=s->request(); if(request.isEmpty()) continue;
                const auto options=request["options"].toList();
                int chosen=0;
                if(request["title"].toString()==QStringLiteral("选择猜拳")) chosen=s==&a?0:1;
                else {
                    const QStringList priorities=s==&b && bSummoned
                        ? QStringList{QStringLiteral("结束回合"),QStringLiteral("不连锁")}
                        : QStringList{QStringLiteral("通常召唤"),QStringLiteral("攻击 ·"),QStringLiteral("进入战斗阶段"),QStringLiteral("结束回合"),QStringLiteral("不连锁")};
                    bool found=false;
                    for(const auto& label:priorities) {
                        for(int i=0;i<options.size();++i) if(options[i].toMap()["label"].toString().startsWith(label)) {chosen=i;found=true;break;}
                        if(found) break;
                    }
                }
                QVariantList choices;
                for(int i=0;i<request["min"].toInt();++i) choices.append(i?i:chosen);
                QVERIFY2(s->answer(request["serial"].toInt(),choices),qPrintable(request["title"].toString()));
                if(s==&b && options[chosen].toMap()["label"].toString().startsWith(QStringLiteral("通常召唤"))) bSummoned=true;
                ++actions;
            }
            for(const auto& c:a.state().scene()["ownMonsters"].toList()) if(!c.toMap()["empty"].toBool()) sawSummon=true;
            if(!a.state().scene()["opponentGrave"].toList().isEmpty()) sawGrave=true;
            QVERIFY2(watch.active(),qPrintable(watch.error()));
            if(a.state().winner>=0 && b.state().winner>=0 && watch.state().winner>=0) break;
        }
        QVERIFY(a.state().turn>=4); QVERIFY(sawSummon); QVERIFY(sawGrave); QVERIFY(actions>12);
        QVERIFY(a.state().winner>=0);QCOMPARE(a.state().winner,b.state().winner);QCOMPARE(a.state().winner,watch.state().winner);
        QVERIFY(!a.state().started);QVERIFY(!b.state().started);QVERIFY(!watch.state().started);
        QVERIFY2(watch.active(),qPrintable(watch.error()));
        QCOMPARE(watch.state().lp[0],a.state().lp[0]); QCOMPARE(watch.state().lp[1],a.state().lp[1]);
        for(const auto& card:watch.state().scene()["ownHand"].toList()) QCOMPARE(card.toMap()["code"].toUInt(),0u);
        for(const auto& card:watch.state().scene()["opponentHand"].toList()) QCOMPARE(card.toMap()["code"].toUInt(),0u);
        qInfo("真实旧版整局通过：%d 次响应，%d 回合，胜者座位 %d，胜负原因 %d；召唤、战斗、墓地、观战与胜负同步",actions,a.state().turn,a.state().winner,a.state().winReason);
        const int hold=qBound(0,qEnvironmentVariableIntValue("YGO_TEST_HOLD_SECONDS"),60);
        if(hold) QTest::qWait(hold*1000);
        watch.leave(); a.leave(); b.leave();
    }
    void codecBoundsAndUnicode() {
        QCOMPARE(wire::packet(0x10,QByteArray(40,'\0')).size(),43);
        QCOMPARE(wire::text(wire::utf16(QStringLiteral("测试昵称"),20)),QStringLiteral("测试昵称"));
        QVERIFY_EXCEPTION_THROWN(wire::utf16(QString(20,'x'),20),wire::Error);
        QVERIFY_EXCEPTION_THROWN(wire::Reader(QByteArray(3,'\0')).u32(),wire::Error);
        QVERIFY_EXCEPTION_THROWN(wire::packet(1,QByteArray(65535,'x')),wire::Error);
    }
    void statePerspectiveAndHiddenIdentity() {
        DuelState s; s.apply(start(1));
        s.apply(draw(0,0));s.apply(draw(1,89631139));
        auto scene=s.scene();
        QCOMPARE(scene["ownHand"].toList().first().toMap()["code"].toUInt(),89631139u);
        QCOMPARE(scene["opponentHand"].toList().first().toMap()["code"].toUInt(),0u);
        QCOMPARE(scene["ownDeck"].toList().size(),39);
        s.apply(move(1,2,0,1,4,1,1,89631139));
        QCOMPARE(s.scene()["ownHand"].toList().size(),0);
        QCOMPARE(s.scene()["ownMonsters"].toList()[1].toMap()["code"].toUInt(),89631139u);
        const auto before=s.scene();
        QVERIFY_EXCEPTION_THROWN(s.apply(move(1,2,9,1,4,0,1,1)),wire::Error);
        QCOMPARE(s.scene(),before);
        auto damaged=wire::integer(1000);damaged.prepend(char(1));damaged.prepend(char(91));s.apply(damaged);
        QCOMPARE(s.info()["ownLP"].toInt(),7000);
    }
    void liveHandKeepsRevealsAcrossMaskedRefreshAndShuffle() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession session;
        QVERIFY(session.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        const auto& state=session.state();
        const auto hand=[&](int i){return state.card(state.instanceAt(0,2,i));};
        peer->write(room(1)+wire::packet(1,start(1))+wire::packet(1,draw(0,0))+wire::packet(1,draw(0,0))
            +wire::packet(1,confirmHand(0,0,123))+wire::packet(1,QByteArray::fromHex("0700020010000000010000000000000000000000"))
            +wire::packet(1,QByteArray::fromHex("2800")));
        QTRY_COMPARE(state.turn,1);
        QCOMPARE(hand(0)["code"].toUInt(),123u);QVERIFY(!hand(0)["publicHand"].toBool());
        const int id=state.instanceAt(0,2,0);
        peer->write(wire::packet(1,shuffleHand(0,2))+wire::packet(1,QByteArray::fromHex("06000208000000000000000800000000000000"))
            +wire::packet(1,QByteArray::fromHex("2801")));
        QTRY_COMPARE(state.turn,2);
        QVERIFY(state.card(id).isEmpty());QCOMPARE(hand(0)["code"].toUInt(),123u);
        QVERIFY(hand(0)["inferred"].toBool());QVERIFY(!hand(0)["publicHand"].toBool());
        // 卡号为零的候选不能把某个推测位置当成已确认的选卡信息。
        peer->write(wire::packet(1,QByteArray::fromHex("0f01000101010000000000020000")));
        QTRY_COMPARE(session.request()["message"].toInt(),15);
        QCOMPARE(session.request()["options"].toList().first().toMap()["code"].toUInt(),0u);
        peer->write(wire::packet(1,QByteArray::fromHex("0700020110000000030000007b00000000020105")));
        QTRY_VERIFY(hand(1)["publicHand"].toBool());
        QCOMPARE(hand(1)["code"].toUInt(),123u);QCOMPARE(hand(0)["code"].toUInt(),0u);
        peer->write(wire::packet(1,QByteArray::fromHex("070002010800000000000000")));
        QTRY_VERIFY(!hand(1)["publicHand"].toBool());QCOMPARE(hand(1)["code"].toUInt(),123u);
        QSignalSpy refresh(&session,&DuelSession::stateChanged);
        peer->write(wire::packet(1,QByteArray::fromHex("0f0100010101c801000000020000")));
        QTRY_COMPARE(hand(0)["code"].toUInt(),456u);QVERIFY(!refresh.isEmpty());
        QVERIFY(!hand(0)["inferred"].toBool());
    }
    void mixedHandMatchesSetKindsAndReconcilesReveals() {
        DuelState state;state.apply(start());state.rememberOpponentHand=true;
        state.cardType=[](quint32 code){return code==101 ? 1u : code==102 ? 0x80002u : 4u;};
        for(int code:{101,102,103,0,0}) state.apply(draw(1,code));
        state.apply(shuffleHand(1,5));
        const auto card=[&](int l,int s){return state.card(state.instanceAt(1,l,s));};
        for(auto [l,s,code]:{std::tuple{8,5,102},std::tuple{8,1,103},std::tuple{4,0,101}}) {
            state.apply(move(1,2,0,1,l,s,8,0));
            QCOMPARE(card(l,s)["code"].toInt(),code);QVERIFY(card(l,s)["inferred"].toBool());
        }
        state.apply(QByteArray::fromHex("0701040010000000010000000000000000000000"));
        QCOMPARE(card(4,0)["code"].toUInt(),101u);
        // 先收到公开查询，后收到翻转召唤。冲突的怪兽只放回手牌一次。
        state.apply(QByteArray::fromHex("070104000c00000001000000c9000000"));
        state.apply(QByteArray::fromHex("40c900000001040001"));
        QCOMPARE(card(4,0)["code"].toUInt(),201u);QVERIFY(!card(4,0)["inferred"].toBool());
        QCOMPARE(card(2,0)["code"].toUInt(),101u);QCOMPARE(card(2,1)["code"].toUInt(),0u);
        state.apply(confirmHand(1,1,103));
        QCOMPARE(card(8,1)["code"].toUInt(),0u);
        state.apply(QByteArray::fromHex("4667000000010201000102010000000001"));
        QVERIFY(card(2,1)["effectActive"].toBool());QCOMPARE(card(8,5)["code"].toUInt(),102u);
        state.apply(QByteArray::fromHex("2408010108050800000000"));
        QCOMPARE(card(8,5)["code"].toUInt(),0u);
    }
    void hiddenDrawOnlyInheritsAnUnshuffledRevealedTop() {
        DuelState state;state.apply(start());state.rememberOpponentHand=true;
        const auto top=QByteArray::fromHex("1e01017b000000010127");
        state.apply(top);state.apply(draw(1,0));
        QCOMPARE(state.card(state.instanceAt(1,2,0))["code"].toUInt(),123u);
        state.apply(top);state.apply(QByteArray::fromHex("2001"));state.apply(draw(1,0));
        QCOMPARE(state.card(state.instanceAt(1,2,1))["code"].toUInt(),0u);
        QCOMPARE(state.card(state.instanceAt(1,2,0))["code"].toUInt(),123u);
    }
    void activationCorrectsHandAndPositionChangeCorrectsSet() {
        DuelState state;state.apply(start());state.rememberOpponentHand=true;
        state.cardType=[](quint32){return 1u;};
        for(int code:{101,102,0,0}) state.apply(draw(1,code));
        state.apply(shuffleHand(1,4));
        state.apply(move(1,2,0,1,4,0,8,0));
        state.apply(QByteArray::fromHex("4665000000010200000102000000000001"));
        const auto card=[&](int l,int s){return state.card(state.instanceAt(1,l,s));};
        QCOMPARE(card(2,0)["code"].toUInt(),101u);QVERIFY(card(2,0)["effectActive"].toBool());
        QCOMPARE(card(4,0)["code"].toUInt(),102u);QVERIFY(card(4,0)["inferred"].toBool());
        state.apply(QByteArray::fromHex("35c90000000104000801"));
        QCOMPARE(card(4,0)["code"].toUInt(),201u);QVERIFY(!card(4,0)["inferred"].toBool());
        QCOMPARE(card(2,1)["code"].toUInt(),102u);
        auto mixed=QByteArray::fromHex("210103000000000000000066000000");
        state.apply(mixed);
        QCOMPARE(card(2,0)["code"].toUInt(),101u);QCOMPARE(card(2,1)["code"].toUInt(),0u);
        QCOMPARE(card(2,2)["code"].toUInt(),102u);QVERIFY(!card(2,2)["inferred"].toBool());
    }
    void mixedHandPreservesCopiesAndNewArrivals() {
        DuelState state;state.apply(start());state.rememberOpponentHand=true;
        for(int code:{123,123,456,0}) state.apply(draw(1,code));
        state.apply(shuffleHand(1,4));state.apply(shuffleHand(1,4));
        const auto copies=[&](int code){
            int count=0;
            for(const auto& card:state.scene()["opponentHand"].toList()) if(card.toMap()["code"].toInt()==code) ++count;
            return count;
        };
        state.apply(draw(1,0));state.apply(confirmHand(1,4,123));
        QCOMPARE(copies(123),3);
        state.apply(confirmHand(1,2,123));state.apply(confirmHand(1,2,123));
        QCOMPARE(copies(123),3);QCOMPARE(copies(456),1);
        state.apply(move(1,2,3,1,16,0,1,456));
        QCOMPARE(copies(456),0);QCOMPARE(copies(123),3);
        state.apply(move(1,16,0,1,2,3,10,0));
        QCOMPARE(copies(456),1);
        state.apply(move(1,2,3,1,32,0,8,0));
        state.apply(QByteArray::fromHex("070120000800000000000000"));
        QCOMPARE(state.card(state.instanceAt(1,32,0))["code"].toUInt(),456u);
        state.apply(start());state.apply(draw(1,0));QCOMPARE(copies(123),0);
    }
    void unknownDeckReturnForgetsOnlyUncertainHandAndSets() {
        DuelState state;state.apply(start());state.rememberOpponentHand=true;
        state.cardType=[](quint32){return 1u;};
        state.apply(draw(1,111));state.apply(move(1,2,0,1,4,0,8,0));
        for(int code:{222,333,0,0})state.apply(draw(1,code));
        state.apply(shuffleHand(1,4));state.apply(move(1,2,2,1,4,1,8,0));
        state.apply(draw(1,444));state.apply(move(1,2,3,1,1,0,8,0));
        const auto card=[&](int l,int s){return state.card(state.instanceAt(1,l,s));};
        QCOMPARE(card(4,1)["code"].toUInt(),222u);QCOMPARE(card(2,1)["code"].toUInt(),333u);
        state.apply(draw(1,555u|0x80000000u));
        auto back=move(1,2,0,1,1,0,8,0);
        const auto snapshot=state.scene();
        QVERIFY_THROWS_EXCEPTION(wire::Error,state.apply(back.chopped(1)));QCOMPARE(state.scene(),snapshot);
        state.apply(back);
        QCOMPARE(card(4,0)["code"].toUInt(),111u);QCOMPARE(card(4,1)["code"].toUInt(),0u);
        QCOMPARE(card(2,0)["code"].toUInt(),0u);QCOMPARE(card(2,2)["code"].toUInt(),555u);
        state.apply(confirmHand(1,1,666));QCOMPARE(card(2,0)["code"].toUInt(),0u);
    }
    void replayNeverInfersLiveHandPositions() {
        DuelSession session;
        QVERIFY(session.loadReplay(replayCache({start(),draw(1,123),draw(1,456),shuffleHand(1,2)})));
        session.seekReplay(4);session.swapReplayView();
        for(const auto& c:session.state().scene()["ownHand"].toList()) QCOMPARE(c.toMap()["code"].toUInt(),0u);
        session.seekReplay(3);QCOMPARE(session.state().scene()["ownHand"].toList()[1].toMap()["code"].toUInt(),456u);
    }
    void shuffleClearsKnownHandAndTruncatedUpdatesAreAtomic() {
        DuelState s;s.apply(start());s.apply(draw(1,14558127));
        QByteArray shuffle;wire::u8(shuffle,33);wire::u8(shuffle,1);wire::u8(shuffle,1);wire::u32(shuffle,0);s.apply(shuffle);
        QCOMPARE(s.scene()["opponentHand"].toList().first().toMap()["known"].toBool(),false);
        const auto before=s.scene();
        auto malformed=draw(0,123);malformed.chop(1);
        QVERIFY_EXCEPTION_THROWN(s.apply(malformed),wire::Error);QCOMPARE(s.scene(),before);
    }
    void legacyQueryPaddingAndReservedFlag() {
        DuelState s;s.apply(start());s.apply(draw(0,89631139));
        QByteArray record;wire::u32(record,0x100003);wire::u32(record,89631139);wire::u32(record,0x01000200);
        QByteArray update=QByteArray::fromHex("07000200");wire::u32(update,record.size()+4);update+=record;s.apply(update);
        QCOMPARE(s.scene()["ownHand"].toList()[0].toMap()["code"].toUInt(),89631139u);
        update=QByteArray::fromHex("07000200");wire::u32(update,40);wire::u32(update,1);update+=QByteArray(32,'\0');s.apply(update);
        QCOMPARE(s.scene()["ownHand"].toList()[0].toMap()["code"].toUInt(),0u);
        update=QByteArray::fromHex("060002");wire::u32(update,40);update+=QByteArray(36,'\0');s.apply(update);
        s.apply(QByteArray::fromHex("060010")); // 空墓地更新没有查询记录。
        QCOMPARE(s.scene()["ownGrave"].toList().size(),0);
    }
    void fragmentedHandshakeAndDisconnect() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession session;QVERIFY(session.join("127.0.0.1",server.serverPort(),QStringLiteral("测试"),"room",true));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        QByteArray outgoing;
        QTRY_VERIFY(([&]{outgoing+=peer->readAll();return outgoing.size()>=27+43+51;})());
        wire::Reader frames(outgoing); auto n=frames.u16();QCOMPARE(frames.u8(),quint8(0x17));frames.skip(n-1);
        QCOMPARE(frames.u16(),quint16(41));QCOMPARE(frames.u8(),quint8(0x10));QCOMPARE(wire::text(frames.take(40)),QStringLiteral("测试"));
        QCOMPARE(frames.u16(),quint16(49));QCOMPARE(frames.u8(),quint8(0x12));auto join=frames.take(48);wire::Reader jr(join);
        QCOMPARE(jr.u16(),quint16(0x1362));QCOMPARE(jr.take(6),QByteArray(6,'\0'));QCOMPARE(wire::text(jr.take(40)),QString("room"));
        const auto reply=room(7);peer->write(reply.left(1));peer->flush();QTest::qWait(15);QVERIFY(!session.joined());
        peer->write(reply.mid(1));QTRY_VERIFY(session.joined());QVERIFY(session.observer());
        peer->write(wire::packet(1,start(0x10))+wire::packet(1,draw(1,0)));
        QTRY_COMPARE(session.state().scene()["opponentHand"].toList().size(),1);
        peer->disconnectFromHost();QTRY_VERIFY(!session.active());QVERIFY(session.request().isEmpty());
    }
    void responseIndicesStaleRequestsAndOpponentPlaces() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession session;QVERIFY(session.join("127.0.0.1",server.serverPort(),"tester","",false));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(1)+wire::packet(1,start(1)));QTRY_VERIFY(session.joined());
        QSignalSpy sent(&session,&DuelSession::packetSent);
        QByteArray select;for(int b:{15,1,1,1,2,3})wire::u8(select,b);
        for(int i=0;i<3;++i){wire::u32(select,89631139);for(int b:{1,2,i,0})wire::u8(select,b);}
        peer->write(wire::packet(1,select));QTRY_VERIFY(!session.request().isEmpty());
        int serial=session.request()["serial"].toInt();
        QVERIFY(!session.answer(serial,{0,0}));QCOMPARE(sent.size(),0);
        QVERIFY(session.answer(serial,{2,0}));QCOMPARE(sent.size(),1);
        QCOMPARE(sent.last()[1].toByteArray(),QByteArray::fromHex("020200"));
        QVERIFY(!session.answer(serial,{1}));QCOMPARE(sent.size(),1);
        QByteArray place;wire::u8(place,18);wire::u8(place,1);wire::u8(place,1);wire::u32(place,~quint32(1));
        peer->write(wire::packet(1,place));QTRY_VERIFY(!session.request().isEmpty());
        QVERIFY(session.answer(session.request()["serial"].toInt(),{0}));
        QCOMPARE(sent.last()[1].toByteArray(),QByteArray::fromHex("010400"));
    }
    void commandIdentityDoesNotDependOnCardName() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester","",false));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(1)+wire::packet(1,start(1))+wire::packet(1,draw(1,89631139))+wire::packet(1,draw(1,89631139)));
        QTRY_COMPARE(s.state().scene()["ownHand"].toList().size(),2);
        const auto hand=s.state().scene()["ownHand"].toList();
        QByteArray cmd=QByteArray::fromHex("0b0102");
        for(int seq:{1,0}) {wire::u32(cmd,89631139);wire::u8(cmd,1);wire::u8(cmd,2);wire::u8(cmd,seq);}
        cmd+=QByteArray::fromHex("0000000000000100"); // 其他动作为空，仅允许结束回合。
        peer->write(wire::packet(1,cmd));QTRY_VERIFY(!s.request().isEmpty());
        QCOMPARE(s.request()["message"].toInt(),11);
        const auto options=s.request()["options"].toList();QCOMPARE(options.size(),3);
        QCOMPARE(options[0].toMap()["instance"],hand[1].toMap()["instance"]);
        QCOMPARE(options[1].toMap()["instance"],hand[0].toMap()["instance"]);
        QCOMPARE(options[0].toMap()["relativePlayer"].toInt(),0);
        QSignalSpy sent(&s,&DuelSession::packetSent);
        QVERIFY(s.answer(s.request()["serial"].toInt(),{options[1].toMap()["index"]}));
        QCOMPARE(sent.last()[1].toByteArray(),wire::integer(1<<16));
        QByteArray place=QByteArray::fromHex("120101");wire::u32(place,~quint32(1<<16));
        peer->write(wire::packet(1,place));QTRY_VERIFY(!s.request().isEmpty());
        const auto target=s.request()["options"].toList()[0].toMap();
        QCOMPARE(target["player"].toInt(),0);QCOMPARE(target["relativePlayer"].toInt(),1);
        QCOMPARE(target["location"].toInt(),4);QCOMPARE(target["sequence"].toInt(),0);
    }
    void malformedFramesAndUnsupportedRequestStopConnection() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession session;
        QVERIFY(session.join("127.0.0.1",server.serverPort(),"tester","",false));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0));QTRY_VERIFY(session.joined());
        peer->write(QByteArray(2,'\0'));QTRY_VERIFY(!session.active());QVERIFY(!session.error().isEmpty());
    }
    void tributeSortingAndIterativeSelection() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester","",false));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0));QTRY_VERIFY(s.joined());QSignalSpy sent(&s,&DuelSession::packetSent);
        QByteArray tribute=QByteArray::fromHex("140001020202");
        for(int value:{1,2}) {wire::u32(tribute,89631139);tribute+=QByteArray::fromHex("000400");wire::u8(tribute,value);}
        peer->write(wire::packet(1,tribute));QTRY_VERIFY(!s.request().isEmpty());
        QVERIFY(!s.tributeSelectionValid(s.request()["serial"].toInt(),{0}));
        QVERIFY(s.tributeSelectionValid(s.request()["serial"].toInt(),{1}));
        QVERIFY(!s.materialSelectionComplete(s.request()["serial"].toInt(),{1}));
        QVERIFY(s.materialSelectionComplete(s.request()["serial"].toInt(),{0,1}));
        QVERIFY(!s.answer(s.request()["serial"].toInt(),{0}));QCOMPARE(sent.size(),0);
        QVERIFY(s.answer(s.request()["serial"].toInt(),{1}));QCOMPARE(sent.last()[1].toByteArray(),QByteArray::fromHex("0101"));
        QByteArray sort=QByteArray::fromHex("190003");
        for(int i=0;i<3;++i){wire::u32(sort,89631139);sort+=QByteArray::fromHex("000100");}
        peer->write(wire::packet(1,sort));QTRY_VERIFY(!s.request().isEmpty());
        QVERIFY(s.answer(s.request()["serial"].toInt(),{2,0,1}));QCOMPARE(sent.last()[1].toByteArray(),QByteArray::fromHex("010200"));
        QByteArray toggle=QByteArray::fromHex("1a000100010201");
        wire::u32(toggle,89631139);toggle+=QByteArray::fromHex("0004000001");
        wire::u32(toggle,89631139);toggle+=QByteArray::fromHex("00040100");
        peer->write(wire::packet(1,toggle));QTRY_VERIFY(!s.request().isEmpty());
        QVERIFY(s.answer(s.request()["serial"].toInt(),{1}));QCOMPARE(sent.last()[1].toByteArray(),QByteArray::fromHex("0101"));
        peer->write(wire::packet(1,toggle));QTRY_VERIFY(!s.request().isEmpty());
        s.cancelRequest(s.request()["serial"].toInt());QCOMPARE(sent.last()[1].toByteArray(),wire::integer(-1));
        peer->write(wire::packet(1,QByteArray::fromHex("8d000251000000")));QTRY_VERIFY(!s.request().isEmpty());
        QVERIFY(s.answer(s.request()["serial"].toInt(),{0,2}));QCOMPARE(sent.last()[1].toByteArray(),wire::integer(0x41));
    }
};
QTEST_GUILESS_MAIN(NetworkTest)
#include "network_test.moc"
