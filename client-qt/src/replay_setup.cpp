#include "replay_setup.h"
#include "duel_protocol.h"
#include "../../gframe/lzma/LzmaLib.h"
#include <QFile>
#include <QDir>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>

namespace sidera {
ReplayCardIds loadReplayCardIds(const QString& directory) {
    if(directory.isEmpty())return {};
    QFile file(QDir(directory).filePath("replay-card-ids.json"));
    if(!file.open(QIODevice::ReadOnly) || file.size()>1024*1024)return {};
    const auto root=QJsonDocument::fromJson(file.read(1024*1024)).object();
    if(root["version"].toInt()!=1)return {};
    ReplayCardIds ids;
    for(const auto& item:root["pairs"].toArray()) {
        const auto pair=item.toArray();
        if(pair.size()!=2)return {};
        const int old=pair[0].toInt(),current=pair[1].toInt();
        if(old<100000000 || current<=0 || current>=100000000 || ids.contains(old))return {};
        ids.insert(old,current);
    }
    return ids;
}

QList<quint32> ReplaySetup::resolveCardIds(const ReplayCardIds& ids,const std::function<bool(quint32)>& exists) {
    // 仅替换开局卡组和练习加牌中缺失的先行卡密。既不猜测卡名，也不改写响应或原录像。
    QList<quint32> replaced;
    if(ids.isEmpty())return replaced;
    auto resolve=[&](quint32& code) {
        if(code<100000000)return;
        const auto replacement=ids.value(code);
        if(replacement && !exists(code) && exists(replacement)) {
            replaced.append(code);
            code=replacement;
        }
    };
    for(auto& player:decks)for(auto& zone:player)for(auto& code:zone)resolve(code);
    for(auto& entry:additions)resolve(entry.code);
    return replaced;
}

bool ChatAnchor::advance(int event) {
    switch(event) {
    case 4: *this={};break;
    case 40: ++turn;phase=0;occurrences.clear();break;
    case 41: ++phase;occurrences.clear();break;
    case 5:case 50:case 53:case 54:case 60:case 61:case 62:case 63:case 64:case 65:
    case 70:case 71:case 72:case 73:case 74:case 75:case 76:
    case 90:case 91:case 92:case 94:case 110:case 111:case 113:case 114:break;
    default:return false;
    }
    kind=event;ordinal=++occurrences[event];
    return true;
}
quint64 ChatAnchor::key() const {
    return quint64(turn)<<44 | quint64(phase)<<28 | quint64(kind)<<20 | quint64(ordinal);
}

namespace {
constexpr int chatLimit=1024*1024;
constexpr auto chatMagic="SIDCHAT1";
// 压缩流后、可选的聊天尾段前保存比赛 UUID 和局次。旧客户端仍能直接读到聊天。
constexpr auto roomMagic="SIDROOM1";
constexpr auto gameMagic="SIDGAME1";
constexpr int gameSize=16+4+8;
int chatOffset(const QByteArray& bytes) {
    if(bytes.size()<45 || !(bytes[8]&1) || !bytes.endsWith(chatMagic))return -1;
    const auto length=qFromLittleEndian<quint32>(bytes.constData()+bytes.size()-12);
    if(!length || length>chatLimit || length+12>=bytes.size())return -1;
    const int offset=int(bytes.size()-12-length);
    return offset>(bytes.startsWith("yrp2")?80:32)?offset:-1;
}
}
QByteArray withoutReplayChat(const QByteArray& replay) {
    const int offset=chatOffset(replay);
    return offset<0?QByteArray{}:replay.left(offset);
}
QByteArray compressedReplay(QByteArray replay) {
    const int header=replay.startsWith("yrp2")?80:32;
    if(replay.size()<=header || (!replay.startsWith("yrp1") && !replay.startsWith("yrp2")))return {};
    // 原版按头中解压长度结束读取。未压缩 YRP 则一直读到 EOF，必须先无损压缩。
    if(!(replay[8]&1)) {
        QByteArray packed(65536,0);
        unsigned char properties[5]{};
        size_t length=packed.size(),props=5;
        const auto size=replay.size()-header;
        if(size>0x80000 || LzmaCompress(reinterpret_cast<unsigned char*>(packed.data()),&length,
            reinterpret_cast<const unsigned char*>(replay.constData()+header),size,
            properties,&props,5,1<<20,3,0,2,32,1)!=SZ_OK)return {};
        replay.replace(24,5,reinterpret_cast<const char*>(properties),5);
        replay.truncate(header);
        replay[8]|=1;
        qToLittleEndian<quint32>(quint32(size),replay.data()+16);
        replay.append(packed.constData(),length);
    }
    return replay;
}
QByteArray attachReplayChat(QByteArray replay,const QJsonArray& chat,ReplayGame game,const QJsonObject& room) {
    const bool grouped=!game.match.isNull() && game.number>0 && game.number<=100;
    const auto info=QJsonDocument(room).toJson(QJsonDocument::Compact);
    const bool tagged=!room.isEmpty() && info.size()<=4096 && replay.size()>=32
        && qFromLittleEndian<quint32>(replay.constData()+4)>=0x12d0;
    if((chat.isEmpty() && !grouped && !tagged) || chatOffset(replay)>=0)return replay;
    const auto payload=QJsonDocument(chat).toJson(QJsonDocument::Compact);
    if(payload.size()>chatLimit)return replay;
    const auto packed=compressedReplay(replay);
    if(packed.isEmpty())return replay;
    replay=packed;
    // 房间信息放在比赛和聊天之前。旧版仍能从文件尾识别已有扩展。
    if(tagged)replay+=info+wire::integer(info.size())+roomMagic;
    if(grouped)replay+=game.match.toRfc4122()+wire::integer(game.number)+gameMagic;
    if(chat.isEmpty())return replay;
    return replay+payload+wire::integer(payload.size())+chatMagic;
}

ReplaySetup readReplaySetup(const QString& file,QByteArray* source) {
    QFile f(file);
    if(!f.open(QIODevice::ReadOnly) || f.size()>replayFileLimit)throw wire::Error("无法读取录像或文件过大");
    const auto bytes=f.read(replayFileLimit+1);
    if(bytes.size()!=f.size())throw wire::Error("录像读取不完整");
    auto setup=parseReplaySetup(bytes);
    if(source)*source=bytes; // 索引校验与解析使用同一份内容。
    return setup;
}

ReplaySetup parseReplaySetup(const QByteArray& bytes) {
    constexpr int bodyLimit=0x80000;
    if(bytes.size()>replayFileLimit)throw wire::Error("录像文件过大");
    ReplaySetup setup;
    setup.bodyEnd=setup.metadataOffset=bytes.size();
    wire::Reader header(bytes);
    if(bytes.startsWith("SYPR1\n")) {
        setup.practice=true;
        setup.origin=ReplayOrigin::Practice;
        header.skip(6);
        const auto count=header.u32();
        if(count>maxPracticeAdditions)throw wire::Error("练习录像加牌次数过多");
        int previous=0;
        for(quint32 i=0;i<count;++i) {
            const int step=header.i32();
            const auto code=header.u32();
            if(step<previous || step>200000 || !code || code>=1u<<31)throw wire::Error("练习录像加牌记录无效");
            setup.additions.append({step,code});previous=step;
        }
    }
    setup.magic=header.u32();
    const auto version=header.u32(),flags=header.u32();
    setup.seed=header.u32();
    const auto size=header.u32();
    setup.startTime=header.u32();
    const auto props=header.take(8);
    if((setup.magic!=0x31707279 && setup.magic!=0x32707279) || version<0x12d0
        || (version>=0x1353 && !(flags&16)) || (flags&~19u))
        throw wire::Error("不支持此录像格式，目前支持单打和双打 YRP1 / YRP2");
    if(setup.practice && (setup.magic!=0x31707279 || flags!=16))throw wire::Error("练习录像格式无效");
    if(setup.magic==0x32707279) {
        for(auto& value:setup.seeds)value=header.u32();
        if(header.u32()>1 || header.u32() || header.u32() || header.u32())
            throw wire::Error("录像扩展头不受支持");
    }
    QByteArray body=header.take(header.left());
    if(flags&1) {
        if(!size || size>bodyLimit || quint8(props[0])>=225 || qFromLittleEndian<quint32>(props.constData()+1)>64*1024*1024)
            throw wire::Error("录像压缩参数无效");
        QByteArray decoded(size,0);
        size_t dst=size,src=body.size();
        const auto result=LzmaUncompress(reinterpret_cast<unsigned char*>(decoded.data()),&dst,
            reinterpret_cast<const unsigned char*>(body.constData()),&src,
            reinterpret_cast<const unsigned char*>(props.constData()),5);
        if(result!=SZ_OK || dst!=size)throw wire::Error("录像解压失败");
        // 只有位于已消费压缩流以外的完整扩展才参与回放，损坏时保留原对局。
        const int offset=chatOffset(bytes);
        const auto compressedEnd=bytes.size()-body.size()+qsizetype(src);
        setup.bodyEnd=compressedEnd;
        auto tail=offset>=compressedEnd ? offset : bytes.size();
        if(offset>=compressedEnd)
            setup.chat=QJsonDocument::fromJson(bytes.mid(offset,bytes.size()-offset-12)).array();
        if(tail-gameSize>=compressedEnd && bytes.mid(tail-8,8)==gameMagic) {
            const auto match=QUuid::fromRfc4122(bytes.mid(tail-gameSize,16));
            const auto number=qFromLittleEndian<quint32>(bytes.constData()+tail-12);
            if(!match.isNull() && number>=1 && number<=100)setup.game={match,int(number)};
            tail-=gameSize;
        }
        if(tail-12>=compressedEnd && bytes.mid(tail-8,8)==roomMagic) {
            const auto length=qFromLittleEndian<quint32>(bytes.constData()+tail-12);
            if(length<=4096 && tail-12-length>=compressedEnd) {
                setup.room=QJsonDocument::fromJson(bytes.mid(tail-12-length,length)).object();
                const auto sourceName=setup.room["source"].toString();
                if(sourceName=="mycard-arena")setup.origin=ReplayOrigin::Arena;
                if(sourceName=="ordinary")setup.origin=ReplayOrigin::Ordinary;
                if(sourceName=="takeover")setup.origin=ReplayOrigin::Practice;
                const auto started=setup.room["started"].toInteger();
                if(!setup.startTime && started>0 && started<=0xffffffffLL)setup.startTime=quint32(started);
                tail-=12+length;
            }
        }
        setup.metadataOffset=tail;
        body=decoded;
    } else if(setup.practice && props==replayEventMagic && size<body.size() && size<=bodyLimit) {
        // 只有明确标记了可选尾段的 SYPR1 才按声明长度截断。即使尾标也损坏，正文仍可重建。
        setup.bodyEnd=bytes.size()-body.size()+size;
        body.truncate(size);
    }
    if(setup.practice && size!=body.size())throw wire::Error("练习录像不完整");
    if(body.size()>bodyLimit)throw wire::Error("录像内容过大");
    wire::Reader r(body);
    setup.first=wire::text(r.take(40));
    setup.tag=bool(flags&2);
    if(setup.tag) {
        setup.firstPartner=wire::text(r.take(40));
        setup.secondPartner=wire::text(r.take(40));
    }
    setup.second=wire::text(r.take(40));
    setup.lp=r.i32();setup.hand=r.i32();setup.draw=r.i32();setup.options=r.u32();
    if(setup.lp<=0 || setup.hand<0 || setup.hand>100 || setup.draw<0 || setup.draw>100 || bool(setup.options&0x20)!=setup.tag)
        throw wire::Error("录像决斗参数不受支持");
    for(int block=0;block<setup.playerCount();++block)for(auto& deck:setup.decks[setup.deckIndex(block)]) {
        const auto count=r.u32();
        if(count>100)throw wire::Error("录像卡组数量无效");
        for(quint32 i=0;i<count;++i)deck.append(r.u32());
    }
    // 旧版练习没有来源字段，须同时匹配双方固定名称和机器人的整套牌表。
    if(!setup.tag && setup.origin==ReplayOrigin::Unknown && setup.first==QStringLiteral("练习") && setup.second==QStringLiteral("机器人")
       && setup.decks[1][0]==QVector<quint32>(40,89631155) && setup.decks[1][1]==QVector<quint32>(15,23995346))
        setup.origin=ReplayOrigin::Practice;
    setup.actions=r.take(r.left());
    if(setup.practice) {
        wire::Reader answers(setup.actions);
        int count=0;
        while(answers.left()) {
            const int length=answers.u8();
            if(!length || ++count>200000)throw wire::Error("练习录像响应无效");
            answers.skip(length);
        }
        if(!setup.additions.isEmpty() && setup.additions.last().response>count)
            throw wire::Error("练习录像加牌时机无效");
    }
    return setup;
}
}
