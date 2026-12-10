#include "app_identity.h"
#include <QCoreApplication>
#include <QSettings>
#include <QStandardPaths>
#include <QDir>
#include <QFile>
#include <QSaveFile>
#include <QDebug>
namespace sidera {
bool migrateLegacyProfile(QSettings& previous,QSettings& current,const QString& previousDirectory,const QString& currentDirectory) {
    if(current.value("migration/ygoproQuickV1",false).toBool())return true;
    const auto source=QDir(previousDirectory).filePath("mycard-session.bin");
    const auto destination=QDir(currentDirectory).filePath("mycard-session.bin");
    if(QFile::exists(source) && !QFile::exists(destination)) {
        QFile input(source);
        if(!input.open(QIODevice::ReadOnly) || input.size()>65536 || !QDir().mkpath(currentDirectory))return false;
        const auto encrypted=input.readAll();QSaveFile output(destination);
        if(!output.open(QIODevice::WriteOnly) || output.write(encrypted)!=encrypted.size() || !output.commit())return false;
    }
    if(!current.contains("home/deck") && previous.contains("home/deck"))current.setValue("home/deck",previous.value("home/deck"));
    current.setValue("migration/ygoproQuickV1",true);current.sync();
    return current.status()==QSettings::NoError;
}
void initializeIdentity() {
    QCoreApplication::setApplicationName("YGOSidera");
    QCoreApplication::setApplicationVersion("0.1.0");
    QCoreApplication::setOrganizationName("SRDS");
    QSettings previous("YGOPro","YGOProQuick"),current;
    const auto legacy=QDir(QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)).filePath("YGOPro/YGOProQuick");
    if(!migrateLegacyProfile(previous,current,legacy,QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation)))
        qWarning("Sidera: legacy profile migration deferred; original data preserved");
}
}
