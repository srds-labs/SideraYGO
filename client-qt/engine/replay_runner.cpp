#include "config.h"
#include "content.h"
#include "data_manager.h"
#include "../../ocgcore/duel.h"
#include "../../ocgcore/card.h"
#include "../../ocgcore/effect.h"
#include "../../ocgcore/field.h"
#include "../../ocgcore/interpreter.h"
#include "duel_protocol.h"
#include "replay_setup.h"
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
    case 161:{r.skip(2);const int extra=r.u8();r.skip(1);const int hand=r.u8();r.skip(4+4*(hand+extra));break;}
    case 163:case 164:{const int n=r.u16();r.skip(n+1);break;}
    default:throw wire::Error("录像包含暂不支持的引擎消息");
    }
    const int used=int(bytes.size())-r.left();input=wire::Reader(bytes.mid(used));return bytes.left(used);
}
// 回放与接管必须按原版写入顺序创建卡片，MSG_START 只描述此刻在场的两位。
void loadReplayDecks(intptr_t duel,const ReplaySetup& setup,QByteArray* body=nullptr) {
    for(int p:{0,1})set_player_info(duel,p,setup.lp,setup.openingCount(p),setup.draw);
    for(int block=0;block<setup.playerCount();++block) {
        const int seat=setup.deckIndex(block),team=seat%2;
        for(int zone:{0,1}) {
            const auto& deck=setup.decks[seat][zone];
            if(body)wire::u32(*body,deck.size());
            for(auto code:deck) {
                const int location=zone?LOCATION_EXTRA:LOCATION_DECK;
                if(seat>=2)new_tag_card(duel,code,team,location);
                else new_card(duel,code,team,team,location,0,POS_FACEDOWN_DEFENSE);
                if(body)wire::u32(*body,code);
            }
        }
    }
}
// 只读已有场地效果，绝不调用 is_available 或目标回调，避免 UI 查询改变 Lua 状态。
// 临时缓存按批保存变化后的完整集合，重复实例保留到最后一份移除。
QByteArray restrictionSnapshot(intptr_t handle) {
    QByteArray data=wire::restrictionParameters;
    auto* field=reinterpret_cast<duel*>(handle)->game_field;
    for(auto [kind,e]:field->effects.aura_effect) {
        switch(kind) {
        case EFFECT_CANNOT_SPECIAL_SUMMON:case EFFECT_CANNOT_SUMMON:case EFFECT_CANNOT_MSET:case EFFECT_CANNOT_SSET:
        case EFFECT_CANNOT_ACTIVATE:case EFFECT_CANNOT_TO_HAND:case EFFECT_CANNOT_DRAW:
        case EFFECT_CANNOT_BP:case EFFECT_CANNOT_REMOVE:break;
        default:continue;
        }
        if(!e->owner || !e->owner->data.code || e->copy_id ||
           !e->is_flag(EFFECT_FLAG_PLAYER_TARGET) || e->type!=EFFECT_TYPE_FIELD)continue;
        const bool attached=!e->is_flag(EFFECT_FLAG_FIELD_ONLY);
        if(attached) {
            auto* c=e->handler;
            if(!c || !(c->current.location&LOCATION_ONFIELD) || !e->in_range(c) ||
               !c->get_status(STATUS_EFFECT_ENABLED) || !(c->current.position&POS_FACEUP) ||
               c->get_status(STATUS_BATTLE_DESTROYED|STATUS_DISABLED|STATUS_FORBIDDEN))continue;
        }
        const int player=e->is_target_player(0)?0:1;
        if(!e->is_target_player(player) || e->is_target_player(1-player))continue;
        wire::u8(data,player);wire::u32(data,e->owner->data.code);wire::u16(data,kind);
        wire::u32(data,e->description);wire::u8(data,attached);
        wire::u32(data,e->reset_flag);wire::u32(data,e->reset_count);
        wire::u8(data,e->get_owner_player());
        // 只取已有标量，不执行条件、闭包或属性查询。数值的含义由客户端核对脚本后决定。
        const bool scalar=e->label.size()==1 && e->label.front()>=0 && e->label.front()<=0xffffffffLL;
        const auto& core=field->core;
        const auto counter=core.chain_counter.find(e->owner->data.code);
        const bool same=attached && e->handler->current.controler==e->get_owner_player();
        const bool self=attached && (e->handler->summon_info&DEFAULT_SUMMON_TYPE)==(SUMMON_TYPE_SPECIAL|1u);
        wire::u8(data,(e->condition?1:0)|(same?2:0)|(self?4:0)|(!e->label.empty()?8:0)|(e->o_range && !e->is_flag(EFFECT_FLAG_ABSOLUTE_TARGET)?16:0));
        wire::u32(data,scalar?quint32(e->label.front()):0);
        wire::u8(data,core.summon_state_count[player]);
        wire::u8(data,core.spsummon_state_count[player]);
        const auto used=counter==core.chain_counter.end() ? 0xffffffffu :
            (quint32(counter->second.second)>>(player*16))&0xffffu;
        wire::u32(data,used);
        // 只记录当前仍带原标记的表侧实例，不凭名字寻找替身。
        quint32 marked=0;
        if(kind==EFFECT_CANNOT_ACTIVATE) {
            const auto flag=(e->owner->data.code&MAX_CARD_ID)|EFFECT_FLAG_EFFECT;
            for(const auto& side:field->player)for(const auto* card:side.list_mzone) {
                if(card && (card->current.position&POS_FACEUP) && card->single_effect.count(flag))
                    marked=marked?0xffffffffu:card->data.code;
            }
        }
        wire::u32(data,marked);
    }
    return data;
}
QString coreError;
// 核心可能在发出提示后、执行费用前暂停，下一次 Lua 调用的参数已入队。
// 查询攻守等属性也会调用 Lua。保留本批事件，等参数消费后再取完整场面。
bool canQueryField(intptr_t handle) {
    return reinterpret_cast<duel*>(handle)->lua->params.empty();
}
// process() 产出 MSG_DRAW 时，抽卡处理器仍在队首，下一步才弹出。
// 仅在客户端临时缓存的抽卡帧末尾写来源，不改变网络消息和 YRP。
QByteArray cachedEvent(intptr_t handle,const QByteArray& message) {
    if(quint8(message[0])!=MSG_DRAW)return message;
    const auto& units=reinterpret_cast<duel*>(handle)->game_field->core.units;
    if(units.empty())return message;
    const auto& unit=units.front();
    if(unit.type!=PROCESSOR_DRAW || unit.step!=1 || !unit.peffect)return message;
    const auto* c=unit.peffect->get_handler();
    if(!c || !c->data.code)return message;
    const auto& pos=c->current;
    if(pos.location!=LOCATION_GRAVE && !((pos.location&(LOCATION_ONFIELD|LOCATION_REMOVED|LOCATION_EXTRA))
                                      && (pos.position&POS_FACEUP)))return message;
    return message+"DSRC"+wire::integer(c->data.code);
}
uint32_t logMessage(intptr_t duel,uint32_t type){char text[65536]{};get_log_message(duel,text);if(type==1)coreError=QString::fromUtf8(text);return 0;}
void checkCore(){if(!coreError.isEmpty() || !engine::contentError().isEmpty())throw std::runtime_error((coreError+engine::contentError()).toUtf8().constData());}
}
namespace sidera::engine {
// 一局保留同一个核心。仅撤销时重建，继续操作只发送新事件和有变化的区域。
// 加牌独立于抽卡和效果处理。补发从无区域到手牌的移动，随后用核心快照校准实例。
QByteArray addOpponentCard(intptr_t handle,quint32 code) {
    const auto& cards=ygo::dataManager.GetDataTable();
    const auto it=cards.find(code);
    const int slot=query_field_count(handle,1,LOCATION_HAND);
    if(it==cards.end() || (it->second.type&(TYPES_EXTRA_DECK|TYPE_TOKEN)) || slot>=100)
        throw wire::Error("无法将这张卡加入对手手牌");
    new_card(handle,code,1,1,LOCATION_HAND,0,POS_FACEDOWN_DEFENSE);
    checkCore();
    if(query_field_count(handle,1,LOCATION_HAND)!=slot+1)throw wire::Error("对手手牌未更新");
    QByteArray move;
    wire::u8(move,MSG_MOVE);wire::u32(move,code);wire::u32(move,0);
    wire::u8(move,1);wire::u8(move,LOCATION_HAND);wire::u8(move,slot);wire::u8(move,POS_FACEDOWN_DEFENSE);
    wire::u32(move,0);
    return move;
}
// 只有空闲指令可以无损地重新枚举。已列出的连锁、选材等问题保持原索引。
bool refreshIdleCommand(intptr_t handle) {
    auto& units=reinterpret_cast<duel*>(handle)->game_field->core.units;
    if(units.size()<2 || units.front().type!=PROCESSOR_SELECT_IDLECMD || units.front().step!=1)return false;
    const auto idle=std::next(units.begin());
    if(idle->type!=PROCESSOR_IDLE_COMMAND || idle->step!=1)return false;
    units.pop_front();
    units.front().step=0;
    return true;
}
class PracticeRunner {
    intptr_t duel=0;
    int response=0;
    bool waiting=false;
    QHash<int,QByteArray> snapshots;
    QByteArray lastRestrictions;
    QByteArray replayBody;
    quint32 replaySeed=0;
    ReplaySetup origin{};
    bool takeover=false;
    int answered=0;
    QVector<HandAddition> additions;
    bool practiceReplay() const {return !takeover || origin.practice;}
    void answer(QByteArray bytes) {
        if(bytes.isEmpty() || bytes.size()>SIZE_RETURN_VALUE)throw wire::Error("练习响应长度无效");
        // 包括机器人的自动响应，才能由标准播放器逐步还原同一局。
        ++answered;wire::u8(replayBody,bytes.size());replayBody+=bytes;
        bytes.append(SIZE_RETURN_VALUE-bytes.size(),'\0');set_responseb(duel,reinterpret_cast<unsigned char*>(bytes.data()));
    }
    void saveReplay(const QString& path) {
        if(replayBody.size()>0x80000)throw wire::Error("练习录像超出标准录像容量");
        QByteArray header;
        if(practiceReplay()) {
            header="SYPR1\n";
            wire::u32(header,additions.size());
            for(const auto& add:additions){wire::u32(header,add.response);wire::u32(header,add.code);}
        }
        for(const quint32 value:{takeover?origin.magic:0x31707279u,quint32(PRO_VERSION),takeover && origin.tag?18u:16u,replaySeed,quint32(replayBody.size()),0u})wire::u32(header,value);
        header.append(8,'\0');
        if(takeover && origin.magic==0x32707279u) {
            for(auto seed:origin.seeds)wire::u32(header,seed);
            for(int i=0;i<4;++i)wire::u32(header,0);
        }
        QSaveFile file(path);
        if(!file.open(QIODevice::WriteOnly) || file.write(header)!=header.size()
            || file.write(replayBody)!=replayBody.size() || !file.commit())throw wire::Error("无法保存标准练习录像");
    }
public:
    ~PracticeRunner(){if(duel)end_duel(duel);}
    void run(const QString& file,const QString& output) {
    QFile input(file);if(!input.open(QIODevice::ReadOnly) || input.size()>16*1024*1024)throw wire::Error("无法读取练习记录");
    const auto data=QJsonDocument::fromJson(input.readAll()).object();
    const auto main=data["main"].toArray(),extra=data["extra"].toArray(),history=data["responses"].toArray();
    const bool reset=!duel || data["reset"].toBool();
    const bool custom=data.contains("opening");const auto opening=data["opening"].toArray();
    takeover=data.contains("replaySource");
    const auto edits=data["handAdditions"].toArray();
    if(edits.size()>maxPracticeAdditions)throw wire::Error("加牌次数过多");
    if(history.size()>200000)throw wire::Error("练习响应过多");
    if(!takeover && (main.size()<5 || main.size()>60 || extra.size()>15))throw wire::Error("练习卡组需要 5–60 张主卡组、至多 15 张额外");
    if(custom && (opening.isEmpty() || opening.size()>main.size()))throw wire::Error("请选择主卡组中的起手卡片");
    if(opening.size()>20)throw wire::Error("自定义起手最多 20 张");
    if(reset) {
    if(duel){end_duel(duel);duel=0;}response=answered=0;additions.clear();waiting=false;snapshots.clear();coreError.clear();
    if(takeover) {
        origin=readReplaySetup(data["replaySource"].toString());
        const auto& table=ygo::dataManager.GetDataTable();
        origin.resolveCardIds(loadReplayCardIds(data["playerRoot"].toString()),[&](quint32 code){return table.find(code)!=table.end();});
    }
    replaySeed=takeover?origin.seed:quint32(data["seed"].toDouble());std::mt19937 random(replaySeed);
    set_card_reader(ygo::DataManager::CardReader);set_script_reader(ygo::DataManager::ScriptReaderEx);set_message_handler(logMessage);
    duel=takeover && origin.magic==0x32707279u?create_duel_v2(origin.seeds):create_duel(random());if(!duel)throw wire::Error("无法启动练习引擎");
    if(takeover) {
        replayBody.clear();
        for(const auto& name:origin.players())replayBody+=wire::utf16(name.toString(),20);
        for(int value:{origin.lp,origin.hand,origin.draw,int(origin.options)})wire::u32(replayBody,value);
        loadReplayDecks(duel,origin,&replayBody);
    } else {
    QVector<quint32> cards;for(const auto& code:main)cards.append(quint32(code.toDouble()));
    for(const auto& code:opening)if(!cards.removeOne(quint32(code.toDouble())))throw wire::Error("起手卡片超出主卡组实际张数");
    std::shuffle(cards.begin(),cards.end(),random);
    // 核心从卡组末尾抽牌；指定起手也经过正常抽牌流程，保持与原版录像初始化一致。
    for(auto i=opening.size();i>0;--i)cards.append(quint32(opening[i-1].toDouble()));
    const int hand=custom?opening.size():5;
    set_player_info(duel,0,8000,hand,1);set_player_info(duel,1,8000,0,1);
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
    }
    } else if(!waiting || (history.size()!=response+1 && (takeover || history.size()!=response || edits.size()<=additions.size())))throw wire::Error("练习响应步骤不一致");
    QSaveFile out(output);if(!out.open(QIODevice::WriteOnly))throw wire::Error("无法写入练习缓存");
    out.write(reset?"YQPR1\n":"YQPD1\n");
    auto frame=[&](const QByteArray& bytes){if(out.size()>64*1024*1024 || out.write(wire::integer(bytes.size()))!=4 || out.write(bytes)!=bytes.size())throw wire::Error("练习缓存写入失败");};
    if(reset) {
        QByteArray initial;wire::u8(initial,4);wire::u8(initial,0);wire::u8(initial,takeover?(origin.options>>16)&255:5);wire::u32(initial,takeover?origin.lp:8000);wire::u32(initial,takeover?origin.lp:8000);
        if(takeover)for(int p:{0,1})for(const auto& deck:origin.decks[p])wire::u16(initial,deck.size());
        else {wire::u16(initial,main.size());wire::u16(initial,extra.size());wire::u16(initial,40);wire::u16(initial,15);}
        frame(initial);
        lastRestrictions.clear();
        start_duel(duel,takeover?origin.options:5<<16);
    } else if(history.size()>response)answer(QByteArray::fromBase64(history[response++].toString().toLatin1()));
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
    // 练习撤销点按玩家响应计数。录像还包含机器人应答，写入时换算成完整流的下标。
    auto addAtRequest=[&] {
        const auto before=additions.size();
        if(takeover) {
            const int prefix=data["takeoverPrefix"].toInt();
            while(response<=prefix && additions.size()<origin.additions.size()
                  && origin.additions[additions.size()].response==response) {
                const auto add=origin.additions[additions.size()];
                frame(addOpponentCard(duel,add.code));additions.append(add);
            }
        } else {
            while(additions.size()<edits.size()) {
                const auto entry=edits[additions.size()].toArray();
                if(entry.size()!=2 || entry[0].toInt(-1)<response)throw wire::Error("加牌记录无效");
                if(entry[0].toInt()!=response)break;
                const auto code=quint32(entry[1].toInt());
                frame(addOpponentCard(duel,code));additions.append({answered,code});
            }
        }
        if(additions.size()==before)return false;
        if(canQueryField(duel))refresh();
        const auto restrictions=restrictionSnapshot(duel);
        if(restrictions!=lastRestrictions) {frame(restrictions);lastRestrictions=restrictions;}
        return refreshIdleCommand(duel);
    };
    bool complete=false;
    if(!reset && history.size()==response && !takeover && edits.size()>additions.size()) {
        waiting=complete=!addAtRequest();
    }
    for(int step=0;!complete && step<200000;++step) {
        const auto result=uint32_t(process(duel));checkCore();const int length=result&PROCESSOR_BUFFER_LEN;
        if(length>buffer.size() || get_message(duel,reinterpret_cast<unsigned char*>(buffer.data()))!=length)throw wire::Error("练习消息长度错误");
        wire::Reader batch(buffer.left(length));QByteArray request;bool won=false;
        while(batch.left()) {
            const auto message=nextMessage(batch);const int kind=quint8(message[0]);
            if(kind==1)throw wire::Error("练习响应无效，请回退或重新开局");
            if(requests.contains(kind)){request=message;if(batch.left())throw wire::Error("练习请求顺序无效");}
            else if(kind!=163 && kind!=164 && kind!=170){frame(cachedEvent(duel,message));won|=kind==5;}
        }
        if(canQueryField(duel))refresh();
        const auto restrictions=restrictionSnapshot(duel);
        if(restrictions!=lastRestrictions) {frame(restrictions);lastRestrictions=restrictions;}
        checkCore();
        if(won || (result&PROCESSOR_END)){complete=true;break;}
        if(request.isEmpty())continue;
        const int kind=quint8(request[0]),player=quint8(request[kind==23?2:1]);QByteArray answer;
        bool automatic=false;
        if(!takeover && player==1 && (kind==10 || kind==11)){answer=wire::integer(kind==11?7:3);automatic=true;}
        if(!takeover && player==1 && kind==16) {
            if(!request[2]){answer=wire::integer(-1);automatic=true;}
        }
        if(!automatic) {
            if(addAtRequest())continue;
            frame(request);
            if(response==history.size()){waiting=true;complete=true;break;}
            answer=QByteArray::fromBase64(history[response++].toString().toLatin1());
        }
        this->answer(answer);
    }
    if(!complete || response!=history.size() || (!takeover && additions.size()!=edits.size()))throw wire::Error("无法恢复练习步骤");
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
void replay(const QString& file,const QString& output,const QString& playerRoot) {
    auto setup=readReplaySetup(file);
    const auto& cards=ygo::dataManager.GetDataTable();
    setup.resolveCardIds(loadReplayCardIds(playerRoot),[&](quint32 code){return cards.find(code)!=cards.end();});
    static_assert(std::size(setup.seeds)==SEED_COUNT);
    const auto& decks=setup.decks;
    wire::Reader r(setup.actions);
    QVector<QByteArray> responses;while(r.left()){const int n=r.u8();if(!n)throw wire::Error("录像响应长度无效");responses.append(r.take(n));}
    set_card_reader(ygo::DataManager::CardReader);set_script_reader(ygo::DataManager::ScriptReaderEx);set_message_handler(logMessage);
    std::mt19937 rng(setup.seed);intptr_t duel=setup.magic==0x32707279?create_duel_v2(setup.seeds):create_duel(rng());
    if(!duel)throw wire::Error("无法创建录像引擎");
    struct Guard {intptr_t value;~Guard(){end_duel(value);}} guard{duel};
    loadReplayDecks(duel,setup);
    QSaveFile out(output);if(!out.open(QIODevice::WriteOnly))throw wire::Error("无法创建录像缓存");
    auto write=[&](const QByteArray& b){if(out.size()+b.size()>64*1024*1024 || out.write(b)!=b.size())throw wire::Error("录像缓存写入失败或超出限制");};
    write("YGEC1\n");const auto meta=QJsonDocument(QJsonObject{{"players",setup.players()},{"chat",setup.chat}}).toJson(QJsonDocument::Compact);write(wire::integer(meta.size()));write(meta);
    int playbackStep=0;QJsonArray decisions;
    QByteArray lastRestrictions;
    auto frame=[&](const QByteArray& b){if((quint8(b[0])!=6 && !b.startsWith(wire::restrictionHeader)) || !playbackStep)++playbackStep;write(wire::integer(b.size()));write(b);};
    QByteArray initial;wire::u8(initial,4);wire::u8(initial,0);wire::u8(initial,(setup.options>>16)&255);wire::u32(initial,setup.lp);wire::u32(initial,setup.lp);
    for(int p:{0,1})for(const auto& deck:decks[p])wire::u16(initial,deck.size());frame(initial);
    QByteArray buffer(2*1024*1024,0);
    auto refreshZone=[&](int p,int l,int flags) {
        const int length=query_field_card(duel,p,l,flags,reinterpret_cast<unsigned char*>(buffer.data()),0);
        if(length<0 || length>buffer.size())throw wire::Error("录像查询长度无效");
        if(length){QByteArray message;wire::u8(message,6);wire::u8(message,p);wire::u8(message,l);message+=buffer.left(length);frame(message);}
    };
    // 初始消息只有张数。抽起手前补齐双方主卡组和额外卡组，区域刷新并入第一步，不改变录像步号。
    for(int p=0;p<2;++p) {
        refreshZone(p,LOCATION_DECK,QUERY_CODE);
        refreshZone(p,LOCATION_EXTRA,QUERY_CODE);
    }
    start_duel(duel,setup.options);checkCore();int response=0,addition=0;bool complete=false,settled=false;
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
            else if(kind!=163 && kind!=164 && kind!=170) {
                if(kind==5) {
                    if(setup.recordedWinner()>=0 && quint8(message.at(1))!=setup.recordedWinner())
                        throw wire::Error("还原结果与录像结算不符");
                    won=settled=true;
                }
                frame(cachedEvent(duel,message));
            }
        }
        if(canQueryField(duel)) {
            for(int p=0;p<2;++p)for(int l:{1,2,4,8,16,32,64})refreshZone(p,l,0x00efffff);
        }
        checkCore();
        const auto restrictions=restrictionSnapshot(duel);
        if(restrictions!=lastRestrictions) {frame(restrictions);lastRestrictions=restrictions;}
        if(won || (result&PROCESSOR_END)){if(response!=responses.size())throw wire::Error("录像结束时仍有未使用的响应");complete=true;break;}
        if(waiting) {
            const int before=addition;
            while(addition<setup.additions.size() && setup.additions[addition].response==response) {
                frame(addOpponentCard(duel,setup.additions[addition++].code));
                if(canQueryField(duel))refreshZone(1,LOCATION_HAND,0x00efffff);
            }
            if(before!=addition && refreshIdleCommand(duel))continue;
            decisions.append(QJsonObject{{"step",playbackStep},{"response",response}});
            if(response==responses.size()){complete=true;break;}
            QByteArray answer(SIZE_RETURN_VALUE,0);const auto& recorded=responses[response++];std::memcpy(answer.data(),recorded.data(),recorded.size());
            set_responseb(duel,reinterpret_cast<unsigned char*>(answer.data()));
        }
    }
    if(!complete || addition!=setup.additions.size())throw wire::Error("录像步骤与记录不一致");
    // 投降、超时等由房间裁定，响应流在询问处结束。仅在完整消费响应后补一次结算。
    const auto reason=setup.room.value("winReason").toInt(-1);
    if(!settled && setup.recordedWinner()>=0 && reason>=0 && reason<=255) {
        QByteArray end;
        wire::u8(end,5);wire::u8(end,setup.recordedWinner());wire::u8(end,reason);
        frame(end);
    }
    if(!out.commit())throw wire::Error("无法保存录像缓存");
    QSaveFile marks(output+".decisions");const auto bytes=QJsonDocument(decisions).toJson(QJsonDocument::Compact);
    if(!marks.open(QIODevice::WriteOnly) || marks.write(bytes)!=bytes.size() || !marks.commit())throw wire::Error("无法保存录像接管位置");
}
}
