#pragma once
#include <QString>
class QGuiApplication;
namespace sidera {
QString prepareResources(QGuiApplication& app, const QString& home, bool headless, bool offline);
int resourceStartupSmoke(QGuiApplication& app,const QString& capture);
}
