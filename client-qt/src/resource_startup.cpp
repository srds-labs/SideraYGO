#include "resource_startup.h"
#include "resource_update.h"
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQuickWindow>
#include <QEventLoop>
#include <QTimer>
#include <QImage>
#include <QDebug>

namespace sidera {
QString prepareResources(QGuiApplication& app,const QString& home,bool headless,bool offline,bool repair) {
    QString existing;
    try { existing=activeResourceRoot(home); }
    catch(const std::exception& e){qWarning("%s",e.what());return {};}
    if(offline){if(existing.isEmpty())qWarning("尚未下载资源，无法离线启动。");return existing;}
    ResourceUpdate update(home,repair);QEventLoop loop;QString result;
    QQmlApplicationEngine engine;QObject* window=nullptr;
    const bool quitOnClose=app.quitOnLastWindowClosed();app.setQuitOnLastWindowClosed(false);
    if(!headless){
        engine.loadFromModule("Sidera.Client","ResourceStartup");
        if(engine.rootObjects().isEmpty()){app.setQuitOnLastWindowClosed(quitOnClose);return {};}
        window=engine.rootObjects().first();
        QObject::connect(window,SIGNAL(retryRequested()),&update,SLOT(start()));
        QObject::connect(window,SIGNAL(offlineRequested()),&loop,SLOT(quit()));
        QObject::connect(window,SIGNAL(quitRequested()),&loop,SLOT(quit()));
        // 离线与退出分别记录结果，退出不自动启动旧版。
        QObject::connect(window,SIGNAL(offlineRequested()),window,SLOT(hide()));
    }
    QObject::connect(&update,&ResourceUpdate::started,&loop,[&]{if(window){window->setProperty("failed",false);window->setProperty("fraction",-1.0);window->setProperty("statusText",QStringLiteral("正在检查资源…"));}});
    QObject::connect(&update,&ResourceUpdate::progress,&loop,[&](const QString& text,double fraction){
        if(window){window->setProperty("statusText",text);window->setProperty("fraction",fraction);}else if(fraction<0 || fraction==1)qInfo().noquote()<<text;
    });
    QObject::connect(&update,&QThread::finished,&loop,[&]{
        if(update.succeeded){result=update.resultRoot;loop.quit();}
        else if(headless){qWarning().noquote()<<update.error;loop.quit();}
        else{window->setProperty("failed",true);window->setProperty("canUseExisting",!existing.isEmpty());window->setProperty("statusText",update.error);}
    });
    update.start();loop.exec();
    if(update.isRunning()){update.requestInterruption();update.wait();}
    if(result.isEmpty() && window && !window->property("visible").toBool())result=existing;
    app.setQuitOnLastWindowClosed(quitOnClose);
    return result;
}
int resourceStartupSmoke(QGuiApplication& app,const QString& capture) {
    QQmlApplicationEngine engine;engine.loadFromModule("Sidera.Client","ResourceStartup");
    if(engine.rootObjects().isEmpty())return 2;
    auto window=qobject_cast<QQuickWindow*>(engine.rootObjects().first());if(!window)return 2;
    window->setProperty("statusText",QStringLiteral("正在下载资源 480 / 1057 MB"));window->setProperty("fraction",0.454);
    QTimer::singleShot(500,&app,[&]{const auto image=window->grabWindow();app.exit(!image.isNull() && (capture.isEmpty() || image.save(capture))?0:2);});
    return app.exec();
}
}
