#pragma once
#include <QString>
class QGuiApplication;
namespace sidera {
QString prepareResources(QGuiApplication& app, const QString& home, bool headless, bool offline, bool repair = false);
int resourceStartupSmoke(QGuiApplication& app,const QString& capture);
}
