#include "connection_history.h"
#include <QCoreApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSettings>

namespace sidera {
namespace {
const QString kNicknameKey = QStringLiteral("connection/nickname");
const QString kHistoryKey = QStringLiteral("connection/history");

// 协议用 UTF-16 固定 20 单元（最多 19 个单元 + 结束符），且不允许内嵌 NUL。
// 截断时不留半个代理对，保证存下来的值仍能通过 wire::utf16 的校验。
QString clampUnits(const QString& value, int units) {
    QString text = value;
    text.remove(QChar(0));
    // 协议字段固定 20 个 UTF-16 单元且要求末尾留结束符，因此最多存 19 个单元。
    if (text.size() > units) text.truncate(units);
    // 不留下半个代理对（截断恰好切开一对，或输入本身以孤立高代理结尾）。
    if (!text.isEmpty() && text.back().isHighSurrogate()) text.chop(1);
    return text;
}

bool validPort(int port) { return port >= 1 && port <= 65535; }

QVariantMap makeEntry(const QString& address, int port, const QString& password) {
    QVariantMap entry;
    entry[QStringLiteral("address")] = address;
    entry[QStringLiteral("port")] = port;
    entry[QStringLiteral("password")] = password;
    entry[QStringLiteral("label")] = address + QStringLiteral(":") + QString::number(port)
        + (password.isEmpty() ? QString() : QStringLiteral(" ") + password);
    return entry;
}
}

ConnectionHistory::ConnectionHistory(QObject* parent) : QObject(parent) {}

bool ConnectionHistory::persistent() {
    // 未调用 initializeIdentity（部分单元测试）时不落盘，只在内存中保存。
    return QCoreApplication::instance() != nullptr
        && !QCoreApplication::organizationName().isEmpty()
        && !QCoreApplication::applicationName().isEmpty();
}

void ConnectionHistory::load() const {
    if (loaded_) return;
    loaded_ = true;
    nickname_.clear();
    entries_.clear();
    if (!persistent()) return;
    // ClientController 可能在测试设置 QSettings 路径前构造：所有读取都延迟到首次访问。
    QSettings settings;
    nickname_ = clampUnits(settings.value(kNicknameKey).toString(), maxNicknameUnits);
    const QByteArray raw = settings.value(kHistoryKey).toByteArray();
    if (raw.isEmpty()) return;
    const QJsonDocument doc = QJsonDocument::fromJson(raw);
    if (!doc.isArray()) return;
    for (const QJsonValue& value : doc.array()) {
        if (entries_.size() >= maxEntries) break;
        const QJsonObject object = value.toObject();
        const QString address = object.value(QStringLiteral("address")).toString().trimmed();
        const int port = object.value(QStringLiteral("port")).toInt(0);
        const QString password = clampUnits(object.value(QStringLiteral("password")).toString(), maxPasswordUnits);
        if (address.isEmpty() || address.size() > 255 || !validPort(port)) continue;
        entries_.append(makeEntry(address, port, password));
    }
}

void ConnectionHistory::save() const {
    if (!persistent()) return;
    QSettings settings;
    settings.setValue(kNicknameKey, nickname_);
    settings.setValue(kHistoryKey, QJsonDocument::fromVariant(entries_).toJson(QJsonDocument::Compact));
    settings.sync();
}

QString ConnectionHistory::lastNickname() const {
    load();
    return nickname_;
}

QVariantList ConnectionHistory::entries() const {
    load();
    return entries_;
}

QVariantMap ConnectionHistory::latest() const {
    load();
    return entries_.isEmpty() ? QVariantMap{} : entries_.constFirst().toMap();
}

void ConnectionHistory::rememberNickname(const QString& nickname) {
    load();
    const QString next = clampUnits(nickname.trimmed(), maxNicknameUnits);
    if (next.isEmpty() || next == nickname_) return;
    nickname_ = next;
    save();
    emit changed();
}

void ConnectionHistory::rememberJoined(const QString& address, int port, const QString& nickname, const QString& password, bool created) {
    load();
    bool dirty = false;
    const QString nextNickname = clampUnits(nickname.trimmed(), maxNicknameUnits);
    if (!nextNickname.isEmpty() && nextNickname != nickname_) {
        nickname_ = nextNickname;
        dirty = true;
    }
    // 创建房间的「房间密码」是房主自设的密码，和入房参数不是一回事：只记昵称，不进下拉历史。
    if (!created) {
        const QString host = address.trimmed();
        if (!host.isEmpty() && host.size() <= 255 && validPort(port)) {
            const QString param = clampUnits(password, maxPasswordUnits);
            QVariantList next;
            next.append(makeEntry(host, port, param));
            // 去重键 = 地址 + 端口 + 入房参数（参数不同视为不同的房间入口），重复项移到最前。
            for (const QVariant& value : entries_) {
                const QVariantMap old = value.toMap();
                if (old.value(QStringLiteral("address")).toString() == host
                    && old.value(QStringLiteral("port")).toInt() == port
                    && old.value(QStringLiteral("password")).toString() == param) continue;
                if (next.size() < maxEntries) next.append(old);
            }
            if (next != entries_) { entries_ = next; dirty = true; }
        }
    }
    if (!dirty) return;
    save();
    emit changed();
}

void ConnectionHistory::removeEntry(int index) {
    load();
    if (index < 0 || index >= entries_.size()) return;
    entries_.removeAt(index);
    save();
    emit changed();
}

void ConnectionHistory::clearEntries() {
    load();
    if (entries_.isEmpty()) return;
    entries_.clear();
    save();
    emit changed();
}

void ConnectionHistory::clearAll() {
    load();
    nickname_.clear();
    entries_.clear();
    if (persistent()) {
        QSettings settings;
        settings.remove(kNicknameKey);
        settings.remove(kHistoryKey);
        settings.sync();
    }
    emit changed();
}

void ConnectionHistory::reload() {
    loaded_ = false;
    load();
    emit changed();
}

} // namespace sidera
