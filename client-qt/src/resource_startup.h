#pragma once
#include <QString>
class QGuiApplication;
namespace sidera {
class ResourceUpdate;
QString prepareResources(QGuiApplication& app, const QString& home, bool headless, bool offline, bool repair = false,
                         ResourceUpdate* updater = nullptr, int checkWaitMs = 3000);
int resourceStartupSmoke(QGuiApplication& app,const QString& capture);
}
