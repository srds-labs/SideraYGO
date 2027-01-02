#include "picture_pack_fixture.h"
#include "client_controller.h"
#include "replay_video.h"
#include "card_tone_provider.h"
#include "card_picture_provider.h"
#include "tab_focus_filter.h"
#include <QtQuickTest/quicktest.h>
#include <QQmlEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QSettings>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QTemporaryDir>
#include <QImage>
#include <QInputMethodEvent>
#include <QBuffer>
#include <QCryptographicHash>
#include <QJsonDocument>
#include <QSaveFile>
#include <QDesktopServices>
#include <QDir>
#include <QTcpServer>
#include <QQuickItem>
#include <QQuickItemGrabResult>
#include <QQuickWindow>
#include <QTest>

class UiSetup : public QObject {
    Q_OBJECT
    Q_PROPERTY(QStringList sentChats READ sentChats NOTIFY sentChatsChanged)
signals:
    void sentChatsChanged();
    void externalLinkRequested(const QUrl& url);
public slots:
    bool captureScene(QQuickItem* item,const QString& path) {
        auto frame=item->grabToImage();
        if(!frame)return false;
        QSignalSpy ready(frame.data(),&QQuickItemGrabResult::ready);
        return ready.wait(3000) && frame->saveToFile(path);
    }
    void processVideoFrame() {sidera::video::processFrameEvents();}
    QUrl takeoverReplayFixture() {
        using namespace sidera;
        QByteArray body=wire::utf16(QStringLiteral("先攻玩家"),20)+wire::utf16(QStringLiteral("后攻玩家"),20);
        for(int v:{8000,5,1,5<<16})wire::u32(body,v);
        // 保留可召唤的五张起手，双方剩余牌序不同，牌顶有连续两张同名卡。
        constexpr quint32 rest[][5]={{14558127,53129443,83764718,89631139,89631139},
                                     {10045474,83764718,14558127,46986414,46986414}};
        for(int p=0;p<2;++p) {
            wire::u32(body,40);
            for(int i=0;i<35;++i)wire::u32(body,rest[p][i%5]);
            for(int i=0;i<5;++i)wire::u32(body,54652250);
            wire::u32(body,1);wire::u32(body,23995346);
        }
        QByteArray bytes;for(quint32 v:{0x31707279u,0x1362u,16u,12345u,quint32(body.size()),0u})wire::u32(bytes,v);
        bytes.append(8,'\0');bytes+=body;
        QFile file(directory_.filePath("takeover.yrp"));
        if(!file.open(QIODevice::WriteOnly) || file.write(bytes)!=bytes.size())return {};
        return QUrl::fromLocalFile(file.fileName());
    }
    QUrl fixtureDataRoot() const {return QUrl::fromLocalFile(directory_.path());}
    QObject* offlineCardDisplay(int count) {
        const auto root=directory_.filePath("offline-art");
        sidera::PicturePackFixture fixture;
        for(int i=0;i<count;++i)
            fixture.images[89631139+i]=fixture.image(qRgb(i==0?0x49:(i%2?220:20),i+20,90));
        if(!fixture.installedFixture(root+"/ygopro")) return nullptr;
        QQmlEngine::setObjectOwnership(&offlineDisplay_,QQmlEngine::CppOwnership);
        fixture.configure(*offlineDisplay_.picturePack());
        QSettings settings;
        const auto previous=settings.value("cards/pictures");
        settings.setValue("cards/pictures","ygopro");
        offlineDisplay_.initialize(root,true);
        if(previous.isValid()) settings.setValue("cards/pictures",previous);
        else settings.remove("cards/pictures");
        return &offlineDisplay_;
    }
    void preparePictureSettings() {
        auto* display=controller_.cardDisplay();
        pictureFixture_=std::make_unique<sidera::PicturePackFixture>();
        // 有本地测试卡图时用它们模拟下载内容，CI 缺图时仍能用纯色图验证。
        for(const int code:{31425736,11587414}) {
            const QImage art(practiceDataRoot()+"/pics/"+QString::number(code)+".jpg");
            if(art.isNull()) pictureFixture_->images[code]=pictureFixture_->image(code==31425736?0xff124e68:0xffc06b43);
            else {
                QBuffer buffer(&pictureFixture_->images[code]);
                if(!buffer.open(QIODevice::WriteOnly) || !art.save(&buffer,"WEBP")) qFatal("Cannot create art fixture");
            }
        }
        pictureFixture_->configure(*display->picturePack());
        display->initialize(pictureFixture_->folder.path(),false);
    }
    void holdPictureTransfer(bool hold) {
        pictureFixture_->hold=hold ? "31425736.webp" : "";
    }
    QString practiceDataRoot() const {return qEnvironmentVariable("YGO_ENGINE_TEST_DATA");}
    QString enginePath() {return controller_.duelSession().engineProgram();}
    QString stageEngineUpdate() {
        const QString from(32,'a'),to(32,'b');
        const auto home=directory_.filePath("engine-install");
        const auto current=home+"/versions/"+from,next=home+"/versions/"+to;
        if(!QDir().mkpath(current) || !QDir().mkpath(next))return {};
        auto save=[](const QString& path,const QByteArray& data) {
            QSaveFile file(path);
            return file.open(QIODevice::WriteOnly) && file.write(data)==data.size() && file.commit();
        };
        QJsonObject state{{"build",1},{"publicKey","test"}};
        if(!save(current+"/release.json",QJsonDocument(state).toJson()) || !save(home+"/current.txt",from.toLatin1()))return {};
        auto* service=qobject_cast<sidera::EngineService*>(controller_.engine());
        service->watchEngineUpdates(current);
        const auto target=next+"/SideraEngine.exe";
        QFile source(enginePath());
        if(!source.copy(target) || !source.open(QIODevice::ReadOnly))return {};
        const auto digest=QCryptographicHash::hash(source.readAll(),QCryptographicHash::Sha256).toHex();
        state["build"]=2;
        state["engineUpdate"]=QJsonObject{{"from",from},{"sha256",QString::fromLatin1(digest)}};
        if(!save(next+"/release.json",QJsonDocument(state).toJson()) || !save(home+"/current.txt",to.toLatin1()))return {};
        return target;
    }
    bool queueResourceFixture() {
        auto next=std::make_unique<sidera::LoadedResources>();
        next->root=controller_.dataRoot();
        QString error;
        if(!next->catalog.load(next->root,&error))return false;
        controller_.queueResourceUpdate(std::move(next));
        return true;
    }
    void enablePracticeAnimations() {controller_.duelSession().setPresentationEnabled(true);}
    bool startFastReplayFixture(bool targetMonster = false, int draws = 3, bool withTurns = false, bool effects = false, bool finished = false) {
        using namespace sidera;
        QByteArray draw=QByteArray::fromHex("5a0001");wire::u32(draw,89631139);
        QList<QByteArray> frames;
        for(int i=0;i<draws;++i) {
            if(withTurns)frames.append(QByteArray::fromHex(i%2?"2801":"2800"));
            auto nextDraw=draw;
            if(i>=40)nextDraw[1]=1; // 长录像用双方各自的牌库，避免抽空。
            frames.append(nextDraw);
        }
        if (targetMonster) {
            // 表侧怪兽入场后被无效，连续两次成为对象，中间只刷新攻击力。
            QByteArray move(1,char(50));wire::u32(move,89631139);
            move+=QByteArray::fromHex("000000000004000100000000");
            const auto disabled=QByteArray::fromHex("0600040c0000000000080001000000");
            const auto target=QByteArray::fromHex("530100040000");
            const auto attack=QByteArray::fromHex("0600040c0000000001000034080000");
            frames={move,disabled,target,attack,target};
        }
        if(effects) {
            QByteArray move(1,char(50));wire::u32(move,46986414);
            move+=QByteArray::fromHex("000000000004000100000000");
            const auto link=[](int number,int slot) {
                QByteArray b(1,char(70));wire::u32(b,46986414);
                b+=QByteArray::fromHex("00040000000400");
                wire::u32(b,46986414u*16+slot);wire::u8(b,number);return b;
            };
            frames={move,link(1,0),link(2,1),QByteArray::fromHex("4802"),
                    QByteArray::fromHex("4902"),QByteArray::fromHex("4801"),QByteArray::fromHex("4a")};
        }
        if(finished)frames.append(QByteArray::fromHex("050001"));
        return loadReplayFixture(frames);
    }
    bool startReplayDeckFixture() {
        using namespace sidera;
        const auto stack=[](int player,int size,quint32 top,quint32 second) {
            QByteArray frame(1,char(6));wire::u8(frame,player);wire::u8(frame,1);
            const quint32 cards[]={14558127,46986414,53129443,89631139,83764718};
            for(int i=0;i<size;++i) {
                wire::u32(frame,12);wire::u32(frame,1);
                wire::u32(frame,i==size-1?top:i==size-2?second:cards[i%5]);
            }
            return frame;
        };
        return loadReplayFixture({stack(0,40,89631139,89631139),stack(1,40,53129443,46986414),
            QByteArray::fromHex("5a0001")+wire::integer(89631139),
            QByteArray::fromHex("2000"),stack(0,39,14558127,83764718),
            QByteArray::fromHex("5a0001")+wire::integer(14558127)});
    }
    bool startChatReplayFixture() {
        using namespace sidera;
        return loadReplayFixture({QByteArray::fromHex("2800"),QByteArray::fromHex("290400")},
            {QJsonArray{0,0,4,1,0,40,QStringLiteral("请多指教")},QJsonArray{1,1,41,1,1,400,QStringLiteral("请多指教 &rage")}});
    }
    bool startWatcherReplayFixture() {
        return loadReplayFixture({QByteArray::fromHex("2800"),QByteArray::fromHex("290400")},
            {QJsonArray{0,0,4,1,7,10,QStringLiteral("加油！"),""},
             QJsonArray{1,0,40,1,7,20,QStringLiteral("漂亮！"),QStringLiteral("小星")},
             QJsonArray{1,1,41,1,7,30,QStringLiteral("这波很精彩"),QStringLiteral("小月")}});
    }
    bool startTagReplayFixture() {
        return loadReplayFixture({QByteArray::fromHex("2800"),
            QByteArray::fromHex("2801"),QByteArray::fromHex("a1012800000000000000"),
            QByteArray::fromHex("2800"),QByteArray::fromHex("a1002800000000000000"),
            QByteArray::fromHex("2801"),QByteArray::fromHex("a1012800000000000000")},
            {QJsonArray{0,0,4,1,0,10,"A"},QJsonArray{0,0,4,1,1,20,"B"},
             QJsonArray{0,0,4,1,2,30,"C"},QJsonArray{0,0,4,1,3,40,"D"}},{"A","B","C","D"},16000);
    }
    bool startReplayHandsFixture() {
        using namespace sidera;
        QByteArray own=QByteArray::fromHex("5a0001");wire::u32(own,89631139);
        QByteArray other=QByteArray::fromHex("5a0102");wire::u32(other,46986414);wire::u32(other,53129443);
        QByteArray shuffle=QByteArray::fromHex("210102");wire::u32(shuffle,53129443);wire::u32(shuffle,46986414);
        QByteArray set(1,char(50));wire::u32(set,53129443);
        set+=QByteArray::fromHex("0102000a0108020800000000");
        return loadReplayFixture({own,other,shuffle,set});
    }
    bool startEffectResultFixture() {
        using namespace sidera;
        auto chain=[](int code,int side,int zone,int index) {
            QByteArray frame(1,char(70));wire::u32(frame,code);
            for(int value:{side,zone,0,0,side,zone,0})wire::u8(frame,value);
            wire::u32(frame,0);wire::u8(frame,index);return frame;
        };
        auto hex=[](const char* s){return QByteArray::fromHex(s);};
        QList<QByteArray> frames{hex("2800"),hex("290400"),
            chain(76630812,0,16,1),hex("4701"),chain(40235813,1,4,2),hex("4702"),
            hex("4802"),hex("0204013c000000"),hex("82010100"),hex("4902"),
            hex("4801"),hex("8300020105"),hex("4901"),hex("4a"),
            chain(3129527,0,8,1),hex("4701"),hex("4801"),hex("02090003000000")};
        for(int i=0;i<4;++i) {
            const auto code=wire::integer(i==3?77482666:3129528+i);
            const auto place=hex("0004")+char(i)+char(i==3?1:4);
            frames.append(hex("32")+code+(i==3?hex("00012700"):hex("00000000"))+place+wire::integer(0x40));
            frames.append(hex("3e")+code+place);
            if(i>=2)frames.append(hex("3f"));
        }
        frames<<hex("4901")<<hex("4a");
        return loadReplayFixture(frames);
    }
    bool startReplayJournalFixture() {
        using namespace sidera;
        const auto spell=wire::integer(53129443);
        return loadReplayFixture({QByteArray::fromHex("2801"),QByteArray::fromHex("290100"),
            QByteArray::fromHex("5a0101")+wire::integer(46986414),
            QByteArray::fromHex("32")+spell+QByteArray::fromHex("010126080102010a40000000"),
            QByteArray::fromHex("32")+spell+QByteArray::fromHex("0102010a0108020800000000"),
            QByteArray::fromHex("36")+spell+QByteArray::fromHex("01080208"),
            QByteArray::fromHex("1f010001")+wire::integer(14558127)+QByteArray::fromHex("010100")});
    }
    void dragCard(QQuickItem* from, QQuickItem* to) {
        auto window=from->window();
        const auto start=from->mapToScene(QPointF(from->width()/2,from->height()/2)).toPoint();
        const auto end=to->mapToScene(QPointF(to->width()/2,to->height()/2)).toPoint();
        QTest::mousePress(window,Qt::LeftButton,Qt::NoModifier,start);
        for(int step=1;step<=12;++step)QTest::mouseMove(window,start+(end-start)*step/12,20);
        QTest::mouseRelease(window,Qt::LeftButton,Qt::NoModifier,end,20);
    }
    void isolateRoomSettings() {
        QCoreApplication::setOrganizationName("SRDS.Tests");
        QCoreApplication::setApplicationName("RoomBookmarks");
        QSettings::setDefaultFormat(QSettings::IniFormat);
        QSettings::setPath(QSettings::IniFormat,QSettings::UserScope,directory_.path());
    }
    bool roomParametersProtected(const QString& sample) {
        const auto raw=QSettings().value("network/roomBookmarksV1").toByteArray();
        return !raw.isEmpty() && !raw.contains(sample.toUtf8());
    }
    int listenSideLobby(bool match,bool watch,bool tag) {
        using namespace sidera;
        matchLobby_=match;watchLobby_=watch;tagLobby_=tag;
        if(!sideServer_.isListening()) {
            if(!sideServer_.listen(QHostAddress::LocalHost,0))qFatal("Cannot start side fixture");
            connect(&sideServer_,&QTcpServer::newConnection,this,[this]{
                fixturePeer_=sideServer_.nextPendingConnection();
                QByteArray room(20,'\0');
                room[5]=tagLobby_?2:matchLobby_?1:0;
                fixturePeer_->write(wire::packet(0x12,room)+wire::packet(0x13,QByteArray(1,watchLobby_?7:0)));
            });
        }
        return sideServer_.serverPort();
    }
    bool receivedTagParameter(const QString& sample) {
        return fixturePeer_ && fixturePeer_->state()==QAbstractSocket::ConnectedState
            && fixturePeer_->peek(1024).contains(sidera::wire::utf16(sample,20));
    }
    void startSideLobby(bool match=false,bool watch=false,bool tag=false) {
        const auto port=listenSideLobby(match,watch,tag);
        controller_.duelSession().join("127.0.0.1",port,"fixture","",watch);
        if(watch)controller_.duelSession().markArenaDuel();
    }
    void sideTransition(bool start) {fixturePeer_->write(sidera::wire::packet(start?0x15:7));}
    void showRoomSeats(bool ready=true) {
        using namespace sidera;
        auto own=wire::utf16(QStringLiteral("星海旅人"),20);own.append(char(0));
        auto opponent=wire::utf16(QStringLiteral("月下观星者"),20);opponent.append(char(1));
        auto seats=wire::packet(0x20,own)+wire::packet(0x20,opponent);
        if(ready)seats=wire::packet(0x13,QByteArray(1,0x10))+seats+wire::packet(0x21,QByteArray(1,0x19));
        fixturePeer_->write(seats);
    }
    void showTagSeats() {
        using namespace sidera;
        QByteArray frames;
        const QStringList names={QStringLiteral("星海旅人"),QStringLiteral("北辰"),QStringLiteral("弦月"),QStringLiteral("流萤")};
        for(int i=0;i<4;++i) {
            auto entry=wire::utf16(names[i],20);
            entry.append(char(i));frames+=wire::packet(0x20,entry);
            if(i)frames+=wire::packet(0x21,QByteArray(1,char((i<<4)|9)));
        }
        fixturePeer_->write(frames);
    }
    void roomPacket(int opcode,const QString& hex) {
        fixturePeer_->write(sidera::wire::packet(opcode,QByteArray::fromHex(hex.toLatin1())));
    }
    void warnInactivePlayer() {
        using namespace sidera;
        const auto text=QStringLiteral("[Server]: 我方测试玩家 已经很久没有操作了，若继续挂机，将于10秒后被请出房间");
        QByteArray body;wire::u16(body,11);
        fixturePeer_->write(wire::packet(0x19,body+wire::utf16(text,int(text.size())+1)));
    }
    bool resetRecycledFixture() {
        return QFile::rename(directory_.filePath("recycled.yrp"),directory_.filePath("replay/match.yrp"));
    }
    void prepareMultiClientImport() {
        const auto library=directory_.filePath("Multi/MyCardLibrary");
        for(const auto& name:QStringList{"ygopro/deck/白龙.ydk","ygopro2/deck/星海旅人.ydk",
                "mdpro3/Deck/白龙.ydk","mdpro3/Replay/周末练习.yrp","ygopro2/replay/决赛第三局.yrp"}) {
            QFile file(library+"/"+name);
            QDir().mkpath(QFileInfo(file).path());
            if(!file.open(QIODevice::WriteOnly))qFatal("Cannot create import fixture");
            if(name.endsWith(".ydk"))file.write("#main\n"+QByteArray::number(name.startsWith("mdpro3")?46986414:name.startsWith("ygopro2")?53129443:89631139)+"\n");
            else file.write("yrp2"+name.toUtf8());
        }
        controller_.setManagedUserRoot(directory_.filePath("Multi/user"),{library,{}});
        controller_.legacyImport()->discover();
    }
    void prepareLegacyImport() {
        const auto library=directory_.filePath("MyCardLibrary");
        const auto root=library+"/ygopro";
        QDir().mkpath(root+"/deck");QDir().mkpath(root+"/replay");
        for(const auto& name:QStringList{QStringLiteral("deck/白龙.ydk"),QStringLiteral("deck/星海旅人.ydk"),
                QStringLiteral("replay/决赛第三局.yrp"),QStringLiteral("replay/周末练习.yrp")}) {
            QFile file(root+"/"+name);
            if(!file.open(QIODevice::WriteOnly))qFatal("Cannot create import fixture");
            if(name.startsWith("deck"))file.write(name.contains(QStringLiteral("白龙"))?"#main\n89631139\n":"#main\n53129443\n");
            else file.write("yrp1"+name.toUtf8());
        }
        const auto user=directory_.filePath("import-user");
        controller_.setManagedUserRoot(user);
        controller_.legacyImport()->configure(user,{library,{}});
        controller_.legacyImport()->discover();
    }
    void useMatchReplayLibrary(bool enabled,bool legacy=false,bool mixedRoles=false) {
        using namespace sidera;
        const auto root=directory_.filePath(mixedRoles?"mixed-roles":legacy?"legacy-matches":"matches");
        if(enabled) {
            QDir().mkpath(root+"/replay");
            const auto match=QUuid::createUuid();
            for(int n:{3,2,1}) {
                QByteArray replay="yrp1";
                const auto saved=QDateTime(QDate(2026,12,23),QTime(19,0,31));
                const int started=legacy?int(saved.toSecsSinceEpoch())-1200+300*n:1700000000+n;
                for(int x:{0x1362,16,n,0,started,0,0})wire::u32(replay,x);
                replay+=wire::utf16(n==2?"Vega":"Sirius",20)+wire::utf16(n==2?"Sirius":"Vega",20);
                for(int x:{8000,5,1,0,1,n==2?89631139:53129443,0,0,0})wire::u32(replay,x);
                const QString name=legacy?saved.addSecs(n==3).toString("yyyy-MM-dd HH-mm-ss")+(n==2?" (2)":"")
                    :QString("note-%1").arg(n);
                QFile file(root+"/replay/"+name+".yrp");
                if(!file.open(QIODevice::WriteOnly))qFatal("Cannot create match fixture");
                QJsonObject room{{"winner",n-1},{"winReason",0}};
                if(mixedRoles) {
                    // 同一比赛编号，首局是参赛者，后两局是观战者。
                    room["source"]="mycard-arena";
                    if(n>1)room["spectator"]=true;
                }
                file.write(legacy?replay:attachReplayChat(replay,{},{match,n},room));
            }
        }
        controller_.setManagedUserRoot(enabled?root:QString());
    }
    void useTagReplayLibrary(bool enabled) {
        using namespace sidera;
        const auto root=directory_.filePath("tag-library");
        if(enabled) {
            QDir().mkpath(root+"/replay");
            QByteArray replay="yrp1";
            for(int x:{0x1362,18,1,0,1700000200,0,0})wire::u32(replay,x);
            for(const auto* name:{"Sirius","Vega","Atlas","Luna"})replay+=wire::utf16(name,20);
            for(int x:{8000,5,1,0x50020})wire::u32(replay,x);
            for(int code:{53129443,89631139,23434538,10045474})
                for(int x:{5,code,code,14558127,code,code,0})wire::u32(replay,x);
            QFile file(root+"/replay/tag.yrp");
            if(!file.open(QIODevice::WriteOnly))qFatal("Cannot create tag fixture");
            file.write(attachReplayChat(replay,{},{},{{"source","ordinary"},{"winner",1},{"winReason",0}}));
        }
        controller_.setManagedUserRoot(enabled?root:QString());
    }
    bool usePlayableReplayLibrary(bool enabled) {
        const auto root=directory_.filePath("playable");
        if(enabled && (!QDir().mkpath(root+"/replay") ||
                       !QFile::copy(takeoverReplayFixture().toLocalFile(),root+"/replay/takeover.yrp")))return false;
        controller_.setManagedUserRoot(enabled?root:QString());
        return true;
    }
    void useTemporaryReplayLibrary(bool enabled) {
        controller_.setManagedUserRoot(enabled?directory_.filePath("saved-games"):QString());
    }
    // 临时玩家目录：带一份夹具卡组库的可写副本（模拟真实玩家的本地卡组目录，绝不写进夹具源目录）。
    bool useTemporaryDeckLibrary(bool enabled) {
        if(!enabled) { controller_.setManagedUserRoot(QString()); return true; }
        const QString root=directory_.filePath("saved-decks");
        const QString deckDir=root+"/deck";
        if(!QDir(deckDir).exists()) {
            if(!QDir().mkpath(deckDir)) return false;
            for(const QString& name:{"test-0.ydk","test-1.ydk"}) {
                if(!QFile::copy(QDir(directory_.filePath("deck")).filePath(name),QDir(deckDir).filePath(name))) return false;
            }
        }
        controller_.setManagedUserRoot(root);
        return true;
    }
    void receiveUnsavedReplay() {
        QByteArray replay("yrp1");
        replay.append(28,'\0');
        fixturePeer_->write(sidera::wire::packet(0x17,replay));
    }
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
                        const int attempt=++avatarRequests_[name];
                        const QByteArray body=user=="missing"?R"({"pt":1000,"arena_rank":0})"
                            :user=="noPoints"?R"({"arena_rank":0})"
                            :user=="emptyPoints"?R"({"pt":null,"arena_rank":0})"
                            :user=="initialZero"?R"({"pt":0,"arena_rank":0})"
                            :user=="unrankedScore"?R"({"pt":1125,"arena_rank":0})"
                            :user=="settling" && attempt<=2?R"({"pt":1100,"arena_rank":710,"athletic_win":5,"athletic_lose":3,"athletic_draw":1})"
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
    void disconnectFixture() {fixturePeer_->disconnectFromHost();}
    QStringList sentChats() const { return sentChats_; }
    void composeText(QQuickItem* input,const QString& preedit,const QString& commit) {
        QInputMethodEvent event(preedit,{});
        if(!commit.isEmpty())event.setCommitString(commit);
        QCoreApplication::sendEvent(input,&event);
    }
    void pressReturn(QQuickItem* input) {
        // Main 是独立窗口，键盘事件应发给输入框所在窗口。
        QTest::keyClick(input->window(), Qt::Key_Return);
    }
    void holdTab(QQuickItem* item, bool held) {
        if (held) QTest::keyPress(item->window(), Qt::Key_Tab);
        else QTest::keyRelease(item->window(), Qt::Key_Tab);
    }
    void pressF11(QQuickItem* item) {
        QTest::keyClick(item->window(), Qt::Key_F11);
    }
    void pressEscape(QQuickItem* item) {
        QTest::keyClick(item->window(), Qt::Key_Escape);
    }
    void applicationAvailable() {
        new sidera::TabFocusFilter(qApp);
        QQuickStyle::setStyle("Basic");
        // 在测试进程内核对实际发出的链接，避免打开浏览器或下载安装包。
        QDesktopServices::setUrlHandler("https", this, "externalLinkRequested");
        // 两套 Qt Quick 用例共用可执行文件。按 -input 所在目录选择卡库，单文件复跑也使用同一份数据。
        const auto args=QCoreApplication::arguments();
        const int input=args.indexOf("-input");
        const bool practice=input>=0 && QFileInfo(args.value(input+1)).absoluteFilePath().split('/').contains("practice-qml");
        {
            auto db = QSqlDatabase::addDatabase("QSQLITE", "ui-fixture");
            db.setDatabaseName(directory_.filePath("cards.cdb"));
            if(!db.open()) qFatal("Cannot create UI test fixture");
            QSqlQuery q(db);
            if(!q.exec("CREATE TABLE datas(id INTEGER,type INTEGER,atk INTEGER,def INTEGER,level INTEGER,race INTEGER,attribute INTEGER,alias INTEGER DEFAULT 0,setcode INTEGER DEFAULT 0,ot INTEGER DEFAULT 3,category INTEGER DEFAULT 0)")
               || !q.exec("CREATE TABLE texts(id INTEGER,name TEXT,desc TEXT)")) qFatal("Cannot create test schema");
            struct TestCard {
                quint32 id;
                int type=0x11, atk=3000, def=2500, level=8, race=8192, attribute=16;
            };
            // 主界面检索保留同级同攻守的样卡，验证同条件下的卡号顺序。
            const QList<TestCard> searchCards{
                {89631139}, {10045474}, {14558127}, {46986414}, {23434538}, {83764718},
                {53129443}, {44508094,0x2021}, {23995346,0x41}, {42141493,0x21,100,600,4,512,8}
            };
            // 无外部卡库时，换备按卡种、等级和攻守排序，效果抽卡还需识别从额外特召的怪兽。
            const QList<TestCard> practiceCards{
                {89631139, 0x11,      3000, 2500,  8, 8192, 16},
                {10045474, 0x4,          0,    0,  0,    0,  0},
                {14558127, 0x1021,       0, 1800,  3,   16,  4},
                {46986414, 0x11,      2500, 2100,  7,    2, 32},
                {23434538, 0x21,       500,  200,  2, 2048,  1},
                {83764718, 0x2,          0,    0,  0,    0,  0},
                {53129443, 0x2,          0,    0,  0,    0,  0},
                {44508094, 0x2021,    2500, 2000,  8, 8192,  8},
                {23995346, 0x41,      4500, 3800, 12, 8192, 16},
                {42141493, 0x21,       100,  600,  4,  512,  8},
                {29301450, 0x4000021, 1600,   40,  2,    1, 32}
            };
            for(const auto& card : practice ? practiceCards : searchCards) {
                const auto id=card.id;
                q.prepare("INSERT INTO datas(id,type,atk,def,level,race,attribute,setcode) VALUES(?,?,?,?,?,?,?,?)");
                q.addBindValue(id);
                for(int value : {card.type,card.atk,card.def,card.level,card.race,card.attribute})
                    q.addBindValue(value);
                q.addBindValue(id == 53129443u ? 0x20001 : id == 23434538u ? 0x30002 : 0);
                if(!q.exec()) qFatal("Cannot insert test card");
                q.prepare("INSERT INTO texts VALUES(?,?,?)");
                q.addBindValue(id);
                q.addBindValue(QStringLiteral("测试卡 %1").arg(id));
                q.addBindValue(id==46986414u
                    ? QStringLiteral("这个卡名的①②的效果1回合各能使用1次。\r\n"
                                     "①：这张卡召唤成功的场合才能发动。从自己卡组把1只怪兽特殊召唤。\r\n"
                                     "②：以场上1张卡为对象才能发动。那张卡破坏。")
                    : id == 53129443u ? QStringLiteral("①：从卡组把1张「神艺」卡加入手卡。\r\n②：以「无垢者」怪兽为对象。\r\n③：把「测试卡 23434538」加入手卡。")
                    : id == 23434538u ? QStringLiteral("①：特殊召唤「测试卡 89631139」。")
                    : QStringLiteral("只用于界面测试的卡片文本。"));
                if(!q.exec()) qFatal("Cannot insert test text");
            }
        }
        QSqlDatabase::removeDatabase("ui-fixture");
        QFile strings(directory_.filePath("strings.conf"));
        if(!strings.open(QIODevice::WriteOnly))qFatal("Cannot write timing strings");
        strings.write(QStringLiteral("!system 1606 怪兽特殊召唤成功\n!system 1002 怪兽区\n"
                                     "!setname 0x1 无垢大艺术\n!setname 0x2 神艺\n!setname 0x3 无垢者\n"
                                     "!system 503 请选择要除外的卡\n!system 506 请选择要加入手卡的卡\n!system 509 请选择要特殊召唤的卡\n"
                                     "!system 221 是否在[%ls]发动[%ls]的诱发效果？\n"
                                     "!system 223 稍后将询问其他可以发动的效果。\n").toUtf8());
        if(practice)strings.write(QStringLiteral("!system 1010 地\n!system 1011 水\n!system 1012 炎\n!system 1013 风\n"
                                                "!system 1014 光\n!system 1015 暗\n!system 1016 神\n").toUtf8());
        strings.close();
        QDir(directory_.path()).mkpath("script");
        // 联机抽卡来源由后台引擎重放。使用仓库固定的核心脚本和本场景的卡片脚本。
        const QDir scripts(QStringLiteral(QUICK_TEST_SOURCE_DIR "/../../../script"));
        if(practice)for(const auto* name : {"constant.lua","utility.lua","procedure.lua","c23434538.lua","c42141493.lua","c29301450.lua"}) {
            if(!QFile::copy(scripts.filePath(name),directory_.filePath(QStringLiteral("script/")+name)))
                qFatal("Cannot prepare UI test script %s",name);
        }
        QFile script(directory_.filePath("script/c46986414.lua"));
        if(!script.open(QIODevice::WriteOnly)) qFatal("Cannot create effect text fixture");
        script.write("local e=Effect.CreateEffect(c)\ne:SetDescription(aux.Stringid(46986414,0))\n"
                     "e:SetType(EFFECT_TYPE_IGNITION)\ne:SetCountLimit(1)\ne:SetOperation(s.destroy)\nc:RegisterEffect(e)\n"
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
        // 只在临时目录模拟系统回收，避免向玩家回收站写入测试文件。
        static_cast<sidera::DeckDocument*>(controller_.deckEditor())->setRecycler([this](const QString& path){
            return QFile::rename(path,directory_.filePath("recycled-"+QFileInfo(path).fileName()));
        });
        static_cast<sidera::ReplayIndex*>(controller_.replayIndex())->setRecycler([this](const QString& path){
            return QFile::rename(path,directory_.filePath("recycled.yrp"));
        });
        QFile names(directory_.filePath("mycard-deck-rules.json"));
        if(!names.open(QIODevice::WriteOnly))qFatal("Cannot create deck naming fixture");
        names.write(R"({"version":1,"rules":[
            {"label":"无垢大艺术","cards":[53129443]},
            {"label":"后缀","cards":[14558127]},
            {"label":"白龙","cards":[89631139]},
            {"label":"额外专用","cards":[46986414]}
        ],"hidden_home_art":["后缀"]})");
        names.close();
        for(const auto* name:{"replay/2026/practice.yrp","replay/match.yrp"}) {
            QFile replay(directory_.filePath(name));
            if(!replay.open(QIODevice::WriteOnly))qFatal("Cannot create replay list fixture");
            if(replay.fileName().endsWith("match.yrp")) {
                using namespace sidera;
                QByteArray body=wire::utf16(QStringLiteral("辰星"),20)+wire::utf16("Sirius",20);
                for(int n:{8000,5,1,5<<16,6,53129443,53129443,53129443,53129443,14558127,89631139,
                           1,46986414,5,23434538,23434538,23434538,23434538,83764718,0})wire::u32(body,n);
                QByteArray header="yrp1";
                for(int n:{0x1362,16,0,int(body.size()),1700000000,0,0})wire::u32(header,n);
                replay.write(header+body);
            }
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
        if(!artwork.save(directory_.filePath("textures/hd.webp"))) qFatal("Cannot create test WebP");
        // 验证本地图的中文路径、居中裁切和透明像素铺底，源文件只存在于测试临时目录。
        QImage sleeve(600, 254, QImage::Format_ARGB32);
        sleeve.fill(Qt::red);
        for (int y = 0; y < sleeve.height(); ++y)
            for (int x = 210; x < 390; ++x)
                sleeve.setPixelColor(x, y, x < 300 ? Qt::green : Qt::transparent);
        if (!sleeve.save(directory_.filePath(QStringLiteral("卡背 #1.png")))) qFatal("Cannot create sleeve fixture");
        QCoreApplication::setOrganizationName("SRDS.Tests");
        QCoreApplication::setApplicationName("CardDisplayUi");
        QSettings::setDefaultFormat(QSettings::IniFormat);
        QSettings::setPath(QSettings::IniFormat,QSettings::UserScope,directory_.path());
        if(qEnvironmentVariableIsSet("SIDERA_TEST_LIVE_CARD_DISPLAY")) {
            controller_.cardDisplay()->initialize(directory_.filePath("display"),false);
        }
        if(!controller_.loadData(QUrl::fromLocalFile(directory_.path()))) qFatal("Cannot load test fixture");
    }
    void qmlEngineAvailable(QQmlEngine* engine) {
        engine->addImageProvider("cardtone", new sidera::CardToneProvider);
        engine->addImageProvider("cardpicture", new sidera::CardPictureProvider);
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
            if(controller_.duelSession().reconnecting()) {
                peer->write(wire::packet(2,QByteArray(8,0)));
                return;
            }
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
        connect(&controller_.duelSession(),&DuelSession::changed,this,[this]{
            auto& session=controller_.duelSession();
            if(!session.inLobby() || session.observer() || !session.deck().zones[0].isEmpty())return;
            DeckList deck;deck.zones[0]={89631139};
            if(!session.submitDeckData(deck.data()))qFatal("Cannot submit fixture deck");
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
    bool loadReplayFixture(QList<QByteArray> frames,QJsonArray chat={},QJsonArray players={"first","second"},int lp=8000) {
        using namespace sidera;
        auto& session=controller_.duelSession();session.leave();session.setPresentationEnabled(true);session.setReplaySpeed(4);
        QByteArray start=QByteArray::fromHex("040005");wire::u32(start,lp);wire::u32(start,lp);
        for(int p=0;p<2;++p){wire::u16(start,40);wire::u16(start,15);}
        frames.prepend(start);
        const auto metadata=QJsonDocument(QJsonObject{{"players",players},{"chat",chat}}).toJson();
        QByteArray cache="YGEC1\n";wire::u32(cache,metadata.size());cache+=metadata;
        for(const auto& frame:frames){wire::u32(cache,frame.size());cache+=frame;}
        return session.loadReplay(cache);
    }
    QStringList sentChats_;
    QTemporaryDir directory_;
    std::unique_ptr<sidera::PicturePackFixture> pictureFixture_;
    sidera::CardDisplay offlineDisplay_;
    sidera::ClientController controller_;
    QTcpServer server_;
    QTcpServer avatarServer_;
    QHash<QString,int> avatarRequests_;
    QTcpServer sideServer_;
    bool matchLobby_=false,watchLobby_=false,tagLobby_=false;
    QTcpSocket* fixturePeer_=nullptr;
};

QUICK_TEST_MAIN_WITH_SETUP(sidera_client_ui, UiSetup)
#include "ui_test.moc"
