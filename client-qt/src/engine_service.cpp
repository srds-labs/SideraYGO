#include "engine_service.h"
#include "practice_probe.h"
#include "replay_setup.h"
#include "replay_index.h"
#include "resource_update.h"
#include <QCryptographicHash>
#include <QFileSystemWatcher>
#include <QFutureWatcher>
#include <QtConcurrentRun>
#include <QRegularExpression>
#include <QCoreApplication>
#include <QDebug>
#include <QFile>
#include "player_files.h"
#include <QDir>
#include <QFileInfo>
#include <QNetworkInterface>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QRandomGenerator>
#include <QSaveFile>
#include <algorithm>
#ifdef Q_OS_WIN
#include <qt_windows.h>
#endif
namespace sidera {
namespace {
QByteArray releaseFile(const QString& path,int limit) {
    validateResourceLocation(path);
    QFile file(path);
    if(!file.open(QIODevice::ReadOnly) || file.size()>limit)return {};
    return file.read(limit);
}
// An atomic current.txt switch is also used for full client upgrades and rollbacks.
// Only the signed updater records an engine-only transition from this exact build.
QString readyEngine(const QString& program) {
    const QDir running(program);
    const auto previous=running.dirName();
    QDir install=running;
    static const QRegularExpression version("^[0-9a-f]{32}$");
    if(!version.match(previous).hasMatch() || !install.cdUp() || install.dirName()!="versions" || !install.cdUp())return {};
    try {
        const auto next=QString::fromLatin1(releaseFile(install.filePath("current.txt"),64).trimmed());
        if(next==previous || !version.match(next).hasMatch())return {};
        const QDir target(install.filePath("versions/"+next));
        const auto state=[](const QDir& directory) {
            return QJsonDocument::fromJson(releaseFile(directory.filePath("release.json"),16384)).object();
        };
        const auto old=state(running),updated=state(target);
        const auto change=updated["engineUpdate"].toObject();
        if(change["from"].toString()!=previous || old["build"].toInt()<1 || updated["build"].toInt()<=old["build"].toInt()
           || old["publicKey"].toString().isEmpty() || updated["publicKey"]!=old["publicKey"])return {};
        QFile engine(target.filePath("SideraEngine.exe"));
        validateResourceLocation(engine.fileName());
        QCryptographicHash hash(QCryptographicHash::Sha256);
        if(!engine.open(QIODevice::ReadOnly) || !engine.size() || !hash.addData(&engine)
           || hash.result().toHex()!=change["sha256"].toString().toLatin1().toLower())return {};
        return engine.fileName();
    } catch(const std::exception&) { return {}; }
}
}
void EngineService::watchEngineUpdates(const QString& programDirectory) {
    QDir install(programDirectory);
    if(!programDirectory_.isEmpty() || !QFileInfo(install.filePath("release.json")).isFile()
       || !install.cdUp() || install.dirName()!="versions" || !install.cdUp())return;
    programDirectory_=programDirectory;
    auto* watcher=new QFileSystemWatcher(this);
    // Watch the directory because replacing the pointer invalidates a file watch.
    auto refresh=[this] {
        auto candidate=readyEngine(programDirectory_);
        if(candidate==session_.engineProgram())candidate.clear();
        if(pendingEngine_==candidate)return;
        pendingEngine_=candidate;
        emit engineUpdateChanged();
    };
    connect(watcher,&QFileSystemWatcher::directoryChanged,this,refresh);
    watcher->addPath(install.absolutePath());
    refresh();
}
bool EngineService::applyEngineUpdate() {
    if(!engineUpdateReady() || session_.active() || busy_ || hosting_ || process_.state()!=QProcess::NotRunning)return false;
    const auto candidate=readyEngine(programDirectory_);
    const bool valid=candidate==pendingEngine_;
    if(valid)session_.engineOverride_=candidate;
    pendingEngine_.clear();
    emit engineUpdateChanged();
    return valid;
}
EngineService::EngineService(DuelSession& session,QObject* parent):QObject(parent),session_(session),work_(QDir::tempPath()+"/SideraEngine-XXXXXX") {
    connect(&session_,&DuelSession::stateChanged,this,[this]{
        // 只在发起手时记录第一次实际抽到的卡。之后加手、洗手和撤销都不改写。
        if(!practiceOpening_ || !session_.practiceMode() || !openingCodes_.isEmpty())return;
        const auto hand=session_.state().scene().value("ownHand").toList();
        if(hand.isEmpty())return;
        for(const auto& card:hand) {
            openingCodes_.append(card.toMap().value("code"));
            openingInstances_.append(card.toMap().value("instance"));
        }
        emit openingCodesChanged();
    });
    connect(&session_,&DuelSession::practiceResponse,this,[this](const QByteArray& response,bool userAction){
        if(!session_.practiceMode() || busy_)return;
        if(userAction)practiceCheckpoints_.append(Checkpoint{int(practiceResponses_.size()),int(handAdditions_.size())});
        practiceResponses_.append(response);runPractice(false);
    },Qt::QueuedConnection);
#ifdef Q_OS_WIN
    process_.setCreateProcessArgumentsModifier([](QProcess::CreateProcessArguments* args){args->flags|=CREATE_NO_WINDOW;});
#endif
    deadline_.setSingleShot(true);
    connect(&deadline_,&QTimer::timeout,this,[this]{
        error_=QStringLiteral("引擎处理超时，请检查录像与本地脚本版本是否匹配。");
        if(replayJob_ && process_.state()==QProcess::NotRunning) {
            ++replayGeneration_;
            busy_=false;
            publishResult();
        } else process_.kill();
    });
    connect(&process_,&QProcess::readyReadStandardError,this,[this]{stderr_+=process_.readAllStandardError();if(stderr_.size()>8192)stderr_=stderr_.right(8192);});
    connect(&process_,&QProcess::readyReadStandardOutput,this,[this]{
        stdout_+=process_.readAllStandardOutput();if(stdout_.size()>1024)stdout_=stdout_.right(1024);
        if(practiceJob_ && (stdout_.contains("STEP\n") || stdout_.contains("STEP\r\n"))) {
            stdout_.clear();deadline_.stop();
            QFile file(work_.filePath("practice.bin"));
            if(!file.open(QIODevice::ReadOnly) || file.size()>64*1024*1024) {
                busy_=false;error_=QStringLiteral("无法读取练习场面");emit changed();return;
            }
            const auto cache=file.readAll();
            const auto question=PracticeProbe::question(cache);
            if(takeoverInfo_.isEmpty() && !question.isEmpty()) {
                probe_=new PracticeProbe(process_.program(),root_,this,superPre_);
                if(probe_->start(question,work_.filePath("practice.json"),[this,cache](const QList<QByteArray>& sums){
                    probe_->deleteLater();probe_=nullptr;
                    presentPractice(cache,sums);
                }))return;
                delete probe_;probe_=nullptr;
            }
            presentPractice(cache);
            return;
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
        if(error==QProcess::FailedToStart && !cancelled_){deadline_.stop();busy_=hosting_=false;password_.clear();error_=QStringLiteral("无法启动本机引擎，请确认 SideraEngine.exe 与客户端放在同一目录。");publishResult();}
    });
    connect(&process_,qOverload<int,QProcess::ExitStatus>(&QProcess::finished),this,[this](int code,QProcess::ExitStatus exit){
        delete probe_;probe_=nullptr;
        deadline_.stop();busy_=false;
        if(cancelled_){hosting_=ready_=false;error_.clear();emit changed();return;}
        // 另起引擎从头还原，避免复用上一次的卡库、Lua 状态和部分输出。
        if(replayJob_ && code==2 && exit==QProcess::NormalExit && error_.isEmpty()) {
            if(!replayAttempts_.isEmpty()){tryReplay();return;}
            if(historyPending_){prepareReplayHistory();return;}
        }
        if(replayJob_ && code==0 && exit==QProcess::NormalExit && error_.isEmpty()) {
            QFile file(replayCachePath());
            if(!file.open(QIODevice::ReadOnly) || file.size()>64*1024*1024 || !session_.loadReplay(file.readAll()))error_=session_.error().isEmpty()?QStringLiteral("录像缓存读取失败"):session_.error();
            else {
                QFile marks(replayCachePath()+".decisions");
                if(marks.open(QIODevice::ReadOnly) && marks.size()<8*1024*1024)
                    for(const auto& value:QJsonDocument::fromJson(marks.readAll()).array()) {
                        const auto mark=value.toObject();
                        const int step=mark["step"].toInt(),response=mark["response"].toInt(-1);
                        if(step<1 || (!replayDecisions_.isEmpty() && step<replayDecisions_.last().first)
                           || response!=replayDecisions_.size()) {replayDecisions_.clear();break;}
                        replayDecisions_.append({step,response});
                    }
            }
        } else if(error_.isEmpty() && (code!=0 || exit!=QProcess::NormalExit)) {
            const auto detail=QString::fromUtf8(stderr_).trimmed();
            if(!takeoverInfo_.isEmpty())error_=QStringLiteral("接管未能继续，请撤销或重新载入录像。");
            else if(practiceJob_ && !session_.practiceMode()) {
                qWarning().noquote()<<"练习启动失败"<<detail;
                error_=QStringLiteral("练习未能开始，请检查卡组和游戏资源。");
            } else error_=replayJob_ && detail.isEmpty()?QStringLiteral("引擎未能还原录像"):detail;
        }
        if(error_.isEmpty() && exit==QProcess::CrashExit)error_=QStringLiteral("本机引擎意外停止");
        hosting_=false;ready_=false;password_.clear();publishResult();
    });
    connect(&session_,&DuelSession::changed,this,[this]{
        if(session_.replayMode())emit changed();
        if(hosting_ && !session_.active()){process_.closeWriteChannel();hosting_=false;emit changed();}
        if(session_.inLobby() && !busy_ && !hosting_ && !error_.isEmpty()) {
            error_.clear();
            emit changed();
        }
    });
}
void EngineService::publishResult() {
    // 所有重建尝试结束后才读取本次录像的事件。能播放时不触发引擎更新检查。
    if(replayJob_ && !cancelled_ && (error_.isEmpty() || loadRecordedEvents())) {
        replayJob_=false;
        error_.clear();status_=QStringLiteral("录像已载入");
        if(!playerRoot_.isEmpty() && session_.replayWinner()>=0)
            rememberReplayWinner(QDir(playerRoot_).filePath("replay"),work_.filePath("source.yrp"),session_.replayWinner());
        emit replayAvailable(replaySource_);
        emit changed();
        return;
    }
    if(!error_.isEmpty() && !cancelled_)emit engineFailed();
    // 启动失败或进程结束后不再有练习任务，已进入的练习仍可撤销或退出。
    if(practiceJob_) {
        practiceJob_=false;
        status_.clear();
    }
    // 录像错误只交给发起播放的录像库，避免脚本日志常驻首页或出现在联机窗口。
    if(replayJob_ && !error_.isEmpty()) {
        const auto detail=error_;
        error_.clear();status_.clear();
        emit replayFailed(detail);
    }
    replayJob_=false;
    emit changed();
}
void EngineService::presentPractice(const QByteArray& cache,const QList<QByteArray>& sums) {
    busy_=false;
    practiceReplay_.clear();
    if(!session_.loadPractice(cache,practiceReset_,practiceOpening_,sums,practiceResponses_,takeoverInfo_)) {
        practiceEvents_={};
        error_=session_.error();
    } else {
        // 录像与撤销点只来自正式练习，不包含试选。
        practiceEvents_.appendPractice(cache);
        QFile replay(work_.filePath("practice.bin.yrp"));
        if(!replay.open(QIODevice::ReadOnly) || replay.size()>0x80000+80+8*maxPracticeAdditions || (replay.peek(4)!="yrp1" && replay.peek(4)!="yrp2" && replay.peek(6)!="SYPR1\n"))
            error_=QStringLiteral("无法读取练习录像");
        else {practiceReplay_=replay.readAll();status_=takeoverInfo_.isEmpty()?QStringLiteral("自由练习"):QStringLiteral("录像接管");}
    }
    emit changed();
}
EngineService::~EngineService(){delete probe_;QObject::disconnect(&process_,nullptr,this,nullptr);process_.closeWriteChannel();if(!process_.waitForFinished(500)){process_.kill();process_.waitForFinished(500);}}
void EngineService::launch(const QStringList& arguments) {
    error_.clear();stdout_.clear();stderr_.clear();ready_=false;cancelled_=false;busy_=true;
    process_.setProgram(session_.engineProgram());
    process_.setArguments(QStringList{"--data",root_,"--super-pre",superPre_}+arguments);
    process_.setWorkingDirectory(work_.path());
    // Windows 上启动失败可同步通知，先设置超时，避免播放成功后又留下计时器。
    deadline_.start(replayJob_?int(replayBudget_.remainingTime()):!takeoverInfo_.isEmpty()?60000:15000);
    process_.start();
    emit changed();
}
bool EngineService::openReplay(const QUrl& file) {
    if(session_.active() || busy_ || process_.state()!=QProcess::NotRunning)return false;
    if(!file.isLocalFile() || !work_.isValid() || root_.isEmpty())return false;
    if(QFileInfo(file.toLocalFile()).size()>replayFileLimit){error_=QStringLiteral("录像文件过大，无法载入。");emit changed();return false;}
    QFile::remove(work_.filePath("source.yrp"));
    if(!QFile::copy(file.toLocalFile(),work_.filePath("source.yrp")))return false;
    replaySource_=file;replayDecisions_.clear();takeoverInfo_.clear();takeoverPrefix_.clear();
    practiceJob_=false;replayJob_=true;cancelled_=false;
    ++replayGeneration_;
    replayBudget_=QDeadlineTimer(60000,Qt::PreciseTimer);
    replayOverlays_.clear();
    historyPending_=!superPre_.isEmpty();
    replayAttempts_={QStringList{}};
    if(!superPre_.isEmpty())replayAttempts_.append(QStringList{"--formal"});
    tryReplay();
    return true;
}
void EngineService::setReplayPreparation(QThread* thread) {
    replayPreparation_=thread;
}
void EngineService::prepareReplayHistory() {
    busy_=true;
    status_=QStringLiteral("正在匹配录像脚本…");
    const auto generation=replayGeneration_;
    // 早于首次后台补齐就打开的旧录像，在同一预算内等候，正常回放不进入此路径。
    deadline_.start(int(replayBudget_.remainingTime()));
    if(replayPreparation_ && replayPreparation_->isRunning()) {
        connect(replayPreparation_,&QThread::finished,this,[this,generation]{
            if(replayJob_ && historyPending_ && generation==replayGeneration_)prepareReplayHistory();
        },Qt::ConnectionType(Qt::QueuedConnection|Qt::SingleShotConnection));
        if(replayPreparation_->isRunning())return;
    }
    historyPending_=false;
    auto* watcher=new QFutureWatcher<QList<replayScripts::Overlay>>(this);
    connect(watcher,&QFutureWatcherBase::finished,this,[this,watcher,generation] {
        watcher->deleteLater();
        if(!replayJob_ || generation!=replayGeneration_)return;
        deadline_.stop();
        replayOverlays_=watcher->result();
        for(const auto& overlay:std::as_const(replayOverlays_))
            replayAttempts_.append(QStringList{"--replay-scripts",overlay->path()});
        tryReplay();
    });
    watcher->setFuture(QtConcurrent::run(replayScripts::prepare,root_,superPre_,replayScripts_));
    emit changed();
}
bool EngineService::clearReplayOutput() {
    // 引擎异常退出可能只写完其中一个文件，每次尝试都要排除之前的缓存和决策。
    for(const auto& path:{replayCachePath(),replayCachePath()+".decisions"})
        if(QFile::exists(path) && !QFile::remove(path))return false;
    return true;
}
bool EngineService::loadRecordedEvents() {
    replayDecisions_.clear();
    if(!clearReplayOutput())return false;
    const auto cache=replayEventCache(work_.filePath("source.yrp"));
    if(cache.isEmpty())return false;
    // 视频导出也从这里复制。磁盘提交成功后再通知界面，绝不从旧文件回读。
    QSaveFile file(replayCachePath());
    if(!file.open(QIODevice::WriteOnly) || file.write(cache)!=cache.size() || !file.commit())return false;
    const auto failure=error_;
    error_.clear(); // loadReplay 会立即发出场面变化，不能把前一次重建错误带进回放界面。
    if(session_.loadReplay(cache))return true;
    error_=failure;
    QFile::remove(replayCachePath());
    return false;
}
void EngineService::tryReplay() {
    if(replayBudget_.hasExpired() || replayAttempts_.isEmpty()) {
        busy_=false;
        error_=replayBudget_.hasExpired()?QStringLiteral("录像还原超时"):QString::fromUtf8(stderr_).trimmed();
        if(error_.isEmpty())error_=QStringLiteral("引擎未能还原录像");
        publishResult();
        return;
    }
    if(!clearReplayOutput()) {
        busy_=false;error_=QStringLiteral("无法清理录像缓存");
        publishResult();
        return;
    }
    const auto attempt=replayAttempts_.takeFirst();replayArguments_=attempt;
    status_=attempt.isEmpty()?QStringLiteral("正在还原录像…"):QStringLiteral("正在匹配录像脚本…");
    launch(QStringList{"--replay",work_.filePath("source.yrp"),"--output",work_.filePath("playback.bin"),
        "--player-root",playerRoot_.isEmpty()?root_:playerRoot_}+attempt);
}
bool EngineService::saveCleanReplay(const QUrl& directory) {
    if(!session_.hasReplayChat() || !directory.isLocalFile())return false;
    QFile source(work_.filePath("source.yrp"));
    if(!source.open(QIODevice::ReadOnly))return false;
    const auto bytes=withoutReplayChat(source.readAll());
    if(bytes.isEmpty())return false;
    const QDir folder(directory.toLocalFile());
    const auto base=QFileInfo(replayFileName()).completeBaseName().left(90)+QStringLiteral("（无聊天）");
    for(int i=1;i<=999;++i) {
        const auto path=folder.filePath(base+(i==1?QString():QString(" (%1)").arg(i))+".yrp");
        if(!QFileInfo::exists(path))return writeNewReplay(QUrl::fromLocalFile(path),bytes);
    }
    return false;
}
bool EngineService::savePracticeReplay(const QUrl& file) {
    if(!canSavePractice())return false;
    // 接管标准录像保留可互通的对称起手，另存时标明是练习分支，不沿用原比赛的胜负与分组。
    auto room=takeoverInfo_.value("room").toJsonObject();
    const auto& state=session_.state();
    if(state.winner>=0 && state.winner<=2) {
        room["winner"]=state.winner;
        room["winReason"]=state.winReason;
    }
    const auto base=specialPracticeReplay() ? practiceReplay_ : attachReplayChat(practiceReplay_,{},{},room);
    const auto bytes=attachReplayEvents(base,practiceEvents_);
    if(bytes.size()>replayFileLimit || !writeNewReplay(file,bytes)) {
        error_=QStringLiteral("未能保存练习录像，请检查文件名和录像目录。");emit changed();return false;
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
    takeoverInfo_.clear();takeoverPrefix_.clear();
    practiceDeck_=deck.data();if(opening)practiceDeck_["opening"]=*opening;
    openingCodes_.clear();openingInstances_.clear();emit openingCodesChanged();
    practiceReplay_.clear();
    practiceSeed_=QRandomGenerator::global()->generate();practiceResponses_.clear();practiceCheckpoints_.clear();handAdditions_.clear();
    return runPractice(true,true);
}
bool EngineService::restartCurrentPractice() {
    if(!takeoverInfo_.isEmpty())return retryTakeover();
    if(!session_.practiceMode() || practiceDeck_.isEmpty())return false;
    const auto opening=practiceDeck_.value("opening").toList();
    return beginPractice(practiceDeck_,opening.isEmpty()?nullptr:&opening);
}
bool EngineService::retrySameDeal() {
    if(!takeoverInfo_.isEmpty())return retryTakeover();
    if(busy_ || !session_.practiceMode() || practiceDeck_.isEmpty())return false;
    // 保留练习牌表和原始随机种子，按本局的顺序重新发牌。
    practiceResponses_.clear();practiceCheckpoints_.clear();handAdditions_.clear();practiceReplay_.clear();
    return runPractice(true,true);
}
bool EngineService::addOpponentHand(quint32 code) {
    const auto& request=session_.request_;
    if(busy_ || !session_.practiceMode() || session_.takeoverMode() || practiceDeck_.isEmpty()
       || session_.state().winner>=0 || request.isEmpty() || request.value("localOnly").toBool()
       || !session_.handPlacement_.command.isEmpty() || !session_.summonDraft_.command.isEmpty()
       || !session_.pendingPresentation_.isEmpty() || session_.state().handSize(1)>=100
       || handAdditions_.size()>=maxPracticeAdditions || !session_.cardType)return false;
    const auto type=session_.cardType(code);
    // 衍生物和额外卡组怪兽不能作为手牌。
    if(!type || (type & (0x4000|0x40|0x2000|0x800000|0x4000000)))return false;
    const int step=int(practiceResponses_.size());
    practiceCheckpoints_.append(Checkpoint{step,int(handAdditions_.size())});
    handAdditions_.append({step,code});
    if(runPractice(false))return true;
    handAdditions_.removeLast();practiceCheckpoints_.removeLast();
    return false;
}
bool EngineService::undoPractice() {
    if(!canUndo())return false;
    const auto checkpoint=practiceCheckpoints_.takeLast();
    practiceResponses_.resize(checkpoint.responses);
    handAdditions_.resize(checkpoint.additions);
    return runPractice(true);
}
bool EngineService::runPractice(bool reset,bool animateOpening) {
    if(root_.isEmpty() || !work_.isValid())return false;
    reset=reset || process_.state()!=QProcess::Running;
    QJsonObject data=QJsonObject::fromVariantMap(practiceDeck_);data["seed"]=double(practiceSeed_);
    data["reset"]=reset;
    if(!takeoverInfo_.isEmpty()) {
        data["takeoverPrefix"]=int(takeoverPrefix_.size());
        data["replaySource"]=work_.filePath("source.yrp");
        data["playerRoot"]=playerRoot_.isEmpty()?root_:playerRoot_;
    }
    QJsonArray edits;
    for(const auto& add:handAdditions_)edits.append(QJsonArray{add.first,qint64(add.second)});
    data["handAdditions"]=edits;
    QJsonArray responses;for(const auto& response:practiceResponses_)responses.append(QString::fromLatin1(response.toBase64()));data["responses"]=responses;
    QFile file(work_.filePath("practice.json"));
    if(!file.open(QIODevice::WriteOnly) || file.write(QJsonDocument(data).toJson())<0){error_=QStringLiteral("无法写入练习记录");emit changed();return false;}
    file.close();practiceReset_=reset;practiceOpening_=animateOpening;practiceJob_=true;replayJob_=false;status_=QStringLiteral("正在恢复练习…");
    if(process_.state()==QProcess::Running) {
        error_.clear();busy_=true;cancelled_=false;deadline_.start(reset && !takeoverInfo_.isEmpty()?60000:15000);
        if(process_.write("STEP\n")!=5){busy_=false;deadline_.stop();error_=QStringLiteral("练习引擎连接中断");emit changed();return false;}
        emit changed();
    } else launch(QStringList{"--practice-live",file.fileName(),"--output",work_.filePath("practice.bin")}+(takeoverInfo_.isEmpty()?QStringList{}:replayArguments_));
    return true;
}
void EngineService::stopPractice() {
    if(!practiceJob_ && !session_.practiceMode())return;
    delete probe_;probe_=nullptr;
    cancelled_=true;deadline_.stop();process_.kill();process_.waitForFinished(1000);
    if(session_.practiceMode())session_.leave();
    practiceJob_=false;busy_=false;practiceDeck_.clear();practiceResponses_.clear();practiceCheckpoints_.clear();handAdditions_.clear();practiceReplay_.clear();error_.clear();emit changed();
    openingCodes_.clear();openingInstances_.clear();emit openingCodesChanged();takeoverInfo_.clear();takeoverPrefix_.clear();
}
int EngineService::takeoverResponse() const {
    if(!session_.replayMode() || session_.state().winner>=0)return -1;
    const int position=session_.replayPosition();
    if(position<1 || position>session_.replayLength())return -1;
    const int sourceStep=session_.replaySteps_[position-1].sourceStep;
    const auto mark=std::lower_bound(replayDecisions_.cbegin(),replayDecisions_.cend(),sourceStep,
        [](const QPair<int,int>& value,int step){return value.first<step;});
    return mark==replayDecisions_.cend()?-1:mark->second;
}
bool EngineService::canTakeOverReplay() const {return !busy_ && takeoverResponse()>=0;}
bool EngineService::takeOverReplay() {
    if(!canTakeOverReplay() || process_.state()!=QProcess::NotRunning)return false;
    try {
        const auto origin=readReplaySetup(work_.filePath("source.yrp"));
        const int count=takeoverResponse();wire::Reader r(origin.actions);QList<QByteArray> prefix;
        for(int i=0;i<count;++i) {const int n=r.u8();if(!n)throw wire::Error("录像响应缺失");prefix.append(r.take(n));}
        takeoverReturnPosition_=session_.replayPosition();takeoverReturnView_=session_.replayPerspective();
        takeoverReturnSpeed_=session_.replaySpeed();
        takeoverInfo_={{"perspective",session_.replayPerspective()},{"first",origin.first},{"second",origin.second}};
        takeoverInfo_["room"]=QJsonObject{{"source","takeover"},{"startLP",origin.lp},{"startHand",origin.hand},
            {"drawCount",origin.draw},{"options",qint64(origin.options)}};
        takeoverPrefix_=prefix;practiceResponses_=prefix;practiceCheckpoints_.clear();handAdditions_.clear();practiceReplay_.clear();practiceDeck_.clear();
        openingCodes_.clear();openingInstances_.clear();emit openingCodesChanged();session_.playReplay(false);
        return runPractice(true);
    } catch(const std::exception&) {error_=QStringLiteral("无法从此处接管，请重新载入录像后重试。");emit changed();return false;}
}
bool EngineService::swapTakeoverView() {
    if(busy_ || !session_.takeoverMode())return false;
    session_.swapTakeoverView();
    takeoverInfo_["perspective"]=session_.state().perspectivePlayer;
    emit changed();return true;
}
bool EngineService::returnToReplay() {
    if(busy_ || !session_.takeoverMode() || takeoverReturnPosition_<1)return false;
    QFile file(replayCachePath());
    if(!file.open(QIODevice::ReadOnly) || file.size()>64*1024*1024) {
        error_=QStringLiteral("无法返回原录像，请重新载入录像。");emit changed();return false;
    }
    const auto cache=file.readAll();
    // 缓存校验成功前保留当前牌桌；退出接管不经过离房或首页。
    if(!session_.loadReplay(cache,takeoverReturnPosition_,takeoverReturnView_)) {
        error_=QStringLiteral("无法返回原录像，请重新载入录像。");emit changed();return false;
    }
    cancelled_=true;deadline_.stop();delete probe_;probe_=nullptr;
    process_.kill();process_.waitForFinished(1000);
    session_.setReplaySpeed(takeoverReturnSpeed_);
    practiceJob_=busy_=false;practiceDeck_.clear();practiceResponses_.clear();practiceCheckpoints_.clear();handAdditions_.clear();practiceReplay_.clear();
    takeoverInfo_.clear();takeoverPrefix_.clear();openingCodes_.clear();openingInstances_.clear();
    error_.clear();status_=QStringLiteral("录像回放");emit openingCodesChanged();emit changed();return true;
}
bool EngineService::retryTakeover() {
    if(busy_ || !session_.takeoverMode())return false;
    practiceResponses_=takeoverPrefix_;practiceCheckpoints_.clear();handAdditions_.clear();practiceReplay_.clear();return runPractice(true);
}
}
