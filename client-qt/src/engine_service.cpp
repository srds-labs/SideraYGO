#include "engine_service.h"
#include <QCoreApplication>
#include <QFile>
#include <QSaveFile>
#include <QDir>
#include <QFileInfo>
#include <QNetworkInterface>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QRandomGenerator>
#ifdef Q_OS_WIN
#include <qt_windows.h>
#endif
namespace sidera {
EngineService::EngineService(DuelSession& session,QObject* parent):QObject(parent),session_(session),work_(QDir::tempPath()+"/SideraEngine-XXXXXX") {
    connect(&session_,&DuelSession::practiceResponse,this,[this](const QByteArray& response,bool userAction){
        if(!session_.practiceMode() || busy_)return;
        if(userAction)practiceCheckpoints_.append(int(practiceResponses_.size()));
        practiceResponses_.append(response);runPractice(false);
    },Qt::QueuedConnection);
#ifdef Q_OS_WIN
    process_.setCreateProcessArgumentsModifier([](QProcess::CreateProcessArguments* args){args->flags|=CREATE_NO_WINDOW;});
#endif
    deadline_.setSingleShot(true);
    connect(&deadline_,&QTimer::timeout,this,[this]{error_=QStringLiteral("引擎处理超时，请检查录像与本地脚本版本是否匹配。");process_.kill();});
    connect(&process_,&QProcess::readyReadStandardError,this,[this]{stderr_+=process_.readAllStandardError();if(stderr_.size()>8192)stderr_=stderr_.right(8192);});
    connect(&process_,&QProcess::readyReadStandardOutput,this,[this]{
        stdout_+=process_.readAllStandardOutput();if(stdout_.size()>1024)stdout_=stdout_.right(1024);
        if(practiceJob_ && (stdout_.contains("STEP\n") || stdout_.contains("STEP\r\n"))) {
            stdout_.clear();deadline_.stop();busy_=false;
            QFile file(work_.filePath("practice.bin"));
            if(!file.open(QIODevice::ReadOnly) || file.size()>64*1024*1024)error_=QStringLiteral("无法读取练习场面");
            else {
                const auto cache=file.readAll();
                if(!session_.loadPractice(cache,practiceReset_,practiceOpening_))error_=session_.error();
                else {
                    // 核心提供当前分支的标准录像，撤销后整体替换，不能拼接已撤销的响应。
                    QFile replay(work_.filePath("practice.bin.yrp"));
                    practiceReplay_.clear();
                    if(!replay.open(QIODevice::ReadOnly) || replay.size()>0x80000+32 || replay.peek(4)!="yrp1")
                        error_=QStringLiteral("无法读取练习录像");
                    else {practiceReplay_=replay.readAll();status_=QStringLiteral("自由练习");}
                }
            }
            emit changed();return;
        }
        if(!practiceJob_ && !replayJob_ && !ready_ && (stdout_.contains("READY\n") || stdout_.contains("READY\r\n"))) {
            ready_=true;busy_=false;hosting_=true;deadline_.stop();status_=QStringLiteral("本机房间端口 %1").arg(port_);
            QStringList addresses;
            for(const auto& address:QNetworkInterface::allAddresses())
                if(address.protocol()==QAbstractSocket::IPv4Protocol && !address.isLoopback())addresses.append(address.toString()+":"+QString::number(port_));
            if(!addresses.isEmpty())status_+=QStringLiteral("；其他设备连接 ")+addresses.join(" / ");
            const bool joined=session_.createRoom("127.0.0.1",port_,nickname_,room_,password_,settings_);password_.clear();
            if(!joined){error_=session_.error();process_.closeWriteChannel();}emit changed();
        }
    });
    connect(&process_,&QProcess::errorOccurred,this,[this](QProcess::ProcessError error){
        if(error==QProcess::FailedToStart){deadline_.stop();busy_=hosting_=false;password_.clear();error_=QStringLiteral("无法启动本机引擎，请确认 SideraEngine.exe 与客户端放在同一目录。");emit changed();}
    });
    connect(&process_,qOverload<int,QProcess::ExitStatus>(&QProcess::finished),this,[this](int code,QProcess::ExitStatus exit){
        deadline_.stop();busy_=false;
        if(cancelled_){hosting_=ready_=false;error_.clear();emit changed();return;}
        if(replayJob_ && code==0 && exit==QProcess::NormalExit) {
            QFile file(work_.filePath("playback.bin"));
            if(!file.open(QIODevice::ReadOnly) || file.size()>64*1024*1024 || !session_.loadReplay(file.readAll()))error_=session_.error().isEmpty()?QStringLiteral("录像缓存读取失败"):session_.error();
            else {status_=QStringLiteral("录像已载入");emit replayAvailable(replaySource_);}
        } else if(error_.isEmpty() && (code!=0 || exit!=QProcess::NormalExit)) {
            const auto detail=QString::fromUtf8(stderr_).trimmed();
            error_=replayJob_ ? QStringLiteral("无法还原这份录像，请核对卡库和脚本版本。\n")+detail : detail;
        }
        if(error_.isEmpty() && exit==QProcess::CrashExit)error_=QStringLiteral("本机引擎意外停止");
        hosting_=false;ready_=false;password_.clear();emit changed();
    });
    connect(&session_,&DuelSession::changed,this,[this]{if(hosting_ && !session_.active()){process_.closeWriteChannel();hosting_=false;emit changed();}});
}
EngineService::~EngineService(){QObject::disconnect(&process_,nullptr,this,nullptr);process_.closeWriteChannel();if(!process_.waitForFinished(500)){process_.kill();process_.waitForFinished(500);}}
void EngineService::launch(const QStringList& arguments) {
    error_.clear();stdout_.clear();stderr_.clear();ready_=false;cancelled_=false;busy_=true;
    process_.setProgram(QDir(QCoreApplication::applicationDirPath()).filePath("SideraEngine.exe"));
    process_.setArguments(QStringList{"--data",root_}+arguments);
    process_.setWorkingDirectory(work_.path());process_.start();deadline_.start(replayJob_?60000:15000);emit changed();
}
bool EngineService::openReplay(const QUrl& file) {
    if(session_.active() || busy_ || process_.state()!=QProcess::NotRunning)return false;
    if(!file.isLocalFile() || !work_.isValid() || root_.isEmpty())return false;
    replaySource_=file;
    practiceJob_=false;replayJob_=true;status_=QStringLiteral("正在还原录像…");launch({"--replay",file.toLocalFile(),"--output",work_.filePath("playback.bin")});return true;
}
bool EngineService::savePracticeReplay(const QUrl& file) {
    if(!canSavePractice())return false;
    QSaveFile output(file.toLocalFile());
    if(!file.isLocalFile() || practiceReplay_.size()>0x80000+32 || !output.open(QIODevice::WriteOnly)
        || output.write(practiceReplay_)!=practiceReplay_.size() || !output.commit()) {
        error_=QStringLiteral("练习录像保存失败，请选择可写入的位置");emit changed();return false;
    }
    error_.clear();status_=QStringLiteral("练习录像已保存");emit replayAvailable(file);emit changed();return true;
}
bool EngineService::hostRoom(int port,const QString& nickname,const QString& room,const QString& password,const QVariantMap& settings) {
    if(session_.active() || busy_ || process_.state()!=QProcess::NotRunning)return false;
    try {if(port<1 || port>65535 || nickname.trimmed().isEmpty() || !work_.isValid() || root_.isEmpty())throw wire::Error("本机建房参数无效");wire::utf16(nickname,20);wire::utf16(room,20);wire::utf16(password,20);}
    catch(const std::exception& e){error_=QString::fromUtf8(e.what());emit changed();return false;}
    practiceJob_=false;replayJob_=false;port_=port;nickname_=nickname;room_=room;password_=password;settings_=settings;
    status_=QStringLiteral("正在启动本机房间…");launch({"--host",QString::number(port),"--work",work_.path()});return true;
}
void EngineService::cancel(){if(practiceJob_){stopPractice();return;}cancelled_=true;deadline_.stop();if(hosting_)session_.leave();replayJob_=false;process_.kill();busy_=hosting_=false;status_=QStringLiteral("已取消");emit changed();}
bool EngineService::startPractice(const QVariantMap& data) {
    return beginPractice(data,nullptr);
}
bool EngineService::startCustomPractice(const QVariantMap& data,const QVariantList& opening) {return beginPractice(data,&opening);}
bool EngineService::beginPractice(const QVariantMap& data,const QVariantList* opening) {
    if(busy_ || (session_.active() && !session_.practiceMode()) || (process_.state()!=QProcess::NotRunning && !practiceJob_))return false;
    DeckList deck;if(!DeckList::fromData(data,deck,error_) || !(error_=deck.validate()).isEmpty() || deck.zones[0].size()<5) {
        if(error_.isEmpty())error_=QStringLiteral("练习至少需要 5 张主卡组卡片");emit changed();return false;
    }
    if(opening) {
        if(opening->size()>20){error_=QStringLiteral("自定义起手最多 20 张");emit changed();return false;}
        auto remaining=deck.zones[0];
        bool valid=!opening->isEmpty();
        for(const auto& code:*opening)valid=remaining.removeOne(code.toUInt()) && valid;
        if(!valid){error_=QStringLiteral("请选择主卡组中实际存在的起手卡片");emit changed();return false;}
    }
    practiceDeck_=deck.data();if(opening)practiceDeck_["opening"]=*opening;
    practiceReplay_.clear();
    practiceSeed_=QRandomGenerator::global()->generate();practiceResponses_.clear();practiceCheckpoints_.clear();
    return runPractice(true,true);
}
bool EngineService::undoPractice() {
    if(!canUndo())return false;
    practiceResponses_.resize(practiceCheckpoints_.takeLast());return runPractice(true);
}
bool EngineService::runPractice(bool reset,bool animateOpening) {
    if(root_.isEmpty() || !work_.isValid())return false;
    QJsonObject data=QJsonObject::fromVariantMap(practiceDeck_);data["seed"]=double(practiceSeed_);
    data["reset"]=reset;
    QJsonArray responses;for(const auto& response:practiceResponses_)responses.append(QString::fromLatin1(response.toBase64()));data["responses"]=responses;
    QFile file(work_.filePath("practice.json"));
    if(!file.open(QIODevice::WriteOnly) || file.write(QJsonDocument(data).toJson())<0){error_=QStringLiteral("无法写入练习记录");emit changed();return false;}
    file.close();practiceReset_=reset;practiceOpening_=animateOpening;practiceJob_=true;replayJob_=false;status_=QStringLiteral("正在恢复练习…");
    if(process_.state()==QProcess::Running) {
        error_.clear();busy_=true;cancelled_=false;deadline_.start(15000);
        if(process_.write("STEP\n")!=5){busy_=false;deadline_.stop();error_=QStringLiteral("练习引擎连接中断");emit changed();return false;}
        emit changed();
    } else launch({"--practice-live",file.fileName(),"--output",work_.filePath("practice.bin")});
    return true;
}
void EngineService::stopPractice() {
    if(!practiceJob_ && !session_.practiceMode())return;
    cancelled_=true;deadline_.stop();process_.kill();process_.waitForFinished(1000);
    session_.leave();practiceJob_=false;busy_=false;practiceResponses_.clear();practiceCheckpoints_.clear();practiceReplay_.clear();error_.clear();emit changed();
}
}
