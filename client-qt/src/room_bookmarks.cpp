#include "client_controller.h"
#include <QJsonArray>
#include <QJsonDocument>
#include <QSettings>
#ifdef Q_OS_WIN
#include <qt_windows.h>
#include <dpapi.h>
#endif

namespace sidera {
namespace {
const auto bookmarkKey=QStringLiteral("network/roomBookmarksV1");
const auto presetKey=QStringLiteral("network/roomPresetsV1");

// 参数可能本身就是房名。整份清单一起保护，避免地址或备注泄露参数。
QByteArray protect(QByteArray bytes,bool encrypt) {
#ifdef Q_OS_WIN
    DATA_BLOB input{DWORD(bytes.size()),reinterpret_cast<BYTE*>(bytes.data())},output{};
    const bool ok=encrypt
        ? CryptProtectData(&input,L"SideraYGO Rooms",nullptr,nullptr,nullptr,CRYPTPROTECT_UI_FORBIDDEN,&output)
        : CryptUnprotectData(&input,nullptr,nullptr,nullptr,nullptr,CRYPTPROTECT_UI_FORBIDDEN,&output);
    if(!ok)return {};
    QByteArray result(reinterpret_cast<const char*>(output.pbData),output.cbData);
    SecureZeroMemory(output.pbData,output.cbData);
    LocalFree(output.pbData);
    return result;
#else
    return {};
#endif
}
bool valid(const QVariantMap& r) {
    const auto name=r["name"].toString(),host=r["host"].toString();
    const int port=r["port"].toInt();
    return !name.trimmed().isEmpty() && name.size()<=64 && !host.trimmed().isEmpty() && host.size()<=255
        && port>=1 && port<=65535 && r["parameter"].toString().size()<=19;
}
bool readList(QSettings& settings,const QString& key,QVariantList& list) {
    const auto saved=QJsonDocument::fromJson(protect(settings.value(key).toByteArray(),false));
    if(!saved.isArray())return false;
    list=saved.array().toVariantList();
    for(const auto& row:list)if(!valid(row.toMap()))return false;
    return true;
}
bool writeList(const QString& key,const QVariantList& rooms) {
    QJsonArray list;
    for(const auto& row:rooms) {
        const auto r=row.toMap();
        if(!valid(r))return false;
        list.append(QJsonValue::fromVariant(r));
    }
    const auto encrypted=protect(QJsonDocument(list).toJson(QJsonDocument::Compact),true);
    if(encrypted.isEmpty())return false;
    QSettings settings;
    settings.setValue(key,encrypted);
    settings.sync();
    return settings.status()==QSettings::NoError;
}
}

QVariantMap ClientController::roomBookmarks() const {
    QSettings settings;
    QVariantList rooms,presets;
    if(settings.contains(bookmarkKey) && !readList(settings,bookmarkKey,rooms))return {};
    QVariantMap result{{"rooms",rooms}};
    // 缺少配置时用出厂列表，空列表表示用户已主动移除全部默认项。
    if(settings.contains(presetKey)) {
        if(!readList(settings,presetKey,presets))return {};
        result.insert("presets",presets);
    }
    if(settings.status()!=QSettings::NoError)return {};
    return result;
}
bool ClientController::saveRoomBookmarks(const QVariantList& rooms) {
    return writeList(bookmarkKey,rooms);
}
bool ClientController::saveRoomPresets(const QVariantList& presets) {
    return writeList(presetKey,presets);
}
}
