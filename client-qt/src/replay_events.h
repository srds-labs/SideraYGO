#pragma once
#include "replay_setup.h"

namespace sidera {
// 仅保存白名单内的可播放事件。没有有效开局时，后续增量不能另起一局。
class ReplayEvents {
public:
    void record(QByteArray message);
    bool appendPractice(const QByteArray& cache);
    bool matchesOpening(const ReplaySetup& setup) const;
    void interrupt() {frames_.clear();ended_=true;}
    bool complete() const {return ended_ && turn_ && !frames_.isEmpty();}
private:
    friend QByteArray attachReplayEvents(const QByteArray&,const ReplayEvents&);
    void append(const QByteArray& frame);
    QByteArray frames_,opening_;
    int count_=0;
    bool practice_=false,spectator_=false,turn_=false,ended_=false;
};

// 保存失败保留原录像。读取失败返回空，由调用方继续正常脚本重建。
QByteArray attachReplayEvents(const QByteArray& replay,const ReplayEvents& events);
QByteArray replayEventCache(const QString& file);
int replayEventWinner(const ReplaySetup& setup,const QByteArray& bytes);
}
