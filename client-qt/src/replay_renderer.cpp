#include "replay_video.h"
#include "client_controller.h"
#include "card_tone_provider.h"
#include "duel_audio.h"
#include "mp4_writer.h"
#include "replay_frame_clock.h"
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QSettings>
#include <QScopeGuard>
#include <cstdio>
#ifdef Q_OS_WIN
#include <qt_windows.h>
#endif

namespace sidera {
using namespace video;
#ifdef Q_OS_WIN
namespace {
void report(int value) {
    std::printf("%d\n",value);
    std::fflush(stdout);
}
// 双倍采样缩小后只补偿局部亮度。限制明暗变化，避免白字和卡框出现明显光边。
void restoreDetail(QImage& image) {
    const auto gray=image.convertToFormat(QImage::Format_Grayscale8);
    if(gray.isNull())return;
    for(int y=1;y<image.height()-1;++y) {
        const auto* row=gray.constScanLine(y);
        const auto* above=gray.constScanLine(y-1);
        const auto* below=gray.constScanLine(y+1);
        auto* pixels=reinterpret_cast<QRgb*>(image.scanLine(y));
        for(int x=1;x<image.width()-1;++x) {
            const int delta=qBound(-12,(4*row[x]-row[x-1]-row[x+1]-above[x]-below[x])/8,12);
            if(!delta)continue;
            const auto pixel=pixels[x];
            pixels[x]=qRgb(qBound(0,qRed(pixel)+delta,255),qBound(0,qGreen(pixel)+delta,255),
                           qBound(0,qBlue(pixel)+delta,255));
        }
    }
}
int encode(ClientController& client,const QString& path,int rate,int fps,int maxQP) {
    auto& session=client.duelSession();
    const int first=session.replayPosition()+1;
    const QSize size=frameSize(rate);
    // 短片按两倍宽高绘制后再采样回 1080p，降低斜置卡图和小字的锯齿。
    const QSize viewport=maxQP ? size*2 : QSize(1920,1080);
    Mp4Writer writer;
    DuelAudio audio;
    if(!writer.open(path,size,rate,fps,maxQP) || !audio.startOffline())return EncoderError;
    QObject::connect(&session,&DuelSession::soundRequested,&audio,[&](const QString& name){audio.play(client.soundPaths(name));});
    FrameClock clock;
    QQmlApplicationEngine engine;
    engine.addImageProvider("cardtone",new CardToneProvider);
    engine.rootContext()->setContextProperty("client",&client);
    QStringList portraits;
    QFile file("portraits.json");
    if(file.open(QIODevice::ReadOnly) && file.size()<=4*1024*1024) {
        const auto images=QJsonDocument::fromJson(file.readAll()).array();
        for(const auto& image:images) {
            const auto data=image.toString();
            portraits.append(data.startsWith("data:image/png;base64,")?data:QString());
        }
    }
    QVariantMap observers;
    QFile chatImages("observers.json");
    if(session.hasReplayChat() && chatImages.open(QIODevice::ReadOnly) && chatImages.size()<=16*1024*1024) {
        const auto images=QJsonDocument::fromJson(chatImages.readAll()).object();
        for(auto it=images.begin();it!=images.end();++it) {
            const auto png=it.value().toString();
            if(png.startsWith("data:image/png;base64,"))observers.insert(it.key(),png);
        }
    }
    engine.setInitialProperties({{"videoRendering",true},{"avatarLookupEnabled",false},{"videoPortraits",portraits},
                                 {"videoObservers",observers},
                                 {"width",viewport.width()},{"height",viewport.height()}});
    engine.loadFromModule("Sidera.Client","Main");
    auto* window=qobject_cast<QQuickWindow*>(engine.rootObjects().value(0));
    if(!window)return LoadError;
    processFrameEvents();
    session.setPresentationEnabled(true);
    qint64 due=first==1?0:500;
    int lastPercent=-1;
    for(qint64 frame=0;;++frame) {
        const qint64 ms=frame*1000/fps;
        // 帧间到期的动作在实际到期时启动，避免每一步都向上取整、累积误差。
        if(ms>=due && session.replayPosition()<session.replayLength()) {
            while(due<=ms && session.replayPosition()<session.replayLength()) {
                if(due>=clock.elapsed())clock.tick(due);
                processFrameEvents();
                const int previous=session.replayPosition();
                const int delay=session.advanceVideoStep();
                if(delay<0)return LoadError;
                if(previous==session.replayPosition()) {
                    if(ms-due>10000)return TimedOut;
                    break;
                }
                due=clock.elapsed()+delay;
                processFrameEvents();
            }
        }
        clock.tick(ms);
        processFrameEvents();
        if(session.replayPosition()==session.replayLength() && ms>=due+1000)break;
        auto image=window->grabWindow();
        if(image.isNull())return EncoderError;
        if(image.size()!=size)image=image.scaled(size,Qt::IgnoreAspectRatio,Qt::SmoothTransformation);
        image=std::move(image).convertToFormat(QImage::Format_RGB32);
        if(maxQP)restoreDetail(image);
        if(!writer.append(image,audio.mixFrames(Mp4Writer::sampleRate/fps)))return EncoderError;
        const int percent=qBound(0,99*(session.replayPosition()-first+1)/(session.replayLength()-first+1),99);
        if(lastPercent!=percent || frame%240==0){report(percent);lastPercent=percent;}
    }
    return writer.finish()?Ok:EncoderError;
}
}
#endif
int renderReplayVideo(const QStringList& args) {
#ifdef Q_OS_WIN
    const bool chat=args.size()==9 && args[8]=="--with-chat";
    if((args.size()!=8 && !chat) || QFileInfo::exists("video.mp4"))return LoadError;
    // Qt 会复用系统语言服务。两次加载牌桌之间释放 COM 会让重试访问失效的服务。
    if(FAILED(CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED)))return EncoderError;
    const auto com=qScopeGuard([]{CoUninitialize();});
    QTemporaryDir profile;
    if(!profile.isValid())return OutputError;
    QCoreApplication::setOrganizationName("SRDS.Tests");
    QCoreApplication::setApplicationName("SideraVideo");
    QSettings::setDefaultFormat(QSettings::IniFormat);
    QSettings::setPath(QSettings::IniFormat,QSettings::UserScope,profile.path());
    ClientController client;
    if(!client.loadResources(QUrl::fromLocalFile(args[2]),args[3],{}))return LoadError;
    QFile file("playback.bin");
    if(!file.open(QIODevice::ReadOnly) || file.size()>64*1024*1024)return LoadError;
    auto& session=client.duelSession();
    session.setReplaySpeed(args[7].toDouble());
    const int first=args[4].toInt(),last=args[5].toInt(),seat=args[6].toInt();
    if(!session.loadReplay(file.readAll(),0,0,chat) || !session.prepareVideoRange(first,last,seat))return LoadError;
    // 先按真实事件时长估算码率，包括批量移卡、音轨和封装余量。
    qint64 duration=first==1?1000:1500;
    while(session.replayPosition()<last) {
        const auto wait=session.advanceVideoStep();
        if(wait<0)return LoadError;
        duration+=wait;
    }
    int rate=bitrateForDuration(duration);
    int fps=frameRate(rate);
    int maxQP=maxQuantizer(rate);
    for(int attempt=0;attempt<3 && rate>=200000;++attempt) {
        QTemporaryDir stage(QDir::currentPath()+"/encode-XXXXXX");
        if(!stage.isValid())return OutputError;
        const auto path=stage.filePath("output.mp4");
        if(!session.prepareVideoRange(first,last,seat))return LoadError;
        const int result=encode(client,path,rate,fps,maxQP);
        if(result==EncoderError && maxQP) {
            maxQP=0;
            continue;
        }
        if(result==EncoderError && fps==60) {
            fps=30;
            continue;
        }
        if(result!=Ok)return result;
        const auto size=QFileInfo(path).size();
        if(size<=limit)return size>0 && QFile::rename(path,"video.mp4")?Ok:OutputError;
        // 短片超限先解除量化约束，保留原分辨率、帧率和码率预算。
        if(maxQP) {
            maxQP=0;
            continue;
        }
        rate=int((rate+audioBitrate)*limit*85/(size*100)-audioBitrate);
        fps=qMin(fps,frameRate(rate));
    }
    return SizeError;
#else
    Q_UNUSED(args)
    return EncoderError;
#endif
}
}
