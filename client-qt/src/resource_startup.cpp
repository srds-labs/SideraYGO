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
QString prepareResources(QGuiApplication& app,const QString& home,bool headless,bool offline,bool repair,ResourceUpdate* updater,int checkWaitMs) {
    QString existing;
    try { existing=activeResourceRoot(home); }
    catch(const std::exception& e){qWarning("%s",e.what());return {};}
    if(offline){if(existing.isEmpty())qWarning("尚未下载资源，无法离线启动。");return existing;}
    ResourceUpdate defaultUpdate(home,repair);auto& update=updater?*updater:defaultUpdate;QEventLoop loop;QString result;
    QQmlApplicationEngine engine;QObject* window=nullptr;
    QTimer checkDeadline;checkDeadline.setSingleShot(true);
    const bool canFallback=!headless && !existing.isEmpty();
    const bool quitOnClose=app.quitOnLastWindowClosed();app.setQuitOnLastWindowClosed(false);
    if(!headless){
        engine.loadFromModule("Sidera.Client","ResourceStartup");
        if(engine.rootObjects().isEmpty()){app.setQuitOnLastWindowClosed(quitOnClose);return {};}
        window=engine.rootObjects().first();
        window->setProperty("canUseExisting",!existing.isEmpty());
        QObject::connect(window,SIGNAL(retryRequested()),&update,SLOT(start()));
        QObject::connect(window,SIGNAL(offlineRequested()),&loop,SLOT(quit()));
        QObject::connect(window,SIGNAL(quitRequested()),&loop,SLOT(quit()));
    }
    QObject::connect(&checkDeadline,&QTimer::timeout,&loop,[&]{
        qWarning("资源版本检查等待超时，使用已有资源继续启动。");
        result=existing;update.requestInterruption();loop.quit();
    });
    QObject::connect(&update,&ResourceUpdate::versionCheckFinished,&checkDeadline,&QTimer::stop);
    QObject::connect(&update,&ResourceUpdate::started,&loop,[&]{if(window){window->setProperty("failed",false);window->setProperty("fraction",-1.0);window->setProperty("statusText",QStringLiteral("正在检查资源…"));}});
    QObject::connect(&update,&ResourceUpdate::progress,&loop,[&](const QString& text,double fraction){
        if(window){window->setProperty("statusText",text);window->setProperty("fraction",fraction);}else if(fraction<0 || fraction==1)qInfo().noquote()<<text;
    });
    QObject::connect(&update,&QThread::finished,&loop,[&]{
        checkDeadline.stop();
        if(update.succeeded){result=update.resultRoot;loop.quit();}
        else if(headless){qWarning().noquote()<<update.error;loop.quit();}
        else if(canFallback){qWarning().noquote()<<update.error;result=existing;loop.quit();}
        else{window->setProperty("failed",true);window->setProperty("canUseExisting",!existing.isEmpty());window->setProperty("statusText",update.error);}
    });
    if(canFallback)checkDeadline.start(qMax(1,checkWaitMs));
    update.start();loop.exec();checkDeadline.stop();
    if(update.isRunning()){update.requestInterruption();update.wait();}
    if(result.isEmpty() && window && window->property("useExistingRequested").toBool())result=existing;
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
