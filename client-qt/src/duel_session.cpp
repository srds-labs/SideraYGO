#include "duel_session.h"
#include <QFile>
#include <QSaveFile>
#include <QDateTime>
#include <QTextStream>
#include <QUrl>
#include <QSet>
#include <QRegularExpression>
#include <algorithm>

namespace sidera {
using wire::Reader;
using wire::Error;
namespace {
// 原版 strings.conf 使用 %ls。按顺序替换字符串占位符，不把卡名当成格式串。
QString formatQuestion(const QString& pattern, const QStringList& values) {
    QString result; int at=0;
    static const QRegularExpression placeholder(QStringLiteral("%ls|%[du]"));
    for(const auto& value:values) {
        const auto match=placeholder.match(pattern,at);
        if(!match.hasMatch()) break;
        result+=pattern.mid(at,match.capturedStart()-at)+value; at=int(match.capturedEnd());
    }
    return result+pattern.mid(at);
}
int locationString(int location,int sequence) {
    if(location==8) return sequence<5?1003:sequence==5?1008:1009;
    for(int i=0;i<8;++i) if(location==(1<<i)) return 1000+i;
    return 0;
}
}
DuelSession::DuelSession(QObject* parent):QObject(parent) {
    replayTimer_.setSingleShot(true);
    replayTimer_.setTimerType(Qt::PreciseTimer);
    connect(&replayTimer_,&QTimer::timeout,this,&DuelSession::stepReplay);
    presentationTimer_.setSingleShot(true);
    presentationTimer_.setTimerType(Qt::PreciseTimer);
    connect(&presentationTimer_,&QTimer::timeout,this,&DuelSession::drainPresentation);
    clockTimer_.setInterval(1000);
    connect(&clockTimer_,&QTimer::timeout,this,[this]{if(active_ && timePlayer_>=0 && timeLeft_[timePlayer_]>0){--timeLeft_[timePlayer_];emit changed();}});
    timeout_.setSingleShot(true); timeout_.setInterval(10000);
    socket_.setReadBufferSize(131074);
    connect(&timeout_,&QTimer::timeout,this,[this]{fail(QStringLiteral("连接或入房超时"));});
    connect(&socket_,&QTcpSocket::connected,this,[this]{
        try {
            QByteArray external(4,'\0'); external+=wire::utf16(address_,int(address_.size())+1);
            send(0x17,external);
            send(0x10,wire::utf16(nickname_,20));
            if(!createPacket_.isEmpty()) {
                send(0x11,createPacket_);createPacket_.clear();password_.clear();
            } else {
                QByteArray join; wire::u16(join,quint16(version_)); join.append(6,'\0'); join+=wire::utf16(password_,20);
                password_.clear(); send(0x12,join);
            }
            status_=QStringLiteral("已连接，正在加入房间"); emit changed();
        } catch(const Error& e) { fail(QString::fromUtf8(e.what())); }
    });
    connect(&socket_,&QTcpSocket::readyRead,this,&DuelSession::receive);
    connect(&socket_,&QTcpSocket::errorOccurred,this,[this](QAbstractSocket::SocketError){
        if(active_) fail(QStringLiteral("连接失败：%1").arg(socket_.errorString()));
    });
    connect(&socket_,&QTcpSocket::disconnected,this,[this]{
        presentationTimer_.stop();pendingPresentation_.clear();
        timeout_.stop(); active_=joined_=inDuel_=ready_=siding_=sideSubmitted_=false;createPacket_.clear(); password_.clear(); clearRequest();
        if(error_.isEmpty()) status_=QStringLiteral("连接已断开");
        emit changed();
    });
}
DuelSession::~DuelSession() {
    // socket_ 最后析构；先停掉回调，避免断线信号访问已析构的 request_ 等成员。
    timeout_.stop();
    QObject::disconnect(&socket_,nullptr,this,nullptr);
    socket_.abort();
}
void DuelSession::setChainMode(int mode) {
    if(mode<0 || mode>3 || mode==chainMode_) return;
    chainMode_=mode;emit changed();
}
bool DuelSession::join(const QString& address,int port,const QString& nickname,const QString& password,bool spectate,int version) {
    if(active_) return false;
    try {
        if(address.trimmed().isEmpty() || address.size()>255 || address.contains(QChar(0)) || port<1 || port>65535 || version<1 || version>65535)
            throw Error("服务器地址、端口或协议版本无效");
        if(nickname.trimmed().isEmpty()) throw Error("请输入昵称");
        wire::utf16(nickname,20); wire::utf16(password,20);
    } catch(const Error& e) { error_=QString::fromUtf8(e.what()); emit changed(); return false; }
    socket_.abort(); incoming_.clear(); state_=DuelState{}; chatSeatSwap_=0; pendingOverlayMoves_.clear(); clearRequest(); messages_.clear(); chatMessages_.clear(); chatEntries_.clear(); lastPrompt_.clear();
    presentationTimer_.stop();pendingPresentation_.clear();
    clockTimer_.stop();timeLimit_=0;timePlayer_=-1;timeLeft_[0]=timeLeft_[1]=0;
    gameNumber_=0;matchWins_[0]=matchWins_[1]=matchDraws_=0;
    siding_=sideSubmitted_=false;deck_={};matchDeck_={};pendingDeck_={};createPacket_.clear();
    waiting_=false;
    eventText_.clear();selectionHint_=0;summoning_=false;chainCode_=0;
    for(int i=0;i<4;++i) {names_[i].clear(); readiness_[i]=false;}
    address_=address.trimmed(); nickname_=nickname; password_=password; version_=version;
    active_=true; joined_=inDuel_=host_=ready_=deckSent_=false; seat_=7; watchers_=0; wantObserver_=spectate;
    error_.clear(); status_=QStringLiteral("正在连接");
    timeout_.start(); socket_.connectToHost(address_,quint16(port)); emit stateChanged(); emit changed(); return true;
}
void DuelSession::send(quint8 op,const QByteArray& body) {
    if(practiceMode_) {if(op==1)emit practiceResponse(body,!request_.isEmpty());return;}
    if(socket_.state()!=QAbstractSocket::ConnectedState) return;
    const auto bytes=wire::packet(op,body);
    if(socket_.write(bytes)!=bytes.size()) {fail(QStringLiteral("发送失败")); return;}
    if(op==1)timePlayer_=-1;
    // 不向调试接口暴露入房参数和可能含认证信息的昵称。
    if(op!=0x10 && op!=0x11 && op!=0x12) emit packetSent(op,body);
}
bool DuelSession::surrender() {
    if(!active_ || !joined_ || !inDuel_ || observer() || state_.winner>=0) return false;
    send(0x14);return true;
}
bool DuelSession::answerCounters(int serial,const QVariantList& amounts) {
    if(!active_ || request_.isEmpty() || serial!=serial_ || requestMessage_!=22) return false;
    const auto options=request_["options"].toList();
    if(amounts.size()!=options.size()) return false;
    QByteArray response;int sum=0;
    for(int i=0;i<amounts.size();++i) {
        bool ok=false;const int amount=amounts[i].toInt(&ok);
        if(!ok || amount<0 || amount>options[i].toMap()["available"].toInt()) return false;
        sum+=amount;wire::u16(response,amount);
    }
    if(sum!=request_["counterRequired"].toInt() || response.size()>256) return false;
    send(responseOpcode_,response);timePlayer_=-1;clearRequest();emit changed();return true;
}
bool DuelSession::declareCard(int serial,quint32 code) {
    if(!active_ || request_.isEmpty() || serial!=serial_ || requestMessage_!=142
       || !declarable || !declarable(code,request_["opcodes"].toList())) return false;
    send(responseOpcode_,wire::integer(qint32(code)));timePlayer_=-1;clearRequest();emit changed();return true;
}
void DuelSession::leave() {
    practiceMode_=false;practiceFrames_=0;
    replayTimer_.stop();replayMode_=replayPlaying_=false;replaySteps_.clear();replayTurnStarts_.clear();replayPosition_=0;emit replayReset();
    presentationTimer_.stop();pendingPresentation_.clear();
    active_=false; send(0x13); socket_.flush(); socket_.disconnectFromHost(); timeout_.stop();
    joined_=inDuel_=ready_=siding_=sideSubmitted_=false; password_.clear();createPacket_.clear(); clearRequest(); status_=QStringLiteral("已离开房间"); emit changed();
}
bool DuelSession::sendChat(const QString& message) {
    if(!active_ || !joined_ || message.trimmed().isEmpty() || message.size()>255 || message.contains(QChar(0))) return false;
    // 原版 CTOS_CHAT：UTF-16LE 文本和一个结尾空字符；显示等待服务器回送。
    send(0x16,wire::utf16(message,int(message.size())+1));
    return active_;
}
void DuelSession::fail(const QString& message) {
    presentationTimer_.stop();pendingPresentation_.clear();
    error_=message; status_=QStringLiteral("连接已停止"); active_=joined_=inDuel_=ready_=siding_=sideSubmitted_=false;createPacket_.clear();
    password_.clear(); timeout_.stop(); clearRequest(); socket_.abort(); emit changed();
}
void DuelSession::log(const QString& message) { messages_.append(message); while(messages_.size()>500) messages_.removeFirst(); }
void DuelSession::receive() {
    incoming_+=socket_.readAll();
    try {
        while(active_ && incoming_.size()>=2) {
            const auto size=qFromLittleEndian<quint16>(incoming_.constData());
            if(!size) throw Error("收到空网络帧");
            if(incoming_.size()<size+2) break;
            const auto data=incoming_.mid(2,size); incoming_.remove(0,size+2);
            const quint8 op=quint8(data[0]);
            // 聊天不等动画：先后攻/换备的身份变化也必须在收包时生效。
            if(op==1 && data.size()>1 && quint8(data[1])==4) {
                DuelState startState;
                startState.apply(data.mid(1)); // 先验证完整 MSG_START，再接受编号映射。
                chatSeatSwap_=startState.perspectivePlayer^(seat_==1?1:0);
            } else if(op==7 || op==8) {
                Reader(data.mid(1)).end();
                chatSeatSwap_=0;
            }
            // 决斗场面和输入请求按原版播放顺序串行；聊天、计时确认等网络控制不等待动画。
            const bool ordered=op==1 || (op>=3 && op<=8) || op==0x15 || op==0x16;
            if(ordered && ((presentationEnabled_ && presentationTimer_.isActive()) || request_.value("localOnly").toBool() || !pendingPresentation_.isEmpty())) {
                if(pendingPresentation_.size()>=4096) throw Error("待播放决斗消息过多");
                pendingPresentation_.append({op,data.mid(1)});
            } else handle(op,data.mid(1));
        }
        if(incoming_.size()>65537) throw Error("网络缓冲区超过限制");
    } catch(const Error& e) {fail(QString::fromUtf8(e.what()));}
}
void DuelSession::drainPresentation() {
    try {
        while(active_ && !presentationTimer_.isActive() && !request_.value("localOnly").toBool() && !pendingPresentation_.isEmpty()) {
            const auto next=pendingPresentation_.takeFirst();handle(next.first,next.second);
        }
    } catch(const Error& e) {fail(QString::fromUtf8(e.what()));}
}
QVariantList DuelSession::players() const {
    QVariantList result;
    for(int i=0;i<(roomMode_==2?4:2);++i) result.append(QVariantMap{{"name",names_[i]},{"ready",readiness_[i]},{"seat",i},{"self",seat_==i}});
    return result;
}
QVariantMap DuelSession::info() const {
    auto data=state_.info();
    data.insert("gameNumber",gameNumber_);
    data.insert("match",roomMode_==1);data.insert("ownWins",matchWins_[0]);data.insert("opponentWins",matchWins_[1]);data.insert("draws",matchDraws_);
    // 先后攻会交换 core 玩家编号；房间昵称仍按入房座位排列。
    // 观战 MSG_START 的 0x10/0x11 已将场面转为房间 0 号玩家的视角。
    const int ownSeat=replayMode_?replayPerspective_:seat_==1?1:0;
    data.insert("ownName",names_[ownSeat]); data.insert("opponentName",names_[ownSeat^1]);
    data.insert("watchers",watchers_);data.insert("timeLimit",timeLimit_);
    data.insert("timePlayer",timePlayer_<0?-1:timePlayer_^state_.perspectivePlayer);
    data.insert("drawSingleChain",drawSingleChain);data.insert("quickAnimation",quickAnimation);
    data.insert("waiting",waiting_);
    data.insert("ownTime",timeLeft_[state_.perspectivePlayer]);data.insert("opponentTime",timeLeft_[state_.perspectivePlayer^1]);return data;
}
void DuelSession::setObserver(bool value) {if(joined_&&!inDuel_&&!siding_&&gameNumber_==0) send(value?0x21:0x20);}
void DuelSession::setReady(bool value) {
    if(!joined_||inDuel_||siding_||gameNumber_>0||observer()) return;
    if(value&&!deckSent_) {error_=QStringLiteral("请先选择并提交卡组"); emit changed(); return;}
    send(value?0x22:0x23);
}
void DuelSession::startDuel() {if(joined_&&host_&&!inDuel_&&!siding_&&gameNumber_==0&&readiness_[0]&&readiness_[1]) send(0x25);}
bool DuelSession::submitDeck(const QUrl& url) {
    DeckList next;
    const auto file=url.isLocalFile()?url:QUrl::fromLocalFile(url.toString());
    if(!DeckList::read(file,next,error_)) {emit changed();return false;}
    if(!submitDeckData(next.data()))return false;
    emit deckSubmitted(file);
    return true;
}
bool DuelSession::submitDeckData(const QVariantMap& data) {
    if(!joined_ || inDuel_ || observer() || ready_ || sideSubmitted_ || (gameNumber_>0 && !siding_))return false;
    DeckList next;
    if(!DeckList::fromData(data,next,error_)) {emit changed();return false;}
    error_=next.validate(siding_?&matchDeck_:nullptr);
    if(error_.isEmpty() && cardType) for(int z=0;z<3;++z)for(auto id:next.zones[z]) {
        const auto type=cardType(id);const bool extra=type&(0x40|0x2000|0x800000|0x4000000);
        if((type&0x4000) || (type && z<2 && extra!=(z==1)))error_=QStringLiteral("卡片所属主卡组／额外区域不正确，或包含衍生物。");
    }
    if(!error_.isEmpty()) {emit changed();return false;}
    QByteArray bytes;wire::u32(bytes,quint32(next.zones[0].size()+next.zones[1].size()));wire::u32(bytes,quint32(next.zones[2].size()));
    for(const auto& zone:next.zones)for(auto id:zone)wire::u32(bytes,id);
    send(2,bytes);if(!active_)return false;
    if(siding_) {pendingDeck_=next;sideSubmitted_=true;status_=QStringLiteral("换备已提交，等待服务器确认");}
    else {deck_=matchDeck_=next;deckSent_=true;log(QStringLiteral("已提交卡组：主卡组 %1 / 额外 %2 / 副卡组 %3").arg(next.zones[0].size()).arg(next.zones[1].size()).arg(next.zones[2].size()));}
    emit changed();return true;
}
bool DuelSession::createRoom(const QString& address,int port,const QString& nickname,const QString& roomName,const QString& password,const QVariantMap& settings) {
    if(active_)return false;
    try {
        const int mode=settings.value("mode",0).toInt(),rule=settings.value("rule",4).toInt();
        const int lp=settings.value("lp",8000).toInt(),hand=settings.value("hand",5).toInt(),draw=settings.value("draw",1).toInt(),time=settings.value("time",180).toInt();
        if(mode<0 || mode>1 || rule<0 || rule>5 || lp<1 || hand<0 || hand>60 || draw<0 || draw>60 || time<0 || time>65535)throw Error("建房参数超出范围");
        QByteArray data;wire::u32(data,settings.value("banlist",0).toUInt());wire::u8(data,rule);wire::u8(data,mode);wire::u8(data,5);
        wire::u8(data,settings.value("noCheck",false).toBool());wire::u8(data,settings.value("noShuffle",false).toBool());data.append(3,'\0');
        wire::u32(data,lp);wire::u8(data,hand);wire::u8(data,draw);wire::u16(data,time);
        data+=wire::utf16(roomName,20);data+=wire::utf16(password,20);
        if(!join(address,port,nickname,password,false))return false;
        createPacket_=data;return true;
    } catch(const Error& e) {error_=QString::fromUtf8(e.what());emit changed();return false;}
}
void DuelSession::kickPlayer(int seat) {
    if(joined_ && host_ && !inDuel_ && !siding_ && gameNumber_==0 && seat>=0 && seat<2 && seat!=seat_ && !names_[seat].isEmpty())send(0x24,QByteArray(1,char(seat)));
}
QVariantList DuelSession::replays() const {
    QVariantList result;for(int i=0;i<replays_.size();++i)result.append(QVariantMap{{"index",i},{"id",replays_[i].id},{"title",replays_[i].title},{"saved",replays_[i].saved}});return result;
}
int DuelSession::unsavedReplayCount() const {
    return int(std::count_if(replays_.cbegin(),replays_.cend(),[](const ReplayEntry& entry){return !entry.saved;}));
}
bool DuelSession::saveReplay(int index,const QUrl& url) {
    if(index<0 || index>=replays_.size() || !url.isLocalFile())return false;
    QSaveFile file(url.toLocalFile());const auto& bytes=replays_[index].bytes;
    if(!file.open(QIODevice::WriteOnly) || file.write(bytes)!=bytes.size() || !file.commit()) {
        error_=QStringLiteral("录像保存失败：%1").arg(file.errorString());emit changed();return false;
    }
    replays_[index].saved=true;error_.clear();log(QStringLiteral("录像已保存"));emit replaySaved(url);emit changed();return true;
}
bool DuelSession::saveReplayById(quint64 id,const QUrl& url) {
    for(int i=0;i<replays_.size();++i)if(replays_[i].id==id)return saveReplay(i,url);
    // 文件对话框打开期间列表可能淘汰旧记录，不能用旧行号保存另一局。
    error_=QStringLiteral("这份录像已不在列表中，请重新选择。");emit changed();return false;
}
void DuelSession::handle(quint8 op,const QByteArray& body) {
    Reader r(body);
    switch(op) {
    case 0x12: {
        r.u32(); r.u8(); roomMode_=r.u8(); r.skip(12); timeLimit_=r.u16();r.end();
        timeLeft_[0]=timeLeft_[1]=timeLimit_;timePlayer_=-1;
        if(roomMode_==2) throw Error("当前接入版本暂不支持双打房间");
        joined_=true; timeout_.stop(); status_=QStringLiteral("已加入房间");
        if(wantObserver_) send(0x21);
        break;
    }
    case 0x13: {int type=r.u8(); r.end(); seat_=type&15; host_=(type&0xf0)!=0; ready_=false; break;}
    case 0x20: {auto n=wire::text(r.take(40)); int seat=r.u8(); r.end(); if(seat>=4) throw Error("房间座位无效"); names_[seat]=n;emit soundRequested("playerenter");break;}
    case 0x21: {
        int value=r.u8(); r.end(); int seat=value>>4,change=value&15;
        if(seat>=4) throw Error("房间座位无效");
        if(change==9||change==10) {readiness_[seat]=change==9; if(seat==seat_) ready_=change==9;}
        else if(change==8||change==11) {names_[seat].clear(); readiness_[seat]=false;}
        else if(change<4) {names_[change]=names_[seat]; names_[seat].clear(); readiness_[seat]=false;}
        break;
    }
    case 0x22: watchers_=r.u16(); r.end(); break;
    case 0x15: r.end(); if(siding_ && sideSubmitted_)deck_=pendingDeck_;siding_=sideSubmitted_=false; inDuel_=true; ready_=false; status_=observer()?QStringLiteral("正在观战"):QStringLiteral("对战进行中"); clearRequest(); break;
    case 0x16: r.end(); inDuel_=false;timePlayer_=-1;clockTimer_.stop();status_=QStringLiteral("对局已结束");clearRequest();break;
    case 0x18: {int player=r.u8();r.u8();const int remaining=r.u16();r.end();
        if(player>1)throw Error("计时玩家编号无效");timePlayer_=player;timeLeft_[player]=remaining;clockTimer_.start();
        if(!observer()&&player==state_.perspectivePlayer)send(0x15);break;}
    case 0x19: {
        const int player=r.u16();
        // 开局后聊天使用 core 编号；昵称仍按房间座位保存，需还原先后攻交换。
        const int authorSeat=player<2 ? player^chatSeatSwap_ : player;
        const auto author=authorSeat<4&&!names_[authorSeat].isEmpty()?names_[authorSeat]:player<8?QStringLiteral("观战者"):QStringLiteral("系统");
        const auto text=wire::text(r.take(r.left()));
        const bool isPlayer=authorSeat<4;
        const bool own=isPlayer&&authorSeat==(seat_==1?1:0);
        const auto side=isPlayer?(own?QStringLiteral("own"):QStringLiteral("opponent"))
            :player<8?QStringLiteral("observer"):QStringLiteral("system");
        const auto role=isPlayer?(observer()?QStringLiteral("玩家 %1").arg(authorSeat+1)
            :own?QStringLiteral("我方"):QStringLiteral("对方"))
            :player<8?QStringLiteral("观战"):QStringLiteral("系统");
        // 保留发送者身份，不从昵称或正文反推；同名玩家也能正确区分。
        chatEntries_.append(QVariantMap{{"author",author},{"text",text},{"side",side},{"role",role},
            {"self",isPlayer&&!observer()&&authorSeat==seat_},{"seat",authorSeat}});
        chatMessages_.append(QStringLiteral("%1：%2").arg(author,text));
        while(chatMessages_.size()>100) chatMessages_.removeFirst();
        while(chatEntries_.size()>100) chatEntries_.removeFirst();
        emit soundRequested("chatmessage");
        break;
    }
    case 0x02: {
        int kind=r.u8(); r.skip(3); auto value=r.u32(); r.end();
        if(kind==4) {fail(QStringLiteral("服务器要求协议版本 0x%1，请核对客户端版本后重新连接").arg(value,4,16,QChar('0')));return;}
        if(kind==1) {fail(QStringLiteral("服务器拒绝入房（错误 %1）").arg(value));return;}
        if(kind==3) {sideSubmitted_=false;error_=QStringLiteral("服务器拒绝换备，请检查卡片与各区域张数后重新提交。");}
        else error_=QStringLiteral("服务器校验失败：类型 %1，代码 %2").arg(kind).arg(value); ready_=false; break;
    }
    case 3: case 4: {
        r.end(); clearRequest(); responseOpcode_=op; requestMessage_=0;
        QVariantList options;
        if(op==3) for(int i=1;i<=3;++i) options.append(option(QStringList{QStringLiteral("剪刀"),QStringLiteral("石头"),QStringLiteral("布")}[i-1],QByteArray(1,char(i))));
        else {options.append(option(QStringLiteral("先攻"),QByteArray(1,1)));options.append(option(QStringLiteral("后攻"),QByteArray(1,0)));}
        publishRequest(op==3?QStringLiteral("选择猜拳"):QStringLiteral("选择先后攻"),options,1,1,false,op==3?"rps":"turnOrder"); break;
    }
    case 1: {
        if(body.isEmpty()) throw Error("决斗消息为空");
        const int msg=quint8(body[0]);
        if(msg==1) { if(lastPrompt_.isEmpty()) throw Error("无法恢复服务器重试请求"); prompt(lastPrompt_); log(QStringLiteral("服务器拒绝了上次响应，请重新选择")); }
        else if(!prompt(body)) {
            const auto before=state_;
            state_.cardType=cardType;
            try {state_.apply(body);} catch(const Error& e) {throw Error(QString("决斗消息 %1：%2").arg(msg).arg(QString::fromUtf8(e.what())).toUtf8().constData());}
            if(msg==4) {
                ++gameNumber_;
                state_.rememberOpponentHand=!observer() && !practiceMode_;
            }
            if(msg==3)waiting_=true;else if(msg==4 || msg==5)waiting_=false;
            if(msg==5 && before.winner<0) {timePlayer_=-1;const int winner=state_.info().value("winner").toInt();if(winner<2 && winner>=0)++matchWins_[winner];else ++matchDraws_;}
            updateEvent(body);
            playMessageSound(body);
            emit stateChanged();
            int duration=0;
            for(const auto& value:visualEvents(body,before)) {
                const auto event=value.toMap();emit animationRequested(event);
                duration=qMax(duration,event.value("duration").toInt()+event.value("delay").toInt());
            }
            if(presentationEnabled_ && duration>0) presentationTimer_.start(duration);
            Reader notice(body);notice.u8();
            if(msg==2) {
                const int type=notice.u8();notice.u8();const auto value=notice.u32();
                if(type==2)publishNotice(desc(value));
            } else if(msg==31) {
                notice.u8();const bool skip=notice.u8()!=0;const int count=notice.u8();QVariantList cards;
                bool needsPanel=false;
                for(int i=0;i<count;++i) {
                    const auto code=notice.u32();notice.u8();const int l=notice.u8();notice.u8();
                    cards.append(QVariantMap{{"code",code&0x7fffffff},{"known",true}});
                    if(!(l&14))needsPanel=true;
                }
                if(!skip && needsPanel)publishNotice(QStringLiteral("确认公开卡片"),cards);
            }
        }
        break;
    }
    case 7:
        r.end();inDuel_=ready_=false;timePlayer_=-1;clockTimer_.stop();clearRequest();lastPrompt_.clear();
        siding_=true;sideSubmitted_=false;error_.clear();status_=QStringLiteral("请进行换备");
        emit stateChanged();emit sideStarted();break;
    case 8:
        r.end();inDuel_=false;timePlayer_=-1;clockTimer_.stop();clearRequest();lastPrompt_.clear();
        status_=QStringLiteral("等待双方换备");emit stateChanged();break;
    case 0x17: {
        if(body.size()<32) {log(QStringLiteral("收到的录像不完整，未加入保存列表。"));break;}
        const auto magic=r.u32();if(magic!=0x31707279u && magic!=0x32707279u) {log(QStringLiteral("收到的录像格式无法识别，未加入保存列表。"));break;}
        replays_.append({body,QStringLiteral("%1 · G%2 · %3 / %4").arg(QDateTime::currentDateTime().toString("MM-dd HH:mm:ss")).arg(gameNumber_).arg(names_[0],names_[1]),false,nextReplayId_++});
        // 保留服务器原始录像，换备、离房和重连均不覆盖已收到的各局录像。
        if(replays_.size()>100)replays_.removeFirst();log(QStringLiteral("本局录像已收到，可在录像列表保存。"));break;
    }
    case 5: {
        const int a=r.u8(),b=r.u8();r.end();const QStringList hands={"?",QStringLiteral("剪刀"),QStringLiteral("石头"),QStringLiteral("布")};
        if(a<1 || a>3 || b<1 || b>3)throw Error("猜拳结果无效");
        const QString text=QStringLiteral("猜拳：%1 / %2").arg(hands[a],hands[b]);log(text);
        emit animationRequested({{"kind","rps"},{"own",a},{"opponent",b},{"duration",1000}});
        if(presentationEnabled_)presentationTimer_.start(1000);break;
    }
    case 6: case 0x11: case 0x14: case 0x30: break;
    case 9: r.skip(12); r.end(); break;
    default: throw Error("收到未知服务器消息，连接已停止");
    }
    emit changed();
}
void DuelSession::playMessageSound(const QByteArray& message) {
    Reader r(message);const int msg=r.u8();QString sound;
    static const QMap<int,QString> names={{30,"reveal"},{31,"reveal"},{42,"reveal"},{32,"shuffle"},{33,"shuffle"},{36,"shuffle"},{39,"shuffle"},
        {40,"nextturn"},{41,"phase"},{54,"set"},{60,"summon"},{62,"specialsummon"},{64,"flip"},{70,"activate"},{75,"negate"},{76,"negate"},
        {81,"diceroll"},{90,"draw"},{91,"damage"},{92,"gainlp"},{93,"equip"},{100,"damage"},{101,"addcounter"},{102,"removecounter"},{130,"coinflip"},{131,"diceroll"}};
    sound=names.value(msg);
    if(msg==62) {const auto code=r.u32();if(cardType && (cardType(code)&0x4000))sound="token";}
    else if(msg==50) {r.u32();r.u8();const int source=r.u8();r.skip(3);const int destination=r.u8();r.skip(2);const auto reason=r.u32();
        if(source!=destination) {if(destination==32)sound="banished";else if(reason&1)sound="destroyed";}}
    else if(msg==53) {r.u32();r.skip(3);const int old=r.u8(),next=r.u8();if((old&10)&&(next&5))sound="flip";}
    else if(msg==110) {r.skip(5);sound=r.u8()?"attack":"directattack";}
    if(!sound.isEmpty())emit soundRequested(sound);
}
QString DuelSession::name(quint32 code) const {return cardName?cardName(code):QString::number(code);}
void DuelSession::publishNotice(const QString& title,const QVariantList& cards) {
    clearRequest();requestMessage_=cards.isEmpty()?2:31;responseOpcode_=1;
    publishRequest(title,{option(QStringLiteral("确定"),{})});
    request_["localOnly"]=true;request_["revealedCards"]=cards;emit requestChanged();
}
QString DuelSession::desc(quint32 code) const {
    const auto text=description?description(code):QString();
    return text.isEmpty()?QStringLiteral("描述未收录"):text;
}
QVariantList DuelSession::visualEvents(const QByteArray& message,const DuelState& before) {
    Reader r(message);const int msg=r.u8();QVariantList events;
    const auto location=[this](int p,int l,int s,int pos) {
        QVariantMap result{{"player",p^state_.perspectivePlayer},{"location",l},{"sequence",s},{"position",(l&128)?0:pos}};
        if(l&128)result.insert("sub",pos);
        return result;
    };
    // 动画只使用已校验场面中的卡号；不直接把网络负载的卡号交给界面。
    const auto cardAt=[](const DuelState& state,int p,int l,int s,int pos) {
        return l?state.card(state.instanceAt(p,l,s,(l&0x80)?pos:0)):QVariantMap{};
    };
    if(msg==50) {
        r.u32();int p=r.u8(),l=r.u8(),s=r.u8(),pos=r.u8();
        int np=r.u8(),nl=r.u8(),ns=r.u8(),npos=r.u8();
        if(l || nl) {
            auto source=l?location(p,l,s,pos):location(np,nl,ns,npos);
            if(l==2) source.insert("count",before.scene().value(p==state_.perspectivePlayer?"ownHand":"opponentHand").toList().size());
            const bool samePile=p==np && l==nl && (l&0x71);
            QVariantMap event{{"kind",!l?"appear":!nl?"disappear":samePile?"peek":"move"},{"from",source},{"to",nl?location(np,nl,ns,npos):source},
                {"duration",!l||!nl?333:l==2 && p!=state_.perspectivePlayer && (nl==4 || nl==8)?420:220},{"card",nl?cardAt(state_,np,nl,ns,npos):cardAt(before,p,l,s,pos)},
                {"fromCard",l?cardAt(before,p,l,s,pos):cardAt(state_,np,nl,ns,npos)}};
            const int instance=event.value("card").toMap().value("instance").toInt();
            if((nl&128) && (nl&127)!=4) {
                // core 先把素材挂到仍在额外的超量怪兽上；等目标场格确定再播放，不能先飞去额外。
                event["kind"]="overlayHold";event["to"]=source;event["duration"]=0;
                event["hostInstance"]=state_.instanceAt(np,nl&127,ns);
                pendingOverlayMoves_[instance]=event;
            } else if(pendingOverlayMoves_.contains(instance)) {
                const auto pending=pendingOverlayMoves_.take(instance);
                event["from"]=pending.value("from");event["fromCard"]=pending.value("fromCard");
            }
            events.append(event);
            if(nl==4) {
                for(const auto& value:cardAt(state_,np,nl,ns,npos).value("overlayCards").toList()) {
                    const auto card=value.toMap();const int id=card.value("instance").toInt();
                    if(!pendingOverlayMoves_.contains(id))continue;
                    const auto pending=pendingOverlayMoves_.take(id);
                    auto host=events[0].toMap();host["delay"]=quickAnimation?167:220;events[0]=host;
                    events.append(QVariantMap{{"kind","move"},{"from",pending.value("from")},{"to",state_.locationOf(id)},
                        {"fromCard",pending.value("fromCard")},{"card",card},{"duration",167}});
                }
            }
            // 移动超量怪兽时，素材必须从原叠放位置一起移动，不能提前跳到终点。
            if(l==4 && nl==4) {
                const auto host=cardAt(before,p,l,s,pos);
                for(const auto& value:host.value("overlayCards").toList()) {
                    const auto old=value.toMap();const int id=old.value("instance").toInt();
                    const auto to=state_.locationOf(id);if(to.isEmpty())continue;
                    events.append(QVariantMap{{"kind","move"},{"from",before.locationOf(id)},{"to",to},
                        {"duration",167},{"card",state_.card(id)},{"fromCard",old}});
                }
            }
        }
    } else if(msg==90) {
        int p=r.u8(),count=r.u8();const bool own=p==state_.perspectivePlayer;
        const int first=before.scene().value(own?"ownHand":"opponentHand").toList().size();
        for(int i=0;i<count;++i) events.append(QVariantMap{{"kind","move"},{"duration",120},{"delay",i*83/2},{"from",location(p,1,0,8)},{"to",location(p,2,first+i,1)},
            {"card",cardAt(state_,p,2,first+i,0)},{"fromCard",QVariantMap{{"code",0},{"known",false}}}});
    } else if(msg==53) {
        r.u32();int p=r.u8(),l=r.u8(),s=r.u8(),pos=r.u8(),npos=r.u8();
        events.append(QVariantMap{{"kind","position"},{"duration",260},{"from",location(p,l,s,pos)},{"to",location(p,l,s,npos)},
            {"card",cardAt(state_,p,l,s,npos)},{"fromCard",cardAt(before,p,l,s,pos)}});
    } else if(msg==41 || msg==40) {
        const auto info=state_.info();
        events.append(QVariantMap{{"kind","banner"},{"duration",msg==41?500:667},{"text",msg==41?info.value("phaseName").toString():QStringLiteral("第 %1 回合").arg(state_.turn)}});
    } else if(msg==110) {
        int p=r.u8(),l=r.u8(),s=r.u8(),pos=r.u8();int tp=r.u8(),tl=r.u8(),ts=r.u8(),tpos=r.u8();
        events.append(QVariantMap{{"kind","attack"},{"duration",667},{"from",location(p,l,s,pos)},
            {"to",tl?location(tp,tl,ts,tpos):location(p^1,2,0,0)}});
    } else if(msg==35 || msg==55 || msg==36) {
        QSet<int> shuffled;
        if(msg==36) {
            r.u8();const int count=r.u8();
            for(int i=0;i<count;++i) {const int p=r.u8(),l=r.u8(),s=r.u8();r.u8();shuffled.insert(before.instanceAt(p,l,s));}
        }
        // 按实例追踪交换/洗切；素材随其所属怪兽一起移动。
        const auto scene=before.scene();
        for(auto it=scene.cbegin();it!=scene.cend();++it) for(const auto& value:it.value().toList()) {
            const auto old=value.toMap();const int id=old.value("instance").toInt();if(!id)continue;
            const auto from=before.locationOf(id),to=state_.locationOf(id);if(to.isEmpty())continue;
            if(from==to && msg!=36)continue;
            if(msg==36 && !shuffled.contains(id))continue;
            auto hidden=old;if(msg==36){hidden["code"]=0;hidden["known"]=false;}
            events.append(QVariantMap{{"kind",msg==36?"shuffleSet":"move"},{"from",from},{"to",to},
                {"fromCard",hidden},{"card",state_.card(id)},{"duration",msg==36?683:167}});
        }
    } else if(msg==32 || msg==33 || msg==39) {
        const int p=r.u8(),l=msg==32?1:msg==33?2:64;
        const auto key=(p==state_.perspectivePlayer?QStringLiteral("own"):QStringLiteral("opponent"))+(l==1?"Deck":l==2?"Hand":"Extra");
        const auto cards=state_.scene().value(key).toList();
        for(int i=0;i<cards.size();++i) {
            auto card=cards[i].toMap();if(l==64 && !card.value("faceDown").toBool())continue;
            auto concealed=card;concealed["code"]=0;concealed["known"]=false;
            events.append(QVariantMap{{"kind",l==2?"shuffleHand":"shuffle"},{"from",location(p,l,i,l==2?1:8)},
                {"to",location(p,l,i,l==2?1:8)},{"card",card},{"fromCard",concealed},{"duration",l==2?417:500}});
        }
    } else if(msg==37 || msg==38) {
        for(int p=0;p<2;++p) {
            const auto cards=state_.scene().value(p==state_.perspectivePlayer?"ownDeck":"opponentDeck").toList();
            if(cards.isEmpty())continue;
            const auto card=cards.last().toMap();const int id=card.value("instance").toInt();
            if(msg==38 && card.value("faceDown")==before.card(id).value("faceDown"))continue;
            const auto pos=state_.locationOf(id);
            events.append(QVariantMap{{"kind","position"},{"from",pos},{"to",pos},{"card",card},{"fromCard",before.card(id)},{"duration",msg==37?167:83}});
        }
    } else if(msg==4 || msg==5) {
        pendingOverlayMoves_.clear();
        const int winner=state_.info().value("winner").toInt();
        auto text=msg==4?QStringLiteral("决斗开始"):winner==2?QStringLiteral("平局"):winner==0?QStringLiteral("胜利"):QStringLiteral("败北");
        if(msg==5 && victoryReason) {const auto reason=victoryReason(state_.winReason);if(!reason.isEmpty())text+="\n"+reason;}
        events.append(QVariantMap{{"kind","banner"},{"duration",msg==4?667:1500},{"text",text},{"resetOverlays",true}});
    } else if(msg==60 || msg==62 || msg==64 || msg==70) {
        const auto code=r.u32();const int p=r.u8(),l=r.u8(),s=r.u8(),pos=r.u8();
        const auto card=cardAt(state_,p,l,s,pos);
        if(code)events.append(QVariantMap{{"kind","showCard"},{"style",msg==62?"special":msg==70?"activate":"summon"},{"duration",650},{"card",card}});
        if(msg==64) events.append(QVariantMap{{"kind","position"},{"duration",260},{"from",before.locationOf(card.value("instance").toInt())},
            {"to",state_.locationOf(card.value("instance").toInt())},{"fromCard",before.card(card.value("instance").toInt())},{"card",card}});
    } else if(msg==75 || msg==76) {
        const int number=r.u8();
        for(const auto& value:before.info().value("chainLinks").toList()) {
            const auto link=value.toMap();if(link.value("number").toInt()!=number)continue;
            events.append(QVariantMap{{"kind","showCard"},{"style","negate"},{"duration",650},{"card",QVariantMap{{"code",link.value("code")},{"known",true}}}});
        }
    } else if(msg==72) {
        if(state_.chainCount>1 || drawSingleChain)events.append(QVariantMap{{"kind","chainSolve"},{"duration",500}});
    } else if(msg==81 || msg==83 || msg==101 || msg==102) {
        int count=1;if(msg==81) {r.u8();count=r.u8();}else if(msg==83)count=r.u8();else r.u16();
        for(int i=0;i<count;++i) {
            const int p=r.u8(),l=r.u8(),s=r.u8(),sub=(msg==81||msg==83)?r.u8():0;
            const auto card=cardAt(state_,p,l,s,sub),pos=state_.locationOf(card.value("instance").toInt());
            events.append(QVariantMap{{"kind",msg==83?"target":"highlight"},{"from",pos},{"to",pos},{"card",card},{"fromCard",card},
                {"duration",msg==101||msg==102?667:500},{"delay",msg==83?i*500:0}});
        }
    } else if(msg==130 || msg==131 || msg==133) {
        QString text;
        if(msg==133) {const int result=r.u8();const QStringList hands={"?",QStringLiteral("剪刀"),QStringLiteral("石头"),QStringLiteral("布")};
            const int a=result&3,b=(result>>2)&3;
            events.append(QVariantMap{{"kind","rps"},{"own",state_.perspectivePlayer?b:a},{"opponent",state_.perspectivePlayer?a:b},{"duration",1000}});
            text=QStringLiteral("猜拳：%1 / %2").arg(hands[a],hands[b]);}
        else {r.u8();const int count=r.u8();QStringList results;for(int i=0;i<count;++i){const int value=r.u8();results.append(msg==130?(value?QStringLiteral("正面"):QStringLiteral("反面")):QString::number(value));}
            text=(msg==130?QStringLiteral("投掷硬币："):QStringLiteral("投掷骰子："))+results.join(" · ");}
        if(msg!=133)events.append(QVariantMap{{"kind","banner"},{"duration",667},{"text",text}});
    } else if(msg==91 || msg==92 || msg==94 || msg==100) {
        const int p=r.u8(),amount=r.i32();
        // 过量伤害仍显示本次伤害值，滚动终点以实际结算后的 LP 为准。直接设置 LP 时不显示增减。
        events.append(QVariantMap{{"kind",msg==94?"lifeSet":"life"},{"player",p^state_.perspectivePlayer},
            {"previousLP",before.lp[p]},{"nextLP",state_.lp[p]},{"delta",msg==94?0:msg==92?amount:-amount},
            {"duration",msg==94?167:667}});
    } else if(msg==2) {
        const int type=r.u8();r.u8();const auto value=r.u32();
        if(type==5 || type==10) events.append(QVariantMap{{"kind","showCard"},{"style","activate"},{"duration",650},{"card",QVariantMap{{"code",value},{"known",true}}}});
        else if(type==11) events.append(QVariantMap{{"kind","zones"},{"mask",state_.perspectivePlayer?(value<<16)|(value>>16):value},{"duration",667}});
        else if(type==4 || type==6 || type==7 || type==8 || type==9) events.append(QVariantMap{{"kind","banner"},{"duration",667},
            {"text",QStringLiteral("已选择：")+(type==4?desc(value):type==8?name(value):(type==6||type==7)&&hintDescription?hintDescription(type,value):QString::number(value))}});
    } else if(msg==30 || msg==42 || msg==31) {
        const int player=r.u8();if(msg==31)r.u8();const int count=r.u8();
        const auto key=player==state_.perspectivePlayer?"ownExtra":"opponentExtra";
        int top=int(state_.scene().value(key).toList().size())-1;
        if(msg==42) {const auto cards=state_.scene().value(key).toList();while(top>=0 && !cards[top].toMap().value("faceDown").toBool())--top;}
        for(int i=0;i<count;++i) {
            const auto code=r.u32();int p=r.u8(),l=r.u8(),s=r.u8();
            if(msg==30) {p=player;l=1;s=int(state_.scene().value(p==state_.perspectivePlayer?"ownDeck":"opponentDeck").toList().size())-1-i;}
            else if(msg==42) {p=player;l=64;s=top-i;}
            if(!l || (msg==31 && !(l&14)))continue;
            const int id=state_.instanceAt(p,l,s);auto card=state_.card(id),from=before.card(id);
            if(!id)continue;
            // 此条确认消息明确公开身份；只在公开表现期间显示牌面。
            card["code"]=code&0x7fffffff;card["known"]=true;card["faceDown"]=false;
            if(l==1 || l==64 || from.value("faceDown").toBool()) {from["known"]=false;from["code"]=0;}
            const int duration=count>5?367:917;
            events.append(QVariantMap{{"kind","reveal"},{"from",state_.locationOf(id)},{"to",state_.locationOf(id)},
                {"fromCard",from},{"card",card},{"duration",duration},{"delay",i*duration}});
        }
    } else if(msg==160) {
        const int p=r.u8(),l=r.u8(),s=r.u8();r.u8();const int type=r.u8();const auto value=r.u32();
        if(type==1 && value)events.append(QVariantMap{{"kind","showCard"},{"style","turnCounter"},{"duration",650},{"number",value},{"card",cardAt(state_,p,l,s,0)}});
    }
    // 手牌增减后，其余手牌也滑动到新位置，避免只有操作卡移动、其余卡瞬移。
    if(msg==50 || msg==90) for(int p=0;p<2;++p) {
        const auto key=p==state_.perspectivePlayer?"ownHand":"opponentHand";
        const auto old=before.scene().value(key).toList(),now=state_.scene().value(key).toList();
        for(int i=0;i<old.size();++i) {
            const auto card=old[i].toMap();const int id=card.value("instance").toInt();const auto to=state_.locationOf(id);
            if(to.value("location").toInt()!=2 || to.value("player").toInt()!=(p^state_.perspectivePlayer))continue;
            if(old.size()==now.size() && to.value("sequence").toInt()==i)continue;
            auto from=location(p,2,i,1);from["count"]=old.size();
            events.append(QVariantMap{{"kind","move"},{"duration",msg==90?83:167},{"from",from},{"to",to},{"fromCard",card},{"card",state_.card(id)}});
        }
    }
    if(quickAnimation) for(auto& value:events) {
        auto event=value.toMap();const auto kind=event.value("kind").toString();
        if(kind=="banner")event["duration"]=500;
        // 原版 WaitFrameSignal 的快速模式将长等待限制到 12 帧（200 ms）。
        // 洗牌和连锁闪动由多个短步骤组成，保留它们的完整节奏。
        // 中央展示含显现与退场；原版的 12 帧等待不能代替整个显示周期。
        else if(kind=="showCard")event["duration"]=500;
        else if(kind=="attack")event["duration"]=200;
        else if(kind=="move" || kind=="position" || kind=="peek")event["duration"]=qMin(167,event["duration"].toInt());
        else if(kind=="target") {event["delay"]=event["delay"].toInt()/500*200;event["duration"]=200;}
        else if(kind=="shuffleHand")event["duration"]=350;
        else if(kind=="shuffleSet")event["duration"]=383;
        else if(kind=="highlight" || kind=="zones" || kind=="appear" || kind=="disappear")
            event["duration"]=qMin(200,event.value("duration").toInt());
        else if(kind=="reveal") {event["delay"]=event.value("delay").toInt()/event.value("duration").toInt()*367;event["duration"]=367;}
        else if(kind=="life")event["duration"]=383;
        value=event;
    }
    return events;
}
void DuelSession::updateEvent(const QByteArray& message) {
    Reader r(message);const int msg=r.u8();
    if(msg==4 || msg==40) {eventText_.clear();selectionHint_=0;summoning_=false;}
    if(msg==2) {
        const int type=r.u8();r.u8();const auto id=r.u32();
        if(type==1) eventText_=desc(id);
        else if(type==3) selectionHint_=id;
        else if(type==2) log(desc(id));
        else if(type==4 || type==6 || type==7 || type==8 || type==9) log(QStringLiteral("已选择：")+
            (type==4?desc(id):type==8?name(id):(type==6||type==7)&&hintDescription?hintDescription(type,id):QString::number(id)));
    } else if(msg==53 || msg==54 || msg==55) eventText_=desc(1600+msg-53);
    else if(msg==60 || msg==62 || msg==64) {
        eventText_=formatQuestion(desc(1603+msg-60),{name(r.u32())});summoning_=true;
    } else if(msg==61 || msg==63 || msg==65) {
        eventText_=desc(1604+msg-61);summoning_=false;
    } else if(msg==70) chainCode_=r.u32();
    else if(msg==71) eventText_=formatQuestion(desc(1609),{name(chainCode_)});
    else if(msg==74 || msg==41 || msg==5) summoning_=false;
    else if(msg==90 || msg==91 || msg==92) {
        const bool opponent=r.u8()!=state_.perspectivePlayer;
        const auto value=msg==90?r.u8():r.u32();
        eventText_=formatQuestion(desc((msg==90?1611:msg==91?1613:1615)+opponent),{QString::number(value)});
    } else if(msg==110) {
        QStringList names;
        for(int i=0;i<2;++i) {
            int p=r.u8(),l=r.u8(),s=r.u8();r.u8();
            names.append(l?name(state_.card(state_.instanceAt(p,l,s)).value("code").toUInt()):QString());
        }
        eventText_=formatQuestion(desc(names[1].isEmpty()?1620:1619),names);
    } else if(msg==112) eventText_=QStringLiteral("攻击被无效");
    else if(msg==120) {
        r.u32();const auto code=r.u32();
        log(QStringLiteral("%1 错过发动时点，无法发动效果").arg(name(code)));
    }
    else if(msg==130 || msg==131) {
        r.u8();const int count=r.u8();QStringList values;
        for(int i=0;i<count;++i){const int value=r.u8();values.append(msg==130?(value?QStringLiteral("正面"):QStringLiteral("反面")):QString::number(value));}
        log((msg==130?QStringLiteral("投掷硬币："):QStringLiteral("投掷骰子："))+values.join(" · "));
    }
    if(msg==40) log(QStringLiteral("G%1 · T%2").arg(gameNumber_).arg(state_.turn));
    // 记录协议已经公开的事件；抽卡只记录数量，不能从状态卡库补出对手手牌身份。
    if(msg==53 || msg==54 || msg==55 || msg==60 || msg==62 || msg==64 || msg==71
       || msg==90 || msg==91 || msg==92 || msg==110 || msg==112) {
        if(!eventText_.isEmpty() && eventText_!=QStringLiteral("描述未收录")) log(eventText_);
    }
}
void DuelSession::clearRequest() {request_.clear();responses_.clear();++serial_;emit requestChanged();}
QVariantMap DuelSession::option(const QString& label,const QByteArray& response,quint32 code,quint32 descriptionId) {
    const int index=int(responses_.size());
    responses_.append(response); return {{"index",index},{"label",label},{"code",code & 0x7fffffff},
        {"description",descriptionId && description?description(descriptionId):QString()},{"descriptionId",descriptionId}};
}
QVariantMap DuelSession::located(QVariantMap item,int p,int l,int s,int sub) {
    item.insert("player",p);item.insert("relativePlayer",p^state_.perspectivePlayer);
    item.insert("location",l);item.insert("sequence",s);item.insert("sub",sub);
    item.insert("instance",state_.instanceAt(p,l,s,sub));
    // 候选列表也是服务器明确公开的身份，后续盖放移动可能不再重复发送卡号。
    if(item.value("code").toUInt())state_.confirmIdentity(p,l,s,sub,item.value("code").toUInt());
    // 选卡消息的 0 卡号可表示沿用场面卡片，不应把已知墓地等候选重新显示成卡背。
    if(!item.value("code").toUInt()) {
        const auto known=state_.card(item.value("instance").toInt());
        const auto code=known.value("code").toUInt();
        if(code && !known.value("inferred").toBool() && !known.value("viewLocked").toBool()) {
            item.insert("code",code);
            auto label=item.value("label").toString();const auto unknown=name(0);
            if(label==QStringLiteral("未公开卡片") || label==unknown)label=name(code);
            else if(label.startsWith(unknown+QStringLiteral(" · ")))label=name(code)+label.mid(unknown.size());
            else if(label.endsWith(QStringLiteral(" · ")+unknown))label=label.left(label.size()-unknown.size())+name(code);
            item.insert("label",label);
        }
    }
    return item;
}
void DuelSession::publishRequest(QString title,QVariantList options,int min,int max,bool cancel,QString mode) {
    if(min<0||max<min||max>255||min>options.size()) throw Error("服务器选择范围无效");
    if(requestMessage_==18 || requestMessage_==24 || requestMessage_==14 || requestMessage_==15 || requestMessage_==20 || requestMessage_==23 || requestMessage_==26) {
        // 选放置区域的提示是卡号，其余选择是描述编号；用过即清除，不能串到下一次选择。
        const auto hint=selectionHint_ ? (requestMessage_==18 ? name(selectionHint_) : description?description(selectionHint_):QString()) : QString();
        if(!hint.isEmpty())title=hint+"\n"+title;
        selectionHint_=0;
    }
    request_={{"serial",serial_},{"message",requestMessage_},{"title",title},{"options",options},{"min",min},{"max",max},{"cancelable",cancel},{"mode",mode}};
    emit requestChanged();
}
bool DuelSession::prompt(const QByteArray& body) {
    const int msg=quint8(body[0]);
    if(!((msg>=10&&msg<=26)||msg==132||(msg>=140&&msg<=143))) return false;
    if(observer()) throw Error("观战连接收到了需要对战玩家响应的请求");
    clearRequest();waiting_=false;responseOpcode_=1;requestMessage_=msg;lastPrompt_=body;
    Reader r(body); r.u8();
    const int sumMode=msg==23?r.u8():0;
    const int selectingPlayer=r.u8();
    if(selectingPlayer>1) throw Error("选择玩家无效");
    QVariantList options;
    if(msg==10||msg==11) {
        const QStringList labels=msg==11?QStringList{QStringLiteral("通常召唤"),QStringLiteral("特殊召唤"),QStringLiteral("改变表示"),QStringLiteral("盖放怪兽"),QStringLiteral("盖放魔陷"),QStringLiteral("发动效果")}:QStringList{QStringLiteral("发动效果"),QStringLiteral("攻击")};
        for(int group=0;group<labels.size();++group) {
            int n=r.u8();
            for(int i=0;i<n;++i) {
                const auto rawCode=r.u32();auto code=rawCode&0x7fffffff; int p=r.u8(),l=r.u8(),s=r.u8();
                quint32 d=0;
                if((msg==11&&group==5)||(msg==10&&group==0)) d=r.u32();
                if(msg==10&&group==1) r.u8();
                auto item=located(option(labels[group]+QStringLiteral(" · ")+name(code),wire::integer((i<<16)|group),code,d),p,l,s);
                item.insert("action",labels[group]);
                item.insert("operationEffect",((msg==11&&group==5)||(msg==10&&group==0)) && (rawCode&0x80000000)!=0);
                options.append(item);
            }
        }
        if(r.u8()) {auto item=option(msg==11?QStringLiteral("进入战斗阶段"):QStringLiteral("进入主要阶段 2"),wire::integer(msg==11?6:2));item.insert("phase",msg==11?8:256);options.append(item);}
        if(r.u8()) {auto item=option(QStringLiteral("结束回合"),wire::integer(msg==11?7:3));item.insert("phase",512);options.append(item);}
        if(msg==11&&r.u8()) options.append(option(QStringLiteral("整理手牌"),wire::integer(8)));
        publishRequest(QStringLiteral("请选择操作"),options);
    } else if(msg==12||msg==13) {
        quint32 code=0,d;int location=0,sequence=0,player=0,sub=0;
        if(msg==12) {code=r.u32();player=r.u8();location=r.u8();sequence=r.u8();sub=r.u8();}
        d=r.u32(); options.append(option(QStringLiteral("是"),wire::integer(1)));options.append(option(QStringLiteral("否"),wire::integer(0)));
        QString title;
        if(msg==13) title=desc(d);
        else if(d==0 || d==221) {
            const int locationId=locationString(location,sequence);
            title=formatQuestion(desc(d?d:200),{locationId?desc(locationId):QStringLiteral("未知区域"),name(code)});
            if(d==221) title+="\n"+desc(223);
            if(!eventText_.isEmpty()) title=eventText_+"\n"+title;
        } else title=formatQuestion(desc(d),{name(code)});
        publishRequest(title,options);
        if(msg==12 && location!=1) {
            request_["highlightInstance"]=state_.instanceAt(player,location,sequence,sub);
            if(state_.rememberOpponentHand && player!=state_.perspectivePlayer && code && (location==2 || location==4 || location==8)) {
                state_.confirmIdentity(player,location,sequence,sub,code);
                emit stateChanged();
            }
            emit requestChanged();
        }
    } else if(msg==14||msg==143) {
        int n=r.u8(); for(int i=0;i<n;++i) {
            const auto d=r.u32();QString label=QString::number(d);
            if(msg==14) {label=description?description(d):QString();if(label.isEmpty())label=QStringLiteral("选项 %1（描述未收录）").arg(i+1);}
            options.append(option(label,wire::integer(i)));
        }
        publishRequest(msg==14?QStringLiteral("选择效果或选项"):QStringLiteral("选择数值"),options);
    } else if(msg==15) {
        bool cancel=r.u8()!=0; int min=r.u8(),max=r.u8(),n=r.u8();
        for(int i=0;i<n;++i) {auto code=r.u32();int p=r.u8(),l=r.u8(),s=r.u8();int sub=r.u8(); options.append(located(option(code?name(code):QStringLiteral("未公开卡片"),QByteArray(1,char(i)),code),p,l,s,sub));}
        publishRequest(QStringLiteral("选择 %1–%2 张卡").arg(min).arg(max),options,min,max,cancel,"cards");
    } else if(msg==16) {
        int n=r.u8(),specount=r.u8();r.skip(8);bool forced=false;
        for(int i=0;i<n;++i) {
            int flag=r.u8();forced|=r.u8()!=0;auto code=r.u32();int p=r.u8(),l=r.u8(),s=r.u8(),sub=r.u8();auto d=r.u32();
            auto item=located(option(QStringLiteral("发动 · ")+name(code),wire::integer(i),code,d),p,l,s,sub);
            item.insert("action",flag&2?QStringLiteral("重置"):flag&1?QStringLiteral("适用效果"):QStringLiteral("发动效果"));
            item.insert("operationEffect",(flag&1)!=0);
            options.append(item);
        }
        if(!forced) {auto decline=option(QStringLiteral("不连锁"),wire::integer(-1));decline.insert("decline",true);options.append(decline);}
        // 沿用原版 specount 判定；诱发与强制效果始终交给玩家选择。
        const bool skip=specount!=0x7f && !forced && ((summoning_ && n==0)
            || ((chainMode_==1 || ((n==0 || specount==0) && chainMode_!=2)) && (n==0 || chainMode_!=3)));
        if(skip) {r.end();send(1,wire::integer(-1));clearRequest();return true;}
        QString title=forced?QStringLiteral("请选择必须发动的效果"):n==0?QStringLiteral("此时没有可以发动的效果，是否要确认场上的情况？")
            :specount==0x7f?desc(222)+"\n"+desc(223):QStringLiteral("是否要进行连锁？");
        if(n && !eventText_.isEmpty()) title=eventText_+"\n"+title;
        publishRequest(title,options);
    } else if(msg==18||msg==24) {
        int count=r.u8();auto allowed=~r.u32();
        for(int bit=0;bit<32;++bit) if(allowed&(quint32(1)<<bit)) {
            int p=(bit/16)^selectingPlayer,l=(bit%16<8)?4:8,s=bit%8; if((l==4&&s>=7)) continue;
            QByteArray response;wire::u8(response,p);wire::u8(response,l);wire::u8(response,s);
            options.append(located(option(QStringLiteral("%1 · %2 %3").arg(p==state_.perspectivePlayer?QStringLiteral("我方"):QStringLiteral("对方"),l==4?QStringLiteral("怪兽区"):QStringLiteral("魔陷区")).arg(s+1),response),p,l,s));
        }
        publishRequest(QStringLiteral("选择场地区域"),options,count?count:1,count?count:1,count==0,"places");
    } else if(msg==19) {
        auto code=r.u32();int positions=r.u8();
        const QStringList labels={QStringLiteral("表侧攻击"),QStringLiteral("里侧攻击"),QStringLiteral("表侧守备"),QStringLiteral("里侧守备")};
        if(positions==1 || positions==2 || positions==4 || positions==8) {
            r.end();send(1,wire::integer(positions));timePlayer_=-1;return true;
        }
        for(int i=0;i<4;++i) if(positions&(1<<i)) {
            auto item=option(labels[i],wire::integer(1<<i),code);
            item.insert("position",1<<i);options.append(item);
        }
        publishRequest(name(code)+QStringLiteral("：选择表示形式"),options,1,1,false,"position");
    } else if(msg==20) {
        bool cancel=r.u8()!=0;int min=r.u8(),max=r.u8(),n=r.u8();
        for(int i=0;i<n;++i) {
            auto code=r.u32();int p=r.u8(),l=r.u8(),s=r.u8(),value=r.u8();
            auto item=option(name(code)+QStringLiteral(" · 可计作 1 或 %1 个解放").arg(value),QByteArray(1,char(i)),code);
            item.insert("tribute",value);options.append(located(item,p,l,s));
        }
        publishRequest(QStringLiteral("选择解放（总计 %1–%2）").arg(min).arg(max),options,1,qMin(max,n),cancel,"tribute");
        request_.insert("tributeMin",min);request_.insert("tributeMax",max);
        emit requestChanged();
    } else if(msg==23) {
        if(sumMode>1) throw Error("合计选择模式无效");
        const auto target=r.u32();const int min=r.u8(),max=r.u8();
        QVariantList required;
        for(int group=0;group<2;++group) {
            const int count=r.u8();
            for(int i=0;i<count;++i) {
                const auto code=r.u32();const int p=r.u8(),l=r.u8(),s=r.u8();const auto value=r.u32();
                const auto low=value&0x80000000u?value&0x7fffffffu:value&0xffffu;
                const auto high=value&0x80000000u?0u:value>>16;
                const QString values=high?QStringLiteral("%1 或 %2").arg(low).arg(high):QString::number(low);
                QVariantMap item;
                if(group) item=option(name(code)+QStringLiteral(" · ")+values,QByteArray(1,char(i)),code);
                else item={{"label",name(code)+QStringLiteral(" · ")+values},{"code",code}};
                item=located(item,p,l,s);item.insert("sumValue",value);
                if(group) options.append(item);else required.append(item);
            }
        }
        const int limit=qMin(255-int(required.size()),int(options.size()));
        publishRequest(QStringLiteral("选择卡片，合计%1 %2").arg(sumMode?QStringLiteral("至少"):QStringLiteral("等于")).arg(target),
            options,sumMode?0:min,sumMode?limit:qMin(max,limit),false,"sum");
        request_.insert("sumTarget",target);request_.insert("sumMode",sumMode);request_.insert("requiredCards",required);
        emit requestChanged();
    } else if(msg==25) {
        int n=r.u8();
        for(int i=0;i<n;++i) {auto code=r.u32();int p=r.u8(),l=r.u8(),s=r.u8();options.append(located(option(name(code),QByteArray(1,char(i)),code),p,l,s));}
        publishRequest(QStringLiteral("按所需顺序逐张选择"),options,n,n,true,"sort");
    } else if(msg==26) {
        bool finish=r.u8()!=0,cancel=r.u8()!=0;r.skip(2);
        for(int group=0;group<2;++group) {
            int n=r.u8();
            for(int i=0;i<n;++i) {
                auto code=r.u32();int p=r.u8(),l=r.u8(),s=r.u8(),sub=r.u8();const int index=int(options.size());
                auto item=located(option((group?QStringLiteral("取消已选 · "):QStringLiteral("加入选择 · "))+name(code),QByteArray(1,char(index)),code),p,l,s,sub);
                item.insert("alreadySelected",group==1);options.append(item);
            }
        }
        publishRequest(QStringLiteral("调整选择，完成后点击结束选择"),options,options.isEmpty()?0:1,1,finish||cancel,"cards");
        request_.insert("cancelLabel",finish?QStringLiteral("结束选择"):QStringLiteral("取消选择"));
        request_.insert("finishable",finish);
        emit requestChanged();
    } else if(msg==22) {
        selectionHint_=0;
        const int type=r.u16(),required=r.u16(),count=r.u8();
        if(count>128) throw Error("指示物候选数量超出响应上限");
        int availableTotal=0;
        for(int i=0;i<count;++i) {
            const auto code=r.u32();const int p=r.u8(),l=r.u8(),s=r.u8(),available=r.u16();
            auto item=located(option(name(code),{},code),p,l,s);
            item.insert("available",available);options.append(item);availableTotal+=available;
        }
        if(required<=0 || required>availableTotal) throw Error("指示物选择数量无效");
        publishRequest(QStringLiteral("移除 %1 个%2").arg(required).arg(counterName?counterName(type):QStringLiteral("指示物")),options,0,0,false,"counters");
        request_.insert("counterRequired",required);request_.insert("counterType",type);emit requestChanged();
    } else if(msg==142) {
        const int count=r.u8();QVariantList opcodes;
        for(int i=0;i<count;++i) opcodes.append(r.u32());
        const QString hint=selectionHint_ && description?description(selectionHint_):QString();selectionHint_=0;
        publishRequest(hint.isEmpty()?QStringLiteral("宣言卡名"):hint,{},0,0,false,"declareCard");
        request_.insert("opcodes",opcodes);emit requestChanged();
    } else if(msg==140||msg==141) {
        int n=r.u8();auto mask=r.u32();
        for(int i=0;i<(msg==140?26:7);++i) if(mask&(quint32(1)<<i))
            options.append(option(desc((msg==140?1020:1010)+i),wire::integer(1<<i)));
        const QString hint=selectionHint_ && description?description(selectionHint_):QString();selectionHint_=0;
        publishRequest(hint.isEmpty()?(msg==140?QStringLiteral("宣言种族"):QStringLiteral("宣言属性")):hint,options,n,n,false,"mask");
    } else if(msg==132) {
        for(int i=1;i<=3;++i) options.append(option(QStringList{QStringLiteral("剪刀"),QStringLiteral("石头"),QStringLiteral("布")}[i-1],wire::integer(i)));
        publishRequest(QStringLiteral("选择猜拳"),options,1,1,false,"rps");
    } else throw Error(QString("尚未支持的对战选择（消息 %1），连接已停止。请先在测试房间使用").arg(msg).toUtf8().constData());
    r.end();
    // 选卡列表也可能首次公开对方手牌或纠正先前的盖卡推测。
    const auto revealsOpponent=[](const QVariantList& cards) {
        return std::any_of(cards.cbegin(),cards.cend(),[](const QVariant& value) {
            const auto item=value.toMap();
            const int l=item.value("location").toInt();
            return item.value("relativePlayer").toInt()==1 && item.value("code").toUInt() && (l==2 || l==4 || l==8);
        });
    };
    if(state_.rememberOpponentHand && (revealsOpponent(options) || revealsOpponent(request_.value("requiredCards").toList())))
        emit stateChanged();
    if(practiceMode_ && selectingPlayer==1 && !request_.isEmpty()) {
        request_["title"]=QStringLiteral("对方选择 · ")+request_["title"].toString();emit requestChanged();
    }
    return true;
}
bool DuelSession::sumSelectionValid(int serial,const QVariantList& choices) const {
    if(requestMessage_!=23 || request_.isEmpty() || serial!=serial_
        || choices.size()<request_["min"].toInt() || choices.size()>request_["max"].toInt()) return false;
    auto cards=request_["requiredCards"].toList();const auto options=request_["options"].toList();QSet<int> used;
    for(const auto& choice:choices) {
        bool ok=false;const int i=choice.toInt(&ok);
        if(!ok || i<0 || i>=options.size() || used.contains(i)) return false;
        used.insert(i);cards.append(options[i]);
    }
    if(cards.isEmpty()) return false;
    const qint64 target=request_["sumTarget"].toLongLong();
    qint64 minimum=0,maximum=0,smallest=0x7fffffff;
    QSet<qint64> totals{0};
    for(const auto& card:cards) {
        const auto value=card.toMap()["sumValue"].toUInt();
        const qint64 a=value&0x80000000u?value&0x7fffffffu:value&0xffffu;
        const qint64 b=value&0x80000000u?0u:value>>16;
        const qint64 low=b?qMin(a,b):a;
        minimum+=low;maximum+=qMax(a,b);smallest=qMin(smallest,low);
        if(request_["sumMode"].toInt()==0) {
            QSet<qint64> next;
            // 沿用 core 的正数贡献判定，不允许用 0 值卡凑张数。
            for(auto total:totals) {
                if(a>0 && total+a<=target) next.insert(total+a);
                if(b>0 && total+b<=target) next.insert(total+b);
            }
            totals=next;
        }
    }
    // 超过目标模式同 core：足够且不能多选一张无必要的素材。
    return request_["sumMode"].toInt()==0?totals.contains(target):maximum>=target && minimum-smallest<target;
}
bool DuelSession::tributeSelectionValid(int serial,const QVariantList& choices) const {
    if(requestMessage_!=20 || request_.isEmpty() || serial!=serial_
        || choices.size()<request_["min"].toInt() || choices.size()>request_["max"].toInt()) return false;
    QSet<int> totals{0},used;const auto options=request_["options"].toList();
    const int low=request_["tributeMin"].toInt(),high=request_["tributeMax"].toInt();
    for(const auto& choice:choices) {
        bool ok=false;const int index=choice.toInt(&ok);
        if(!ok || index<0 || index>=options.size() || used.contains(index)) return false;
        used.insert(index);QSet<int> next;const int value=options[index].toMap()["tribute"].toInt();
        for(int total:totals) {if(total+1<=high) next.insert(total+1);if(value>0 && total+value<=high) next.insert(total+value);}
        totals=next;
    }
    for(int total:totals) if(total>=low && total<=high) return true;
    return false;
}
bool DuelSession::materialSelectionComplete(int serial,const QVariantList& choices) const {
    const bool tribute=requestMessage_==20;
    if(!(tribute?tributeSelectionValid(serial,choices):sumSelectionValid(serial,choices))) return false;
    const int remaining=request_["max"].toInt()-int(choices.size());
    if(remaining<=0) return true;
    const auto options=request_["options"].toList();QSet<int> used;
    for(const auto& choice:choices) used.insert(choice.toInt());
    if(!tribute && request_["sumMode"].toInt()!=0) {
        // 已经满足“至少”时，再加卡只会提高最低贡献；检查是否仍有合法追加。
        for(int i=0;i<options.size();++i) if(!used.contains(i)) {
            auto next=choices;next.append(i);if(sumSelectionValid(serial,next)) return false;
        }
        return true;
    }
    const qint64 low=tribute?request_["tributeMin"].toLongLong():request_["sumTarget"].toLongLong();
    const qint64 high=tribute?request_["tributeMax"].toLongLong():low;
    const auto values=[tribute](const QVariant& card) {
        const auto data=card.toMap();const quint32 value=data["sumValue"].toUInt();
        return tribute?QVector<qint64>{1,data["tribute"].toInt()}
            :QVector<qint64>{value&0x80000000u?value&0x7fffffffu:value&0xffffu,value&0x80000000u?0u:value>>16};
    };
    auto cards=tribute?QVariantList{}:request_["requiredCards"].toList();
    for(const auto& choice:choices) cards.append(options[choice.toInt()]);
    QSet<qint64> totals{0};
    for(const auto& card:cards) {
        QSet<qint64> next;
        for(qint64 total:totals) for(qint64 value:values(card)) if(value>0 && total+value<=high) next.insert(total+value);
        totals=next;
    }
    // 保留至少追加一张卡的状态；不能只试加一张，双数值素材可能需再加两张才满足合计。
    QMap<qint64,int> extensions;
    for(int i=0;i<options.size();++i) if(!used.contains(i)) {
        auto next=extensions;
        const auto add=[&](qint64 total,int count) {
            if(total<=high && count<=remaining && (!next.contains(total)||count<next[total])) next[total]=count;
        };
        for(qint64 value:values(options[i])) if(value>0) {
            for(qint64 total:totals) add(total+value,1);
            for(auto it=extensions.cbegin();it!=extensions.cend();++it) add(it.key()+value,it.value()+1);
        }
        extensions=next;
        for(auto it=extensions.cbegin();it!=extensions.cend();++it) if(it.key()>=low) return false;
    }
    return true;
}
bool DuelSession::answer(int serial,const QVariantList& choices) {
    if(requestMessage_==22 || requestMessage_==142) return false;
    if(!active_||request_.isEmpty()||serial!=serial_) return false;
    const int min=request_.value("min").toInt(),max=request_.value("max").toInt();
    if(choices.size()<min||choices.size()>max) return false;
    if(request_.value("localOnly").toBool()) {
        if(choices.size()!=1 || choices[0].toInt()!=0)return false;
        clearRequest();QTimer::singleShot(0,this,&DuelSession::drainPresentation);return true;
    }
    QSet<int> used; QByteArray response;
    const auto mode=request_.value("mode").toString();
    if(mode=="sum") {
        if(!sumSelectionValid(serial,choices)) {error_=QStringLiteral("所选卡片的合计数值不符合要求");emit changed();return false;}
        const int required=int(request_["requiredCards"].toList().size());
        wire::u8(response,required+int(choices.size()));response.append(required,'\0');
    }
    if(mode=="cards"||mode=="tribute") wire::u8(response,int(choices.size()));
    for(const auto& choice:choices) {
        bool ok=false;const int index=choice.toInt(&ok);
        if(!ok||index<0||index>=responses_.size()||used.contains(index)) return false;
        used.insert(index);response+=responses_[index];
    }
    if(mode=="tribute") {
        if(!tributeSelectionValid(serial,choices)) {error_=QStringLiteral("选择的解放数量不符合要求");emit changed();return false;}
    } else if(mode=="sort") {
        response=QByteArray(responses_.size(),'\0');
        for(int rank=0;rank<choices.size();++rank) response[choices[rank].toInt()]=char(rank);
    } else if(mode=="mask") {
        quint32 value=0;for(const auto& c:choices) value|=qFromLittleEndian<quint32>(responses_[c.toInt()].constData());
        response=wire::integer(qint32(value));
    }
    if(response.size()>256) {error_=QStringLiteral("响应超过当前协议长度限制");emit changed();return false;}
    error_.clear();
    send(quint8(responseOpcode_),response);timePlayer_=-1;clearRequest();emit changed();return true;
}
void DuelSession::cancelRequest(int serial) {
    if(!active_||request_.isEmpty()||serial!=serial_||!request_.value("cancelable").toBool()) return;
    QByteArray response=request_.value("mode")=="places"?QByteArray(3,'\0'):wire::integer(-1);
    send(quint8(responseOpcode_),response);timePlayer_=-1;clearRequest();emit changed();
}
}
