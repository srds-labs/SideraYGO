#pragma once
#include <QCryptographicHash>
#include <QDeadlineTimer>
#include <QDirIterator>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QUuid>
#include <functional>

namespace sidera {
// JSON-RPC and tool state live on the same thread as the duel session.
class NativeMcp {
    using Obj=QJsonObject;
    using Arr=QJsonArray;
    using Val=QJsonValue;
    using Str=QString;
    using Invoke=std::function<QVariantMap(const QVariantMap&)>;
    using Send=std::function<void(const Obj&)>;
    Invoke invoke;
    Send send;
    Str directory,session;
    Obj previous;
    int seq=0;
    bool initialized=false;
    struct Entry { QByteArray digest; Obj reply; };
    QHash<Str,Entry> commands;
    struct Pending { Val id; Str session; qint64 after; QDeadlineTimer deadline; };
    QList<Pending> waiting;
    static Arr definitions() {
        static const Arr schema=QJsonDocument::fromJson(
#include "mcp_tools.inc"
        ).array();
        return schema;
    }
    static void require(bool ok,Str msg="INVALID_ARGUMENTS") { if(!ok)throw msg; }
    static Obj subset(const Obj& src,std::initializer_list<const char*> keys) {
        Obj out;
        for(auto k:keys)if(src.contains(k))out[k]=src[k];
        return out;
    }
    static QByteArray hash(const QByteArray& bytes) {
        return QCryptographicHash::hash(bytes,QCryptographicHash::Sha256);
    }
    Obj engine(Obj args) {
        auto result=Obj::fromVariantMap(invoke(args.toVariantMap()));
        if(result.contains("error"))throw result["error"].toString();
        return result;
    }
    Obj decks(const Str& prefix,const Str& wanted={}) const {
        Arr list;
        QDir root(directory);
        QDirIterator it(directory,{"*.ydk"},QDir::Files|QDir::NoSymLinks,QDirIterator::Subdirectories);
        while(it.hasNext()) {
            auto f=it.nextFileInfo();
            Str name=root.relativeFilePath(f.filePath());
            if(!name.startsWith(prefix)||f.size()>65536 ||
               !f.canonicalFilePath().startsWith(root.canonicalPath()+"/",Qt::CaseInsensitive))continue;
            QFile file(f.filePath());
            if(!file.open(QIODevice::ReadOnly))continue;
            auto bytes=file.read(65537);
            if(bytes.size()>65536)continue;
            Str id=Str::fromLatin1(hash(name.toUtf8()+'\0'+bytes).toHex().left(24));
            if(!wanted.isEmpty() && id!=wanted)continue;
            Arr zones[3];
            int z=-1;
            for(auto line:Str::fromUtf8(bytes).split('\n')) {
                line=line.trimmed();
                if(line=="#main")z=0;
                else if(line=="#extra")z=1;
                else if(line=="!side")z=2;
                else if(z>=0) {
                    bool ok=false;
                    auto n=line.toUInt(&ok);
                    if(ok && n)zones[z].append(qint64(n));
                }
            }
            Obj deck{{"main",zones[0]},{"extra",zones[1]},{"side",zones[2]}};
            if(!wanted.isEmpty())return deck;
            Obj counts;
            for(auto k:deck.keys())counts[k]=int(deck[k].toArray().size());
            list.append(Obj{{"name",name},{"deckId",id},{"counts",counts}});
        }
        require(wanted.isEmpty(),"UNKNOWN_DECK");
        return {{"decks",list}};
    }
    Obj question(const Obj& q) const {
        static const QHash<Str,Str> kinds{{"single","one"},{"rps","one"},{"turnOrder","one"},
            {"position","one"},{"cards","many"},{"places","zones"},{"sort","order"},{"sum","sum"},
            {"mask","mask"},{"tribute","tribute"},{"counters","counters"},{"declareCard","declare"}};
        Str kind=q["message"].toInt()==26?"toggle":kinds.value(q["mode"].toString());
        if(kind.isEmpty())return {};
        Arr allowed{kind=="counters"?"allocate":kind=="declare"?"declare":"pick"};
        if(q["cancelable"].toBool())allowed.append(q["finishable"].toBool()?"finish":"cancel");
        Obj out=subset(q,{"title","message","min","max","counterRequired","counterType","materialHint",
            "sumTarget","sumMode","tributeMin","tributeMax","eventContext","actingPlayer"});
        out["id"]=session+"."+Str::number(seq)+"."+Str::number(q["serial"].toInteger());
        out["kind"]=kind;
        out["allowed"]=allowed;
        Arr choices;
        for(auto value:q["options"].toArray()) {
            Obj v=value.toObject();
            Obj opt=subset(v,{"code","name","label","action","description","descriptionId","phase",
                "position","location","available","alreadySelected","sumValue","releaseParam","sub"});
            int phase=v["phase"].toInt();
            opt["op"]=v["op"].toString(phase==8?"battle_phase":phase==256?"main2":phase==512?"end_phase":kind);
            if(v.contains("relativePlayer"))opt["controller"]=v["relativePlayer"].toInt()?"opponent":"self";
            if(v.contains("sequence"))opt["slot"]=v["sequence"];
            if(v["instance"].toInteger())opt["ref"]=Str::number(v["instance"].toInteger());
            opt["id"]=Str::number(choices.size());
            choices.append(opt);
        }
        out["choices"]=choices;
        if(q.contains("requiredCards")) {
            Arr cards;
            for(auto v:q["requiredCards"].toArray())cards.append(subset(v.toObject(),{"code","label","sumValue"}));
            out["requiredCards"]=cards;
        }
        return out;
    }
    Obj update(const Obj& raw,bool reset=false) {
        if(reset){session=QUuid::createUuid().toString(QUuid::Id128);seq=0;previous={};}
        auto stable=raw;
        stable.remove("clock"); // A ticking clock must not invalidate a pending choice.
        if(previous!=stable){++seq;previous=stable;}
        Str status=raw["busy"].toBool()||raw["practice"].toBool()?"resolving":"ended";
        if(raw.contains("room"))status=raw["room"].toObject()["phase"].toString();
        Obj q;
        if(!raw["owned"].toBool() && raw["active"].toBool())status="manual";
        else if(raw["pending"].toBool())status="resolving";
        else if(raw.contains("question")) {
            q=question(raw["question"].toObject());
            status=q.isEmpty()?"manual":"decision";
        }
        Obj out{{"sessionId",session},{"seq",seq},{"status",status},{"canUndo",raw["canUndo"]},
                {"question",q.isEmpty()?Val(Val::Null):Val(q)},{"battle",raw.value("battle").isUndefined()?Val(Val::Null):raw["battle"]},
                {"error",raw["errorText"].toString()}};
        out["canSaveReplay"]=raw["canSaveReplay"].toBool();
        if(raw.contains("room")){
            out["room"]=raw["room"];
            out["clock"]=raw["clock"];
            out["control"]=raw["owned"];
        }
        return out;
    }
    static bool code(Val v) {return v.toInteger()>0 && v.toInteger()<=4294967295LL;}
    static void codes(Val v,int limit) {
        auto a=v.toArray();
        require(!a.isEmpty() && a.size()<=limit,"BAD_COUNT");
        for(auto n:a)require(code(n));
    }
    static void answer(Obj& request,const Obj& q,const Obj& a) {
        auto op=a["type"].toString();
        require(q["allowed"].toArray().contains(op),"INVALID_CHOICE");
        request["cmd"]=op;
        if(op=="declare"){require(code(a["code"]));request["code"]=a["code"];return;}
        if(op!="allocate" && op!="pick")return;
        bool allocate=op=="allocate";
        Arr values,items=a[allocate?"amounts":"ids"].toArray();
        int size=int(q["choices"].toArray().size());
        require(!items.isEmpty() && items.size()<=255,"INVALID_CHOICE");
        if(allocate)for(int j=0;j<size;++j)values.append(0);
        QSet<int> seen;
        for(auto item:items) {
            Str key=allocate?item.toObject()["id"].toString():item.toString();
            int i=key.toInt();
            require(i>=0 && i<size && Str::number(i)==key && !seen.contains(i),"INVALID_CHOICE");
            seen.insert(i);
            if(allocate) {
                int n=item.toObject()["count"].toInt(-1);
                require(n>=0 && n<=65535,"INVALID_CHOICE");
                values[i]=n;
            } else values.append(i);
        }
        request["values"]=values;
    }
    Obj byId(const Obj& args) const {
        auto id=args["deckId"].toString();
        require(!id.isEmpty(),"UNKNOWN_DECK");
        return decks({},id);
    }
    Obj state(Str sid) {
        require(!session.isEmpty() && sid==session,"SESSION_REPLACED");
        return update(engine({{"cmd","read"}}));
    }
    Obj mutate(Str name,const Obj& a) {
        if(name=="sidera_join" || name=="sidera_create") {
            Obj req=subset(a,{"address","port","nickname","password","version","roomName","match","startLP","timeLimit"});
            req["cmd"]=name.mid(7);
            return update(engine(req),true);
        }
        if(name=="sidera_start") {
            Obj req{{"cmd","start"},{"deck",byId(a)}};
            if(a.contains("opening") && !a["opening"].isNull()){
                codes(a["opening"],20);
                req["opening"]=a["opening"];
            }
            return update(engine(req),true);
        }
        auto s=state(a["sessionId"].toString());
        bool online=previous.contains("room");
        if(name!="sidera_act")require(online==(name!="sidera_practice" && name!="sidera_save_replay"),"WRONG_MODE");
        bool resume=(name=="sidera_practice" || name=="sidera_control") && a["op"]=="resume";
        require(previous["owned"].toBool()!=resume && a["expectedSeq"].toInt(-1)==seq,"STALE_DECISION");
        Obj req{{"generation",previous.value("generation")},{"serial",previous.value("question").toObject().value("serial").toInt(-1)}};
        if(name=="sidera_save_replay"){
            require(s["canSaveReplay"].toBool(),"REPLAY_UNAVAILABLE");
            req["cmd"]="save_replay";
            req["name"]=a["name"].toString();
            return engine(req);
        }
        if(name=="sidera_act") {
            auto q=s["question"].toObject();
            require(!q.isEmpty() && a["questionId"]==q["id"],"STALE_DECISION");
            answer(req,q,a["answer"].toObject());
            update(engine(req));
            return {{"commandId",a["commandId"]},{"accepted",true},{"sessionId",session},{"seq",seq}};
        }
        if(online && name!="sidera_control") {
            req["cmd"]=name.mid(7);
            if(name=="sidera_ready")req["ready"]=a["ready"].toBool(true);
            if(name=="sidera_side_submit" || req.value("ready").toBool())req["deck"]=byId(a);
            return update(engine(req));
        }
        auto op=a["op"].toString();
        if(online)require(op=="resume" || op=="release");
        require(op=="undo" || op=="retry_same_deal" || op=="stop" || op=="release" || op=="resume");
        req["cmd"]=op;
        return update(engine(req),op=="undo" || op=="retry_same_deal");
    }
    Obj call(Str name,const Obj& a) {
        if(name=="sidera_status" || name=="sidera_room"){
            auto r=engine({{"cmd","read"}});
            auto s=update(r,session.isEmpty() && (r["practice"].toBool() || r.contains("room")));
            if(name=="sidera_room"){
                require(r.contains("room"),"NO_ROOM");
                return subset(s,{"room","clock","control","sessionId","seq","status","error"});
            }
            return {{"version","0.4"},{"mode",r.contains("room")?"network":"practice"},
                    {"networkEnabled",r["networkEnabled"]},{"active",r["active"]},{"busy",r["busy"]},
                    {"practice",r["practice"]},{"control",r["owned"]},{"sessionId",session},{"seq",seq}};
        }
        if(name=="sidera_decks")return decks(a["category"].toString());
        if(name=="sidera_deck")return byId(a);
        if(name=="sidera_cards") {
            codes(a["codes"],32);
            return engine({{"cmd","cards"},{"codes",a["codes"]}});
        }
        if(name=="sidera_state")return state(a["sessionId"].toString());
        auto key=a["commandId"].toString();
        require(!key.isEmpty() && key.size()<=128,"INVALID_COMMAND_ID");
        auto digest=hash(name.toUtf8()+QJsonDocument(a).toJson(QJsonDocument::Compact));
        auto it=commands.constFind(key);
        if(it!=commands.cend()){
            require(it->digest==digest,"ID_CONFLICT");
            return it->reply;
        }
        require(commands.size()<10000,"CACHE_FULL");
        auto reply=mutate(name,a);
        commands.insert(key,Entry{digest,reply});
        return reply;
    }
    void result(Val id,Obj data) {
        send({{"jsonrpc","2.0"},{"id",id},{"result",data}});
    }
    void error(Val id,int code,Str msg) {
        send({{"jsonrpc","2.0"},{"id",id},{"error",Obj{{"code",code},{"message",msg}}}});
    }
    void tool(Val id,Obj data,Str failure={}) {
        const auto text=failure.isEmpty()?Str::fromUtf8(QJsonDocument(data).toJson(QJsonDocument::Compact)):failure;
        Obj reply{{"content",Arr{Obj{{"type","text"},{"text",text}}}},{"isError",!failure.isEmpty()}};
        if(failure.isEmpty())reply["structuredContent"]=data;
        result(id,reply);
    }
public:
    NativeMcp(Str dir,Invoke run,Send output):invoke(run),send(output),directory(dir){}
    void poll() {
        for(int i=int(waiting.size())-1;i>=0;--i) {
            auto p=waiting[i];
            try {
                auto s=state(p.session);
                if(seq<=p.after && s["status"]!="ended" && s["status"]!="manual") {
                    if(!p.deadline.hasExpired())continue;
                    s["timedOut"]=true;
                }
                tool(p.id,s);
            } catch(const Str& e) {tool(p.id,{},e);}
            waiting.removeAt(i);
        }
    }
    void receive(const QByteArray& line) {
        auto doc=QJsonDocument::fromJson(line);
        const auto request=doc.object();
        const Val rid=request.value("id");
        auto method=request["method"].toString();
        auto p=request["params"].toObject();
        if(doc.isNull())return error(Val::Null,-32700,"Parse error");
        if(request["jsonrpc"]!="2.0" || method.isEmpty())return error(Val::Null,-32600,"Invalid Request");
        if(rid.isUndefined()) {
            if(method=="notifications/cancelled")
                waiting.removeIf([&](const Pending& w){return w.id==p["requestId"];});
            return;
        }
        if(method=="ping")return result(rid,{});
        if(method=="initialize") {
            auto v=p["protocolVersion"].toString();
            const QStringList versions{"2024-11-05","2025-03-26","2025-06-18","2025-11-25"};
            if(!versions.contains(v))v=versions.last();
            initialized=true;
            return result(rid,{{"protocolVersion",v},{"capabilities",Obj{{"tools",Obj{}}}},
                    {"serverInfo",Obj{{"name","sidera"},{"version","0.4.0"}}}});
        }
        if(!initialized)return error(rid,-32002,"Not initialized");
        if(method=="tools/list")return result(rid,{{"tools",definitions()}});
        if(method!="tools/call")return error(rid,-32601,"Method not found");
        if(!p["name"].isString() || (p.contains("arguments") && !p["arguments"].isObject()))
            return error(rid,-32602,"Invalid params");
        auto name=p["name"].toString();
        Obj args=p["arguments"].toObject();
        try {
            Obj schema;
            for(auto item:definitions()) {
                auto def=item.toObject();
                if(def["name"]==name){schema=def["inputSchema"].toObject();break;}
            }
            if(schema.isEmpty())return error(rid,-32602,"Unknown tool");
            for(auto key:schema["required"].toArray())require(args.contains(key.toString()));
            auto properties=schema["properties"].toObject();
            for(auto key:args.keys()){
                require(properties.contains(key));
                auto type=properties[key].toObject()["type"].toString();
                auto v=args.value(key);
                if(type=="string")require(v.isString());
                if(type=="integer")require(v.isDouble() && v.toDouble()==double(v.toInteger()));
                if(type=="boolean")require(v.isBool());
                if(key=="port" || key=="version")require(v.toInt()>0 && v.toInt()<=65535);
                if(key=="startLP")require(v.toInt()>0 && v.toInt()<=999999);
                if(key=="timeLimit")require(v.toInt(-1)>=0 && v.toInt()<=65535);
            }
            if(name=="sidera_wait") {
                require(waiting.size()<32,"BUSY");
                qint64 after=args["afterSeq"].toInteger(-1);
                require(after>=0);
                int ms=qBound(0,args["timeoutMs"].toInt(15000),30000);
                waiting.append(Pending{rid,args["sessionId"].toString(),after,QDeadlineTimer(ms)});
                poll();
            } else tool(rid,call(name,args));
        } catch(const Str& e){tool(rid,{},e);}
    }
};
}
