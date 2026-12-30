#pragma once
#include <QStringList>

namespace sidera {
struct MyCardInstallation {
    QString id, root;
    QString label() const;
    QString resourcePath(const QString& relative) const;
};

// 仅携带位置，数据库查询和文件系统检查留在调用方的后台线程。
struct MyCardLibrary {
    QString directory, database;
    static MyCardLibrary fromAppData(const QString& roaming);
    QList<MyCardInstallation> installations() const;
};
}
