#include "mycard_service.h"
#include "mycard_month.h"
#include <QtTest>
#include <QTcpServer>
#include <QSignalSpy>
#include <QJsonDocument>
#include <QJsonArray>
#include <QSslSocket>
#include <QUrlQuery>
#include <QDateTime>
#include <QTimeZone>
#include <QTemporaryDir>
#include <QFile>
using namespace sidera;
class MyCardTest : public QObject {
    Q_OBJECT
    static QJsonObject rankingData() {
        QJsonArray players,order;
        const auto link=QStringLiteral("https://deck.ourygo.top/?ygotype=deck&v=0&main=89631139*2&extra=23995346&side=14558127");
        for(int rank=1;rank<=100;++rank) {
            const auto name=rank==77?QStringLiteral("Player77 "):QString("Player%1").arg(rank);
            QJsonObject deck{{"name","Blue"},{"links",QJsonArray{"bad",link}}};
            if(rank==1) {
                deck["name"]=QStringLiteral("60鹰身亚马逊混搭");
                deck["links"]=QJsonArray{"http://deck.ourygo.top/?ygotype=deck&v=1&d=AhGqvU0bQn4gEtxHpI3iOvA"};
                deck["categories"]=QJsonArray{
                    QJsonObject{{"label",QStringLiteral("鹰身")},{"image","/mc/api/art/101307008"}},
                    QJsonObject{{"label",QStringLiteral("亚马逊")},{"image","/mc/api/art/101307007"}},
                    QJsonObject{{"label",QStringLiteral("混搭")},{"image","/mc/api/art/89631139"},{"hide_home_art",true}}};
            }
            if(rank==2) {
                deck["name"]=QStringLiteral("鹰身女郎");
                deck["links"]=QJsonArray{"https://deck.ourygo.top/?ygotype=deck&v=0&main=76812113_17101624&extra=&side="};
                deck["categories"]=QJsonArray{
                    QJsonObject{{"label",QStringLiteral("鹰身")},{"image","/mc/api/art/17101624"}}};
            }
            if(rank==4)deck={};
            if(rank==5)deck["links"]=QJsonArray{"https://example.org/","bad"};
            if(rank==6)deck["categories"]=QJsonArray{
                QJsonObject{{"label","Blue"},{"image","https://example.org/89631139"}}};
            if(rank==7)deck["categories"]=QJsonArray{
                QJsonObject{{"label","Blue"},{"image","/mc/api/art/89631139"},{"hide_home_art",true}}};
            if(rank==8)deck["categories"]=QJsonArray{
                QJsonObject{{"label","Unknown"},{"image","/mc/api/art/89631139"}}};
            if(rank==9)deck["categories"]=QJsonArray{
                QJsonObject{{"label","Blue"},{"image","/mc/api/art/14558127"}}};
            if(rank==100)deck["categories"]=QJsonArray{
                QJsonObject{{"label","Blue"},{"image","/mc/api/art/89631139"}}};
            order.append(name);
            players.prepend(QJsonObject{{"rank",rank},{"score",1700-rank},{"player",name},{"deck",deck}});
        }
        return {{"total",100},{"updated_at",1234.5},{"players",players},{"ranking_order",order}};
    }
private slots:
    void rankingSnapshot() {
        Ladder ladder;
        QVERIFY(ladder.setRanking(rankingData()));
        const auto players=ladder.players();
        QCOMPARE(players.size(),100);
        QVERIFY(ladder.rankStatus().isEmpty());
        for(int i=0;i<100;++i) {
            const auto row=players.at(i).toMap();
            QCOMPARE(row["rank"].toInt(),i+1);
            QCOMPARE(row["score"].toInt(),1699-i);
            QCOMPARE(row["player"].toString(),i==76?QStringLiteral("Player77 "):QString("Player%1").arg(i+1));
            if(i==3 || i==4) {
                QVERIFY(row["link"].toString().isEmpty());
                for(const auto* key:{"main","extra","side","art"}) {
                    QVERIFY(row.contains(key));
                    QVERIFY(row[key].toList().isEmpty());
                }
                continue;
            }
            const auto deck=DeckDocument::sharedList(row["link"].toString());
            QVERIFY(deck);
            for(const auto* key:{"main","extra","side"})QCOMPARE(row[key],deck->data().value(key));
            QVERIFY(!row["filename"].toString().isEmpty());
        }
        const auto first=players.first().toMap();
        QCOMPARE(first["deck"].toString(),QStringLiteral("60鹰身亚马逊混搭"));
        QCOMPARE(first["main"].toList(),(QVariantList{89631139u,89631139u,84539520u}));
        QCOMPARE(first["extra"].toList(),QVariantList{QVariant(23995346u)});
        QCOMPARE(first["side"].toList(),QVariantList{QVariant(14558127u)});
        QCOMPARE(first["art"].toList(),QVariantList{QVariant(84539520u)});
        QCOMPARE(players.at(1).toMap()["art"].toList(),(QVariantList{17101624u,76812113u}));
        for(int i=2;i<9;++i)QVERIFY(players.at(i).toMap()["art"].toList().isEmpty());
        QCOMPARE(players.at(3).toMap()["deck"].toString(),QStringLiteral("暂无卡组"));
        QCOMPARE(players.last().toMap()["art"].toList(),QVariantList{QVariant(89631139u)});
        QCOMPARE(players.at(10).toMap()["main"].toList(),(QVariantList{89631139u,89631139u}));
        QCOMPARE(players.at(10).toMap()["side"].toList(),QVariantList{QVariant(14558127u)});
    }
    void rankingRecovery() {
        Ladder ladder;
        ladder.setRankingVisible(true);
        ladder.setActive(true);
        ladder.retry();
        QCOMPARE(ladder.rankStatus(),QStringLiteral("离线模式"));
        QVERIFY(ladder.players().isEmpty());
        ladder.setRankingVisible(false);
        QVERIFY(!ladder.setRanking({}));
        const QJsonArray arena{QJsonObject{{"username","B"},{"pt",1012}},QJsonObject{{"username","A"},{"pt",1011}}};
        QVERIFY(ladder.setArenaRanking(arena));
        QCOMPARE(ladder.players().size(),2);
        QCOMPARE(ladder.players().first().toMap()["player"].toString(),QStringLiteral("B"));
        QVERIFY(ladder.players().first().toMap()["link"].toString().isEmpty());
        QVERIFY(!ladder.rankStatus().isEmpty());
        auto partial=rankingData();
        auto records=partial["players"].toArray();
        records.removeFirst();
        partial["players"]=records;
        QVERIFY(!ladder.setRanking(partial));
        QCOMPARE(ladder.players().size(),99);
        QVERIFY(!ladder.rankStatus().isEmpty());
        QVERIFY(ladder.setRanking(rankingData()));
        QVERIFY(ladder.rankStatus().isEmpty());
        const auto full=ladder.players();
        QCOMPARE(full.size(),100);
        QVERIFY(!ladder.setRanking(partial));
        QVERIFY(!ladder.setRanking({}));
        QVERIFY(ladder.setArenaRanking(arena));
        QCOMPARE(ladder.players(),full);
        QVERIFY(!ladder.rankStatus().isEmpty());
        auto stale=rankingData();
        stale["updated_at"]=1234.4;
        QVERIFY(!ladder.setRanking(stale));
        auto duplicate=rankingData();
        auto order=duplicate["ranking_order"].toArray();
        order[1]=order.at(0);
        duplicate["ranking_order"]=order;
        QVERIFY(!ladder.setRanking(duplicate));
        QCOMPARE(ladder.players(),full);
        auto reordered=rankingData();
        order[0]=QStringLiteral("Player2");
        reordered["ranking_order"]=order;
        reordered["updated_at"]=1235;
        QVERIFY(ladder.setRanking(reordered));
        QVERIFY(ladder.rankStatus().isEmpty());
        QCOMPARE(ladder.players().first(),full.at(1));
        QCOMPARE(ladder.players().at(1),full.at(0));
    }
    void rankingDistinctNames() {
        Ladder ladder;
        auto data=rankingData();
        auto records=data["players"].toArray();
        auto order=data["ranking_order"].toArray();
        // 第二名与第一名只有尾空格不同，官网按原名给两人各自的名次和牌表。
        auto second=records.at(98).toObject();
        second["player"]=QStringLiteral("Player1 ");
        records[98]=second;
        order[1]=second["player"];
        data["players"]=records;
        data["ranking_order"]=order;
        QVERIFY(ladder.setRanking(data));
        QCOMPARE(ladder.players().size(),100);
        QCOMPARE(ladder.players().at(0).toMap()["player"].toString(),QStringLiteral("Player1"));
        QCOMPARE(ladder.players().at(0).toMap()["art"].toList(),QVariantList{QVariant(84539520u)});
        QCOMPARE(ladder.players().at(1).toMap()["player"].toString(),QStringLiteral("Player1 "));
        QCOMPARE(ladder.players().at(1).toMap()["score"].toInt(),1698);
        QCOMPARE(ladder.players().at(1).toMap()["art"].toList().first().toUInt(),17101624u);
        const QJsonObject room{{"id","a"},{"arena","athletic"},{"options",QJsonObject{{"no_watch",false}}},
            {"users",QJsonArray{QJsonObject{{"username","Player1 "},{"position",0}},
                                 QJsonObject{{"username","Player3"},{"position",1}}}}};
        ladder.setArenaRating("Player1",{{"arena_rank",10},{"pt",1800}});
        QVERIFY(ladder.updateRooms({{"event","init"},{"data",QJsonArray{room}}}));
        const auto side=[&](int i){return ladder.games().first().toMap()["sides"].toList().at(i).toMap();};
        QVERIFY(!side(0).contains("score"));
        QCOMPARE(side(1)["rank"].toInt(),3);
        QCOMPARE(ladder.missingRatings(),QStringList{QStringLiteral("Player3")});
        const QJsonArray arena{QJsonObject{{"username","Player1"},{"pt",1700}},
                               QJsonObject{{"username","Player1 "},{"pt",1650}}};
        QVERIFY(ladder.setArenaRanking(arena));
        QVERIFY(!side(0).contains("rank"));
        QVERIFY(!side(0).contains("score"));
        QVERIFY(ladder.setRanking(rankingData()));
        QVERIFY(!side(0).contains("rank"));
        QVERIFY(ladder.setArenaRanking({arena.at(0)}));
        QCOMPARE(side(0)["rank"].toInt(),1);
        QCOMPARE(side(0)["score"].toInt(),1700);
    }
    void rankingAndRoomChanges() {
        Ladder ladder;
        QVERIFY(ladder.setRanking(rankingData()));
        auto room=[](QString id,QString a,QString b,bool hidden=false){
            return QJsonObject{{"id",id},{"arena","athletic"},{"options",QJsonObject{{"no_watch",hidden}}},
                {"users",QJsonArray{QJsonObject{{"username",a},{"position",0}},QJsonObject{{"username",b},{"position",1}}}}};
        };
        QVERIFY(ladder.updateRooms({{"event","init"},{"data",QJsonArray{room("a","x","y"),room("b","Player1","q"),
            room("c","Player2","Player18"),room("hidden","Player3","z",true)}}}));
        QCOMPARE(ladder.games().size(),3);
        QCOMPARE(ladder.games().first().toMap()["id"].toString(),QString("c"));
        QVERIFY(ladder.matches("b","Player1","q"));
        QVERIFY(!ladder.matches("b","Player1","new"));
        ladder.updateRooms({{"event","delete"},{"data","c"}});
        QVERIFY(!ladder.matches("c","Player2","Player18"));
        ladder.updateRooms({{"event","update"},{"data",QJsonObject{{"id","b"},{"options",QJsonObject{{"no_watch",true}}}}}});
        ladder.updateRooms({{"event","create"},{"data",room("d","Player4","Player3")}});
        QTRY_COMPARE(ladder.games().size(),2);
        QVERIFY(!ladder.matches("b","Player1","q"));
        QVERIFY(ladder.matches("d","Player4","Player3"));
        // 漏收 a 的删除，d 已换人。全量刷新后旧入口立即失效。
        QVERIFY(ladder.updateRooms({{"event","init"},{"data",QJsonArray{room("d"," Player4 "," q ")}}}));
        QCOMPARE(ladder.games().size(),1);
        QVERIFY(!ladder.matches("a","x","y"));
        QVERIFY(!ladder.matches("d","Player4","Player3"));
        QVERIFY(ladder.matches("d","Player4","q"));
        ladder.refreshRooms();
        QCOMPARE(ladder.games().size(),1);
    }
    void visibleRoomRatings() {
        Ladder ladder;
        QJsonArray rooms;
        for(int i=0;i<6;++i) {
            rooms.append(QJsonObject{{"id",QString::number(i)},{"arena","athletic"},
                {"options",QJsonObject{{"no_watch",false}}},
                {"users",QJsonArray{QJsonObject{{"username",QString("A%1").arg(i)},{"position",0}},
                                    QJsonObject{{"username",QString("B%1").arg(i)},{"position",1}}}}});
        }
        QVERIFY(ladder.updateRooms({{"event","init"},{"data",rooms}}));
        QCOMPARE(ladder.missingRatings().size(),10);
        QVERIFY(!ladder.missingRatings().contains("A5"));
        ladder.setVisibleRooms({"5","5","gone"});
        const auto expanded=ladder.missingRatings();
        QCOMPARE(expanded.size(),12);
        QCOMPARE(expanded.mid(0,2),QStringList({"A5","B5"}));
        ladder.setVisibleRooms({});
        QCOMPARE(ladder.missingRatings().size(),10);
        const QJsonObject top{{"username","A5"},{"pt",1713.8},{"athletic_win",6},{"athletic_lose",3},{"athletic_draw",1}};
        QVERIFY(ladder.setArenaRanking({top}));
        QVERIFY(!ladder.setArenaRanking({top,top}));
        auto side=[&](int room,int player) {
            return ladder.games().at(room).toMap()["sides"].toList().at(player).toMap();
        };
        QCOMPARE(side(0,0)["name"].toString(),QString("A5"));
        QCOMPARE(side(0,0)["rank"].toInt(),1);
        QCOMPARE(side(0,0)["score"].toInt(),1714);
        QCOMPARE(side(0,0)["wr"].toDouble(),60.);
        QCOMPARE(ladder.missingRatings().size(),9);
        QVERIFY(!ladder.missingRatings().contains("A4"));
        QVERIFY(!ladder.missingRatings().contains("A5"));
        QVERIFY(ladder.missingRatings().contains("B5"));
        ladder.setVisibleRooms({"4","5"});
        QCOMPARE(ladder.missingRatings().size(),11);
        QVERIFY(ladder.missingRatings().contains("B4"));
        QVERIFY(!ladder.missingRatings().contains("A5"));
        ladder.setVisibleRooms({});
        const QJsonObject profile{{"pt",1397},{"arena_rank",289},{"athletic_win",0},{"athletic_lose",5},{"athletic_draw",1}};
        ladder.setArenaRating("A3",profile);
        ladder.setArenaRating("B5",{{"pt",1000},{"arena_rank",0}});
        ladder.setArenaRating("B0",{{"pt",1300},{"arena_rank",490},{"athletic_win",1}});
        QTRY_COMPARE(side(4,0)["rank"].toInt(),289);
        QCOMPARE(side(4,0)["score"].toInt(),1397);
        QVERIFY(side(4,0).contains("wr"));
        QCOMPARE(side(4,0)["wr"].toDouble(),0.);
        QCOMPARE(side(0,1)["score"].toInt(),1000);
        QVERIFY(!side(0,1).contains("rank"));
        QVERIFY(!side(1,1).contains("wr"));
        QCOMPARE(ladder.missingRatings().size(),6);

        // 同一个房号换了对手，之前发出的查询不能给新玩家填分数。
        auto replacement=rooms.at(0).toObject();
        replacement["users"]=QJsonArray{QJsonObject{{"username","Other"},{"position",0}},
                                        QJsonObject{{"username","A3"},{"position",1}}};
        QVERIFY(ladder.updateRooms({{"event","update"},{"data",replacement}}));
        ladder.setArenaRating("A0",profile);
        QTRY_COMPARE(side(1,0)["name"].toString(),QString("Other"));
        QVERIFY(!side(1,0).contains("rank"));
        QCOMPARE(side(1,1)["rank"].toInt(),289);
        QVERIFY(!ladder.missingRatings().contains("A3"));

        ladder.setArenaRating("Other",{{"arena_rank",0}});
        ladder.setArenaRating("A1",{{"arena_rank",0},{"pt",0}});
        ladder.setArenaRating("B1",{{"arena_rank",0},{"pt",1125}});
        ladder.setArenaRating("A2",{{"arena_rank",300},{"pt",0}});
        ladder.setArenaRating("B2",{});
        QTRY_COMPARE(side(1,0)["score"].toInt(),1000);
        QCOMPARE(side(2,0)["score"].toInt(),1000);
        QCOMPARE(side(2,1)["score"].toInt(),1125);
        QVERIFY(!side(2,1).contains("rank"));
        QCOMPARE(side(3,0)["score"],QVariant(0));
        QVERIFY(!side(3,1).contains("score"));
    }
    void savedLoginSurvivesRestartAndLogoutClearsIt() {
#ifndef Q_OS_WIN
        QSKIP("Windows 登录凭据保护测试");
#else
        QTemporaryDir directory;QVERIFY(directory.isValid());const auto path=directory.filePath("session.bin");
        QTcpServer http;QVERIFY(http.listen(QHostAddress::LocalHost));int authStatus=200,signins=0;QString identity="saved-tester";
        connect(&http,&QTcpServer::newConnection,this,[&]{
            auto* peer=http.nextPendingConnection();auto buffer=std::make_shared<QByteArray>();
            connect(peer,&QTcpSocket::disconnected,peer,&QObject::deleteLater);
            connect(peer,&QTcpSocket::readyRead,this,[&,peer,buffer]{
                *buffer+=peer->readAll();if(!buffer->contains("\r\n\r\n"))return;
                const bool signin=buffer->startsWith("POST /accounts/signin ");if(signin)++signins;
                const int status=signin?200:authStatus;
                const auto body=QJsonDocument(signin?QJsonObject{{"token","fixture-persisted-token"}}:QJsonObject{{"username",identity},{"u16Secret",123}}).toJson(QJsonDocument::Compact);
                peer->write("HTTP/1.1 "+QByteArray::number(status)+" Result\r\nContent-Type: application/json\r\nConnection: close\r\nContent-Length: "+QByteArray::number(body.size())+"\r\n\r\n"+body);peer->disconnectFromHost();
            });
        });
        const QUrl endpoint(QString("http://127.0.0.1:%1/").arg(http.serverPort()));DuelSession session;
        {MyCardService account(session,nullptr,endpoint,path);account.login("saved-tester","fixture-password");QTRY_VERIFY(!account.busy());QVERIFY(account.loggedIn());}
        QFile saved(path);QVERIFY(saved.open(QIODevice::ReadOnly));const auto encrypted=saved.readAll();saved.close();
        QVERIFY(!encrypted.isEmpty());QVERIFY(!encrypted.contains("fixture-persisted-token"));QVERIFY(!encrypted.contains("fixture-password"));QVERIFY(!encrypted.contains("saved-tester"));
        DeckList deck;deck.zones[0].fill(89631139,40);
        {MyCardService restored(session,nullptr,endpoint,path);QVERIFY(restored.loggedIn());QCOMPARE(restored.username(),QString("saved-tester"));QCOMPARE(signins,1);
            authStatus=503;QVERIFY(restored.match(deck.data()));QTRY_VERIFY(!restored.busy());QVERIFY(restored.loggedIn());QVERIFY(QFile::exists(path));}
        {
            MyCardService active(session,nullptr,endpoint,path);
            QSignalSpy switched(&active,&MyCardService::loginSucceeded);
            authStatus=401;
            active.login("second","fixture");QTRY_VERIFY(!active.busy());
            QVERIFY(!active.error().isEmpty());QVERIFY(active.loggedIn());
            QCOMPARE(active.username(),QString("saved-tester"));QCOMPARE(switched.count(),0);
            active.login("second","fixture");active.cancel();
            QVERIFY(active.loggedIn());QCOMPARE(active.username(),QString("saved-tester"));
            QVERIFY(saved.open(QIODevice::ReadOnly));QCOMPARE(saved.readAll(),encrypted);saved.close();
            identity="second";authStatus=200;
            active.login("second","fixture");QTRY_COMPARE(switched.count(),1);
            QCOMPARE(active.username(),identity);
            MyCardService restored(session,nullptr,endpoint,path);
            QCOMPARE(restored.username(),identity);
        }
        {MyCardService wrongEndpoint(session,nullptr,QUrl("http://127.0.0.1:1/"),path);QVERIFY(!wrongEndpoint.loggedIn());}
        {MyCardService restored(session,nullptr,endpoint,path);QVERIFY(restored.loggedIn());authStatus=401;QVERIFY(restored.match(deck.data()));QTRY_VERIFY(!restored.busy());QVERIFY(!restored.loggedIn());QVERIFY(!QFile::exists(path));}
        {MyCardService account(session,nullptr,endpoint,path);authStatus=200;account.login("saved-tester","fixture-password");QTRY_VERIFY(!account.busy());QVERIFY(QFile::exists(path));account.logout();QVERIFY(!QFile::exists(path));}
        {MyCardService restored(session,nullptr,endpoint,path);QVERIFY(!restored.loggedIn());}
        QVERIFY(saved.open(QIODevice::WriteOnly));saved.write("invalid protected session");saved.close();
        {MyCardService corrupt(session,nullptr,endpoint,path);QVERIFY(!corrupt.loggedIn());}
#endif
    }
    void signinBadRequestReason_data() {
        QTest::addColumn<QByteArray>("body");QTest::addColumn<QString>("expected");
        QTest::newRow("account")<<QByteArray("{\"message\":\"i_user_unexists\"}")<<QStringLiteral("未找到此账号，请检查用户名或邮箱");
        QTest::newRow("password")<<QByteArray("{\"message\":\"i_password_error\"}")<<QStringLiteral("密码不正确，请检查后重试");
        QTest::newRow("unknown")<<QByteArray("{\"message\":\"private server detail\"}")<<QStringLiteral("登录请求被服务器拒绝（400），请重试");
        QTest::newRow("html")<<QByteArray("<html>Bad Request</html>")<<QStringLiteral("登录请求被服务器拒绝（400），请重试");
    }
    void signinBadRequestReason() {
        QFETCH(QByteArray,body);QFETCH(QString,expected);
        QTcpServer http;QVERIFY(http.listen(QHostAddress::LocalHost));
        connect(&http,&QTcpServer::newConnection,this,[&]{
            auto* peer=http.nextPendingConnection();auto bytes=std::make_shared<QByteArray>();
            connect(peer,&QTcpSocket::disconnected,peer,&QObject::deleteLater);
            connect(peer,&QTcpSocket::readyRead,this,[&,peer,bytes]{
                *bytes+=peer->readAll();const int split=bytes->indexOf("\r\n\r\n");if(split<0)return;
                int size=0;for(const auto& line:bytes->left(split).split('\n'))if(line.toLower().startsWith("content-length:"))size=line.mid(15).trimmed().toInt();
                if(bytes->size()<split+4+size)return;
                const auto submitted=QJsonDocument::fromJson(bytes->mid(split+4,size)).object();
                QCOMPARE(submitted["account"].toString(),QStringLiteral("fixture"));
                QVERIFY(submitted["password"].toString()==QStringLiteral("  fixture-password  ")); // 密码不裁剪空白。
                peer->write("HTTP/1.1 400 Bad Request\r\nContent-Type: application/json\r\nConnection: close\r\nContent-Length: "+QByteArray::number(body.size())+"\r\n\r\n"+body);peer->disconnectFromHost();
            });
        });
        DuelSession session;MyCardService account(session,nullptr,QUrl(QString("http://127.0.0.1:%1/").arg(http.serverPort())));
        account.login(" fixture ","  fixture-password  ");QTRY_VERIFY(!account.busy());QVERIFY(!account.loggedIn());QCOMPARE(account.error(),expected);
    }
    void monthlyTrendMatchesWebsite() {
        const QDate month(2026, 12, 16);
        const auto reset = [&](int status, const QByteArray& body) {
            return mycard::openingScore(month, "tester", status, body).value_or(-1);
        };
        QCOMPARE(mycard::openingScore(QDate(2026, 1, 1), "tester", 0, {}).value_or(-1), 1000.);
        QCOMPARE(reset(200, R"({"username":"tester","season":"2026-11","pt":1400})"), 1200.);
        QCOMPARE(reset(200, R"({"username":"tester","season":"2026-11","pt":920})"), 920.);
        QCOMPARE(reset(200, R"({"username":"tester","season":"2026-11","rank":0,"pt":0})"), 1000.);
        QCOMPARE(reset(200, "null"), 1000.);
        QCOMPARE(reset(404, ""), 1000.);
        QCOMPARE(reset(500, ""), -1.);
        QCOMPARE(reset(200, R"({"username":"other","season":"2026-11","pt":1400})"), -1.);
        const auto rows = QJsonDocument::fromJson(R"([
            {"type":"athletic","usernamea":"other","usernameb":"tester","winner":"other","start_time":"2026-12-31T15:59:00Z","end_time":"2026-12-31T16:10:00Z","ptb_ex":1215,"ptb":1207},
            {"type":"athletic","usernamea":"tester","usernameb":"other","winner":"tester","start_time":"2026-11-30T16:00:00Z","end_time":"2026-11-30T16:10:00Z","pta_ex":1202,"pta":1215},
            {"type":"athletic","usernamea":"tester","usernameb":"other","winner":"tester","start_time":"2026-11-30T15:59:00Z","end_time":"2026-11-30T16:01:00Z","pta_ex":1390,"pta":1400},
            {"type":"athletic","usernamea":"tester","usernameb":"other","winner":"tester","start_time":"2026-12-01T15:59:00Z","end_time":"2026-12-01T16:01:00Z","pta_ex":1215,"pta":1215}
        ])").array();
        const auto stats = mycard::summarizeMonth(rows, "tester", month);
        QCOMPARE(stats["wins"].toInt(), 1);
        const auto points = stats["points"].toList();
        QCOMPARE(points.size(), 2);
        QCOMPARE(points.first().toMap()["score"].toDouble(), 1215.);
        QCOMPARE(points.first().toMap()["time"].toString(), QString("12-01 00:10"));
        QCOMPARE(points.last().toMap()["delta"].toDouble(), -8.);
        QVERIFY(mycard::summarizeMonth({rows[0], rows[0]}, "tester", month).isEmpty());
    }
    void recentHistoryIsIndependentAndUsesOwnSide() {
        QTcpServer http;QVERIFY(http.listen(QHostAddress::LocalHost));
        int responseMode=0,historyCalls=0,lastLimit=0;QPointer<QTcpSocket> held,heldMonth;
        const auto month = QDateTime::currentDateTimeUtc().toTimeZone(QTimeZone::fromSecondsAheadOfUtc(28800)).date();
        const auto season = month.addMonths(-1).toString("yyyy-MM");
        connect(&http,&QTcpServer::newConnection,this,[&]{
            auto* peer=http.nextPendingConnection();auto buffer=std::make_shared<QByteArray>();
            connect(peer,&QTcpSocket::disconnected,peer,&QObject::deleteLater);
            connect(peer,&QTcpSocket::readyRead,this,[&,peer,buffer]{
                *buffer+=peer->readAll();if(!buffer->contains("\r\n\r\n"))return;
                QJsonObject result;
                if(buffer->startsWith("POST /accounts/signin "))result={{"token","test-token"}};
                else if(buffer->startsWith("GET /accounts/authUser "))result={{"username","tester"},{"u16Secret",1234}};
                else if(buffer->startsWith("GET /ygopro/arena/historyScore?")) {
                    QVERIFY(!buffer->contains("Authorization:"));
                    const auto requested = QUrlQuery(QUrl(QString::fromUtf8(buffer->split(' ')[1]))).queryItemValue("season");
                    if(responseMode == 6) {
                        QVERIFY(requested == season || requested == month.addMonths(-2).toString("yyyy-MM"));
                        result={{"username","tester"},{"season",requested},{"pt",requested == season ? 1080 : 1120},{"rank",321}};
                    } else {
                        QCOMPARE(requested,season);
                        result={{"username","tester"},{"season",season},{"pt",1080}};
                    }
                } else {
                    QVERIFY(buffer->startsWith("GET /ygopro/arena/history?"));++historyCalls;
                    lastLimit=QUrlQuery(QUrl(QString::fromUtf8(buffer->split(' ')[1]))).queryItemValue("page_num").toInt();
                    QVERIFY(!buffer->contains("Authorization:"));
                    if(responseMode==3){
                        if(lastLimit==1000)heldMonth=peer;else held=peer;
                        return;
                    }
                    QJsonArray rows;
                    if(responseMode==6) {
                        const auto query = QUrlQuery(QUrl(QString::fromUtf8(buffer->split(' ')[1])));
                        const int page = query.queryItemValue("page").toInt();
                        QCOMPARE(lastLimit,1000);
                        QVERIFY(page==1 || page==2);
                        const auto game = [&](int offset,int i,bool won) {
                            const auto start=month.addMonths(offset).toString("yyyy-MM-01");
                            rows.append(QJsonObject{{"type","athletic"},{"usernamea","tester"},{"usernameb",QString::number(i)},
                                {"winner",won?"tester":"other"},{"start_time",start+"T00:00:00Z"},{"end_time",start+"T00:10:00Z"},
                                {"pta",won?1080:1060},{"pta_ex",1070}});
                        };
                        if(page==1) {
                            for(int i=0;i<999;++i)game(0,i,true);
                            game(-1,999,true);
                        } else game(-1,1000,false);
                    }
                    if(responseMode==5) {
                        const auto start=month.toString("yyyy-MM-01");
                        rows.append(QJsonObject{{"type","athletic"},{"usernamea","tester"},{"usernameb","first"},{"winner","tester"},
                            {"start_time",start+"T00:00:00Z"},{"end_time",start+"T00:10:00Z"},{"pta",1050},{"pta_ex",1040}});
                    }
                    if(responseMode==0)rows={
                        QJsonObject{{"type","athletic"},{"usernamea","tester"},{"usernameb","first"},{"winner","tester"},{"start_time","2026-12-01T01:00:00Z"},{"pta",1013.25},{"pta_ex",1000}},
                        QJsonObject{{"type","athletic"},{"usernamea","second"},{"usernameb","tester"},{"winner","second"},{"start_time","2026-12-02T01:00:00Z"},{"ptb",1005.25},{"ptb_ex",1013.25}},
                        QJsonObject{{"type","athletic"},{"usernamea","third"},{"usernameb","tester"},{"winner",""},{"userscorea",1},{"userscoreb",1},{"start_time","2026-12-03T01:00:00Z"}}};
                    if(responseMode==4)for(int i=0;i<std::min(lastLimit,25);++i) {
                        rows.append(QJsonObject{{"type","athletic"},{"usernamea","tester"},{"usernameb",QString::number(i)},{"winner","tester"},
                            {"start_time",QDateTime::fromString("2026-12-10T12:00:00Z",Qt::ISODate).addSecs(-3600*i).toString(Qt::ISODate)},{"pta",1010},{"pta_ex",1000}});
                    }
                    if(responseMode==4 && lastLimit==20)rows.append(rows[0]); // 重叠记录不重复显示。
                    result=responseMode==2?QJsonObject{{"bad",true}}:QJsonObject{{"data",rows},{"total",responseMode==6?1001:responseMode==4?25:rows.size()}};
                }
                const auto body=QJsonDocument(result).toJson(QJsonDocument::Compact);
                peer->write("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nConnection: close\r\nContent-Length: "+QByteArray::number(body.size())+"\r\n\r\n"+body);peer->disconnectFromHost();
            });
        });
        DuelSession session;MyCardService account(session,nullptr,QUrl(QString("http://127.0.0.1:%1/").arg(http.serverPort())));
        account.login("tester","fixture");QTRY_VERIFY(account.loggedIn());
        account.refreshHistory();QTRY_VERIFY(!account.historyLoading());QCOMPARE(account.history().size(),3);
        auto row=account.history()[0].toMap();QCOMPARE(row["result"].toString(),QStringLiteral("平局"));QVERIFY(!row["hasDelta"].toBool());
        row=account.history()[1].toMap();QCOMPARE(row["opponent"].toString(),QString("second"));QCOMPARE(row["delta"].toDouble(),-8.0);QCOMPARE(row["result"].toString(),QStringLiteral("败北"));
        QCOMPARE(account.history()[2].toMap()["delta"].toDouble(),13.25);QVERIFY(!account.matching());QVERIFY(!account.busy());
        responseMode=1;account.refreshHistory();QTRY_VERIFY(!account.historyLoading());QVERIFY(account.history().isEmpty());QVERIFY(account.historyError().isEmpty());
        responseMode=2;account.refreshHistory();QTRY_VERIFY(!account.historyLoading());QVERIFY(!account.historyError().isEmpty());QVERIFY(account.loggedIn());
        responseMode=4;account.refreshHistory();QTRY_VERIFY(!account.historyLoading());QCOMPARE(account.history().size(),10);QVERIFY(account.historyHasMore());
        responseMode=2;account.loadMoreHistory();QTRY_VERIFY(!account.historyLoading());QCOMPARE(account.history().size(),10);QVERIFY(!account.historyError().isEmpty());
        responseMode=4;account.loadMoreHistory();account.loadMoreHistory();QTRY_VERIFY(!account.historyLoading());QCOMPARE(lastLimit,20);QCOMPARE(account.history().size(),20);
        account.loadMoreHistory();QTRY_VERIFY(!account.historyLoading());QCOMPARE(lastLimit,30);QCOMPARE(account.history().size(),25);QVERIFY(!account.historyHasMore());
        const auto calls=historyCalls;account.loadMoreHistory();QTest::qWait(30);QCOMPARE(historyCalls,calls);
        responseMode=1;account.refreshMonth();QTRY_VERIFY(!account.monthLoading());
        QCOMPARE(lastLimit,1000);QVERIFY(account.monthStats().contains("points"));QCOMPARE(account.history().size(),25);
        responseMode=2;account.refreshMonth();QTRY_VERIFY(!account.monthLoading());QVERIFY(account.monthStats().isEmpty());
        QVERIFY(!account.busy());QVERIFY(account.historyError().isEmpty());
        responseMode=5;account.refreshMonth();QTRY_VERIFY(!account.monthLoading());
        QCOMPARE(account.monthStats()["opening"].toDouble(),month.month()%3==1?1000.:1040.);
        QCOMPARE(account.monthStats()["points"].toList().size(),1);
        responseMode=6;account.refreshMonth();QTRY_VERIFY(!account.monthLoading());
        QVERIFY(account.hasPreviousMonth());
        QCOMPARE(account.monthStats()["points"].toList().size(),999);
        const int firstPageCalls=historyCalls;
        account.selectMonth(-1);QTRY_VERIFY(!account.monthLoading());
        QCOMPARE(historyCalls,firstPageCalls+1);
        QCOMPARE(account.monthOffset(),-1);
        QCOMPARE(account.monthLabel(),month.addMonths(-1).toString(QStringLiteral("yyyy 年 M 月")));
        QCOMPARE(account.monthStats()["points"].toList().size(),2);
        QCOMPARE(account.monthStats()["wins"].toInt(),1);
        QCOMPARE(account.monthStats()["rank"].toInt(),321);
        QCOMPARE(account.monthStats()["opening"].toDouble(),month.addMonths(-1).month()%3==1?1000.:1060.);
        QVERIFY(!account.hasPreviousMonth());
        account.selectMonth(0);QVERIFY(!account.monthLoading());
        QCOMPARE(account.monthStats()["points"].toList().size(),999);
        QVERIFY(!account.monthStats().contains("rank"));
        account.selectMonth(1);QCOMPARE(account.monthOffset(),0);
        account.selectMonth(-1);QVERIFY(!account.monthLoading());
        QCOMPARE(historyCalls,firstPageCalls+1);QCOMPARE(account.history().size(),25);
        responseMode=3;account.refreshMonth();QTRY_VERIFY(heldMonth);
        const QPointer<QTcpSocket> cancelled=heldMonth;
        responseMode=6;account.selectMonth(-1);QTRY_VERIFY(!account.monthLoading());
        QTRY_VERIFY(cancelled.isNull() || cancelled->state()==QAbstractSocket::UnconnectedState);
        QCOMPARE(account.monthStats()["rank"].toInt(),321);
        heldMonth=nullptr;
        responseMode=3;account.refreshMonth();QTRY_VERIFY(heldMonth);account.refreshHistory();QTRY_VERIFY(held);
        QTRY_VERIFY(account.monthLoading() && account.historyLoading());
        account.logout();QVERIFY(!account.monthLoading());QVERIFY(account.monthStats().isEmpty());QVERIFY(!account.historyLoading());QVERIFY(account.history().isEmpty());QVERIFY(!account.historyHasMore());
        QTRY_VERIFY(held.isNull() || held->state()==QAbstractSocket::UnconnectedState);
        QTRY_VERIFY(heldMonth.isNull() || heldMonth->state()==QAbstractSocket::UnconnectedState);
    }
    void liveAuthenticationTransport() {
        if(!qEnvironmentVariableIsSet("YGO_TEST_LIVE_NETWORK"))QSKIP("仅显式启用时检查公开认证端点，不发送账号密码");
        qInfo()<<"TLS backend"<<QSslSocket::activeBackend()<<"available"<<QSslSocket::availableBackends();
        QNetworkAccessManager network;QNetworkRequest request(QUrl("https://sapi.moecube.com:444/accounts/authUser"));request.setTransferTimeout(15000);
        auto* reply=network.get(request);QSignalSpy finished(reply,&QNetworkReply::finished);
        connect(reply,&QNetworkReply::sslErrors,this,[](const QList<QSslError>& errors){for(const auto& error:errors)qInfo()<<"TLS validation"<<error.error()<<error.errorString();});
        QVERIFY(finished.wait(20000));
        const int status=reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        qInfo()<<"Authentication transport"<<status<<reply->error()<<reply->errorString();
        QVERIFY2(status==401 || status==403,qPrintable(reply->errorString()));reply->deleteLater();
        QNetworkRequest signin(QUrl("https://sapi.moecube.com:444/accounts/signin"));signin.setHeader(QNetworkRequest::ContentTypeHeader,"application/json");signin.setTransferTimeout(15000);
        auto* signinReply=network.post(signin,"{}");QSignalSpy signinFinished(signinReply,&QNetworkReply::finished);
        QVERIFY(signinFinished.wait(20000));const int signinStatus=signinReply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        qInfo()<<"Signin transport"<<signinStatus<<signinReply->error()<<signinReply->errorString();
        QVERIFY2(signinStatus>=400 && signinStatus<500,qPrintable(signinReply->errorString()));signinReply->deleteLater();
    }
    void connectionRefusalIsNotReportedAsOffline() {
        QTcpServer port;QVERIFY(port.listen(QHostAddress::LocalHost));const auto unused=port.serverPort();port.close();
        DuelSession session;MyCardService account(session,nullptr,QUrl(QString("http://127.0.0.1:%1/").arg(unused)));
        account.login("fixture","fixture-password");QTRY_VERIFY(!account.busy());
        QCOMPARE(account.error(),QStringLiteral("MyCard 服务器拒绝连接，请稍后重试"));QVERIFY(!account.loggedIn());
    }
    void matchRecovery_data() {
        QTest::addColumn<QString>("scenario");
        for(const auto name:{"timeout","temporary","persistent","cancel","unauthorized","conflict","unsent","sent","dropped"})
            QTest::newRow(name)<<QString::fromLatin1(name);
    }
    void matchRecovery() {
        QFETCH(QString,scenario);
        QTemporaryDir dir;QVERIFY(dir.isValid());
        QTcpServer http;QVERIFY(http.listen(QHostAddress::LocalHost));
        const auto port=http.serverPort();
        const auto endpoint=QUrl(QString("http://127.0.0.1:%1/").arg(port));
        const auto logPath=dir.filePath("mycard-match.log");
        if(scenario=="temporary") {
            QFile full(logPath);QVERIFY(full.open(QIODevice::WriteOnly));
            QVERIFY(full.resize(128*1024));
        }
        auto readLog=[&]{
            QFile log(logPath);
            return log.open(QIODevice::ReadOnly)?log.readAll():QByteArray();
        };
        int auth=0,posts=0;
        QPointer<QTcpSocket> pending;
        connect(&http,&QTcpServer::newConnection,this,[&]{
            auto* peer=http.nextPendingConnection();
            auto buffer=std::make_shared<QByteArray>();
            connect(peer,&QTcpSocket::disconnected,peer,&QObject::deleteLater);
            connect(peer,&QTcpSocket::readyRead,this,[&,peer,buffer]{
                *buffer+=peer->readAll();
                const int split=buffer->indexOf("\r\n\r\n");
                if(split<0)return;
                int size=0;
                for(const auto& line:buffer->left(split).split('\n'))
                    if(line.toLower().startsWith("content-length:"))size=line.mid(15).trimmed().toInt();
                if(buffer->size()<split+4+size)return;
                int code=200;
                QByteArray body=R"({"username":"private-name","u16Secret":987654})";
                if(buffer->startsWith("POST /accounts/signin "))body=R"({"token":"private-token"})";
                else if(buffer->startsWith("GET /accounts/authUser ")) {
                    ++auth; // 第一次为登录，之后才是匹配验证。
                    if(auth==2 && scenario=="timeout")return;
                    if(auth==2 && scenario=="unsent")http.close();
                    if(auth==2 && scenario=="unauthorized")code=401;
                    if(auth>=2 && (scenario=="persistent" || (auth==2 && (scenario=="temporary" || scenario=="cancel"))))code=503;
                } else if(buffer->startsWith("POST /ygopro/match?")) {
                    ++posts;
                    QCOMPARE(buffer->mid(split+4),QByteArray("null"));
                    if(scenario=="dropped"){peer->abort();return;}
                    if(scenario=="conflict")code=409;
                    else if(scenario=="sent")code=504;
                    else {pending=peer;return;}
                } else QFAIL("Unexpected endpoint");
                peer->write("HTTP/1.1 "+QByteArray::number(code)+" Result\r\nConnection: close\r\nContent-Length: "
                            +QByteArray::number(body.size())+"\r\n\r\n"+body);
                peer->disconnectFromHost();
            });
        });
        DuelSession session;MyCardService account(session,nullptr,endpoint,dir.filePath("session.bin"));
        account.login("private-name","private-password");QTRY_VERIFY(account.loggedIn());
        DeckList deck;deck.zones[0].fill(89631139,40);
        QVERIFY(account.match(deck.data()));
        if(scenario=="cancel" || scenario=="unsent") {
            QTRY_VERIFY(readLog().contains("event=retry"));
            QVERIFY(account.matching());QVERIFY(!account.match(deck.data()));
            if(scenario=="cancel") {
                account.cancel();QTest::qWait(850);
                QCOMPARE(auth,2);QCOMPARE(posts,0);QVERIFY(account.error().isEmpty());
                QVERIFY(account.match(deck.data()));
            } else QVERIFY(http.listen(QHostAddress::LocalHost,port));
        }
        const bool posted=scenario=="sent" || scenario=="conflict" || scenario=="dropped";
        if(scenario=="persistent" || scenario=="unauthorized" || posted) {
            QTRY_VERIFY(!account.busy());QVERIFY(!account.error().isEmpty());
            QCOMPARE(auth,scenario=="persistent"?3:2);
            QCOMPARE(posts,posted?1:0);
            QCOMPARE(account.loggedIn(),scenario!="unauthorized");
            QCOMPARE(readLog().count("event=retry"),scenario=="persistent"?1:0);
            QVERIFY(readLog().contains("event=failed"));
        } else {
            QTRY_VERIFY_WITH_TIMEOUT(pending,scenario=="timeout"?20000:4000);
            QCOMPARE(auth,3);QCOMPARE(posts,1);
            QVERIFY(account.matching());QVERIFY(account.error().isEmpty());
            if(scenario=="timeout")QVERIFY(readLog().contains("http=0 network="));
            if(scenario=="temporary") {
                QCOMPARE(QFileInfo(logPath+".1").size(),128*1024);
                QVERIFY(QFileInfo(logPath).size()<128*1024);
                QVERIFY(readLog().contains("phase=queue event=sent"));
                QTest::qWait(5200);
                QVERIFY(account.matching());QCOMPARE(posts,1);
                QVERIFY(readLog().contains("http=503"));
            }
            account.cancel();QVERIFY(!account.busy());QVERIFY(account.error().isEmpty());
            QVERIFY(readLog().contains("event=cancel"));
        }
        const auto log=readLog();
        QVERIFY(log.contains("phase=auth"));QVERIFY(log.contains("elapsed_ms="));
        QVERIFY(!log.contains("private-"));QVERIFY(!log.contains("987654"));
        QVERIFY(!log.contains("Authorization"));QVERIFY(!log.contains("arena="));
        QVERIFY(!log.contains(QByteArray("private-name:987654").toBase64()));
    }
    void loginCancelAndJoin_data() {
        QTest::addColumn<bool>("play");
        QTest::addColumn<bool>("disconnectFirst");
        QTest::addColumn<double>("delta");
        QTest::addColumn<bool>("early");
        QTest::newRow("lobby") << false << false << 0. << false;
        QTest::newRow("confirm") << true << false << 12.25 << false;
        QTest::newRow("disconnect") << true << true << -8.75 << false;
        QTest::newRow("unchanged") << true << true << 0. << false;
        QTest::newRow("confirm-before-rating") << true << false << 12.25 << true;
    }
    void loginCancelAndJoin() {
        QFETCH(bool,play);
        QFETCH(bool,disconnectFirst);
        QFETCH(double,delta);
        QFETCH(bool,early);
        int ratingCalls=0;
        QTcpServer http,game;QVERIFY(http.listen(QHostAddress::LocalHost));QVERIFY(game.listen(QHostAddress::LocalHost));
        bool hold=true;int authCalls=0,matchCalls=0;QPointer<QTcpSocket> held;
        connect(&http,&QTcpServer::newConnection,this,[&]{
            auto* peer=http.nextPendingConnection();auto buffer=std::make_shared<QByteArray>();
            connect(peer,&QTcpSocket::disconnected,peer,&QObject::deleteLater);
            connect(peer,&QTcpSocket::readyRead,this,[&,peer,buffer]{
                *buffer+=peer->readAll();const int split=buffer->indexOf("\r\n\r\n");if(split<0)return;
                const auto header=buffer->left(split);int length=0;
                for(const auto& line:header.split('\n'))if(line.toLower().startsWith("content-length:"))length=line.mid(15).trimmed().toInt();
                if(buffer->size()<split+4+length)return;
                QJsonObject result;
                if(header.startsWith("POST /accounts/signin "))result={{"token","test-token"}};
                else if(header.startsWith("GET /accounts/authUser ")) {
                    ++authCalls;QVERIFY(header.contains("Bearer test-token"));
                    if(early && authCalls==4) {
                        peer->write("HTTP/1.1 503 Unavailable\r\nConnection: close\r\nContent-Length: 0\r\n\r\n");
                        peer->disconnectFromHost();return;
                    }
                    result={{"username","tester"},{"u16Secret",1234}};
                }
                else if(header.startsWith("POST /ygopro/match?")) {
                    ++matchCalls;QVERIFY(header.contains("arena=athletic"));QVERIFY(header.contains("Basic "+QByteArray("tester:1234").toBase64()));
                    if(hold){held=peer;return;}
                    result={{"address","127.0.0.1"},{"port",game.serverPort()},{"password","fixture-room"}};
                } else if(header.startsWith("GET /ygopro/arena/history?")) {
                    QVERIFY(header.contains("page_num=1 "));
                    QVERIFY(!header.toLower().contains("authorization:"));
                    ++ratingCalls;
                    const auto other=ratingCalls==1 && disconnectFirst?"stranger":"opponent";
                    const auto end=QDateTime::currentDateTimeUtc().addSecs(ratingCalls==1 && !disconnectFirst?-600:0);
                    const QString key=disconnectFirst?"ptb":"pta";
                    const QJsonObject row{{"type","athletic"},{"usernamea",disconnectFirst?other:"tester"},
                        {"usernameb",disconnectFirst?"tester":other},{"end_time",end.toString(Qt::ISODateWithMs)},
                        {key+"_ex",1200},{key,ratingCalls==1?1300:1200+delta}};
                    result={{"data",QJsonArray{row}}};
                } else QFAIL("Unexpected endpoint");
                const auto body=QJsonDocument(result).toJson(QJsonDocument::Compact);
                peer->write("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nConnection: close\r\nContent-Length: "+QByteArray::number(body.size())+"\r\n\r\n"+body);peer->disconnectFromHost();
            });
        });
        DuelSession session;MyCardService account(session,nullptr,QUrl(QString("http://127.0.0.1:%1/").arg(http.serverPort())));
        account.login("tester","fixture-password");QTRY_VERIFY(account.loggedIn());QVERIFY(!account.busy());QCOMPARE(account.username(),QString("tester"));
        DeckList deck;for(int i=0;i<40;++i)deck.zones[0].append(14558127);
        QVERIFY(account.match(deck.data()));QTRY_COMPARE(matchCalls,1);QVERIFY(account.matching());QVERIFY(!account.arenaDuel());account.cancel();QVERIFY(!account.matching());QTRY_VERIFY(held.isNull() || held->state()==QAbstractSocket::UnconnectedState);QVERIFY(!session.active());
        hold=false;QSignalSpy sent(&session,&DuelSession::packetSent);
        QSignalSpy finished(&account,&MyCardService::matchFinished);
        QVERIFY(account.match(deck.data()));QTRY_VERIFY(game.hasPendingConnections());auto* peer=game.nextPendingConnection();
        QByteArray host(20,'\0');host[5]=1;
        peer->write(wire::packet(0x12,host)+wire::packet(0x13,QByteArray(1,'\0')));
        QTRY_VERIFY(session.joined());QTRY_VERIFY(!session.submittedDeck()["main"].toList().isEmpty());
        QCOMPARE(session.submittedDeck(),deck.data());QVERIFY(!account.matching());QCOMPARE(authCalls,3);
        QVERIFY(account.arenaDuel());
        QVERIFY(std::any_of(sent.begin(),sent.end(),[](const auto& row){return row[0].toInt()==0x22;}));
        if(!play) {
            session.leave();
            QVERIFY(!account.arenaDuel());
            QCOMPARE(finished.count(),0);
            account.logout();QVERIFY(!account.loggedIn());
            return;
        }
        const auto start=wire::packet(0x15)+wire::packet(1,QByteArray::fromHex("040005401f0000401f000028000f0028000f00"));
        const auto win=wire::packet(1,QByteArray::fromHex("050001"));
        peer->write(wire::packet(0x20,wire::utf16("opponent",20)+char(1))+start+win+wire::packet(7));
        QTRY_VERIFY(session.siding());
        QVERIFY(account.arenaDuel());
        QVERIFY(account.matchRating().isEmpty());
        QCOMPARE(ratingCalls,0);
        session.confirmResult();
        QCOMPARE(finished.count(),0);
        QVERIFY(session.submitDeckData(deck.data()));
        // 等第二局真正开局，避免模拟服务器在换备包还没发出时就关闭连接。
        peer->write(start);
        QTRY_COMPARE(session.info()["gameNumber"].toInt(),2);
        QCOMPARE(finished.count(),0);
        peer->write((delta<0?wire::packet(1,QByteArray::fromHex("050101")):win)+wire::packet(0x16));
        if(disconnectFirst)peer->disconnectFromHost();
        QTRY_VERIFY(session.resultPending() && !session.inDuel());
        if(disconnectFirst) {
            QTRY_VERIFY(!session.active());
            QCOMPARE(finished.count(),1);
        }
        QTRY_COMPARE(ratingCalls,1);
        QVERIFY(account.arenaDuel());
        QVERIFY(account.matchRating()["loading"].toBool());
        if(!early) {
            QTRY_VERIFY(account.matchRating().contains("delta"));
            QCOMPARE(account.matchRating()["delta"].toDouble(),delta);
            QCOMPARE(ratingCalls,2);
        }
        QVERIFY(!account.busy() && !account.historyLoading() && account.history().isEmpty());
        session.confirmResult();
        if(early) {
            QTest::qWait(1200);
            QCOMPARE(ratingCalls,1);
        }
        QVERIFY(account.matchRating().isEmpty());
        QTRY_VERIFY(!session.active());
        QVERIFY(!account.arenaDuel());
        QCOMPARE(finished.count(),1);
        session.leave();
        QCOMPARE(finished.count(),1);
        if(early) {
            // 第一场结算后留在同一进程，下一场首次验证失败，重连后只进一次队列。
            hold=true;
            QVERIFY(account.match(deck.data()));
            QTRY_COMPARE(matchCalls,3);
            QCOMPARE(authCalls,5);
            QTest::qWait(16000);
            QVERIFY(account.matching());QVERIFY(account.error().isEmpty());
            QCOMPARE(matchCalls,3);QVERIFY(held && held->state()==QAbstractSocket::ConnectedState);
            account.cancel();
        }
        account.logout();QVERIFY(!account.loggedIn());
    }
};
QTEST_GUILESS_MAIN(MyCardTest)
#include "mycard_test.moc"
