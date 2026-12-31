#pragma once
#include "client_controller.h"
#include "native_mcp.h"
#include "local_practice.h"
#include "player_files.h"
#include <QQmlPropertyMap>
#include <QSettings>
#include <memory>
#include <QCoreApplication>
#include <QJsonDocument>
#include <QJsonArray>
#include <QTimer>
#include <QScopedValueRollback>
#include <qt_windows.h>

namespace sidera {
// Both transports dispatch operations on the GUI thread.
class PracticePipe final : public QObject {
    ClientController& client;
    DuelSession& duel;
    EngineService& engine;
    QTimer timer;
    QByteArray buffer;
    std::unique_ptr<NativeMcp> mcp;
    LocalPractice local;
    McpDeckIndex legacyDecks;
    QString library;
    QQmlPropertyMap* settings=nullptr;
    bool owned=false, submitting=false;
    QUuid roomId;
    bool startPending=false;
    QDeadlineTimer startDeadline;
    bool restrictedSeat() const {
        return duel.tagDuel() || (duel.seatAssigned() && duel.observer());
    }
    void refreshStart() {
        if(!startPending)return;
        if(!duel.inLobby() || !duel.host() || restrictedSeat() || duel.readyPending()
           || !duel.error().isEmpty() || startDeadline.hasExpired())startPending=false;
        for(const auto& player:duel.players())
            if(!player.toMap().value("ready").toBool())startPending=false;
    }
    int generation=0;
    HANDLE input=GetStdHandle(STD_INPUT_HANDLE), output=GetStdHandle(STD_OUTPUT_HANDLE);
    using Map=QVariantMap;
    using List=QVariantList;
    static Map fail(QString why) {return {{"error",why}};}
    static bool pending(const Map& q) {
        return !q.isEmpty() && (q.value("summonPending").toBool() || q.value("mode").toString().isEmpty());
    }
    Map savePractice(const QString& name) {
        if(!engine.canSavePractice() || pending(duel.request()))return fail("REPLAY_UNAVAILABLE");
        const QString suffix=engine.specialPracticeReplay()?"syrp":"yrp";
        auto result=client.saveLocalReplay(0,name);
        if(result.contains("error"))return result;
        auto dir=client.replayDirectory().toLocalFile();
        auto file=QUrl::fromLocalFile(QDir(dir).filePath(result["name"].toString()+"."+suffix));
        // The native standalone server uses a disposable player profile. Persist
        // only the requested recording in the library alongside the selected decks.
        if(!library.isEmpty()){
            QString error;
            file=keepPlayerFile(QDir::cleanPath(library+"/../replay"),file,suffix,error);
            if(file.isEmpty())return fail(error);
        }
        return {{"name",file.fileName()},{"path",file.toLocalFile()},{"size",QFileInfo(file.toLocalFile()).size()}};
    }
    bool networkEnabled() const {
        return mcp && (!settings || settings->value("network").toBool());
    }
    bool network() const {
        return networkEnabled() && !duel.practiceMode() && !duel.replayMode() && !duel.takeoverMode()
            && !duel.arenaDuel() && !static_cast<MyCardService*>(client.mycard())->arenaDuel()
            && (duel.active() || (!roomId.isNull() && roomId==duel.roomId()));
    }
    // 无界面独立实例没有玩家可以点掉结算。只确认本连接控制过、已经完全断开的房间。
    bool disconnectedResult() const {
        return !settings && owned && !duel.active() && !duel.joined() && duel.finalResultPending()
            && !duel.reconnecting() && !duel.reconnectFailed() && duel.seatAssigned() && !restrictedSeat()
            && network() && !QCoreApplication::arguments().contains("--show");
    }
    void addRoom(Map& m) {
        if(roomId!=duel.roomId()){
            roomId=duel.roomId();owned=false;startPending=false;++generation;
        }
        const bool confirmable=disconnectedResult();
        if((!duel.active() && !confirmable) || restrictedSeat())owned=false;
        if(confirmable)m["disconnectedResult"]=true;
        refreshStart();
        const auto info=duel.info();
        QString phase=!duel.active()||duel.duelEnded()?"ended":duel.reconnecting()?"reconnecting":
            duel.siding()?"siding":duel.inLobby()?"lobby":duel.joined()?"waiting":"connecting";
        Map room{{"phase",phase},{"joined",duel.joined()},{"host",duel.host()},
                 {"observer",duel.observer()},{"tag",duel.tagDuel()},{"players",duel.players()},{"ready",duel.ready()},
                 {"readyPending",duel.readyPending()},{"startPending",startPending},
                 {"sideSubmitted",duel.sideSubmitted()},{"status",duel.status()}};
        for(auto key:{"match","gameNumber","ownWins","opponentWins","draws","finished","winner","winReason"})
            if(info.contains(key))room[key]=info.value(key);
        if(duel.siding()&&!restrictedSeat())room["deck"]=duel.submittedDeck();
        Map clock;
        for(auto key:{"timeLimit","timePlayer","ownTime","opponentTime"})clock[key]=info.value(key);
        m["clock"]=clock;
        m["room"]=room;
        m["generation"]=generation;
        m["owned"]=owned;
        m["errorText"]=duel.error();
    }
    Map snapshot() {
        Map m{{"busy",engine.busy()},{"active",duel.active()},{"owned",owned},
              {"generation",generation},{"practice",duel.practiceMode()},{"canUndo",engine.canUndo()},
              {"networkEnabled",networkEnabled()}};
        if(network()){
            addRoom(m);
            if(!duel.active() || !duel.joined() || duel.observer() || duel.tagDuel() ||
               duel.reconnecting() || duel.reconnectFailed() || duel.siding() || duel.duelEnded())return m;
        } else if(duel.takeoverMode() || duel.replayMode() || (duel.active()&&!duel.practiceMode())) {
            m["owned"]=false;
            m["practice"]=false;
            return m;
        } else {
            if(!owned && !duel.practiceMode())return m;
            m["errorText"]=engine.error().isEmpty()?duel.error():engine.error();
            if(!duel.practiceMode())return m;
        }
        auto& state=duel.state();
        Map battle{{"turn",state.turn},{"turnPlayer",state.turnPlayer==state.perspectivePlayer?"self":"opponent"},
                   {"phase",state.phase},{"chainCount",state.chainCount},{"disabledField",state.disabledField}};
        for(int side=0;side<2;++side) {
            int p=state.perspectivePlayer^side;
            Map player{{"lp",state.lp[p]}};
            const QStringList names{"deck","hand","monsters","spells","grave","banished","extra"};
            for(int z=0;z<7;++z) {
                int loc=1<<z, count=state.zoneSize(p,loc);
                List cards;
                if(z && !(side && (z==1 || z==6))) for(int i=0;i<count;++i) {
                    int id=state.instanceAt(p,loc,i);
                    if(!id) continue;
                    auto v=state.card(id);
                    Map item{{"slot",i}};
                    for(auto key:{"faceDown","defensePosition","overlayCount","position"})
                        if(v.contains(key))item[key]=v.value(key);
                    if(!v.value("viewLocked").toBool() && !(side && v.value("faceDown").toBool())) {
                        for(auto key:{"attack","defense","level","rank"})if(v.contains(key))item[key]=v.value(key);
                        auto code=v.value("code").toUInt();
                        if(code) {item["code"]=code;item["name"]=client.cardName(code);item["ref"]=QString::number(id);}
                    }
                    cards.append(item);
                }
                player[names[z]]=Map{{"count",(z==2||z==3)?int(cards.size()):count},{"known",cards}};
            }
            battle[side?"opponent":"self"]=player;
        }
        if(duel.practiceMode() || (duel.inDuel() && state.started))m["battle"]=battle;
        if(duel.practiceMode() && state.winner>=0) {
            m["finished"]=true;
            m["winner"]=duel.info().value("winner");
            m["canSaveReplay"]=owned && engine.canSavePractice();
            return m;
        }
        auto q=duel.request();
        m["canSaveReplay"]=owned && engine.canSavePractice() && !pending(q);
        if(pending(q))m["pending"]=true;
        else if(!engine.busy()&&!q.isEmpty()) {
            List opts;
            for(auto& entry:q.value("options").toList()) {
                auto item=entry.toMap();
                if(item.value("location").toInt()==1) {
                    item.remove("sequence");item.remove("instance");
                }
                auto code=item.value("code").toUInt();
                if(code)item["name"]=client.cardName(code);
                opts.append(item);
            }
            q["options"]=opts;
            m["question"]=q;
        }
        return m;
    }
    Map run(const Map& args) {
        auto cmd=args.value("cmd").toString();
        if(cmd=="read")return snapshot();
        if(cmd=="cards") {
            List result;
            for(auto code:args.value("codes").toList()){
                auto v=client.cardDetails(code.toUInt());
                v["missing"]=v.isEmpty();v["code"]=code;
                result.append(v);
            }
            return {{"cards",result}};
        }
        auto* account=static_cast<MyCardService*>(client.mycard());
        if(engine.busy() || (engine.hosting()&&!network()) || duel.replayMode() || duel.takeoverMode()
            || account->matching() || account->busy())return fail("BUSY");
        QScopedValueRollback<bool> control(submitting,true);
        if(cmd=="create" || cmd=="join"){
            if(!networkEnabled())return fail("NETWORK_DISABLED");
            if(disconnectedResult())duel.confirmResult();
            if(duel.active() || duel.resultPending() || engine.hosting() || account->arenaDuel())return fail("BUSY");
            auto address=args.value("address").toString(),nickname=args.value("nickname").toString();
            auto password=args.value("password").toString();
            int port=args.value("port").toInt();
            bool ok=cmd=="create"?
                duel.createRoom(address,port,nickname,args.value("roomName").toString(),password,
                                {{"mode",args.value("match").toBool()?1:0},
                                 {"lp",args.value("startLP",8000)},{"time",args.value("timeLimit",180)}}):
                duel.join(address,port,nickname,password,false,args.value("version",0x1362).toInt());
            if(!ok)return fail(duel.error().isEmpty()?"JOIN_FAILED":duel.error());
            roomId=duel.roomId();startPending=false;owned=true;++generation;
            return snapshot();
        }
        if(cmd=="start") {
            if(duel.active()||duel.practiceMode())return fail("BUSY");
            auto deck=args.value("deck").toMap();
            bool ok=args.contains("opening")?engine.startCustomPractice(deck,args.value("opening").toList()):engine.startPractice(deck);
            if(!ok)return fail(engine.error());
            roomId={};owned=true;++generation;return snapshot();
        }
        bool online=network();
        if((!duel.practiceMode() && !online) || args.value("generation",-1).toInt()!=generation)
            return fail("SESSION_REPLACED");
        if(cmd=="leave" && disconnectedResult()){
            duel.confirmResult();owned=false;++generation;return snapshot();
        }
        if(online && (!duel.active() || roomId!=duel.roomId() || duel.reconnecting() || duel.reconnectFailed()))
            return fail("ROOM_UNAVAILABLE");
        // Seat changes can arrive between the latest snapshot and a write.
        if(online && (restrictedSeat() || !duel.joined() || !duel.seatAssigned()))return fail("NOT_A_PLAYER");
        if(cmd=="resume" && !owned){owned=true;++generation;return snapshot();}
        if(!owned)return fail("MANUAL");
        if(cmd=="release"){owned=false;++generation;return snapshot();}
        if(pending(duel.request()))return fail("BUSY");
        if(args.value("serial",-1).toInt()!=duel.request().value("serial",-1).toInt())return fail("STALE_DECISION");
        if(cmd=="save_replay")return online?fail("WRONG_MODE"):savePractice(args.value("name").toString());
        if(online) {
            if(cmd=="leave"){
                if(duel.joined() && !duel.inLobby() && !duel.duelEnded())return fail("DUEL_IN_PROGRESS");
                duel.leave();owned=false;++generation;return snapshot();
            }
            refreshStart();
            if(cmd=="ready"){
                bool ready=args.value("ready").toBool();
                if(!duel.inLobby() || duel.readyPending() || startPending || duel.ready()==ready)return fail("NOT_READYABLE");
                if(ready && !duel.submitDeckData(args.value("deck").toMap()))
                    return fail(duel.error().isEmpty()?"INVALID_DECK":duel.error());
                duel.setReady(ready);
                if(!duel.readyPending())return fail("READY_FAILED");
                return snapshot();
            }
            if(cmd=="start_duel"){
                if(!duel.host() || !duel.inLobby() || duel.readyPending() || startPending)return fail("NOT_STARTABLE");
                for(auto p:duel.players())if(!p.toMap().value("ready").toBool())return fail("PLAYERS_NOT_READY");
                startPending=true;startDeadline=QDeadlineTimer(5000);duel.startDuel();return snapshot();
            }
            if(cmd=="side_submit"){
                if(!duel.siding() || duel.sideSubmitted())return fail("NOT_SIDING");
                if(duel.resultPending())duel.confirmResult();
                if(!duel.submitDeckData(args.value("deck").toMap()))
                    return fail(duel.error().isEmpty()?"INVALID_SIDE":duel.error());
                return snapshot();
            }
            if(cmd=="stop" || cmd=="undo" || cmd=="retry_same_deal")return fail("WRONG_MODE");
        }
        if(cmd=="stop"){engine.stopPractice();owned=false;++generation;return snapshot();}
        if(cmd=="undo"||cmd=="retry_same_deal"){
            if(!(cmd=="undo"?engine.undoPractice():engine.retrySameDeal()))return fail("UNAVAILABLE");
            ++generation;return snapshot();
        }
        auto q=duel.request();
        if(q.isEmpty())return fail("STALE_DECISION");
        int serial=q.value("serial").toInt();
        auto values=args.value("values").toList();
        bool ok=false;
        if(cmd=="pick")ok=duel.answer(serial,values);
        if(cmd=="allocate")ok=duel.answerCounters(serial,values);
        if(cmd=="declare")ok=duel.declareCard(serial,args.value("code").toUInt());
        if((cmd=="finish"||cmd=="cancel") && q.value("cancelable").toBool()){
            duel.cancelRequest(serial);ok=duel.request().value("serial",-1).toInt()!=serial;
        }
        return ok?snapshot():fail("INVALID_CHOICE");
    }
    void sendJson(const QJsonObject& obj) {
        auto result=QJsonDocument(obj).toJson(QJsonDocument::Compact)+'\n';
        if(settings){local.enqueue(result);return;}
        DWORD n=0;
        if(!WriteFile(output,result.constData(),DWORD(result.size()),&n,nullptr)||n!=result.size())
            QCoreApplication::quit();
    }
    void readStdio() {
        DWORD n=0;
        if(!PeekNamedPipe(input,nullptr,0,nullptr,&n,nullptr)){
            timer.stop();
            if(network() && duel.active())duel.leave();
            QTimer::singleShot(150,QCoreApplication::instance(),&QCoreApplication::quit);
            return;
        }
        if(!n)return;
        char bytes[16384];
        if(!ReadFile(input,bytes,qMin<DWORD>(n,sizeof(bytes)),&n,nullptr)){QCoreApplication::quit();return;}
        buffer.append(bytes,int(n));
    }
    void newSession() {
        mcp=std::make_unique<NativeMcp>(library,
            [this](const Map& m){return run(m);},[this](const QJsonObject& o){sendJson(o);});
    }
    void detach() {
        local.disconnect();
        mcp.reset();
        buffer.clear();
        owned=false;
        ++generation;
        settings->insert("connected",false);
    }
    void enable(bool on) {
        if(!on) {
            timer.stop();
            detach();
            local.close();
        } else if(local.listen())timer.start(20);
        settings->insert("failed",on&&!local.listening());
        settings->insert("requested",local.listening());
        settings->insert("enabled",local.listening());
    }
    void poll() {
        if(settings) {
            if(!local.accept())return;
            if(!mcp){newSession();settings->insert("connected",true);}
            if(!local.exchange(buffer)){detach();return;}
        } else readStdio();
        if(buffer.size()>1048576) {
            if(settings)detach();else QCoreApplication::quit();
            return;
        }
        if(mcp)mcp->poll();
        int pos;
        for(int n=0;n<8 && (pos=buffer.indexOf('\n'))>=0;++n) {
            auto line=buffer.left(pos);
            buffer.remove(0,pos+1);
            if(mcp)mcp->receive(line);
            else {
                const auto request=QJsonDocument::fromJson(line).object();
                auto cmd=request["cmd"].toString();
                if(cmd=="deck" || cmd=="decks"){
                    auto id=request["deckId"].toString();
                    if(cmd=="deck" && id.isEmpty()){sendJson({{"error","UNKNOWN_DECK"}});continue;}
                    bool ok=legacyDecks.load(client.deckDirectory().toLocalFile(),request["category"].toString(),id,
                        [this](QJsonObject data){
                            if(data.isEmpty())data["error"]="UNKNOWN_DECK";
                            sendJson(data);
                        });
                    if(!ok)sendJson({{"error","BUSY"}});
                } else sendJson(QJsonObject::fromVariantMap(run(request.toVariantMap())));
            }
        }
    }
public:
    explicit PracticePipe(ClientController& c,const QString& deckDir={},QQmlPropertyMap* ui=nullptr,bool once=false)
        :client(c),duel(c.duelSession()),engine(*static_cast<EngineService*>(c.engine())),library(deckDir),settings(ui) {
        connect(&duel,&DuelSession::lobbyEligibilityChanged,this,[this]{
            // Observe even a ready -> unready -> ready cycle between MCP polls.
            if(startPending)refreshStart();
            if(owned && network() && restrictedSeat()){owned=false;++generation;}
        });
        connect(&duel,&DuelSession::playerInput,this,[this]{
            if(!submitting && (duel.practiceMode() || (owned && network()))){owned=false;++generation;}
        });
        connect(&timer,&QTimer::timeout,this,[this]{poll();});
        connect(&engine,&EngineService::openingCodesChanged,this,[this]{
            if(!submitting && engine.openingCodes().isEmpty()){owned=false;++generation;}
        });
        if(settings) {
            settings->insert("available",true);
            settings->insert("requested",false);
            settings->insert("connected",false);
            settings->insert("network",false);
            connect(settings,&QQmlPropertyMap::valueChanged,this,[this](const QString& key,const QVariant& v){
                if(key=="network"){
                    if(!v.toBool() && !duel.practiceMode()){owned=false;++generation;roomId={};}
                    return;
                }
                if(key!="requested")return;
                if(!v.toBool())settings->insert("network",false);
                enable(v.toBool());
                QSettings().setValue("practice/localMcp",local.listening());
            });
            enable(once || QSettings().value("practice/localMcp",false).toBool());
            return;
        }
        if(!library.isEmpty())newSession();
        timer.start(20);
    }
};
}
