#include "replay_events.h"
#include "duel_state.h"
#include <QCryptographicHash>
#include <QJsonDocument>
#include <zstd.h>

namespace sidera {
namespace {
constexpr int streamLimit=512*1024,frameLimit=16384,messageLimit=2048;
constexpr int magicSize=8,digestSize=32,footerSize=4+magicSize;
enum class Action { Keep, Skip, Invalid };
Action classify(const QByteArray& b) {
    if(b.isEmpty())return Action::Invalid;
    switch(quint8(b[0])) {
    // 响应请求、候选、等待、区域查询、脚本文本不属于对局回放。
    case 1:case 3:case 6:case 7:case 10:case 11:case 12:case 13:case 14:case 15:
    case 16:case 18:case 19:case 20:case 22:case 23:case 24:case 25:case 26:
    case 132:case 140:case 141:case 142:case 143:case 163:case 164:case 170:
        return Action::Skip;
    case 2:
        if(b.size()!=7)return Action::Invalid;
        switch(quint8(b[1])) {
        case 4:case 6:case 7:case 8:case 9:case 10:case 11:return Action::Keep;
        default:return Action::Skip;
        }
    case 31:
        // MSG_CONFIRM_CARDS 指向主卡组时由服务器私发，不能当成公开明牌。
        if(b.size()<4 || b.size()!=4+7*quint8(b[3]))return Action::Invalid;
        for(int i=9;i<b.size();i+=7)if(b[i]==1)return Action::Skip;
        return Action::Keep;
    case 4:case 5:case 30:case 32:case 33:case 34:case 35:case 36:case 37:case 38:case 39:
    case 40:case 41:case 42:case 50:case 53:case 54:case 55:case 56:
    case 60:case 61:case 62:case 63:case 64:case 65:case 70:case 71:case 72:case 73:
    case 74:case 75:case 76:case 80:case 81:case 83:case 90:case 91:case 92:case 93:
    case 94:case 95:case 96:case 97:case 100:case 101:case 102:case 110:case 111:
    case 112:case 113:case 114:case 120:case 130:case 131:case 133:case 160:case 161:case 165:
        return Action::Keep;
    default:return Action::Invalid; // 包含重连/中途观战的场面快照 MSG_RELOAD_FIELD。
    }
}

bool practiceSource(const ReplaySetup& setup) {
    return setup.practice || setup.room["source"].toString()=="takeover";
}

// 0 是文件内的公开数值记录，绝不接收网络上同编号的消息。仅提取场上表侧卡的
// 卡名变化、类型、等级/阶级、属性/种族、攻守、状态、刻度和连接信息。
constexpr quint32 publicFields=0xe80ffcu;
QList<QByteArray> fieldChanges(const QByteArray& message,bool spectator) {
    QList<QByteArray> changes;
    wire::Reader input(message);
    const bool single=input.u8()==7;
    const int p=input.u8(),zone=input.u8();
    const bool hideHand=spectator && zone==2;
    if(p>1 || (!hideHand && zone!=4 && zone!=8))return {};
    const int maxSlots=hideHand?256:zone==4?7:8;
    int slot=single?input.u8():0;
    for(;input.left();++slot) {
        const auto size=input.u32();
        if(size<4 || size>quint32(input.left()+4) || slot>=maxSlots)return {};
        wire::Reader data(input.take(size-4));
        if(single)input.end();
        if(size==4)continue;
        const auto flags=data.u32()&~0x100000u;
        if(hideHand) {
            // 观战者短暂看到手牌发动后，服务端会主动抹去该身份。只记录清除，不抄录手牌数据。
            if(!flags || ((flags&1) && !(data.u32()&0x7fffffffu))) {
                QByteArray clear(1,0);wire::u8(clear,p);wire::u8(clear,zone);wire::u8(clear,slot);
                changes.append(clear);
            }
            continue;
        }
        if((flags&~0xefffffu) || (flags&3)!=3 || !(flags&publicFields))continue;
        const auto code=data.u32()&0x7fffffffu,where=data.u32();
        const auto pos=(where>>24)&15;
        if(!code || (pos!=1 && pos!=4) || (where&0xffffffu)!=quint32(p|(zone<<8)|(slot<<16)))continue;
        QByteArray field(1,0);
        wire::u8(field,p);wire::u8(field,zone);wire::u8(field,slot);
        wire::u32(field,code);wire::u32(field,flags&publicFields);
        for(quint32 bit=4;bit<=0x800000;bit<<=1)if(flags&bit) {
            if(bit==0x8000 || bit==0x10000 || bit==0x20000) {
                const auto count=data.u32();
                if(count>255)return {};
                data.skip(4*count);
                continue;
            }
            auto value=data.u32();
            if(bit==0x80000)value&=0x4000009u;
            if(publicFields&bit)wire::u32(field,value);
            if(bit==0x800000)wire::u32(field,data.u32());
        }
        data.end();
        changes.append(field);
    }
    return changes;
}

QByteArray fieldRefresh(const QByteArray& field,const DuelState& state,bool spectator) {
    wire::Reader r(field);r.skip(1);
    const int p=r.u8(),zone=r.u8(),slot=r.u8();
    if(p>1 || (zone!=4 && zone!=8 && !(spectator && zone==2)))return {};
    const auto card=state.card(state.instanceAt(p,zone,slot));
    if(card.value("faceDown").toBool() || !card.value("code").toUInt())return {};
    quint32 flags=0;
    if(zone==2)r.end(); // 既无卡号也无数值，且先前确有明牌。
    else {
        const auto code=r.u32();flags=r.u32();
        if(!flags || (flags&~publicFields) || card.value("code").toUInt()!=code)return {};
    }
    // 位置、卡号来自原动作，不从刷新反推。空记录跳过不受影响的格子，播放时并入上一步。
    QByteArray message(1,6);wire::u8(message,p);wire::u8(message,zone);
    for(int i=0;i<slot;++i)wire::u32(message,4);
    wire::u32(message,r.left()+8);wire::u32(message,flags);
    message+=r.take(r.left());
    return message;
}

// 先核对本局起手。只有实际收到非零卡号时才与标准牌表比对，不从牌表反填未知帧。
enum class Mode { Opening, Save, Playback };
bool validate(const QByteArray& frames,const ReplaySetup& setup,Mode mode,QByteArray& output,int* winner=nullptr) {
    if(frames.isEmpty() || frames.size()>streamLimit)return false;
    try {
        wire::Reader input(frames);
        DuelState state;
        int count=0,drawn[2]{};
        bool turn=false,won=false;
        while(input.left()) {
            const auto size=input.u32();
            if(!size || size>messageLimit || ++count>frameLimit || won)return false;
            const auto b=input.take(size);
            if(b[0]==0 && count>1 && mode!=Mode::Opening) {
                const auto update=fieldRefresh(b,state,setup.room["spectator"].toBool());
                if(update.isEmpty()) {
                    if(mode==Mode::Save)continue;
                    return false;
                }
                state.apply(update);
                const auto& record=mode==Mode::Save?b:update;
                wire::u32(output,record.size());output+=record;
                continue;
            }
            if(classify(b)!=Action::Keep)return false;
            const int kind=quint8(b[0]);
            if((kind==161 && !setup.tag) || (count==1)!=(kind==4))return false;
            if(kind==4) {
                wire::Reader start(b);
                start.skip(1);
                if(start.u8()!=0 || start.u8()!=((setup.options>>16)&255)
                   || start.i32()!=setup.lp || start.i32()!=setup.lp)return false;
                for(int p:{0,1})for(const auto& deck:setup.decks[p])
                    if(start.u16()!=deck.size())return false;
                start.end();
            } else if(kind==90 && !turn) {
                wire::Reader draw(b);
                draw.skip(1);
                const int seat=draw.u8(),n=draw.u8();
                if(seat>1 || drawn[seat]+n>setup.openingCount(seat))return false;
                const auto& deck=setup.decks[seat][0];
                for(int i=0;i<n;++i) {
                    const auto code=draw.u32()&0x7fffffffu;
                    const auto index=deck.size()-1-drawn[seat]++;
                    if(index<0 || (code && code!=deck[index]))return false;
                }
                draw.end();
            } else if(kind==40 && !turn) {
                for(int p:{0,1})if(drawn[p]!=setup.openingCount(p))return false;
                if(mode==Mode::Opening)return true;
                turn=true;
            } else if(kind==5) {
                if(b.size()!=3 || quint8(b[1])>2 || !turn)return false;
                if(setup.room["winner"].toInt(quint8(b[1]))!=quint8(b[1])
                    || setup.room["winReason"].toInt(quint8(b[2]))!=quint8(b[2]))return false;
                won=true;
            }
            if(mode!=Mode::Opening) {
                state.apply(b); // 严格消费整帧，拒绝越界位置、未知字段和非法状态转换。
                wire::u32(output,b.size());output+=b;
            }
        }
        if(winner && won)*winner=state.winner;
        return mode==Mode::Opening || (turn && (won || practiceSource(setup)));
    } catch(const wire::Error&) {return false;}
}

QByteArray digest(QByteArrayView base,QByteArrayView packed) {
    QCryptographicHash hash(QCryptographicHash::Sha256);
    hash.addData(base);hash.addData(packed);
    return hash.result();
}
}

void ReplayEvents::record(QByteArray b) {
    if(ended_)return;
    if(!b.isEmpty() && (b[0]==6 || b[0]==7)) {
        try {
            const auto changes=fieldChanges(b,spectator_);
            for(const auto& change:changes)append(change);
        } catch(const wire::Error&) {} // 非法查询不能带入事件流。
        return;
    }
    const auto action=classify(b);
    if(action==Action::Skip)return;
    if(action==Action::Invalid){interrupt();return;}
    if(b[0]==4) {
        if(b.size()!=19 || (quint8(b[1])&~0x11)){interrupt();return;}
        spectator_=bool(b[1]&0x10);
        b[1]=0; // 只去掉接收者座次。后续事件一直按核心先后攻编号，回放自行切换视角。
    }
    append(b);
}

void ReplayEvents::append(const QByteArray& b) {
    if(ended_)return;
    if(b.size()>messageLimit || ++count_>frameLimit || frames_.size()+4+b.size()>streamLimit
       || ((count_==1)!=(b[0]==4))) {interrupt();return;}
    wire::u32(frames_,b.size());frames_+=b;
    // 中途重连或超限后仍需配对聊天，仅保留已知开局凭据，绝不再补录后续事件。
    if(!practice_ && !turn_ && (b[0]==4 || b[0]==90 || b[0]==40) && opening_.size()+4+b.size()<=4096) {
        wire::u32(opening_,b.size());opening_+=b;
    }
    if(b[0]==40)turn_=true;
    ended_=b[0]==5;
}

bool ReplayEvents::appendPractice(const QByteArray& cache) {
    try {
        if(cache.size()>64*1024*1024)throw wire::Error("练习缓存过大");
        wire::Reader input(cache);
        const auto magic=input.take(6);
        if(magic=="YQPR1\n") {*this={};practice_=true;}
        else if(magic!="YQPD1\n" || !practice_ || frames_.isEmpty() || ended_)throw wire::Error("练习增量不连续");
        int n=0;
        while(input.left()) {
            const auto size=input.u32();
            if(!size || size>2*1024*1024+4 || ++n>200000)throw wire::Error("练习帧无效");
            auto b=input.take(size);
            if(b.startsWith(wire::restrictionHeader))continue;
            if(b.size()>=3 && b[0]==90 && b.size()==11+4*quint8(b[2]) && b.mid(b.size()-8,4)=="DSRC")
                b.chop(8);
            record(b);
        }
        if(!frames_.isEmpty())return true;
    } catch(const wire::Error&) {}
    *this={};return false;
}

bool ReplayEvents::matchesOpening(const ReplaySetup& setup) const {
    QByteArray unused;
    return validate(opening_,setup,Mode::Opening,unused);
}

QByteArray attachReplayEvents(const QByteArray& replay,const ReplayEvents& events) {
    if(replay.size()>replayFileLimit || events.frames_.isEmpty() || (!events.practice_ && !events.complete()))return replay;
    try {
        auto base=replay.startsWith("SYPR1\n")?replay:compressedReplay(replay);
        const auto setup=parseReplaySetup(base);
        QByteArray frames;
        if(setup.metadataOffset-setup.bodyEnd>8 || events.practice_!=practiceSource(setup)
            || !validate(events.frames_,setup,Mode::Save,frames))return replay;
        if(setup.practice) {
            // SYPR1 内层为未压缩 YRP1，借用原本全零的 8 字节压缩属性标记可选尾段。
            const auto props=10+setup.additions.size()*8+24;
            if(base.mid(props,magicSize)!=QByteArray(magicSize,0))return replay;
            base.replace(props,magicSize,replayEventMagic);
        }
        QByteArray packed(ZSTD_compressBound(frames.size()),Qt::Uninitialized);
        const auto size=ZSTD_compress(packed.data(),packed.size(),frames.constData(),frames.size(),3);
        if(ZSTD_isError(size) || size>streamLimit)return replay;
        packed.truncate(size);
        const auto prefix=base.first(setup.metadataOffset);
        const auto section=replayEventMagic+packed+digest(prefix,packed);
        const auto bytes=prefix+section+wire::integer(section.size())+replayEventMagic+base.mid(setup.metadataOffset);
        if(bytes.size()<=replayFileLimit)return bytes;
    } catch(const wire::Error&) {}
    return replay;
}

static QByteArray validatedEvents(const ReplaySetup& setup,const QByteArray& bytes,int* winner=nullptr) {
    try {
        const auto end=setup.metadataOffset;
        if(end-setup.bodyEnd<footerSize || bytes.mid(end-magicSize,magicSize)!=replayEventMagic)return {};
        const auto length=qFromLittleEndian<quint32>(bytes.constData()+end-footerSize);
        if(length<=magicSize+digestSize || length>streamLimit+magicSize+digestSize)return {};
        const auto begin=end-footerSize-length;
        if(begin<setup.bodyEnd || begin-setup.bodyEnd>8 || bytes.mid(begin,magicSize)!=replayEventMagic)return {};
        const auto packed=bytes.mid(begin+magicSize,length-magicSize-digestSize);
        if(digest(QByteArrayView(bytes).first(begin),packed)!=bytes.mid(end-footerSize-digestSize,digestSize))return {};
        // 仅解一个带确定长度的 Zstd 帧，固定输出上限，拒绝拼接、截短或伪造长度。
        const auto size=ZSTD_getFrameContentSize(packed.constData(),packed.size());
        if(!size || size>streamLimit || ZSTD_findFrameCompressedSize(packed.constData(),packed.size())!=size_t(packed.size()))return {};
        QByteArray events(size,Qt::Uninitialized);
        QByteArray frames;
        if(ZSTD_decompress(events.data(),events.size(),packed.constData(),packed.size())!=size
            || !validate(events,setup,Mode::Playback,frames,winner))return {};
        if(winner)return {};
        const auto metadata=QJsonDocument(QJsonObject{{"players",setup.players()},{"chat",setup.chat}})
            .toJson(QJsonDocument::Compact);
        return "YGEC1\n"+wire::integer(metadata.size())+metadata+frames;
    } catch(const wire::Error&) {return {};}
}
int replayEventWinner(const ReplaySetup& setup,const QByteArray& bytes) {
    int winner=-1;
    validatedEvents(setup,bytes,&winner);
    return winner;
}
QByteArray replayEventCache(const QString& file) {
    try {
        QByteArray bytes;
        const auto setup=readReplaySetup(file,&bytes);
        return validatedEvents(setup,bytes);
    } catch(const wire::Error&) {return {};}
}
}
