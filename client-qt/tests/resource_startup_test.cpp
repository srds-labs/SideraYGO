#include "resource_startup.h"
#include "resource_update.h"
#include <QTest>
#include <QGuiApplication>
#include <QQuickWindow>
#include <QQuickStyle>
#include <QTemporaryDir>
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTimer>
#include <QElapsedTimer>
#include <QCryptographicHash>
#include <QNetworkAccessManager>
#include <stdexcept>

class UnavailableUpdate : public sidera::ResourceUpdate {
public:
    using ResourceUpdate::ResourceUpdate;
    int delayMs=20;
    bool downloading=false,complete=false;
    QString installedRoot;
protected:
    void run() override {
        emit progress(QStringLiteral("正在检查官方资源版本…"),-1);
        if(downloading)emit versionCheckFinished();
        QElapsedTimer timer;timer.start();
        while(timer.elapsed()<delayMs && !isInterruptionRequested())msleep(5);
        error=QStringLiteral("测试网络不可用");
        if(complete && !isInterruptionRequested()){succeeded=true;resultRoot=installedRoot;}
    }
};
class LiveCheckUpdate : public sidera::ResourceUpdate {
public:
    using ResourceUpdate::ResourceUpdate;
protected:
    QByteArray fetch(QNetworkAccessManager& network,const QUrl& url,qint64 limit,QIODevice* output,const QByteArray& body,std::function<void(qint64)> onBytes) override {
        if(output || url.path().contains("metalinks") || url.path().contains("/update/update/"))throw std::runtime_error("live check stops before package download");
        return ResourceUpdate::fetch(network,url,limit,output,body,onBytes);
    }
};
class ResourceStartupTest : public QObject {
    Q_OBJECT
    QString makeCachedResources(const QString& home,const QString& id=QString(64,'a')) {
        const auto root=home+"/versions/"+id;
        QDir().mkpath(root+"/script");
        for(const auto& name:{"cards.cdb","strings.conf","lflist.conf","script/utility.lua"}){
            QFile file(root+"/"+name);if(!file.open(QIODevice::WriteOnly))return {};file.write("fixture");
        }
        QFile pointer(home+"/active.json");if(!pointer.open(QIODevice::WriteOnly))return {};
        pointer.write(QJsonDocument(QJsonObject{{"snapshot",id}}).toJson());return root;
    }
    static QQuickWindow* startupWindow() {
        for(auto* window:QGuiApplication::topLevelWindows())if(window->metaObject()->indexOfSignal("quitRequested()")>=0)return qobject_cast<QQuickWindow*>(window);
        return nullptr;
    }
private slots:
    void initTestCase() { QQuickStyle::setStyle("Basic"); }
    void cachedResourcesSurviveNetworkFailure() {
        QTemporaryDir temp;const auto expected=makeCachedResources(temp.path());QVERIFY(!expected.isEmpty());
        UnavailableUpdate update(temp.path());QTimer watchdog;watchdog.setSingleShot(true);
        connect(&watchdog,&QTimer::timeout,this,[]{if(auto* window=startupWindow())QMetaObject::invokeMethod(window,"quitRequested");});watchdog.start(500);
        QCOMPARE(sidera::prepareResources(*qGuiApp,temp.path(),false,false,false,&update,100),expected);
    }
    void stalledVersionCheckDoesNotBlockCachedStartup() {
        QTemporaryDir temp;const auto expected=makeCachedResources(temp.path());QVERIFY(!expected.isEmpty());
        UnavailableUpdate update(temp.path());update.delayMs=2000;QTimer watchdog;watchdog.setSingleShot(true);
        connect(&watchdog,&QTimer::timeout,this,[]{if(auto* window=startupWindow())QMetaObject::invokeMethod(window,"quitRequested");});watchdog.start(600);
        QElapsedTimer elapsed;elapsed.start();
        QCOMPARE(sidera::prepareResources(*qGuiApp,temp.path(),false,false,false,&update,100),expected);
        QVERIFY(elapsed.elapsed()<500);
    }
    void existingResourcesCanBeSelectedWhileChecking() {
        QTemporaryDir temp;const auto expected=makeCachedResources(temp.path());UnavailableUpdate update(temp.path());update.delayMs=2000;
        bool available=false;QTimer action;action.setSingleShot(true);
        connect(&action,&QTimer::timeout,this,[&]{
            if(auto* window=startupWindow()){
                auto* button=window->findChild<QObject*>("resourceOffline");available=button && button->property("visible").toBool();
                const auto capture=qEnvironmentVariable("YGO_TEST_CAPTURE_DIR");
                if(!capture.isEmpty())window->grabWindow().save(capture+"/resource-existing.png");
                QMetaObject::invokeMethod(window,available?"offlineRequested":"quitRequested");
            }
        });action.start(100);
        QCOMPARE(sidera::prepareResources(*qGuiApp,temp.path(),false,false,false,&update,1000),expected);QVERIFY(available);
    }
    void explicitCancelDoesNotLaunchExistingResources() {
        QTemporaryDir temp;makeCachedResources(temp.path());UnavailableUpdate update(temp.path());update.delayMs=2000;
        QTimer action;action.setSingleShot(true);connect(&action,&QTimer::timeout,this,[]{if(auto* window=startupWindow())QMetaObject::invokeMethod(window,"quitRequested");});action.start(50);
        QVERIFY(sidera::prepareResources(*qGuiApp,temp.path(),false,false,false,&update,1000).isEmpty());
    }
    void firstInstallFailureStillRequiresResources() {
        QTemporaryDir temp;UnavailableUpdate update(temp.path());bool failed=false,canUseExisting=true;
        QTimer action;action.setSingleShot(true);connect(&action,&QTimer::timeout,this,[&]{if(auto* window=startupWindow()){
            failed=window->property("failed").toBool();canUseExisting=window->property("canUseExisting").toBool();QMetaObject::invokeMethod(window,"quitRequested");
        }});action.start(150);
        QVERIFY(sidera::prepareResources(*qGuiApp,temp.path(),false,false,false,&update,50).isEmpty());QVERIFY(failed);QVERIFY(!canUseExisting);
    }
    void explicitBackgroundUpdateReportsFailure() {
        QTemporaryDir temp;makeCachedResources(temp.path());UnavailableUpdate update(temp.path());
        QVERIFY(sidera::prepareResources(*qGuiApp,temp.path(),true,false,false,&update,10).isEmpty());
    }
    void actualUpdateIsNotAbortedByVersionCheckDeadline() {
        QTemporaryDir temp;const auto expected=makeCachedResources(temp.path());UnavailableUpdate update(temp.path());
        update.downloading=true;update.complete=true;update.installedRoot=expected;update.delayMs=250;
        QCOMPARE(sidera::prepareResources(*qGuiApp,temp.path(),false,false,false,&update,50),expected);QVERIFY(update.succeeded);
    }
    void liveMetadataCheckDoesNotBlockCachedStartup() {
        if(!qEnvironmentVariableIsSet("SIDERA_TEST_LIVE_RESOURCE_STARTUP"))QSKIP("仅显式启用时检查真实资源服务器，不下载资源包");
        QFile manifest(qEnvironmentVariable("SIDERA_TEST_RESOURCE_MANIFEST"));QVERIFY(manifest.open(QIODevice::ReadOnly));
        const auto id=QString::fromLatin1(QCryptographicHash::hash(manifest.readAll(),QCryptographicHash::Sha256).toHex());
        QTemporaryDir temp;const auto expected=makeCachedResources(temp.path(),id);LiveCheckUpdate update(temp.path());QElapsedTimer elapsed;elapsed.start();
        QCOMPARE(sidera::prepareResources(*qGuiApp,temp.path(),false,false,false,&update),expected);
        QVERIFY2(elapsed.elapsed()<6000,qPrintable(QString::number(elapsed.elapsed())));qInfo("Live cached startup completed in %lld ms",elapsed.elapsed());
    }
};
QTEST_MAIN(ResourceStartupTest)
#include "resource_startup_test.moc"
