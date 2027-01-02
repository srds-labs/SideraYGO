#include "picture_pack_fixture.h"
#include "duel_session.h"
#include "replay_events.h"
#include "chain_candidates.h"
#include "client_controller.h"
#include <QtTest>
#include <QTcpServer>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QJsonDocument>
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
QByteArray recordedGame(int n,bool swapped=false) {
    QByteArray bytes="yrp2";
    for(int x:{0x1362,16,n,0,1700000000+n,0,0})wire::u32(bytes,x);
    bytes.append(48,0);
    bytes+=wire::utf16(swapped?"Bob":"Alice",20)+wire::utf16(swapped?"Alice":"Bob",20);
    for(int x:{8000,1,1,5<<16})wire::u32(bytes,x);
    for(int p:{0,1}) {
        wire::u32(bytes,40);for(int i=0;i<40;++i)wire::u32(bytes,1000*(p+1)+n);
        wire::u32(bytes,15);for(int i=0;i<15;++i)wire::u32(bytes,200);
    }
    return bytes;
}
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
QByteArray chatPacket(int player,const QString& text) {
    QByteArray body;wire::u16(body,player);body+=wire::utf16(text,int(text.size())+1);
    return wire::packet(0x19,body);
}
QByteArray spectatorMatch() {
    QByteArray info(20,'\0');info[5]=1;
    auto a=wire::utf16("Alice",20);wire::u8(a,0);
    auto b=wire::utf16("Bob",20);wire::u8(b,1);
    return wire::packet(0x12,info)+wire::packet(0x13,QByteArray(1,char(7)))
        +wire::packet(0x20,a)+wire::packet(0x20,b)+wire::packet(0x15);
}
QByteArray replayCache(const QList<QByteArray>& frames) {
    const QByteArray metadata="{\"players\":[\"first\",\"second\"]}";
    QByteArray cache="YGEC1\n";wire::u32(cache,metadata.size());cache+=metadata;
    for(const auto& frame:frames){wire::u32(cache,frame.size());cache+=frame;}return cache;
}
}
class NetworkTest:public QObject {
    Q_OBJECT
private slots:
    void picturePackInstallResume() {
        PicturePackFixture f;
        f.pack.check("ygopro");
        f.pack.download("../ygopro");
        QVERIFY(f.hits.isEmpty());
        QCOMPARE(f.phase(),"idle");
        QVERIFY(QDir(f.folder.path()).mkdir("ygopro"));
        const auto legacy=f.folder.filePath("ygopro/11.webp");
        f.write(legacy,f.images[11]);
        f.write(f.folder.filePath("ygopro/22.webp"),"invalid");
        f.hold="22.webp";
        f.pack.download("ygopro");
        f.pack.download("ygopro");
        QTRY_COMPARE(f.hits.value("22.webp"),1);
        QVERIFY(!f.pack.ready("ygopro"));
        QTRY_COMPARE(f.state().value("done").toInt(),2);
        QVERIFY(f.path(11).isEmpty());
        f.pack.pause("ygopro");
        QTRY_COMPARE(f.phase(),"paused");
        f.init(f.pack);
        QTRY_COMPARE(f.phase(),"paused");
        f.hold.clear();
        f.corrupt="22.webp";
        f.failures=1;
        f.pack.download("ygopro");
        QTRY_COMPARE(f.phase(),"ready");
        QCOMPARE(f.path(11),QDir::fromNativeSeparators(legacy));
        QCOMPARE(f.hits.value("0.webp"),1);
        QCOMPARE(f.hits.value("11.webp"),0);
        QCOMPARE(f.hits.value("22.webp"),3);
        QVERIFY(f.path(0).isEmpty());
        QVERIFY(f.path(999).isEmpty());
        QCOMPARE(f.state().value("done").toInt(),3);
        QCOMPARE(f.state().value("doneBytes"),f.state().value("totalBytes"));
        QCOMPARE(QFileInfo(f.folder.filePath("ygopro/22.webp")).size(),7);
        const auto hits=f.hits;
        f.init(f.pack,true);
        QCOMPARE(f.phase(),"restoring");
        QTRY_COMPARE(f.phase(),"ready");
        f.pack.check("ygopro");
        QCOMPARE(f.hits,hits);
        QVERIFY(QDir(f.folder.path()).mkdir("jp"));
        QVERIFY(QFile::copy(f.folder.filePath("ygopro/active.pack"),f.folder.filePath("jp/active.pack")));
        f.init(f.pack,true);
        QTRY_COMPARE(f.pack.states().value("jp").toMap().value("phase").toString(),"failed");
        QVERIFY(!f.pack.ready("jp"));
    }

    void picturePackIncremental() {
        PicturePackFixture f;
        for(int n=40;n<46;++n) f.images[n]=f.image(0xff000000+n);
        f.pack.download("ygopro");
        QTRY_COMPARE(f.phase(),"ready");
        const auto old=f.path(11);
        const auto unchanged=f.path(22);
        f.images[11]=f.image(0xffff0000);
        f.images[33]=f.image(0xffff00ff);
        f.failures=3;
        f.corrupt="33.webp";
        f.init(f.pack);
        QTRY_COMPARE(f.hits.value("33.webp"),1);
        QVERIFY(f.pack.ready("ygopro"));
        QCOMPARE(f.path(11),old);
        QVERIFY(f.path(33).isEmpty());
        QTRY_COMPARE(f.phase(),"failed");
        QCOMPARE(f.path(11),old);
        QVERIFY(QFileInfo::exists(old));
        QCOMPARE(f.hits.value("33.webp"),3);
        f.init(f.pack,true);
        QTRY_COMPARE(f.phase(),"ready");
        QCOMPARE(f.path(11),old);
        f.init(f.pack);
        QTRY_COMPARE(f.phase(),"ready");
        QVERIFY(!f.path(33).isEmpty());
        QVERIFY(f.path(11)!=old);
        QVERIFY(QFileInfo::exists(old));
        QCOMPARE(f.path(22),unchanged);
        QCOMPARE(f.hits.value("0.webp"),1);
        QCOMPARE(f.hits.value("11.webp"),2);
        QCOMPARE(f.hits.value("22.webp"),1);
        QCOMPARE(f.hits.value("33.webp"),4);
        f.pack.check("ygopro");
        QTRY_COMPARE(f.phase(),"ready");
        QCOMPARE(f.hits.value("33.webp"),4);
    }

    void picturePackRepair() {
        PicturePackFixture f;
        for(int n=30;n<37;++n) f.images[n]=f.image(0xff000000+n);
        f.pack.download("ygopro");
        QTRY_COMPARE(f.phase(),"ready");
        const auto path=f.path(11);
        const auto other=f.path(22);
        QTest::qWait(25);
        f.write(path,QByteArray(f.images[11].size(),'x'));
        f.init(f.pack,true);
        QTRY_COMPARE(f.phase(),"failed");
        QVERIFY(!f.pack.ready("ygopro"));
        QVERIFY(QFile::remove(other));
        f.init(f.pack);
        QTRY_COMPARE(f.phase(),"ready");
        QCOMPARE(f.hits.value("0.webp"),1);
        QCOMPARE(f.hits.value("11.webp"),2);
        QCOMPARE(f.hits.value("22.webp"),2);
        QVERIFY(!QImage(f.path(11)).isNull());
        f.hold="22.webp";
        QVERIFY(QFile::remove(other));
        f.pack.check("ygopro");
        QTRY_COMPARE(f.hits.value("22.webp"),3);
        QVERIFY(!f.pack.ready("ygopro"));
        QVERIFY(f.path(11).isEmpty());
        f.pack.pause("ygopro");
        QTRY_COMPARE(f.phase(),"paused");
        f.init(f.pack);
        QTRY_COMPARE(f.phase(),"paused");
        QCOMPARE(f.hits.value("22.webp"),3);
        f.hold.clear();
        f.pack.download("ygopro");
        QTRY_COMPARE(f.phase(),"ready");
        const QDir source(f.folder.filePath("ygopro"));
        const auto requests=f.hits;
        for(const auto& file:source.entryList({"*.webp"},QDir::Files))
            QVERIFY(QFile::remove(source.filePath(file)));
        f.init(f.pack);
        QTRY_COMPARE(f.phase(),"failed");
        QVERIFY(!f.pack.ready("ygopro"));
        for(auto i=requests.cbegin();i!=requests.cend();++i)
            if(i.key()!="metadata") QCOMPARE(f.hits.value(i.key()),i.value());
        f.pack.download("ygopro");
        QTRY_COMPARE(f.phase(),"ready");
    }

    void picturePackRejectsPartial() {
        PicturePackFixture f;
        const auto good=f.metadata();
        f.badList=good.left(good.lastIndexOf("22.webp"));
        f.pack.download("ygopro");
        QTRY_COMPARE(f.phase(),"failed");
        for(const auto& bad:QList<QByteArray>{good+"../",good+good,QByteArray(good).replace("11.webp","../11.webp"),
            QByteArray(good).replace("11.webp","011.webp"),QByteArray(good).replace("0.webp","9.webp")}) {
            f.badList=bad;
            f.pack.download("ygopro");
            QTRY_COMPARE(f.phase(),"failed");
        }
        f.badList.clear();
        f.redirect="metadata";
        f.pack.download("ygopro");
        QTRY_COMPARE(f.phase(),"failed");
        QVERIFY(!f.pack.ready("ygopro"));
        QCOMPARE(f.hits.size(),1);
        f.redirect.clear();
        f.images[0]="valid digest but not WebP";
        f.pack.download("ygopro");
        QTRY_COMPARE(f.phase(),"failed");
        QCOMPARE(f.hits.value("0.webp"),3);
    }

    void picturePackSessionLock() {
        PicturePackFixture f;
        for(int n=40;n<42;++n) f.images[n]=f.image(0xff000000+n);
        f.hold="11.webp";
        f.pack.download("ygopro");
        QTRY_COMPARE(f.hits.value("11.webp"),1);
        CardPicturePack second;
        f.init(second);
        auto phase=[&] {return second.states().value("ygopro").toMap().value("phase").toString();};
        QTRY_COMPARE(phase(),"paused");
        second.download("ygopro");
        QTRY_COMPARE(phase(),"failed");
        QCOMPARE(f.hits.value("metadata"),1);
        f.pack.initialize({},true,"local");
        QTest::qWait(200);
        QCOMPARE(f.phase(),"idle");
        QVERIFY(!f.pack.ready("ygopro"));
        f.hold.clear();
        second.download("ygopro");
        QTRY_COMPARE(phase(),"ready");
        QVERIFY(second.ready("ygopro"));
        f.init(f.pack);
        QTRY_COMPARE(f.phase(),"ready");
        const auto before=f.path(11);
        f.images[11]=f.image(0xffeeaa00);
        second.check("ygopro");
        QTRY_COMPARE(phase(),"ready");
        QCOMPARE(f.path(11),before);
        f.pack.check("ygopro");
        QTRY_COMPARE(f.phase(),"ready");
        QVERIFY(f.path(11)!=before);
        QCOMPARE(f.pack.picture("ygopro",11),second.picture("ygopro",11));
    }
    void tagSeatFollowsAcknowledgements() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        QByteArray info(20,0);info[5]=2;
        const auto type=[](int seat){return wire::packet(0x13,QByteArray(1,char(seat)));};
        const auto enter=[](int seat){return wire::packet(0x20,wire::utf16("player",20)+QByteArray(1,char(seat)));};
        peer->write(wire::packet(0x12,info)+type(7));
        QTRY_VERIFY(s.inLobby());
        QSignalSpy sent(&s,&DuelSession::packetSent);
        s.changeTagSeat(3);
        s.changeTagSeat(2);
        QCOMPARE(sent.size(),1);
        QCOMPARE(sent.first().first().toInt(),0x20);
        peer->write(enter(0)+type(0));
        QTRY_COMPARE(sent.size(),2);
        peer->write(enter(3)+wire::packet(0x21,QByteArray(1,1))+type(1));
        QTRY_COMPARE(s.tagSeatTarget(),-1);
        QVERIFY(!s.error().isEmpty());
        QVERIFY(s.players()[1].toMap()["self"].toBool());
        s.changeTagSeat(3);
        QCOMPARE(sent.size(),2);
        s.changeTagSeat(2);
        QCOMPARE(sent.size(),3);
        peer->write(wire::packet(0x21,QByteArray(1,0x12))+type(2));
        QTRY_COMPARE(s.tagSeatTarget(),-1);
        QVERIFY(s.error().isEmpty());
        QVERIFY(s.players()[2].toMap()["self"].toBool());
    }
    void tagTimeConfirmationFollowsIncomingSwap() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        QByteArray info(20,0);info[5]=2;
        peer->write(wire::packet(0x12,info)+wire::packet(0x13,QByteArray(1,2))+wire::packet(0x15)+wire::packet(1,start(1)));
        QTRY_VERIFY(s.state().started);
        s.setPresentationEnabled(true);
        QSignalSpy sent(&s,&DuelSession::packetSent);
        const auto time=wire::packet(0x18,QByteArray::fromHex("01007800"));
        const auto swap=wire::packet(1,QByteArray::fromHex("a1012800000000000000"));
        peer->write(time+wire::packet(1,draw(0,0))+swap+time);
        QTRY_COMPARE(sent.size(),1);
        QCOMPARE(sent.first().first().toInt(),0x15);
        QTRY_COMPARE(s.activeSeat(0),2);
        peer->write(wire::packet(1,draw(0,0))+swap+time);
        QTRY_COMPARE(s.activeSeat(0),3);
        QCOMPARE(sent.size(),1);
    }
    void tagHeartbeatSurvivesPartnerTurn() {
        // srvpro 在无计时房向四个玩家各发两条零秒探测，每人须回一次确认。
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        QByteArray info(20,0);info[5]=2;
        const auto heartbeat=wire::packet(0x18,QByteArray::fromHex("00000000"))
            +wire::packet(0x18,QByteArray::fromHex("01000000"));
        for(int seat:{0,1,2,3,7}) {
            DuelSession s;
            QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
            QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
            peer->write(wire::packet(0x12,info)+wire::packet(0x13,QByteArray(1,char(seat)))+wire::packet(0x15)
                        +wire::packet(1,start(seat==7?0x10:seat/2)));
            QTRY_VERIFY(s.state().started);
            QSignalSpy sent(&s,&DuelSession::packetSent);
            for(int turn=1;turn<=5;++turn) {
                const int player=(turn-1)%2;
                QByteArray next=wire::packet(1,QByteArray::fromHex(player?"2801":"2800"));
                if(turn>1)next+=wire::packet(1,QByteArray::fromHex(player?"a1012300000000000000":"a1002300000000000000"));
                peer->write(next+heartbeat+chatPacket(8,QString::number(turn)));
                QTRY_COMPARE(s.chatNotice(),QString::number(turn));
                QCOMPARE(sent.size(),seat==7?0:1);
                if(seat!=7)QCOMPARE(sent.takeFirst().first().toInt(),0x15);
                QCOMPARE(s.info()["timePlayer"].toInt(),-1);
                QCOMPARE(s.state().turn,turn);
                QVERIFY(s.active() && s.joined());
            }
        }
    }
    void tagPartnerClockWhilePresentationQueued() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        QByteArray info(20,0);info[5]=2;info[18]=120;
        peer->write(wire::packet(0x12,info)+wire::packet(0x13,QByteArray(1,2))+wire::packet(0x15));
        QTRY_VERIFY(s.inDuel());
        QSignalSpy sent(&s,&DuelSession::packetSent);
        peer->write(wire::packet(0x18,QByteArray::fromHex("00000000"))
                    +wire::packet(0x18,QByteArray::fromHex("01000000"))+chatPacket(8,"ready"));
        QTRY_COMPARE(s.chatNotice(),QString("ready"));
        QCOMPARE(sent.size(),1);
        QCOMPARE(sent.takeFirst().first().toInt(),0x15);
        QCOMPARE(s.info()["ownTime"].toInt(),120);
        peer->write(wire::packet(1,start(0)));
        QTRY_VERIFY(s.state().started);
        QCOMPARE(s.activeSeat(0),2);
        s.setPresentationEnabled(true);
        s.setTableDisplay("card");
        const auto waiting=wire::packet(1,QByteArray(1,3));
        const auto swap=wire::packet(1,QByteArray::fromHex("a1002300000000000000"));
        const auto time=wire::packet(0x18,QByteArray::fromHex("00007800"));
        peer->write(swap+waiting+time+chatPacket(8,"partner"));
        QTRY_COMPARE(s.chatNotice(),QString("partner"));
        QCOMPARE(sent.size(),1);
        QCOMPARE(sent.takeFirst().first().toInt(),0x15);
        QCOMPARE(s.activeSeat(0),2);
        s.setTableDisplay({});
        QTRY_COMPARE(s.activeSeat(0),3);
        QVERIFY(s.request().isEmpty());
        peer->write(waiting+wire::packet(0x18,QByteArray::fromHex("01007800"))+chatPacket(8,"opponent"));
        QTRY_COMPARE(s.chatNotice(),QString("opponent"));
        QVERIFY(sent.isEmpty());
        peer->write(swap+time);
        QTRY_COMPARE(s.activeSeat(0),2);
        QCOMPARE(sent.size(),1);
        QCOMPARE(sent.first().first().toInt(),0x15);
        QVERIFY(s.active() && s.joined());
    }
    void tagHandRefreshBeforeSwap() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        QByteArray info(20,0);info[5]=2;
        const auto game=[](const QByteArray& b){return wire::packet(1,b);};
        const auto hand=[](int count,quint32 code){
            auto b=QByteArray::fromHex("060002");
            for(int i=0;i<count;++i){wire::u32(b,12);wire::u32(b,1);wire::u32(b,code);}
            return b;
        };
        auto opening=wire::packet(0x12,info)+wire::packet(0x13,QByteArray(1,0))+wire::packet(0x15)+game(start());
        for(int i=0;i<5;++i)opening+=game(draw(0,101));
        peer->write(opening+game(QByteArray::fromHex("2800"))+game(hand(5,102))
                    +game(move(0,2,4,0,4,0,8,102))+game(QByteArray::fromHex("2801"))
                    +game(QByteArray::fromHex("a1012300000000000000"))+game(QByteArray::fromHex("2800")));
        QTRY_COMPARE(s.state().turn,3);
        const auto field=s.state().instanceAt(0,4,0);
        QVERIFY(field);
        QCOMPARE(s.state().handSize(0),4);
        const auto first=[&]{return s.state().card(s.state().instanceAt(0,2,0))["code"].toUInt();};
        QCOMPARE(first(),102u);
        // 超先行服先刷新新队员的手牌，再发 MSG_TAG_SWAP。分包期间不能改写旧队员的牌。
        peer->write(game(hand(4,200))+game(hand(5,201))+chatPacket(8,"early"));
        QTRY_VERIFY(!s.active() || s.chatNotice()=="early");
        QVERIFY2(s.active(),qPrintable(s.error()));
        QCOMPARE(s.activeSeat(0),0);
        QCOMPARE(first(),102u);
        auto swap=QByteArray::fromHex("a1002300000500000000");
        for(int i=0;i<5;++i)wire::u32(swap,0);
        peer->write(game(swap)+game(hand(5,202))+game(draw(0,0)));
        QTRY_COMPARE(s.state().handSize(0),6);
        QCOMPARE(s.activeSeat(0),1);
        QCOMPARE(first(),202u);
        QCOMPARE(s.state().instanceAt(0,4,0),field);
        QVERIFY(s.joined());
        // 已经换人，即便还没收到阶段通知，后续越界也必须报错。
        peer->write(game(hand(7,203)));
        QTRY_VERIFY(!s.active());
        QVERIFY(s.error().contains(QStringLiteral("查询超出区域长度")));
    }
    void tagSwapReplacesOnlyPrivateZones() {
        DuelState state;
        state.apply(start(0));state.apply(draw(1,600));
        state.apply(move(1,1,38,1,4,0,1,101));
        const int field=state.instanceAt(1,4,0),hand=state.instanceAt(1,2,0);
        auto swap=QByteArray::fromHex("a10120020102");
        for(quint32 code:{0u,0u,0x80000042u,0u,0x80000043u})wire::u32(swap,code);
        const auto snapshot=state.scene();
        QVERIFY_EXCEPTION_THROWN(state.apply(swap.chopped(1)),wire::Error);
        QCOMPARE(state.scene(),snapshot);
        state.apply(swap);
        QCOMPARE(state.instanceAt(1,4,0),field);
        QVERIFY(state.locationOf(hand).isEmpty());
        QCOMPARE(state.zoneSize(1,1),32);
        QCOMPARE(state.handSize(1),2);
        QCOMPARE(state.zoneSize(1,64),2);
        QCOMPARE(state.card(state.instanceAt(1,2,0))["code"].toUInt(),0u);
        QCOMPARE(state.card(state.instanceAt(1,2,1))["code"].toUInt(),66u);
        QVERIFY(state.card(state.instanceAt(1,64,0))["faceDown"].toBool());
        QVERIFY(!state.card(state.instanceAt(1,64,1))["faceDown"].toBool());
        QCOMPARE(state.tagPartner[1],0);
    }
    void publicCardsFollowRevealsAndPerspective() {
        DuelSession s;
        s.cardName=[](quint32 code){return QString::number(code==101 ? 100 : code);};
        const auto frames=QList<QByteArray>{start(),draw(1,600),draw(1,200),draw(0,700),
            move(1,1,37,1,8,0,8,601),move(1,1,36,1,32,0,8,602),
            move(1,1,35,1,4,0,1,100),confirmHand(1,1,200),
            move(1,1,34,1,16,0,1,101),move(0,1,38,0,32,0,1,300)};
        QVERIFY(s.loadReplay(replayCache(frames)));
        s.playReplay(false);
        s.seekReplay(frames.size());
        QCOMPARE(s.recentOpponentCards(),QList<quint32>({101,200}));
        QCOMPARE(s.recentOwnCards(),QList<quint32>({300}));
        s.swapReplayView();
        QCOMPARE(s.recentOwnCards(),QList<quint32>({101,200}));
        s.seekReplay(6);
        QVERIFY(s.recentOwnCards().isEmpty());
        QVERIFY(s.recentOpponentCards().isEmpty());
    }
    void publicCardsIgnorePrivateAndRepeatedRefreshes() {
        DuelSession s;
        QByteArray locked=QByteArray::fromHex("a50006");wire::u32(locked,38723936);
        const auto shown=QByteArray::fromHex("0701020010000000030000006400000001020005");
        QByteArray chain(1,char(70));wire::u32(chain,300);
        chain+=QByteArray::fromHex("01020100010201");wire::u32(chain,0);wire::u8(chain,1);
        QVERIFY(s.loadReplay(replayCache({start(),draw(1,0),draw(1,300),shown,draw(1,200u|0x80000000u),
            shown,chain,locked,move(1,1,36,1,16,0,1,400)})));
        s.seekReplay(s.replayLength());
        QCOMPARE(s.recentOpponentCards(),QList<quint32>({300,200,100}));
    }
    void sideCardsUseOriginalOwner() {
        DuelSession s;
        const auto summon=QByteArray::fromHex("3e7b00000001040001");
        const auto turn=QByteArray::fromHex("357b0000000104000104");
        const auto chain=QByteArray::fromHex("467b000000010400000104000000000001");
        QVERIFY(s.loadReplay(replayCache({start(),draw(0,123),move(0,2,0,1,4,0,1,123),
            summon,turn,chain,move(1,1,39,0,4,0,1,456)})));
        s.seekReplay(3);
        QVERIFY(s.matchOpponentCards().isEmpty());
        QCOMPARE(s.recentOwnCards(),QList<quint32>{123});
        s.seekReplay(s.replayLength());
        QCOMPARE(s.matchOpponentCards(),QList<quint32>{456});
        QCOMPARE(s.recentOwnCards(),QList<quint32>{123});
        s.swapReplayView();
        QCOMPARE(s.matchOpponentCards(),QList<quint32>{123});
    }
    void sideCardsSpanGamesUntilNextMatch() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession s;
        const auto join=[&]{return s.join("127.0.0.1",server.serverPort(),"tester","");};
        QVERIFY(join());QTRY_VERIFY(server.hasPendingConnections());
        auto peer=server.nextPendingConnection();
        QByteArray batch=room(0)+wire::packet(0x15)+wire::packet(1,start(1));
        for(int i=0;i<18;++i)batch+=wire::packet(1,move(0,1,39-i,0,16,i,1,100+i));
        peer->write(batch+wire::packet(1,draw(1,501))+wire::packet(1,move(1,2,0,0,4,0,1,501))+wire::packet(7));
        QTRY_VERIFY(s.siding());
        QCOMPARE(s.recentOwnCards(),QList<quint32>{501});
        QCOMPARE(s.recentOpponentCards().size(),16);
        QCOMPARE(s.recentOpponentCards().first(),117u);
        QCOMPARE(s.matchOpponentCards().size(),18);
        peer->write(wire::packet(0x15)+wire::packet(1,start())+wire::packet(1,move(1,1,39,1,4,0,1,100))
            +wire::packet(1,move(0,1,39,0,8,0,1,500))+wire::packet(7));
        QTRY_COMPARE(s.recentOwnCards(),QList<quint32>{500});
        QCOMPARE(s.recentOpponentCards(),QList<quint32>{100});
        QCOMPARE(s.matchOpponentCards().size(),18);
        QCOMPARE(s.matchOpponentCards().first(),100u);
        s.leave();
        QCOMPARE(s.recentOpponentCards(),QList<quint32>{100});
        QVERIFY(join());QTRY_VERIFY(server.hasPendingConnections());
        QCOMPARE(s.recentOpponentCards(),QList<quint32>{100});
        server.nextPendingConnection()->write(room(0)+wire::packet(0x15)+wire::packet(1,start()));
        QTRY_VERIFY(s.state().started);
        QVERIFY(s.matchOpponentCards().isEmpty());
        QVERIFY(s.recentOwnCards().isEmpty());
    }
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
        QCOMPARE(durations,QList<int>(3,qRound(167.0/4)));
        for(int i=1;i<times.size();++i){QVERIFY(times[i]-times[i-1]>=durations[i-1]-5);QVERIFY2(times[i]-times[i-1]<=durations[i-1]+45,"短动画结束后不能仍按固定 160 ms 留空等待");}
    }
    void simultaneousDeckRevealKeepsOrderAndFacing() {
        for(bool reversed:{false,true}) {
            QList<QByteArray> frames{start()};
            if(reversed)frames.append(QByteArray::fromHex("25"));
            // 中间一张与卡组整体相反。其余卡号从本次公开消息取得。
            QByteArray top=QByteArray::fromHex("260101");wire::u32(top,0x80000065u);
            QByteArray show=QByteArray::fromHex("1e0103");
            for(int i=0;i<3;++i) {
                wire::u32(show,100+i);wire::u8(show,1);wire::u8(show,1);wire::u8(show,39-i);
            }
            frames<<top<<show;
            for(int i=0;i<3;++i)frames<<move(1,1,39-i,1,1,39-i,8,0);
            for(int i=0;i<3;++i)frames<<move(1,1,39,1,1,0,8,0);
            DuelSession s;s.setReplaySpeed(2);
            QVERIFY(s.loadReplay(replayCache(frames)));
            s.playReplay(false);
            if(reversed)s.stepReplay();
            s.stepReplay();
            QSignalSpy events(&s,&DuelSession::animationRequested);
            s.stepReplay();
            QCOMPARE(events.size(),1);
            const auto event=events.first()[0].toMap();
            QCOMPARE(event["kind"].toString(),QStringLiteral("deckReveal"));
            QCOMPARE(event["player"].toInt(),1);
            QCOMPARE(event["duration"].toInt(),(event["open"].toInt()+650)/2);
            const auto cards=event["cards"].toList();
            QCOMPARE(cards.size(),3);
            for(int i=0;i<3;++i) {
                const auto c=cards[i].toMap();
                QCOMPARE(c["code"].toInt(),100+i);
                QCOMPARE(c["faceDown"].toBool(),reversed==(i==1));
                QCOMPARE(c["instance"].toInt(),s.state().instanceAt(1,1,39-i));
            }
            for(int i=0;i<6;++i)s.stepReplay();
            QCOMPARE(events.size(),2);
            QCOMPARE(events.last()[0].toMap()["kind"].toString(),QStringLiteral("deckReturn"));
            QCOMPARE(events.last()[0].toMap()["duration"].toInt(),285);
            QCOMPARE(s.replayPosition(),s.replayLength());
            s.seekReplay(frames.size()-6);
            events.clear();s.stepReplay();
            QCOMPARE(events.first()[0].toMap()["kind"].toString(),QStringLiteral("peek"));
        }
    }
    void diceFollowReplayPerspectiveAndSpeed() {
        const QList<QByteArray> frames{start(),QByteArray::fromHex("830103030601"),
            QByteArray::fromHex("83000107"),QByteArray::fromHex("8200020100")};
        for(int view:{0,1}) {
            DuelSession s;s.quickAnimation=view==1;s.setReplaySpeed(2);
            QVERIFY(s.loadReplay(replayCache(frames),1,view));
            s.playReplay(false);
            QSignalSpy events(&s,&DuelSession::animationRequested),sounds(&s,&DuelSession::soundRequested);
            s.stepReplay();
            QCOMPARE(events.size(),1);
            const auto dice=events.first()[0].toMap();
            QCOMPARE(dice["kind"].toString(),QStringLiteral("dice"));
            QCOMPARE(dice["player"].toInt(),1-view);
            QCOMPARE(dice["values"].toList(),QVariantList({3,6,1}));
            QCOMPARE(dice["duration"].toInt(),s.quickAnimation?350:525);
            QCOMPARE(sounds.size(),1);
            QCOMPARE(sounds.first()[0].toString(),QStringLiteral("diceroll"));
            s.stepReplay();
            QCOMPARE(events.last()[0].toMap()["text"].toString(),QStringLiteral("投掷骰子：7"));
            s.stepReplay();
            QCOMPARE(events.last()[0].toMap()["text"].toString(),QStringLiteral("投掷硬币：正面 · 反面"));
        }
    }
    void batchMillKeepsReplayStepsAndOrder() {
        QList<QByteArray> frames{start()};
        for(int i=0;i<20;++i)frames.append(move(0,1,39-i,0,16,i,1,100+i));
        frames.append(QByteArray::fromHex("060004"));
        frames.append(draw(0,123));
        for(double speed:{1.,4.}) {
            DuelSession s;s.setReplaySpeed(speed);
            QVERIFY(s.loadReplay(replayCache(frames)));
            QSignalSpy events(&s,&DuelSession::animationRequested);
            s.stepReplay();
            QCOMPARE(s.replayPosition(),21);
            QCOMPARE(events.size(),20);
            const auto scene=s.state().scene();
            QCOMPARE(scene["ownDeck"].toList().size(),20);
            QCOMPARE(scene["ownHand"].toList().size(),0);
            const auto grave=scene["ownGrave"].toList();
            QCOMPARE(grave.size(),20);
            for(int i=0;i<20;++i) {
                const auto event=events[i][0].toMap();
                QCOMPARE(event["from"].toMap()["sequence"].toInt(),39-i);
                QCOMPARE(event["to"].toMap()["sequence"].toInt(),i);
                QCOMPARE(event["card"].toMap()["instance"],grave[i].toMap()["instance"]);
                QCOMPARE(grave[i].toMap()["code"].toInt(),100+i);
                QCOMPARE(event["duration"].toInt(),qRound(167/speed));
                QCOMPARE(event["delay"].toInt(),qRound((300*i/19)/speed));
                QCOMPARE(event["moreMoves"].toBool(),i<19);
            }
            s.seekReplay(1);events.clear();s.stepReplay();
            QCOMPARE(s.replayPosition(),2);QCOMPARE(events.size(),1);
            s.seekReplay(21);QCOMPARE(s.state().scene()["ownGrave"].toList(),grave);
        }
    }
    void handActivationWaitsForPlaceAndRestoresChain() {
        for(int msg:{11,10,16}) {
            QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
            s.cardType=[](quint32 code){return code==100?0x10002u:1u;};
            QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
            QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
            QByteArray command=QByteArray::fromHex(msg==11?"0b01000000000002":msg==10?"0a0102":"10010202");
            if(msg==16)command.append(8,'\0');
            for(int code:{200,100}) {
                if(msg==16)command.append(2,'\0');
                wire::u32(command,code);command+=QByteArray::fromHex(code==100?"010200":"010201");
                if(msg==16)wire::u8(command,0);
                wire::u32(command,0);
            }
            if(msg!=16)command+=QByteArray::fromHex("000100");
            peer->write(room(1)+wire::packet(1,start(1))+wire::packet(1,draw(1,100))+wire::packet(1,draw(1,200))
                +wire::packet(1,move(0,0,0,1,8,1,8,300))+wire::packet(1,QByteArray::fromHex("3800000004"))
                +wire::packet(1,command));
            QTRY_COMPARE(s.request()["message"].toInt(),msg);
            QSignalSpy sent(&s,&DuelSession::packetSent);
            const auto original=s.request()["options"];
            QVERIFY(s.answer(s.request()["serial"].toInt(),{1}));
            const int serial=s.request()["serial"].toInt();
            QVERIFY(s.request()["cancelable"].toBool());
            const auto zones=s.request()["options"].toList();
            QCOMPARE(zones.size(),3);
            QCOMPARE(zones[1].toMap()["sequence"].toInt(),3);
            QCOMPARE(zones[1].toMap()["location"].toInt(),8);
            if(msg==16)s.setChainMode(1);
            s.cancelRequest(serial);
            QCOMPARE(sent.size(),0);
            QCOMPARE(s.request()["message"].toInt(),msg);
            QCOMPARE(s.request()["options"],original);
            QVERIFY(s.answer(s.request()["serial"].toInt(),{1}));
            QVERIFY(!s.answer(serial,{1}));
            QVERIFY(s.answer(s.request()["serial"].toInt(),{1}));
            QCOMPARE(sent.size(),1);
            QCOMPARE(sent[0][1].toByteArray(),wire::integer(msg==11?0x10005:msg==10?0x10000:1));
            // 同序号的怪兽区不能复用魔陷区的预选。
            peer->write(wire::packet(1,QByteArray::fromHex("02030164000000"))
                +wire::packet(1,QByteArray::fromHex(msg==10?"120101f7ffffff":"120101fff7ffff")));
            if(msg==10) {
                QTRY_COMPARE(s.request()["message"].toInt(),18);
                QCOMPARE(sent.size(),1);
                QVERIFY(!s.request()["cancelable"].toBool());
            } else {
                QTRY_COMPARE(sent.size(),2);
                QCOMPARE(sent[1][1].toByteArray(),QByteArray::fromHex("010803"));
                QVERIFY(s.request().isEmpty());
            }
        }
    }
    void handActivationDistinguishesSpellsAndHandEffects() {
        struct Case {quint32 type,description;QString script;QList<int> zones;};
        const Case cases[]={
            {0x1000021,1160,{}, {0,4}}, // 在灵摆区域发动
            {0x1000021,1600,{}, {}},  // 同一张灵摆怪兽的手牌效果
            {0x80002,0,{}, {}},       // 场地魔法
            {4,1600,{}, {0,1,2,3,4}},
            {2,0,"e1:SetProperty(EFFECT_FLAG_LIMIT_ZONE)",{}},
            {2,1600,"e2:SetRange(LOCATION_HAND)",{}}
        };
        for(const auto& c:cases) {
            QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
            s.cardType=[&](quint32){return c.type;};
            s.materialInfo=[&](quint32)->QVariantMap{return {{"script",c.script}};};
            QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
            QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
            auto command=QByteArray::fromHex("0b0000000000000164000000000200");
            wire::u32(command,c.description);command.append(3,'\0');
            peer->write(room(0)+wire::packet(1,start())+wire::packet(1,draw(0,100))+wire::packet(1,command));
            QTRY_COMPARE(s.request()["message"].toInt(),11);
            QSignalSpy sent(&s,&DuelSession::packetSent);
            QVERIFY(s.answer(s.request()["serial"].toInt(),{0}));
            QCOMPARE(sent.size(),c.zones.isEmpty()?1:0);
            QList<int> zones;
            for(const auto& option:s.request()["options"].toList())zones.append(option.toMap()["sequence"].toInt());
            QCOMPARE(zones,c.zones);
        }
    }
    void monsterSetWaitsForPlaceAndChecksServerPrompt() {
        for(int scenario=0;scenario<5;++scenario) {
            QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
            s.materialInfo=[scenario](quint32)->QVariantMap{return {{"level",scenario==4?6:3}};};
            QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
            QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
            const auto idle=QByteArray::fromHex("0b0000000001640000000002000000000100");
            peer->write(room(0)+wire::packet(1,start())+wire::packet(1,draw(0,100))
                +wire::packet(1,move(0,0,0,0,4,1,1,200))+wire::packet(1,QByteArray::fromHex("3804000000"))
                +wire::packet(1,idle));
            QTRY_COMPARE(s.request()["message"].toInt(),11);
            QSignalSpy sent(&s,&DuelSession::packetSent);
            const int first=s.request()["serial"].toInt();
            QVERIFY(s.answer(first,{0}));
            if(scenario==4) {
                QCOMPARE(sent.size(),1);QVERIFY(s.request().isEmpty());continue;
            }
            QCOMPARE(s.request()["message"].toInt(),18);
            QVERIFY(s.request()["cancelable"].toBool());
            QCOMPARE(s.request()["options"].toList().size(),3);
            const int draft=s.request()["serial"].toInt();
            s.cancelRequest(draft);
            QCOMPARE(sent.size(),0);
            QCOMPARE(s.request()["message"].toInt(),11);
            QVERIFY(!s.answer(first,{0}));
            QVERIFY(s.answer(s.request()["serial"].toInt(),{0}));
            QVERIFY(!s.answer(draft,{1}));
            QVERIFY(s.answer(s.request()["serial"].toInt(),{1}));
            QCOMPARE(sent.size(),1);
            QCOMPARE(sent[0][1].toByteArray(),wire::integer(3));
            const auto hint=QByteArray::fromHex(scenario==2?"02030065000000":"02030064000000");
            const auto place=QByteArray::fromHex(scenario==1?"120001eeffffff":"120001e6ffffff");
            peer->write(wire::packet(1,hint)+wire::packet(1,place));
            if(scenario==0 || scenario==3) {
                QTRY_COMPARE(sent.size(),2);
                QCOMPARE(sent[1][1].toByteArray(),QByteArray::fromHex("000403"));
                QVERIFY(s.request().isEmpty());
                if(!scenario)continue;
                peer->write(wire::packet(1,QByteArray::fromHex("01")));
            }
            QTRY_COMPARE(s.request()["message"].toInt(),18);
            QVERIFY(!s.request()["cancelable"].toBool());
            QCOMPARE(sent.size(),scenario==3?2:1);
        }
    }
    void batchEndPhaseFieldClearKeepsSlotsAndGraveOrder() {
        QList<QByteArray> frames{start(),move(0,1,39,0,4,2,4,101),move(1,1,39,1,8,3,8,102),
            move(0,1,38,0,8,0,1,103),move(1,1,38,1,4,1,1,104),move(0,1,37,0,4,4,1,105),
            QByteArray::fromHex("290002")};
        const int begin=frames.size();
        frames<<move(0,4,2,0,16,0,1,101)<<move(1,8,3,1,16,0,1,102)
              <<move(0,8,0,0,16,1,1,103)<<move(1,4,1,1,16,1,1,104);
        for(int i=begin;i<frames.size();++i)frames[i][13]=1;
        frames<<move(0,4,4,0,16,2,1,105);
        DuelSession s;
        QVERIFY(s.loadReplay(replayCache(frames)));
        for(int i=1;i<begin;++i)s.stepReplay();
        QSignalSpy events(&s,&DuelSession::animationRequested);
        s.stepReplay();
        QCOMPARE(s.replayPosition(),begin+4);
        QCOMPARE(events.size(),4);
        for(int i=0;i<4;++i) {
            const auto event=events[i][0].toMap(),from=event["from"].toMap(),to=event["to"].toMap();
            QCOMPARE(from["player"].toInt(),i%2);
            QCOMPARE(from["location"].toInt(),int(frames[begin+i][6]));
            QCOMPARE(from["sequence"].toInt(),int(frames[begin+i][7]));
            QCOMPARE(from["position"].toInt(),int(frames[1+i][12]));
            QVERIFY(!from.contains("count"));
            QCOMPARE(to["location"].toInt(),16);
            QCOMPARE(to["sequence"].toInt(),i/2);
            QCOMPARE(event["departure"].toString(),QStringLiteral("destroy"));
            QCOMPARE(event["delay"].toInt(),36*i);
            QCOMPARE(event["duration"].toInt(),167);
            const auto grave=s.state().scene()[i%2?"opponentGrave":"ownGrave"].toList();
            QCOMPARE(grave.size(),2);
            QCOMPARE(grave[i/2].toMap()["code"].toInt(),101+i);
        }
        s.seekReplay(begin);events.clear();s.stepReplay();
        QCOMPARE(s.replayPosition(),begin+1);QCOMPARE(events.size(),1);
    }
    void replayDrawUsesPhysicalZonesAfterPerspectiveSwitch() {
        DuelSession s;
        QVERIFY(s.loadReplay(replayCache({start(),draw(0,89631139),draw(0,14558127)})));
        s.playReplay(false);
        s.seekReplay(2);
        s.swapReplayView();
        QSignalSpy events(&s,&DuelSession::animationRequested);
        s.stepReplay();
        QCOMPARE(events.size(),2);
        const auto drawEvent=events[0][0].toMap(),shift=events[1][0].toMap();
        QCOMPARE(drawEvent["from"].toMap()["player"].toInt(),1);
        QCOMPARE(drawEvent["from"].toMap()["count"].toInt(),39);
        QCOMPARE(drawEvent["to"].toMap()["sequence"].toInt(),1);
        QCOMPARE(drawEvent["card"].toMap()["code"].toUInt(),14558127u);
        QCOMPARE(shift["from"].toMap()["count"].toInt(),1);
        QCOMPARE(shift["card"].toMap()["code"].toUInt(),89631139u);
    }
    void cardMotionWaitsForDisplayedFrame_data() {
        QTest::addColumn<QByteArray>("message");
        QTest::addColumn<QString>("motion");
        QTest::newRow("draw") << draw(0,89631139) << QString("move");
        auto multiple=draw(0,89631139);multiple[2]=3;
        wire::u32(multiple,14558127);wire::u32(multiple,89631139);
        QTest::newRow("multi-draw") << multiple << QString("move");
        QByteArray swap=QByteArray::fromHex("210002");
        wire::u32(swap,14558127);wire::u32(swap,89631139);
        QTest::newRow("own-hand") << swap << QString("move");
        QTest::newRow("opponent-hand") << shuffleHand(1,2) << QString("shuffleHand");
        QByteArray turn(1,char(53));wire::u32(turn,89631139);turn+=QByteArray::fromHex("0004000104");
        QTest::newRow("position") << turn << QString("position");
        QTest::newRow("grave-target") << QByteArray::fromHex("530100100000") << QString("target");
        QTest::newRow("to-grave") << move(0,2,0,0,16,0,1,89631139) << QString("move");
    }
    void cardMotionWaitsForDisplayedFrame() {
        QFETCH(QByteArray,message);
        QFETCH(QString,motion);
        DuelSession s;s.setPresentationEnabled(true);
        const auto cache=[](QByteArray bytes,const QList<QByteArray>& frames) {
            for(const auto& frame:frames){wire::u32(bytes,frame.size());bytes+=frame;}
            return bytes;
        };
        QVERIFY(s.loadPractice(cache("YQPR1\n",{start(),draw(0,89631139),draw(0,14558127),
            draw(1,0),draw(1,0),move(0,1,37,0,4,0,1,89631139),move(0,1,36,0,16,0,1,14558127)}),true));
        int duration=0;
        connect(&s,&DuelSession::animationRequested,&s,[&](const QVariantMap& event) {
            if(event["kind"]!=motion)return;
            duration=qMax(duration,event["duration"].toInt()+event["delay"].toInt());
            s.setAnimationBusy(true);
        });
        QSignalSpy scenes(&s,&DuelSession::stateChanged);
        QVERIFY(s.loadPractice(cache("YQPD1\n",{message,QByteArray::fromHex("06000104000000"),
            QByteArray::fromHex("120001fdffffff")}),false));
        QVERIFY(duration>0);
        // 模拟渲染晚两帧，下一次场面同步不得抢在实体卡落位前。
        QTest::qWait(duration+45);
        QCOMPARE(scenes.size(),1);
        QVERIFY(s.request().isEmpty());
        s.setAnimationBusy(false);
        QTRY_COMPARE(s.request()["message"].toInt(),18);
        QCOMPARE(scenes.size(),2);
    }
    void summonLandingRefreshesOnceBeforeNextPlacement() {
        DuelSession s;
        s.setPresentationEnabled(true);
        QByteArray initial="YQPR1\n";
        wire::u32(initial,start().size());initial+=start();
        QVERIFY(s.loadPractice(initial,true));
        QSignalSpy scenes(&s,&DuelSession::stateChanged),events(&s,&DuelSession::animationRequested);
        connect(&s,&DuelSession::animationRequested,&s,[&](const QVariantMap& event) {
            if(event["kind"]=="move")s.setAnimationBusy(true);
        });
        // 增速者连续特召。飞牌后依次同步卡组和怪兽区，再询问下一张的落点。
        QByteArray summon(1,char(62));wire::u32(summon,63977008);summon+=QByteArray::fromHex("00040004");
        QByteArray delta="YQPD1\n";
        for(const auto& frame:{move(0,1,39,0,4,0,4,63977008),QByteArray::fromHex("06000104000000"),
                QByteArray::fromHex("0600040c0000000001000014050000"),summon,
                QByteArray::fromHex("02030000000000"),QByteArray::fromHex("120001fdffffff")}) {
            wire::u32(delta,frame.size());delta+=frame;
        }
        QVERIFY(s.loadPractice(delta,false));
        QCOMPARE(events.size(),1);
        QTest::qWait(events.first()[0].toMap()["duration"].toInt()+35);
        QVERIFY(s.request().isEmpty());
        QCOMPARE(scenes.size(),1);
        s.setAnimationBusy(false);
        QTRY_COMPARE(s.request()["message"].toInt(),18);
        QCOMPARE(scenes.size(),2);
        QCOMPARE(events.size(),2);
        const auto cue=events.last()[0].toMap();
        QCOMPARE(cue["style"].toString(),QString("special"));
        QCOMPARE(cue["card"].toMap()["attack"].toInt(),1300);
        QCOMPARE(s.request()["options"].toList().first().toMap()["sequence"].toInt(),1);
    }
    void finalSummonAndShuffleShareLandingFrame() {
        DuelSession s;s.setPresentationEnabled(true);
        QSignalSpy info(&s,&DuelSession::infoChanged);
        const auto cache=[](QByteArray bytes,const QList<QByteArray>& frames) {
            for(const auto& frame:frames){wire::u32(bytes,frame.size());bytes+=frame;}
            return bytes;
        };
        QVERIFY(s.loadPractice(cache("YQPR1\n",{start(),QByteArray::fromHex("2800")}),true));
        QVERIFY(!info.isEmpty());
        info.clear();
        QSignalSpy sounds(&s,&DuelSession::soundRequested);
        QStringList order;
        connect(&s,&DuelSession::stateChanged,&s,[&]{order.append("scene");});
        int shuffleDuration=0;
        connect(&s,&DuelSession::animationRequested,&s,[&](const QVariantMap& event) {
            order.append(event["kind"].toString());
            if(event["kind"]=="shuffle") {
                shuffleDuration=event["duration"].toInt();
                s.setAnimationBusy(true);
            }
        });
        QByteArray summon(1,char(62));wire::u32(summon,37799519);summon+=QByteArray::fromHex("00040304");
        QVERIFY(s.loadPractice(cache("YQPD1\n",{move(0,1,39,0,4,3,4,37799519),summon,
            QByteArray::fromHex("3f"),QByteArray::fromHex("2000"),QByteArray::fromHex("120001fdffffff")}),false));
        QTRY_VERIFY(shuffleDuration>0);
        QTest::qWait(shuffleDuration+35);
        QVERIFY(s.request().isEmpty());
        s.setAnimationBusy(false);
        QTRY_COMPARE(s.request()["message"].toInt(),18);
        QCOMPARE(sounds.size(),2);
        QCOMPARE(sounds.first().first().toString(),QString("specialsummon"));
        QCOMPARE(sounds.last().first().toString(),QString("shuffle"));
        QCOMPARE(s.duelHistory().last().toMap()["kind"].toString(),QString("summon"));
        QVERIFY(!s.duelHistory().last().toMap()["pending"].toBool());
        QCOMPARE(order,QStringList({"scene","move","scene","localCue","shuffle"}));
        QCOMPARE(info.size(),0);
    }
    void landingWithoutRenderCallbackStillShufflesOnce() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession s;s.setPresentationEnabled(true);
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());
        auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start()));QTRY_VERIFY(s.state().started);
        QSignalSpy events(&s,&DuelSession::animationRequested),scenes(&s,&DuelSession::stateChanged);
        s.setAnimationBusy(true);
        peer->write(wire::packet(1,move(0,1,39,0,4,0,4,63977008))
            +wire::packet(1,QByteArray::fromHex("3f"))+wire::packet(1,QByteArray::fromHex("2000"))+wire::packet(3,{}));
        QTRY_VERIFY_WITH_TIMEOUT(!s.request().isEmpty(),2000);
        QCOMPARE(events.size(),2);
        QCOMPARE(events.last()[0].toMap()["kind"].toString(),QString("shuffle"));
        QCOMPARE(scenes.size(),2);
    }
    void batchBanishStopsAtInput() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());
        auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start()));QTRY_VERIFY(s.state().started);
        s.setPresentationEnabled(true);
        QSignalSpy events(&s,&DuelSession::animationRequested),sounds(&s,&DuelSession::soundRequested);
        QByteArray batch;
        for(int i=0;i<10;++i)batch+=wire::packet(1,move(0,1,39-i,0,32,i,8,0));
        peer->write(batch+wire::packet(3,{}));
        QTRY_COMPARE(events.size(),10);
        QCOMPARE(sounds.size(),1);
        QCOMPARE(sounds.first()[0].toString(),QStringLiteral("banished"));
        QVERIFY(s.request().isEmpty());
        for(const auto& args:events)QCOMPARE(args[0].toMap()["card"].toMap()["code"].toInt(),0);
        QTRY_VERIFY(!s.request().isEmpty());
        QCOMPARE(s.state().scene()["ownBanished"].toList().size(),10);
    }
    void batchDiscardUsesOriginalSlotsAndDrawsSeparately() {
        QByteArray draws=QByteArray::fromHex("5a0005");
        for(int i=0;i<5;++i)wire::u32(draws,100+i);
        QList<QByteArray> frames{start(),draws};
        for(int i=0;i<4;++i)frames.append(move(0,2,0,0,16,i,1,100+i));
        frames.append(draw(0,200));
        DuelSession s;
        QVERIFY(s.loadReplay(replayCache(frames)));
        s.stepReplay();
        const auto hand=s.state().scene()["ownHand"].toList();
        QSignalSpy events(&s,&DuelSession::animationRequested);
        s.stepReplay();
        QCOMPARE(s.replayPosition(),6);
        QCOMPARE(events.size(),5); // 留在手里的那张只让位一次
        for(int i=0;i<5;++i) {
            const auto event=events[i][0].toMap();
            QCOMPARE(event["from"].toMap()["count"].toInt(),5);
            QCOMPARE(event["from"].toMap()["sequence"].toInt(),i);
            QCOMPARE(event["card"].toMap()["instance"],hand[i].toMap()["instance"]);
            QCOMPARE(event["to"].toMap()["location"].toInt(),i==4?2:16);
        }
        QCOMPARE(s.state().scene()["ownHand"].toList().size(),1);
        s.stepReplay();
        QCOMPARE(s.state().scene()["ownHand"].toList().size(),2);
    }
    void replaySkipsInternalHintsButKeepsVisibleSelections() {
        const auto hint=QByteArray::fromHex("02030001000000"),description=QByteArray::fromHex("02010001000000");
        const auto turn=QByteArray::fromHex("2800"),selection=QByteArray::fromHex("02090002000000");
        const auto cache=replayCache({start(),hint,description,turn,description,description,hint,
                                     draw(0,89631139),hint,selection,hint});
        DuelSession s;QVERIFY(s.loadReplay(cache));s.playReplay(false);
        QCOMPARE(s.replayLength(),4);
        s.stepReplay();QCOMPARE(s.replayPosition(),2);QCOMPARE(s.state().turn,1);
        s.stepReplay();QCOMPARE(s.replayPosition(),3);QCOMPARE(s.state().scene()["ownHand"].toList().size(),1);
        QSignalSpy events(&s,&DuelSession::animationRequested);
        s.stepReplay();QCOMPARE(s.replayPosition(),4);
        QCOMPARE(events.size(),1);QCOMPARE(events.first()[0].toMap()["kind"].toString(),QString("banner"));
        s.seekReplayTurn(1);QCOMPARE(s.replayPosition(),2);
        s.seekReplay(3);QCOMPARE(s.state().scene()["ownHand"].toList().size(),1);
        QVERIFY(s.prepareVideoRange(3,3,0));
        QCOMPARE(s.replayPosition(),2);QVERIFY(s.advanceVideoStep()>0);
        QCOMPARE(s.replayPosition(),3);QCOMPARE(s.advanceVideoStep(),-1);
        DuelSession single;QVERIFY(single.loadReplay(replayCache({start(),hint,description})));
        QCOMPARE(single.replayLength(),1);QVERIFY(!single.replayPlaying());
    }
    void hiddenReplayHintsSeparateMoveBatches() {
        QList<QByteArray> frames{start()};
        for(int i=0;i<6;++i) {
            if(i==3)frames.append(QByteArray::fromHex("02030001000000"));
            frames.append(move(0,1,39-i,0,16,i,1,100+i));
        }
        DuelSession s;QVERIFY(s.loadReplay(replayCache(frames)));
        QCOMPARE(s.replayLength(),7);
        s.stepReplay();QCOMPARE(s.replayPosition(),4);
        QCOMPARE(s.state().scene()["ownGrave"].toList().size(),3);
        s.stepReplay();QCOMPARE(s.replayPosition(),7);
        QCOMPARE(s.state().scene()["ownGrave"].toList().size(),6);
    }
    void replayClipUsesInclusiveStepsAndFrameTime() {
        DuelSession s;
        s.setReplaySpeed(1.5);
        QCOMPARE(s.replaySpeed(),1.5);
        const auto hint=QByteArray::fromHex("02030001000000");
        QList<QByteArray> frames{start(),draw(0,89631139),hint,QByteArray::fromHex("2800")};
        for(int i=0;i<5;++i)frames.append(move(0,1,38-i,0,16,i,1,100+i));
        QVERIFY(s.loadReplay(replayCache(frames)));
        QCOMPARE(s.replayLength(),8);
        QVERIFY(!s.prepareVideoRange(0,2,1));
        QVERIFY(!s.prepareVideoRange(4,3,1));
        QVERIFY(!s.prepareVideoRange(1,9,1));
        QVERIFY(s.prepareVideoRange(3,6,1));
        QCOMPARE(s.replayPosition(),2);
        QCOMPARE(s.replayPerspective(),1);
        QCOMPARE(s.replayLength(),6);
        QCOMPARE(s.state().scene()["opponentHand"].toList().size(),1);
        QCOMPARE(s.advanceVideoStep(),qRound(160/1.5));
        QCOMPARE(s.state().turn,1);
        QCOMPARE(s.replayPosition(),3);
        s.setPresentationEnabled(true);
        s.setAnimationBusy(true);
        QCOMPARE(s.advanceVideoStep(),0);
        s.setAnimationBusy(false);
        QTest::qWait(30);
        QCOMPARE(s.replayPosition(),3);
        QSignalSpy events(&s,&DuelSession::animationRequested);
        QVERIFY(s.advanceVideoStep()>0);
        QCOMPARE(events.size(),3);
        QCOMPARE(s.replayPosition(),6);
        QCOMPARE(s.state().scene()["opponentGrave"].toList().size(),3);
        QCOMPARE(s.advanceVideoStep(),-1);
        QVERIFY(s.prepareVideoRange(2,2,0));
        QCOMPARE(s.advanceVideoStep(),qRound(167/1.5));
        QCOMPARE(s.replayPosition(),2);
        QCOMPARE(s.advanceVideoStep(),-1);
    }
    void replaySpeedScalesAllPresentations() {
        QByteArray hint=QByteArray::fromHex("020a00");wire::u32(hint,89631139);
        QByteArray draws=QByteArray::fromHex("5a0002");wire::u32(draws,89631139);wire::u32(draws,89631139);
        for(double speed:{0.5,1.0,1.5,2.0,4.0}) {
            DuelSession s;s.setReplaySpeed(speed);
            QSignalSpy animations(&s,&DuelSession::animationRequested);
            QVERIFY(s.loadReplay(replayCache({start(),hint,QByteArray::fromHex("290400"),draws,
                QByteArray::fromHex("5b00b0040000"),QByteArray::fromHex("5e00401f0000")})));
            s.playReplay(false);
            while(s.replayPosition()<s.replayLength())s.stepReplay();
            const QList<int> normal{500,500,400,167,167,383,167};
            QCOMPARE(animations.size(),normal.size());
            for(int i=0;i<normal.size();++i)
                QCOMPARE(animations[i][0].toMap()["duration"].toInt(),qRound(normal[i]/speed));
            QCOMPARE(animations[4][0].toMap()["delay"].toInt(),qRound(41/speed));
        }
    }
    void replayDeckPlacementTurnsOnlyPublicSpellsAndScalesWithSpeed() {
        for(double speed:{1.0,4.0}) {
            DuelSession s;s.setReplaySpeed(speed);
            QSignalSpy animations(&s,&DuelSession::animationRequested);
            QVERIFY(s.loadReplay(replayCache({start(),move(0,1,17,0,8,4,1,83764718),
                move(1,1,39,1,8,5,1,48179391),move(0,1,38,0,8,3,2,83764718),
                move(0,1,37,0,4,2,1,89631139)})));
            s.playReplay(false);
            animations.clear();
            while(s.replayPosition()<s.replayLength())s.stepReplay();
            QCOMPARE(animations.size(),4);
            for(int i=0;i<4;++i) {
                const auto event=animations[i][0].toMap();
                QCOMPARE(event["deckPlacement"].toBool(),i<2);
                QCOMPARE(event["duration"].toInt(),qRound(167/speed));
                if(i<2)QCOMPARE(event["from"].toMap()["count"].toInt(),40);
            }
        }
    }
    void replayHandsReorderFaceUpFromEitherView() {
        for(int player:{0,1})for(double speed:{1.0,4.0}) {
            DuelSession s;s.setReplaySpeed(speed);
            QByteArray shuffle;wire::u8(shuffle,33);wire::u8(shuffle,player);wire::u8(shuffle,3);
            for(auto code:{89631139u,10045474u,89631139u})wire::u32(shuffle,code);
            QVERIFY(s.loadReplay(replayCache({start(),draw(player,89631139),draw(player,89631139),
                move(player,1,37,player,2,2,1,10045474),confirmHand(player,2,10045474),shuffle,shuffle})));
            s.playReplay(false);
            if(player)s.swapReplayView();
            s.seekReplay(5);
            QSignalSpy events(&s,&DuelSession::animationRequested);
            s.stepReplay();
            QCOMPARE(events.size(),2);
            const auto hand=s.state().scene()["ownHand"].toList();
            for(int i=0;i<2;++i) {
                const auto event=events[i][0].toMap();
                QCOMPARE(event["kind"].toString(),QStringLiteral("move"));
                QCOMPARE(event["moreMoves"].toBool(),i==0);
                QCOMPARE(event["duration"].toInt(),qRound(167/speed));
                QCOMPARE(event["from"].toMap()["sequence"].toInt(),2-i);
                QCOMPARE(event["to"].toMap()["sequence"].toInt(),1+i);
                QCOMPARE(event["fromCard"].toMap()["code"],event["card"].toMap()["code"]);
                QVERIFY(event["fromCard"].toMap()["known"].toBool());
                QCOMPARE(event["card"].toMap()["instance"],hand[i+1].toMap()["instance"]);
            }
            events.clear();s.stepReplay();
            QVERIFY(events.isEmpty()); // 顺序没变，重复洗手消息不能产生额外闪烁。
            s.swapReplayView();s.seekReplay(5);s.stepReplay();
            QCOMPARE(events.size(),2);
            for(const auto& args:events) {
                const auto event=args[0].toMap();
                QCOMPARE(event["kind"].toString(),QStringLiteral("move"));
                QCOMPARE(event["from"].toMap()["player"].toInt(),1);
                QVERIFY(event["fromCard"].toMap()["known"].toBool());
                QCOMPARE(event["fromCard"].toMap()["code"],event["card"].toMap()["code"]);
                QVERIFY(event["from"].toMap()["sequence"]!=event["to"].toMap()["sequence"]);
            }
            events.clear();s.stepReplay();QVERIFY(events.isEmpty());
        }
    }
    void liveOpponentHandStillShufflesConcealed() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        QSignalSpy events(&s,&DuelSession::animationRequested);
        peer->write(room(0)+wire::packet(1,start())+wire::packet(1,draw(1,123))
            +wire::packet(1,draw(1,456))+wire::packet(1,shuffleHand(1,2))+wire::packet(1,QByteArray::fromHex("2800")));
        QTRY_COMPARE(s.state().turn,1);
        int count=0;
        for(const auto& args:events) {
            const auto event=args[0].toMap();
            if(event["kind"]!="shuffleHand")continue;
            ++count;
            QVERIFY(!event["fromCard"].toMap()["known"].toBool());
            QCOMPARE(event["from"].toMap()["sequence"],event["to"].toMap()["sequence"]);
        }
        QCOMPARE(count,2);
    }
    void handConfirmationDoesNotBlockOwnRevealedCard() {
        for(double speed:{1.0,4.0}) {
            DuelSession s;s.setReplaySpeed(speed);
            QSignalSpy events(&s,&DuelSession::animationRequested);
            QVERIFY(s.loadReplay(replayCache({start(),move(0,1,39,0,2,0,1,89631139),
                confirmHand(0,0,89631139),draw(1,0),confirmHand(1,0,89631139)})));
            s.playReplay(false);events.clear();
            while(s.replayPosition()<s.replayLength())s.stepReplay();
            QCOMPARE(events.size(),4);
            const auto arrival=events[0][0].toMap(),own=events[1][0].toMap(),other=events[3][0].toMap();
            QCOMPARE(arrival["duration"].toInt(),qRound(167/speed));
            QCOMPARE(own["style"].toString(),QStringLiteral("handShow"));
            QCOMPARE(own["hold"],QVariant(0));
            QCOMPARE(own["duration"].toInt(),qRound(150/speed));
            QCOMPARE(own["card"].toMap()["instance"],arrival["card"].toMap()["instance"]);
            QCOMPARE(other["kind"].toString(),QStringLiteral("reveal"));
            QCOMPARE(other["duration"].toInt(),qRound(367/speed));
        }
    }
    void activationRevealUsesInstancesAndDeclarationWindow() {
        for(int p:{0,1})for(double rate:{1.,4.}) {
            DuelSession s;s.setReplaySpeed(rate);
            const quint32 code=6609736;
            QByteArray announce(1,char(70));wire::u32(announce,code);
            for(int v:{p,2,0,0,p,2,0})wire::u8(announce,v);
            wire::u32(announce,code*16);wire::u8(announce,1);
            const auto other=confirmHand(p,1,code);
            QByteArray group=other;group[3]=2;group+=confirmHand(p,2,19535693).mid(4);
            QVERIFY(s.loadReplay(replayCache({start(),draw(p,code),draw(p,code),draw(p,19535693),announce,
                confirmHand(p,0,code),other,group,QByteArray::fromHex("4701"),other})));
            s.playReplay(false);
            QList<QVariantMap> shows;
            connect(&s,&DuelSession::animationRequested,this,[&](const QVariantMap& event){
                if(event["kind"]!="move")shows.append(event);
            });
            while(s.replayPosition()<s.replayLength())s.stepReplay();
            QCOMPARE(shows.size(),5);
            QVERIFY(shows[0]["handActivation"].toBool());
            QCOMPARE(shows[0]["duration"].toInt(),qRound(430/rate));
            QCOMPARE(shows[0]["hold"].toInt(),335);
            QCOMPARE(shows[0]["from"].toMap()["player"].toInt(),p);
            QCOMPARE(shows[1]["style"].toString(),QStringLiteral("activationReveal"));
            QCOMPARE(shows[1]["duration"].toInt(),qRound(680/rate));
            QCOMPARE(shows[1]["from"].toMap()["sequence"].toInt(),1);
            QVERIFY(shows[0]["card"].toMap()["instance"]!=shows[1]["card"].toMap()["instance"]);
            for(int i=2;i<5;++i) {
                QVERIFY(shows[i]["style"]!="activationReveal");
                QCOMPARE(shows[i]["kind"].toString(),p?QStringLiteral("reveal"):QStringLiteral("localCue"));
            }
        }
    }
    void movementStartsAtEachOriginalPileHeight() {
        QByteArray draws=QByteArray::fromHex("5a0003");
        for(int i=0;i<3;++i)wire::u32(draws,89631139);
        DuelSession s;
        QVERIFY(s.loadReplay(replayCache({start(),draws,move(0,64,14,0,4,0,1,89631139),
            move(0,4,0,0,16,0,1,89631139),move(0,16,0,0,32,0,1,89631139),move(0,32,0,0,1,37,8,0)})));
        s.playReplay(false);
        QList<int> heights;
        connect(&s,&DuelSession::animationRequested,this,[&](const QVariantMap& event){
            if(event["kind"]=="move")heights.append(event["from"].toMap()["count"].toInt());
        });
        while(s.replayPosition()<s.replayLength())s.stepReplay();
        QCOMPARE(heights,QList<int>({40,39,38,15,0,1,1}));
    }
    void defaultAnimationsUseTableTiming() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start()));QTRY_VERIFY(s.state().started);
        QSignalSpy animations(&s,&DuelSession::animationRequested);
        QByteArray position;wire::u8(position,53);wire::u32(position,89631139);position+=QByteArray::fromHex("0004000104");
        QByteArray attack=QByteArray::fromHex("6e0004000401000000");
        peer->write(wire::packet(1,move(0,1,39,0,4,0,1,89631139))+wire::packet(1,position)+wire::packet(1,attack)+wire::packet(1,QByteArray::fromHex("2000")));
        QTRY_VERIFY(animations.size()>=4);
        QMap<QString,int> durations;for(const auto& args:animations){const auto event=args[0].toMap();durations[event["kind"].toString()]=event["duration"].toInt();}
        QCOMPARE(durations["move"],167);QCOMPARE(durations["position"],167);QCOMPARE(durations["attack"],220);
        QCOMPARE(durations["shuffle"],240);
        QCOMPARE(animations.last()[0].toMap().value("hold",-1).toInt(),0);
    }
    void targetsFollowMessageOrderAcrossZones() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        QByteArray setup=room(0)+wire::packet(1,start());
        for(int i=0;i<5;++i)setup+=wire::packet(1,move(0,1,39-i,0,i<3?4:16,i<3?i:i-3,1,100+i));
        peer->write(setup);QTRY_COMPARE(s.state().zoneSize(0,16),2);
        s.setPresentationEnabled(true);
        QSignalSpy events(&s,&DuelSession::animationRequested);
        const auto field=QByteArray::fromHex("5303 00040000 00040100 00040200");
        const auto mixed=QByteArray::fromHex("5303 00100000 00040000 00100100");
        peer->write(wire::packet(1,field)+wire::packet(1,mixed));
        QTRY_COMPARE_WITH_TIMEOUT(events.size(),3,500);
        QTest::qWait(500);
        QCOMPARE(events.size(),3);
        QTRY_COMPARE_WITH_TIMEOUT(events.size(),6,1000);
        const QList<int> delays{0,400,800,0,560,960};
        for(int i=0;i<6;++i) {
            const auto hint=events[i][0].toMap();
            QVERIFY(hint["tableTarget"].toBool());
            QCOMPARE(hint["delay"].toInt(),delays[i]);
            QCOMPARE(hint["hold"].toInt(),120);
            QCOMPARE(hint["travel"].toInt(),i==3 || i==5?80:0);
            QCOMPARE(hint["duration"].toInt()-2*hint["travel"].toInt(),400);
        }
        QCOMPARE(events[3][0].toMap()["from"].toMap()["sequence"].toInt(),0);
        QCOMPARE(events[5][0].toMap()["from"].toMap()["sequence"].toInt(),1);
        peer->write(wire::packet(1,QByteArray::fromHex("530100100000")));
        QTRY_COMPARE(events.size(),7);
        const auto single=events.last()[0].toMap();
        QCOMPARE(single["delay"].toInt(),0);
        QCOMPARE(single["travel"].toInt(),80);
        QCOMPARE(single["duration"].toInt()-2*single["travel"].toInt(),400);
    }
    void tableResultReadingTimes() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start()));QTRY_VERIFY(s.state().started);
        QSignalSpy events(&s,&DuelSession::animationRequested);
        for(int count:{2,3,4,5,6}) {
            QByteArray reveal=QByteArray::fromHex("1e01");wire::u8(reveal,count);
            for(int i=0;i<count;++i) {
                wire::u32(reveal,100+i);wire::u8(reveal,1);wire::u8(reveal,1);wire::u8(reveal,39-i);
            }
            peer->write(wire::packet(1,reveal));
            QTRY_VERIFY(!events.isEmpty());
            const auto wave=events.takeLast().first().toMap();
            QCOMPARE(wave["kind"].toString(),QStringLiteral("deckReveal"));
            QCOMPARE(wave["duration"].toInt()-wave["open"].toInt(),count<=3?400:count<=5?500:600);
            events.clear();
        }
        peer->write(wire::packet(1,QByteArray::fromHex("830103010603"))+
                    wire::packet(1,QByteArray::fromHex("82010101"))+
                    wire::packet(1,QByteArray::fromHex("8201050101000001"))+
                    wire::packet(1,QByteArray::fromHex("02090102000000")));
        QTRY_COMPARE(events.size(),4);
        const auto dice=events.first()[0].toMap();
        QCOMPARE(dice["values"].toList(),QVariantList({1,6,3}));
        QCOMPARE(dice["settle"].toInt(),300);
        QCOMPARE(dice["duration"].toInt()-dice["settle"].toInt()-80,400);
        QCOMPARE(events[2][0].toMap()["text"].toString(),QStringLiteral("投掷硬币：正面 · 正面 · 反面 · 反面 · 正面"));
        for(int i:{1,2,3})QCOMPARE(events[i][0].toMap()["duration"].toInt(),680);
        // 含「已选择：」前缀的 22 字仍属短句，第 23 字起多留 200 毫秒。
        s.description=[](quint32 size){return QString(size,QChar(0x5361));};
        for(int size:{18,19,40}) {
            events.clear();
            peer->write(wire::packet(1,QByteArray::fromHex("020401")+wire::integer(size)));
            QTRY_COMPARE(events.size(),1);
            const auto selection=events.first()[0].toMap();
            QCOMPARE(selection["text"].toString().size(),size+4);
            QCOMPARE(selection["duration"].toInt()-100-180,size==18?400:600);
        }
    }
    void attackCollidesOnlyAtBattleCalculation() {
        const auto declare=QByteArray::fromHex("6e0004000101040001");
        const auto battle=QByteArray::fromHex("6f00040001")+QByteArray(9,0);
        DuelSession s;
        QVERIFY(s.loadReplay(replayCache({start(),move(0,1,39,0,4,0,1,89631139),
            move(1,1,39,1,4,0,1,46986414),move(1,1,38,1,4,2,4,14558127),
            declare,QByteArray::fromHex("70"),declare,
            battle+QByteArray::fromHex("01040204")+QByteArray(9,0),battle+QByteArray(13,0)})));
        s.playReplay(false);s.seekReplay(4);s.setReplaySpeed(2);
        QSignalSpy events(&s,&DuelSession::animationRequested),sounds(&s,&DuelSession::soundRequested);
        s.stepReplay();
        QVERIFY(s.info().contains("attackDeclaration"));
        s.stepReplay();
        QVERIFY(!s.info().contains("attackDeclaration"));
        QCOMPARE(events.size(),1);
        const auto cue=events.takeFirst().first().toMap();
        QCOMPARE(cue["collision"].toBool(),false);
        QCOMPARE(cue["defender"].toInt(),s.state().instanceAt(1,4,0));
        QVERIFY(sounds.isEmpty());
        s.stepReplay();
        QVERIFY(s.info().contains("attackDeclaration"));
        s.stepReplay();
        QVERIFY(!s.info().contains("attackDeclaration"));
        QCOMPARE(events.size(),2);
        const auto hit=events.last().first().toMap();
        QVERIFY(hit["collision"].toBool());
        QCOMPARE(hit["attacker"].toInt(),s.state().instanceAt(0,4,0));
        QCOMPARE(hit["defender"].toInt(),s.state().instanceAt(1,4,2));
        QCOMPARE(hit["to"].toMap()["position"].toInt(),4);
        QCOMPARE(hit["duration"].toInt(),180);
        QCOMPARE(sounds.size(),1);QCOMPARE(sounds.first().first().toString(),QStringLiteral("attack"));
        s.stepReplay();
        const auto direct=events.last().first().toMap();
        QVERIFY(direct["collision"].toBool());
        QCOMPARE(direct["defender"].toInt(),0);
        QCOMPARE(direct["to"].toMap()["player"].toInt(),1);
        QCOMPARE(direct["to"].toMap()["location"].toInt(),2);
        QCOMPARE(sounds.last().first().toString(),QStringLiteral("directattack"));
    }
    void attackDeclarationTracksParticipants() {
        DuelState state;
        state.apply(start());
        state.apply(move(0,1,39,0,4,0,1,89631139));
        state.apply(move(1,1,39,1,4,2,4,14558127));
        const auto declare=QByteArray::fromHex("6e0004000101040204");
        const auto direction=[&]{return state.info().value("attackDeclaration").toMap();};
        state.apply(declare);
        state.apply(QByteArray::fromHex("71")); // 进入伤害步骤，尚未计算伤害。
        QCOMPARE(direction()["to"].toMap()["sequence"].toInt(),2);
        state.perspectivePlayer=1;
        QCOMPARE(direction()["from"].toMap()["player"].toInt(),1);
        QCOMPARE(direction()["to"].toMap()["player"].toInt(),0);
        state.apply(QByteArray::fromHex("6e0004000100000000"));
        QCOMPARE(direction()["to"].toMap()["location"].toInt(),2);
        QCOMPARE(direction()["to"].toMap()["player"].toInt(),0);
        state.apply(QByteArray::fromHex("72"));
        QVERIFY(direction().isEmpty());
        state.apply(declare);
        state.apply(move(1,4,2,1,16,0,1,14558127));
        QVERIFY(direction().isEmpty());
        state.apply(declare); // 空格不能被误解为直攻。
        QVERIFY(direction().isEmpty());
        state.apply(QByteArray::fromHex("6e0004000100000000"));
        state.apply(QByteArray::fromHex("290001"));
        QVERIFY(direction().isEmpty());
    }
    void attackRollbackTracksDefendingMonsters() {
        DuelState state;
        state.apply(start(1));
        state.apply(move(0,1,39,0,4,0,1,89631139));
        state.apply(move(1,1,39,1,4,2,1,46986414));
        const auto declare=QByteArray::fromHex("6e0004000101040201");
        const auto other=move(1,1,38,1,4,3,1,14558127);
        const auto active=[&]{return state.info().contains("attackDeclaration");};
        state.apply(declare);
        state.apply(move(0,1,38,0,4,1,1,14558127)); // 攻击方增加怪兽
        state.apply(move(1,4,2,1,4,4,1,46986414)); // 同一只怪兽换格
        state.apply(QByteArray::fromHex("070104040c00000001000000aef4cc02")); // 刷新原怪兽
        state.apply(QByteArray::fromHex("03"));
        QCOMPARE(state.info()["attackDeclaration"].toMap()["to"].toMap()["sequence"].toInt(),4);
        state.apply(move(1,4,4,1,4,2,1,46986414));
        state.apply(other);
        QVERIFY(!active());
        state.apply(declare); // 重新选择原目标，随后另一只怪兽离场。
        QVERIFY(active());
        state.apply(move(1,4,3,1,16,0,1,14558127));
        QVERIFY(!active());
        state.apply(declare);
        state.apply(QByteArray::fromHex("070104050c00000001000000aef4cc02")); // 刷新补出另一只怪兽
        QVERIFY(!active());
        state.apply(declare);
        state.apply(QByteArray::fromHex("71")); // 伤害步骤不再回卷。
        state.apply(move(1,16,0,1,4,3,1,14558127));
        QVERIFY(active());
        state.apply(move(1,4,2,1,16,0,1,46986414));
        QVERIFY(!active());
    }
    void directAttackRollbackOnControlChange() {
        DuelState state;
        state.apply(start());
        state.apply(move(0,1,39,0,4,0,1,89631139));
        state.apply(move(0,1,38,0,4,1,1,14558127));
        state.apply(QByteArray::fromHex("6e0004000100000000"));
        QVERIFY(state.info().contains("attackDeclaration"));
        state.apply(move(0,4,1,1,4,1,1,14558127));
        QVERIFY(!state.info().contains("attackDeclaration"));
        state.apply(move(0,1,37,0,4,2,1,46986414));
        state.apply(move(1,1,39,1,4,3,1,14558127));
        state.apply(QByteArray::fromHex("6e0004000101040101"));
        QVERIFY(state.info().contains("attackDeclaration"));
        // 两侧交换非参战怪兽，防守方数量不变，但实例不同。
        state.apply(QByteArray::fromHex("37aef4cc0200040201af23de0001040301"));
        QVERIFY(!state.info().contains("attackDeclaration"));
    }
    void attackRollbackPromptCancelsDeclaration() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start())+wire::packet(1,move(0,1,39,0,4,0,1,89631139))
                    +wire::packet(1,QByteArray::fromHex("6e0004000100000000")));
        QTRY_VERIFY(s.info().contains("attackDeclaration"));
        peer->write(wire::packet(1,QByteArray::fromHex("0d001e000000")));
        QTRY_COMPARE(s.request()["message"].toInt(),13);
        QVERIFY(!s.info().contains("attackDeclaration"));
        QVERIFY(s.answer(s.request()["serial"].toInt(),{1})); // 不继续攻击
        QVERIFY(!s.info().contains("attackDeclaration"));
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
        QTRY_COMPARE(times.size(),10);QCOMPARE(players[0],0);QCOMPARE(players[5],1);
        QVERIFY(times[5]-times[0]>=195 && times[5]-times[0]<260);
        QCOMPARE(delays.mid(0,5),QList<int>({0,36,72,108,144}));QCOMPARE(delays.mid(5,5),delays.mid(0,5));
        for(int duration:durations)QCOMPARE(duration,167);
        QTest::qWait(100);QCOMPARE(s.state().turn,0); // 对方最后一张起飞后才进入回合。
        QTRY_COMPARE(s.state().turn,1);
        peer->write(wire::packet(1,draw(0,89631139))+wire::packet(1,draw(1,0)));
        QTRY_COMPARE(times.size(),12);
        // 单张仍飞完整 167 ms，下一条消息只等 50 ms。
        QVERIFY(times[11]-times[10]>=49 && times[11]-times[10]<95);
        QCOMPARE(durations[10],167);QCOMPARE(durations[11],167);
    }
    void fieldCuesAndTargetsScaleWithReplay() {
        const auto summon=QByteArray::fromHex("3ea3a9570500040001");
        const auto chain=QByteArray::fromHex("46a3a95705000400000004000000000001");
        for(double speed:{1.0,4.0}) {
            DuelSession s;s.drawSingleChain=true;s.setReplaySpeed(speed);
            QSignalSpy events(&s,&DuelSession::animationRequested);
            QVERIFY(s.loadReplay(replayCache({start(),move(0,1,39,0,4,0,1,89631139),summon,chain,
                QByteArray::fromHex("53020004000000040000"),QByteArray::fromHex("4801"),QByteArray::fromHex("4c01")})));
            s.playReplay(false);
            while(s.replayPosition()<s.replayLength())s.stepReplay();
            QCOMPARE(events.size(),8);
            for(int i:{2,3,7}) {
                const auto cue=events[i][0].toMap();
                QCOMPARE(cue["kind"].toString(),QStringLiteral("localCue"));
                QCOMPARE(cue["hold"].toInt(),0);
                QCOMPARE(cue["duration"].toInt(),qRound((i==2?200:160)/speed));
                QCOMPARE(cue["from"].toMap()["location"].toInt(),4);
            }
            QCOMPARE(events[4][0].toMap()["delay"].toInt(),0);
            QCOMPARE(events[4][0].toMap()["duration"].toInt(),qRound(500/speed));
            QCOMPARE(events[5][0].toMap()["delay"].toInt(),qRound(500/speed));
            QCOMPARE(events[6][0].toMap()["kind"].toString(),QStringLiteral("chainSolve"));
            QCOMPARE(events[6][0].toMap()["duration"].toInt(),qRound(125/speed));
        }
    }
    void targetTimingSeparatesFieldAndPiles() {
        for(double speed:{1.0,4.0}) {
            DuelSession s;s.setReplaySpeed(speed);
            QSignalSpy events(&s,&DuelSession::animationRequested);
            QVERIFY(s.loadReplay(replayCache({start(),move(0,1,39,0,16,0,1,100),
                move(0,1,38,0,16,1,1,101),move(1,1,39,1,32,0,1,102),
                move(1,1,38,1,8,0,8,103),draw(0,104),
                QByteArray::fromHex("5305 00100000 01200000 00100100 01080000 00020000")})));
            s.playReplay(false);
            while(s.replayPosition()<s.replayLength())s.stepReplay();
            QList<int> durations,delays;
            for(const auto& args:events) {
                const auto event=args[0].toMap();
                if(event["kind"]!="target")continue;
                durations.append(event["duration"].toInt());
                delays.append(event["delay"].toInt());
            }
            QCOMPARE(durations,QList<int>({qRound(200/speed),qRound(200/speed),qRound(200/speed),qRound(500/speed),qRound(150/speed)}));
            QCOMPARE(delays,QList<int>({0,qRound(30/speed),qRound(200/speed),qRound(90/speed),qRound(120/speed)}));
        }
    }
    void centralCardPresentationKeepsReadableDisplayCycle() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;s.quickAnimation=true;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start()));QTRY_VERIFY(s.state().started);s.setPresentationEnabled(true);
        QSignalSpy animations(&s,&DuelSession::animationRequested);QList<qint64> times;QElapsedTimer clock;clock.start();
        connect(&s,&DuelSession::animationRequested,this,[&](const QVariantMap& event){if(event["kind"]=="showCard")times.append(clock.elapsed());});
        QByteArray hint;wire::u8(hint,2);wire::u8(hint,10);wire::u8(hint,0);wire::u32(hint,89631139);
        peer->write(wire::packet(1,hint)+wire::packet(1,hint));
        QTRY_COMPARE(animations.size(),1);QCOMPARE(animations[0][0].toMap()["duration"].toInt(),650);
        QTest::qWait(60);QCOMPARE(animations.size(),1);
        QTRY_COMPARE(animations.size(),2);
        QCOMPARE(animations[1][0].toMap()["duration"].toInt(),650);
        QVERIFY(times[1]-times[0]>=135 && times[1]-times[0]<220);
        peer->write(wire::packet(1,draw(0,89631139))+wire::packet(1,QByteArray::fromHex("46a3a95705000200000002000000000001")));
        QTRY_COMPARE(times.size(),3);
        const auto hand=animations.last()[0].toMap(),normal=animations.first()[0].toMap();
        QVERIFY(hand["handActivation"].toBool());
        QCOMPARE(hand["duration"].toInt(),400);
        QCOMPARE(hand["hold"],normal["hold"]);
    }
    void saveNamedReplaysToLibrary() {
        QTemporaryDir dir;QVERIFY(dir.isValid());
        ClientController client;client.setManagedUserRoot(dir.path());
        auto& session=client.duelSession();
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        QVERIFY(session.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        const auto replay=[](int n){QByteArray data("yrp1");data.append(28,char(n));return data;};
        peer->write(room(0)+wire::packet(0x17,replay(1))+wire::packet(0x17,replay(2))+wire::packet(0x17,replay(3)));
        QTRY_COMPARE(session.unsavedReplayCount(),3);
        const auto games=session.replays();
        const auto save=[&](int n,const QString& name){
            return client.saveLocalReplay(games[n].toMap()["id"].toULongLong(),name);
        };
        session.leave();
        for(const auto& invalid:QStringList{"../outside","D:/escape","NUL","a:b","test.",".yrp",QString(252,'a')})
            QVERIFY(save(0,invalid).contains("error"));
        QVERIFY(client.saveLocalReplay(0,"test").contains("error"));
        QVERIFY(!QFileInfo::exists(dir.filePath("outside.yrp")));
        QCOMPARE(session.unsavedReplayCount(),3);
        const auto name=QStringLiteral("决赛 #1");
        QCOMPARE(save(1,"  "+name+".YRP  ")["name"].toString(),name);
        QCOMPARE(save(0,name)["name"].toString(),name+" (2)");
        const auto automatic=save(2,"  ")["name"].toString();
        QVERIFY(QDateTime::fromString(automatic,"yyyy-MM-dd HH-mm-ss").isValid());
        QCOMPARE(session.unsavedReplayCount(),0);QCOMPARE(client.replayFiles().size(),3);
        const auto read=[&](const QString& title){
            QFile f(dir.filePath("replay/"+title+".yrp"));return f.open(QIODevice::ReadOnly)?f.readAll():QByteArray();
        };
        QCOMPARE(read(name),replay(2));QCOMPARE(read(name+" (2)"),replay(1));QCOMPARE(read(automatic),replay(3));
        QVERIFY(!session.saveReplay(0,QUrl::fromLocalFile(dir.filePath("replay/"+name+".yrp"))));
        QCOMPARE(read(name),replay(2));
    }
    void replayEventsFollowRound_data() {
        QTest::addColumn<bool>("observer");
        QTest::newRow("player-manual")<<false;
        QTest::newRow("spectator-auto")<<true;
    }
    void replayEventsFollowRound() {
        QFETCH(bool,observer);
        QTemporaryDir dir;QVERIFY(dir.isValid());
        ClientController client;client.setManagedUserRoot(dir.path());client.setAutoSaveReplays(observer);
        auto& s=client.duelSession();
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"Alice","private-room",observer));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        QByteArray host(20,0);host[5]=1;host[6]=5;
        QByteArray packets=wire::packet(0x12,host)+wire::packet(0x13,QByteArray(1,observer?7:0))
            +wire::packet(0x20,wire::utf16("Alice",20)+char(0))+wire::packet(0x20,wire::utf16("Bob",20)+char(1));
        const auto privateHint=QByteArray::fromHex("02030044332211");
        for(int n:{1,2}) {
            const int view=n-1;
            packets+=wire::packet(0x15)+wire::packet(1,start((observer?16:0)|view))
                +wire::packet(1,draw(0,observer || view?0:1000+n))
                +wire::packet(1,draw(1,observer || !view?0:2000+n))
                +wire::packet(1,QByteArray::fromHex("2800"))+wire::packet(1,QByteArray::fromHex("290400"))
                +wire::packet(1,privateHint)+wire::packet(1,QByteArray::fromHex("0600020c00000001000000aabbcc11"))
                +wire::packet(1,QByteArray::fromHex("5b00")+wire::integer(n*100))
                +chatPacket(0,QString("round%1").arg(n))+chatPacket(8,"not-a-chat")
                +wire::packet(1,QByteArray::fromHex(n==1?"050001":"050102"));
            if(n==1)packets+=wire::packet(observer?8:7);
        }
        // G1 延迟，先收到 G2 和一次重发。无效的标准正文也不能消耗仍在排队的 G1。
        const auto second=wire::packet(0x17,compressedReplay(recordedGame(2,true)));
        peer->write(packets+second+second+wire::packet(0x17,recordedGame(1).left(84))+wire::packet(0x17,recordedGame(1)));
        QTRY_COMPARE(s.replays().size(),3);
        QCOMPARE(s.unsavedReplayCount(),observer?0:3);
        for(int n:{2,1}) {
            const int index=n==2?0:2;
            const auto entry=s.replays()[index].toMap();
            const auto name=QDateTime::fromSecsSinceEpoch(1700000000+n).toString("yyyy-MM-dd HH-mm-ss")+QString(" G%1").arg(n);
            if(!observer)QCOMPARE(client.saveLocalReplay(entry["id"].toULongLong(),{})["name"].toString(),name);
            const auto file=dir.filePath("replay/"+name+".yrp");
            QByteArray source;const auto setup=readReplaySetup(file,&source);
            QCOMPARE(setup.game.number,n);QCOMPARE(setup.chat.size(),1);
            QCOMPARE(setup.chat.first().toArray().last().toString(),QString("round%1").arg(n));
            QVERIFY(!source.contains("private-room"));QVERIFY(!source.contains("not-a-chat"));
            const auto cache=replayEventCache(file);QVERIFY(!cache.isEmpty());
            QVERIFY(!cache.contains(privateHint));QVERIFY(!cache.contains(QByteArray::fromHex("aabbcc11")));
            DuelSession view;QVERIFY(view.loadReplay(cache));view.playReplay(false);view.seekReplay(view.replayLength());
            QCOMPARE(view.state().winner,n-1);QCOMPARE(view.state().lp[0],8000-100*n);
            QCOMPARE(view.state().scene()["ownHand"].toList().first().toMap()["code"].toInt(),observer || n==2?0:1000+n);
            view.swapReplayView();
            QCOMPARE(setup.recordedWinner(),n-1);
            QCOMPARE(view.replayWinner(),n-1);
            view.seekReplay(view.replayLength()-1);
            QSignalSpy shown(&view,&DuelSession::animationRequested);
            view.stepReplay();
            QVERIFY(!shown.isEmpty());
            QCOMPARE(shown.last().first().toMap()["winnerName"].toString(),QString("Alice"));
            QCOMPARE(view.state().scene()["ownHand"].toList().first().toMap()["code"].toInt(),observer || n==1?0:2000+n);
            QCOMPARE(view.chatEntries().size(),1);
            const auto stripped=withoutReplayChat(source);
            QFile clean(dir.filePath("clean.yrp"));QVERIFY(clean.open(QIODevice::WriteOnly));
            QCOMPARE(clean.write(stripped),stripped.size());clean.close();
            QCOMPARE(readReplaySetup(clean.fileName()).game.number,n);
            const auto noChat=replayEventCache(clean.fileName());QVERIFY(!noChat.contains("round"));
            DuelSession video;QVERIFY(video.loadReplay(noChat));QVERIFY(!video.hasReplayChat());
            QVERIFY(video.prepareVideoRange(1,video.replayLength(),1));
            for(int step=0;step<video.replayLength();++step)QVERIFY(video.advanceVideoStep()>=0);
            QCOMPARE(video.state().winner,n-1);
        }
        client.setAutoSaveReplays(false);
    }
    void publicReplayFieldValues() {
        ReplayEvents events;
        events.record(start());events.record(draw(0,1001));events.record(draw(1,0));
        events.record(QByteArray::fromHex("2800"));
        events.record(move(0,2,0,0,4,1,1,1001));
        const auto sentinel=wire::integer(0x11223344);
        const auto record=[&](int slot,int pos,int code,int atk,int status) {
            QByteArray data=wire::integer(0x83103)+wire::integer(code);
            for(int n:{0,4,slot,pos})wire::u8(data,n);
            data+=wire::integer(atk)+sentinel+sentinel+wire::integer(status);
            return wire::integer(data.size()+4)+data;
        };
        // 整区刷新只更新第 2 格。下一步单卡刷新须在原步生效，不能增加播放步。
        events.record(QByteArray::fromHex("06000404000000")+record(1,1,1001,1000,9));
        events.record(QByteArray::fromHex("290400"));
        events.record(QByteArray::fromHex("07000401")+record(1,1,1001,1500,8));
        events.record(move(0,1,38,0,4,0,8,1001));
        events.record(QByteArray::fromHex("07000400")+record(0,8,1001,0x11223344,1));
        // 查询与已知实例、区域或表示形式不符时不能写入。
        events.record(QByteArray::fromHex("07000400")+record(0,1,1001,0x11223344,1));
        events.record(QByteArray::fromHex("07000401")+record(1,1,9999,0x11223344,1));
        events.record(QByteArray::fromHex("07000401")+record(1,8,1001,0x11223344,1));
        events.record(move(0,1,37,0,4,3,1,0));
        events.record(QByteArray::fromHex("07000403")+record(3,1,1001,0x11223344,1));
        events.record(QByteArray::fromHex("050001"));
        QTemporaryDir dir;QVERIFY(dir.isValid());QFile file(dir.filePath("field.yrp"));
        QVERIFY(file.open(QIODevice::WriteOnly));const auto bytes=attachReplayEvents(recordedGame(1),events);
        QCOMPARE(file.write(bytes),bytes.size());file.close();
        const auto cache=replayEventCache(file.fileName());QVERIFY(!cache.contains(sentinel));
        DuelSession s;QVERIFY(s.loadReplay(cache));QCOMPARE(s.replayLength(),9);
        auto card=[&](int slot) {return s.state().card(s.state().instanceAt(0,4,slot));};
        s.seekReplay(5);QCOMPARE(card(1)["attack"].toInt(),1000);QCOMPARE(card(1)["status"].toInt(),9);
        s.swapReplayView();s.stepReplay();QCOMPARE(card(1)["attack"].toInt(),1500);
        QCOMPARE(card(1)["status"].toInt(),8);
        s.seekReplay(8);QVERIFY(!card(0).contains("attack"));QCOMPARE(card(3)["code"].toUInt(),0u);
        QVERIFY(!card(3).contains("attack"));QCOMPARE(card(1)["attack"].toInt(),1500);
        QVERIFY(s.prepareVideoRange(5,6,1));QVERIFY(s.advanceVideoStep()>=0);QCOMPARE(card(1)["attack"].toInt(),1000);
        QVERIFY(s.advanceVideoStep()>=0);QCOMPARE(card(1)["status"].toInt(),8);QCOMPARE(card(1)["attack"].toInt(),1500);
    }
    void observerReplayForgetsHiddenHand() {
        ReplayEvents events;
        events.record(start(0x10));events.record(draw(0,0));events.record(draw(1,0));
        events.record(QByteArray::fromHex("2800"));
        QByteArray chain(1,70);wire::u32(chain,2001);
        chain+=QByteArray::fromHex("01020000010200");wire::u32(chain,0);wire::u8(chain,1);
        events.record(chain);events.record(QByteArray::fromHex("4701"));
        events.record(QByteArray::fromHex("06010210000000000000000000000000000000"));
        events.record(QByteArray::fromHex("4a"));
        const auto hiddenQuery=QByteArray::fromHex("070102000c0000000100000044332211");
        events.record(hiddenQuery);
        events.record(shuffleHand(1,1));events.record(QByteArray::fromHex("050001"));
        const auto source=attachReplayChat(recordedGame(1),{},{},QJsonObject{{"spectator",true}});
        QTemporaryDir dir;QVERIFY(dir.isValid());QFile file(dir.filePath("watch.yrp"));
        QVERIFY(file.open(QIODevice::WriteOnly));const auto bytes=attachReplayEvents(source,events);
        QCOMPARE(file.write(bytes),bytes.size());file.close();
        const auto cache=replayEventCache(file.fileName());QVERIFY(!cache.contains(hiddenQuery.last(4)));
        DuelSession s;QVERIFY(s.loadReplay(cache));QCOMPARE(s.replayLength(),9);
        auto known=[&] {return s.state().card(s.state().instanceAt(1,2,0)).value("code").toUInt();};
        s.seekReplay(5);QCOMPARE(known(),2001u);
        s.stepReplay();QCOMPARE(known(),0u);
        s.swapReplayView();s.seekReplay(8);QCOMPARE(known(),0u);
        s.seekReplay(5);QCOMPARE(known(),2001u);s.seekReplay(7);QCOMPARE(known(),0u);
    }
    void replayOutcomeAfterSideChange() {
        QTemporaryDir dir;QVERIFY(dir.isValid());
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession session;
        QVERIFY(session.join("127.0.0.1",server.serverPort(),"observer","",true));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(spectatorMatch()+wire::packet(1,start(16))+wire::packet(1,draw(0,0))
            +wire::packet(1,draw(1,0))+wire::packet(1,QByteArray::fromHex("2800"))+wire::packet(8)
            +wire::packet(1,QByteArray::fromHex("050103"))+wire::packet(0x17,recordedGame(1)));
        QTRY_COMPARE(session.replays().size(),1);
        const auto file=dir.filePath("timeout.yrp");
        QVERIFY(session.saveReplay(0,QUrl::fromLocalFile(file)));
        const auto setup=readReplaySetup(file);
        QCOMPARE(setup.recordedWinner(),1);
        QCOMPARE(setup.room["winReason"].toInt(-1),3);
        QVERIFY(replayEventCache(file).isEmpty());
    }
    void ambiguousReplayEventsStayUnbound() {
        QTemporaryDir dir;QVERIFY(dir.isValid());
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"observer","",true));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        const auto game=wire::packet(1,start(16))+wire::packet(1,draw(0,0))+wire::packet(1,draw(1,0))
            +wire::packet(1,QByteArray::fromHex("2800"))+wire::packet(1,QByteArray::fromHex("050001"));
        peer->write(spectatorMatch()+game+chatPacket(0,"G1")+wire::packet(8)+game+chatPacket(0,"G2")
            +wire::packet(0x17,recordedGame(1))+wire::packet(0x17,recordedGame(2)));
        QTRY_COMPARE(s.replays().size(),2);
        for(int i:{0,1}) {
            const auto file=dir.filePath(QString::number(i)+".yrp");
            QVERIFY(s.saveReplay(i,QUrl::fromLocalFile(file)));
            const auto setup=readReplaySetup(file);
            QCOMPARE(setup.seed,quint32(i+1));QCOMPARE(setup.game.number,i+1);
            QCOMPARE(setup.chat.size(),1);QCOMPARE(setup.chat.first().toArray().last().toString(),QString("G%1").arg(i+1));
            QVERIFY(replayEventCache(file).isEmpty());
            QCOMPARE(setup.recordedWinner(),-1);
            QVERIFY(!setup.room.contains("winReason"));
        }
    }
    void interruptedReplayStillPairsChat_data() {
        QTest::addColumn<bool>("reconnect");
        QTest::newRow("reconnect")<<true;
        QTest::newRow("observer-snapshot")<<false;
    }
    void interruptedReplayStillPairsChat() {
        QFETCH(bool,reconnect);
        QTemporaryDir dir;QVERIFY(dir.isValid());
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"Alice","",!reconnect));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        QByteArray host(20,0);host[5]=1;host[6]=5;
        const auto header=wire::packet(0x12,host)+wire::packet(0x13,QByteArray(1,reconnect?0:7))
            +wire::packet(0x20,wire::utf16("Alice",20)+char(0))+wire::packet(0x20,wire::utf16("Bob",20)+char(1));
        peer->write(header);QTRY_COMPARE(s.info()["opponentName"].toString(),"Bob");
        if(reconnect) {
            DeckList deck;deck.zones[0]={1001};QVERIFY(s.submitDeckData(deck.data()));
        }
        const auto turn=wire::packet(1,QByteArray::fromHex("2800")),win=wire::packet(1,QByteArray::fromHex("050001"));
        peer->write(wire::packet(0x15)+wire::packet(1,start(reconnect?0:16))+wire::packet(1,draw(0,reconnect?1001:0))
            +wire::packet(1,draw(1,0))+turn+chatPacket(0,"first"));
        QTRY_COMPARE(s.state().turn,1);
        QByteArray field=QByteArray::fromHex("a205");
        for(int p=0;p<2;++p) {
            wire::u32(field,8000);field.append(15,0);
            for(int count:{39,1,0,0,15,0})wire::u8(field,count);
        }
        wire::u8(field,0);
        if(reconnect) {
            peer->disconnectFromHost();QTRY_VERIFY(!s.joined() && s.canReconnect());
            QVERIFY(s.reconnectDuel());QTRY_VERIFY(server.hasPendingConnections());peer=server.nextPendingConnection();
            auto stub=start();stub.replace(11,8,QByteArray(8,0));
            peer->write(header+wire::packet(0x15)+wire::packet(1,stub)+turn+wire::packet(1,field)+wire::packet(0x30));
            QTRY_VERIFY(s.joined() && !s.reconnecting());
        } else peer->write(wire::packet(1,field));
        peer->write(win+wire::packet(reconnect?7:8)+wire::packet(0x15)+wire::packet(1,start(reconnect?1:17))
            +wire::packet(1,draw(0,0))+wire::packet(1,draw(1,reconnect?2002:0))+turn+chatPacket(1,"next")+win
            +wire::packet(0x17,recordedGame(1))+wire::packet(0x17,recordedGame(2,true)));
        QTRY_COMPARE(s.replays().size(),2);
        for(int i:{0,1}) {
            const auto file=dir.filePath(QString::number(i)+".yrp");
            QVERIFY(s.saveReplay(i,QUrl::fromLocalFile(file)));
            const auto setup=readReplaySetup(file);
            QCOMPARE(setup.game.number,i+1);QCOMPARE(setup.chat.size(),1);
            QCOMPARE(setup.chat.first().toArray().last().toString(),QString(i?"next":"first"));
            QCOMPARE(replayEventCache(file).isEmpty(),i==0);
        }
    }
    void matchReplayDelivery_data() {
        QTest::addColumn<bool>("batch");
        QTest::addColumn<bool>("spectator");
        QTest::newRow("one-at-a-time")<<false<<false;
        QTest::newRow("all-after-g3")<<true<<false;
        QTest::newRow("spectator-manual")<<false<<true;
        QTest::newRow("spectator-auto-after-g3")<<true<<true;
    }
    void matchReplayDelivery() {
        QFETCH(bool,batch);
        QFETCH(bool,spectator);
        QTemporaryDir dir;QVERIFY(dir.isValid());
        ClientController client;client.setManagedUserRoot(dir.path());client.setAutoSaveReplays(batch);
        auto& s=client.duelSession();
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester","",spectator));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        QByteArray settings(20,0);settings[5]=1;settings[6]=5;settings[18]=120;
        if(batch)s.markArenaDuel();
        QByteArray packets=wire::packet(0x12,settings)+wire::packet(0x13,QByteArray(1,spectator?7:0)),later;
        for(int n=1;n<=3;++n) {
            packets+=wire::packet(0x15,{})+wire::packet(1,start((spectator?0x10:0)|(n%2)));
            if(n!=2)packets+=wire::packet(0x19,QByteArray(2,0)+wire::utf16(QString("chat%1").arg(n),6));
            packets+=wire::packet(1,QByteArray::fromHex("050000"));
            QByteArray yrp="yrp1";
            for(int x:{0x1362,16,n,0,1700000000+n,0,0})wire::u32(yrp,x);
            yrp+=wire::utf16("first",20)+wire::utf16("second",20);
            for(int x:{8000,5,1,0,1,100+n,0,0,0})wire::u32(yrp,x);
            if(n==2)packets+=wire::packet(0x17,"bad");
            (batch?later:packets)+=wire::packet(0x17,yrp);
            if(n<3)packets+=wire::packet(spectator?8:7,{});
        }
        peer->write(packets+later);QTRY_COMPARE(s.replays().size(),3);
        QCOMPARE(s.unsavedReplayCount(),batch?0:3);
        QUuid match;
        for(int n:{3,1,2}) {
            const auto game=s.replays().at(n-1).toMap();
            QVERIFY(game["title"].toString().contains(QString("G%1").arg(n)));
            const auto name=QDateTime::fromSecsSinceEpoch(1700000000+n).toString("yyyy-MM-dd HH-mm-ss")+QString(" G%1").arg(n);
            if(!batch)QCOMPARE(client.saveLocalReplay(game["id"].toULongLong(),{})["name"].toString(),name);
            const auto setup=readReplaySetup(dir.filePath("replay/"+name+".yrp"));
            QCOMPARE(setup.origin,batch?ReplayOrigin::Arena:ReplayOrigin::Ordinary);
            QCOMPARE(game["title"].toString().contains(QStringLiteral("观战")),spectator);
            QCOMPARE(setup.room["spectator"].toBool(),spectator);
            QCOMPARE(setup.room["timeLimit"].toInt(),120);QCOMPARE(setup.room["duelRule"].toInt(),5);
            QCOMPARE(setup.room["game"].toInt(),n);QCOMPARE(setup.room["winner"].toInt(-1),0);
            if(match.isNull())match=setup.game.match;
            QVERIFY(!match.isNull());QCOMPARE(setup.game.match,match);QCOMPARE(setup.game.number,n);
            QCOMPARE(setup.chat.size(),n==2?0:1);
            if(n!=2)QCOMPARE(setup.chat.first().toArray().last().toString(),QString("chat%1").arg(n));
        }
        client.refreshReplays();
        auto& index=*static_cast<ReplayIndex*>(client.replayIndex());QTRY_VERIFY(!index.busy());
        QCOMPARE(index.rowCount(),1);QCOMPARE(index.matched(),3);
        QCOMPARE(index.get(0)["spectator"].toBool(),spectator);
        index.filter(QStringLiteral("观战"));QCOMPARE(index.matched(),spectator?3:0);
        index.filter("",QStringLiteral("观战"));QCOMPARE(index.matched(),spectator?3:0);
        index.filter("",batch?QStringLiteral("普通"):QStringLiteral("竞技"));QCOMPARE(index.matched(),0);
        index.filter("",batch?QStringLiteral("竞技"):QStringLiteral("普通"));QCOMPARE(index.matched(),3);
        index.filter("");
        QCOMPARE(index.get(0)["games"].toList(),QVariantList({1,2,3}));
        QCOMPARE(index.get(0)["game"].toInt(),1);
        index.selectGame(0,2);QCOMPARE(index.deck(0,0).zones[0].first(),102u);
        auto file=index.get(0)["file"].toUrl();
        QVERIFY(index.renameReplay(file,"final").isEmpty());
        index.filter("final");QCOMPARE(index.matched(),1);QCOMPARE(index.get(0)["game"].toInt(),2);
        index.filter("");QCOMPARE(index.get(0)["game"].toInt(),2);
        client.refreshReplays();QTRY_VERIFY(!index.busy());QCOMPARE(index.rowCount(),1);
        QCOMPARE(index.get(0)["name"].toString(),QString("final"));
        index.setRecycler([&](const QString& path){return QFile::rename(path,dir.filePath("removed.yrp"));});
        QVERIFY(index.deleteReplay(index.get(0)["file"].toUrl()).isEmpty());
        QCOMPARE(index.get(0)["games"].toList(),QVariantList({1,3}));
        QCOMPARE(index.get(0)["game"].toInt(),1);
        client.setAutoSaveReplays(false);
    }
    void autoSavePlayerAndSpectatorReplays() {
        QTemporaryDir dir;QVERIFY(dir.isValid());
        ClientController client;
        auto& session=client.duelSession();
        QSignalSpy warning(&client,&ClientController::libraryWarning);
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        QVERIFY(session.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        const auto replay=[](int n){return wire::packet(0x17,QByteArray("yrp1")+QByteArray(28,char(n)));};
        QVERIFY(!client.autoSaveReplays());
        peer->write(room(0)+replay(1));
        QTRY_COMPARE(session.unsavedReplayCount(),1);
        client.setAutoSaveReplays(true);
        // 暂时没有可写的录像库，保留录像供手动补存。
        peer->write(replay(2));
        QTRY_COMPARE(warning.count(),1);
        QCOMPARE(session.unsavedReplayCount(),2);
        client.setManagedUserRoot(dir.path());
        peer->write(wire::packet(0x17,"bad")+replay(3)+replay(4));
        QTRY_COMPARE(client.replayFiles().size(),2);
        QCOMPARE(session.replays().size(),4);
        QCOMPARE(session.unsavedReplayCount(),2);
        QVERIFY(session.replays()[2].toMap()["saved"].toBool());
        QVERIFY(session.replays()[3].toMap()["saved"].toBool());
        const auto failedId=session.replays()[1].toMap()["id"].toULongLong();
        QVERIFY(!client.saveLocalReplay(failedId,"retry").contains("error"));
        QCOMPARE(session.unsavedReplayCount(),1);
        peer->write(wire::packet(0x13,QByteArray(1,char(7)))+replay(5));
        QTRY_COMPARE(client.replayFiles().size(),4);
        QCOMPARE(session.unsavedReplayCount(),1);
        QVERIFY(session.replays()[4].toMap()["saved"].toBool());
        client.setAutoSaveReplays(false);
        peer->write(replay(6));
        QTRY_COMPARE(session.unsavedReplayCount(),2);
        QCOMPARE(client.replayFiles().size(),4);
        QCOMPARE(warning.count(),1);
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
    void journalTracksChainPublicCardsAndReplayView() {
        auto link=[](int p,int l,int s,quint32 code,int number) {
            QByteArray b(1,char(70));wire::u32(b,code);
            for(int v:{p,l,s,0,p,l,s})wire::u8(b,v);
            wire::u32(b,0);wire::u8(b,number);return b;
        };
        auto cost=move(0,2,0,0,16,0,1,71039903);
        cost.replace(13,4,wire::integer(0x4080));
        const auto target=QByteArray::fromHex("530101100000");
        const QList<QByteArray> frames{start(),draw(0,71039903),draw(1,14558127),
            QByteArray::fromHex("2800"),QByteArray::fromHex("290100"),draw(0,123456),
            QByteArray::fromHex("290400"),move(0,0,0,0,8,0,1,48800175),
            link(0,8,0,48800175,1),cost,QByteArray::fromHex("4701"),
            link(1,2,0,14558127,2),move(1,2,0,1,16,0,1,14558127),QByteArray::fromHex("4702"),
            move(0,0,0,0,8,1,1,24224830),link(0,8,1,24224830,3),target,QByteArray::fromHex("4703"),
            QByteArray::fromHex("4803"),move(1,16,0,1,32,0,1,14558127),QByteArray::fromHex("4903"),
            QByteArray::fromHex("4c02"),QByteArray::fromHex("4902"),QByteArray::fromHex("4801"),
            move(0,1,37,0,2,1,8,89631139),move(0,1,36,0,2,2,8,38517737),
            confirmHand(0,1,89631139),confirmHand(0,2,38517737),
            QByteArray::fromHex("4901"),QByteArray::fromHex("4a")};
        DuelSession session;
        QVERIFY(session.loadReplay(replayCache(frames)));session.playReplay(false);
        session.seekReplay(26);
        QCOMPARE(session.duelHistory().last().toMap()["cards"].toList(),QVariantList({89631139u,38517737u}));
        session.swapReplayView();
        QCOMPARE(session.duelHistory().last().toMap()["cards"].toList(),QVariantList({89631139u,38517737u}));
        session.swapReplayView();
        session.seekReplay(frames.size());
        const auto rows=session.duelHistory();
        QCOMPARE(rows.last().toMap()["cards"].toList(),QVariantList({89631139u,38517737u}));
        QVariantList chain;
        for(const auto& row:rows)if(row.toMap()["kind"]=="chain")chain.append(row);
        QCOMPARE(chain.size(),3);
        QCOMPARE(chain[0].toMap()["costs"].toList(),QVariantList{71039903u});
        QVERIFY(chain[0].toMap()["done"].toBool());
        QVERIFY(chain[1].toMap()["invalid"].toBool());
        QCOMPARE(chain[2].toMap()["cards"].toList(),QVariantList{14558127u});
        const auto groups=session.historyGroups();
        QVariantList links;
        for(const auto& row:groups)if(row.toMap()["kind"]=="chain")links.append(row);
        QCOMPARE(links.size(),3);
        QVERIFY(links.first().toMap()["chainStart"].toBool());
        const auto first=links.first().toMap()["branches"].toList();
        QCOMPARE(first.size(),2);
        QCOMPARE(first.first().toMap()["why"].toString(),QStringLiteral("费用"));
        QCOMPARE(first.last().toMap()["cards"],rows.last().toMap()["cards"]);
        const auto third=links.last().toMap()["branches"].toList();
        QCOMPARE(third.size(),2);
        QCOMPARE(third.first().toMap()["label"].toString(),QStringLiteral("对象"));
        QCOMPARE(third.last().toMap()["label"].toString(),QStringLiteral("除外"));
        QVERIFY(QJsonDocument::fromVariant(rows).toJson().contains("123456"));
        session.swapReplayView();
        QVERIFY(QJsonDocument::fromVariant(session.duelHistory()).toJson().contains("123456"));
        QCOMPARE(session.duelHistory().first().toMap()["side"].toInt(),1);
        session.seekReplay(3);QVERIFY(session.duelHistory().isEmpty());
        session.swapReplayView();
        // 播放时界面在每一步读取记录，同一环的费用、对象和处理结果会原位更新。
        DuelSession reference;
        QVERIFY(reference.loadReplay(replayCache(frames)));
        for(int i=3;i<frames.size();++i) {
            session.stepReplay();
            reference.seekReplay(i+1);
            const auto snapshot=session.historyGroups();
            QCOMPARE(snapshot,reference.historyGroups());
            if(!snapshot.isEmpty())QVERIFY(snapshot.isSharedWith(session.historyGroups()));
        }
        QCOMPARE(session.duelHistory(),rows);
        QCOMPARE(session.historyGroups(),groups);
    }
    void journalSeparatesCostHintsFromChainTargets() {
        const auto hex=[](const char* s){return QByteArray::fromHex(s);};
        auto cost=move(0,4,0,0,2,0,8,0);
        cost.replace(13,4,wire::integer(0x80));
        // C1 取第一张为对象。C2 提示同一张并回手付费，再取另一张同名卡为对象。
        const QList<QByteArray> frames{start(),hex("2800"),move(0,0,0,0,4,0,1,111),
            move(0,0,0,0,4,1,1,111),move(0,0,0,0,8,0,1,222),move(0,0,0,0,4,2,1,333),
            hex("46")+wire::integer(222)+hex("000800000008000000000001"),hex("530100040001"),hex("4701"),
            hex("46")+wire::integer(333)+hex("000402000004020000000002"),
            hex("530100040001"),cost,hex("530100040101"),hex("4702")};
        DuelSession session;
        QVERIFY(session.loadReplay(replayCache(frames)));
        session.playReplay(false);
        session.seekReplay(frames.size()-3);
        const int paid=session.state().instanceAt(0,4,0),other=session.state().instanceAt(0,4,1);
        QVERIFY(paid && other && paid!=other);
        QVERIFY(!session.historyGroups().last().toMap().contains("cards"));
        const auto check=[&] {
            const auto links=session.state().info()["chainLinks"].toList();
            QCOMPARE(links.size(),2);
            QVERIFY(links.first().toMap()["lostTarget"].toBool());
            const auto second=links.last().toMap();
            QVERIFY(!second["lostTarget"].toBool());
            QVERIFY(second["targeted"].toBool());
            QCOMPARE(second["targets"].toList(),QVariantList{other});
            const auto rows=session.historyGroups();
            QCOMPARE(rows.at(rows.size()-2).toMap()["targets"].toList(),QVariantList{paid});
            const auto row=rows.last().toMap();
            QCOMPARE(row["targets"].toList(),QVariantList{other});
            const auto branches=row["branches"].toList();
            QCOMPARE(branches.size(),2);
            QCOMPARE(branches.first().toMap()["why"].toString(),QStringLiteral("费用"));
            QCOMPARE(branches.last().toMap()["label"].toString(),QStringLiteral("对象"));
            QCOMPARE(branches.last().toMap()["cardRefs"].toList().first().toMap()["instance"].toInt(),other);
        };
        session.seekReplay(frames.size());check();
        session.swapReplayView();check();
        session.seekReplay(frames.size()-4);
        for(int i=0;i<4;++i)session.stepReplay();
        check();
    }
    void journalResolutionCardsFollowLinkAndReplayView() {
        const auto hex=[](const char* s){return QByteArray::fromHex(s);};
        const auto hint=hex("a00104010106")+wire::integer(98829635*16+1);
        // C2 只选中，C1 对同名的两张卡分别发出提示，适用提示可能重复或晚到。
        const QList<QByteArray> frames{start(),hex("2800"),move(0,0,0,0,4,0,1,111),
            move(0,0,0,1,4,1,1,111),move(0,0,0,0,8,0,1,98829635),move(1,0,0,1,8,0,1,333),
            hex("46")+wire::integer(98829635)+hex("000800010008003054405e01"),hex("4701"),
            hex("46")+wire::integer(333)+hex("010800010108000000000002"),hex("4702"),
            hex("4802"),hex("530100040001"),hint,hex("4902"),
            hex("4801"),hex("530101040101"),hex("530100040001"),hint,hint,
            hex("a00004000106")+wire::integer(98829635*16+1),hex("4901"),hex("4a")};
        DuelSession s;
        QVERIFY(s.loadReplay(replayCache(frames)));
        s.playReplay(false);
        const auto check=[&](int view) {
            const auto rows=s.historyGroups();
            QCOMPARE(rows.size(),3);
            const auto first=rows.at(1).toMap(),second=rows.at(2).toMap();
            QVERIFY(!first.contains("targets") && !second.contains("targets"));
            const auto branches=first["branches"].toList(),other=second["branches"].toList();
            QCOMPARE(branches.size(),1);
            QCOMPARE(other.size(),1);
            QCOMPARE(other.first().toMap()["label"].toString(),QStringLiteral("选择"));
            QCOMPARE(other.first().toMap()["cards"].toList(),QVariantList{111u});
            const auto applied=branches.first().toMap();
            QCOMPARE(applied["label"].toString(),QStringLiteral("效果适用"));
            QCOMPARE(applied["cards"].toList(),QVariantList({111u,111u}));
            const auto refs=applied["cardRefs"].toList();
            QCOMPARE(refs.size(),2);
            QCOMPARE(refs.first().toMap()["player"].toInt(),1^view);
            QCOMPARE(refs.last().toMap()["player"].toInt(),view);
            QCOMPARE(refs.first().toMap()["instance"].toInt(),s.state().instanceAt(1,4,1));
            QCOMPARE(refs.last().toMap()["instance"].toInt(),s.state().instanceAt(0,4,0));
            QCOMPARE(s.duelHistory().last().toMap()["linkSerial"],first["serial"]);
        };
        s.seekReplay(frames.size());check(0);
        s.swapReplayView();check(1);
        s.seekReplay(10);
        QVERIFY(!s.historyGroups().at(1).toMap().contains("branches"));
        s.seekReplay(frames.size());check(1);
    }
    void journalResolutionFiltersDuplicatesAndHiddenCards() {
        DuelState state;
        DuelJournal journal;
        const auto hex=[](const char* s){return QByteArray::fromHex(s);};
        const auto send=[&](const QByteArray& frame){state.apply(frame);journal.record(frame,state,1);};
        send(start());send(hex("2800"));
        send(move(0,0,0,0,8,0,1,12345));
        send(move(0,0,0,0,4,0,1,111));send(move(0,0,0,0,4,1,1,222));
        send(move(1,0,0,1,4,0,8,444));
        const auto chain=hex("46")+wire::integer(12345)+hex("000800010008000000000001");
        const auto hint=hex("a00004010106")+wire::integer(12345*16+2);
        send(chain);send(hex("4701"));send(hex("4801"));
        send(hex("53020004000100040101"));send(hex("530100040101"));
        send(move(0,4,0,0,16,0,1,111));send(hex("4901"));send(hex("4a"));
        const auto results=[&]{return journal.groups().last().toMap()["branches"].toList();};
        QCOMPARE(results().size(),2);
        QCOMPARE(results().last().toMap()["cards"].toList(),QVariantList{222u});
        send(chain);send(hex("4701"));send(hex("4801"));
        send(hint); // 没有单独的选卡提示，也可以从本环添加的状态确定适用。
        send(hex("a00104000806")+wire::integer(12345*16+2));
        send(hex("4901"));send(hex("4a"));
        QCOMPARE(results().size(),1);
        QCOMPARE(results().first().toMap()["cards"].toList(),QVariantList{222u});
        QCOMPARE(results().first().toMap()["label"].toString(),QStringLiteral("效果适用"));
        send(chain);send(hex("4701"));send(hex("4801"));send(hint);
        send(hex("4c01"));send(hex("4901"));send(hex("4a"));
        QVERIFY(results().isEmpty());
        send(chain);send(hex("530100040101"));send(hex("4701"));send(hex("4801"));
        send(hex("530100040101"));send(hex("a00004010107")+wire::integer(12345*16+2));
        send(hex("4901"));send(hex("4a"));
        QCOMPARE(results().size(),1);
        QCOMPARE(results().first().toMap()["label"].toString(),QStringLiteral("对象"));
        QVERIFY(!QJsonDocument::fromVariant(journal.entries()).toJson().contains("444"));
    }
    void journalAllowsTargetingThePaidCardInItsNewZone() {
        DuelState state;
        DuelJournal journal;
        const auto send=[&](const QByteArray& b){state.apply(b);journal.record(b,state,1);};
        send(start());send(QByteArray::fromHex("2800"));
        send(move(0,0,0,0,8,0,1,222));
        send(move(0,0,0,0,4,0,1,111));
        send(move(0,0,0,0,4,1,1,333));
        send(QByteArray::fromHex("46")+wire::integer(222)+QByteArray::fromHex("000800000008000000000001"));
        send(QByteArray::fromHex("53020004000100040101"));
        for(int i:{0,1}) {
            auto cost=move(0,4,i,0,16,i,1,i?333:111);
            cost.replace(13,4,wire::integer(0x82));
            send(cost);
        }
        send(QByteArray::fromHex("530100100001")); // 改取刚送入墓地的第一张
        send(QByteArray::fromHex("4701"));
        const auto row=journal.groups().last().toMap();
        QCOMPARE(row["cards"].toList(),QVariantList{111u});
        QCOMPARE(row["targets"].toList(),QVariantList{state.instanceAt(0,16,0)});
        QCOMPARE(row["branches"].toList().first().toMap()["cards"].toList(),QVariantList({111u,333u}));
    }
    void journalGroupsMaterialsAndRepeatedLinks() {
        auto material=move(0,4,0,0,16,0,1,14558127);
        material.replace(13,4,wire::integer(8));
        auto summon=QByteArray(1,char(62));
        wire::u32(summon,89631139);
        summon+=QByteArray::fromHex("00040001");
        const auto link=QByteArray::fromHex("46")+wire::integer(89631139)
            +QByteArray::fromHex("000400000004000000000001");
        auto destroy=move(1,4,0,1,16,0,1,53129443);
        destroy.replace(13,4,wire::integer(1));
        const QList<QByteArray> frames{start(),QByteArray::fromHex("2800"),
            move(0,0,0,0,4,0,1,14558127),material,move(0,64,0,0,4,0,1,89631139),
            summon,QByteArray::fromHex("3f"),move(1,0,0,1,4,0,1,53129443),
            link,QByteArray::fromHex("530101040000"),QByteArray::fromHex("4701"),
            QByteArray::fromHex("4801"),destroy,QByteArray::fromHex("4901"),QByteArray::fromHex("4a"),
            link,QByteArray::fromHex("4701"),QByteArray::fromHex("4801"),
            move(1,16,0,1,64,0,8,53129443),QByteArray::fromHex("4901"),QByteArray::fromHex("4a")};
        DuelSession session;
        QVERIFY(session.loadReplay(replayCache(frames)));
        session.seekReplay(frames.size());
        const auto groups=session.historyGroups();
        QCOMPARE(groups.size(),4);
        const auto materials=groups.at(1).toMap()["branches"].toList();
        QCOMPARE(materials.size(),1);
        QCOMPARE(materials.first().toMap()["cards"].toList(),QVariantList{14558127u});
        const auto first=groups.at(2).toMap()["branches"].toList();
        const auto second=groups.at(3).toMap()["branches"].toList();
        QCOMPARE(first.size(),1);
        QCOMPARE(first.first().toMap()["why"].toString(),QStringLiteral("破坏"));
        QCOMPARE(second.size(),1);
        QCOMPARE(second.first().toMap()["cards"].toList(),QVariantList{53129443u});
    }
    void journalReturnsHandsBeforeRedraw() {
        const QList<QByteArray> frames{start(),draw(0,111),draw(0,222),draw(0,111),draw(1,333),draw(1,444),
            QByteArray::fromHex("2800"),confirmHand(1,1,444),
            QByteArray::fromHex("46")+wire::integer(53129443)+QByteArray::fromHex("000800000008000000000001"),
            QByteArray::fromHex("4701"),QByteArray::fromHex("4801"),
            move(0,2,1,0,1,37,8,0),move(0,2,0,0,1,38,8,111),move(0,2,0,0,1,39,8,0),
            move(1,2,0,1,1,38,8,333),move(1,2,0,1,1,39,8,0),
            QByteArray::fromHex("2000"),QByteArray::fromHex("2001"),draw(0,555),draw(1,666),
            QByteArray::fromHex("4901"),QByteArray::fromHex("4a")};
        DuelSession s;
        QVERIFY(s.loadReplay(replayCache(frames)));
        auto check=[&](bool reversed) {
            const auto branches=s.historyGroups().last().toMap()["branches"].toList();
            QCOMPARE(branches.size(),4);
            const QVariantList first{222u,111u,111u};
            const QVariantList second{333u,444u};
            QCOMPARE(branches[0].toMap()["cards"].toList(),first);
            QCOMPARE(branches[1].toMap()["cards"].toList(),second);
            QCOMPARE(branches[2].toMap()["count"].toInt(),1);
            QCOMPARE(branches[3].toMap()["count"].toInt(),1);
            QCOMPARE(branches[2].toMap()["cards"].toList(),QVariantList{555u});
            QCOMPARE(branches[3].toMap()["cards"].toList(),QVariantList{666u});
            QCOMPARE(branches[2].toMap()["side"].toInt(),int(reversed));
            QCOMPARE(branches[3].toMap()["side"].toInt(),int(!reversed));
            const auto rows=s.duelHistory();
            QCOMPARE(rows.at(rows.size()-4).toMap()["cards"].toList(),first);
            QCOMPARE(rows.at(rows.size()-3).toMap()["cards"].toList(),second);
        };
        s.seekReplay(s.replayLength());
        check(false);
        s.swapReplayView();check(true);
        s.seekReplay(1);
        while(s.replayPosition()<s.replayLength())s.stepReplay();
        check(true);
        s.swapReplayView();check(false);
    }
    void replayJournalSharesPrivateCardsFromBothPlayers() {
        const auto draws=QByteArray::fromHex("5a0003")+wire::integer(111)+wire::integer(222)+wire::integer(111);
        const auto check=QByteArray::fromHex("1f000001")+wire::integer(777)+QByteArray::fromHex("000100");
        const QList<QByteArray> frames{start(),QByteArray::fromHex("2800"),QByteArray::fromHex("290100"),
            draw(0,999),QByteArray::fromHex("290400"),draws,shuffleHand(0,4),
            move(0,1,35,0,8,0,8,333),QByteArray::fromHex("360000000000080008"),
            move(0,1,34,0,32,0,8,444),move(0,1,33,0,64,0,8,555),check,draw(1,666)};
        DuelSession s;
        QVERIFY(s.loadReplay(replayCache(frames)));
        s.seekReplay(s.replayLength()-2);
        QVERIFY(s.recentOwnCards().isEmpty());
        s.seekReplay(s.replayLength());
        const auto own=s.historyGroups();
        QCOMPARE(own.size(),8);
        QCOMPARE(own[1].toMap()["cards"].toList(),QVariantList{999u});
        QCOMPARE(own[2].toMap()["cards"].toList(),QVariantList({111u,222u,111u}));
        QCOMPARE(own[3].toMap()["cards"].toList(),QVariantList{333u});
        QCOMPARE(own[4].toMap()["cards"].toList(),QVariantList{444u});
        QCOMPARE(own[5].toMap()["cards"].toList(),QVariantList{555u});
        QCOMPARE(own[6].toMap()["cards"].toList(),QVariantList{777u});
        QCOMPARE(own.last().toMap()["count"].toInt(),1);
        QCOMPARE(own.last().toMap()["cards"].toList(),QVariantList{666u});
        QCOMPARE(s.recentOwnCards(),QList<quint32>{777u});
        const auto full=s.duelHistory();
        s.swapReplayView();
        auto checkBoth=[](const QVariantList& before,const QVariantList& after) {
            QCOMPARE(before.size(),after.size());
            for(int i=0;i<before.size();++i) {
                const auto row=before[i].toMap(),other=after[i].toMap();
                QCOMPARE(other["cards"],row["cards"]);
                if(row.contains("side"))QCOMPARE(other["side"].toInt(),row["side"].toInt()^1);
            }
        };
        checkBoth(full,s.duelHistory());
        checkBoth(own,s.historyGroups());
        s.seekReplay(3);
        while(s.replayPosition()<s.replayLength())s.stepReplay();
        checkBoth(full,s.duelHistory());
        checkBoth(own,s.historyGroups());
        s.swapReplayView();QCOMPARE(s.historyGroups(),own);
        // 同一批消息按实战对方视角记账时，仍然只能看到自己的私有信息。
        DuelState live;
        DuelJournal journal;
        for(const auto& frame:frames) {
            live.apply(frame);
            live.perspectivePlayer=1;
            journal.record(frame,live,1);
        }
        QCOMPARE(journal.entries().last().toMap()["cards"].toList(),QVariantList{666u});
        for(const auto& v:journal.entries()) {
            const auto row=v.toMap();
            if(row["side"].toInt()!=1)continue;
            if(row["kind"]=="draw")QVERIFY(!row.contains("cards"));
            if(row["kind"]=="move" || row["kind"]=="set")QCOMPARE(row["cards"].toList(),QVariantList{0u});
            QVERIFY(row["kind"]!="reveal");
        }
        DuelSession spectator;
        QVERIFY(spectator.loadReplay(replayCache({start(0x10),QByteArray::fromHex("2800"),draws,draw(1,666)})));
        spectator.seekReplay(spectator.replayLength());
        for(const auto& v:spectator.duelHistory())QVERIFY(!v.toMap().contains("cards"));
    }
    void journalLiveAndPracticeHandReturns() {
        const QList<QByteArray> frames{start(),draw(0,111),draw(0,222),draw(0,333),draw(1,0),draw(1,0),
            QByteArray::fromHex("2800"),confirmHand(1,1,444),
            move(0,2,0,0,1,37,8,0),move(0,2,0,0,1,38,8,0),move(0,2,0,0,1,39,8,0),
            move(1,2,0,1,1,38,8,0),move(1,2,0,1,1,39,8,0),
            QByteArray::fromHex("2000"),QByteArray::fromHex("2001"),draw(0,555)};
        QByteArray practice="YQPR1\n",packets=room(0)+wire::packet(0x15);
        for(const auto& f:frames) {
            wire::u32(practice,f.size());practice+=f;packets+=wire::packet(1,f);
        }
        DuelSession local,live;
        QVERIFY(local.loadPractice(practice,true));
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        QVERIFY(live.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());
        live.setPresentationEnabled(true);
        server.nextPendingConnection()->write(packets);
        QTRY_COMPARE(live.duelHistory().size(),5);
        QCOMPARE(live.duelHistory().last().toMap()["kind"].toString(),QStringLiteral("draw"));
        for(const auto* session:{&local,&live}) {
            const auto rows=session->duelHistory();
            QCOMPARE(rows.size(),5);
            QCOMPARE(rows[2].toMap()["cards"].toList(),QVariantList({111u,222u,333u}));
            QCOMPARE(rows[3].toMap()["cards"].toList(),QVariantList({0u,444u}));
            QCOMPARE(rows.last().toMap()["cards"].toList(),QVariantList{555u});
        }
    }
    void journalUsesOnlyTraceableIdentities() {
        DuelState state;
        DuelJournal journal;
        auto send=[&](QByteArray frame){state.apply(frame);journal.record(frame,state,1);};
        auto last=[&]{return journal.entries().last().toMap()["cards"].toList().last().toUInt();};
        send(start(1));send(QByteArray::fromHex("2801"));
        send(draw(1,111));send(move(1,2,0,1,32,0,8,0));QCOMPARE(last(),111u);
        send(move(0,0,0,0,4,0,1,222));send(move(0,4,0,0,2,0,8,0));QCOMPARE(last(),222u);
        send(move(0,2,0,0,1,40,8,0));QCOMPARE(last(),222u);
        send(move(0,1,40,0,32,0,8,222));QCOMPARE(last(),0u);
        send(draw(0,333));send(confirmHand(0,0,333));send(draw(0,444));
        send(shuffleHand(0,2).replace(3,4,wire::integer(333)));
        send(move(0,2,0,0,1,38,8,333));QCOMPARE(last(),0u);
        send(move(0,0,0,0,16,0,1,555));
        send(QByteArray::fromHex("a50106")+wire::integer(38723936));
        send(move(0,16,0,0,1,39,8,555));QCOMPARE(last(),0u);
        send(start(0x10));send(draw(0,111));send(QByteArray::fromHex("2800"));
        send(move(0,2,0,0,1,39,8,111));QCOMPARE(last(),0u);
    }
    void journalKeepsKnownSetsAndCostsWithoutGuessing() {
        DuelState state;
        DuelJournal journal;
        auto send=[&](QByteArray frame){state.apply(frame);journal.record(frame,state,1);};
        auto last=[&]{return journal.entries().last().toMap()["cards"].toList();};
        send(start());state.rememberOpponentHand=true;state.setHandInference(true);
        send(draw(0,111));send(draw(1,0));send(draw(1,0));send(QByteArray::fromHex("2800"));
        send(move(0,2,0,0,8,0,8,111));
        send(QByteArray::fromHex("36")+wire::integer(111)+QByteArray::fromHex("00080008"));
        QCOMPARE(last(),QVariantList{111u});
        send(confirmHand(1,0,222));send(shuffleHand(1,2));
        send(move(1,2,0,1,1,38,8,0));QCOMPARE(last(),QVariantList{0u});
        send(move(1,0,0,1,4,0,1,333));
        send(QByteArray::fromHex("35")+wire::integer(333)+QByteArray::fromHex("0104000108"));
        QCOMPARE(last(),QVariantList{333u});
        send(move(1,4,0,1,32,0,8,0));QCOMPARE(last(),QVariantList{333u});
        send(move(0,0,0,0,4,1,1,444));
        send(QByteArray::fromHex("46")+wire::integer(444)+QByteArray::fromHex("000401000004010000000001"));
        auto cost=move(0,8,0,0,1,39,8,0);
        cost.replace(13,4,wire::integer(0x80));send(cost);
        QCOMPARE(last(),QVariantList{111u});
        QCOMPARE(journal.groups().last().toMap()["costs"].toList(),QVariantList{111u});
        QVERIFY(!state.publicCodes[0].contains(111u));
    }
    void journalAttributesSummonDraws() {
        constexpr quint32 maxx=23434538, fuwalos=42141493, purulia=84192580, nyalus=87126721;
        DuelSession s;
        const auto link=[](quint32 code,int n) {
            return QByteArray::fromHex("46")+wire::integer(code)+QByteArray::fromHex("00020000000200")
                +wire::integer(code*16)+char(n);
        };
        const auto summon=[](int slot,bool normal=false) {
            return QByteArray(1,normal?60:62)+wire::integer(89631139)+QByteArray::fromHex("0104")+char(slot)+char(1);
        };
        const auto success=QByteArray::fromHex("3f"),end=QByteArray::fromHex("4a");
        const auto activate=[&](quint32 code) {
            return QList<QByteArray>{link(code,1),QByteArray::fromHex("4701"),QByteArray::fromHex("4801"),
                                     QByteArray::fromHex("4901"),end};
        };
        const QList<QByteArray> first{start(),draw(0,maxx),draw(1,89631139),QByteArray::fromHex("2801")};
        const auto run=[&](const QList<QByteArray>& frames) {
            s.leave();
            QVERIFY2(s.loadReplay(replayCache(frames)),qPrintable(s.error()));
            s.seekReplay(s.replayLength());
        };
        const auto source=[&] {return s.duelHistory().last().toMap().value("source").toUInt();};
        for(const auto& [zone,code]:QList<QPair<int,quint32>>{{1,fuwalos},{64,fuwalos},{2,purulia},{16,nyalus},{32,nyalus}}) {
            auto frames=first+activate(code);
            if(zone==16 || zone==32)frames.append(move(1,2,0,1,zone,0,1,89631139));
            frames.append(move(1,zone,0,1,4,0,1,89631139));
            const bool normal=zone==2;
            frames.append(summon(0,normal));
            frames.append(normal?QByteArray::fromHex("3d"):success);
            frames.append(QByteArray::fromHex("060004"));
            frames.append(draw(0,0));
            run(frames);
            QCOMPARE(source(),code);
            s.swapReplayView();
            QCOMPARE(s.historyGroups().last().toMap()["side"].toInt(),1);
            QCOMPARE(source(),code);
        }
        // 第二环先生效。第一环的两次特召共三只，G 抽两张，山雀只计一次。
        const auto frames=first+activate(maxx)+QList<QByteArray>{
            link(123456,1),QByteArray::fromHex("4701"),link(fuwalos,2),QByteArray::fromHex("4702"),
            QByteArray::fromHex("4802"),QByteArray::fromHex("4902"),QByteArray::fromHex("4801"),
            move(1,1,38,1,4,0,1,89631139),summon(0),move(1,64,0,1,4,1,1,89631139),summon(1),success,
            move(1,2,0,1,4,2,1,89631139),summon(2),success,QByteArray::fromHex("4901"),
            QByteArray::fromHex("5a00020000000000000000"),draw(0,0),end};
        run(frames);
        const auto rows=s.historyGroups();
        QCOMPARE(rows[rows.size()-2].toMap()["source"].toUInt(),maxx);
        QCOMPARE(rows[rows.size()-2].toMap()["count"].toInt(),2);
        QCOMPARE(source(),fuwalos);
        s.seekReplay(1);
        s.seekReplay(s.replayLength());
        QCOMPARE(source(),fuwalos);

        const QList<QByteArray> handSummon{move(1,2,0,1,4,0,1,89631139),summon(0),success};
        auto negated=activate(maxx);
        negated.insert(3,QByteArray::fromHex("4c01"));
        for(const auto& prefix:{negated,activate(fuwalos),activate(maxx)+QList<QByteArray>{QByteArray::fromHex("2800")}}) {
            run(first+prefix+handSummon+QList<QByteArray>{draw(0,0)});
            QCOMPARE(source(),0u);
        }
        run(first+activate(maxx)+handSummon+QList<QByteArray>{QByteArray::fromHex("290400"),draw(0,0)});
        QCOMPARE(source(),0u);
        run(first+activate(maxx)+handSummon+QList<QByteArray>{draw(1,0)});
        QCOMPARE(source(),0u); // 召唤方自己抽卡
        run(first+activate(maxx)+activate(purulia)+handSummon+QList<QByteArray>{draw(0,0)});
        QCOMPARE(source(),0u); // 两种效果都满足，尚未收齐两次抽卡
        run(first+activate(maxx)+handSummon+QList<QByteArray>{QByteArray::fromHex("5a00020000000000000000")});
        QCOMPARE(source(),0u);
        // 两张同名水母在环内共用脚本计数，环后合抽两张。
        run(first+activate(purulia)+activate(purulia)+QList<QByteArray>{
            link(123456,1),QByteArray::fromHex("4701"),QByteArray::fromHex("4801")}+handSummon+
            QList<QByteArray>{QByteArray::fromHex("4901"),QByteArray::fromHex("5a00020000000000000000"),end});
        QCOMPARE(source(),purulia);
    }
    void journalRollsStayWithTheirLink() {
        const auto hex=[](const char* s){return QByteArray::fromHex(s);};
        const auto dice=hex("46")+wire::integer(76630812)+hex("001000000010000000000001");
        const auto coin=hex("46")+wire::integer(40235813)+hex("010400000104000000000002");
        DuelSession s;
        const QList<QByteArray> frames{start(),hex("2800"),dice,hex("4701"),coin,hex("4702"),
            hex("4802"),hex("82010100"),hex("4902"),hex("4801"),hex("8300020105"),
            hex("4901"),hex("4a"),hex("8200020100")};
        QVERIFY(s.loadReplay(replayCache(frames)));s.playReplay(false);
        for(int view:{0,1}) {
            s.seekReplay(frames.size());
            const auto rows=s.historyGroups();
            QCOMPARE(rows.size(),4);
            const auto first=rows[1].toMap()["branches"].toList();
            const auto second=rows[2].toMap()["branches"].toList();
            QCOMPARE(first.size(),1);QCOMPARE(second.size(),1);
            QCOMPARE(first[0].toMap()["label"],QStringLiteral("骰子 1 · 5"));
            QCOMPARE(second[0].toMap()["label"],QStringLiteral("硬币 反"));
            QCOMPARE(first[0].toMap()["side"].toInt(),view);
            QCOMPARE(second[0].toMap()["side"].toInt(),1-view);
            QCOMPARE(rows[3].toMap()["label"],QStringLiteral("硬币 正 · 反"));
            QCOMPARE(s.duelHistory().size(),6);
            QCOMPARE(s.duelHistory()[3].toMap()["label"],QStringLiteral("硬币 反"));
            QCOMPARE(s.duelHistory()[4].toMap()["label"],QStringLiteral("骰子 1 · 5"));
            s.seekReplay(9);
            QVERIFY(s.historyGroups()[1].toMap()["branches"].toList().isEmpty());
            if(!view)s.swapReplayView();
        }
    }
    void journalTokenCountNeedsConfirmedBatch() {
        const auto check=[](int chosen,int player,bool number,bool tokens,bool complete,bool hide) {
            DuelSession s;
            s.cardType=[](quint32 code){return code>=3129528 && code<=3129531?0x4011u:0x11u;};
            s.description=[](quint32){return QStringLiteral("3");};
            const auto hex=[](const char* str){return QByteArray::fromHex(str);};
            QList<QByteArray> frames{start(),hex("2800"),
                hex("46")+wire::integer(3129527)+hex("000800000008000000000001"),hex("4701"),hex("4801"),
                hex("02")+char(number?9:4)+char(player)+wire::integer(chosen)};
            for(int i=0;i<3;++i) {
                const int code=tokens || i!=2?3129528+i:77482666;
                frames<<move(0,0,0,0,4,i,4,code)<<hex("3e")+wire::integer(code)+hex("0004")+char(i)+char(4);
            }
            if(complete)frames<<hex("3f");
            QVERIFY(s.loadReplay(replayCache(frames)));s.playReplay(false);s.seekReplay(frames.size());
            const auto branches=s.historyGroups().last().toMap()["branches"].toList();
            QCOMPARE(branches.size(),hide?1:2);
            QCOMPARE(branches.last().toMap()["cards"].toList().size(),3);
            if(!hide)QCOMPARE(branches.first().toMap()["kind"],"selection");
            QCOMPARE(s.duelHistory()[2].toMap()["label"],QStringLiteral("已选择：%1").arg(chosen));
        };
        check(3,0,true,true,true,true);
        check(2,0,true,true,true,false);
        check(3,1,true,true,true,false);
        check(3,0,false,true,true,false);
        check(3,0,true,false,true,false);
        check(3,0,true,true,false,false);
    }
    void journalOwnTokenCountUsesAnnouncedValue() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession s;
        s.cardType=[](quint32 code){return code>=3129528 && code<=3129531?0x4011u:0x11u;};
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());
        auto peer=server.nextPendingConnection();
        const auto hex=[](const char* str){return QByteArray::fromHex(str);};
        const auto packet=[](const QByteArray& frame){return wire::packet(1,frame);};
        peer->write(room(0)+packet(start())+packet(hex("2800"))
            +packet(hex("46")+wire::integer(3129527)+hex("000800000008000000000001"))
            +packet(hex("4701"))+packet(hex("4801"))+packet(hex("8f000401000000040000000300000002000000")));
        QTRY_COMPARE(s.request()["message"].toInt(),143);
        QVERIFY(s.answer(s.request()["serial"].toInt(),{2}));
        QCOMPARE(s.duelHistory().last().toMap()["label"],QStringLiteral("已选择：3"));
        QByteArray batch;
        for(int i=0;i<3;++i) {
            const int code=3129528+i;
            batch+=packet(move(0,0,0,0,4,i,4,code))+packet(hex("3e")+wire::integer(code)+hex("0004")+char(i)+char(4));
        }
        peer->write(batch+packet(hex("3f"))+packet(hex("4901"))+packet(hex("4a")));
        QTRY_VERIFY(s.historyGroups().last().toMap()["done"].toBool());
        const auto branches=s.historyGroups().last().toMap()["branches"].toList();
        QCOMPARE(branches.size(),1);
        QCOMPARE(branches[0].toMap()["cards"].toList(),QVariantList({3129528u,3129529u,3129530u}));
    }
    void journalGroupsChoiceWithResult() {
        DuelJournal journal;
        DuelState state;
        auto send=[&](const QByteArray& frame){state.apply(frame);journal.record(frame,state,1);};
        auto branches=[&]{return journal.groups().last().toMap()["branches"].toList();};
        send(start());
        send(QByteArray::fromHex("2800"));
        send(QByteArray::fromHex("46")+wire::integer(92731385)+QByteArray::fromHex("000400000004000000000001"));
        send(QByteArray::fromHex("4701"));
        send(QByteArray::fromHex("4801"));
        // 水仙女人鱼选择检索梅洛人鱼。确认公开补在原移动上，展开时选择仍在。
        journal.recordSelection(0,QStringLiteral("已选择：加入手卡"));
        QCOMPARE(branches().last().toMap()["kind"],"selection");
        auto effectMove=[](int zone,int reason=0x40) {
            auto frame=move(0,1,39,0,zone,0,zone==2?8:1,74078255);
            frame.replace(13,4,wire::integer(reason));
            return frame;
        };
        const auto before=journal;
        const auto initial=state;
        send(effectMove(2));
        send(confirmHand(0,0,74078255));
        QCOMPARE(branches().size(),1);
        QCOMPARE(branches().last().toMap()["label"],QStringLiteral("卡组加手"));
        QCOMPARE(journal.entries().last().toMap()["label"],QStringLiteral("加手"));
        QCOMPARE(branches().last().toMap()["cards"].toList(),QVariantList{74078255u});
        QCOMPARE(journal.entries().at(journal.entries().size()-2).toMap()["label"],QStringLiteral("已选择：加入手卡"));

        // 落点改变或本环被无效时保留原选择。
        journal=before;state=initial;
        send(effectMove(16));
        QCOMPARE(branches().size(),2);
        journal=before;state=initial;
        send(QByteArray::fromHex("4c01"));
        send(effectMove(2));
        QCOMPARE(branches().size(),2);
    }
    void journalMatchesOnlyOneEquivalentChoice() {
        const auto check=[](const QString& choice,int side,const QByteArray& frame,bool merge) {
            DuelJournal journal;
            DuelState state;
            auto send=[&](const QByteArray& f){state.apply(f);journal.record(f,state,1);};
            send(start());
            send(QByteArray::fromHex("2800"));
            // 惊喜奖品在发动时选择，等到实际特召成功才能收起选择。
            send(QByteArray::fromHex("46e322c00100080205000802302e021c01"));
            const auto text=QStringLiteral("已选择：")+choice;
            journal.recordSelection(side,text);
            journal.recordSelection(side,text);
            send(QByteArray::fromHex("4701"));
            send(QByteArray::fromHex("4801"));
            if(frame.at(0)==62)send(move(0,1,39,0,4,0,1,68810435));
            if(frame.at(0)==54)send(move(0,1,39,0,8,0,8,74078255));
            send(frame);
            if(frame.at(0)==62) {
                QCOMPARE(journal.groups().last().toMap()["branches"].toList().size(),3);
                send(QByteArray::fromHex("3f"));
            }
            const auto rows=journal.groups().last().toMap()["branches"].toList();
            QCOMPARE(rows.size(),merge?2:3);
            QCOMPARE(rows.first().toMap()["label"],text);
            QVERIFY(rows.last().toMap()["kind"]!="selection");
        };
        auto moveCard=[](int zone,int reason=0x40) {
            auto frame=move(0,1,39,0,zone,0,1,74078255);
            frame.replace(13,4,wire::integer(reason));
            return frame;
        };
        check("送去墓地",0,moveCard(16),true);
        check("除外",0,moveCard(32),true);
        check("除外",1,moveCard(32),false);
        check("送去墓地",0,moveCard(16,0x41),false);
        check("破坏",0,moveCard(16,0x41),true);
        check("送墓",0,moveCard(16,0x80),false);
        check("送墓",0,moveCard(16,0x48),false);
        check("送去墓地并抽卡",0,moveCard(16),false);
        check("双方的卡回到手卡",0,moveCard(2),false);
        check("场地回到手卡",0,moveCard(2),false);
        check("抽2张卡",0,draw(0,74078255),false);
        check("自己抽2张",0,QByteArray::fromHex("5a0002")+wire::integer(74078255)+wire::integer(68810435),true);
        check("特殊召唤",0,QByteArray::fromHex("3e")+wire::integer(68810435)+QByteArray::fromHex("00040001"),true);
        check("从卡组特殊召唤",0,QByteArray::fromHex("3e")+wire::integer(68810435)+QByteArray::fromHex("00040001"),true);
        check("从墓地特殊召唤",0,QByteArray::fromHex("3e")+wire::integer(68810435)+QByteArray::fromHex("00040001"),false);
        check("盖放",0,QByteArray::fromHex("36")+wire::integer(74078255)+QByteArray::fromHex("00080008"),true);
    }
    void journalKeepsOriginsWithinOneLink() {
        DuelJournal journal;
        DuelState state;
        auto send=[&](const QByteArray& frame){state.apply(frame);journal.record(frame,state,1);};
        auto branches=[&]{return journal.groups().last().toMap()["branches"].toList();};
        send(start());
        send(draw(0,68810435));
        send(move(0,0,0,0,16,0,1,68810435));
        send(move(0,0,0,0,16,1,1,4215180));
        send(QByteArray::fromHex("2800"));
        send(QByteArray::fromHex("46e322c00100080205000802302e021c01"));
        journal.recordSelection(0,QStringLiteral("已选择：特殊召唤"));
        send(QByteArray::fromHex("4701"));
        send(QByteArray::fromHex("4801"));
        for(int i=0;i<3;++i) {
            const auto code=i==2?4215180u:68810435u;
            send(move(0,i?16:2,0,0,4,i,1,code));
            send(QByteArray::fromHex("3e")+wire::integer(code)+QByteArray::fromHex("0004")+char(i)+char(1));
        }
        send(QByteArray::fromHex("3f"));
        const auto rows=branches();
        QCOMPARE(rows.size(),2);
        QCOMPARE(rows[0].toMap()["label"],QStringLiteral("手卡特召"));
        QCOMPARE(rows[0].toMap()["cards"].toList(),QVariantList{68810435u});
        QCOMPARE(rows[1].toMap()["label"],QStringLiteral("墓地特召"));
        QCOMPARE(rows[1].toMap()["cards"].toList(),QVariantList({68810435u,4215180u}));
    }
    void journalFieldSpellReturn() {
        for(const int from:{8,16}) {
            DuelJournal journal;
            DuelState state;
            auto send=[&](const QByteArray& frame){state.apply(frame);journal.record(frame,state,1);};
            const int slot=from==8?5:0;
            send(start());
            send(move(0,0,0,0,from,slot,1,66975205));
            send(QByteArray::fromHex("2800"));
            send(QByteArray::fromHex("46e322c00100080205000802302e021c01"));
            journal.recordSelection(0,QStringLiteral("已选择：场地回到手卡"));
            send(QByteArray::fromHex("4701"));
            send(QByteArray::fromHex("4801"));
            auto back=move(0,from,slot,0,2,0,8,66975205);
            back.replace(13,4,wire::integer(0x40));
            send(back);
            send(confirmHand(0,0,66975205));
            const auto rows=journal.groups().last().toMap()["branches"].toList();
            QCOMPARE(rows.size(),1);
            QCOMPARE(rows.first().toMap()["label"].toString(),from==8?QStringLiteral("场上回手"):QStringLiteral("墓地回手"));
            QCOMPARE(rows.first().toMap()["cards"].toList(),QVariantList{66975205u});
        }
    }
    void journalBothPlayersReturnCards() {
        DuelJournal journal;
        DuelState state;
        auto send=[&](const QByteArray& frame){state.apply(frame);journal.record(frame,state,1);};
        send(start());
        send(move(1,0,0,1,4,0,1,74078255));
        send(move(0,0,0,0,4,0,1,68810435));
        send(QByteArray::fromHex("2800"));
        send(QByteArray::fromHex("46e322c00100080205000802302e021c01"));
        journal.recordSelection(0,QStringLiteral("已选择：双方的卡回到手卡"));
        send(QByteArray::fromHex("4701"));
        send(QByteArray::fromHex("4801"));
        // 对方先回手，结果按各自的落点归属，不按选择者覆盖。
        for(int side:{1,0}) {
            auto back=move(side,4,0,side,2,0,8,0);
            back.replace(13,4,wire::integer(0x40));
            send(back);
        }
        const auto rows=journal.groups().last().toMap()["branches"].toList();
        QCOMPARE(rows.size(),2);
        for(int i=0;i<2;++i) {
            QCOMPARE(rows[i].toMap()["label"],QStringLiteral("场上回手"));
            QCOMPARE(rows[i].toMap()["side"].toInt(),1-i);
        }
    }
    void journalGroupsDrawAndFusionUsingKnownMaterials() {
        DuelJournal journal;
        DuelState state;
        state.cardType=[](quint32){return 0x41u;};
        auto send=[&](const QByteArray& frame) {
            state.apply(frame);
            journal.record(frame,state,1);
        };
        auto material=[&](int from,int to,int seq,quint32 privateCode) {
            auto frame=move(0,from,0,0,to,seq,8,privateCode);
            frame.replace(13,4,wire::integer(0x40048));
            send(frame);
        };
        send(start());
        send(QByteArray::fromHex("2800"));
        send(move(0,0,0,0,16,0,1,3717252));
        send(move(0,0,0,0,4,0,1,94977269));
        send(move(0,0,0,0,8,0,8,123456));
        const auto link=QByteArray::fromHex("46")+wire::integer(3717252)
            +QByteArray::fromHex("001000000010000000000001");
        send(link);
        send(QByteArray::fromHex("4701"));
        send(QByteArray::fromHex("4801"));
        journal.recordSelection(0,QStringLiteral("已选择：抽1张卡"));
        send(draw(0,654321));
        send(QByteArray::fromHex("4901"));
        send(QByteArray::fromHex("4a"));
        send(link);
        send(QByteArray::fromHex("4701"));
        send(QByteArray::fromHex("4801"));
        material(4,64,0,0);
        material(16,1,0,0);
        material(8,1,0,123456);
        material(2,1,0,654321);
        send(move(0,0,0,0,2,0,8,14558127));
        send(confirmHand(0,0,14558127));
        material(2,1,0,0);
        send(move(0,64,1,0,4,0,1,84330567));
        send(QByteArray::fromHex("3e")+wire::integer(84330567)+QByteArray::fromHex("00040001"));
        const auto rows=journal.groups();
        QCOMPARE(rows.size(),3);
        const auto draws=rows.at(1).toMap()["branches"].toList();
        QCOMPARE(draws.size(),1);
        QCOMPARE(draws.first().toMap()["label"].toString(),QStringLiteral("抽卡 × 1"));
        const auto fusion=rows.last().toMap()["branches"].toList();
        QCOMPARE(fusion.size(),3);
        QCOMPARE(fusion.at(1).toMap()["cards"].toList(),QVariantList({94977269u,3717252u,123456u,654321u,14558127u}));
        QCOMPARE(fusion.last().toMap()["label"].toString(),QStringLiteral("融合"));
        QCOMPARE(journal.entries().size(),12);
        QCOMPARE(journal.entries().at(5).toMap()["to"].toInt(),64);
        QCOMPARE(journal.entries().at(6).toMap()["to"].toInt(),1);
        send(move(0,0,0,0,2,0,8,14558127));
        send(confirmHand(0,0,14558127));
        send(shuffleHand(0,1));
        material(2,1,0,14558127);
        QCOMPARE(journal.entries().last().toMap()["cards"].toList(),QVariantList{0u});
    }
    void replayEffectSetKeepsCoverUntilFieldReveal() {
        for(double speed:{1.0,4.0}) {
            DuelSession s;s.setReplaySpeed(speed);
            QSignalSpy animations(&s,&DuelSession::animationRequested);
            QVERIFY(s.loadReplay(replayCache({start(),draw(0,88570003),QByteArray::fromHex("2800"),
                QByteArray::fromHex("46")+wire::integer(88570003)+QByteArray::fromHex("000200000002000000000001"),
                QByteArray::fromHex("4701"),QByteArray::fromHex("4801"),move(0,1,0,0,8,2,10,41350417),
                QByteArray::fromHex("36")+wire::integer(41350417)+QByteArray::fromHex("0008020a"),
                QByteArray::fromHex("1f000001")+wire::integer(41350417)+QByteArray::fromHex("000802")})));
            s.playReplay(false);
            s.seekReplay(6);
            animations.clear();
            while(s.replayPosition()<s.replayLength())s.stepReplay();
            QCOMPARE(animations.size(),2);
            const auto moveEvent=animations[0][0].toMap(),show=animations[1][0].toMap();
            QCOMPARE(moveEvent["style"].toString(),QStringLiteral("deckSet"));
            QCOMPARE(show["style"].toString(),QStringLiteral("fieldReveal"));
            QCOMPARE(show["duration"].toInt(),qRound(600/speed));
            QCOMPARE(show["from"],show["to"]);
            QCOMPARE(show["from"],moveEvent["to"]);
            QVERIFY(show["card"].toMap()["faceDown"].toBool());
        }
    }
    void journalGroupsEffectSetWithMatchingConfirmation() {
        DuelJournal journal;
        DuelState state;
        auto send=[&](const QByteArray& frame) {
            state.apply(frame);
            journal.record(frame,state,1);
        };
        const auto confirm=[](int slot,quint32 code) {
            return QByteArray::fromHex("1f000001")+wire::integer(code)+QByteArray::fromHex("0008")+char(slot);
        };
        send(start(1)); // 对方盖放的卡，在同一环明确公开前保持隐藏。
        send(draw(0,88570003));
        send(draw(0,53129443));
        send(QByteArray::fromHex("2800"));
        send(QByteArray::fromHex("46")+wire::integer(88570003)+QByteArray::fromHex("000200000002000000000001"));
        send(confirmHand(0,1,53129443));
        send(QByteArray::fromHex("4701"));
        send(QByteArray::fromHex("4801"));
        send(move(0,2,0,0,4,2,1,88570003));
        send(QByteArray::fromHex("3e")+wire::integer(88570003)+QByteArray::fromHex("00040201"));
        send(QByteArray::fromHex("3f"));
        send(move(0,1,0,0,8,2,10,41350417));
        send(QByteArray::fromHex("36")+wire::integer(41350417)+QByteArray::fromHex("0008020a"));
        QCOMPARE(journal.groups().size(),2);
        const auto before=journal.groups().last().toMap()["branches"].toList();
        QCOMPARE(before.size(),3);
        QCOMPARE(before.last().toMap()["cards"].toList(),QVariantList{0u});
        send(confirm(2,41350417));
        const auto branches=journal.groups().last().toMap()["branches"].toList();
        QCOMPARE(branches.size(),3);
        QCOMPARE(branches[0].toMap()["cards"].toList(),QVariantList{53129443u});
        QCOMPARE(branches[1].toMap()["kind"].toString(),QStringLiteral("summon"));
        QCOMPARE(branches[2].toMap()["label"].toString(),QStringLiteral("卡组盖放"));
        QCOMPARE(journal.entries().last().toMap()["label"].toString(),QStringLiteral("盖放"));
        QCOMPARE(branches[2].toMap()["cards"].toList(),QVariantList{41350417u});
        QCOMPARE(branches.last().toMap()["serial"],before.last().toMap()["serial"]);
        // 另一张卡在处理结束后才公开，不回填旧环。
        send(move(0,1,0,0,8,1,10,123456));
        send(QByteArray::fromHex("36")+wire::integer(123456)+QByteArray::fromHex("0008010a"));
        send(QByteArray::fromHex("4901"));
        send(QByteArray::fromHex("4a"));
        send(confirm(1,123456));
        const auto groups=journal.groups();
        QCOMPARE(groups.size(),3);
        QCOMPARE(groups.at(1).toMap()["branches"].toList().last().toMap()["cards"].toList(),QVariantList{0u});
        QCOMPARE(groups.last().toMap()["kind"].toString(),QStringLiteral("reveal"));
    }
    void replayJournalSharesMovesAndCombinesBattleDamage() {
        DuelSession s;
        const QList<QByteArray> frames{start(),QByteArray::fromHex("2800"),draw(1,123456),
            move(1,2,0,1,32,0,8,123456),move(0,0,0,0,4,0,1,89631139),
            QByteArray::fromHex("291000"),QByteArray::fromHex("6e0004000100000000"),
            QByteArray::fromHex("71"),QByteArray::fromHex("5b01b80b0000"),QByteArray::fromHex("72")};
        QVERIFY(s.loadReplay(replayCache(frames)));s.seekReplay(frames.size());
        const auto rows=s.duelHistory();
        for(const auto& log:{rows,s.historyGroups()}) {
            QCOMPARE(log[1].toMap()["cards"].toList(),QVariantList{123456u});
            QCOMPARE(log[2].toMap()["cards"].toList(),QVariantList{123456u});
        }
        QCOMPARE(rows.last().toMap()["kind"].toString(),QStringLiteral("attack"));
        QCOMPARE(rows.last().toMap()["amount"].toInt(),-3000);
        QCOMPARE(rows.last().toMap()["lp"].toInt(),5000);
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
    void roomClosedBeforeJoinOffersRetry() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession session;
        QVERIFY(session.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());
        server.nextPendingConnection()->disconnectFromHost();
        QTRY_VERIFY(!session.active());
        QCOMPARE(session.error(),QStringLiteral("未能连接房间，请重试。"));
        QVERIFY(session.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());
        auto peer=server.nextPendingConnection();
        peer->write(room(0));
        QTRY_VERIFY(session.joined());
        QVERIFY(session.error().isEmpty());
        peer->disconnectFromHost();
        QTRY_VERIFY(!session.active());
        QVERIFY(session.error().isEmpty());
    }
    void disconnectedResultWaitsForConfirmation_data() {
        QTest::addColumn<bool>("queued");
        QTest::addColumn<bool>("hasWinner");
        QTest::newRow("immediate")<<false<<true;
        QTest::newRow("during-entry")<<true<<true;
        QTest::newRow("end-only")<<false<<false;
    }
    void disconnectedResultWaitsForConfirmation() {
        QFETCH(bool,queued);QFETCH(bool,hasWinner);
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        ClientController client;
        client.enableHome();
        auto& s=client.duelSession();s.setPresentationEnabled(queued);
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(1)+wire::packet(0x15)+wire::packet(1,start(1)));
        QTRY_VERIFY(s.inDuel() && s.state().started);
        QByteArray last=wire::packet(1,draw(1,10));
        if(hasWinner)last+=wire::packet(1,QByteArray::fromHex("050101"));
        peer->write(last+wire::packet(0x16));
        peer->disconnectFromHost();
        QTRY_VERIFY_WITH_TIMEOUT(!s.active(),5000);
        QVERIFY(s.resultPending());QVERIFY(!client.homeMode());QVERIFY(s.error().isEmpty());
        QVERIFY(s.finalResultPending());QCOMPARE(s.property("finalResultPending").toBool(),true);
        QCOMPARE(s.info()["finished"].toBool(),hasWinner);
        if(hasWinner){QCOMPARE(s.info()["winner"].toInt(),0);QCOMPARE(s.info()["ownWins"].toInt(),1);}
        QCOMPARE(client.scene()["ownHand"].toList().size(),1);
        s.confirmResult();
        QVERIFY(!s.resultPending());QVERIFY(client.homeMode());
    }
    void remainingMainCountsOwnedCardsAcrossZones() {
        DuelState state;
        const QList<quint32> main={10,10,11,12,13};
        state.apply(start(1));
        state.apply(draw(1,10));
        state.apply(move(1,1,38,1,32,0,8,11));
        state.apply(move(1,1,37,1,64,15,1,12));
        state.apply(move(0,1,39,1,4,0,1,10)); // 对方的同名卡在我方场上
        state.apply(move(1,2,0,0,4,0,1,10));
        state.apply(move(1,1,36,0,132,0,0,13)); // 我方卡在对方怪兽下方
        const auto before=state.scene();
        QCOMPARE(state.remainingMain(main),(QMap<quint32,int>{{10,1}}));
        QCOMPARE(state.scene(),before);
        state.apply(move(0,132,0,1,16,0,1,13));
        state.apply(move(1,16,0,1,1,0,8,0));
        state.apply(QByteArray::fromHex("2001"));
        QCOMPARE(state.remainingMain(main),(QMap<quint32,int>{{10,1},{13,1}}));
        state.apply(start(0x10));
        QVERIFY(state.remainingMain(main).isEmpty());
    }
    void roomReadyHonorsServerDeckCheckFlag() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession s;s.cardType=[](quint32 id){return id==20?0x40u:1u;};
        QTcpSocket* peer=nullptr;
        auto enter=[&](int noCheck,int noShuffle,int seat=0) {
            if(s.active())s.leave();
            QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
            QTRY_VERIFY(server.hasPendingConnections());peer=server.nextPendingConnection();
            QTRY_COMPARE(peer->bytesAvailable(),27+43+51);peer->readAll();
            QByteArray host(20,0);host[7]=char(noCheck);host[8]=char(noShuffle);
            peer->write(wire::packet(0x12,host)+wire::packet(0x13,QByteArray(1,char(seat))));
            QTRY_VERIFY(s.joined());QTRY_COMPARE(s.observer(),seat>=2);
        };
        DeckList large;large.zones[0].fill(10,61);large.zones[1].fill(20,16);large.zones[2].fill(11,16);
        DeckList mixed;mixed.zones[0]={10,20};
        enter(1,0);
        DeckList invalid;QVERIFY(!s.submitDeckData(invalid.data()));
        invalid.zones[0]={0};QVERIFY(!s.submitDeckData(invalid.data()));
        invalid.zones[0].fill(10,91);QVERIFY(!s.submitDeckData(invalid.data()));
        QVERIFY2(s.submitDeckData(large.data()),qPrintable(s.error()));QVERIFY(s.error().isEmpty());
        s.setReady(true);QVERIFY(s.readyPending());
        QByteArray bytes;wire::u32(bytes,77);wire::u32(bytes,16);
        for(const auto& zone:large.zones)for(auto id:zone)wire::u32(bytes,id);
        const auto expected=wire::packet(2,bytes)+wire::packet(0x22);
        QTRY_COMPARE(peer->bytesAvailable(),expected.size());QCOMPARE(peer->readAll(),expected);
        peer->write(wire::packet(2,QByteArray::fromHex("0200000000000000")));
        QTRY_VERIFY(!s.readyPending());QVERIFY(!s.ready());QVERIFY(!s.error().isEmpty());
        QVERIFY(s.submitDeckData(mixed.data()));QVERIFY(s.error().isEmpty());

        enter(0,1); // 换房后只禁洗牌，仍须检查卡组。
        QVERIFY(!s.submitDeckData(large.data()));QVERIFY(!s.submitDeckData(mixed.data()));
        enter(0,0);QVERIFY(!s.submitDeckData(large.data()));QVERIFY(!s.submitDeckData(mixed.data()));
        enter(2,0);QVERIFY(!s.submitDeckData(large.data()));
        enter(1,0,2);QVERIFY(!s.submitDeckData(large.data()));
        enter(1,0);s.markArenaDuel();QVERIFY(!s.submitDeckData(large.data()));
    }
    void matchSideDeckingKeepsConnectionAndValidatesEntireDeck_data() {
        QTest::addColumn<bool>("noCheck");
        QTest::newRow("standard")<<false;
        QTest::newRow("unchecked")<<true;
    }
    void matchSideDeckingKeepsConnectionAndValidatesEntireDeck() {
        QFETCH(bool,noCheck);
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));ClientController client;auto& s=client.duelSession();
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        QByteArray host(18,'\0');host[5]=1;host[7]=noCheck;wire::u16(host,240);
        peer->write(wire::packet(0x12,host)+wire::packet(0x13,QByteArray(1,'\0')));QTRY_VERIFY(s.joined());
        DeckList deck;deck.zones[0]={10,11};deck.zones[1]={20};deck.zones[2]={12,21};
        QVERIFY(s.submitDeckData(deck.data()));QSignalSpy sent(&s,&DuelSession::packetSent),side(&s,&DuelSession::sideStarted);
        peer->write(wire::packet(0x15)+wire::packet(1,start()));QTRY_COMPARE(s.info()["gameNumber"].toInt(),1);
        peer->write(wire::packet(0x18,QByteArray::fromHex("01000900")));
        QTRY_COMPARE(s.info()["opponentTime"].toInt(),9);
        peer->write(wire::packet(1,draw(0,10))+wire::packet(1,QByteArray::fromHex("050001")));QTRY_COMPARE(s.info()["ownWins"].toInt(),1);
        const auto completed=s.state().scene();
        QVERIFY(!s.finalResultPending());QCOMPARE(s.property("finalResultPending").toBool(),false);
        QVERIFY(s.resultPending());s.confirmResult();QVERIFY(!s.resultPending());QVERIFY(s.active());
        peer->write(wire::packet(7));QTRY_VERIFY(s.siding());QCOMPARE(side.size(),1);QVERIFY(s.active());QVERIFY(!s.inDuel());QCOMPARE(s.state().scene(),completed);
        auto invalid=deck;invalid.zones[0][0]=99;QVERIFY(!s.submitDeckData(invalid.data()));QCOMPARE(sent.size(),0);
        auto swapped=deck;std::swap(swapped.zones[0][0],swapped.zones[2][0]);
        QVERIFY(s.submitDeckData(swapped.data()));QVERIFY(s.sideSubmitted());QVERIFY(!s.submitDeckData(deck.data()));
        QByteArray expected;wire::u32(expected,3);wire::u32(expected,2);for(const auto& z:swapped.zones)for(auto code:z)wire::u32(expected,code);
        QCOMPARE(sent.last()[0].toInt(),2);QCOMPARE(sent.last()[1].toByteArray(),expected);
        peer->write(wire::packet(2,QByteArray::fromHex("0300000000000000")));QTRY_VERIFY(!s.sideSubmitted());QVERIFY(s.siding());
        QCOMPARE(s.error(),QStringLiteral("请检查换备的卡片和各区张数后重新提交。"));
        QVERIFY(s.submitDeckData(swapped.data()));QVERIFY(s.error().isEmpty());
        peer->write(wire::packet(0x15)+wire::packet(1,start(1)));QTRY_COMPARE(s.info()["gameNumber"].toInt(),2);
        QCOMPARE(s.info()["ownTime"].toInt(),240);QCOMPARE(s.info()["opponentTime"].toInt(),240);
        QCOMPARE(s.info()["timePlayer"].toInt(),-1);QCOMPARE(s.info()["ownWins"].toInt(),1);
        peer->write(wire::packet(0x18,QByteArray::fromHex("01002500")));
        QTRY_COMPARE(s.info()["timePlayer"].toInt(),0);QCOMPARE(s.info()["ownTime"].toInt(),37);
        QVERIFY(!s.siding());QCOMPARE(s.deck().data(),swapped.data());QCOMPARE(s.state().scene()["ownHand"].toList().size(),0);
        peer->write(wire::packet(1,draw(1,11)));
        QTRY_COMPARE(s.state().handSize(1),1);
        const auto cards=client.remainingDeck()["cards"].toList();
        QCOMPARE(cards.size(),1);
        QCOMPARE(cards.first().toMap()["code"].toUInt(),12u);
        peer->write(wire::packet(1,QByteArray::fromHex("050001")));QTRY_COMPARE(s.info()["opponentWins"].toInt(),1);
        peer->write(wire::packet(7));QTRY_VERIFY(s.siding());
        QVERIFY(s.resultPending());QCOMPARE(side.size(),1);
        s.confirmResult();QVERIFY(s.active());QVERIFY(s.siding());QCOMPARE(side.size(),2);
        QVERIFY(s.submitDeckData(deck.data()));
        peer->write(wire::packet(0x15)+wire::packet(1,start())+wire::packet(1,QByteArray::fromHex("050001")));QTRY_COMPARE(s.info()["ownWins"].toInt(),2);
        QCOMPARE(s.info()["gameNumber"].toInt(),3);QVERIFY(s.active());
        QVERIFY(s.resultPending());s.confirmResult();QVERIFY(s.active());
        peer->write(wire::packet(0x16));QTRY_VERIFY(!s.active());QVERIFY(!s.resultPending());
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
    void practiceSelectionGoesStraightToChain() {
        const auto cache=[](QByteArray bytes,const QList<QByteArray>& frames) {
            for(const auto& frame:frames){wire::u32(bytes,frame.size());bytes+=frame;}
            return bytes;
        };
        DuelSession s;s.setPresentationEnabled(true);
        s.description=[](quint32){return QStringLiteral("特殊召唤");};
        QVERIFY(s.loadPractice(cache("YQPR1\n",{start(),move(0,0,0,0,8,2,5,29369059),
            QByteArray::fromHex("46e322c00100080205000802302e021c01"),
            QByteArray::fromHex("0e0002322e021c332e021c")}),true));
        QSignalSpy events(&s,&DuelSession::animationRequested);
        QVERIFY(s.answer(s.request()["serial"].toInt(),{0}));
        const auto response=QByteArray::fromHex("10000101")+QByteArray(8,'\0')
            +QByteArray::fromHex("0000630000000002000000000000");
        QVERIFY(s.loadPractice(cache("YQPD1\n",{QByteArray::fromHex("020400322e021c"),
            QByteArray::fromHex("4701"),response}),false));
        QVERIFY(events.isEmpty());
        QCOMPARE(s.request()["message"].toInt(),16);
        QCOMPARE(s.request()["responseLink"].toMap()["selectedOption"].toUInt(),29369059u*16+2);
        QCOMPARE(s.info()["chainLinks"].toList().first().toMap()["choiceText"].toString(),QStringLiteral("特殊召唤"));
        QCOMPARE(s.messages().count(QStringLiteral("已选择：特殊召唤")),1);
    }
    void selectionBannersFollowPlayerAndObserver() {
        for(int seat:{0,7}) {
            QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
            QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());
            auto peer=server.nextPendingConnection();
            peer->write(room(seat)+wire::packet(1,start(1)));
            QTRY_VERIFY(s.state().started);
            QSignalSpy events(&s,&DuelSession::animationRequested);
            QByteArray batch;
            for(int type:{4,6,7,8,9})for(int player:{1,0}) {
                QByteArray hint;wire::u8(hint,2);wire::u8(hint,type);wire::u8(hint,player);wire::u32(hint,100+player);
                batch+=wire::packet(1,hint);
            }
            peer->write(batch);
            QTRY_COMPARE(s.messages().size(),10);
            QCOMPARE(s.duelHistory().size(),10);
            QCOMPARE(s.duelHistory().first().toMap()["side"].toInt(),0);
            QCOMPARE(s.duelHistory().last().toMap()["side"].toInt(),1);
            QCOMPARE(events.size(),seat==7?10:5);
            for(int i=0;i<events.size();++i) {
                const auto event=events[i][0].toMap();
                QCOMPARE(event["kind"].toString(),QStringLiteral("banner"));
                QCOMPARE(event["text"].toString(),s.messages()[seat==7?i:2*i+1]);
            }
        }
    }
    void replayOmitsNoActionAfterDraw() {
        DuelSession s;
        s.description=[](quint32){return QStringLiteral("什么都不做");};
        const auto hint=QByteArray::fromHex("020400")+wire::integer(1225009*16+4);
        QVERIFY(s.loadReplay(replayCache({start(),QByteArray::fromHex("2800"),
            QByteArray::fromHex("46")+wire::integer(1225009)+QByteArray::fromHex("000400000004000000000001"),
            QByteArray::fromHex("4701"),QByteArray::fromHex("4801"),draw(0,74078255),hint})));
        s.playReplay(false);
        s.seekReplay(6);
        QSignalSpy events(&s,&DuelSession::animationRequested);
        s.stepReplay();
        QVERIFY(events.isEmpty());
        for(int view:{0,1}) {
            if(view)s.swapReplayView();
            const auto rows=s.historyGroups().last().toMap()["branches"].toList();
            QCOMPARE(rows.size(),1);
            QCOMPARE(rows.first().toMap()["kind"],"draw");
            QCOMPARE(s.duelHistory().last().toMap()["kind"],"draw");
        }
    }
    void replayShowsBothSelectionsFromEitherSide() {
        DuelSession s;
        QVERIFY(s.loadReplay(replayCache({start(),QByteArray::fromHex("02090001000000"),QByteArray::fromHex("02090102000000")})));
        s.playReplay(false);
        for(int view:{0,1}) {
            s.seekReplay(1);
            if(view)s.swapReplayView();
            QSignalSpy events(&s,&DuelSession::animationRequested);
            s.stepReplay();s.stepReplay();
            QCOMPARE(events.size(),2);
            QCOMPARE(events[0][0].toMap()["text"].toString(),QStringLiteral("已选择：1"));
            QCOMPARE(events[1][0].toMap()["text"].toString(),QStringLiteral("已选择：2"));
            QCOMPARE(s.messages().size(),2);
        }
    }
    void selectedOptionStaysWithItsChainLink() {
        // 真实练习中仅第二、第三项可选。第一个按钮的响应是 0，正文对应第二项。
        const auto chain=QByteArray::fromHex("46e322c00100080205000802302e021c01");
        const auto card=move(0,0,0,0,8,2,5,29369059);
        const auto options=QByteArray::fromHex("0e0002322e021c332e021c");
        const auto confirmed=QByteArray::fromHex("4701");
        const auto selected=QByteArray::fromHex("020400322e021c");
        const auto choice=[](const DuelSession& s) {
            return s.info()["chainLinks"].toList().value(0).toMap()["selectedOption"].toUInt();
        };
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        s.description=[](quint32){return QStringLiteral("特殊召唤");};
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());
        auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start())+wire::packet(1,card)+wire::packet(1,chain)+wire::packet(1,options));
        QTRY_COMPARE(s.request()["message"].toInt(),14);
        QSignalSpy sent(&s,&DuelSession::packetSent);
        QVERIFY(!s.answer(s.request()["serial"].toInt(),{2}));QCOMPARE(choice(s),0u);
        QVERIFY(s.messages().isEmpty());
        QVERIFY(s.answer(s.request()["serial"].toInt(),{0}));
        QCOMPARE(s.messages(),QStringList{QStringLiteral("已选择：特殊召唤")});
        QCOMPARE(sent.last()[1].toByteArray(),wire::integer(0));
        QCOMPARE(choice(s),29369059u*16+2);
        peer->write(wire::packet(1,confirmed)+wire::packet(1,QByteArray::fromHex("020400332e021c")));
        QTRY_VERIFY(s.info()["chainLinks"].toList().first().toMap()["confirmed"].toBool());
        QCOMPARE(choice(s),29369059u*16+2);
        QCOMPARE(s.info()["chainLinks"].toList().first().toMap()["choiceText"].toString(),QStringLiteral("特殊召唤"));
        DuelSession replay;
        QVERIFY(replay.loadReplay(replayCache({start(),card,chain,QByteArray::fromHex("020401332e021c"),
            QByteArray::fromHex("020400422e021c"),selected,confirmed,QByteArray::fromHex("4a")})));
        replay.seekReplay(5);QCOMPARE(choice(replay),0u);
        replay.seekReplay(7);QCOMPARE(choice(replay),29369059u*16+2);
        replay.swapReplayView();QCOMPARE(choice(replay),29369059u*16+2);
        replay.seekReplay(8);QCOMPARE(choice(replay),0u);
        replay.seekReplay(3);QCOMPARE(choice(replay),0u);
    }
    void chainChoicesFollowDeclarationAndResolution() {
        DuelSession s;
        s.description=[](quint32){return QStringLiteral("自己抽2张");};
        s.cardName=[](quint32){return QStringLiteral("灰流丽");};
        const auto hex=[](const char* value){return QByteArray::fromHex(value);};
        const auto first=hex("46e322c00100080205000802302e021c01");
        const auto second=hex("46e322c00101080205010802302e021c02");
        const auto choice=[&](int n) {
            return s.info()["chainLinks"].toList().value(n-1).toMap()["choiceText"].toString();
        };
        QVERIFY(s.loadReplay(replayCache({start(),first,hex("020400322e021c"),hex("4701"),
            hex("02090005000000"),second,hex("02080101000000"),hex("4702"),
            hex("4802"),hex("02090102000000"),hex("4902"),hex("4801"),hex("02090103000000"),
            hex("4901"),hex("4a"),first})));
        s.playReplay(false);
        s.seekReplay(8);
        QCOMPARE(choice(1),QStringLiteral("自己抽2张"));
        QCOMPARE(choice(2),QStringLiteral("灰流丽"));
        s.seekReplay(13);
        for(int view:{0,1}) {
            if(view)s.swapReplayView();
            QCOMPARE(choice(1),QStringLiteral("自己抽2张、3"));
            QCOMPARE(choice(2),QStringLiteral("灰流丽、2"));
        }
        s.seekReplay(16);
        QCOMPARE(s.info()["chainLinks"].toList().size(),1);
        QVERIFY(choice(1).isEmpty());
        s.seekReplay(2);
        QVERIFY(choice(1).isEmpty());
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
    void replayOverlayRefreshUsesOriginalMaterialAsSource() {
        // 区域更新和此前的移动合为同一个录像步。挂载时素材已消失，入场时又被重新分配。
        DuelSession s;
        const auto clear=QByteArray::fromHex("0600400c0000000000010000000000");
        const auto restore=QByteArray::fromHex("06000410000000000001000100000064000000");
        QVERIFY(s.loadReplay(replayCache({start(),move(0,0,0,0,4,2,1,100),
            move(0,4,2,0,192,0,0,100),clear,move(0,64,0,0,4,0,1,300),restore})));
        s.playReplay(false);
        s.stepReplay();
        const int original=s.state().instanceAt(0,4,2);
        QVERIFY(original>0);
        QSignalSpy animations(&s,&DuelSession::animationRequested);
        s.stepReplay();
        QCOMPARE(animations.size(),1);
        QCOMPARE(animations[0][0].toMap()["card"].toMap()["instance"].toInt(),original);
        s.stepReplay();
        QCOMPARE(animations.size(),3);
        const int restored=s.state().instanceAt(0,132,0,0);
        QVERIFY(restored>0 && restored!=original);
        const auto flight=animations[2][0].toMap();
        QCOMPARE(flight["fromCard"].toMap()["instance"].toInt(),original);
        QCOMPARE(flight["card"].toMap()["instance"].toInt(),restored);
        QCOMPARE(flight["to"].toMap()["location"].toInt(),132);
    }
    void xyzHoldsStayWithTheirHostUntilLandingOrReset() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());
        auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start(1))+wire::packet(1,move(0,0,0,0,4,0,1,100))
            +wire::packet(1,move(0,0,0,0,4,1,1,100)));
        QTRY_VERIFY(s.state().instanceAt(0,4,1)>0);
        const int a=s.state().instanceAt(0,4,0),b=s.state().instanceAt(0,4,1);
        QSignalSpy animations(&s,&DuelSession::animationRequested);
        // 两张同名卡分别挂在不同宿主上。先落下第二只，第一只的占位必须留到整场重载。
        peer->write(wire::packet(1,move(0,4,0,0,192,0,0,100))+wire::packet(1,move(0,4,1,0,192,1,0,100))
            +wire::packet(1,QByteArray::fromHex("070040010c0000000000010000000000"))
            +wire::packet(1,move(0,64,1,0,4,5,1,300)));
        QTRY_COMPARE(animations.size(),4);
        const auto landing=animations[3][0].toMap();
        QCOMPARE(landing["kind"].toString(),"move");
        QCOMPARE(landing["card"].toMap()["instance"].toInt(),b);
        QCOMPARE(landing["to"].toMap()["player"].toInt(),1);
        QCOMPARE(landing["to"].toMap()["sequence"].toInt(),5);
        QCOMPARE(s.state().instanceAt(0,192,0,0),a);
        QCOMPARE(s.state().instanceAt(0,132,5,0),0); // 动画不能替服务端创建素材。
        QByteArray reload=QByteArray::fromHex("a205");
        for(int p=0;p<2;++p) {wire::u32(reload,8000);reload.append(21,0);}
        wire::u8(reload,0);
        peer->write(wire::packet(1,reload));
        QTRY_COMPARE(animations.size(),5);
        QCOMPARE(animations.last()[0].toMap()["kind"].toString(),"overlayClear");
        QCOMPARE(animations.last()[0].toMap()["instance"].toInt(),a);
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
    void openingRpsNeverQueuesNextAction_data() {
        QTest::addColumn<bool>("quick");
        QTest::newRow("normal")<<false;
        QTest::newRow("quick")<<true;
    }
    void openingRpsNeverQueuesNextAction() {
        QFETCH(bool,quick);
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        s.quickAnimation=quick;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0));QTRY_VERIFY(s.joined());s.setPresentationEnabled(true);
        QSignalSpy animations(&s,&DuelSession::animationRequested);
        peer->write(wire::packet(0x15,{})+wire::packet(3,{}));
        QTRY_COMPARE(s.request()["mode"].toString(),QStringLiteral("rps"));
        for(int i=0;i<3;++i) {
            const int previous=s.request()["serial"].toInt();
            QVERIFY(s.answer(previous,{0}));
            const bool tie=i<2;
            peer->write(wire::packet(5,QByteArray::fromHex(tie?"0101":"0103"))+wire::packet(tie?3:4,{}));
            QTRY_COMPARE_WITH_TIMEOUT(s.request()["mode"].toString(),tie?QStringLiteral("rps"):QStringLiteral("turnOrder"),250);
            QCOMPARE(animations.size(),i+1);
            QCOMPARE(animations.last()[0].toMap()["kind"].toString(),QStringLiteral("openingRps"));
            QVERIFY(!s.answer(previous,{0}));
        }
        QVERIFY(s.answer(s.request()["serial"].toInt(),{1}));
        peer->write(wire::packet(1,start(1))+wire::packet(1,draw(1,89631139)));
        QTRY_COMPARE_WITH_TIMEOUT(s.state().scene()["ownHand"].toList().size(),1,250);
        QCOMPARE(s.state().perspectivePlayer,1);
    }
    void openingRpsLossDoesNotQueueStart() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());
        auto peer=server.nextPendingConnection();s.setPresentationEnabled(true);
        peer->write(room(0)+wire::packet(0x15,{})+wire::packet(5,QByteArray::fromHex("0102"))+wire::packet(1,start()));
        QTRY_VERIFY_WITH_TIMEOUT(s.state().started,250);
        QVERIFY(s.request().isEmpty());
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
    void restrictionParameters() {
        const QString source=QStringLiteral(R"lua(
function s.initial_effect(c)
 local a=Effect.CreateEffect(c)
 a:SetType(EFFECT_TYPE_ACTIVATE)
 a:SetOperation(s.op)
 c:RegisterEffect(a)
end
function s.op(e,tp)
 local ac=Duel.GetChainInfo(0,CHAININFO_TARGET_PARAM)
 local b=Effect.CreateEffect(e:GetHandler())
 b:SetType(EFFECT_TYPE_FIELD)
 b:SetProperty(EFFECT_FLAG_PLAYER_TARGET)
 b:SetCode(EFFECT_CANNOT_ACTIVATE)
 b:SetTargetRange(1,0)
 b:SetLabel(ac)
 b:SetValue(s.limit)
 Duel.RegisterEffect(b,tp)
end
function s.limit(e,re)
 local ac=e:GetLabel()
 return re:GetHandler():IsOriginalCodeRule(ac)
end
)lua");
        auto rules=parseRestrictions(10001,source,"这次决斗中不能发动宣言的卡的效果");
        QCOMPARE(rules.size(),1);QCOMPARE(rules.first().parameter,Restriction::Declaration);
        QCOMPARE(rules.first().trigger,Restriction::Operation);
        auto names=[](quint32 c){return c==20002?QStringLiteral("测试怪兽"):QString{};};
        DuelState state;state.restrictionLookup=[rules](quint32){return rules;};
        state.apply(start());state.apply(QByteArray::fromHex("2800"));state.apply(draw(0,10001));
        state.apply(QByteArray(1,70)+wire::integer(10001)+QByteArray::fromHex("000200000002000000000001"));
        state.apply(QByteArray::fromHex("020800")+wire::integer(20002));
        state.apply(QByteArray::fromHex("4701"));state.apply(QByteArray::fromHex("4801"));
        QVERIFY(state.visibleRestrictions(0,names).isEmpty());
        state.apply(QByteArray::fromHex("4901"));state.apply(QByteArray::fromHex("4a"));state.apply(QByteArray::fromHex("2801"));
        auto visible=state.visibleRestrictions(0,names);
        QCOMPARE(visible.size(),1);QVERIFY(visible.first().text.contains("「测试怪兽」"));
        auto filter=[&](QString expr) {
            auto script=source;
            script.replace("EFFECT_CANNOT_ACTIVATE","EFFECT_CANNOT_SPECIAL_SUMMON").replace("SetValue","SetTarget")
                .replace("local ac=e:GetLabel()","").replace("re:GetHandler():IsOriginalCodeRule(ac)",expr);
            return parseRestrictions(10001,script,{}, {},names).first().text;
        };
        QCOMPARE(filter("not c:IsLevel(4) and not c:IsRank(4) and not c:IsLink(3)"),QStringLiteral("只能特召4星、4阶或连接3的怪兽"));
        QCOMPARE(filter("not c:IsRace(RACE_DRAGON) or not c:IsAttribute(ATTRIBUTE_FIRE)"),QStringLiteral("只能特召炎属性的龙族怪兽"));
        QCOMPARE(filter("not c:IsCode(20002)"),QStringLiteral("只能特召「测试怪兽」"));
        QVERIFY(filter("not c:IsCode(99999)").isEmpty());
        QVERIFY(filter("not c:IsRace(RACE_DRAGON) or not c:IsAttribute(ATTRIBUTE_FIRE) or unknown()").isEmpty());
        QVERIFY(filter("c:IsLocation(LOCATION_EXTRA+LOCATION_UNKNOWN)").isEmpty());
        Restriction r;RestrictionValues v;
        r.parameter=Restriction::Race;r.format="只能特召%1怪兽";r.text="原种族限制";
        v.label=0x2020;QCOMPARE(restrictionText(r,v,names),QStringLiteral("只能特召机械族或龙族怪兽"));
        v.label=0x80000000u;QCOMPARE(restrictionText(r,v,names),r.text);
        r.parameter=Restriction::Summons;v.label=3;v.summons=2;v.specials=1;
        QVERIFY(restrictionText(r,v,names).contains("还可进行 1 次"));
        ++v.specials;QCOMPARE(restrictionText(r,v,names),QStringLiteral("不能再召唤、特殊召唤"));
        r.parameter=Restriction::Specials;v.label=2;
        QCOMPARE(restrictionText(r,v,names),QStringLiteral("还可特殊召唤 1 次"));
        r.parameter=Restriction::Activations;v.activations=1;
        QCOMPARE(restrictionText(r,v,names),QStringLiteral("不能再发动卡的效果"));
        r.parameter=Restriction::MarkedMonster;v.checkedMark=true;v.markedCode=0;
        QCOMPARE(restrictionText(r,v,names),QStringLiteral("不能发动怪兽效果"));
        QVERIFY_THROWS_EXCEPTION(wire::Error,state.applyCached(wire::restrictionParameters+QByteArray(12,0)));
        QVERIFY(!state.coreRestrictions);

        // 同一环确有特召完成才认定分支成立，下一批同时特召两只仍只计一次。
        auto perform=[&](bool success) {
            DuelState duel;
            auto rule=rules.first();rule.parameter=Restriction::Summons;rule.expiry=Restriction::End;
            rule.evidence=Restriction::SpecialSuccess;rule.text="合计最多 1 次";
            duel.restrictionLookup=[rule](quint32 code){return code==rule.code?QList<Restriction>{rule}:QList<Restriction>{};};
            duel.apply(start());duel.apply(QByteArray::fromHex("2800"));duel.apply(draw(0,10001));
            duel.apply(QByteArray(1,70)+wire::integer(10001)+QByteArray::fromHex("000200000002000000000001"));
            duel.apply(QByteArray::fromHex("4701"));duel.apply(QByteArray::fromHex("4801"));
            if(success) {
                duel.apply(move(0,1,38,0,4,0,1,123));duel.apply(QByteArray::fromHex("3e7b00000000040001"));
                duel.apply(QByteArray(1,63));
            }
            duel.apply(QByteArray::fromHex("4901"));duel.apply(QByteArray(1,74));
            return duel;
        };
        QVERIFY(perform(false).visibleRestrictions(0).isEmpty());
        auto duel=perform(true);
        QCOMPARE(duel.visibleRestrictions(0).size(),1);
        QVERIFY(duel.visibleRestrictions(0).first().text.contains("还可进行 1 次"));
        for(int j=1;j<=2;++j) {
            duel.apply(move(0,1,38-j,0,4,j,1,123));
            duel.apply(QByteArray::fromHex("3e7b0000000004")+QByteArray(1,char(j))+QByteArray(1,1));
        }
        duel.apply(QByteArray(1,63));
        QCOMPARE(duel.inferredRestrictions.first().values.specials,1);
        QCOMPARE(duel.visibleRestrictions(0).first().text,QStringLiteral("不能再召唤、特殊召唤"));
        duel.apply(QByteArray::fromHex("2801"));QVERIFY(duel.visibleRestrictions(0).isEmpty());
    }
    void sharedRestrictionCosts() {
        const auto script=QStringLiteral(R"lua(
function s.initial_effect(c)
 local a=Effect.CreateEffect(c)
 a:SetType(EFFECT_TYPE_IGNITION)
 a:SetDescription(aux.Stringid(id,0))
 a:SetCost(s.cost)
 c:RegisterEffect(a)
 local b=a:Clone()
 b:SetDescription(aux.Stringid(id,1))
 c:RegisterEffect(b)
end
function s.cost(e,tp,eg,ep,ev,re,r,rp,chk)
 local g=Duel.GetFieldGroup(tp,LOCATION_MZONE,0)
 if chk==0 then return #g>1 end
 local x=Effect.CreateEffect(e:GetHandler())
 x:SetType(EFFECT_TYPE_FIELD)
 x:SetProperty(EFFECT_FLAG_PLAYER_TARGET+EFFECT_FLAG_OATH)
 x:SetCode(EFFECT_CANNOT_SPECIAL_SUMMON)
 x:SetTargetRange(1,0)
 x:SetTarget(function(_e,_c) return not (_c:IsAttribute(ATTRIBUTE_WIND+ATTRIBUTE_EARTH)) end)
 x:SetReset(RESET_PHASE+PHASE_END)
 Duel.RegisterEffect(x,tp)
end
function s.unrelated(e)
 e:Reset()
end
)lua");
        const auto rules=parseRestrictions(10001,script,{});
        QCOMPARE(rules.size(),1);
        QCOMPARE(rules.first().otherDescriptions,QList<quint32>{160017});
        auto s=DuelState{};
        s.restrictionLookup=[rules](quint32){return rules;};
        s.apply(start());s.apply(draw(0,10001));
        for(int i=1;i<=3;++i) {
            auto b=QByteArray(1,70)+wire::integer(10001)+QByteArray::fromHex("00020000000200");
            wire::u32(b,160015+i);wire::u8(b,i);s.apply(b);
            s.apply(QByteArray(1,71)+char(i));
            QCOMPARE(s.inferredRestrictions.size(),qMin(i,2));
        }
        s.apply(QByteArray::fromHex("4b02"));
        s.apply(QByteArray::fromHex("4c01"));
        QCOMPARE(s.inferredRestrictions.size(),1);
        QCOMPARE(s.inferredRestrictions.first().link,1);
        QVERIFY(s.visibleRestrictions(0).first().text.contains("风属性或地属性"));
        auto nested=script;
        nested.replace("Duel.RegisterEffect(x,tp)","if ok then\n Duel.RegisterEffect(x,tp)\n end");
        QCOMPARE(parseRestrictions(10001,nested,{}).first().trigger,Restriction::None);
    }

    void publicRestrictionEvents() {
        using R=Restriction;
        auto duel=[](R::Evidence evidence) {
            R r;r.code=10001;r.trigger=R::Operation;r.expiry=R::End;r.evidence=evidence;
            r.text="限制";r.format="不能发动%1的效果";r.parameter=R::CardName;r.fromZones=1;r.option=160017;
            DuelState s;s.restrictionLookup=[r](quint32 code){return code==r.code?QList<R>{r}:QList<R>{};};
            s.apply(start());s.apply(QByteArray::fromHex("2800"));
            s.apply(move(0,1,39,0,8,0,1,10001));
            s.apply(QByteArray(1,70)+wire::integer(10001)+QByteArray::fromHex("000800000008000000000001"));
            s.apply(QByteArray::fromHex("4701"));s.apply(QByteArray::fromHex("4801"));
            return s;
        };
        const auto solved=QByteArray::fromHex("4901");
        auto s=duel(R::AddedOrSummoned);
        auto hand=move(0,1,38,0,2,0,8,0);hand[13]=0x40;
        s.apply(hand);
        auto hidden=s;hidden.apply(solved);
        QVERIFY(hidden.visibleRestrictions(0).isEmpty());
        s.apply(confirmHand(0,0,20002));
        auto negated=s;negated.apply(QByteArray::fromHex("4c01"));negated.apply(solved);
        QVERIFY(negated.visibleRestrictions(0).isEmpty());
        s.apply(solved);
        const auto rows=s.visibleRestrictions(0,[](quint32 code){return QString::number(code);});
        QCOMPARE(rows.size(),1);QCOMPARE(rows.first().text,QStringLiteral("不能发动「20002」的效果"));
        s=duel(R::SelectedOption);
        auto other=s;
        QVERIFY(s.selectChainOption(0,160017));s.apply(solved);
        QCOMPARE(s.visibleRestrictions(0).size(),1);
        other.apply(QByteArray::fromHex("020400")+wire::integer(160018));other.apply(solved);
        QVERIFY(other.visibleRestrictions(0).isEmpty());
        s=duel(R::DeckReveals);
        s.apply(QByteArray::fromHex("1f010101")+wire::integer(20002)+QByteArray::fromHex("000126"));
        s.apply(solved);QCOMPARE(s.visibleRestrictions(0).size(),1);
        QVERIFY(s.visibleRestrictions(1).isEmpty());
        s=duel(R::ExtraCarrier);
        s.apply(move(0,64,14,0,4,0,1,20002));
        s.apply(QByteArray(1,62)+wire::integer(20002)+QByteArray::fromHex("00040001"));
        auto attempt=s;attempt.apply(solved);QVERIFY(attempt.visibleRestrictions(0).isEmpty());
        s.apply(QByteArray(1,63));s.apply(solved);QCOMPARE(s.visibleRestrictions(0).size(),1);
        s.apply(move(0,4,0,0,16,0,1,20002));s.apply(move(0,16,0,0,4,0,1,20002));
        QVERIFY(s.visibleRestrictions(0).isEmpty());
    }

    void restrictionTargetBranches() {
        using R=Restriction;
        const QString script=QStringLiteral(R"lua(
function s.initial_effect(c)
 local a=Effect.CreateEffect(c)
 a:SetType(EFFECT_TYPE_ACTIVATE)
 a:SetOperation(s.op)
 c:RegisterEffect(a)
end
function s.op(e,tp)
 local tc=Duel.GetFirstTarget()
 if not tc:IsRelateToEffect(e) or not tc:IsFaceup() or not tc:IsType(TYPE_MONSTER) then return end
 local g=Duel.SelectMatchingCard(tp,s.filter,tp,LOCATION_DECK,0,1,1,nil)
 if g:GetCount()>0 then
  Duel.SendtoHand(g,nil,REASON_EFFECT)
  Duel.ConfirmCards(1-tp,g)
 end
 if e:IsHasType(EFFECT_TYPE_ACTIVATE) then
  local x=Effect.CreateEffect(e:GetHandler())
  x:SetType(EFFECT_TYPE_FIELD)
  x:SetProperty(EFFECT_FLAG_PLAYER_TARGET)
  x:SetCode(EFFECT_CANNOT_SPECIAL_SUMMON)
  x:SetTargetRange(1,0)
  x:SetTarget(s.limit(tc:GetOriginalRace()))
  x:SetReset(RESET_PHASE+PHASE_END)
  Duel.RegisterEffect(x,tp)
 end
end
function s.limit(race)
 return function(e,c) return not c:IsRace(race) end
end
)lua");
        auto rules=parseRestrictions(10001,script,{});
        QCOMPARE(rules.size(),1);QCOMPARE(rules.first().evidence,R::FaceUpMonsterRace);
        auto gated=script;
        gated.replace("if e:IsHasType","if not g then return end\n if e:IsHasType");
        const auto nested=parseRestrictions(10001,gated,{});
        QCOMPARE(nested.size(),1);QCOMPARE(nested.first().evidence,R::TargetOriginalRace);
        auto declare=[](const QList<R>& rules) {
            DuelState s;
            s.restrictionLookup=[rules](quint32 code){return code==10001?rules:QList<R>{};};
            s.apply(start());s.apply(QByteArray::fromHex("2800"));
            s.apply(move(0,1,39,0,8,0,1,10001));
            s.apply(move(1,1,39,1,4,0,1,20002));
            s.apply(QByteArray::fromHex("07010400180000008800800011000000200000000200000003000000"));
            s.apply(QByteArray(1,70)+wire::integer(10001)+QByteArray::fromHex("000800000008000000000001"));
            s.apply(QByteArray::fromHex("530101040001"));s.apply(QByteArray::fromHex("4701"));
            return s;
        };
        auto resolve=[](DuelState s) {
            s.apply(QByteArray::fromHex("4801"));s.apply(QByteArray::fromHex("4901"));
            return s.visibleRestrictions(0,{},[](quint32){return 0x2000u;});
        };
        auto s=declare(rules);
        const auto rows=resolve(s);
        QCOMPARE(rows.size(),1);QCOMPARE(rows.first().text,QStringLiteral("只能特召龙族怪兽"));
        QVERIFY(resolve(declare(nested)).isEmpty());
        const auto leave=move(1,4,0,1,16,0,1,20002);
        for(const auto& change:{leave,QByteArray::fromHex("070104000c0000000800000002000000"),
                                QByteArray(1,53)+wire::integer(20002)+QByteArray::fromHex("0104000108"),
                                QByteArray::fromHex("4c01")}) {
            auto other=s;other.apply(change);QVERIFY(resolve(other).isEmpty());
        }
        auto release=script.left(script.indexOf(" if not tc:"))+QStringLiteral(R"lua(
 local ct=tc:GetLink()
 if tc:IsRelateToEffect(e) and not tc:IsImmuneToEffect(e) and Duel.Release(tc,REASON_EFFECT)>0 then
  if Duel.GetLocationCount(tp,LOCATION_MZONE)<ct then return end
  for i=1,ct do
   local token=Duel.CreateToken(tp,30003)
   Duel.SpecialSummonStep(token,0,tp,tp,false,false,POS_FACEUP)
  end
  Duel.SpecialSummonComplete()
 end
)lua")+script.mid(script.indexOf("  local x="));
        release.replace("x:SetTarget(s.limit(tc:GetOriginalRace()))","x:SetLabel(ct)\n  x:SetTarget(s.limit)");
        release.replace(" end\nend\nfunction s.limit(race)\n return function(e,c) return not c:IsRace(race) end",
                        "end\nfunction s.limit(e,c)\n return c:IsLink(e:GetLabel())");
        release.replace("tc","victim").replace("for i=","for n=");
        rules=parseRestrictions(10001,release,{});
        QCOMPARE(rules.size(),1);QCOMPARE(rules.first().evidence,R::ConditionalRelease);
        s=declare(rules);
        QCOMPARE(resolve(s).size(),1);
        auto gone=s;gone.apply(leave);
        const auto lost=resolve(gone);
        QCOMPARE(lost.size(),1);QCOMPARE(lost.first().text,QStringLiteral("不能特召连接 2 的怪兽"));
        s.apply(QByteArray::fromHex("4801"));
        s.apply(leave.chopped(4)+wire::integer(0x42));
        for(int count:{0,1,2}) {
            auto result=s;
            if(count)result.apply(QByteArray(1,63));
            result.apply(QByteArray::fromHex("4901"));
            QCOMPARE(result.visibleRestrictions(0).size(),count==2?1:0);
            if(count==2)break;
            s.apply(move(0,0,0,0,4,count,1,30003));
            s.apply(QByteArray(1,62)+wire::integer(30003)+QByteArray::fromHex("0004")+char(count)+char(1));
        }
    }

    void restrictionRaceCounter() {
        const auto rules=parseRestrictions(10001,QStringLiteral(R"lua(
function s.initial_effect(c)
 local a=Effect.CreateEffect(c)
 a:SetType(EFFECT_TYPE_ACTIVATE)
 a:SetOperation(s.op)
 c:RegisterEffect(a)
end
function s.op(e,tp)
 if not e:IsHasType(EFFECT_TYPE_ACTIVATE) then return end
 Duel.AddCustomActivityCounter(10001,ACTIVITY_CHAIN,s.filter)
 local x=Effect.CreateEffect(e:GetHandler())
 x:SetType(EFFECT_TYPE_FIELD)
 x:SetProperty(EFFECT_FLAG_PLAYER_TARGET)
 x:SetCode(EFFECT_CANNOT_ACTIVATE)
 x:SetTargetRange(1,0)
 x:SetCondition(s.condition)
 x:SetValue(s.limit)
 x:SetReset(RESET_PHASE+PHASE_END,2)
 Duel.RegisterEffect(x,tp)
end
function s.condition(e)
 local tp=e:GetHandlerPlayer()
 return Duel.GetCustomActivityCount(10001,tp,ACTIVITY_CHAIN)~=0
end
function s.filter(re)
 return re:IsActiveType(TYPE_MONSTER) and re:GetHandler():IsRace(RACE_DRAGON)
end
function s.limit(e,re)
 return not (re:IsActiveType(TYPE_MONSTER) and re:GetHandler():IsRace(RACE_DRAGON))
end
)lua"),{});
        QCOMPARE(rules.size(),1);QCOMPARE(rules.first().exemptRace,0x2000u);
        DuelState s;
        s.restrictionLookup=[rules](quint32 code){return code==10001?rules:QList<Restriction>{};};
        s.cardType=[](quint32 code){return code==10001?2u:1u;};
        s.apply(start());s.apply(QByteArray::fromHex("2800"));
        s.apply(move(0,1,39,0,8,0,1,10001));
        const auto spell=QByteArray(1,70)+wire::integer(10001)+QByteArray::fromHex("000800000008000000000001");
        auto solve=[](DuelState& state) {
            state.apply(QByteArray::fromHex("4801"));state.apply(QByteArray::fromHex("4901"));state.apply(QByteArray(1,74));
        };
        s.apply(spell);s.apply(QByteArray::fromHex("4701"));solve(s);
        QCOMPARE(s.visibleRestrictions(0).size(),1);
        auto text=[](const DuelState& state){return state.visibleRestrictions(0).value(0).text;};
        const QString available="除龙族怪兽效果外，本回合还可发动 1 次效果",spent="本回合只能发动龙族怪兽效果";
        QCOMPARE(text(s),available);
        s.apply(move(0,1,38,0,4,0,1,20002));
        const auto monster=QByteArray(1,70)+wire::integer(20002)+QByteArray::fromHex("000400000004000000000001");
        auto race=[](quint32 value){return QByteArray::fromHex("07000400100000008800000011000000")+wire::integer(value);};
        auto hidden=s;hidden.apply(monster);hidden.apply(QByteArray::fromHex("4701"));solve(hidden);
        QCOMPARE(text(hidden),rules.first().text);
        hidden.apply(QByteArray::fromHex("2801"));QCOMPARE(text(hidden),available);
        hidden.apply(QByteArray::fromHex("2800"));QVERIFY(hidden.visibleRestrictions(0).isEmpty());
        auto other=s;
        other.apply(move(1,1,39,1,8,0,1,10001));
        other.apply(QByteArray(1,70)+wire::integer(10001)+QByteArray::fromHex("010800000108000000000001"));
        other.apply(QByteArray::fromHex("4701"));QCOMPARE(text(other),available);
        s.apply(race(0x2020));s.apply(monster);
        auto paid=s;paid.apply(move(0,4,0,0,16,0,1,20002));paid.apply(QByteArray::fromHex("4701"));solve(paid);
        QCOMPARE(text(paid),available);
        s.apply(QByteArray::fromHex("4701"));solve(s);QCOMPARE(text(s),available);
        auto duplicate=s;duplicate.apply(spell);duplicate.apply(QByteArray::fromHex("4701"));solve(duplicate);
        QCOMPARE(duplicate.visibleRestrictions(0).size(),2);
        for(const auto& row:duplicate.visibleRestrictions(0))QCOMPARE(row.text,spent);
        s.apply(race(0x20));s.apply(monster);s.apply(QByteArray::fromHex("4701"));
        QCOMPARE(text(s),spent);
        auto disabled=s;disabled.apply(QByteArray::fromHex("4c01"));solve(disabled);QCOMPARE(text(disabled),spent);
        s.apply(QByteArray::fromHex("4b01"));
        auto changed=s;changed.apply(race(0x2000));solve(changed);QCOMPARE(text(changed),spent);
        solve(s);QCOMPARE(text(s),available);
    }

    void restrictionSummonEvidence() {
        const auto script=QStringLiteral(R"lua(
function s.initial_effect(c)
 local a=Effect.CreateEffect(c)
 a:SetType(EFFECT_TYPE_SINGLE+EFFECT_TYPE_CONTINUOUS)
 a:SetCode(EVENT_SPSUMMON_SUCCESS)
 a:SetCondition(s.check)
 a:SetOperation(s.op)
 c:RegisterEffect(a)
end
function s.check(e)
 return e:GetHandler():IsSummonType(SUMMON_TYPE_LINK)
end
function s.op(e,tp)
 local x=Effect.CreateEffect(e:GetHandler())
 x:SetType(EFFECT_TYPE_FIELD)
 x:SetProperty(EFFECT_FLAG_PLAYER_TARGET)
 x:SetCode(EFFECT_CANNOT_SPECIAL_SUMMON)
 x:SetTargetRange(1,0)
 x:SetReset(RESET_PHASE+PHASE_END)
 Duel.RegisterEffect(x,tp)
end
)lua");
        const auto rules=parseRestrictions(10001,script,{});
        QCOMPARE(rules.size(),1);QCOMPARE(rules.first().evidence,Restriction::LinkSummon);
        auto summon=[&](quint32 reason,bool complete,bool interrupted=false) {
            DuelState s;
            s.restrictionLookup=[rules](quint32 c){return c==10001?rules:QList<Restriction>{};};
            s.apply(start());s.apply(QByteArray::fromHex("2800"));
            s.apply(move(0,1,39,0,4,0,1,20002));
            s.apply(move(0,4,0,0,16,0,1,20002).chopped(4)+wire::integer(reason));
            if(interrupted)s.apply(move(0,1,38,0,16,1,1,30003));
            s.apply(move(0,64,14,0,4,0,1,10001).chopped(4)+wire::integer(0x800));
            s.apply(QByteArray(1,62)+wire::integer(10001)+QByteArray::fromHex("00040001"));
            if(complete)s.apply(QByteArray(1,63));
            return s;
        };
        QVERIFY(summon(0x80008,true).visibleRestrictions(0).isEmpty());
        QVERIFY(summon(0x10000008,false).visibleRestrictions(0).isEmpty());
        QVERIFY(summon(0x10000000,true).visibleRestrictions(0).isEmpty());
        QVERIFY(summon(0x10000008,true,true).visibleRestrictions(0).isEmpty());
        auto s=summon(0x10000008,true);
        QCOMPARE(s.visibleRestrictions(0).size(),1);QVERIFY(s.visibleRestrictions(1).isEmpty());
        s.apply(QByteArray::fromHex("2801"));QVERIFY(s.visibleRestrictions(0).isEmpty());
    }

    void restrictionPublicIdentity() {
        const auto script=QStringLiteral(R"lua(
function s.initial_effect(c)
 local a=Effect.CreateEffect(c)
 a:SetType(EFFECT_TYPE_SINGLE+EFFECT_TYPE_TRIGGER_O)
 a:SetCode(EVENT_TO_GRAVE)
 a:SetOperation(s.search)
 c:RegisterEffect(a)
 local b=Effect.CreateEffect(c)
 b:SetType(EFFECT_TYPE_IGNITION)
 b:SetRange(LOCATION_HAND)
 b:SetOperation(s.other)
 c:RegisterEffect(b)
end
function s.search(e,tp)
 Duel.SendtoHand(g,nil,REASON_EFFECT)
 local tc=g:GetFirst()
 if tc:IsLocation(LOCATION_HAND) then
  local x=Effect.CreateEffect(e:GetHandler())
  x:SetType(EFFECT_TYPE_FIELD)
  x:SetProperty(EFFECT_FLAG_PLAYER_TARGET)
  x:SetCode(EFFECT_CANNOT_ACTIVATE)
  x:SetLabel(tc:GetCode())
  x:SetValue(s.filter)
  x:SetTargetRange(1,0)
  x:SetReset(RESET_PHASE+PHASE_END)
  Duel.RegisterEffect(x,tp)
 end
end
function s.filter(e,re)
 return re:GetHandler():IsCode(e:GetLabel())
end
)lua");
        const auto rules=parseRestrictions(10001,script,{});
        QCOMPARE(rules.size(),1);
        QCOMPARE(rules.first().originZones,16);
        QCOMPARE(rules.first().evidence,Restriction::PublicHand);
        auto play=[&](int loc,bool reveal,bool another=false) {
            DuelState s;
            s.restrictionLookup=[rules](quint32 c){return c==10001?rules:QList<Restriction>{};};
            s.apply(start());s.apply(QByteArray::fromHex("2800"));
            s.apply(move(0,1,39,0,loc,0,1,10001));
            s.apply(QByteArray(1,70)+wire::integer(10001)+QByteArray(1,char(0))+QByteArray(1,char(loc))+
                    QByteArray(3,char(0))+QByteArray(1,char(loc))+QByteArray::fromHex("000000000001"));
            s.apply(QByteArray::fromHex("4701"));s.apply(QByteArray::fromHex("4801"));
            const int slot=loc==2?1:0;
            s.apply(move(0,1,38,0,2,slot,8,20002).chopped(4)+wire::integer(64));
            if(another)s.apply(move(0,1,37,0,2,slot+1,8,30003).chopped(4)+wire::integer(64));
            if(reveal)s.apply(QByteArray::fromHex("1f010101")+wire::integer(20002)+QByteArray::fromHex("0002")+QByteArray(1,char(slot)));
            s.apply(QByteArray::fromHex("4901"));s.apply(QByteArray::fromHex("4a"));
            return s.visibleRestrictions(0,[](quint32 code){return QString::number(code);});
        };
        QVERIFY(play(16,false).isEmpty());
        QVERIFY(play(2,true).isEmpty());
        QVERIFY(play(16,true,true).isEmpty());
        auto visible=play(16,true);
        QCOMPARE(visible.size(),1);
        QVERIFY(visible.first().text.contains("20002"));
    }
    void restrictionInstanceAndSide() {
        using R=Restriction;
        const auto script=QStringLiteral(R"lua(
function s.initial_effect(c)
 local a=Effect.CreateEffect(c)
 a:SetType(EFFECT_TYPE_FIELD)
 a:SetCode(EFFECT_SPSUMMON_PROC)
 a:SetRange(LOCATION_HAND)
 a:SetTargetRange(POS_FACEUP,1)
 c:RegisterEffect(a)
 local b=Effect.CreateEffect(c)
 b:SetType(EFFECT_TYPE_SINGLE)
 b:SetCode(EFFECT_SPSUMMON_COST)
 b:SetOperation(s.pay)
 c:RegisterEffect(b)
end
function s.pay(e,tp)
 local x=Effect.CreateEffect(e:GetHandler())
 x:SetType(EFFECT_TYPE_FIELD)
 x:SetProperty(EFFECT_FLAG_PLAYER_TARGET)
 x:SetCode(EFFECT_CANNOT_SUMMON)
 x:SetTargetRange(1,0)
 x:SetReset(RESET_PHASE+PHASE_END)
 Duel.RegisterEffect(x,tp)
 local y=x:Clone()
 y:SetCode(EFFECT_CANNOT_MSET)
 Duel.RegisterEffect(y,tp)
end
)lua");
        const auto rules=parseRestrictions(10001,script,{});
        QCOMPARE(rules.size(),2);
        QCOMPARE(rules.first().evidence,R::OpposingProcedure);
        auto play=[&](int side,int reason,bool announced) {
            DuelState s;
            s.restrictionLookup=[rules](quint32 c){return c==10001?rules:QList<Restriction>{};};
            s.apply(start());s.apply(QByteArray::fromHex("2800"));
            s.apply(move(0,1,39,0,2,0,8,0));
            s.apply(move(0,2,0,side,4,0,1,10001).chopped(4)+wire::integer(reason));
            s.apply(QByteArray(1,62)+wire::integer(10001)+QByteArray(1,char(side))+QByteArray::fromHex("040001"));
            if(announced)s.apply(QByteArray(1,63));
            return s;
        };
        QVERIFY(play(0,0x800,true).visibleRestrictions(0).isEmpty());
        QVERIFY(play(1,64,true).visibleRestrictions(0).isEmpty());
        QVERIFY(play(1,0x800,false).visibleRestrictions(0).isEmpty());
        auto s=play(1,0x800,true);
        QCOMPARE(s.visibleRestrictions(0).size(),2);
        QVERIFY(s.visibleRestrictions(1).isEmpty());
        s.apply(QByteArray::fromHex("2801"));QVERIFY(s.visibleRestrictions(0).isEmpty());
    }
    void restrictionPhaseAndHelpers() {
        using R=Restriction;
        const auto shared=QStringLiteral(R"lua(
function s.initial_effect(c)
 local e1=aux.AddDrytronSpSummonEffect(c,s.after)
 e1:SetDescription(aux.Stringid(id,1))
end
)lua");
        auto rules=parseRestrictions(10001,shared,{});
        QCOMPARE(rules.size(),1);
        QCOMPARE(rules.first().trigger,R::Cost);QVERIFY(rules.first().oath);
        QCOMPARE(rules.first().originZones,18);
        QCOMPARE(rules.first().description,quint32(10001*16+1));
        const auto skip=QStringLiteral(R"lua(
function s.initial_effect(c)
 local a=Effect.CreateEffect(c)
 a:SetType(EFFECT_TYPE_ACTIVATE)
 a:SetOperation(s.use)
 c:RegisterEffect(a)
end
function s.use(e,tp)
 s.skip(e,tp)
end
function s.skip(e,tp)
 local x=Effect.CreateEffect(e:GetHandler())
 x:SetType(EFFECT_TYPE_FIELD)
 x:SetCode(EFFECT_SKIP_BP)
 x:SetProperty(EFFECT_FLAG_PLAYER_TARGET)
 x:SetTargetRange(1,0)
 x:SetReset(RESET_PHASE+PHASE_BATTLE+RESET_SELF_TURN,1)
 Duel.RegisterEffect(x,tp)
end
)lua");
        auto play=[&](const QString& source) {
            DuelState s;
            const auto parsed=parseRestrictions(10001,source,{});
            s.restrictionLookup=[parsed](quint32 c){return c==10001?parsed:QList<Restriction>{};};
            s.apply(start());s.apply(QByteArray::fromHex("2800"));
            s.apply(move(0,1,39,0,8,0,1,10001));
            s.apply(QByteArray(1,70)+wire::integer(10001)+QByteArray::fromHex("000800000008000000000001"));
            for(auto msg:{"4701","4801","4901","4a"})s.apply(QByteArray::fromHex(msg));
            return s;
        };
        auto s=play(skip);
        QCOMPARE(s.visibleRestrictions(0).size(),1);
        QCOMPARE(s.visibleRestrictions(0).first().expiry,R::NextBattle);
        for(auto msg:{"290002","2801","290800","2800"})s.apply(QByteArray::fromHex(msg));
        QCOMPARE(s.visibleRestrictions(0).size(),1);
        s.apply(QByteArray::fromHex("290800"));QVERIFY(s.visibleRestrictions(0).isEmpty());
        auto draw=play(QString(skip).replace("SKIP_BP","SKIP_DP").replace("PHASE_BATTLE","PHASE_DRAW"));
        draw.apply(QByteArray::fromHex("2801"));
        QCOMPARE(draw.visibleRestrictions(0).size(),1);
        draw.apply(QByteArray::fromHex("2800"));QVERIFY(draw.visibleRestrictions(0).isEmpty());
        auto both=play(QString(skip).replace("SKIP_BP","CANNOT_FLIP_SUMMON").replace("1,0","1,1")
                       .replace("PHASE_BATTLE+RESET_SELF_TURN,1","PHASE_END"));
        for(int p:{0,1})QCOMPARE(both.visibleRestrictions(p).size(),1);
        both.apply(QByteArray::fromHex("2801"));
        for(int p:{0,1})QVERIFY(both.visibleRestrictions(p).isEmpty());
    }
    void automaticRestrictions() {
        const QString source=QStringLiteral(R"lua(
function s.initial_effect(c)
 local a=Effect.CreateEffect(c)
 a:SetType(EFFECT_TYPE_ACTIVATE)
 a:SetCost(s.pay)
 c:RegisterEffect(a)
end
function s.pay(e,tp,eg,ep,ev,re,r,rp,chk)
 if chk==0 then return true end
 local b=Effect.CreateEffect(e:GetHandler())
 b:SetType(EFFECT_TYPE_FIELD)
 b:SetProperty(EFFECT_FLAG_PLAYER_TARGET+EFFECT_FLAG_OATH)
 b:SetCode(EFFECT_CANNOT_SPECIAL_SUMMON)
 b:SetTargetRange(1,0)
 b:SetTarget(s.limit)
 b:SetReset(RESET_PHASE+PHASE_END,2)
 Duel.RegisterEffect(b,tp)
end
function s.limit(e,c)
 return c:IsLocation(LOCATION_EXTRA) and not c:IsAttribute(ATTRIBUTE_WATER)
end
)lua");
        const auto rules=parseRestrictions(10001,source,{});
        QCOMPARE(rules.size(),1);
        QCOMPARE(rules.first().text,QStringLiteral("从额外卡组只能特召水属性怪兽"));
        QCOMPARE(rules.first().trigger,Restriction::Cost);
        QCOMPARE(rules.first().count,2);
        auto modified=[&](const QString& from,const QString& to) {
            return parseRestrictions(10001,QString(source).replace(from,to),{});
        };
        QVERIFY(modified("1,0","0,1").isEmpty());
        QVERIFY(modified("IsAttribute(ATTRIBUTE_WATER)","IsCode(e:GetLabel())").first().text.isEmpty());
        QCOMPARE(modified("PHASE_END,2","PHASE_END,n").first().expiry,Restriction::Unknown);
        QCOMPARE(modified("Duel.RegisterEffect(b,tp)","if ok then\n Duel.RegisterEffect(b,tp)\n end").first().trigger,Restriction::None);
        QVERIFY(modified("IsAttribute(ATTRIBUTE_WATER)","IsRace(RACE_INSECT+RACE_PLANT)").first().text.contains("昆虫族或植物族"));
        const auto own=QByteArray::fromHex("2800"),other=QByteArray::fromHex("2801");
        const auto declare=QByteArray(1,70)+wire::integer(10001)+QByteArray::fromHex("000200000002000000000001");
        const auto paid=QByteArray::fromHex("4701"),end=QByteArray::fromHex("4a");
        const auto disabled=QByteArray::fromHex("4c01"),negated=QByteArray::fromHex("4b01");
        DuelSession s;
        s.restrictionLookup=[rules](quint32){return rules;};
        auto rows=[&]{return s.info()["ownEffects"].toList();};
        QVERIFY(s.loadReplay(replayCache({start(),own,draw(0,10001),declare,paid,disabled,end,other,own})));
        s.seekReplay(4);QVERIFY(rows().isEmpty());
        s.seekReplay(5);QCOMPARE(rows().size(),1);QVERIFY(rows().first().toMap()["inferred"].toBool());
        QCOMPARE(rows().first().toMap()["duration"].toString(),QStringLiteral("至下回合结束"));
        s.seekReplay(8);QCOMPARE(rows().first().toMap()["duration"].toString(),QStringLiteral("至本回合结束"));
        s.seekReplay(9);QVERIFY(rows().isEmpty());
        s.leave();
        QVERIFY(s.loadReplay(replayCache({start(),own,draw(0,10001),declare,paid,negated,end})));
        s.seekReplay(7);QVERIFY(rows().isEmpty());
        auto op=modified("SetCost","SetOperation");
        s.restrictionLookup=[op](quint32){return op;};
        const auto resolving=QByteArray::fromHex("4801"),solved=QByteArray::fromHex("4901");
        s.leave();
        QVERIFY(s.loadReplay(replayCache({start(),own,draw(0,10001),declare,paid,resolving,solved,end})));
        s.seekReplay(6);QVERIFY(rows().isEmpty());
        s.seekReplay(7);QCOMPARE(rows().size(),1);
        s.leave();
        QVERIFY(s.loadReplay(replayCache({start(),own,draw(0,10001),declare,paid,resolving,disabled,solved,end})));
        s.seekReplay(9);QVERIFY(rows().isEmpty());
        QByteArray snapshot=wire::restrictionHeader;
        wire::u8(snapshot,0);wire::u32(snapshot,10001);wire::u16(snapshot,22);wire::u32(snapshot,0);
        wire::u8(snapshot,0);wire::u32(snapshot,0x70000200);wire::u32(snapshot,1);wire::u8(snapshot,0);
        s.leave();
        QVERIFY(s.loadReplay(replayCache({start(),wire::restrictionHeader,own,snapshot,other,wire::restrictionHeader})));
        QCOMPARE(s.replayLength(),3);
        s.seekReplay(2);QCOMPARE(rows().size(),1);QVERIFY(!rows().first().toMap()["inferred"].toBool());
        QCOMPARE(rows().first().toMap()["duration"].toString(),QStringLiteral("至本回合结束"));
        s.swapReplayView();QVERIFY(rows().isEmpty());QCOMPARE(s.info()["opponentEffects"].toList().size(),1);
        s.swapReplayView();s.seekReplay(3);QVERIFY(rows().isEmpty());
        s.seekReplay(2);QCOMPARE(rows().size(),1);
        DuelState remote;
        QVERIFY_THROWS_EXCEPTION(wire::Error,remote.apply(snapshot));
    }
    void attachedRestrictions() {
        // 有真实的公开衍生物出现才能推断分支。移走对应实例后，另一只同名衍生物不延长期限。
        const QString script=QStringLiteral(R"lua(
function s.initial_effect(c)
 local a=Effect.CreateEffect(c)
 a:SetType(EFFECT_TYPE_IGNITION)
 a:SetOperation(s.create)
 c:RegisterEffect(a)
end
function s.create(e,tp)
 if ok then
  local token=Duel.CreateToken(tp,10002)
  Duel.SpecialSummonStep(token,0,tp,tp,false,false,POS_FACEUP)
  local b=Effect.CreateEffect(e:GetHandler())
  b:SetType(EFFECT_TYPE_FIELD)
  b:SetRange(LOCATION_MZONE)
  b:SetProperty(EFFECT_FLAG_PLAYER_TARGET)
  b:SetCode(EFFECT_CANNOT_SPECIAL_SUMMON)
  b:SetAbsoluteRange(tp,1,0)
  b:SetReset(RESET_EVENT+RESETS_STANDARD)
  token:RegisterEffect(b,true)
 end
end
)lua");
        const auto restrictions=parseRestrictions(10001,script,{});
        QCOMPARE(restrictions.size(),1);
        QCOMPARE(restrictions.first().tokenCode,10002u);
        QCOMPARE(restrictions.first().trigger,Restriction::Operation);
        DuelSession s;
        s.cardType=[](quint32 id)->quint32{return id==10002?0x4001:1;};
        s.restrictionLookup=[&](quint32 code){return code==10001?restrictions:QList<Restriction>{};};
        const auto declare=QByteArray(1,70)+wire::integer(10001)+QByteArray::fromHex("000200000002000000000001");
        auto rows=[&]{return s.info()["ownEffects"].toList();};
        const auto resolving=QByteArray::fromHex("4801"),solved=QByteArray::fromHex("4901"),end=QByteArray::fromHex("4a");
        const QList<QByteArray> open{start(),QByteArray::fromHex("2800"),draw(0,10001),declare,QByteArray::fromHex("4701"),resolving};
        QVERIFY(s.loadReplay(replayCache(open+QList<QByteArray>{solved,end})));
        s.seekReplay(s.replayLength());QVERIFY(rows().isEmpty());
        s.leave();
        const auto summon=QByteArray(1,62)+wire::integer(10002)+QByteArray::fromHex("00040001");
        QVERIFY(s.loadReplay(replayCache(open+QList<QByteArray>{
            move(0,0,0,0,4,0,1,10002),summon,QByteArray::fromHex("3f"),solved,end,
            QByteArray::fromHex("2801"),move(0,0,0,0,4,1,1,10002),move(0,4,0,0,0,0,0,10002)})));
        s.seekReplay(s.replayLength()-1);
        QCOMPARE(rows().size(),1);QVERIFY(rows().first().toMap()["inferred"].toBool());
        QCOMPARE(rows().first().toMap()["duration"].toString(),QStringLiteral("衍生物在场期间"));
        s.seekReplay(s.replayLength());QVERIFY(rows().isEmpty());
    }
    void playerEffectDurationsAndPerspective() {
        const auto hint=[](int type,int code,int slot) {
            QByteArray b=QByteArray::fromHex("a500");wire::u8(b,type);wire::u32(b,code*16+slot);return b;
        };
        const auto own=QByteArray::fromHex("2800"),other=QByteArray::fromHex("2801");
        const auto search=hint(6,47605577,3),extra=hint(6,47605577,4),dragon=hint(6,70088809,2);
        DuelSession s;
        s.cardName=[](quint32 code){return code==47605577?QStringLiteral("斯奎兹"):QStringLiteral("调和之天救龙");};
        QVERIFY(s.loadReplay(replayCache({start(),own,search,search,extra,dragon,other,
            hint(7,47605577,3),hint(7,47605577,4),own,hint(7,70088809,2),hint(7,47605577,3)})));
        auto rows=[&]{return s.info()["ownEffects"].toList();};
        s.seekReplay(6);
        QCOMPARE(rows().size(),3);
        QCOMPARE(rows()[0].toMap()["duration"].toString(),QStringLiteral("至本局结束"));
        QCOMPARE(rows()[1].toMap()["source"].toString(),QStringLiteral("斯奎兹"));
        QVERIFY(rows()[1].toMap()["text"].toString().contains("7 阶超量"));
        QCOMPARE(rows()[1].toMap()["duration"].toString(),QStringLiteral("至下回合结束"));
        QCOMPARE(rows()[2].toMap()["duration"].toString(),QStringLiteral("至我方下个回合结束"));
        s.swapReplayView();
        QVERIFY(rows().isEmpty());
        const auto swapped=s.info()["opponentEffects"].toList();
        QCOMPARE(swapped.size(),3);
        QCOMPARE(swapped[2].toMap()["duration"].toString(),QStringLiteral("至对方下个回合结束"));
        s.swapReplayView();
        s.seekReplay(8);
        QCOMPARE(rows().size(),3);
        QCOMPARE(rows()[1].toMap()["duration"].toString(),QStringLiteral("至本回合结束"));
        QCOMPARE(rows()[2].toMap()["duration"].toString(),QStringLiteral("至下回合结束"));
        s.seekReplay(10);
        QCOMPARE(rows().size(),2);
        QCOMPARE(rows()[1].toMap()["duration"].toString(),QStringLiteral("至本回合结束"));
        s.seekReplay(12);
        QVERIFY(rows().isEmpty());
        s.seekReplay(6);
        QCOMPARE(rows().size(),3);
        QCOMPARE(rows()[1].toMap()["duration"].toString(),QStringLiteral("至下回合结束"));
    }
    void openingCountsAndPersistentHints() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));ClientController client;auto& s=client.duelSession();
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        QByteArray counts;for(int n:{42,14,12,60,15,0})wire::u16(counts,n);
        peer->write(room(1)+wire::packet(0x15,{})+wire::packet(9,counts)+wire::packet(3,{}));
        QTRY_COMPARE(s.info()["openingDeckCounts"].toList().size(),2);
        const auto decks=s.info()["openingDeckCounts"].toList();
        QCOMPARE(decks[0].toMap()["main"].toInt(),42);QCOMPARE(decks[0].toMap()["side"].toInt(),12);
        QCOMPARE(decks[1].toMap()["extra"].toInt(),15);QCOMPARE(decks[1].toMap()["side"].toInt(),0);
        s.description=[](quint32 id){return id==789?QStringLiteral("持续提示"):QString{};};
        const auto add=wire::packet(1,QByteArray::fromHex("a50106")+wire::integer(789));
        const auto remove=wire::packet(1,QByteArray::fromHex("a50107")+wire::integer(789));
        peer->write(wire::packet(1,start(1))+add+add);
        QTRY_COMPARE(s.info()["ownHints"].toString(),QStringLiteral("持续提示 ×2"));
        const auto effects=s.info()["ownEffects"].toList();
        QCOMPARE(effects.size(),1);
        QCOMPARE(effects[0].toMap()["text"].toString(),QStringLiteral("持续提示"));
        QVERIFY(effects[0].toMap()["duration"].toString().isEmpty());
        QVERIFY(effects[0].toMap()["source"].toString().isEmpty());
        QVERIFY(!s.info().contains("openingDeckCounts"));QVERIFY(!s.info().contains("opponentHints"));
        peer->write(remove);QTRY_COMPARE(s.info()["ownHints"].toString(),QStringLiteral("持续提示"));
        peer->write(remove);QTRY_VERIFY(!s.info().contains("ownHints"));
        auto query=QByteArray::fromHex("07001000");
        wire::u32(query,16);wire::u32(query,0x80008);wire::u32(query,0x4000001);wire::u32(query,8);
        peer->write(wire::packet(1,move(0,0,0,0,16,0,1,100))+wire::packet(1,query));
        QTRY_VERIFY(s.state().instanceAt(0,16,0)>0);
        const int id=s.state().instanceAt(0,16,0);
        QTRY_COMPARE(client.instanceHints(id,100),QStringLiteral("已用正规方法特殊召唤"));
        QVERIFY(client.instanceHints(id,101).isEmpty());
        const auto number=wire::packet(1,QByteArray::fromHex("a00104000005")+wire::integer(7));
        peer->write(wire::packet(1,move(1,0,0,1,4,0,1,123))+number);
        QTRY_VERIFY(s.state().instanceAt(1,4,0)>0);
        const int monster=s.state().instanceAt(1,4,0);
        QTRY_COMPARE(client.instanceHints(monster,123),QStringLiteral("宣言数字：7"));
        peer->write(wire::packet(1,move(1,4,0,1,16,0,1,123)));
        QTRY_VERIFY(client.instanceHints(monster,123).isEmpty());
        peer->write(wire::packet(1,QByteArray::fromHex("a50106")+wire::integer(38723936)));
        QTRY_VERIFY(client.instanceHints(id,100).isEmpty());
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
    void reconnectPreservesKnownCards() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession s;s.setHandMemory(true);
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        const auto header=room(0)+wire::packet(0x20,wire::utf16("tester",20)+char(0))
            +wire::packet(0x20,wire::utf16("other",20)+char(1));
        peer->write(header);QTRY_COMPARE(s.info()["opponentName"].toString(),"other");
        DeckList deck;deck.zones[0]={10};QVERIFY(s.submitDeckData(deck.data()));
        const auto turn=wire::packet(1,QByteArray::fromHex("2800"));
        peer->write(wire::packet(0x15)+wire::packet(1,start())+turn+wire::packet(1,draw(1,101))
            +wire::packet(1,move(1,2,0,1,8,0,8,0))+wire::packet(1,draw(1,102)));
        const auto card=[&](int l){return s.state().card(s.state().instanceAt(1,l,0));};
        QTRY_COMPARE(card(2)["code"].toInt(),102);
        QCOMPARE(card(8)["code"].toInt(),101);
        QVERIFY(s.reconnectDuel());QTRY_VERIFY(server.hasPendingConnections());peer=server.nextPendingConnection();
        auto stub=start();stub.replace(11,8,QByteArray(8,0));
        QByteArray field=QByteArray::fromHex("a205");
        for(int p:{0,1}) {
            wire::u32(field,8000);field.append(7,0);
            if(p)field+=QByteArray::fromHex("0108");
            field.append(8-p,0);
            for(int count:{40-2*p,p,0,0,15,0})wire::u8(field,count);
        }
        wire::u8(field,0);
        peer->write(header+wire::packet(0x15)+wire::packet(1,stub)+turn+wire::packet(1,field)
            +wire::packet(1,QByteArray::fromHex("070108000800000000000000"))
            +wire::packet(1,QByteArray::fromHex("3802000000"))+wire::packet(0x30));
        QTRY_VERIFY(s.joined() && !s.reconnecting());
        QCOMPARE(s.state().disabledField,2u);
        QCOMPARE(card(8)["code"].toInt(),101);
        QCOMPARE(card(2)["code"].toInt(),102);
        QVERIFY(card(8)["inferred"].toBool() && card(2)["inferred"].toBool());
        QVERIFY(!card(2)["publicHand"].toBool());
        QCOMPARE(s.state().historyCode(1,8,0),0u);
        // 盲选包只给位置，不能把断线前的记忆当成选卡信息。
        peer->write(wire::packet(1,QByteArray::fromHex("0f00000101010000000001020000")));
        QTRY_COMPARE(s.request()["message"].toInt(),15);
        QCOMPARE(s.request()["options"].toList().first().toMap()["code"].toUInt(),0u);
        s.setHandMemory(false);
        QCOMPARE(card(8)["code"].toInt(),0);
        QCOMPARE(card(2)["code"].toInt(),0);
    }
    void reconnectChecksHiddenPositions() {
        // 后攻视角。洗手后推测一张手牌，另有一张里侧怪兽。
        DuelState old;old.apply(start(1));old.rememberOpponentHand=true;old.setHandInference(true);
        old.apply(QByteArray::fromHex("2800"));
        old.apply(draw(0,101));old.apply(move(0,2,0,0,4,1,8,0));
        old.apply(draw(0,102));old.apply(draw(0,0));old.apply(shuffleHand(0,2));
        QByteArray field=QByteArray::fromHex("a205");
        wire::u32(field,8000);field+=QByteArray::fromHex("00010800");field.append(13,0);
        field+=QByteArray::fromHex("250200000f00");
        wire::u32(field,8000);field.append(15,0);field+=QByteArray::fromHex("280000000f0000");
        auto snapshot=old;snapshot.apply(field);
        const auto code=[](const DuelState& state,int l,int i) {
            return state.card(state.instanceAt(0,l,i))["code"].toInt();
        };
        auto same=snapshot;same.resumeTurn(old);
        QCOMPARE(code(same,4,1),101);QCOMPARE(code(same,2,0),102);QCOMPARE(code(same,2,1),0);
        QVERIFY(same.instanceAt(0,4,1)!=old.instanceAt(0,4,1));
        same.apply(confirmHand(0,1,102));
        QCOMPARE(code(same,2,1),102);QCOMPARE(code(same,2,0),0);
        auto changed=snapshot;changed.apply(draw(0,0));changed.resumeTurn(old);
        QCOMPARE(code(changed,2,0),102);QCOMPARE(code(changed,2,2),0);QCOMPARE(code(changed,4,1),101);
        auto smaller=snapshot;smaller.apply(move(0,2,0,0,16,0,1,102));smaller.resumeTurn(old);
        QCOMPARE(code(smaller,2,0),0);QCOMPARE(code(smaller,4,1),101);
        auto known=old;known.apply(confirmHand(0,1,103));
        auto discard=snapshot;discard.apply(move(0,2,0,0,16,0,1,102));discard.resumeTurn(known);
        QCOMPARE(code(discard,2,0),103);
        auto missing=snapshot;missing.apply(move(0,2,0,0,1,0,8,0));missing.resumeTurn(known);
        QCOMPARE(code(missing,2,0),0);QCOMPARE(code(missing,4,1),101);
        auto moved=snapshot;moved.apply(move(0,4,1,0,4,2,8,0));moved.resumeTurn(old);
        QCOMPARE(code(moved,4,2),0);QCOMPARE(code(moved,2,0),102);
        auto revealed=snapshot;revealed.apply(confirmHand(0,0,103));revealed.resumeTurn(old);
        QCOMPARE(code(revealed,2,0),103);
        QCOMPARE(code(revealed,4,1),101); // 手牌身份变化不清除另一张盖卡。
        auto other=snapshot;other.apply(confirmHand(0,1,102));other.resumeTurn(old);
        QCOMPARE(code(other,2,1),102);QCOMPARE(code(other,2,0),0);
        auto again=snapshot;again.resumeTurn(same);
        QCOMPARE(code(again,4,1),101);QCOMPARE(code(again,2,0),0);QCOMPARE(code(again,2,1),102);
        auto next=snapshot;next.turnPlayer=1;next.resumeTurn(old);
        QCOMPARE(code(next,4,1),101);QCOMPARE(code(next,2,0),102);
        snapshot.setHandInference(false);snapshot.resumeTurn(old);
        QCOMPARE(code(snapshot,4,1),0);QCOMPARE(code(snapshot,2,0),0);
    }
    void reconnectRestoresOnlyMatchingEffects() {
        DuelState old;
        for(auto hex:{"040005401f0000401f000028000f0028000f00","2800","290400",
                      "32562d0e05000000000004000100000000","32562d0e05000000000004010100000000",
                      "46562d0e050004000100040061d5e25001","a0000400010663d5e250","4701","4901","4a"})
            old.apply(QByteArray::fromHex(hex));
        const auto hint=[](quint32 code){return QByteArray::fromHex("a50006")+wire::integer(code);};
        constexpr auto duel=47605577*16+3,oneTurn=44451698*16+1;
        old.apply(hint(duel));old.apply(hint(oneTurn));
        Restriction rule;rule.expiry=Restriction::End;
        old.inferredRestrictions.append({0,0,rule});
        rule.expiry=Restriction::Field;
        old.inferredRestrictions.append({0,0,rule,old.instanceAt(0,4,0)});
        // 同名怪兽在两个格子，第一张转为表侧守备。刷新时攻击力以服务器为准。
        const auto field=QByteArray::fromHex("a205401f0000010400010100")+QByteArray(13,0)
            +QByteArray::fromHex("280000000f00401f0000")+QByteArray(15,0)+QByteArray::fromHex("280000000f0000");
        auto fresh=old;fresh.apply(field);
        fresh.apply(QByteArray::fromHex("070004001400000003010000562d0e0500040004d2040000"));
        fresh.apply(QByteArray::fromHex("070004011000000003000000562d0e0500040101"));
        const auto uses=[](const DuelState& s,int i){return s.effectUses(84815190,s.instanceAt(0,4,i),0);};
        auto same=fresh;same.resumeTurn(old);
        QCOMPARE(same.card(same.instanceAt(0,4,0))["attack"].toInt(),1234);
        QCOMPARE(uses(same,0).size(),2);QVERIFY(uses(same,0).first().toMap()["sameInstance"].toBool());
        QCOMPARE(uses(same,1).size(),1);QVERIFY(!uses(same,1).first().toMap()["sameInstance"].toBool());
        QCOMPARE(same.playerHints[0].size(),2);
        QCOMPARE(same.inferredRestrictions.size(),2);
        QCOMPARE(same.inferredRestrictions.last().carrier,same.instanceAt(0,4,0));
        same.apply(QByteArray::fromHex("a0000400040763d5e250"));
        QCOMPARE(uses(same,0).size(),1);
        auto changed=fresh;changed.apply(QByteArray::fromHex("070004000c00000001000000ff000000"));
        changed.resumeTurn(old);
        QCOMPARE(uses(changed,0).size(),1);QVERIFY(!uses(changed,0).first().toMap()["sameInstance"].toBool());
        QCOMPARE(changed.inferredRestrictions.size(),1);
        auto next=fresh;next.turnPlayer=1;next.resumeTurn(old);
        QCOMPARE(uses(next,0).size(),1);QVERIFY(uses(next,0).first().toMap()["faceUpHint"].toBool());
        QVERIFY(uses(next,1).isEmpty());
        QCOMPARE(next.inferredRestrictions.size(),1);
        QVERIFY(next.playerHints[0].contains(duel));QVERIFY(!next.playerHints[0].contains(oneTurn));
    }
    void reconnectKeepsLiveTargetsAndFieldMask() {
        DuelState old;old.apply(start());old.apply(QByteArray::fromHex("2800"));
        old.apply(move(0,0,0,0,4,0,1,101));old.apply(move(1,0,0,1,4,0,1,102));
        old.apply(QByteArray::fromHex("3802000000"));
        const auto link=QByteArray::fromHex("650000000004000100040050060000");
        old.apply(QByteArray(1,70)+link+char(1));
        old.apply(QByteArray::fromHex("530101040001"));old.apply(QByteArray::fromHex("4701"));
        old.apply(QByteArray::fromHex("a50006")+wire::integer(38723936));
        QByteArray field=QByteArray::fromHex("a205");
        for(int p:{0,1})field+=QByteArray::fromHex("401f0000010100")+QByteArray(14,0)+QByteArray::fromHex("280000000f00");
        const auto reload=[&](bool chain,int target) {
            auto s=old;s.apply(field+char(chain)+(chain?link:QByteArray{}));
            s.apply(QByteArray::fromHex("0700040010000000030000006500000000040001"));
            s.apply(QByteArray::fromHex("070104001000000003000000")+wire::integer(target)+QByteArray::fromHex("01040001"));
            return s;
        };
        auto same=reload(true,102);same.resumeTurn(old);
        const auto targets=[](const DuelState& s){return s.info()["chainLinks"].toList().first().toMap()["targets"].toList();};
        QCOMPARE(targets(same),QVariantList{same.instanceAt(1,4,0)});
        QCOMPARE(same.disabledField,2u);
        QVERIFY(same.info()["cannotCheckGrave"].toBool());
        QCOMPARE(same.effectUses(101,same.instanceAt(0,4,0),0).size(),1);
        auto changed=reload(true,103);changed.resumeTurn(old);
        QVERIFY(targets(changed).isEmpty());QCOMPARE(changed.disabledField,0u);
        auto ended=reload(false,102);ended.apply(QByteArray::fromHex("3800000000"));ended.resumeTurn(old,true);
        QCOMPARE(ended.disabledField,0u);
        QVERIFY(!ended.info()["cannotCheckGrave"].toBool());
        const auto used=ended.effectUses(101,ended.instanceAt(0,4,0),0);
        QCOMPARE(used.size(),1);QVERIFY(used.first().toMap()["sameInstance"].toBool());
    }
    void reconnectKeepsMatchAndAcceptsOnlyNewPrompt() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester","match",false,0x1362));
        QTRY_VERIFY(server.hasPendingConnections());auto first=server.nextPendingConnection();
        QByteArray host(20,0);host[5]=1;
        const auto header=wire::packet(0x12,host)+wire::packet(0x13,QByteArray(1,0))
            +wire::packet(0x20,wire::utf16("tester",20)+char(0))+wire::packet(0x20,wire::utf16("other",20)+char(1));
        first->write(header);QTRY_COMPARE(s.info()["opponentName"].toString(),"other");
        QTRY_VERIFY(first->bytesAvailable()>0);const auto hello=first->readAll();
        DeckList deck;deck.zones[0]={10,11};deck.zones[1]={20};deck.zones[2]={12};
        QVERIFY(s.submitDeckData(deck.data()));QTRY_VERIFY(first->bytesAvailable()>0);
        const auto initial=first->readAll();
        first->write(wire::packet(0x15)+wire::packet(1,start())+wire::packet(1,QByteArray::fromHex("050001"))+wire::packet(7));
        QTRY_VERIFY(s.siding());s.confirmResult();
        std::swap(deck.zones[0][0],deck.zones[2][0]);QVERIFY(s.submitDeckData(deck.data()));
        QByteArray chat;wire::u16(chat,0);chat+=wire::utf16("hi",3);
        const auto question=wire::packet(1,QByteArray::fromHex("0d0100000000"));
        first->write(wire::packet(0x15)+wire::packet(1,start(1))+wire::packet(0x19,chat)
            +wire::packet(1,QByteArray::fromHex("2800"))+wire::packet(1,QByteArray::fromHex("2801"))
            +wire::packet(1,QByteArray::fromHex("2800"))+wire::packet(1,QByteArray::fromHex("290400"))
            +wire::packet(1,move(0,1,39,0,16,0,1,123))+wire::packet(1,draw(1,12))+question);
        QTRY_COMPARE(s.request()["message"].toInt(),13);
        const int serial=s.request()["serial"].toInt();
        QVERIFY(!s.canReconnect());QVERIFY(s.answer(serial,{1}));
        // 旧连接发出自动探测但没等到回复，新连接的第一条系统消息仍应正常显示和响铃。
        s.enableServerTips();
        QSignalSpy probes(&s,&DuelSession::packetSent);
        first->write(wire::packet(1,QByteArray(1,3)));
        QTRY_VERIFY(!probes.isEmpty());
        QCOMPARE(probes.first()[0].toInt(),0x16);
        QCOMPARE(wire::text(probes.first()[1].toByteArray()),QStringLiteral("/tip"));
        // 断线前有尚未落位的素材。收到完整重连快照后，移除上一场面的动画占位。
        first->write(wire::packet(1,move(1,0,0,1,192,0,0,12)));
        QTRY_VERIFY(s.state().instanceAt(1,192,0,0));
        QSignalSpy animations(&s,&DuelSession::animationRequested);
        QSignalSpy reset(&s,&DuelSession::replayReset);
        const auto history=s.duelHistory(),chats=s.chatEntries();
        const auto scene=s.state().scene();
        QVERIFY(s.reconnectDuel());QVERIFY(!s.reconnectDuel());QVERIFY(!s.surrender());
        QTRY_VERIFY(server.hasPendingConnections());auto second=server.nextPendingConnection();
        QTRY_COMPARE(second->bytesAvailable(),hello.size());QVERIFY(second->readAll()==hello);
        second->write(header);QTRY_COMPARE(second->bytesAvailable(),initial.size());
        QVERIFY(second->readAll()==initial); // 只验 G1，不能再发准备或旧回答。
        first->disconnectFromHost();QTRY_VERIFY(!s.joined());
        QVERIFY(s.active() && s.inDuel() && s.reconnecting());
        auto stub=start(1);stub.replace(11,8,QByteArray(8,0));
        QByteArray field=QByteArray::fromHex("a205");
        for(int p:{0,1}) {
            wire::u32(field,p?7200:6400);field.append(15,0);
            for(int count:{39,p,1-p,0,15,0})wire::u8(field,count);
        }
        wire::u8(field,0);
        second->write(wire::packet(0x15)+wire::packet(1,stub)+wire::packet(1,QByteArray::fromHex("2800"))
            +wire::packet(1,QByteArray::fromHex("290400"))+wire::packet(1,field)
            +wire::packet(1,QByteArray::fromHex("06001010000000030000007b00000000100001"))
            +wire::packet(1,QByteArray::fromHex("06010210000000030000000b0000000102000a"))
            +wire::packet(0x18,QByteArray::fromHex("00006400")));
        QTest::qWait(60);QCOMPARE(s.state().scene(),scene);QVERIFY(s.reconnecting());
        QVERIFY(reset.isEmpty());
        QSignalSpy sounds(&s,&DuelSession::soundRequested);
        second->write(wire::packet(0x18,QByteArray::fromHex("01005a00"))+chatPacket(8,"Tip: welcome back")+question);
        QTRY_VERIFY(s.joined() && !s.reconnecting());
        QCOMPARE(animations.size(),1);
        QCOMPARE(animations.first()[0].toMap()["kind"].toString(),"overlayClear");
        QCOMPARE(reset.size(),1); // 完整快照清除飞牌、旧 LP 和残光，同包的新询问仍可回答。
        QTRY_COMPARE(s.chatNotice(),QStringLiteral("Tip: welcome back"));
        QCOMPARE(sounds.size(),1);QCOMPARE(sounds.first()[0].toString(),QStringLiteral("chatmessage"));
        QCOMPARE(s.info()["gameNumber"].toInt(),2);QCOMPARE(s.info()["ownWins"].toInt(),1);
        QCOMPARE(s.state().turn,3);QCOMPARE(s.state().phase,4);QCOMPARE(s.state().lp[1],7200);
        QCOMPARE(s.state().scene()["ownHand"].toList().first().toMap()["code"].toInt(),11);
        QCOMPARE(s.recentOpponentCards(),QList<quint32>{123});
        QCOMPARE(s.info()["ownTime"].toInt(),90);QCOMPARE(s.deck().data(),deck.data());
        QCOMPARE(s.duelHistory(),history);QCOMPARE(s.chatEntries(),chats);
        QCOMPARE(s.request()["message"].toInt(),13);QVERIFY(!s.answer(serial,{1}));
        QTRY_COMPARE(second->bytesAvailable(),3);QCOMPARE(second->readAll(),wire::packet(0x15));
        QVERIFY(s.answer(s.request()["serial"].toInt(),{0}));
        QTRY_VERIFY(second->bytesAvailable()>0);QCOMPARE(quint8(second->readAll()[2]),1);
        second->write(wire::packet(1,QByteArray::fromHex("050101"))+wire::packet(0x16));
        second->disconnectFromHost();QTRY_VERIFY(s.resultPending() && !s.active());QVERIFY(!s.canReconnect());
    }
    void reconnectRejectsOtherRoomAndKeepsLastScene() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto first=server.nextPendingConnection();
        const auto header=room(0)+wire::packet(0x20,wire::utf16("tester",20)+char(0));
        first->write(header+wire::packet(0x20,wire::utf16("other",20)+char(1)));
        QTRY_COMPARE(s.info()["opponentName"].toString(),"other");
        DeckList deck;deck.zones[0]={10};QVERIFY(s.submitDeckData(deck.data()));
        first->write(wire::packet(0x15)+wire::packet(1,start())+wire::packet(1,draw(0,10)));
        QTRY_VERIFY(s.canReconnect());const auto scene=s.state().scene();
        QVERIFY(s.reconnectDuel());QTRY_VERIFY(server.hasPendingConnections());
        auto wrong=server.nextPendingConnection();QTRY_VERIFY(wrong->bytesAvailable()>0);wrong->readAll();
        wrong->write(header+wire::packet(0x20,wire::utf16("stranger",20)+char(1)));
        QTRY_VERIFY(s.reconnectFailed());QVERIFY(s.joined());QCOMPARE(wrong->bytesAvailable(),0);
        QVERIFY(s.reconnectDuel());QTRY_VERIFY(server.hasPendingConnections());server.nextPendingConnection();
        first->write(wire::packet(1,QByteArray::fromHex("0d0000000000")));
        QTRY_VERIFY(!s.reconnecting());QVERIFY(!s.request().isEmpty());
        first->disconnectFromHost();QTRY_VERIFY(s.canReconnect());QVERIFY(!s.joined());
        QVERIFY(s.request().isEmpty());QCOMPARE(s.state().scene(),scene);
        QVERIFY(s.reconnectDuel());QTRY_VERIFY(server.hasPendingConnections());
        auto retry=server.nextPendingConnection();
        retry->write(header+wire::packet(0x20,wire::utf16("other",20)+char(1))+wire::packet(0x15)
            +wire::packet(1,start())); // 新开局非零初始牌堆不能覆盖原局。
        QTRY_VERIFY(s.reconnectFailed());QVERIFY(s.canReconnect());QCOMPARE(s.state().scene(),scene);
        QVERIFY(s.reconnectDuel());s.leave();QVERIFY(!s.active());QVERIFY(!s.reconnecting());QVERIFY(!s.canReconnect());
    }
    void effectRpsWaitsForOpponent() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        const auto ask=wire::packet(1,QByteArray::fromHex("8400"));
        peer->write(room(0)+wire::packet(0x15)+wire::packet(1,start())+ask);
        QTRY_COMPARE(s.request()["message"].toInt(),132);
        s.setPresentationEnabled(true);
        QSignalSpy events(&s,&DuelSession::animationRequested);
        QSignalSpy sent(&s,&DuelSession::packetSent);
        const auto serial=s.request()["serial"].toInt();
        QVERIFY(s.answer(serial,{0}));
        QVERIFY(!s.answer(serial,{1}));
        QCOMPARE(sent.size(),1);
        QCOMPARE(sent[0][1].toByteArray(),wire::integer(1));
        QTest::qWait(650);
        QCOMPARE(s.replyWaitSeconds(),-1);
        peer->write(wire::packet(1,QByteArray::fromHex("8505"))+ask);
        QTRY_COMPARE_WITH_TIMEOUT(s.request()["message"].toInt(),132,250);
        QTRY_COMPARE(events.size(),1);
        QCOMPARE(events.first()[0].toMap()["kind"].toString(),QStringLiteral("rps"));
        QVERIFY(!s.answer(serial,{1}));
        QVERIFY(s.answer(s.request()["serial"].toInt(),{2}));
        peer->write(wire::packet(1,QByteArray::fromHex("850b")));
        QTRY_COMPARE(events.size(),2);
        const auto win=events.last()[0].toMap();
        QCOMPARE(win["own"].toInt(),3);QCOMPARE(win["opponent"].toInt(),2);
        QVERIFY(s.request().isEmpty());
        peer->write(wire::packet(1,QByteArray::fromHex("0d0000000000")));
        QTRY_COMPARE(s.request()["message"].toInt(),13);
        QVERIFY(s.answer(s.request()["serial"].toInt(),{1}));
        QTRY_VERIFY(s.replyWaitSeconds()>=0);
    }
    void inactivityWarningSurvivesPendingTip() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        s.enableServerTips();
        QSignalSpy sent(&s,&DuelSession::packetSent),sounds(&s,&DuelSession::soundRequested),
            notices(&s,&DuelSession::chatNoticeReceived);
        const QString name=QStringLiteral("星 海");
        peer->write(room(1)+wire::packet(0x20,wire::utf16(name,20)+char(1))
            +wire::packet(0x15)+wire::packet(1,start())+wire::packet(1,QByteArray(1,3)));
        QTRY_COMPARE(sent.size(),1);
        sounds.clear();
        const auto warning=QStringLiteral("[Server]: 星 海 已经很久没有操作了，若继续挂机，将于20秒后被请出房间");
        peer->write(chatPacket(11,warning)+chatPacket(8,"tip reply"));
        QTRY_COMPARE(sounds.size(),1);
        QCOMPARE(sounds.first()[0].toString(),QStringLiteral("chatmessage"));
        QCOMPARE(notices.size(),0);
        QCOMPARE(s.inactivitySeconds(),20);
        QVERIFY(s.chatMessages().isEmpty());
        s.leave();
        QCOMPARE(s.inactivitySeconds(),0);
    }
    void inactivityWarningTargetsOnlyNamedPlayer() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        const auto warning=QStringLiteral("[Server]: 星 已经很久没有操作了，若继续挂机，将于10秒后被请出房间");
        for(int seat:{0,1,7}) {
            DuelSession s;QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester","",seat==7));
            QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
            const auto other=seat==1 ? QStringLiteral("星") : QStringLiteral("星海");
            peer->write(room(seat)+wire::packet(0x20,wire::utf16(other,20)+char(0))
                +wire::packet(0x20,wire::utf16(QStringLiteral("星"),20)+char(1))
                +wire::packet(0x15)+wire::packet(1,start()));
            QTRY_VERIFY(s.state().started);
            QSignalSpy notices(&s,&DuelSession::chatNoticeReceived);
            peer->write(chatPacket(11,warning)+chatPacket(11,QString(warning).replace("10","0"))
                +chatPacket(0,warning)+chatPacket(8,warning));
            QTRY_COMPARE(notices.size(),3);
            QCOMPARE(s.inactivitySeconds(),0);
            QCOMPARE(s.chatMessages().size(),1);
        }
    }
    void inactivityWarningResyncsAndClears() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(0x20,wire::utf16("Alice",20)+char(0))
            +wire::packet(0x15)+wire::packet(1,start()));
        QTRY_VERIFY(s.state().started);
        QSignalSpy sounds(&s,&DuelSession::soundRequested);
        const auto warn=[&](int seconds) {
            peer->write(chatPacket(11,QStringLiteral("[Server]: Alice 已经很久没有操作了，若继续挂机，将于%1秒后被请出房间").arg(seconds)));
        };
        warn(20);QTRY_COMPARE(s.inactivitySeconds(),20);
        QVERIFY(s.sendChat(" /tip"));QCOMPARE(s.inactivitySeconds(),20);
        QVERIFY(!s.sendChat(" "));QCOMPARE(s.inactivitySeconds(),20);
        peer->write(chatPacket(1,"hello")+chatPacket(11,"[Server]: unrelated"));
        QTRY_COMPARE(s.chatNotice(),QStringLiteral("[Server]: unrelated"));
        QCOMPARE(s.inactivitySeconds(),20);
        sounds.clear();
        warn(10);QTRY_COMPARE(s.inactivitySeconds(),10);
        QTRY_COMPARE(s.inactivitySeconds(),9);
        QCOMPARE(sounds.size(),1);
        QVERIFY(s.sendChat("ok"));QCOMPARE(s.inactivitySeconds(),0);
        warn(1);QTRY_COMPARE(s.inactivitySeconds(),1);QTRY_COMPARE(s.inactivitySeconds(),0);
        QVERIFY(s.active());QCOMPARE(sounds.size(),2);
        warn(10);QTRY_COMPARE(s.inactivitySeconds(),10);
        peer->write(wire::packet(7));QTRY_COMPARE(s.inactivitySeconds(),0);
    }
    void namedWatcherChat() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        QSignalSpy notices(&s,&DuelSession::chatNoticeReceived);
        peer->write(room(0)+chatPacket(9,"Alice: hi: again")+chatPacket(7,"Alice: hi")
            +chatPacket(9,"Bob: &good")+chatPacket(9,"no prefix")+chatPacket(9,"[Server]: notice")
            +chatPacket(8,"Tip: hello")+chatPacket(11,"Bob: unrelated"));
        QTRY_COMPARE(notices.size(),4);
        QCOMPARE(s.chatEntries().size(),3);
        const auto first=s.chatEntries()[0].toMap(),anon=s.chatEntries()[1].toMap();
        QCOMPARE(first["author"].toString(),QString("Alice"));
        QCOMPARE(first["observerAccount"].toString(),QString("Alice"));
        QCOMPARE(first["text"].toString(),QString("hi: again"));
        QCOMPARE(first["side"].toString(),QString("observer"));
        QVERIFY(!first["self"].toBool());
        QCOMPARE(anon["author"].toString(),QStringLiteral("观战者"));
        QVERIFY(!anon.contains("observerAccount"));
        QCOMPARE(anon["text"].toString(),QString("Alice: hi"));
        QCOMPARE(s.chatEntries()[2].toMap()["observerAccount"].toString(),QString("Bob"));
        QCOMPARE(s.chatEntries()[2].toMap()["text"].toString(),QString("&good"));
    }
    void tipRepliesFollowSendOrderWithoutPrefix() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        s.enableServerTips();
        QSignalSpy sent(&s,&DuelSession::packetSent),sounds(&s,&DuelSession::soundRequested),
            notices(&s,&DuelSession::chatNoticeReceived);
        peer->write(room(0)+wire::packet(0x15)+wire::packet(1,start())+wire::packet(1,QByteArray(1,3)));
        QTRY_COMPARE(sent.size(),1);
        QVERIFY(s.sendChat("/tip"));
        QTRY_COMPARE(sent.size(),3); // 自动、手动、自动，三条回复一起到。
        peer->write(chatPacket(1,"player")+chatPacket(7,"observer")+chatPacket(9,"Alice: hello")
            +chatPacket(11,"[Server]: auto")
            +chatPacket(8,"manual")+chatPacket(8,"no prefix")+chatPacket(8,"notice"));
        QTRY_COMPARE(s.chatNotice(),QStringLiteral("notice"));
        QCOMPARE(s.chatEntries().size(),3);
        QCOMPARE(s.chatEntries().last().toMap()["observerAccount"].toString(),QString("Alice"));
        QCOMPARE(notices.size(),2);
        QCOMPARE(notices[0][0].toString(),QStringLiteral("manual"));
        QCOMPARE(notices[1][0].toString(),QStringLiteral("notice"));
        QCOMPARE(sounds.size(),5);
        for(const auto& sound:sounds)QCOMPARE(sound[0].toString(),QStringLiteral("chatmessage"));
    }
    void automaticTipWithChatRestrictionIsSilent() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        s.enableServerTips();
        QSignalSpy sent(&s,&DuelSession::packetSent),sounds(&s,&DuelSession::soundRequested),
            notices(&s,&DuelSession::chatNoticeReceived);
        peer->write(room(0)+wire::packet(0x15)+wire::packet(1,start())+wire::packet(1,QByteArray(1,3)));
        const auto disabled=chatPacket(14,"[Server]: 本房间禁止聊天。");
        const auto banned=chatPacket(11,"[Server]: 您已被禁言！: 请先验证邮箱");
        for(int i=1;i<=3;++i) {
            QTRY_COMPARE(sent.size(),i);
            QCOMPARE(wire::text(sent.last()[1].toByteArray()),QStringLiteral("/tip"));
            peer->write(chatPacket(8,"Tip: auto")+banned
                +wire::packet(0x18,QByteArray::fromHex("01003c00")));
        }
        peer->write(chatPacket(8,"notice"));
        QTRY_COMPARE(s.chatNotice(),QStringLiteral("notice"));
        QCOMPARE(notices.size(),1);
        QCOMPARE(sounds.size(),1);
        // 自动回复附带的限制不能占用排在后面的手动请求。手动回复和限制照常显示。
        QTRY_COMPARE(sent.size(),4);
        QVERIFY(s.sendChat("/tip"));
        peer->write(chatPacket(8,"no prefix")+disabled+chatPacket(8,"Tip: manual")+banned);
        QTRY_COMPARE(notices.size(),3);
        QCOMPARE(notices[1][0].toString(),QStringLiteral("Tip: manual"));
        QCOMPARE(notices[2][0].toString(),QStringLiteral("[Server]: 您已被禁言！: 请先验证邮箱"));
        QCOMPARE(sounds.size(),3);
        // 不吞掉自动回复之后同色的独立系统公告或玩家发言收到的限制提示。
        QTRY_COMPARE(sent.size(),6);
        peer->write(chatPacket(8,"Tip: auto")+chatPacket(11,"[Server]: 你已被禁言：邮箱未验证")
            +chatPacket(8,"notice 2"));
        QTRY_COMPARE(s.chatNotice(),QStringLiteral("notice 2"));
        QCOMPARE(notices.size(),4);
        QTRY_COMPARE(sent.size(),7);
        peer->write(chatPacket(8,"Tip: auto")+chatPacket(11,"[Server]: notice"));
        QTRY_COMPARE(s.chatNotice(),QStringLiteral("[Server]: notice"));
        QVERIFY(s.sendChat("hello"));
        peer->write(banned);
        QTRY_COMPARE(notices.size(),6);
        QCOMPARE(notices.last()[0].toString(),QStringLiteral("[Server]: 您已被禁言！: 请先验证邮箱"));
        QCOMPARE(sounds.size(),6);
        QVERIFY(s.chatMessages().isEmpty());
    }
    void opponentTipsAreSilentAndDoNotMaskActionWait() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        const auto waiting=wire::packet(1,QByteArray(1,3));
        const auto tip=wire::packet(0x16,wire::utf16("/tip",5));
        peer->write(room(0)+wire::packet(0x15)+chatPacket(8,"Tip: welcome")+wire::packet(1,start())+waiting
            +wire::packet(0x18,QByteArray::fromHex("01003c00")));
        QTRY_VERIFY(s.info()["waiting"].toBool());
        QTRY_VERIFY(peer->bytesAvailable()>0);peer->readAll();
        QSignalSpy sounds(&s,&DuelSession::soundRequested),notices(&s,&DuelSession::chatNoticeReceived);
        QSignalSpy sent(&s,&DuelSession::packetSent);
        QTest::qWait(650);QCOMPARE(sent.size(),0);
        QTRY_COMPARE_WITH_TIMEOUT(peer->bytesAvailable(),tip.size(),1100);
        QCOMPARE(peer->readAll(),tip);
        peer->write(chatPacket(8,"Tip: auto")+chatPacket(1,"Tip: player")+chatPacket(8,"notice"));
        QTRY_COMPARE(s.chatNotice(),QStringLiteral("notice"));
        QCOMPARE(notices.size(),1);QCOMPARE(sounds.size(),2);
        QCOMPARE(s.chatMessages().size(),1);QCOMPARE(s.replyWaitSeconds(),-1);
        QVERIFY(s.sendChat("/tip"));
        peer->write(chatPacket(8,"Tip: manual"));
        QTRY_COMPARE(s.chatNotice(),QStringLiteral("Tip: manual"));
        QCOMPARE(notices.size(),2);QCOMPARE(sounds.size(),3);
        QTRY_VERIFY(sent.size()>=4);
        QCOMPARE(s.replyWaitSeconds(),-1);
        QTRY_VERIFY(s.replyWaitSeconds()>=3);
        QVERIFY(sent.size()>=5);
        for(const auto& args:sent) {
            QCOMPARE(args[0].toInt(),0x16);
            QCOMPARE(wire::text(args[1].toByteArray()),QStringLiteral("/tip"));
        }
        peer->write(chatPacket(8,"Tip: recovered"));
        QTRY_COMPARE(s.replyWaitSeconds(),-1);
        QVERIFY(s.info()["waiting"].toBool());
        QCOMPARE(sounds.size(),3);QCOMPARE(notices.size(),2);
        peer->write(wire::packet(1,QByteArray::fromHex("0d0000000000")));
        QTRY_COMPARE(s.request()["message"].toInt(),13);
        QVERIFY(s.answer(s.request()["serial"].toInt(),{1}));
        const auto afterAction=sent.size();
        peer->write(chatPacket(8,"late reply"));
        QTRY_VERIFY(s.replyWaitSeconds()>=1);
        QCOMPARE(sent.size(),afterAction);
        QCOMPARE(notices.size(),2);QCOMPARE(sounds.size(),3);QCOMPARE(s.chatMessages().size(),1);
        peer->disconnectFromHost();QTRY_VERIFY(!s.active());
        QCOMPARE(s.replyWaitSeconds(),-1);
    }
    void opponentTipsRequireSupportedRoomAndPlayer() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession plain,watcher,timed;
        QSignalSpy plainSent(&plain,&DuelSession::packetSent),watcherSent(&watcher,&DuelSession::packetSent),
            timedSent(&timed,&DuelSession::packetSent);
        for(auto s:{&plain,&watcher,&timed}) {
            QVERIFY(s->join("127.0.0.1",server.serverPort(),"tester","",s==&watcher));
            QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
            if(s!=&plain)s->enableServerTips();
            peer->write(room(s==&watcher?7:0)+wire::packet(0x15)+wire::packet(1,start())
                +(s==&timed?wire::packet(0x18,QByteArray::fromHex("01003c00")):wire::packet(1,QByteArray(1,3))));
            QTRY_VERIFY(s->state().started);
        }
        QTRY_COMPARE(timedSent.size(),1);
        QCOMPARE(timedSent[0][0].toInt(),0x16);
        timed.leave();
        QTest::qWait(1150);
        QCOMPARE(timedSent.size(),2);QCOMPARE(timedSent[1][0].toInt(),0x13);
        QCOMPARE(plainSent.size(),0);
        QCOMPARE(watcherSent.size(),1);QCOMPARE(watcherSent[0][0].toInt(),0x21); // 只有入房转观战
    }
    void duelReplyWaitFollowsGamePackets() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        const auto question=wire::packet(1,QByteArray::fromHex("0d0000000000"));
        peer->write(room(0)+wire::packet(0x15,{})+wire::packet(1,start())+question);
        QTRY_COMPARE(s.request()["message"].toInt(),13);
        const auto answer=[&]{return s.answer(s.request()["serial"].toInt(),{1});};
        QVERIFY(answer());
        QCOMPARE(s.replyWaitSeconds(),-1);
        QByteArray chat;wire::u16(chat,1);chat+=wire::utf16("hi",3);
        peer->write(wire::packet(0x19,chat)+wire::packet(0x18,QByteArray::fromHex("01003c00")));
        QTRY_COMPARE(s.chatMessages().size(),1);
        QTRY_VERIFY(s.replyWaitSeconds()>=0);
        peer->write(wire::packet(1,QByteArray(1,char(3))));
        QTRY_VERIFY(s.info()["waiting"].toBool());
        QCOMPARE(s.replyWaitSeconds(),-1);
        peer->write(question);QTRY_VERIFY(!s.request().isEmpty());
        QVERIFY(answer());
        peer->write(wire::packet(1,QByteArray(1,char(1))));
        QTRY_VERIFY(!s.request().isEmpty());
        QTest::qWait(600);
        QCOMPARE(s.replyWaitSeconds(),-1);
        QVERIFY(answer());
        QTRY_VERIFY(s.replyWaitSeconds()>=0);
        peer->disconnectFromHost();QTRY_VERIFY(!s.active());
        QCOMPARE(s.replyWaitSeconds(),-1);
    }
    void presentationOrdersBoardButDoesNotDelayChat() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start()));QTRY_VERIFY(s.state().started);
        s.setPresentationEnabled(true);
        QByteArray chat;wire::u16(chat,8);chat+=wire::utf16("now",4);
        peer->write(wire::packet(1,draw(0,100))+wire::packet(1,move(0,2,0,0,16,0,1,100))+wire::packet(3,{})+wire::packet(0x19,chat));
        QTRY_COMPARE(s.chatNotice(),QStringLiteral("now"));
        QVERIFY(s.chatMessages().isEmpty());
        QCOMPARE(s.state().scene()["ownHand"].toList().size(),1);QVERIFY(s.request().isEmpty());
        QTRY_COMPARE(s.state().scene()["ownGrave"].toList().size(),1);
        QTRY_VERIFY(!s.request().isEmpty());QVERIFY(s.active());
        s.leave();QVERIFY(!s.active());
    }
    void graveTopTracksCardsPresentAtActivation() {
        DuelState s;s.apply(start());
        for(int i=0;i<3;++i) s.apply(move(0,0,0,0,16,i,1,100+i));
        const auto activate=[&](int slot,int number) {
            QByteArray chain(1,char(70));wire::u32(chain,100+slot);
            for(int v:{0,16,slot,0,0,16,slot}) wire::u8(chain,v);
            wire::u32(chain,0);wire::u8(chain,number);s.apply(chain);
        };
        const auto top=[&](int number) {
            return s.info()["chainLinks"].toList().at(number-1).toMap().value("graveTop",-1).toInt();
        };
        activate(0,1);
        s.apply(move(0,0,0,0,16,3,1,103));
        activate(1,2);
        s.apply(QByteArray::fromHex("4802"));
        s.apply(move(0,0,0,0,16,4,1,104));
        s.apply(move(1,0,0,1,16,0,1,200));
        s.apply(move(1,16,0,1,32,0,1,200));
        QCOMPARE(top(1),2);QCOMPARE(top(2),3);
        s.apply(move(0,16,3,0,32,0,1,103));
        QCOMPARE(top(1),2);QCOMPARE(top(2),2);
        s.apply(move(0,16,2,0,32,1,1,102));
        QCOMPARE(top(1),1);QCOMPARE(top(2),1);
        QCOMPARE(s.scene()["ownGrave"].toList().last().toMap()["code"].toUInt(),104u);
    }
    void graveChainDoesNotPromoteReturningCard() {
        DuelState s;s.apply(start());
        s.apply(move(0,0,0,0,16,0,1,100));
        s.apply(move(0,0,0,0,16,1,1,100));
        const int first=s.instanceAt(0,16,0);
        QByteArray chain(1,char(70));wire::u32(chain,100);
        chain+=QByteArray::fromHex("00100000001000");wire::u32(chain,0);wire::u8(chain,1);
        s.apply(chain);
        const auto link=[&]{return s.info()["chainLinks"].toList().first().toMap();};
        QCOMPARE(link()["traceInstance"].toInt(),first);
        QVERIFY(!link()["leftGrave"].toBool());
        s.apply(move(0,16,1,0,32,0,1,100));
        QVERIFY(!link()["leftGrave"].toBool());
        s.apply(move(0,16,0,0,32,1,1,100));
        s.apply(move(0,32,1,0,16,0,1,100));
        QCOMPARE(link()["traceInstance"].toInt(),first);
        QVERIFY(link()["leftGrave"].toBool());
        s.apply(QByteArray::fromHex("4a"));
        s.apply(chain);
        QVERIFY(!link()["leftGrave"].toBool());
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
        const auto firstLink=[&]{return s.info()["chainLinks"].toList().first().toMap();};
        QCOMPARE(firstLink()["currentLocation"].toInt(),16);
        QCOMPARE(firstLink()["traceInstance"].toInt(),source);
        QCOMPARE(firstLink()["targets"].toList(),QVariantList{target});
        s.apply(move(1,4,1,1,16,0,1,200));
        s.apply(move(1,0,0,1,4,1,1,200));
        const int replacement=s.instanceAt(1,4,1);
        QVERIFY(replacement!=target);
        QVERIFY(firstLink()["lostTarget"].toBool());
        QVERIFY(firstLink()["targets"].toList().isEmpty());
        QVERIFY(s.card(target)["targetSources"].toList().isEmpty());
        QVERIFY(s.card(replacement)["targetSources"].toList().isEmpty());
        QCOMPARE(firstLink()["traceInstance"].toInt(),source);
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
    void replayShuffleExtraWithFaceUpCard() {
        for(int count:{15,16}) {
            DuelState state;state.apply(start());state.apply(move(0,0,0,0,64,15,1,500));
            const int faceUp=state.instanceAt(0,64,15);
            QByteArray shuffle=QByteArray::fromHex("2700");wire::u8(shuffle,count);
            for(int i=0;i<count;++i)wire::u32(shuffle,i==15?0:600+i);
            state.apply(shuffle);
            QCOMPARE(state.instanceAt(0,64,15),faceUp);
            QCOMPARE(state.card(faceUp)["code"].toUInt(),500u);
            QVERIFY(!state.card(faceUp)["faceDown"].toBool());
            QCOMPARE(state.card(state.instanceAt(0,64,14))["code"].toUInt(),614u);
            state.apply(QByteArray::fromHex("050101"));
            QCOMPARE(state.winner,1);
        }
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
    void locationTracksHostAndMaterialsAcrossPerspectives() {
        DuelState s;s.apply(start());
        s.apply(move(1,1,39,1,4,3,4,89631139));
        for(int i=0;i<2;++i)s.apply(move(1,1,38-i,1,132,3,i,100+i));
        const auto host=s.instanceAt(1,4,3), material=s.instanceAt(1,132,3,1);
        QVERIFY(host && material);
        QVERIFY(s.locationOf(0).isEmpty() && s.locationOf(-1).isEmpty());
        for(int view:{0,1}) {
            s.perspectivePlayer=view;
            const QVariantMap card{{"player",1^view},{"location",4},{"sequence",3},{"position",4}};
            QCOMPARE(s.locationOf(host),card);
            auto attached=card;
            attached["location"]=132;attached["sub"]=1;
            QCOMPARE(s.locationOf(material),attached);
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
    void replayChatFollowsNetworkAndSteps() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester","",false));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        const auto chat=[](int p){QByteArray b;wire::u16(b,p);return wire::packet(0x19,b+wire::utf16("hello",6));};
        QByteArray yrp("yrp1");wire::u32(yrp,0x1362);wire::u32(yrp,16);yrp.append(20,0);
        yrp+=wire::utf16("first",20)+wire::utf16("second",20);
        wire::u32(yrp,8000);wire::u32(yrp,5);wire::u32(yrp,1);yrp.append(20,0);
        const auto turn=QByteArray::fromHex("2800"),phase=QByteArray::fromHex("290400");
        auto packets=room(0)+chat(0)+wire::packet(1,start(1))+chat(1)+chat(8)+chat(7)
            +chatPacket(9,"Alice: hello")+wire::packet(1,turn)+wire::packet(1,phase)+wire::packet(1,draw(0,100));
        for(int i=0;i<105;++i)packets+=chat(0);
        packets+=wire::packet(0x17,yrp)+chat(0)+wire::packet(1,start())+chat(1)+wire::packet(0x17,yrp);
        peer->write(packets);QTRY_COMPARE(s.unsavedReplayCount(),2);
        QTemporaryDir tmp;
        const auto first=tmp.filePath("1.yrp"),second=tmp.filePath("2.yrp");
        QVERIFY(s.saveReplay(0,QUrl::fromLocalFile(first)));QVERIFY(s.saveReplay(1,QUrl::fromLocalFile(second)));
        const auto lines=readReplaySetup(first).chat;
        QCOMPARE(lines.size(),108);
        QCOMPARE(lines[1].toArray()[4].toInt(),7);
        QCOMPARE(lines[1].toArray()[7].toString(),QString());
        QCOMPARE(lines[2].toArray()[7].toString(),QString("Alice"));
        QCOMPARE(readReplaySetup(second).chat.size(),1);
        QCOMPARE(lines.first().toArray()[4].toInt(),1);
        QCOMPARE(lines.last().toArray()[2].toInt(),90);
        const auto meta=QJsonDocument(QJsonObject{{"players",QJsonArray{"first","second"}},{"chat",lines}}).toJson();
        QByteArray cache="YGEC1\n"+wire::integer(meta.size())+meta;
        const auto hint=QByteArray::fromHex("02030001000000");
        for(const auto& frame:{start(),hint,turn,phase,hint,hint,draw(0,100),hint})cache+=wire::integer(frame.size())+frame;
        DuelSession view;QVERIFY(view.loadReplay(cache));view.playReplay(false);
        QCOMPARE(view.replayLength(),4);
        QCOMPARE(view.chatEntries().size(),3);QCOMPARE(view.chatEntries()[0].toMap()["author"].toString(),QString("second"));
        QCOMPARE(view.chatEntries()[1].toMap()["author"].toString(),QStringLiteral("观战者"));
        QVERIFY(!view.chatEntries()[1].toMap().contains("observerAccount"));
        QCOMPARE(view.chatEntries()[2].toMap()["observerAccount"].toString(),QString("Alice"));
        QCOMPARE(view.replayObservers(1,4),QStringList{"Alice"});
        QVERIFY(view.replayObservers(3,4).isEmpty());
        QVERIFY(!view.chatEntries()[0].toMap()["self"].toBool());
        view.seekReplay(4);QCOMPARE(view.chatEntries().size(),108);
        view.seekReplay(3);view.swapReplayView();QCOMPARE(view.chatEntries().size(),3);
        QCOMPARE(view.chatEntries()[2].toMap()["side"].toString(),QString("observer"));
        QVERIFY(!view.chatEntries()[2].toMap()["self"].toBool());
        QVERIFY(view.chatEntries()[0].toMap()["self"].toBool());
        QVERIFY(view.prepareVideoRange(3,4,0));QVERIFY(view.chatEntries().isEmpty());
        view.advanceVideoStep();view.advanceVideoStep();QCOMPARE(view.chatEntries().size(),105);
        DuelSession muted;QVERIFY(muted.loadReplay(cache,0,0,false));muted.seekReplay(4);
        QVERIFY(!muted.hasReplayChat());QVERIFY(muted.chatEntries().isEmpty());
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
        // 用局内猜拳演出模拟队列积压，开局消息排队时聊天必须立即以新的编号显示。
        peer->write(wire::packet(1,QByteArray::fromHex("8509"))+chat(0)+chat(1)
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
        QTRY_COMPARE(s.chatNotice(),QStringLiteral("hello"));
        QCOMPARE(s.chatMessages().size(),7);
        QCOMPARE(s.chatMessages()[4],s.chatMessages()[2]);QCOMPARE(s.chatMessages()[5],s.chatMessages()[3]);
        QCOMPARE(s.chatMessages()[6],QStringLiteral("观战者：hello"));
        QCOMPARE(s.chatEntries()[6].toMap()["side"].toString(),QStringLiteral("observer"));
        QCOMPARE(s.chatEntries().size(),7);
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
        for(const QString& message:{QStringLiteral("你好，测试聊天！"),QStringLiteral("/tip"),QStringLiteral("&stick_tongue"),QString(255,'x')}) {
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
    void exactSumCandidates() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0));QTRY_VERIFY(s.joined());
        struct Case {
            int target,min,max;
            QList<quint32> required,values;
            QVariantList selected,visible;
            bool valid,complete;
        };
        const Case cases[]={
            // 同一合计 6 可以来自 6 或 3+3，张数不同，不能合并。
            {8,3,3,{},{6,3,3,2},{},{1,2,3},false,false},
            {8,1,2,{},{6,1,1,2},{0},{0,3},false,false},
            {8,1,3,{},{6,1,1,2},{0},{0,1,2,3},false,false},
            {8,1,3,{},{6,1,1,2},{0,2},{0,1,2},false,false},
            {8,1,3,{},{6,1,1,2},{0,2,1},{0,1,2},true,true},
            // 必选卡只计入合计，双值只取其一。已达标时仍可追加两张。
            {8,1,1,{3},{9,4,5,0},{},{2},false,false},
            {8,1,3,{},{quint32(8<<16)|4,2,2,0},{0},{0,1,2},true,false},
            {8,1,2,{},{quint32(5<<16)|3,8},{},{1},false,false},
            {100000,1,1,{},{1,0x800186a0u},{},{1},false,false}
        };
        for(const auto& c:cases) {
            QByteArray b=QByteArray::fromHex("170000");wire::u32(b,c.target);
            wire::u8(b,c.min);wire::u8(b,c.max);
            int seq=0;
            for(const auto& group:{c.required,c.values}) {
                wire::u8(b,int(group.size()));
                for(auto value:group) {
                    wire::u32(b,89631139);wire::u8(b,0);wire::u8(b,1);wire::u8(b,seq++);wire::u32(b,value);
                }
            }
            const int previous=s.request()["serial"].toInt();peer->write(wire::packet(1,b));
            QTRY_VERIFY(s.request()["serial"].toInt()!=previous);
            const int serial=s.request()["serial"].toInt();
            const auto preview=s.materialSelection(serial,c.selected);
            QVariantList indices;
            for(const auto& item:preview["options"].toList())indices.append(item.toMap().value("index"));
            QCOMPARE(indices,c.visible);
            QCOMPARE(preview["valid"].toBool(),c.valid);
            QCOMPARE(preview["complete"].toBool(),c.complete);
            QVERIFY(s.materialSelection(previous,c.selected).isEmpty());
        }
    }
    void materialSelectionCandidates() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0));QTRY_VERIFY(s.joined());
        QSignalSpy sent(&s,&DuelSession::packetSent);
        const auto ask=[&](int low,int high,QList<quint32> values,QList<quint32> required={}) {
            // high 为零时是合计至少 low，否则是解放区间。
            QByteArray b=QByteArray::fromHex(high?"140001":"170100");
            if(high) {wire::u8(b,low);wire::u8(b,high);}
            else {wire::u32(b,low);wire::u16(b,0);}
            int seq=0;
            const auto group=[&](const QList<quint32>& cards) {
                wire::u8(b,int(cards.size()));
                for(auto value:cards) {
                    wire::u32(b,89631139);wire::u8(b,0);wire::u8(b,4);wire::u8(b,seq++);
                    if(high)wire::u8(b,value);else wire::u32(b,value);
                }
            };
            if(!high)group(required);
            group(values);
            const int previous=s.request()["serial"].toInt();peer->write(wire::packet(1,b));
            QTRY_VERIFY(!s.request().isEmpty() && s.request()["serial"].toInt()!=previous);
            sent.clear();
        };
        const auto check=[&](QVariantList selected,QVariantList visible,bool valid,bool complete) {
            const int serial=s.request()["serial"].toInt();
            const auto preview=s.materialSelection(serial,selected);
            QVariantList indices;
            for(const auto& item:preview["options"].toList())indices.append(item.toMap().value("index"));
            QCOMPARE(indices,visible);
            QCOMPARE(preview["valid"].toBool(),valid);
            QCOMPARE(preview["complete"].toBool(),complete);
            QCOMPARE(s.materialSelectionComplete(serial,selected),complete);
            QVERIFY(sent.isEmpty());
        };
        // 必选 5 可以搭配 4 超出目标，但搭配 8 会多余，搭配 2 也无法继续。
        ask(8,0,{8,4,2},{5});
        check({},{1},false,false);
        check({1},{1},true,true);
        QVERIFY(s.answer(s.request()["serial"].toInt(),{1}));
        QCOMPARE(sent.size(),1);
        QCOMPARE(sent.last()[1].toByteArray(),QByteArray::fromHex("020001"));
        // 原版试选当前卡的两个值，其余未选卡只用较小值补足。
        const quint32 dual=(8u<<16)|1u;
        ask(8,0,{dual,2});
        check({},{0},false,false);
        ask(8,0,{dual,2,5});
        check({0},{0,1,2},true,false);
        check({0,1},{0,1,2},false,false);
        check({0,1,2},{0,1,2},true,true);
        // 双解放可单独确认，也可按一只继续选。范围允许时到达下限仍可追加。
        ask(2,2,{2,1});
        check({0},{0,1},true,false);
        check({0,1},{0,1},true,true);
        ask(2,3,{1,2,1});
        check({0,2},{0,1,2},true,false);
        // 合成三值报文验证候选过滤后仍按原下标和点选顺序回传。
        ask(4,4,{3,1,1});
        check({2},{0,2},false,false);
        check({2,0},{0,2},true,true);
        QVERIFY(s.answer(s.request()["serial"].toInt(),{2,0}));
        QCOMPARE(sent.size(),1);
        QCOMPARE(sent.last()[1].toByteArray(),QByteArray::fromHex("020200"));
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
        QSignalSpy received(&s,&DuelSession::chatNoticeReceived);
        QByteArray notices;
        for(int i=0;i<=101;++i) {
            QByteArray notice;wire::u16(notice,8);notice+=wire::utf16(QString::number(qMin(i,100)),4);
            notices+=wire::packet(0x19,notice);
        }
        peer->write(notices);
        QTRY_COMPARE(s.chatNotice(),QStringLiteral("100"));
        QTRY_COMPARE(received.size(),102);
        QCOMPARE(received[100][0].toString(),QStringLiteral("100"));
        QCOMPARE(received[101][0].toString(),QStringLiteral("100"));
        QCOMPARE(s.chatOffset(),0);
        QCOMPARE(s.chatEntries().size(),1);
        QCOMPARE(s.chatMessages(),QStringList{QStringLiteral("Alice：你好 <b>测试</b>")});
        QVERIFY(s.messages().isEmpty());
        s.leave();QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
        QVERIFY(s.chatMessages().isEmpty());
        QVERIFY(s.chatEntries().isEmpty());
        QVERIFY(s.chatNotice().isEmpty());
    }
    void synchroPreviewUsesNextRequestOnly() {
        for(int scenario=0;scenario<5;++scenario) {
            QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
            s.materialInfo=[scenario](quint32 code)->QVariantMap {
                if(code==100)return {{"type",0x2001},{"level",8},{"script",scenario==4?
                    "aux.AddSynchroProcedure(c,aux.Tuner(nil),aux.NonTuner(nil),1)":
                    "aux.AddSynchroProcedure(c,nil,aux.NonTuner(nil),1)"}};
                return {{"type",code<3?0x1011:0x11},{"level",code==1?2:code==2?3:code==3?5:6}};
            };
            QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester",""));
            QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
            QByteArray frames=room(0)+wire::packet(1,start());
            for(int i=0;i<5;++i)frames+=wire::packet(1,move(0,0,0,0,4,i,1,qMin(i+1,4)));
            peer->write(frames+wire::packet(1,QByteArray::fromHex("0b0000016400000000400000000000000000")));
            QTRY_COMPARE(s.request()["message"].toInt(),11);
            QVERIFY(s.answer(s.request()["serial"].toInt(),{0}));
            const auto hint=wire::packet(1,QByteArray::fromHex("02030000020000"));
            peer->write(hint+wire::packet(1,QByteArray::fromHex("0f000101010201000000000400000200000000040100")));
            QTRY_COMPARE(s.request()["message"].toInt(),15);
            const int serial=s.request()["serial"].toInt();
            const auto plans=s.request()["synchroPlans"].toList();
            if(scenario==4) {QVERIFY(plans.isEmpty());continue;}
            QCOMPARE(plans.size(),3);
            const auto id=[&](int slot){return s.state().instanceAt(0,4,slot);};
            QSignalSpy sent(&s,&DuelSession::packetSent);
            QVERIFY(!s.answerSynchro(serial,{id(0),id(2)}));
            QVERIFY(!s.answerSynchro(serial-1,{id(0),id(3)}));
            QVERIFY(!s.answerSynchro(serial,{id(0),id(3),id(3)}));
            QCOMPARE(sent.size(),0);
            QVERIFY(s.answerSynchro(serial,{id(0),id(3)}));
            QCOMPARE(sent.size(),1);
            QCOMPARE(sent[0][1].toByteArray(),QByteArray::fromHex("0100"));
            if(scenario==3) {
                peer->write(wire::packet(1,QByteArray::fromHex("0d0000000000")));
                QTRY_COMPARE(s.request()["message"].toInt(),13);
                QVERIFY(s.answer(s.request()["serial"].toInt(),{0}));
                sent.clear();
            }
            // 同名卡排在前面，必须依据实例重新取得下标。候选或贡献变化时停在真实选择上。
            QByteArray sum=QByteArray::fromHex("170000080000000101010100000000040002000000");
            wire::u8(sum,scenario==1?1:2);
            for(int slot:{4,3}) {
                if(scenario==1 && slot==3)break;
                wire::u32(sum,4);sum+=QByteArray::fromHex("0004");wire::u8(sum,slot);
                wire::u32(sum,scenario==2 && slot==3?5:6);
            }
            peer->write(hint+wire::packet(1,sum));
            if(scenario==0) {
                QTRY_COMPARE(sent.size(),2);
                QCOMPARE(sent[1][1].toByteArray(),QByteArray::fromHex("020001"));
                QVERIFY(s.request().isEmpty());
                peer->write(wire::packet(1,QByteArray::fromHex("01")));
            }
            QTRY_COMPARE(s.request()["message"].toInt(),23);
            QCOMPARE(sent.size(),scenario==0?2:scenario==3?0:1);
            QVERIFY(s.active());
        }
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
    void ownClockPreemptsQueuedAnimations() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester","",false));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start()));QTRY_VERIFY(s.state().started);
        s.setPresentationEnabled(true);s.setChainMode(2);
        QSignalSpy sent(&s,&DuelSession::packetSent),events(&s,&DuelSession::animationRequested);
        const auto timed=wire::packet(0x18,QByteArray::fromHex("00000500"));
        const auto quick=wire::packet(1,QByteArray::fromHex("10000000")+QByteArray(8,'\0'));
        // 先播阶段，再分包收到计时。已在排队的抽牌及下一阶段仍要按序更新。
        peer->write(wire::packet(1,QByteArray::fromHex("290200")));
        QTRY_COMPARE(events.size(),1);
        s.setAnimationBusy(true);
        peer->write(wire::packet(1,draw(0,89631139))+wire::packet(1,QByteArray::fromHex("290400"))+timed+quick);
        QTRY_COMPARE_WITH_TIMEOUT(s.request()["message"].toInt(),16,120);
        QCOMPARE(s.info()["ownTime"].toInt(),5);
        QCOMPARE(s.info()["timePlayer"].toInt(),0);
        QCOMPARE(s.state().phase,4);QCOMPARE(s.state().handSize(0),1);
        QCOMPARE(events.size(),3);QCOMPARE(sent.size(),1);
        QCOMPARE(sent.first()[0].toInt(),0x15);
        const int serial=s.request()["serial"].toInt();
        QVERIFY(s.answer(serial,{0}));QVERIFY(!s.answer(serial,{0}));
        QCOMPARE(sent.size(),2);QCOMPARE(sent.last()[0].toInt(),1);
        QCOMPARE(s.info()["timePlayer"].toInt(),-1);
        // 已经确认计时时，后到的一批移动不能再挂起队列，也不能吞掉下一次自动答复。
        peer->write(timed);QTRY_COMPARE(sent.size(),3);
        QByteArray batch;
        for(int i=0;i<3;++i)batch+=wire::packet(1,move(0,1,38-i,0,16,i,1,89631139));
        peer->write(batch+wire::packet(1,QByteArray::fromHex("1300a3a9570501")));
        QTRY_COMPARE_WITH_TIMEOUT(sent.size(),4,120);
        QCOMPARE(sent.last()[0].toInt(),1);QCOMPARE(sent.last()[1].toByteArray(),wire::integer(1));
        QCOMPARE(s.state().zoneSize(0,16),3);
        QCOMPARE(s.info()["timePlayer"].toInt(),-1);
        s.setAnimationBusy(false);
        peer->write(wire::packet(0x18,QByteArray::fromHex("01000500"))
            +wire::packet(1,QByteArray::fromHex("290800"))+wire::packet(1,QByteArray::fromHex("290001")));
        QTRY_COMPARE(s.state().phase,8);
        QCOMPARE(sent.size(),4);
        QTRY_COMPARE(s.state().phase,256);
        // 掷骰期间计时和聊天照常处理。同包的第二次掷骰与询问分别等待退场。
        events.clear();
        connect(&s,&DuelSession::animationRequested,&s,[&s](const QVariantMap& event) {
            if(event["kind"]=="dice")s.setTableDisplay("dice");
        });
        const auto roll=wire::packet(1,QByteArray::fromHex("83010106"));
        peer->write(roll+timed+roll+quick+chatPacket(8,"rolling"));
        QTRY_COMPARE(s.chatNotice(),QString("rolling"));
        QTRY_COMPARE(events.size(),1);
        QCOMPARE(sent.size(),5);
        QCOMPARE(sent.last()[0].toInt(),0x15);
        QVERIFY(s.request().isEmpty());
        s.setTableDisplay({});
        QTRY_COMPARE(events.size(),2);
        QVERIFY(s.request().isEmpty());
        s.setTableDisplay({});
        QTRY_COMPARE(s.request()["message"].toInt(),16);
        QVERIFY(s.answer(s.request()["serial"].toInt(),{0}));
        QCOMPARE(sent.size(),6);
    }
    void phasePrecedesQuickResponse() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"tester","",false));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(1,start()));QTRY_VERIFY(s.state().started);
        s.setPresentationEnabled(true);s.setChainMode(2);
        QSignalSpy events(&s,&DuelSession::animationRequested);
        QElapsedTimer elapsed;elapsed.start();
        QList<qint64> times;
        connect(&s,&DuelSession::animationRequested,this,[&](const QVariantMap&){times.append(elapsed.elapsed());});
        qint64 promptTime=-1;
        connect(&s,&DuelSession::requestChanged,this,[&]{
            if(!s.request().isEmpty() && promptTime<0)promptTime=elapsed.elapsed();
        });
        // 一次收包内连续出现两个阶段和快速时点询问。
        const auto quick=wire::packet(1,QByteArray::fromHex("10000000")+QByteArray(8,'\0'));
        peer->write(wire::packet(1,QByteArray::fromHex("2801"))
                    +wire::packet(1,QByteArray::fromHex("290200"))
                    +wire::packet(1,QByteArray::fromHex("290400"))+quick);
        QTRY_VERIFY(promptTime>=0);
        QCOMPARE(s.state().phase,4);
        QCOMPARE(s.request()["message"].toInt(),16);
        QCOMPARE(events.size(),2);
        const auto first=events[0][0].toMap(),second=events[1][0].toMap();
        QCOMPARE(first["style"].toString(),QStringLiteral("phase"));
        QCOMPARE(first["turn"].toInt(),1);
        QCOMPARE(first["turnPlayer"].toInt(),1);
        QCOMPARE(first["previousPhase"].toInt(),0);
        QCOMPARE(first["phase"].toInt(),2);
        QCOMPARE(second["previousPhase"].toInt(),2);
        QCOMPARE(times.size(),2);
        QCOMPARE(first["duration"].toInt(),400);
        QCOMPARE(second["duration"].toInt(),400);
        QVERIFY(!first.contains("hold") && !second.contains("hold"));
        // 连续阶段与下一条询问都等完整播报，不额外追加一次等待。
        QVERIFY(times[1]-times[0]>=395 && times[1]-times[0]<480);
        QVERIFY(promptTime-times[1]>=395 && promptTime-times[1]<480);
        QVERIFY(s.answer(s.request()["serial"].toInt(),{0}));
        events.clear();
        peer->write(wire::packet(1,QByteArray::fromHex("290800"))
                    +wire::packet(1,QByteArray::fromHex("291000"))
                    +wire::packet(1,QByteArray::fromHex("292000"))
                    +wire::packet(1,QByteArray::fromHex("294000"))
                    +wire::packet(1,QByteArray::fromHex("291000"))
                    +wire::packet(1,QByteArray::fromHex("298000"))+quick);
        QTRY_VERIFY(!s.request().isEmpty());
        QCOMPARE(events.size(),1);
        QCOMPARE(events.first()[0].toMap()["phase"].toInt(),8);
        QCOMPARE(events.first()[0].toMap()["duration"].toInt(),400);
        QVERIFY(!events.first()[0].toMap().contains("hold"));
        QVERIFY(s.answer(s.request()["serial"].toInt(),{0}));
        events.clear();
        for(const auto& phase:{"290001","290002","2800","290100"})peer->write(wire::packet(1,QByteArray::fromHex(phase)));
        QTRY_COMPARE(events.size(),3);
        for(const auto& event:events)QCOMPARE(event[0].toMap()["duration"].toInt(),400);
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
    void activationDependsOnTriggerEvent() {
        auto script=[](quint32 code) {
            QFile f(QFINDTESTDATA("../../script/c"+QString::number(code)+".lua"));
            return f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.readAll()) : QString();
        };
        // 神碑之泉只在条件中引用发动的速攻魔法。忍者要取那批怪兽，圣天树按该次伤害回复。
        const auto fountain=script(92107604),ninja=script(15198996),tree=script(39880350);
        QVERIFY(!ninja.isEmpty() && !tree.isEmpty());
        auto merge=[](const QString& lua) {return eventIndependentActivation(lua,92107604,92107604u*16,8,5);};
        QVERIFY(merge(fountain));
        QVERIFY(!eventIndependentActivation(ninja,15198996,15198996u*16,2,0));
        QVERIFY(!eventIndependentActivation(tree,39880350,39880350u*16,4,2));
        QVERIFY(!eventIndependentActivation(fountain,92107604,92107604u*16,8,0));
        QVERIFY(!merge({}));
        QVERIFY(!merge(QString(fountain).replace("Stringid(id,1)","Stringid(id,0)")));
        QVERIFY(!merge(QString(fountain).replace("s.operation(e,tp,eg","s.operation(e,tp,cards")));
        QVERIFY(!merge(QString(fountain).replace("e3:SetTarget(s.target)","e3:SetTarget(aux.unknown)")));
        QVERIFY(!merge(QString(fountain).replace("e3:SetTarget(s.target)","e3:SetTarget(s.target)\n\te3:SetCost(s.condition)")));
        QVERIFY(!merge(QString(fountain).replace("Duel.Draw(tp,ct","Duel.Draw(tp,ev")));
        QVERIFY(!merge(QString(fountain).replace("Duel.Draw(tp,ct","Duel.Draw(tp,Duel.GetChainEvent(0)")));
    }
    void repeatedChainEventsKeepOriginalResponses() {
        constexpr quint32 field=77103950,bird=94145021;
        QHash<quint32,QString> scripts;
        for(auto code:{field,bird}) {
            QFile f(QFINDTESTDATA("../../script/c"+QString::number(code)+".lua"));
            QVERIFY(f.open(QIODevice::ReadOnly));
            scripts.insert(code,QString::fromUtf8(f.readAll()));
        }
        auto entry=[](quint32 code,int location,int sequence,int id) {
            QByteArray b(2,'\0');wire::u32(b,code);
            for(int v:{0,location,sequence,1})wire::u8(b,v);
            wire::u32(b,code*16+id);return b;
        };
        const auto destroy=entry(field,8,5,1),lock=entry(bird,2,0,0),second=entry(bird,2,1,0);
        const auto other=entry(bird,2,0,1);
        auto check=[&](int special,const QList<QByteArray>& entries,int count,int choice,int expected,int reads=1) {
            QByteArray b;wire::u8(b,16);wire::u8(b,0);wire::u8(b,entries.size());wire::u8(b,special);
            b.append(8,'\0');for(const auto& e:entries)b+=e;
            QByteArray cache="YQPR1\n";
            for(const auto& frame:{start(),move(0,1,39,0,8,5,1,field),draw(0,bird),draw(0,bird),b}) {
                wire::u32(cache,frame.size());cache+=frame;
            }
            DuelSession s;QSignalSpy sent(&s,&DuelSession::practiceResponse);
            int lookups=0;
            s.materialInfo=[&](quint32 code){++lookups;return QVariantMap{{"script",scripts.value(code)}};};
            QVERIFY(s.loadPractice(cache,true));QCOMPARE(sent.size(),0);
            QCOMPARE(lookups,reads);
            const auto options=s.request()["options"].toList();
            QCOMPARE(options.size(),count+1);QVERIFY(options.last().toMap()["decline"].toBool());
            QVERIFY(s.answer(s.request()["serial"].toInt(),{options[choice].toMap()["index"]}));
            QCOMPARE(sent.size(),1);QCOMPARE(sent.first()[0].toByteArray(),wire::integer(expected));
        };
        check(0x7f,{destroy,destroy,destroy},1,0,0);
        check(2,{lock,lock},1,1,-1);
        check(4,{lock,lock,second,lock},2,1,2);
        check(4,{lock,other,lock,other},3,2,3,2);
        check(2,{lock,second},2,1,1,0);
        scripts.clear();
        check(2,{lock,lock},2,1,1);
    }
    void practiceRpsKeepsUndoAndOnlyManualInputTakesControl() {
        for(bool automatic:{true,false}) {
            QByteArray cache="YQPR1\n";
            for(const auto& frame:{start(),QByteArray::fromHex("8400")}) {
                wire::u32(cache,frame.size());cache+=frame;
            }
            DuelSession s;
            QSignalSpy input(&s,&DuelSession::playerInput),sent(&s,&DuelSession::practiceResponse);
            QVERIFY(s.loadPractice(cache,true));
            const auto serial=s.request()["serial"].toInt();
            QVERIFY(automatic?s.answerAutomaticRps(serial,1):s.answer(serial,{1}));
            QVERIFY(!s.answerAutomaticRps(serial,2));
            QCOMPARE(input.size(),automatic?0:1);
            QCOMPARE(sent.size(),1);
            QVERIFY(sent.first()[1].toBool());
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
            if(c.ask) {
                QTRY_VERIFY(!s.request().isEmpty());QCOMPARE(sent.size(),0);
                QCOMPARE(s.request()["triggerChoice"].toBool(),c.special==0x7f);
                QCOMPARE(s.request()["respondingToChain"],QVariant(false));
                QVERIFY(s.answer(s.request()["serial"].toInt(),{0}));
            }
            else {QTRY_COMPARE(sent.size(),1);QVERIFY(s.request().isEmpty());QCOMPARE(sent[0][1].toByteArray(),wire::integer(-1));}
        }
    }
    void allTimingWaitsForEmptyResponsesOnOpponentTurn() {
        DuelSession s;s.setChainMode(2);
        s.description=[](quint32 id) {
            if(id==23)return QStringLiteral("即将结束主要阶段");
            if(id==26)return QStringLiteral("结束阶段中");
            return QString::number(id);
        };
        const auto feed=[&](const QList<QByteArray>& frames,bool reset=false) {
            QByteArray cache=reset?"YQPR1\n":"YQPD1\n";
            for(const auto& frame:frames){wire::u32(cache,frame.size());cache+=frame;}
            return s.loadPractice(cache,reset);
        };
        QVERIFY(feed({start(),QByteArray::fromHex("2801"),QByteArray::fromHex("290400"),
                      move(0,0,0,1,4,0,1,89631139)},true));
        QSignalSpy sent(&s,&DuelSession::practiceResponse);
        const auto empty=QByteArray::fromHex("10000000")+QByteArray(8,'\0');
        auto checkEmpty=[&](const QByteArray& event,const QString& context) {
            sent.clear();
            QVERIFY(feed({event,empty}));
            QCOMPARE(sent.size(),0);
            QCOMPARE(s.request()["message"].toInt(),16);
            QCOMPARE(s.request()["title"].toString(),QStringLiteral("没有可以发动的效果"));
            if(!context.isEmpty())QCOMPARE(s.request()["eventContext"].toString(),context);
            QVERIFY(s.answer(s.request()["serial"].toInt(),{0}));
            QCOMPARE(sent.size(),1);QCOMPARE(sent[0][0].toByteArray(),wire::integer(-1));
        };
        QVERIFY(!s.pauseOnEmptySummon());
        for(int msg:{60,62,64}) {
            QByteArray attempt(1,char(msg));wire::u32(attempt,89631139);attempt+=QByteArray::fromHex("01040001");
            sent.clear();
            QVERIFY(feed({attempt,empty}));
            QVERIFY(s.request().isEmpty());
            QCOMPARE(sent.size(),1);QCOMPARE(sent[0][0].toByteArray(),wire::integer(-1));
            checkEmpty(QByteArray(1,char(msg+1)),{});

            s.setPauseOnEmptySummon(true);
            checkEmpty(attempt,{});
            for(int mode:{0,1,3}) {
                s.setChainMode(mode);sent.clear();
                QVERIFY(feed({attempt,empty}));
                QVERIFY(s.request().isEmpty());QCOMPARE(sent.size(),1);
            }
            s.setChainMode(2);s.setPauseOnEmptySummon(false);
            QVERIFY(feed({QByteArray(1,char(msg+1))}));
        }
        // 真正能无效召唤的卡必须可选，随后对该卡的连锁响应也应停下。
        QByteArray attempt(1,char(60));wire::u32(attempt,89631139);attempt+=QByteArray::fromHex("01040001");
        QByteArray available=QByteArray::fromHex("10000100")+QByteArray(10,'\0');
        wire::u32(available,41420027);available+=QByteArray::fromHex("00080000");wire::u32(available,0);
        sent.clear();
        QVERIFY(feed({move(0,1,39,0,8,0,8,41420027),attempt,available}));
        QCOMPARE(sent.size(),0);QCOMPARE(s.request()["options"].toList().size(),2);
        QVERIFY(s.answer(s.request()["serial"].toInt(),{0}));
        QCOMPARE(sent.size(),1);QCOMPARE(sent[0][0].toByteArray(),wire::integer(0));
        QByteArray chain(1,char(70));wire::u32(chain,41420027);
        chain+=QByteArray::fromHex("000800000008000000000001");
        QVERIFY(feed({chain}));
        checkEmpty(QByteArray::fromHex("4701"),{});
        QVERIFY(feed({QByteArray::fromHex("4a")}));
        checkEmpty(QByteArray::fromHex("02010017000000"),QStringLiteral("即将结束主要阶段"));
        // 仅切换阶段不应自行生成询问。
        QVERIFY(feed({QByteArray::fromHex("290002")}));
        QCOMPARE(s.state().phase,0x200);
        QVERIFY(s.request().isEmpty());
        checkEmpty(QByteArray::fromHex("0201001a000000"),QStringLiteral("结束阶段中"));
        s.setChainMode(3);sent.clear();
        QVERIFY(feed({empty}));
        QCOMPARE(sent.size(),1);QVERIFY(s.request().isEmpty());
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
        QCOMPARE(s.request()["eventContext"].toString(),QStringLiteral("战斗阶段结束时"));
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
        QCOMPARE(s.request()["effectCode"].toUInt(),123u);
        QCOMPARE(s.request()["effectName"].toString(),QStringLiteral("奶油蛋糕杯猫☆味美喵"));
        QCOMPARE(s.request()["effectZone"].toString(),QStringLiteral("手卡"));
        QCOMPARE(s.request()["effectDescription"].toUInt(),221u);
        QCOMPARE(s.request()["title"].toString(),QStringLiteral("是否在[手卡]发动[奶油蛋糕杯猫☆味美喵]的诱发类效果？\n稍后将询问其他可以发动的效果。"));
    }
    void endPhaseKeepsMandatoryEffectsInIgnoreMode() {
        QByteArray chain=QByteArray::fromHex("10000300");chain.append(8,'\0');
        for(int i=0;i<3;++i) {
            wire::u8(chain,i==1?1:0);wire::u8(chain,i!=0);wire::u32(chain,89631139);
            chain+=QByteArray::fromHex("00020000");wire::u32(chain,0);
        }
        QByteArray cache="YQPR1\n";
        for(const auto& frame:{start(),draw(0,89631139),QByteArray::fromHex("290002"),chain}) {
            wire::u32(cache,frame.size());cache+=frame;
        }
        DuelSession s;s.setChainMode(1);
        QSignalSpy sent(&s,&DuelSession::practiceResponse);
        QVERIFY(s.loadPractice(cache,true));
        QCOMPARE(sent.size(),0);
        QCOMPARE(s.state().phase,512);
        const auto options=s.request()["options"].toList();
        QCOMPARE(options.size(),3);
        for(int i=0;i<3;++i) {
            QCOMPARE(options[i].toMap()["mandatoryEffect"].toBool(),i!=0);
            QCOMPARE(options[i].toMap()["operationEffect"].toBool(),i==1);
        }
        QVERIFY(s.answer(s.request()["serial"].toInt(),{options[2].toMap()["index"]}));
        QCOMPARE(sent.size(),1);
        QCOMPARE(sent.first()[0].toByteArray(),wire::integer(2));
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
    void handMemoryIsOptInAndDiscardsOnlyGuesses() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession session;
        QVERIFY(!session.handMemory());
        session.cardType=[](quint32){return 4u;};
        QVERIFY(session.join("127.0.0.1",server.serverPort(),"tester",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        const auto& state=session.state();
        const auto card=[&](int l,int s){return state.card(state.instanceAt(1,l,s));};
        peer->write(room(0)+wire::packet(1,start())+wire::packet(1,draw(1,101))+wire::packet(1,draw(1,102))
            +wire::packet(1,shuffleHand(1,2))+wire::packet(1,QByteArray::fromHex("2800")));
        QTRY_COMPARE(state.turn,1);
        QCOMPARE(card(2,0)["code"].toUInt(),0u);
        QCOMPARE(card(2,1)["code"].toUInt(),0u);
        session.setHandMemory(true);
        QCOMPARE(card(2,0)["code"].toUInt(),0u);
        peer->write(wire::packet(1,confirmHand(1,0,101))+wire::packet(1,confirmHand(1,1,102))
            +wire::packet(1,shuffleHand(1,2))+wire::packet(1,move(1,2,0,1,8,0,8,0))
            +wire::packet(1,draw(1,103))+wire::packet(1,QByteArray::fromHex("2801")));
        QTRY_COMPARE(state.turn,2);
        QVERIFY(card(8,0)["inferred"].toBool());QVERIFY(card(2,0)["inferred"].toBool());
        QSignalSpy refresh(&session,&DuelSession::stateChanged);
        session.setHandMemory(false);
        QVERIFY(!refresh.isEmpty());
        QCOMPARE(card(8,0)["code"].toUInt(),0u);QCOMPARE(card(2,0)["code"].toUInt(),0u);
        QCOMPARE(card(2,1)["code"].toUInt(),103u);
        session.setHandMemory(true);
        QCOMPARE(card(8,0)["code"].toUInt(),0u);QCOMPARE(card(2,0)["code"].toUInt(),0u);
    }
    void liveHandKeepsRevealsAcrossMaskedRefreshAndShuffle() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));DuelSession session;
        session.setHandMemory(true);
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
        DuelState state;state.apply(start());state.rememberOpponentHand=true;state.setHandInference(true);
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
    void mixedHandPrefersTrapsThenQuickPlayWhenSetting() {
        DuelState state;state.apply(start());state.rememberOpponentHand=true;state.setHandInference(true);
        state.cardType=[](quint32 code){return code==101 ? 2u : code==102 ? 0x10002u : 4u;};
        for(int code:{101,102,103,104,0}) state.apply(draw(1,code));
        state.apply(shuffleHand(1,5));
        state.apply(confirmHand(1,3,104));
        state.apply(draw(1,105));
        const auto card=[&](int l,int s){return state.card(state.instanceAt(1,l,s));};
        // 前两次都从猜为普通魔法的位置盖放，最后从未知位置盖。
        for(auto [hand,slot,expected]:{std::tuple{0,0,103},std::tuple{1,1,102},std::tuple{2,2,101}}) {
            const int instance=state.instanceAt(1,2,hand);
            state.apply(move(1,2,hand,1,8,slot,8,0));
            QCOMPARE(state.instanceAt(1,8,slot),instance);
            QCOMPARE(card(8,slot)["code"].toInt(),expected);
            QVERIFY(card(8,slot)["inferred"].toBool());
        }
        QCOMPARE(card(2,0)["code"].toInt(),0);
        QCOMPARE(card(2,1)["code"].toInt(),104);
        QCOMPARE(card(2,2)["code"].toInt(),105);
        // 实际翻开的是速攻魔法，原先猜在另一格的速攻魔法应换成陷阱。
        state.confirmIdentity(1,8,0,0,102);
        QCOMPARE(card(8,0)["code"].toInt(),102);QVERIFY(!card(8,0)["inferred"].toBool());
        QCOMPARE(card(8,1)["code"].toInt(),103);QVERIFY(card(8,1)["inferred"].toBool());
    }
    void mixedHandKeepsOriginalSetGuessOnEqualPriority() {
        DuelState state;state.apply(start());state.rememberOpponentHand=true;state.setHandInference(true);
        state.cardType=[](quint32){return 4u;};
        for(int code:{101,102,0}) state.apply(draw(1,code));
        state.apply(shuffleHand(1,3));
        state.apply(move(1,2,1,1,8,0,8,0));
        QCOMPARE(state.card(state.instanceAt(1,8,0))["code"].toInt(),102);
        QCOMPARE(state.card(state.instanceAt(1,2,0))["code"].toInt(),101);
    }
    void hiddenDrawOnlyInheritsAnUnshuffledRevealedTop() {
        DuelState state;state.apply(start());state.rememberOpponentHand=true;state.setHandInference(true);
        const auto top=QByteArray::fromHex("1e01017b000000010127");
        state.apply(top);state.apply(draw(1,0));
        QCOMPARE(state.card(state.instanceAt(1,2,0))["code"].toUInt(),123u);
        state.apply(top);state.apply(QByteArray::fromHex("2001"));state.apply(draw(1,0));
        QCOMPARE(state.card(state.instanceAt(1,2,1))["code"].toUInt(),0u);
        QCOMPARE(state.card(state.instanceAt(1,2,0))["code"].toUInt(),123u);
    }
    void activationCorrectsHandAndPositionChangeCorrectsSet() {
        DuelState state;state.apply(start());state.rememberOpponentHand=true;state.setHandInference(true);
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
        DuelState state;state.apply(start());state.rememberOpponentHand=true;state.setHandInference(true);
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
        DuelState state;state.apply(start());state.rememberOpponentHand=true;state.setHandInference(true);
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
    void spectatorRevealsNeverNeedInput() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"watcher","",true));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        const auto reveal=wire::packet(1,QByteArray::fromHex("1f000001af23de00000000"));
        peer->write(room(7)+wire::packet(0x15)+wire::packet(1,start(0x10))+reveal+wire::packet(0x30));
        QTRY_VERIFY(s.watchAvailable());
        QVERIFY(s.request().isEmpty()); // 进房同步跳过旧弹窗
        QSignalSpy sent(&s,&DuelSession::packetSent);
        peer->write(reveal+wire::packet(1,QByteArray::fromHex("2800")));
        QTRY_VERIFY(s.request()["autoDismiss"].toBool());
        QCOMPARE(s.state().turn,0);
        s.seekWatch(0);
        QVERIFY(s.request().isEmpty());
        s.watchLatest();
        QCOMPARE(s.state().turn,1);
        peer->write(reveal+wire::packet(1,QByteArray::fromHex("2801")));
        QTRY_VERIFY(s.request()["localOnly"].toBool());
        QTRY_COMPARE_WITH_TIMEOUT(s.state().turn,2,3000);
        QVERIFY(s.request().isEmpty());
        QCOMPARE(sent.size(),0);
    }
    void duelistStillConfirmsPublicCards() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"player",""));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(0)+wire::packet(0x15)+wire::packet(1,start())
            +wire::packet(1,QByteArray::fromHex("1f000001af23de00000000"))
            +wire::packet(1,QByteArray::fromHex("2800")));
        QTRY_VERIFY(s.request()["localOnly"].toBool());
        QVERIFY(!s.request()["autoDismiss"].toBool());
        QCOMPARE(s.state().turn,0);
        QSignalSpy sent(&s,&DuelSession::packetSent);
        QVERIFY(s.answer(s.request()["serial"].toInt(),{0}));
        QTRY_COMPARE(s.state().turn,1);
        QCOMPARE(sent.size(),0);
    }
    void spectatorStartsAtFirstStepAndCatchesUp() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession s;
        s.setPresentationEnabled(true);
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"viewer","room",true));
        s.markArenaDuel();
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        QSignalSpy animations(&s,&DuelSession::animationRequested);
        QSignalSpy sounds(&s,&DuelSession::soundRequested);
        peer->write(room(7)+wire::packet(0x15)+wire::packet(1,start(0x10))
            +wire::packet(1,draw(1,0)));
        QTRY_COMPARE(s.state().handSize(1),1);
        QVERIFY(!s.watchAvailable());
        peer->write(wire::packet(1,QByteArray::fromHex("2800"))+wire::packet(1,draw(0,0))
            +wire::packet(0x30));
        QTRY_VERIFY(s.watchAvailable());
        // 收齐进房历史时自动从开局播放，不能先露出最新场面或播放整批音效。
        QVERIFY(!s.watchLive() && s.watchPlaying());
        QCOMPARE(s.watchLength(),3);
        QCOMPARE(s.watchPosition(),0);
        QCOMPARE(s.watchTurns(),QList<int>{2});
        QCOMPARE(s.state().turn,0);
        QCOMPARE(s.state().handSize(0),0);
        QCOMPARE(s.state().handSize(1),0);
        QCOMPARE(animations.size(),0);
        QCOMPARE(sounds.size(),0);
        QTRY_COMPARE(s.state().handSize(1),1);
        QVERIFY(!s.state().seesPrivateCards(1) && !s.state().seesPrivateCards(0));
        QVERIFY(!s.replayMode());
        QTRY_VERIFY(s.watchLive());
        QCOMPARE(s.watchPosition(),3);
        QCOMPARE(s.state().handSize(0),1);
        QCOMPARE(s.state().turn,1);
        const auto history=s.duelHistory();
        s.seekWatch(0);
        QVERIFY(!s.watchLive() && !s.watchPlaying());
        QCOMPARE(s.state().handSize(1),0);
        QVERIFY(s.duelHistory().size()<history.size());
        s.playWatch(true);
        QTRY_COMPARE(s.state().handSize(1),1);
        s.playWatch(false);
        QVERIFY(!s.state().seesPrivateCards(1) && !s.state().seesPrivateCards(0));
        QVERIFY(!s.replayMode());
        const auto paused=s.watchPosition();
        const auto count=animations.size();
        peer->write(wire::packet(1,QByteArray::fromHex("5b00e8030000"))+chatPacket(1,"hello"));
        QTRY_COMPARE(s.watchLength(),4);
        QVERIFY(s.chatMessages().isEmpty());
        QCOMPARE(s.state().lp[0],8000);
        QCOMPARE(s.watchPosition(),paused);
        s.watchLatest();
        QVERIFY(s.watchLive());
        QCOMPARE(s.watchPosition(),4);
        QCOMPARE(s.state().lp[0],7000);
        QCOMPARE(s.state().handSize(0),1);
        QTRY_COMPARE(s.chatMessages().size(),1);
        QCOMPARE(animations.size(),count);
        s.playWatch(false);
        QVERIFY(!s.watchLive());
        QCOMPARE(s.state().lp[0],7000);
        peer->write(wire::packet(1,QByteArray::fromHex("050001")));
        QTRY_VERIFY(!s.watchAvailable());
        QVERIFY(s.watchLive());
        s.leave();
        QVERIFY(s.watchTurns().isEmpty());
    }
    void spectatorIdleTimeDoesNotAdvanceSteps() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"viewer","room",true));
        s.markArenaDuel();
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(7)+wire::packet(0x15)+wire::packet(1,start(0x10))
            +wire::packet(1,QByteArray::fromHex("2800"))+wire::packet(0x30));
        QTRY_VERIFY(s.watchAvailable());
        s.watchLatest();
        QCOMPARE(s.watchLength(),1);
        // 等待、区域与单卡查询、内部提示和计时包均不占可见步。
        peer->write(wire::packet(1,QByteArray::fromHex("03"))
            +wire::packet(1,QByteArray::fromHex("060004"))
            +wire::packet(1,QByteArray::fromHex("0700010004000000"))
            +wire::packet(1,QByteArray::fromHex("02010001000000"))
            +wire::packet(1,QByteArray::fromHex("02030001000000"))
            +wire::packet(0x18,QByteArray::fromHex("00006400")));
        QTRY_COMPARE(s.info()["ownTime"].toInt(),100);
        // 让真实计时器至少扣一秒，进度和回合刻度仍原地不动。
        QTRY_VERIFY_WITH_TIMEOUT(s.info()["ownTime"].toInt()<100,3000);
        QCOMPARE(s.watchLength(),1);
        QCOMPARE(s.watchPosition(),1);
        QCOMPARE(s.watchTurns(),QList<int>{1});
        peer->write(wire::packet(1,draw(0,0))+wire::packet(1,QByteArray::fromHex("5b00e8030000")));
        QTRY_COMPARE(s.state().lp[0],7000);
        QCOMPARE(s.watchLength(),3);
        s.seekWatch(1);
        QCOMPARE(s.state().handSize(0),0);
        s.seekWatch(2);
        QCOMPARE(s.state().handSize(0),1);
        QCOMPARE(s.state().lp[0],8000);
        s.watchLatest();
        QCOMPARE(s.state().lp[0],7000);
    }
    void spectatorChatFollowsSteps() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"viewer","room",true));
        s.markArenaDuel();
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        QSignalSpy sounds(&s,&DuelSession::soundRequested);
        const auto chatSounds=[&]{
            int count=0;
            for(const auto& sound:sounds)if(sound[0].toString()==QStringLiteral("chatmessage"))++count;
            return count;
        };
        const auto lines=[&]{
            QStringList texts;
            for(const auto& item:s.chatEntries())texts.append(item.toMap()["text"].toString());
            return texts;
        };
        peer->write(room(7)+wire::packet(0x15)+wire::packet(1,start(0x10))
            +wire::packet(1,QByteArray::fromHex("2800"))+chatPacket(0,"one")
            +wire::packet(1,draw(0,0))+chatPacket(1,"two")+chatPacket(1,"two")
            +wire::packet(1,draw(1,0))+wire::packet(0x30));
        QTRY_VERIFY(s.watchAvailable());
        s.seekWatch(0);
        QCOMPARE(s.watchLength(),3);
        QVERIFY(lines().isEmpty() && s.chatMessages().isEmpty());
        const QStringList throughTwo{"one","two","two"};
        for(int i=0;i<2;++i) {
            s.seekWatch(2);
            QCOMPARE(lines(),throughTwo); // 两次相同原文都保留，来回拖动不追加副本。
            QCOMPARE(s.chatMessages().size(),3);
            s.seekWatch(1);
            QCOMPARE(lines(),QStringList{"one"});
            QCOMPARE(s.chatMessages().size(),1);
        }
        // 用末尾的抽卡标记网络已处理完这一批，不能靠等待固定毫秒判断消息已到。
        peer->write(wire::packet(1,QByteArray::fromHex("5b00e8030000"))+chatPacket(0,"four")
            +wire::packet(1,draw(1,0)));
        QTRY_COMPARE(s.watchLength(),5);
        QCOMPARE(s.watchPosition(),1);
        QCOMPARE(lines(),QStringList{"one"});
        QCOMPARE(s.state().lp[0],8000);
        s.seekWatch(3);
        QCOMPARE(lines(),throughTwo);
        s.seekWatch(4);
        const QStringList throughFour{"one","two","two","four"};
        QCOMPARE(lines(),throughFour);
        QCOMPARE(s.state().lp[0],7000);
        s.seekWatch(0);
        QVERIFY(lines().isEmpty());
        s.watchLatest();
        QCOMPARE(lines(),throughFour);
        QCOMPARE(s.chatMessages().size(),4);
        QCOMPARE(chatSounds(),0);
        peer->write(chatPacket(1,"live"));
        QTRY_COMPARE(s.chatEntries().size(),5);
        QCOMPARE(lines().last(),QStringLiteral("live"));
        QCOMPARE(chatSounds(),1);
        QCOMPARE(s.watchLength(),5);
        s.seekWatch(4);
        QCOMPARE(lines(),throughFour);
        s.watchLatest();
        QCOMPARE(s.chatEntries().size(),5);
        QCOMPARE(chatSounds(),1);
    }
    void spectatorChatStartsNewGame() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"viewer","room",true));
        s.markArenaDuel();
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        QByteArray info(20,'\0');info[5]=1; // 比赛模式
        peer->write(wire::packet(0x12,info)+wire::packet(0x13,QByteArray(1,char(7)))
            +wire::packet(0x15)+wire::packet(1,start(0x10))
            +wire::packet(1,draw(0,0))+chatPacket(0,"G1")+wire::packet(0x30));
        QTRY_VERIFY(s.watchAvailable());
        s.watchLatest();
        QCOMPARE(s.chatEntries().size(),1);
        peer->write(wire::packet(1,QByteArray::fromHex("050001"))+wire::packet(8));
        QTRY_VERIFY(!s.inDuel() && !s.watchAvailable());
        s.confirmResult();
        // 观战席可能直接收到 G2 的 MSG_START，且 G2 的第一步与 G1 的步号相同。
        peer->write(wire::packet(1,start(0x11))+wire::packet(1,draw(1,0))+chatPacket(1,"G2")
            +wire::packet(1,draw(0,0))+wire::packet(0x30));
        QTRY_VERIFY(s.watchAvailable() && s.watchLength()==2);
        s.seekWatch(0);
        QVERIFY(s.chatEntries().isEmpty() && s.chatMessages().isEmpty());
        s.seekWatch(1);
        QCOMPARE(s.chatEntries().size(),1);
        QCOMPARE(s.chatEntries().first().toMap()["text"].toString(),QStringLiteral("G2"));
        s.watchLatest();
        QCOMPARE(s.chatMessages().size(),1);
        QCOMPARE(s.chatEntries().first().toMap()["text"].toString(),QStringLiteral("G2"));
    }
    void spectatorBufferedMatchGames() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession s;s.setPresentationEnabled(true);
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"viewer","room",true));
        s.markArenaDuel();
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        const auto turn=wire::packet(1,QByteArray::fromHex("2800"));
        const auto win=wire::packet(1,QByteArray::fromHex("050001"))+wire::packet(8);
        // G3 中途进房，整场一次补发。G2 交换先后攻，三局都在第一回合发言。
        peer->write(spectatorMatch()+wire::packet(1,start(0x10))+turn+chatPacket(0,"G1")+win
            +wire::packet(1,start(0x11))+turn+chatPacket(0,"G2")
            +wire::packet(1,QByteArray::fromHex("5b00e8030000"))+win
            +wire::packet(1,start(0x10))+turn+chatPacket(0,"G3")+wire::packet(0x30));
        QTRY_VERIFY(s.watchAvailable() && s.watchLiveGame()==3);
        QCOMPARE(s.watchGames(),QList<int>({1,2,3}));
        QCOMPARE(s.watchGame(),3);
        QVERIFY(!s.resultPending());
        s.selectWatchGame(2);
        QVERIFY(s.watchPlaying() && !s.watchLive());
        QCOMPARE(s.watchPosition(),0);
        QCOMPARE(s.info()["gameNumber"].toInt(),2);
        QCOMPARE(s.info()["ownWins"].toInt(),1);
        QCOMPARE(s.info()["opponentWins"].toInt(),0);
        QCOMPARE(s.state().perspectivePlayer,1);
        QVERIFY(!s.state().seesPrivateCards(0) && !s.state().seesPrivateCards(1));
        QVERIFY(s.chatMessages().isEmpty() && s.duelHistory().isEmpty());
        s.seekWatch(2);
        QCOMPARE(s.chatMessages(),QStringList{QStringLiteral("Bob：G2")});
        QCOMPARE(s.info()["opponentLP"].toInt(),7000);
        QCOMPARE(s.duelHistory().size(),2);
        QCOMPARE(s.duelHistory().first().toMap()["game"].toInt(),2);
        QCOMPARE(s.duelHistory().last().toMap()["amount"].toInt(),-1000);
        s.selectWatchGame(1);
        s.selectWatchGame(4); // 未收到的小局不能切换。
        QCOMPARE(s.watchGame(),1);
        QTRY_COMPARE(s.watchGame(),2);
        QVERIFY(s.watchPlaying() && !s.watchLive() && !s.resultPending());
        QCOMPARE(s.info()["firstPlayer"].toInt(),1);
        QCOMPARE(s.info()["ownName"].toString(),QString("Alice"));
        QCOMPARE(s.info()["opponentName"].toString(),QString("Bob"));
        QTRY_COMPARE(s.watchGame(),3);
        QTRY_VERIFY(s.watchLive());
        QCOMPARE(s.watchGame(),3);
        QCOMPARE(s.info()["ownWins"].toInt(),1);
        QCOMPARE(s.info()["opponentWins"].toInt(),1);
        QCOMPARE(s.chatMessages(),QStringList{QStringLiteral("Alice：G3")});
        s.leave();
        QVERIFY(s.watchGames().isEmpty() && !s.watchAvailable());
    }
    void spectatorJoinsWhileSiding() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        ClientController client;auto& s=client.duelSession();
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"viewer","room",true));
        s.markArenaDuel();
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        bool openedLobby=false,openedResult=false;
        connect(&s,&DuelSession::changed,&s,[&]{
            openedLobby|=s.inLobby();openedResult|=s.resultPending();
        });
        peer->write(spectatorMatch()+wire::packet(8));
        QTRY_VERIFY(s.joined() && !s.inDuel() && s.arenaSpectator());
        QVERIFY(!openedLobby && !s.watchAvailable() && s.watchGames().isEmpty());
        peer->write(wire::packet(1,start(0x11))+wire::packet(1,QByteArray::fromHex("2800"))
            +chatPacket(0,"top")+wire::packet(1,QByteArray::fromHex("5b00e8030000"))+wire::packet(0x30));
        QTRY_VERIFY(s.watchAvailable());
        s.watchLatest();
        QCOMPARE(s.info()["firstPlayer"].toInt(),1);
        QCOMPARE(s.info()["ownName"].toString(),QString("Alice"));
        QCOMPARE(s.info()["opponentName"].toString(),QString("Bob"));
        QCOMPARE(s.info()["opponentLP"].toInt(),7000);
        QCOMPARE(s.chatMessages(),QStringList{QStringLiteral("Bob：top")});
        peer->write(wire::packet(1,QByteArray::fromHex("050101"))+wire::packet(8));
        QTRY_VERIFY(!s.inDuel() && s.joined());
        QCOMPARE(s.info()["ownWins"].toInt(),1);
        QVERIFY(!openedResult && !openedLobby);
        peer->write(wire::packet(1,start(0x10))+wire::packet(1,draw(0,0))+wire::packet(0x30));
        QTRY_COMPARE(s.watchLiveGame(),2);
        QTRY_VERIFY(s.watchLive());
        QCOMPARE(s.info()["firstPlayer"].toInt(),0);
        QCOMPARE(s.info()["ownName"].toString(),QString("Alice"));
        QCOMPARE(s.info()["ownWins"].toInt(),1);
        QVERIFY(!openedResult && !openedLobby);
        s.leave();
        QVERIFY(client.mycard()->property("watchStatus").toString().isEmpty());
    }
    void spectatorInterruptedAfterJoin() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        ClientController client;auto& s=client.duelSession();
        for(bool malformed:{false,true}) {
            QVERIFY(s.join("127.0.0.1",server.serverPort(),"viewer","room",true));
            s.markArenaDuel();
            QSignalSpy interrupted(&s,&DuelSession::watchStopped);
            QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
            peer->write(spectatorMatch());
            QTRY_VERIFY(s.joined() && s.inDuel());
            if(malformed)peer->write(wire::packet(1,QByteArray::fromHex("0410")));
            else peer->disconnectFromHost();
            QTRY_VERIFY(!s.active());
            QCOMPARE(interrupted.count(),1);
            QVERIFY(!client.mycard()->property("watchStatus").toString().isEmpty());
        }
    }
    void spectatorStoppedDuringSiding() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        ClientController client;auto& s=client.duelSession();
        for(bool ended:{false,true}) {
            QVERIFY(s.join("127.0.0.1",server.serverPort(),"viewer","room",true));
            s.markArenaDuel();
            QSignalSpy stopped(&s,&DuelSession::watchStopped);
            QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
            peer->write(spectatorMatch());
            if(!ended)peer->write(wire::packet(1,start(0x10))+wire::packet(0x30)
                +wire::packet(1,QByteArray::fromHex("050001")));
            peer->write(wire::packet(8));
            QTRY_VERIFY(s.joined() && !s.inDuel());
            QVERIFY(!s.resultPending());
            if(ended)peer->write(wire::packet(0x16));
            else peer->disconnectFromHost();
            QTRY_VERIFY(!s.active());
            QCOMPARE(stopped.count(),1);
            QCOMPARE(stopped.first().first().toBool(),ended);
            QVERIFY(!s.resultPending() && !s.finalResultPending());
        }
    }
    void spectatorResumesFromPausedEnd() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"viewer","room",true));
        s.markArenaDuel();
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        const auto turn=wire::packet(1,QByteArray::fromHex("2800"));
        peer->write(spectatorMatch()+wire::packet(1,start(0x10))+turn+wire::packet(0x30));
        QTRY_VERIFY(s.watchAvailable());
        s.seekWatch(s.watchLength());
        peer->write(wire::packet(1,QByteArray::fromHex("050001"))+wire::packet(8)
            +chatPacket(0,"siding")+wire::packet(1,start(0x11))+turn+chatPacket(0,"second")+wire::packet(0x30));
        QTRY_COMPARE(s.watchLiveGame(),2);
        QCOMPARE(s.watchGame(),1);
        QCOMPARE(s.watchPosition(),1);
        QVERIFY(!s.watchPlaying() && !s.resultPending());
        s.seekWatch(s.watchLength());
        QCOMPARE(s.state().winner,0);
        s.playWatch(true);
        QCOMPARE(s.watchGame(),2);
        QCOMPARE(s.watchPosition(),0);
        QTRY_VERIFY(s.watchLive());
        QCOMPARE(s.chatMessages(),QStringList{QStringLiteral("Bob：second")});
    }
    void spectatorArchivedGameDuringLive() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"viewer","room",true));
        s.markArenaDuel();
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        const auto turn=wire::packet(1,QByteArray::fromHex("2800"));
        const auto win=wire::packet(1,QByteArray::fromHex("050001"))+wire::packet(8);
        peer->write(spectatorMatch()+wire::packet(1,start(0x10))+turn+chatPacket(0,"first")
            +wire::packet(1,draw(0,0))+win+wire::packet(1,start(0x11))+turn+wire::packet(0x30));
        QTRY_VERIFY(s.watchAvailable() && s.watchLiveGame()==2);
        s.selectWatchGame(1);
        s.seekWatch(1);
        const auto history=s.duelHistory();
        const auto length=s.watchLength();
        // 回看 G1 时，G2 的新动作仍要收入 G2。换备并进入 G3 也不能打断回看。
        peer->write(wire::packet(1,draw(1,0))+chatPacket(0,"second")+win
            +wire::packet(1,start(0x10))+turn+chatPacket(1,"third")+wire::packet(0x30));
        QTRY_COMPARE(s.watchLiveGame(),3);
        QVERIFY(!s.watchPlaying() && !s.watchLive() && !s.resultPending());
        QCOMPARE(s.watchGame(),1);
        QCOMPARE(s.watchLength(),length);
        QCOMPARE(s.watchPosition(),1);
        QCOMPARE(s.duelHistory(),history);
        QCOMPARE(s.chatMessages(),QStringList{QStringLiteral("Alice：first")});
        s.selectWatchGame(2);
        s.seekWatch(1);
        QVERIFY(s.chatMessages().isEmpty());
        s.seekWatch(s.watchLength());
        QVERIFY(!s.watchLive());
        QCOMPARE(s.watchGame(),2);
        QCOMPARE(s.state().handSize(1),1);
        QCOMPARE(s.chatMessages(),QStringList{QStringLiteral("Bob：second")});
        s.watchLatest();
        QVERIFY(s.watchLive());
        QCOMPARE(s.watchGame(),3);
        QCOMPARE(s.state().handSize(1),0);
        QTRY_COMPARE(s.chatMessages(),QStringList{QStringLiteral("Bob：third")});
    }
    void spectatorQueuedRoundBoundary() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession s;s.setPresentationEnabled(true);
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"viewer","room",true));
        s.markArenaDuel();
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(spectatorMatch()+wire::packet(1,start(0x10))+wire::packet(0x30));
        QTRY_VERIFY(s.watchLive() && s.watchAvailable());
        const auto damage=wire::packet(1,QByteArray::fromHex("5b00e8030000"));
        const auto win=wire::packet(1,QByteArray::fromHex("050001"));
        // G1 第二次扣血还在播放队列中，已收到 G2 开局和发言。
        peer->write(damage+damage+chatPacket(0,"first")+win+wire::packet(8)
            +wire::packet(1,start(0x11))+wire::packet(1,draw(0,0))+chatPacket(0,"second")+wire::packet(0x30));
        QTRY_VERIFY(s.watchLiveGame()==2 && s.watchAvailable());
        s.watchLatest();
        QCOMPARE(s.chatMessages(),QStringList{QStringLiteral("Bob：second")});
        s.selectWatchGame(1);
        s.seekWatch(s.watchLength());
        QCOMPARE(s.state().lp[0],6000);
        QCOMPARE(s.state().winner,0);
        QCOMPARE(s.chatMessages(),QStringList{QStringLiteral("Alice：first")});
        // 直播结束并断线，仍允许回看已收齐的两局，主动返回才展示整场结算。
        peer->write(wire::packet(1,QByteArray::fromHex("050101"))+wire::packet(0x16));
        peer->disconnectFromHost();
        QTRY_COMPARE(s.watchLiveGame(),0);
        QCOMPARE(s.watchGame(),1);
        QVERIFY(!s.resultPending());
        s.selectWatchGame(2);
        s.seekWatch(s.watchLength());
        QCOMPARE(s.state().winner,1);
        QVERIFY(!s.resultPending());
        s.watchLatest();
        QTRY_VERIFY(s.finalResultPending());
        QVERIFY(s.watchGames().isEmpty());
    }
    void spectatorPausedAcrossSiding() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"viewer","room",true));
        s.markArenaDuel();
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(spectatorMatch()+wire::packet(1,start(0x10))
            +wire::packet(1,QByteArray::fromHex("2800"))+wire::packet(0x30));
        QTRY_VERIFY(s.watchAvailable());
        s.seekWatch(0);
        peer->write(wire::packet(1,QByteArray::fromHex("050001"))+wire::packet(8)
            +wire::packet(1,start(0x11))+wire::packet(1,draw(0,0))+wire::packet(0x30));
        QTRY_COMPARE(s.watchLiveGame(),2);
        QCOMPARE(s.watchGame(),1);
        QCOMPARE(s.watchPosition(),0);
        QVERIFY(!s.watchPlaying() && !s.resultPending());
        s.seekWatch(s.watchLength());
        QCOMPARE(s.state().winner,0);
        s.watchLatest();
        QCOMPARE(s.watchGame(),2);
        QCOMPARE(s.state().handSize(0),1);
    }
    void spectatorQueuedChatStaysWithAction() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession s;
        s.setPresentationEnabled(true);
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"viewer","room",true));
        s.markArenaDuel();
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(7)+wire::packet(0x15)+wire::packet(1,start(0x10))+wire::packet(0x30));
        QTRY_VERIFY(s.watchLive() && s.watchAvailable());
        // 第二次扣血和观众发言到达时，第一次扣血仍在演出。
        const auto damage=wire::packet(1,QByteArray::fromHex("5b00e8030000"));
        peer->write(damage+damage+chatPacket(7,"second"));
        QTRY_COMPARE(s.chatEntries().size(),1);
        QCOMPARE(s.watchLength(),2);
        s.seekWatch(1);
        QCOMPARE(s.state().lp[0],7000);
        QVERIFY(s.chatMessages().isEmpty());
        s.seekWatch(2);
        QCOMPARE(s.state().lp[0],6000);
        QCOMPARE(s.chatEntries().size(),1);
        QCOMPARE(s.chatEntries().first().toMap()["side"].toString(),QStringLiteral("observer"));
    }
    void spectatorQueuedChatKeepsPlayerSeat() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession s;
        s.setPresentationEnabled(true);
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"viewer","room",true));
        s.markArenaDuel();
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        auto a=wire::utf16("Alice",20);wire::u8(a,0);auto b=wire::utf16("Bob",20);wire::u8(b,1);
        peer->write(room(7)+wire::packet(0x20,a)+wire::packet(0x20,b)
            +wire::packet(0x15)+wire::packet(1,start(0x11))+wire::packet(0x30));
        QTRY_VERIFY(s.watchLive() && s.watchAvailable());
        // 后攻换位时已收到的发言，不能被后续的换备通知改掉署名。
        const auto damage=wire::packet(1,QByteArray::fromHex("5b00e8030000"));
        peer->write(damage+damage+chatPacket(0,"end")+wire::packet(8));
        QTRY_VERIFY(!s.inDuel());
        QCOMPARE(s.chatMessages(),QStringList{QStringLiteral("Bob：end")});
    }
    void spectatorSavesReplayWhilePaused() {
        QTemporaryDir dir;QVERIFY(dir.isValid());
        ClientController client;client.setManagedUserRoot(dir.path());client.setAutoSaveReplays(true);
        auto& s=client.duelSession();
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"viewer","room",true));
        s.markArenaDuel();
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(7)+wire::packet(0x15)+wire::packet(1,start(0x10))
            +wire::packet(1,QByteArray::fromHex("2800"))+wire::packet(0x30));
        QTRY_VERIFY(s.watchAvailable());
        s.seekWatch(0);
        peer->write(wire::packet(1,draw(0,0))+chatPacket(0,"end")
            +wire::packet(1,QByteArray::fromHex("050001"))
            +wire::packet(0x17,QByteArray("yrp1")+QByteArray(28,0))+wire::packet(0x16));
        QTRY_COMPARE(client.replayFiles().size(),1);
        QCOMPARE(s.unsavedReplayCount(),0);
        QCOMPARE(s.watchPosition(),0);
        QVERIFY(!s.resultPending() && s.chatMessages().isEmpty());
        s.leave();
        QCOMPARE(client.replayFiles().size(),1);
        client.setAutoSaveReplays(false);
    }
    void spectatorCatchesUpBeforeResult() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"viewer","room",true));
        s.markArenaDuel();
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(7)+wire::packet(0x15)+wire::packet(1,start(0x10))
            +wire::packet(1,QByteArray::fromHex("2800"))+wire::packet(0x30));
        QTRY_VERIFY(s.watchAvailable());
        s.seekWatch(0);
        peer->write(wire::packet(1,draw(0,0))+chatPacket(0,"end")
            +wire::packet(1,QByteArray::fromHex("050001"))+wire::packet(0x16));
        peer->disconnectFromHost();
        QTRY_COMPARE(s.watchLength(),2);
        QVERIFY(!s.resultPending() && s.chatMessages().isEmpty());
        s.seekWatch(1);
        QCOMPARE(s.state().turn,1);
        QVERIFY(!s.resultPending() && s.chatMessages().isEmpty());
        s.setPresentationEnabled(true);
        s.setAnimationBusy(true); // 窗口隐藏时没有落地帧通知。
        s.playWatch(true);
        QTRY_COMPARE(s.watchPosition(),2);
        QCOMPARE(s.chatMessages().size(),1);
        QTRY_VERIFY(s.resultPending());
        QCOMPARE(s.state().winner,0);
        QVERIFY(!s.watchAvailable());
        s.leave();
    }
    void spectatorSnapshotIsEarliestFrame() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession s;
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"viewer","room",true));
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        QByteArray field=QByteArray::fromHex("a205");
        for(int p:{0,1}) {
            wire::u32(field,p?7200:6400);field.append(15,0);
            for(int count:{35,5,0,0,15,0})wire::u8(field,count);
        }
        wire::u8(field,0);
        peer->write(room(7)+wire::packet(0x15)+wire::packet(1,start(0x10))
            +wire::packet(1,QByteArray::fromHex("2800"))+wire::packet(1,field)
            +wire::packet(0x18,QByteArray::fromHex("00006400"))
            +wire::packet(0x18,QByteArray::fromHex("01005a00")));
        QTRY_VERIFY(s.watchAvailable());
        QVERIFY(s.watchLive());
        s.seekWatch(0);
        QCOMPARE(s.state().lp[1],7200);
        QCOMPARE(s.state().handSize(1),5);
        QCOMPARE(s.info()["ownTime"].toInt(),100);
        QCOMPARE(s.info()["opponentTime"].toInt(),90);
        QVERIFY(s.watchTurns().isEmpty());
        s.leave();
        QVERIFY(!s.watchAvailable() && s.watchLive());
        QVERIFY(s.join("127.0.0.1",server.serverPort(),"player","room"));
        QTRY_VERIFY(server.hasPendingConnections());
        server.nextPendingConnection()->write(room(0)+wire::packet(0x15)+wire::packet(1,start()));
        QTRY_VERIFY(s.state().started && !s.observer());
        QVERIFY(!s.watchAvailable());
    }
    void arenaWatchNeverTakesPlayerSeat() {
        QTcpServer server;QVERIFY(server.listen(QHostAddress::LocalHost,0));
        DuelSession session;
        QVERIFY(session.join("127.0.0.1",server.serverPort(),"viewer","room",true));
        session.markArenaDuel();
        QTRY_VERIFY(server.hasPendingConnections());auto peer=server.nextPendingConnection();
        peer->write(room(7));QTRY_VERIFY(session.joined() && session.observer());
        QSignalSpy sent(&session,&DuelSession::packetSent);
        session.setObserver(false);
        QCOMPARE(sent.size(),0);
        peer->write(wire::packet(0x13,QByteArray(1,char(0))));
        QTRY_VERIFY(!session.active());
        QCOMPARE(sent.size(),0);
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
        QTRY_VERIFY(session.watchAvailable());
        QVERIFY(session.watchLive());
        peer->disconnectFromHost();QTRY_VERIFY(!session.active());QVERIFY(session.request().isEmpty());
        QVERIFY(!session.watchAvailable());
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
