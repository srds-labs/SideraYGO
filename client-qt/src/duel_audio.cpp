#include "duel_audio.h"
#include <QDir>
#include <QFile>
#include <QSettings>
#include <QTextStream>
#include <QRandomGenerator>
#include <QDebug>
#include <algorithm>
#include <vector>
#include "miniaudio.h"

namespace sidera {
struct DuelAudio::Impl {
    ma_engine engine{};
    bool initialized=false,failed=false,musicLoaded=false;
    ma_sound music{};
    std::vector<std::unique_ptr<ma_sound>> effects;
    QString root,scene;
    bool musicEnabled=true;
    float musicVolume=1;
    bool initialize();
    void refresh();
    void play(const QStringList& paths,int volume);
    ~Impl() {
        for(auto& sound:effects)ma_sound_uninit(sound.get());
        if(musicLoaded)ma_sound_uninit(&music);
        if(initialized)ma_engine_uninit(&engine);
    }
};
DuelAudio::DuelAudio(QObject* parent):QObject(parent),impl_(std::make_unique<Impl>()) {
    // 同一台混音器按请求顺序运行，设备初始化、文件回退、解码和释放都不阻塞牌桌。
    queue_.setMaxThreadCount(1);
    queue_.setExpiryTimeout(-1);
    timer_.setInterval(500);
    connect(&timer_,&QTimer::timeout,this,[this]{dispatch([](Impl& audio){audio.refresh();});});
}
DuelAudio::~DuelAudio() {
    queue_.clear();
    stopWorker();
}
void DuelAudio::stopWorker() {
    if(!workerStarted_)return;
    // Windows 的音频后端在初始化线程上创建 COM 上下文，必须在同一线程释放。
    queue_.start([this]{impl_.reset();});
    queue_.waitForDone();
    workerStarted_=false;
}
void DuelAudio::dispatch(std::function<void(Impl&)> command) {
    // 视频导出按采样帧推进。当前步的音效必须在 mixFrames 前准备好。
    if(offline_) {command(*impl_);return;}
    workerStarted_=true;
    queue_.start([this,command=std::move(command)]{command(*impl_);});
}
bool DuelAudio::startOffline() {
    timer_.stop();stopWorker();offline_=true;
    impl_=std::make_unique<Impl>();
    auto config=ma_engine_config_init();
    config.noDevice=MA_TRUE;
    config.channels=2;
    config.sampleRate=48000;
    impl_->initialized=ma_engine_init(&config,&impl_->engine)==MA_SUCCESS;
    if(impl_->initialized)ma_engine_set_volume(&impl_->engine,0.55f);
    return impl_->initialized;
}
QByteArray DuelAudio::mixFrames(int frames) {
    if(!offline_ || !impl_->initialized || frames<=0)return {};
    std::vector<float> pcm(frames*2);
    if(ma_engine_read_pcm_frames(&impl_->engine,pcm.data(),frames,nullptr)!=MA_SUCCESS)return {};
    QByteArray bytes(frames*4,Qt::Uninitialized);
    ma_pcm_f32_to_s16(bytes.data(),pcm.data(),frames*2,ma_dither_mode_none);
    return bytes;
}
void DuelAudio::setRoot(const QString& root) {
    timer_.stop();
    if(offline_)impl_.reset();
    offline_=false;
    root_=root;
    bool enabled=true;
    int volume=100;
    bool musicEnabled=true;float musicVolume=1;
    QFile config(QDir(root).filePath("system.conf"));
    if(config.open(QIODevice::ReadOnly|QIODevice::Text)) {
        QTextStream stream(&config);
        while(!stream.atEnd()) {
            const auto parts=stream.readLine().split('=');if(parts.size()!=2)continue;
            bool ok=false;const int value=parts[1].trimmed().toInt(&ok);if(!ok)continue;
            const auto key=parts[0].trimmed();
            if(key=="enable_sound")enabled=value!=0;else if(key=="enable_music")musicEnabled=value!=0;
            else if(key=="sound_volume")volume=value;
            else if(key=="music_volume")musicVolume=std::clamp(value,0,100)/100.f;
        }
    }
    workerStarted_=true;
    queue_.start([this,root,musicEnabled,musicVolume,scene=scene_]{
        impl_=std::make_unique<Impl>();
        impl_->root=root;
        impl_->musicEnabled=musicEnabled;
        impl_->musicVolume=musicVolume;
        impl_->scene=scene;
    });
    // 首次沿用资源配置，之后以玩家设置为准。视频导出单独离线混音，不加载此偏好。
    applySoundVolume(QSettings().value("audio/soundVolume",enabled ? volume : 0).toInt());
    timer_.start();
}
void DuelAudio::applySoundVolume(int percent) {
    percent=std::clamp(percent,0,100);
    if(soundVolume_==percent)return;
    soundVolume_=percent;
    dispatch([percent](Impl& audio){
        for(auto& sound:audio.effects)ma_sound_set_volume(sound.get(),percent/100.f);
    });
    emit soundVolumeChanged();
}
void DuelAudio::setSoundVolume(int percent) {
    if(soundVolume_==percent)return;
    applySoundVolume(percent);
    if(!root_.isEmpty())QSettings().setValue("audio/soundVolume",soundVolume_);
}
bool DuelAudio::Impl::initialize() {
    if(initialized)return true;
    if(failed)return false;
    const auto config=ma_engine_config_init();
    if(ma_engine_init(&config,&engine)!=MA_SUCCESS) {failed=true;qWarning("音频设备初始化失败；继续静音运行");return false;}
    initialized=true;return true;
}
void DuelAudio::play(const QStringList& paths) {
    if(!soundVolume_ || paths.isEmpty())return;
    // 设备首次启动较慢时，排队中的音效也沿用混音器的并发上限。
    if(pendingEffects_>=32)return;
    ++pendingEffects_;
    dispatch([this,paths,volume=soundVolume_](Impl& audio){
        audio.play(paths,volume);
        --pendingEffects_;
    });
}
void DuelAudio::Impl::play(const QStringList& paths,int volume) {
    if(effects.size()>=32)refresh();
    if(effects.size()>=32)return;
    for(const auto& path:paths) {
        if(!QFileInfo(path).isFile())continue;
        if(!initialize())return;
        auto sound=std::make_unique<ma_sound>();
        if(ma_sound_init_from_file_w(&engine,path.toStdWString().c_str(),MA_SOUND_FLAG_DECODE,nullptr,nullptr,sound.get())!=MA_SUCCESS)continue;
        ma_sound_set_volume(sound.get(),volume/100.f);
        ma_sound_start(sound.get());
        effects.push_back(std::move(sound));
        return;
    }
}
void DuelAudio::setScene(const QString& scene) {
    if(scene_==scene)return;
    scene_=scene;
    dispatch([scene](Impl& audio){
        audio.scene=scene;
        if(audio.musicLoaded){ma_sound_uninit(&audio.music);audio.musicLoaded=false;}
        audio.refresh();
    });
}
void DuelAudio::Impl::refresh() {
    for(auto it=effects.begin();it!=effects.end();) {
        if(ma_sound_at_end(it->get())){ma_sound_uninit(it->get());it=effects.erase(it);}else ++it;
    }
    if(!musicEnabled || scene.isEmpty() || (musicLoaded && ma_sound_is_playing(&music)))return;
    const QDir base(QDir(root).filePath("sound/BGM"));
    const QStringList extensions={"*.mp3","*.wav","*.flac"};
    auto files=QDir(base.filePath(scene)).entryInfoList(extensions,QDir::Files);
    if(files.isEmpty() && scene!="menu" && scene!="deck")files=QDir(base.filePath("duel")).entryInfoList(extensions,QDir::Files);
    if(files.isEmpty())files=base.entryInfoList(extensions,QDir::Files);
    if(files.isEmpty() || !initialize())return;
    if(musicLoaded){ma_sound_uninit(&music);musicLoaded=false;}
    const auto path=files[QRandomGenerator::global()->bounded(int(files.size()))].absoluteFilePath();
    if(ma_sound_init_from_file_w(&engine,path.toStdWString().c_str(),MA_SOUND_FLAG_STREAM,nullptr,nullptr,&music)!=MA_SUCCESS)return;
    musicLoaded=true;ma_sound_set_volume(&music,musicVolume);ma_sound_start(&music);
}
}
