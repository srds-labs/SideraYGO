#pragma once
#include <QObject>
#include <QString>
#include <QVariantList>
#include <QVariantMap>

namespace sidera {

// 自定义联机页的本地记忆：最近一次成功进入的房间（地址、端口、入房参数）与最近一次使用的昵称。
// 数据只保存在本机 QSettings（connection/ 前缀），不参与任何网络请求，也不写入日志。
// 只有「成功进房」（收到服务器 0x12 确认）才会调用 rememberJoined，连接失败/取消不会调用。
class ConnectionHistory : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString lastNickname READ lastNickname NOTIFY changed)
    Q_PROPERTY(QVariantList entries READ entries NOTIFY changed)
public:
    explicit ConnectionHistory(QObject* parent = nullptr);

    QString lastNickname() const;
    QVariantList entries() const;
    // 最近一次成功进入的房间（可能为空）。
    QVariantMap latest() const;

    // 记录最近一次成功进房：写入入房历史并更新最近昵称（created=true 只更新昵称，不记入房参数）。
    Q_INVOKABLE void rememberJoined(const QString& address, int port, const QString& nickname, const QString& password, bool created = false);
    Q_INVOKABLE void rememberNickname(const QString& nickname);
    Q_INVOKABLE void removeEntry(int index);
    Q_INVOKABLE void clearEntries();
    // 清除入房历史与最近昵称（界面上的「清除历史」）。
    Q_INVOKABLE void clearAll();
    // 重新从 QSettings 读取（测试与外部修改后刷新界面用）。
    Q_INVOKABLE void reload();

    static constexpr int maxEntries = 20;
    static constexpr int maxNicknameUnits = 19;
    static constexpr int maxPasswordUnits = 19;

signals:
    void changed();

private:
    void load() const;
    void save() const;
    // 没有应用身份（未调用 initializeIdentity，例如部分单元测试）时不落盘，只在内存中保存。
    static bool persistent();
    mutable bool loaded_ = false;
    mutable QString nickname_;
    mutable QVariantList entries_;
};

} // namespace sidera
