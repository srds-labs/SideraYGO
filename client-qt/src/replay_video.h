#pragma once
#include <QProcess>
#include <QSize>
#include <QTemporaryDir>
#include <QTimer>
#include <QUrl>
#include <QVariantMap>
#include <memory>

namespace sidera {
namespace video {
inline constexpr qint64 limit=30000000;
inline constexpr int audioBitrate=96000;
// 按所选片段的毫秒数分配预算，给封装和时长误差留出 10%。
constexpr int bitrateForDuration(qint64 ms) {
    return int(qMin<qint64>(24000000,limit*7200/ms-audioBitrate));
}
// 系统编码器即便有充足的码率也会压掉卡图细节。短片约束最高量化参数，
// 数值越小保留的细节越多。0 表示让编码器按平均码率自行分配。
constexpr int maxQuantizer(int bitrate) {
    if(bitrate>=20000000)return 2;
    if(bitrate>=13000000)return 4;
    if(bitrate>=10000000)return 8;
    if(bitrate>=8000000)return 12;
    if(bitrate>=6000000)return 14;
    return 0;
}
// 牌桌占左侧 3/4，右侧显示记分牌和记录。长局优先保留卡图和文字清晰度。
constexpr int frameRate(int bitrate) {return bitrate>=2400000?60:30;}
constexpr QSize frameSize(int bitrate) {
    if(bitrate>=1400000)return {1920,1080};
    if(bitrate>=600000)return {1280,720};
    return {960,540};
}
enum Result { Ok, LoadError, EncoderError, SizeError, OutputError, TimedOut };
void processFrameEvents();
}
class ClientController;

class ReplayVideo final : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(QStringList pendingPortraits READ pendingPortraits NOTIFY changed)
    Q_PROPERTY(int progress READ progress NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(QUrl folder READ folder NOTIFY changed)
    Q_PROPERTY(QString savedPath READ savedPath NOTIFY changed)
public:
    explicit ReplayVideo(ClientController& client,QString movies={},QString program={});
    ~ReplayVideo() override;
    bool busy() const {return bool(job_);}
    QStringList pendingPortraits() const {return pending_;}
    int progress() const {return progress_;}
    QString error() const {return error_;}
    QUrl result() const {return result_;}
    QUrl folder() const {return result_.adjusted(QUrl::RemoveFilename);}
    QString savedPath() const;
    Q_INVOKABLE bool revealVideo() const;
    Q_INVOKABLE void start(int first,int last,double speed,bool chat=false,const QStringList& portraits={},
                           const QVariantMap& observers={},bool waitForPortraits=false);
    Q_INVOKABLE void providePortrait(int slot,const QString& name,const QString& png);
    Q_INVOKABLE void cancel();
    Q_INVOKABLE void clearError();
signals:
    void changed();
private:
    void encode();
    void complete(int code);
    ClientController& client_;
    QProcess process_;
    QTimer timeout_,portraitTimeout_;
    QStringList arguments_,seatNames_,portraits_,pending_,queued_;
    QVariantMap observerImages_;
    std::unique_ptr<QTemporaryDir> job_;
    QString movies_,program_,baseName_,error_;
    QUrl result_;
    int progress_=0;
    bool cancelled_=false;
};
int renderReplayVideo(const QStringList& args);
}
