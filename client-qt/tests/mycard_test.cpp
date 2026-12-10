#include "mycard_service.h"
#include <QtTest>
#include <QTcpServer>
#include <QSignalSpy>
#include <QJsonDocument>
#include <QJsonArray>
#include <QSslSocket>
#include <QUrlQuery>
#include <QDateTime>
#include <QTemporaryDir>
#include <QFile>
using namespace sidera;
class MyCardTest : public QObject {
    Q_OBJECT
private slots:
    void savedLoginSurvivesRestartAndLogoutClearsIt() {
#ifndef Q_OS_WIN
        QSKIP("Windows 登录凭据保护测试");
#else
        QTemporaryDir directory;QVERIFY(directory.isValid());const auto path=directory.filePath("session.bin");
        QTcpServer http;QVERIFY(http.listen(QHostAddress::LocalHost));int authStatus=200,signins=0;
        connect(&http,&QTcpServer::newConnection,this,[&]{
            auto* peer=http.nextPendingConnection();auto buffer=std::make_shared<QByteArray>();
            connect(peer,&QTcpSocket::disconnected,peer,&QObject::deleteLater);
            connect(peer,&QTcpSocket::readyRead,this,[&,peer,buffer]{
                *buffer+=peer->readAll();if(!buffer->contains("\r\n\r\n"))return;
                const bool signin=buffer->startsWith("POST /accounts/signin ");if(signin)++signins;
                const int status=signin?200:authStatus;
                const auto body=QJsonDocument(signin?QJsonObject{{"token","fixture-persisted-token"}}:QJsonObject{{"username","saved-tester"},{"u16Secret",123}}).toJson(QJsonDocument::Compact);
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
    void recentHistoryIsIndependentAndUsesOwnSide() {
        QTcpServer http;QVERIFY(http.listen(QHostAddress::LocalHost));
        int responseMode=0,historyCalls=0,lastLimit=0;QPointer<QTcpSocket> held;
        connect(&http,&QTcpServer::newConnection,this,[&]{
            auto* peer=http.nextPendingConnection();auto buffer=std::make_shared<QByteArray>();
            connect(peer,&QTcpSocket::disconnected,peer,&QObject::deleteLater);
            connect(peer,&QTcpSocket::readyRead,this,[&,peer,buffer]{
                *buffer+=peer->readAll();if(!buffer->contains("\r\n\r\n"))return;
                QJsonObject result;
                if(buffer->startsWith("POST /accounts/signin "))result={{"token","test-token"}};
                else if(buffer->startsWith("GET /accounts/authUser "))result={{"username","tester"},{"u16Secret",1234}};
                else {
                    QVERIFY(buffer->startsWith("GET /ygopro/arena/history?"));++historyCalls;
                    lastLimit=QUrlQuery(QUrl(QString::fromUtf8(buffer->split(' ')[1]))).queryItemValue("page_num").toInt();
                    QVERIFY(!buffer->contains("Authorization:"));
                    if(responseMode==3){held=peer;return;}
                    QJsonArray rows;
                    if(responseMode==0)rows={
                        QJsonObject{{"type","athletic"},{"usernamea","tester"},{"usernameb","first"},{"winner","tester"},{"start_time","2026-12-01T01:00:00Z"},{"pta",1013.25},{"pta_ex",1000}},
                        QJsonObject{{"type","athletic"},{"usernamea","second"},{"usernameb","tester"},{"winner","second"},{"start_time","2026-12-02T01:00:00Z"},{"ptb",1005.25},{"ptb_ex",1013.25}},
                        QJsonObject{{"type","athletic"},{"usernamea","third"},{"usernameb","tester"},{"winner",""},{"userscorea",1},{"userscoreb",1},{"start_time","2026-12-03T01:00:00Z"}}};
                    if(responseMode==4)for(int i=0;i<std::min(lastLimit,25);++i) {
                        rows.append(QJsonObject{{"type","athletic"},{"usernamea","tester"},{"usernameb",QString::number(i)},{"winner","tester"},
                            {"start_time",QDateTime::fromString("2026-12-10T12:00:00Z",Qt::ISODate).addSecs(-3600*i).toString(Qt::ISODate)},{"pta",1010},{"pta_ex",1000}});
                    }
                    if(responseMode==4 && lastLimit==20)rows.append(rows[0]); // 重叠记录不重复显示。
                    result=responseMode==2?QJsonObject{{"bad",true}}:QJsonObject{{"data",rows},{"total",responseMode==4?25:rows.size()}};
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
        responseMode=3;account.refreshHistory();QTRY_VERIFY(held);account.logout();QVERIFY(!account.historyLoading());QVERIFY(account.history().isEmpty());QVERIFY(!account.historyHasMore());
        QTRY_VERIFY(held.isNull() || held->state()==QAbstractSocket::UnconnectedState);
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
    void loginCancelAndJoin() {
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
                else if(header.startsWith("GET /accounts/authUser ")) {++authCalls;QVERIFY(header.contains("Bearer test-token"));result={{"username","tester"},{"u16Secret",1234}};}
                else if(header.startsWith("POST /ygopro/match?")) {
                    ++matchCalls;QVERIFY(header.contains("arena=athletic"));QVERIFY(header.contains("Basic "+QByteArray("tester:1234").toBase64()));
                    if(hold){held=peer;return;}
                    result={{"address","127.0.0.1"},{"port",game.serverPort()},{"password","fixture-room"}};
                } else QFAIL("Unexpected endpoint");
                const auto body=QJsonDocument(result).toJson(QJsonDocument::Compact);
                peer->write("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nConnection: close\r\nContent-Length: "+QByteArray::number(body.size())+"\r\n\r\n"+body);peer->disconnectFromHost();
            });
        });
        DuelSession session;MyCardService account(session,nullptr,QUrl(QString("http://127.0.0.1:%1/").arg(http.serverPort())));
        account.login("tester","fixture-password");QTRY_VERIFY(account.loggedIn());QVERIFY(!account.busy());QCOMPARE(account.username(),QString("tester"));
        DeckList deck;for(int i=0;i<40;++i)deck.zones[0].append(14558127);
        QVERIFY(account.match(deck.data()));QTRY_COMPARE(matchCalls,1);QVERIFY(account.matching());account.cancel();QVERIFY(!account.matching());QTRY_VERIFY(held.isNull() || held->state()==QAbstractSocket::UnconnectedState);QVERIFY(!session.active());
        hold=false;QSignalSpy sent(&session,&DuelSession::packetSent);
        QVERIFY(account.match(deck.data()));QTRY_VERIFY(game.hasPendingConnections());auto* peer=game.nextPendingConnection();
        peer->write(wire::packet(0x12,QByteArray(20,'\0'))+wire::packet(0x13,QByteArray(1,'\0')));
        QTRY_VERIFY(session.joined());QTRY_VERIFY(!session.submittedDeck()["main"].toList().isEmpty());
        QCOMPARE(session.submittedDeck(),deck.data());QVERIFY(!account.matching());QCOMPARE(authCalls,3);
        QVERIFY(std::any_of(sent.begin(),sent.end(),[](const auto& row){return row[0].toInt()==0x22;}));
        session.leave();account.logout();QVERIFY(!account.loggedIn());
    }
};
QTEST_GUILESS_MAIN(MyCardTest)
#include "mycard_test.moc"
