#include "app_identity.h"
#include <QCoreApplication>
#include <QSettings>
#include <QStandardPaths>
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QDebug>
namespace sidera {
bool migrateLegacyProfile(QSettings& previous,QSettings& current,const QString& previousDirectory,const QString& currentDirectory) {
    if(current.value("migration/sideraYgoV1",false).toBool())return true;
    const auto source=QDir(previousDirectory).filePath("mycard-session.bin");
    const auto destination=QDir(currentDirectory).filePath("mycard-session.bin");
    if(QFile::exists(source) && !QFile::exists(destination)) {
        QFile input(source);
        if(!input.open(QIODevice::ReadOnly) || input.size()>65536 || !QDir().mkpath(currentDirectory))return false;
        const auto encrypted=input.readAll();QSaveFile output(destination);
        if(!output.open(QIODevice::WriteOnly) || output.write(encrypted)!=encrypted.size() || !output.commit())return false;
    }
    if(!current.contains("home/deck") && previous.contains("home/deck"))current.setValue("home/deck",previous.value("home/deck"));
    current.setValue("migration/sideraYgoV1",true);current.sync();
    return current.status()==QSettings::NoError;
}
bool migratePreviousProfiles(QSettings& original,QSettings& intermediate,QSettings& current,
                             const QString& originalDirectory,const QString& intermediateDirectory,const QString& currentDirectory) {
    // 中间版本存在迁移标记但没有登录文件，表示用户可能已退出；不能回落到更老的账号。
    const bool hasIntermediate=intermediate.contains("migration/ygoproQuickV1")
        || intermediate.contains("home/deck")
        || QFile::exists(QDir(intermediateDirectory).filePath("mycard-session.bin"));
    return migrateLegacyProfile(hasIntermediate?intermediate:original,current,
                                hasIntermediate?intermediateDirectory:originalDirectory,currentDirectory);
}
int runningBuild(const QString& programDirectory) {
    // 更新可能已经切换了 current.txt，当前进程仍以自身目录的发行信息为准。
    QFile file(QDir(programDirectory).filePath("release.json"));
    if(!file.open(QIODevice::ReadOnly) || file.size()>16384)return 0;
    const auto release=QJsonDocument::fromJson(file.readAll()).object();
    return qMax(0,release.value("build").toInt());
}
void initializeIdentity() {
    QCoreApplication::setApplicationName("SideraYGO");
    QCoreApplication::setApplicationVersion("0.2.0");
    QCoreApplication::setOrganizationName("SRDS");
    QSettings original("YGOPro","YGOProQuick"),intermediate("SRDS","YGOSidera"),current;
    const QDir local(QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation));
    if(!migratePreviousProfiles(original,intermediate,current,local.filePath("YGOPro/YGOProQuick"),
                               local.filePath("SRDS/YGOSidera"),QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation)))
        qWarning("Sidera: legacy profile migration deferred; original data preserved");
}
}
