#include "client_controller.h"
#include "card_tone_provider.h"
#include <QtQuickTest/quicktest.h>
#include <QQmlEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QTemporaryDir>
#include <QImage>
#include <QBuffer>
#include <QDir>
#include <QTcpServer>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTest>

class UiSetup : public QObject {
    Q_OBJECT
    Q_PROPERTY(QStringList sentChats READ sentChats NOTIFY sentChatsChanged)
signals:
    void sentChatsChanged();
public slots:
    QString practiceDataRoot() const {return qEnvironmentVariable("YGO_ENGINE_TEST_DATA");}
    void enablePracticeAnimations() {controller_.duelSession().setPresentationEnabled(true);}
    bool startFastReplayFixture(bool targetMonster = false, int draws = 3, bool withTurns = false, bool effects = false) {
        using namespace sidera;
        auto& session=controller_.duelSession();session.leave();session.setPresentationEnabled(true);session.setReplaySpeed(4);
        QByteArray start=QByteArray::fromHex("040005");wire::u32(start,8000);wire::u32(start,8000);
        for(int p=0;p<2;++p){wire::u16(start,40);wire::u16(start,15);}
        QByteArray draw=QByteArray::fromHex("5a0001");wire::u32(draw,89631139);
        const QByteArray metadata="{\"players\":[\"first\",\"second\"]}";
        QByteArray cache="YGEC1\n";wire::u32(cache,metadata.size());cache+=metadata;
        QList<QByteArray> frames{start};
        for(int i=0;i<draws;++i) {
            if(withTurns)frames.append(QByteArray::fromHex(i%2?"2801":"2800"));
            frames.append(draw);
        }
        if (targetMonster) {
            // 表侧怪兽入场后被无效，连续两次成为对象，中间只刷新攻击力。
            QByteArray move(1,char(50));wire::u32(move,89631139);
            move+=QByteArray::fromHex("000000000004000100000000");
            const auto disabled=QByteArray::fromHex("0600040c0000000000080001000000");
            const auto target=QByteArray::fromHex("530100040000");
            const auto attack=QByteArray::fromHex("0600040c0000000001000034080000");
            frames={start,move,disabled,target,attack,target};
        }
        if(effects) {
            QByteArray move(1,char(50));wire::u32(move,46986414);
            move+=QByteArray::fromHex("000000000004000100000000");
            const auto link=[](int number,int slot) {
                QByteArray b(1,char(70));wire::u32(b,46986414);
                b+=QByteArray::fromHex("00040000000400");
                wire::u32(b,46986414u*16+slot);wire::u8(b,number);return b;
            };
            frames={start,move,link(1,0),link(2,1),QByteArray::fromHex("4802"),
                    QByteArray::fromHex("4902"),QByteArray::fromHex("4801"),QByteArray::fromHex("4a")};
        }
        for(const auto& frame:frames){wire::u32(cache,frame.size());cache+=frame;}
        return session.loadReplay(cache);
    }
    void dragCard(QQuickItem* from, QQuickItem* to) {
        auto window=from->window();
        const auto start=from->mapToScene(QPointF(from->width()/2,from->height()/2)).toPoint();
        const auto end=to->mapToScene(QPointF(to->width()/2,to->height()/2)).toPoint();
        QTest::mousePress(window,Qt::LeftButton,Qt::NoModifier,start);
        for(int step=1;step<=12;++step)QTest::mouseMove(window,start+(end-start)*step/12,20);
        QTest::mouseRelease(window,Qt::LeftButton,Qt::NoModifier,end,20);
    }
    void startSideLobby() {
        using namespace sidera;
        if(!sideServer_.listen(QHostAddress::LocalHost,0))qFatal("Cannot start side fixture");
        connect(&sideServer_,&QTcpServer::newConnection,this,[this]{
            fixturePeer_=sideServer_.nextPendingConnection();
            fixturePeer_->write(wire::packet(0x12,QByteArray(20,'\0'))+wire::packet(0x13,QByteArray(1,'\0')));
        });
        controller_.duelSession().join("127.0.0.1",sideServer_.serverPort(),"fixture","");
    }
    void sideTransition(bool start) {fixturePeer_->write(sidera::wire::packet(start?0x15:7));}
    bool liveAvatarProbeEnabled() const { return qEnvironmentVariableIsSet("YGO_TEST_LIVE_AVATAR"); }
    void resetAvatarRequests() { avatarRequests_.clear(); }
    int avatarRequestCount(const QString& name) const { return avatarRequests_.value(name); }
    QString ratingFixtureEndpoint() { return avatarFixtureEndpoint()+"rating/"; }
    QString avatarFixtureEndpoint() {
        if(!avatarServer_.isListening()) {
            if(!avatarServer_.listen(QHostAddress::LocalHost,0)) return {};
            connect(&avatarServer_,&QTcpServer::newConnection,this,[this] {
                auto peer=avatarServer_.nextPendingConnection();
                connect(peer,&QTcpSocket::disconnected,peer,&QObject::deleteLater);
                connect(peer,&QTcpSocket::readyRead,peer,[this,peer] {
                    const auto request=peer->readAll();
                    const auto name=QUrl::fromPercentEncoding(request.split(' ').value(1));
                    if(name.startsWith("/art/")) {
                        QImage image(8,12,QImage::Format_RGB32);image.fill(name.contains("slow")?Qt::blue:Qt::red);
                        QByteArray body;QBuffer buffer(&body);buffer.open(QIODevice::WriteOnly);image.save(&buffer,"PNG");
                        QTimer::singleShot(name.contains("slow")?500:20,peer,[peer,body]{
                            peer->write("HTTP/1.1 200 OK\r\nContent-Type: image/png\r\nContent-Length: "+QByteArray::number(body.size())+"\r\nConnection: close\r\n\r\n"+body);
                            peer->disconnectFromHost();
                        });return;
                    }
                    if(name.startsWith("/rating/")) {
                        const auto user=name.mid(8);
                        const QByteArray body=user=="missing"?R"({"pt":1000,"arena_rank":0})"
                            :user=="invalid"?R"({"pt":null,"arena_rank":5})"
                            :user=="broken"?"bad json"
                            :user=="zero"?R"({"pt":0,"arena_rank":999})"
                            :user=="slow"?R"({"pt":1500,"arena_rank":100})":R"({"pt":1186,"arena_rank":552,"athletic_win":6,"athletic_lose":3,"athletic_draw":1})";
                        QTimer::singleShot(user=="slow"?150:0,peer,[peer,body,user]{
                            peer->write(QByteArray("HTTP/1.1 ")+(user=="offline"?"503 Service Unavailable":"200 OK")
                                +"\r\nContent-Length: "+QByteArray::number(body.size())+"\r\nConnection: close\r\n\r\n"+body);
                            peer->disconnectFromHost();
                        });
                        return;
                    }
                    const auto account=name.mid(1).chopped(7);
                    const int attempt=++avatarRequests_[account];
                    const bool missing=name.contains("missing");
                    const bool unavailable=name.contains("offline") || (name.contains("retry") && attempt==1);
                    const QByteArray body=missing?"not found":name.contains(QStringLiteral("水橋パルスィ"))?"https://example.com/own.png":"https://example.com/other.png";
                    QTimer::singleShot(name.contains(QStringLiteral("水橋パルスィ"))?120:0,peer,[peer,body,missing,unavailable]{
                        peer->write(QByteArray("HTTP/1.1 ")+(missing?"404 Not Found":unavailable?"503 Service Unavailable":"200 OK")+"\r\nContent-Length: "+QByteArray::number(body.size())+"\r\nConnection: close\r\n\r\n"+body);
                        peer->disconnectFromHost();
                    });
                });
            });
        }
        return QString("http://127.0.0.1:%1/").arg(avatarServer_.serverPort());
    }
    void showExtraCardsFixture() {
        using namespace sidera;
        QByteArray messages;
        for(int player=0;player<2;++player) for(int sequence=0;sequence<15;++sequence) {
            QByteArray query;wire::u8(query,7);wire::u8(query,player);wire::u8(query,64);wire::u8(query,sequence);
            wire::u32(query,16);wire::u32(query,3);
            wire::u32(query,player==0?89631139u:sequence==0?14558127u:sequence==1?46986414u:0u);
            const int position=player==1 && (sequence==0 || sequence==2)?1:8;
            wire::u32(query,quint32(position)<<24);
            messages+=wire::packet(1,query);
        }
        if(fixturePeer_)fixturePeer_->write(messages);
    }
    void sendFixtureMessage(const QString& hex) {
        if(fixturePeer_)fixturePeer_->write(sidera::wire::packet(1,QByteArray::fromHex(hex.toLatin1())));
    }
    QStringList sentChats() const { return sentChats_; }
    void pressReturn(QQuickItem* input) {
        // Main 是独立窗口，键盘事件应发给输入框所在窗口。
        QTest::keyClick(input->window(), Qt::Key_Return);
    }
    void applicationAvailable() {
        QQuickStyle::setStyle("Basic");
        {
            auto db = QSqlDatabase::addDatabase("QSQLITE", "ui-fixture");
            db.setDatabaseName(directory_.filePath("cards.cdb"));
            if(!db.open()) qFatal("Cannot create UI test fixture");
            QSqlQuery q(db);
            if(!q.exec("CREATE TABLE datas(id INTEGER,type INTEGER,atk INTEGER,def INTEGER,level INTEGER,race INTEGER,attribute INTEGER)")
               || !q.exec("CREATE TABLE texts(id INTEGER,name TEXT,desc TEXT)")) qFatal("Cannot create test schema");
            for(quint32 id : {89631139u, 10045474u, 14558127u, 46986414u, 23434538u, 83764718u, 53129443u}) {
                q.prepare("INSERT INTO datas VALUES(?,17,3000,2500,8,8192,16)");
                q.addBindValue(id);
                if(!q.exec()) qFatal("Cannot insert test card");
                q.prepare("INSERT INTO texts VALUES(?,?,?)");
                q.addBindValue(id);
                q.addBindValue(QStringLiteral("测试卡 %1").arg(id));
                q.addBindValue(id==46986414u
                    ? QStringLiteral("这个卡名的①②的效果1回合各能使用1次。\r\n"
                                     "①：这张卡召唤成功的场合才能发动。从自己卡组把1只怪兽特殊召唤。\r\n"
                                     "②：以场上1张卡为对象才能发动。那张卡破坏。")
                    : QStringLiteral("只用于界面测试的卡片文本。"));
                if(!q.exec()) qFatal("Cannot insert test text");
            }
        }
        QSqlDatabase::removeDatabase("ui-fixture");
        QDir(directory_.path()).mkpath("script");
        QFile script(directory_.filePath("script/c46986414.lua"));
        if(!script.open(QIODevice::WriteOnly)) qFatal("Cannot create effect text fixture");
        script.write("local e=Effect.CreateEffect(c)\ne:SetDescription(aux.Stringid(46986414,0))\n"
                     "e:SetType(EFFECT_TYPE_IGNITION)\ne:SetOperation(s.destroy)\nc:RegisterEffect(e)\n"
                     "local f=Effect.CreateEffect(c)\nf:SetDescription(aux.Stringid(46986414,1))\n"
                     "f:SetType(EFFECT_TYPE_TRIGGER_O)\nf:SetCode(EVENT_SUMMON_SUCCESS)\n"
                     "f:SetCategory(CATEGORY_SPECIAL_SUMMON)\nc:RegisterEffect(f)\n"
                     "function s.destroy(e)\nDuel.Destroy(g,REASON_EFFECT)\nend\n");
        script.close();
        QFile banlist(directory_.filePath("lflist.conf"));
        if(!banlist.open(QIODevice::WriteOnly))qFatal("Cannot create test banlist");
        banlist.write("!Test limits\n10045474 0\n89631139 1\n14558127 2\n");banlist.close();
        QDir(directory_.path()).mkpath("deck");
        QDir(directory_.path()).mkpath("replay/2026");
        for(const auto* name:{"replay/2026/practice.yrp","replay/match.yrp"}) {
            QFile replay(directory_.filePath(name));
            if(!replay.open(QIODevice::WriteOnly))qFatal("Cannot create replay list fixture");
        }
        for(int i=0;i<2;++i){QFile deck(directory_.filePath(QString("deck/test-%1.ydk").arg(i)));if(!deck.open(QIODevice::WriteOnly))qFatal("Cannot create test deck");deck.write(i?"#main\n89631139\n#extra\n!side\n":"#main\n10045474\n14558127\n#extra\n!side\n");}
        // 使用独立测试图片验证实际 Image 加载，不依赖开发机 MyCard 安装。
        QDir(directory_.path()).mkpath("pics");
        QDir(directory_.path()).mkpath("textures");
        QImage artwork(177, 254, QImage::Format_RGB32);
        artwork.fill(QColor("#ad956c"));
        for(quint32 id : {89631139u, 10045474u, 14558127u, 46986414u, 23434538u, 83764718u, 53129443u})
            if(!artwork.save(directory_.filePath(QString("pics/%1.png").arg(id)))) qFatal("Cannot create test artwork");
        artwork.fill(QColor("#493222"));
        if(!artwork.save(directory_.filePath("textures/cover.jpg"))) qFatal("Cannot create test cover");
        if(!controller_.loadData(QUrl::fromLocalFile(directory_.path()))) qFatal("Cannot load test fixture");
    }
    void qmlEngineAvailable(QQmlEngine* engine) {
        engine->addImageProvider("cardtone", new sidera::CardToneProvider);
        engine->rootContext()->setContextProperty("client", &controller_);
        engine->rootContext()->setContextProperty("testDriver", this);
        engine->rootContext()->setContextProperty("captureDirectory", qEnvironmentVariable("YGO_TEST_CAPTURE_DIR"));
    }
    void startLiveFixture() {
        using namespace sidera;
        connect(&controller_.duelSession(),&DuelSession::packetSent,this,[this](quint8 opcode,const QByteArray& payload) {
            if(opcode==0x16) {sentChats_.append(sidera::wire::text(payload));emit sentChatsChanged();}
        });
        if(!server_.listen(QHostAddress::LocalHost,0)) qFatal("Cannot start loopback UI fixture");
        connect(&server_,&QTcpServer::newConnection,this,[this] {
            auto peer=server_.nextPendingConnection();
            fixturePeer_=peer;
            QByteArray messages=wire::packet(0x12,QByteArray(20,'\0'))+wire::packet(0x13,QByteArray(1,'\0'));
            auto own=wire::utf16(QStringLiteral("我方测试玩家"),20);own.append(char(0));
            auto opponent=wire::utf16(QStringLiteral("对方测试玩家"),20);opponent.append(char(1));
            messages+=wire::packet(0x20,own)+wire::packet(0x20,opponent)+wire::packet(0x15,{});
            QByteArray chat;wire::u16(chat,1);chat+=wire::utf16(QStringLiteral("你好，开始吧。"),32);
            messages+=wire::packet(0x19,chat);
            QByteArray start=QByteArray::fromHex("040005");wire::u32(start,7500);wire::u32(start,6200);
            for(int v:{40,15,40,15})wire::u16(start,v);
            messages+=wire::packet(1,start);
            for(int p:{0,1}) {
                QByteArray draw;wire::u8(draw,90);wire::u8(draw,p);wire::u8(draw,5);
                for(int i=0;i<5;++i)wire::u32(draw,p?0:89631139);
                messages+=wire::packet(1,draw);
            }
            const auto move=[](int p,int location,int sequence,quint32 code) {
                QByteArray b(1,char(50));wire::u32(b,code);
                for(int value:{p,0,0,0,p,location,sequence,1})wire::u8(b,value);wire::u32(b,0);
                return wire::packet(1,b);
            };
            messages+=move(0,4,1,89631139)+move(1,4,2,46986414);
            for(int p:{0,1}) for(int i=0;i<6;++i) messages+=move(p,16,i,i%2?14558127:10045474);
            messages+=move(0,32,0,83764718)+move(1,32,0,53129443);
            messages+=wire::packet(1,QByteArray::fromHex("2800"))+wire::packet(1,QByteArray::fromHex("290400"));
            QByteArray selection=QByteArray::fromHex("0f0001010202");
            for(int s=0;s<2;++s) {wire::u32(selection,89631139);for(int value:{0,2,s,0})wire::u8(selection,value);}
            messages+=wire::packet(1,selection);
            peer->write(messages);
        });
        if(!controller_.duelSession().join("127.0.0.1",server_.serverPort(),"fixture","",false)) qFatal("Cannot join UI fixture");
    }
    void showIdleCommand() {
        QByteArray command(1,char(11));command.append(7,'\0');command.append(3,char(1));
        fixturePeer_->write(sidera::wire::packet(1,command));
    }
    void showChainActivity() {
        using namespace sidera;
        QByteArray activation(1,char(70));wire::u32(activation,46986414);
        activation+=QByteArray::fromHex("01040200010402");wire::u32(activation,46986414u*16);wire::u8(activation,1);
        QByteArray choices=QByteArray::fromHex("10000201")+QByteArray(8,'\0');
        for(int location:{2,16}) {
            choices+=QByteArray(2,'\0');wire::u32(choices,location==2?89631139:10045474);
            for(int v:{0,location,0,0})wire::u8(choices,v);wire::u32(choices,0);
        }
        fixturePeer_->write(wire::packet(1,activation)+wire::packet(1,QByteArray::fromHex("4701"))+wire::packet(1,choices));
    }
    void finishChainActivity() {fixturePeer_->write(sidera::wire::packet(1,QByteArray::fromHex("4a")));}
    void showSumSelection() {
        using namespace sidera;
        QByteArray b=QByteArray::fromHex("170000");wire::u32(b,11);b+=QByteArray::fromHex("010201");
        wire::u32(b,89631139);b+=QByteArray::fromHex("000401");wire::u32(b,3);
        wire::u8(b,2);
        for(int i=0;i<2;++i) {wire::u32(b,89631139);for(int v:{0,2,i})wire::u8(b,v);wire::u32(b,4);}
        fixturePeer_->write(wire::packet(1,b));
    }
private:
    QStringList sentChats_;
    QTemporaryDir directory_;
    sidera::ClientController controller_;
    QTcpServer server_;
    QTcpServer avatarServer_;
    QHash<QString,int> avatarRequests_;
    QTcpServer sideServer_;
    QTcpSocket* fixturePeer_=nullptr;
};

QUICK_TEST_MAIN_WITH_SETUP(sidera_client_ui, UiSetup)
#include "ui_test.moc"
