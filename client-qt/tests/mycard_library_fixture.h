#pragma once
#include "mycard_library.h"
#include <QDir>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QTest>

inline void createMyCardRecords(const sidera::MyCardLibrary& library,const QMap<QString,QString>& records) {
    QVERIFY(QDir().mkpath(QFileInfo(library.database).path()));
    {
        auto db=QSqlDatabase::addDatabase("QSQLITE","library-test");
        db.setDatabaseName(library.database);
        QVERIFY(db.open());
        QSqlQuery q(db);
        QVERIFY(q.exec("CREATE TABLE app_local(id TEXT PRIMARY KEY,local_json TEXT NOT NULL,updated_at INTEGER)"));
        for(auto it=records.cbegin();it!=records.cend();++it) {
            QVERIFY(q.prepare("INSERT INTO app_local(id,local_json) VALUES(?,?)"));
            q.addBindValue(it.key());
            q.addBindValue(it.value().isNull()?QString("{"):QString::fromUtf8(QJsonDocument(
                QJsonObject{{"path",QDir::toNativeSeparators(it.value())}}).toJson(QJsonDocument::Compact)));
            QVERIFY(q.exec());
        }
    }
    QSqlDatabase::removeDatabase("library-test");
}
