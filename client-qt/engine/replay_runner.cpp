#include "config.h"
#include "content.h"
#include "data_manager.h"
#include "duel_protocol.h"
#include "lzma/LzmaLib.h"
#include <QFile>
#include <QSaveFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QSet>
#include <QMap>
#include <random>
#include <memory>
#include <algorithm>
#include <iostream>
using namespace sidera;
namespace {
const QSet<int> requests{10,11,12,13,14,15,16,18,19,20,22,23,24,25,26,132,140,141,142,143};
QByteArray nextMessage(wire::Reader& input) {
    const auto bytes=input.take(input.left());wire::Reader r(bytes);const int kind=r.u8();
    static const QMap<int,int> fixed{{1,0},{2,6},{5,2},{12,13},{13,5},{18,6},{19,6},{24,6},{32,1},{34,1},{35,1},{37,0},{38,6},{40,1},{41,2},
        {50,16},{53,9},{54,8},{55,16},{56,4},{60,8},{61,0},{62,8},{63,0},{64,8},{65,0},{70,16},{71,1},{72,1},{73,1},{74,0},{75,1},{76,1},
        {91,5},{92,5},{93,8},{94,5},{95,4},{96,8},{97,8},{100,5},{101,7},{102,7},{110,8},{111,26},{112,0},{113,0},{114,0},{120,8},
        {132,1},{133,1},{140,6},{141,6},{160,9},{165,6},{170,4}};
    auto array=[&](int width){const int count=r.u8();r.skip(count*width);};
    if(fixed.contains(kind))r.skip(fixed[kind]);
    else switch(kind) {
    case 10:r.skip(1);array(11);array(8);r.skip(2);break;
    case 11:r.skip(1);for(int i=0;i<5;++i)array(7);array(11);r.skip(3);break;
    case 14:case 142:case 143:r.skip(1);array(4);break;
    case 15:case 20:r.skip(4);array(8);break;
    case 16:{r.skip(1);const int count=r.u8();r.skip(9+count*14);break;}
    case 22:r.skip(5);array(9);break;
    case 23:r.skip(8);array(11);array(11);break;
    case 26:r.skip(5);array(8);array(8);break;
    case 25:case 30:case 42:r.skip(1);array(7);break;
    case 31:r.skip(2);array(7);break;
    case 33:case 39:case 80:case 81:case 90:r.skip(1);array(4);break;
    case 36:r.skip(1);array(8);break;
    case 83:array(4);break;
    case 130:case 131:r.skip(1);array(1);break;
    case 163:case 164:{const int n=r.u16();r.skip(n+1);break;}
    default:throw wire::Error("录像包含暂不支持的引擎消息");
    }
    const int used=int(bytes.size())-r.left();input=wire::Reader(bytes.mid(used));return bytes.left(used);
}
QString coreError;
uint32_t logMessage(intptr_t duel,uint32_t type){char text[65536]{};get_log_message(duel,text);if(type==1)coreError=QString::fromUtf8(text);return 0;}
void checkCore(){if(!coreError.isEmpty() || !engine::contentError().isEmpty())throw std::runtime_error((coreError+engine::contentError()).toUtf8().constData());}
}
namespace sidera::engine {
// 一局保留同一个核心。仅撤销时重建，继续操作只发送新事件和有变化的区域。
class PracticeRunner {
    intptr_t duel=0;
    int response=0;
    bool waiting=false;
    QHash<int,QByteArray> snapshots;
    QByteArray replayBody;
    quint32 replaySeed=0;
    void answer(QByteArray bytes) {
        if(bytes.isEmpty() || bytes.size()>SIZE_RETURN_VALUE)throw wire::Error("练习响应长度无效");
        // 包括机器人的自动响应，才能由标准播放器逐步还原同一局。
        wire::u8(replayBody,bytes.size());replayBody+=bytes;
        bytes.append(SIZE_RETURN_VALUE-bytes.size(),'\0');set_responseb(duel,reinterpret_cast<unsigned char*>(bytes.data()));
    }
    void saveReplay(const QString& path) {
        if(replayBody.size()>0x80000)throw wire::Error("练习录像超出标准录像容量");
        QByteArray header;
        for(const quint32 value:{0x31707279u,quint32(PRO_VERSION),16u,replaySeed,quint32(replayBody.size()),0u})wire::u32(header,value);
        header.append(8,'\0');
        QSaveFile file(path);
        if(!file.open(QIODevice::WriteOnly) || file.write(header)!=header.size()
            || file.write(replayBody)!=replayBody.size() || !file.commit())throw wire::Error("无法保存标准练习录像");
    }
public:
    ~PracticeRunner(){if(duel)end_duel(duel);}
    void run(const QString& file,const QString& output) {
    QFile input(file);if(!input.open(QIODevice::ReadOnly) || input.size()>1024*1024)throw wire::Error("无法读取练习记录");
    const auto data=QJsonDocument::fromJson(input.readAll()).object();
    const auto main=data["main"].toArray(),extra=data["extra"].toArray(),history=data["responses"].toArray();
    const bool reset=!duel || data["reset"].toBool();
    const bool custom=data.contains("opening");const auto opening=data["opening"].toArray();
    if(main.size()<5 || main.size()>60 || extra.size()>15 || history.size()>4096)throw wire::Error("练习卡组需要 5–60 张主卡组、至多 15 张额外");
    if(custom && (opening.isEmpty() || opening.size()>main.size()))throw wire::Error("请选择主卡组中的起手卡片");
    if(opening.size()>20)throw wire::Error("自定义起手最多 20 张");
    if(reset) {
    if(duel){end_duel(duel);duel=0;}response=0;waiting=false;snapshots.clear();coreError.clear();
    replaySeed=quint32(data["seed"].toDouble());std::mt19937 random(replaySeed);
    set_card_reader(ygo::DataManager::CardReader);set_script_reader(ygo::DataManager::ScriptReaderEx);set_message_handler(logMessage);
    duel=create_duel(random());if(!duel)throw wire::Error("无法启动练习引擎");
    QVector<quint32> cards;for(const auto& code:main)cards.append(quint32(code.toDouble()));
    for(const auto& code:opening)if(!cards.removeOne(quint32(code.toDouble())))throw wire::Error("起手卡片超出主卡组实际张数");
    std::shuffle(cards.begin(),cards.end(),random);
    // 核心从卡组末尾抽牌；指定起手也经过正常抽牌流程，保持与原版录像初始化一致。
    for(auto i=opening.size();i>0;--i)cards.append(quint32(opening[i-1].toDouble()));
    const int hand=custom?opening.size():5;
    set_player_info(duel,0,8000,hand,1);set_player_info(duel,1,8000,hand,1);
    replayBody=wire::utf16(QStringLiteral("练习"),20)+wire::utf16(QStringLiteral("机器人"),20);
    for(const int value:{8000,hand,1,5<<16})wire::u32(replayBody,value);
    auto load=[&](const QVector<quint32>& deck,int player,int location){
        wire::u32(replayBody,deck.size());
        for(auto code:deck){new_card(duel,code,player,player,location,0,8);wire::u32(replayBody,code);}
    };
    QVector<quint32> extraCards;for(const auto& code:extra)extraCards.append(quint32(code.toDouble()));
    load(cards,0,1);load(extraCards,0,64);
    // 机器人正常抽牌并接受效果处理，主动操作仍自动跳过。89631155 为“最强”青眼白龙异画。
    load(QVector<quint32>(40,89631155),1,1);
    load(QVector<quint32>(15,23995346),1,64); // 青眼究极龙
    } else if(!waiting || history.size()!=response+1)throw wire::Error("练习响应步骤不一致");
    QSaveFile out(output);if(!out.open(QIODevice::WriteOnly))throw wire::Error("无法写入练习缓存");
    out.write(reset?"YQPR1\n":"YQPD1\n");
    auto frame=[&](const QByteArray& bytes){if(out.size()>64*1024*1024 || out.write(wire::integer(bytes.size()))!=4 || out.write(bytes)!=bytes.size())throw wire::Error("练习缓存写入失败");};
    if(reset) {
        QByteArray initial;wire::u8(initial,4);wire::u8(initial,0);wire::u8(initial,5);wire::u32(initial,8000);wire::u32(initial,8000);
        wire::u16(initial,main.size());wire::u16(initial,extra.size());wire::u16(initial,40);wire::u16(initial,15);frame(initial);
        start_duel(duel,5<<16);
    } else answer(QByteArray::fromBase64(history[response++].toString().toLatin1()));
    waiting=false;
    QByteArray buffer(2*1024*1024,0);
    auto refresh=[&]{for(int p=0;p<2;++p)for(int l:{1,2,4,8,16,32,64}) {
        const int length=query_field_card(duel,p,l,0x00efffff,reinterpret_cast<unsigned char*>(buffer.data()),0);
        if(length<0 || length>buffer.size())throw wire::Error("练习查询长度无效");
        const int key=p*128+l;const auto bytes=buffer.left(length);
        if(length && (!snapshots.contains(key) || snapshots[key]!=bytes)){
            snapshots[key]=bytes;QByteArray message;wire::u8(message,6);wire::u8(message,p);wire::u8(message,l);message+=bytes;frame(message);
        }
    }};
    bool complete=false;
    for(int step=0;step<200000;++step) {
        const auto result=uint32_t(process(duel));checkCore();const int length=result&PROCESSOR_BUFFER_LEN;
        if(length>buffer.size() || get_message(duel,reinterpret_cast<unsigned char*>(buffer.data()))!=length)throw wire::Error("练习消息长度错误");
        wire::Reader batch(buffer.left(length));QByteArray request;bool won=false;
        while(batch.left()) {
            const auto message=nextMessage(batch);const int kind=quint8(message[0]);
            if(kind==1)throw wire::Error("练习响应无效，请回退或重新开局");
            if(requests.contains(kind)){request=message;if(batch.left())throw wire::Error("练习请求顺序无效");}
            else if(kind!=163 && kind!=164 && kind!=170){frame(message);won|=kind==5;}
        }
        refresh();checkCore();
        if(won || (result&PROCESSOR_END)){complete=true;break;}
        if(request.isEmpty())continue;
        const int kind=quint8(request[0]),player=quint8(request[kind==23?2:1]);QByteArray answer;
        bool automatic=false;
        if(player==1 && (kind==10 || kind==11)){answer=wire::integer(kind==11?7:3);automatic=true;}
        if(player==1 && kind==16) {
            bool forced=false;const int count=quint8(request[2]);
            for(int i=0;i<count;++i)forced|=request[13+i*14]!=0;
            if(!forced){answer=wire::integer(-1);automatic=true;}
        }
        if(!automatic) {
            frame(request);
            if(response==history.size()){waiting=true;complete=true;break;}
            answer=QByteArray::fromBase64(history[response++].toString().toLatin1());
        }
        this->answer(answer);
    }
    if(!complete || response!=history.size())throw wire::Error("无法恢复练习步骤");
    saveReplay(output+".yrp");
    if(!out.commit())throw wire::Error("无法保存练习缓存");
    }
};
void practice(const QString& file,const QString& output){PracticeRunner runner;runner.run(file,output);}
void practiceStream(const QString& file,const QString& output) {
    PracticeRunner runner;
    do {
        runner.run(file,output);
        std::printf("STEP\n");std::fflush(stdout);
        std::string command;if(!std::getline(std::cin,command))break;
        if(command!="STEP")throw wire::Error("练习命令无效");
    } while(true);
}
void replay(const QString& file,const QString& output) {
    QFile f(file);if(!f.open(QIODevice::ReadOnly) || f.size()>2*1024*1024)throw wire::Error("无法读取录像或文件过大");
    wire::Reader header(f.readAll());const auto magic=header.u32(),version=header.u32(),flags=header.u32(),seed=header.u32(),size=header.u32();header.u32();const auto props=header.take(8);
    if((magic!=0x31707279 && magic!=0x32707279) || version<0x12d0 || (version>=0x1353 && !(flags&16)) || (flags&~17u))throw wire::Error("不支持此录像格式，目前支持单人对战 YRP1 / YRP2");
    uint32_t seeds[SEED_COUNT]{};
    if(magic==0x32707279){for(auto& value:seeds)value=header.u32();const auto v=header.u32();if(v>1 || header.u32() || header.u32() || header.u32())throw wire::Error("录像扩展头不受支持");}
    QByteArray body=header.take(header.left());
    if(flags&1) {
        if(!size || size>0x80000 || quint8(props[0])>=225 || qFromLittleEndian<quint32>(props.constData()+1)>64*1024*1024)throw wire::Error("录像压缩参数无效");
        QByteArray decoded(size,0);size_t dst=size,src=body.size();
        if(LzmaUncompress(reinterpret_cast<unsigned char*>(decoded.data()),&dst,reinterpret_cast<const unsigned char*>(body.constData()),&src,reinterpret_cast<const unsigned char*>(props.constData()),5)!=SZ_OK || dst!=size)throw wire::Error("录像解压失败");
        body=decoded;
    }
    if(body.size()>0x80000)throw wire::Error("录像内容过大");
    wire::Reader r(body);const QString first=wire::text(r.take(40)),second=wire::text(r.take(40));
    const int lp=r.i32(),hand=r.i32(),draw=r.i32();const auto options=r.u32();
    if(lp<=0 || hand<0 || hand>100 || draw<0 || draw>100 || (options&0x20))throw wire::Error("录像决斗参数不受支持");
    QVector<quint32> decks[2][2];
    for(auto& player:decks)for(auto& deck:player){const auto count=r.u32();if(count>100)throw wire::Error("录像卡组数量无效");for(quint32 i=0;i<count;++i)deck.append(r.u32());}
    QVector<QByteArray> responses;while(r.left()){const int n=r.u8();if(!n)throw wire::Error("录像响应长度无效");responses.append(r.take(n));}
    set_card_reader(ygo::DataManager::CardReader);set_script_reader(ygo::DataManager::ScriptReaderEx);set_message_handler(logMessage);
    std::mt19937 rng(seed);intptr_t duel=magic==0x32707279?create_duel_v2(seeds):create_duel(rng());
    if(!duel)throw wire::Error("无法创建录像引擎");
    struct Guard {intptr_t value;~Guard(){end_duel(value);}} guard{duel};
    for(int p=0;p<2;++p){set_player_info(duel,p,lp,hand,draw);for(int z=0;z<2;++z)for(auto code:decks[p][z])new_card(duel,code,p,p,z?64:1,0,8);}
    QSaveFile out(output);if(!out.open(QIODevice::WriteOnly))throw wire::Error("无法创建录像缓存");
    auto write=[&](const QByteArray& b){if(out.size()+b.size()>64*1024*1024 || out.write(b)!=b.size())throw wire::Error("录像缓存写入失败或超出限制");};
    write("YGEC1\n");const auto meta=QJsonDocument(QJsonObject{{"players",QJsonArray{first,second}}}).toJson(QJsonDocument::Compact);write(wire::integer(meta.size()));write(meta);
    auto frame=[&](const QByteArray& b){write(wire::integer(b.size()));write(b);};
    QByteArray initial;wire::u8(initial,4);wire::u8(initial,0);wire::u8(initial,(options>>16)&255);wire::u32(initial,lp);wire::u32(initial,lp);
    for(const auto& player:decks)for(const auto& deck:player)wire::u16(initial,deck.size());frame(initial);
    QByteArray buffer(2*1024*1024,0);
    auto refresh=[&]{for(int p=0;p<2;++p)for(int l:{1,2,4,8,16,32,64}) {
        const int length=query_field_card(duel,p,l,0x00efffff,reinterpret_cast<unsigned char*>(buffer.data()),0);
        if(length<0 || length>buffer.size())throw wire::Error("录像查询长度无效");
        if(length){QByteArray message;wire::u8(message,6);wire::u8(message,p);wire::u8(message,l);message+=buffer.left(length);frame(message);}
    }};
    start_duel(duel,options);checkCore();int response=0;bool complete=false;
    // 每批先重现事件，再同步核心快照，避免提前移动卡片或改变实例编号。
    for(int step=0;step<200000;++step) {
        const auto result=uint32_t(process(duel));checkCore();const int length=result&PROCESSOR_BUFFER_LEN;
        if(length>buffer.size())throw wire::Error("录像消息过大");
        if(get_message(duel,reinterpret_cast<unsigned char*>(buffer.data()))!=length)throw wire::Error("录像消息长度不一致");
        wire::Reader batch(buffer.left(length));bool waiting=false,won=false;
        while(batch.left()) {
            const auto message=nextMessage(batch);const int kind=quint8(message[0]);
            if(kind==1)throw wire::Error("录像响应与当前卡库或脚本不匹配");
            if(requests.contains(kind)) {if(waiting || batch.left())throw wire::Error("录像请求顺序无效");waiting=true;}
            else if(kind!=163 && kind!=164 && kind!=170){frame(message);if(kind==5)won=true;}
        }
        refresh();checkCore();
        if(won || (result&PROCESSOR_END)){if(response!=responses.size())throw wire::Error("录像结束时仍有未使用的响应");complete=true;break;}
        if(waiting) {
            if(response==responses.size()){complete=true;break;}
            QByteArray answer(SIZE_RETURN_VALUE,0);const auto& recorded=responses[response++];std::memcpy(answer.data(),recorded.data(),recorded.size());
            set_responseb(duel,reinterpret_cast<unsigned char*>(answer.data()));
        }
    }
    if(!complete)throw wire::Error("录像处理超出步数限制");
    if(!out.commit())throw wire::Error("无法保存录像缓存");
}
}
