#pragma once
#include <QByteArray>
#include <QString>
#include <QtEndian>
#include <stdexcept>

namespace sidera::wire {
// 仅限本机练习与重建缓存，禁止写入网络或录像文件。
inline const QByteArray restrictionHeader=QByteArray::fromHex("fe535201");
// 旧格式首字节是玩家编号 0/1。扩展帧以独立标记和版本区分，沿用原来的帧分组。
inline const QByteArray restrictionParameters=restrictionHeader+QByteArray::fromHex("ff02");
// 网络边界统一做长度检查；异常不能把半包状态提交给界面。
struct Error : std::runtime_error { explicit Error(const char* text) : std::runtime_error(text) {} };
class Reader {
public:
    explicit Reader(QByteArray bytes) : bytes_(std::move(bytes)) {}
    int left() const { return int(bytes_.size()) - pos_; }
    void need(int n) const { if(n < 0 || n > left()) throw Error("协议数据被截断"); }
    quint8 u8() { need(1); return quint8(bytes_[pos_++]); }
    quint16 u16() { need(2); auto v = qFromLittleEndian<quint16>(bytes_.constData() + pos_); pos_ += 2; return v; }
    quint32 u32() { need(4); auto v = qFromLittleEndian<quint32>(bytes_.constData() + pos_); pos_ += 4; return v; }
    qint32 i32() { return qint32(u32()); }
    QByteArray take(int n) { need(n); auto b = bytes_.mid(pos_, n); pos_ += n; return b; }
    void skip(int n) { take(n); }
    void end() const { if(left()) throw Error("协议消息包含未识别的字段"); }
private:
    QByteArray bytes_;
    int pos_ = 0;
};
inline void u8(QByteArray& b, int v) { b.append(char(v)); }
inline void u16(QByteArray& b, quint16 v) { char p[2]; qToLittleEndian(v, p); b.append(p, 2); }
inline void u32(QByteArray& b, quint32 v) { char p[4]; qToLittleEndian(v, p); b.append(p, 4); }
inline QByteArray integer(qint32 v) { QByteArray b; u32(b, quint32(v)); return b; }
inline QByteArray utf16(const QString& s, int units) {
    if(s.size() >= units || s.contains(QChar(0))) throw Error("输入文本超过协议允许的长度");
    QByteArray b;
    for(int i = 0; i < units; ++i) u16(b, i < s.size() ? s[i].unicode() : 0);
    return b;
}
inline QString text(const QByteArray& b) {
    if(b.size() % 2) throw Error("UTF-16 字段长度错误");
    Reader r(b); QString s;
    while(r.left()) { auto c = r.u16(); if(!c) break; s.append(QChar(c)); }
    return s;
}
inline QByteArray packet(quint8 opcode, const QByteArray& body = {}) {
    if(body.size() > 65534) throw Error("消息过长");
    QByteArray b; u16(b, quint16(body.size() + 1)); u8(b, opcode); return b + body;
}
}
