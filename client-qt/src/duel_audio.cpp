#include "duel_audio.h"
#include <QDir>
#include <QFile>
#include <QTextStream>
#include <QRandomGenerator>
#include <QRegularExpression>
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
    ~Impl() {
        for(auto& sound:effects)ma_sound_uninit(sound.get());
        if(musicLoaded)ma_sound_uninit(&music);
        if(initialized)ma_engine_uninit(&engine);
    }
};
DuelAudio::DuelAudio(QObject* parent):QObject(parent),impl_(std::make_unique<Impl>()) {
    timer_.setInterval(500);connect(&timer_,&QTimer::timeout,this,&DuelAudio::refresh);
}
DuelAudio::~DuelAudio()=default;
void DuelAudio::setRoot(const QString& root) {
    timer_.stop();impl_=std::make_unique<Impl>();root_=root;currentTrack_.clear();
    enabled_=musicEnabled_=true;soundVolume_=musicVolume_=1;
    QFile config(QDir(root).filePath("system.conf"));
    if(config.open(QIODevice::ReadOnly|QIODevice::Text)) {
        QTextStream stream(&config);
        while(!stream.atEnd()) {
            const auto parts=stream.readLine().split('=');if(parts.size()!=2)continue;
            bool ok=false;const int value=parts[1].trimmed().toInt(&ok);if(!ok)continue;
            const auto key=parts[0].trimmed();
            if(key=="enable_sound")enabled_=value!=0;else if(key=="enable_music")musicEnabled_=value!=0;
            else if(key=="sound_volume")soundVolume_=std::clamp(value,0,100)/100.f;
            else if(key=="music_volume")musicVolume_=std::clamp(value,0,100)/100.f;
        }
    }
    timer_.start();
}
bool DuelAudio::initialize() {
    if(impl_->initialized)return true;
    if(impl_->failed)return false;
    const auto config=ma_engine_config_init();
    if(ma_engine_init(&config,&impl_->engine)!=MA_SUCCESS) {impl_->failed=true;qWarning("音频设备初始化失败；继续静音运行");return false;}
    impl_->initialized=true;return true;
}
void DuelAudio::play(const QString& name,float rate) {
    static const QRegularExpression safe("^[a-z]+$");
    if(!enabled_ || !safe.match(name).hasMatch())return;
    const auto path=QDir(root_).filePath("sound/"+name+".wav");
    if(!QFile::exists(path) || !initialize())return;
    // 限制并发音效，避免快速接收聊天等消息无限占用设备资源。
    refresh();if(impl_->effects.size()>=32)return;
    auto sound=std::make_unique<ma_sound>();
    if(ma_sound_init_from_file_w(&impl_->engine,path.toStdWString().c_str(),MA_SOUND_FLAG_DECODE,nullptr,nullptr,sound.get())!=MA_SUCCESS)return;
    ma_sound_set_pitch(sound.get(),rate);
    ma_sound_set_volume(sound.get(),soundVolume_);ma_sound_start(sound.get());impl_->effects.push_back(std::move(sound));
}
void DuelAudio::setScene(const QString& scene) {
    if(scene_==scene)return;scene_=scene;currentTrack_.clear();
    if(impl_->musicLoaded){ma_sound_uninit(&impl_->music);impl_->musicLoaded=false;}
    refresh();
}
void DuelAudio::refresh() {
    for(auto it=impl_->effects.begin();it!=impl_->effects.end();) {
        if(ma_sound_at_end(it->get())){ma_sound_uninit(it->get());it=impl_->effects.erase(it);}else ++it;
    }
    if(!musicEnabled_ || scene_.isEmpty() || (impl_->musicLoaded && ma_sound_is_playing(&impl_->music)))return;
    const QDir base(QDir(root_).filePath("sound/BGM"));
    const QStringList extensions={"*.mp3","*.wav","*.flac"};
    auto files=QDir(base.filePath(scene_)).entryInfoList(extensions,QDir::Files);
    if(files.isEmpty() && scene_!="menu" && scene_!="deck")files=QDir(base.filePath("duel")).entryInfoList(extensions,QDir::Files);
    if(files.isEmpty())files=base.entryInfoList(extensions,QDir::Files);
    if(files.isEmpty() || !initialize())return;
    if(impl_->musicLoaded){ma_sound_uninit(&impl_->music);impl_->musicLoaded=false;}
    const auto path=files[QRandomGenerator::global()->bounded(int(files.size()))].absoluteFilePath();
    if(ma_sound_init_from_file_w(&impl_->engine,path.toStdWString().c_str(),MA_SOUND_FLAG_STREAM,nullptr,nullptr,&impl_->music)!=MA_SUCCESS)return;
    impl_->musicLoaded=true;currentTrack_=path;ma_sound_set_volume(&impl_->music,musicVolume_);ma_sound_start(&impl_->music);
}
}
