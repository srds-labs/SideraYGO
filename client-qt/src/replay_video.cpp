#include "replay_video.h"
#include "client_controller.h"
#include <QCoreApplication>
#include <QDesktopServices>
#include <QDir>
#include <QEvent>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QStandardPaths>
#include <QSet>
#ifdef Q_OS_WIN
#include <shlobj.h>
#endif

namespace sidera {
using namespace video;
void video::processFrameEvents() {
    QCoreApplication::processEvents();
    // 导出循环不会返回 Qt 主事件循环，processEvents 不会清走 QML destroy()
    // 排队的飞牌副本。拍下这一帧前让已结束的动画真正离开场景。
    QCoreApplication::sendPostedEvents(nullptr,QEvent::DeferredDelete);
}

ReplayVideo::ReplayVideo(ClientController& client,QString movies,QString program)
    :client_(client),movies_(movies.isEmpty()?QStandardPaths::writableLocation(QStandardPaths::MoviesLocation):movies),
     program_(program.isEmpty()?QCoreApplication::applicationFilePath():program) {
    portraitTimeout_.setSingleShot(true);
    connect(&portraitTimeout_,&QTimer::timeout,this,&ReplayVideo::encode);
    timeout_.setSingleShot(true);
    connect(&timeout_,&QTimer::timeout,this,[this]{process_.kill();});
    connect(&process_,&QProcess::readyReadStandardOutput,this,[this]{
        while(process_.canReadLine()) {
            bool ok=false;
            const int percent=process_.readLine().trimmed().toInt(&ok);
            if(!ok || percent<0 || percent>100)continue;
            progress_=percent;
            timeout_.start(120000);
            emit changed();
        }
    });
    process_.setStandardErrorFile(QProcess::nullDevice());
    connect(&process_,&QProcess::errorOccurred,this,[this](QProcess::ProcessError error){
        if(error==QProcess::FailedToStart)complete(EncoderError);
    });
    connect(&process_,&QProcess::finished,this,[this](int code,QProcess::ExitStatus status){
        complete(!timeout_.isActive()?TimedOut:status==QProcess::NormalExit?code:EncoderError);
    });
}
ReplayVideo::~ReplayVideo() {
    cancel();
    if(process_.state()!=QProcess::NotRunning)process_.waitForFinished();
}
QString ReplayVideo::savedPath() const {
    return QDir::toNativeSeparators(result_.toLocalFile());
}
bool ReplayVideo::revealVideo() const {
    if(result_.isEmpty())return false;
#ifdef Q_OS_WIN
    // 使用最终落盘的路径，包含片段范围及重名时追加的序号。
    const auto path=savedPath();
    if(auto* item=ILCreateFromPathW(path.toStdWString().c_str())) {
        const auto status=SHOpenFolderAndSelectItems(item,0,nullptr,0);
        ILFree(item);
        if(SUCCEEDED(status))return true;
    }
#endif
    return QDesktopServices::openUrl(folder());
}
void ReplayVideo::clearError() {
    if(!error_.isEmpty()){error_.clear();emit changed();}
}
void ReplayVideo::cancel() {
    if(!busy())return;
    cancelled_=true;
    if(!pending_.isEmpty())complete(Ok);
    else process_.kill();
}
void ReplayVideo::start(int first,int last,double speed,bool chat,const QStringList& portraits,const QVariantMap& observers,bool waitForPortraits) {
    auto& session=client_.duelSession();
    if(busy() || !session.replayMode() || first<1 || first>last || last>session.replayLength())return;
    error_.clear();result_=QUrl();progress_=0;cancelled_=false;
    const auto folder=movies_+"/Sidera YGO";
    if(movies_.isEmpty() || !QDir().mkpath(folder)){complete(OutputError);return;}
    job_=std::make_unique<QTemporaryDir>(folder+"/.export-XXXXXX");
    auto* engine=static_cast<EngineService*>(client_.engine());
    // 复制已成功还原的消息，关闭回放、改名或播放下一局都不影响本次导出。
    if(!job_->isValid() || !QFile::copy(engine->replayCachePath(),job_->filePath("playback.bin"))) {
        complete(OutputError);return;
    }
    baseName_=folder+"/"+QFileInfo(engine->replayFileName()).completeBaseName().left(90);
    if(first>1 || last<session.replayLength())baseName_+=QString(" (%1-%2)").arg(first).arg(last);
    // 等待头像期间允许切视角、离开或打开其他录像，之后不再读取当前对局。
    arguments_={"--render-replay",client_.dataRoot(),engine->superPreRoot(),
        QString::number(first),QString::number(last),QString::number(session.replayPerspective()),QString::number(speed)};
    const auto info=session.info();
    seatNames_=session.tagDuel()?info["tagNames"].toStringList()
        :QStringList{info["ownName"].toString(),info["opponentName"].toString()};
    portraits_=portraits;
    portraits_.resize(seatNames_.size());
    QSet<QString> requested;
    const auto request=[&](const QString& name,const QString& image) {
        if(!waitForPortraits || !image.isEmpty() || name.trimmed().isEmpty() || requested.contains(name))return;
        requested.insert(name);
        queued_.append(name);
    };
    for(int i=0;i<seatNames_.size();++i)request(seatNames_[i],portraits_[i]);
    if(chat && session.hasReplayChat()) {
        arguments_.append("--with-chat");
        for(const auto& name:session.replayObservers(first,last)) {
            const auto png=observers.value(name).toString();
            observerImages_.insert(name,png);
            request(name,png);
        }
    }
    if(queued_.isEmpty())return encode();
    while(!queued_.isEmpty() && pending_.size()<4)pending_.append(queued_.takeFirst());
    portraitTimeout_.start(12000);
    emit changed();
}
void ReplayVideo::providePortrait(int slot,const QString& name,const QString& png) {
    if(name.isEmpty() || pending_.value(slot)!=name)return;
    if(png.startsWith("data:image/png;base64,")) {
        for(int i=0;i<seatNames_.size();++i)
            if(seatNames_[i]==name && portraits_[i].isEmpty())portraits_[i]=png;
        if(observerImages_.contains(name) && observerImages_.value(name).toString().isEmpty())
            observerImages_[name]=png;
    }
    pending_[slot]=queued_.isEmpty()?QString():queued_.takeFirst();
    for(const auto& item:pending_)if(!item.isEmpty()){emit changed();return;}
    encode();
}
void ReplayVideo::encode() {
    portraitTimeout_.stop();
    pending_.clear();
    queued_.clear();
    if(!job_)return;
    // 单打按导出视角，双打按录像原始四席。空头像保留位置。
    QFile file(job_->filePath("portraits.json"));
    if(file.open(QIODevice::WriteOnly)) {
        file.write(QJsonDocument(QJsonArray::fromStringList(portraits_)).toJson(QJsonDocument::Compact));
        file.close();
    }
    QJsonObject images;
    for(auto it=observerImages_.cbegin();it!=observerImages_.cend();++it) {
        const auto png=it.value().toString();
        if(png.startsWith("data:image/png;base64,"))images.insert(it.key(),png);
    }
    if(!images.isEmpty()) {
        QFile observers(job_->filePath("observers.json"));
        if(observers.open(QIODevice::WriteOnly))
            observers.write(QJsonDocument(images).toJson(QJsonDocument::Compact));
    }
    process_.setWorkingDirectory(job_->path());
    timeout_.start(240000);
    process_.start(program_,arguments_);
    emit changed();
}
void ReplayVideo::complete(int code) {
    timeout_.stop();
    portraitTimeout_.stop();
    pending_.clear();queued_.clear();
    arguments_.clear();seatNames_.clear();portraits_.clear();observerImages_.clear();
    if(!cancelled_ && code==Ok && job_) {
        const auto path=job_->filePath("video.mp4");
        const auto size=QFileInfo(path).size();
        code=size>limit?SizeError:OutputError;
        if(size>0 && size<=limit)for(int i=1;i<=999;++i) {
            const auto dest=baseName_+(i==1?QString():QString(" (%1)").arg(i))+".mp4";
            if(QFileInfo::exists(dest))continue;
            if(QFile::rename(path,dest)){result_=QUrl::fromLocalFile(dest);code=Ok;}
            break;
        }
    }
    job_.reset();
    if(!cancelled_ && code!=Ok) {
        if(code==SizeError)error_=QStringLiteral("超过 30 MB，请缩短片段或加快倍速。");
        else if(code==OutputError)error_=QStringLiteral("无法保存视频，请检查视频目录和剩余空间。");
        else if(code==LoadError)error_=QStringLiteral("无法读取录像，请重新打开录像。");
        else if(code==TimedOut)error_=QStringLiteral("导出超时，请重试。");
        else error_=QStringLiteral("视频编码失败，请检查 Windows 媒体功能。");
    }
    emit changed();
}
}
