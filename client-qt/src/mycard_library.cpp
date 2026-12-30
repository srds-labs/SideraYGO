#include "mycard_library.h"
#include "resource_update.h"
#include <QDir>
#include <QFileInfo>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QUuid>

namespace sidera {
namespace {
bool usablePath(const QString& path) {
    if(path.isEmpty() || path.contains(QChar(0)) || path.startsWith("//") || !QDir::isAbsolutePath(path))return false;
#ifdef Q_OS_WIN
    if(path.size()<4 || !path[0].isLetter() || path.mid(1,2)!=":/" || path.indexOf(':',2)>=0)return false;
#endif
    try {validateResourceLocation(path);}
    catch(const std::exception&) {return false;}
    return true;
}

QMap<QString,QString> recordedPaths(const QString& file) {
    QMap<QString,QString> paths;
    if(!usablePath(file) || !QFileInfo(file).isFile())return paths;
    const auto connection="mycard-paths-"+QUuid::createUuid().toString(QUuid::WithoutBraces);
    {
        auto db=QSqlDatabase::addDatabase("QSQLITE",connection);
        db.setDatabaseName(file);
        db.setConnectOptions("QSQLITE_OPEN_READONLY;QSQLITE_BUSY_TIMEOUT=100");
        if(db.open()) {
            // local_json 还包含整套文件清单，只取安装目录。损坏的单条记录不影响其他客户端。
            QSqlQuery query(db);
            if(query.exec("SELECT id, CASE WHEN json_valid(local_json) THEN json_extract(local_json,'$.path') END "
                          "FROM app_local WHERE id IN ('ygopro','ygopro2','mdpro3')")) {
                while(query.next())paths.insert(query.value(0).toString(),query.value(1).toString());
            }
        }
    }
    QSqlDatabase::removeDatabase(connection);
    return paths;
}
}

MyCardLibrary MyCardLibrary::fromAppData(const QString& roaming) {
    if(roaming.isEmpty())return {};
    const auto base=QDir::fromNativeSeparators(roaming);
    return {base+"/MyCardLibrary",base+"/MyCard/data.db"};
}

QList<MyCardInstallation> MyCardLibrary::installations() const {
    QList<MyCardInstallation> result;
    const auto paths=recordedPaths(database);
    const auto add=[&](const QString& id,QString root) {
        root=QDir::fromNativeSeparators(root);
        if(root.startsWith("//") || root.split('/').contains(".."))return;
        root=QDir::cleanPath(root);
        if(!usablePath(root) || !QFileInfo(root).isDir() || QDir(root).isRoot())return;
        for(const auto& entry:result)
            if(QFileInfo(entry.root)==QFileInfo(root))return;
        result.append({id,root});
    };
    const QStringList ids{"ygopro","ygopro2","mdpro3"};
    for(const auto& id:ids)if(paths.contains(id))add(id,paths.value(id));
    if(!directory.isEmpty())for(const auto& id:ids)add(id,directory+"/"+id);
    return result;
}

QString MyCardInstallation::label() const {
    if(id=="ygopro")return "YGOPro";
    if(id=="ygopro2")return "YGOPro2";
    if(id=="mdpro3")return "MDPro3";
    return QDir(root).dirName();
}

QString MyCardInstallation::resourcePath(const QString& relative) const {
    if(id=="ygopro2") {
        if(relative=="cards.cdb")return root+"/cdb/cards.cdb";
        if(relative=="strings.conf" || relative=="lflist.conf")return root+"/config/"+relative;
        if(relative.startsWith("pics/field/"))return root+"/picture/"+relative.mid(5);
        if(relative.startsWith("pics/"))return root+"/picture/card/"+relative.mid(5);
    } else if(id=="mdpro3") {
        if(relative=="cards.cdb" || relative=="strings.conf")return root+"/Data/locales/zh-CN/"+relative;
        if(relative=="lflist.conf")return root+"/Data/lflist.conf";
        if(relative.startsWith("pics/"))return root+"/Picture/Art/"+relative.mid(5);
    }
    return root+"/"+relative;
}
}
