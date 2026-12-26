#include "resource_startup.h"
#include "resource_update.h"
#include <QTest>
#include <QGuiApplication>
#include <QQuickWindow>
#include <QQuickStyle>
#include <QTemporaryDir>
#include <QDir>
#include <QLockFile>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTimer>
#include <QSignalSpy>
#include <QElapsedTimer>
#include <QScopeGuard>
#include <QCryptographicHash>
#include <QNetworkAccessManager>
#include <stdexcept>

class UnavailableUpdate : public sidera::ResourceUpdate {
public:
    using ResourceUpdate::ResourceUpdate;
    int delayMs=20;
    bool complete=false;
    QString failure=QStringLiteral("测试网络不可用");
    QString installedRoot;
protected:
    void run() override {
        emit progress(QStringLiteral("正在检查官方资源版本…"),-1);
        QElapsedTimer timer;timer.start();
        while(timer.elapsed()<delayMs && !isInterruptionRequested())msleep(5);
        error=failure;
        if(complete && !isInterruptionRequested()){succeeded=true;resultRoot=installedRoot;}
    }
};
class LiveCheckUpdate : public sidera::ResourceUpdate {
public:
    using ResourceUpdate::ResourceUpdate;
    bool simulateBlockedPort=false;
    int recoveredManifests=0;
protected:
    QByteArray fetch(QNetworkAccessManager& network,const QUrl& url,qint64 limit,QIODevice* output,const QByteArray& body,std::function<void(qint64)> onBytes) override {
        if(output || url.path().contains("metalinks") || url.path().contains("/update/update/"))throw std::runtime_error("live check stops before package download");
        if(simulateBlockedPort && url.port()==444)throw std::runtime_error("simulated blocked port");
        QElapsedTimer elapsed;elapsed.start();
        const auto report=qScopeGuard([&]{qInfo().noquote()<<url.host()+url.path()<<elapsed.elapsed()<<"ms";});
        const auto response=ResourceUpdate::fetch(network,url,limit,output,body,onBytes);
        if(url.port(443)==443 && url.path().contains("/checksums/") && response.contains("  "))++recoveredManifests;
        return response;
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
        const auto extra=home+"/super-pre/"+id;
        QDir().mkpath(extra+"/expansions/script");
        for(const auto& name:{"expansions/test-release.cdb","expansions/test-update.cdb","expansions/test-strings.conf",
                              "expansions/script/c1.lua","manifest.sha256"}) {
            QFile file(extra+"/"+name);if(!file.open(QIODevice::WriteOnly))return {};file.write("fixture");
        }
        QFile pointer(home+"/active.json");if(!pointer.open(QIODevice::WriteOnly))return {};
        pointer.write(QJsonDocument(QJsonObject{{"snapshot",id},{"superPreSnapshot",id}}).toJson());return root;
    }
    static QQuickWindow* startupWindow() {
        for(auto* window:QGuiApplication::topLevelWindows())if(window->metaObject()->indexOfSignal("quitRequested()")>=0)return qobject_cast<QQuickWindow*>(window);
        return nullptr;
    }
private slots:
    void initTestCase() { QQuickStyle::setStyle("Basic"); }
    void startupDistinguishesBusyAndUnwritableDirectories() {
        QTemporaryDir temp;
        QVERIFY(temp.isValid());
        QLockFile first(temp.filePath("session.lock")),second(temp.filePath("session.lock"));
        QVERIFY(sidera::lockResourceHome(temp.path(),first).isEmpty());
        QVERIFY(sidera::lockResourceHome(temp.path(),second).contains("正在运行"));
        QVERIFY(first.isLocked());
        QFile file(temp.filePath("blocked"));
        QVERIFY(file.open(QIODevice::WriteOnly));
        QLockFile blocked(file.fileName()+"/session.lock");
        const auto message=sidera::lockResourceHome(file.fileName(),blocked);
        QVERIFY(message.contains("写入"));
        QVERIFY(!message.contains(temp.path()));
    }
    void fatalStartupMessageHasNoDownloadOrRetry() {
        const auto message=QStringLiteral("无法写入游戏资源，请将整个游戏文件夹移到可写目录后重试。");
        QString displayed;
        bool retry=true,progress=true;
        QTimer action;
        action.setSingleShot(true);
        connect(&action,&QTimer::timeout,this,[&]{
            if(auto* window=startupWindow()) {
                const auto status=window->findChild<QObject*>("resourceStatus");
                const auto button=window->findChild<QObject*>("resourceRetry");
                const auto bar=window->findChild<QObject*>("resourceProgress");
                if(status)displayed=status->property("text").toString();
                if(button)retry=button->property("visible").toBool();
                if(bar)progress=bar->property("visible").toBool();
                window->close();
            }
        });
        action.start(0);
        sidera::showStartupError(message);
        QCOMPARE(displayed,message);
        QVERIFY(!retry && !progress);
        QVERIFY(!startupWindow());
    }
    void cachedStartupDoesNotEnterEventLoopOrStartNetwork() {
        QTemporaryDir temp;
        const auto expected = makeCachedResources(temp.path());
        QVERIFY(!expected.isEmpty());
        UnavailableUpdate update(temp.path());
        QSignalSpy started(&update, &QThread::started);
        QTimer sentinel;
        sentinel.setSingleShot(true);
        sentinel.start(0);
        const auto startup = sidera::prepareResources(*qGuiApp, temp.path(), false, false, false, &update);
        QCOMPARE(startup.root, expected);
        QVERIFY(startup.checkAfterFirstFrame);
        QVERIFY(sentinel.isActive());
        QCOMPARE(started.size(), 0);
        QVERIFY(!startupWindow());
    }
    void firstFrameStartsOnlyOneCheckAndFailureKeepsSession() {
        QTemporaryDir temp;
        const auto expected = makeCachedResources(temp.path());
        UnavailableUpdate update(temp.path());
        QQuickWindow window;
        QSignalSpy frames(&window, &QQuickWindow::frameSwapped);
        QSignalSpy started(&update, &QThread::started);
        sidera::afterFirstFrame(window, [&] { update.start(); });
        QCoreApplication::processEvents();
        QCOMPARE(started.size(), 0);
        window.show();
        QTRY_VERIFY(update.isFinished());
        QVERIFY(!update.succeeded);
        QVERIFY(frames.size() > 0);
        const auto before = frames.size();
        window.update();
        QTRY_VERIFY(frames.size() > before);
        QCOMPARE(started.size(), 1);
        QVERIFY(window.isVisible());
        QVERIFY(!startupWindow());
        QCOMPARE(sidera::activeResourceRoot(temp.path()), expected);
    }
    void stalledBackgroundCheckCanBeInterruptedOnExit() {
        QTemporaryDir temp;
        const auto expected = makeCachedResources(temp.path());
        UnavailableUpdate update(temp.path());
        update.delayMs = 5000;
        const auto startup = sidera::prepareResources(*qGuiApp, temp.path(), false, false, false, &update);
        QCOMPARE(startup.root, expected);
        QVERIFY(startup.checkAfterFirstFrame);
        update.start();
        update.requestInterruption();
        const bool stopped = update.wait(500);
        update.wait();
        QVERIFY(stopped);
        QCOMPARE(sidera::activeResourceRoot(temp.path()), expected);
    }
    void offlineDoesNotScheduleChecks() {
        QTemporaryDir temp;
        QVERIFY(sidera::prepareResources(*qGuiApp, temp.path(), false, true).root.isEmpty());
        const auto expected = makeCachedResources(temp.path());
        const auto startup = sidera::prepareResources(*qGuiApp, temp.path(), false, true);
        QCOMPARE(startup.root, expected);
        QVERIFY(!startup.checkAfterFirstFrame);
    }
    void formalOnlyCacheNeedsSuperPreBeforePlaying() {
        QTemporaryDir temp;makeCachedResources(temp.path());
        QVERIFY(QFile::remove(sidera::activeSuperPreRoot(temp.path())+"/expansions/test-release.cdb"));
        QVERIFY(sidera::prepareResources(*qGuiApp,temp.path(),false,true).root.isEmpty());
        UnavailableUpdate update(temp.path());update.complete=true;update.installedRoot=temp.filePath("installed");
        const auto startup=sidera::prepareResources(*qGuiApp,temp.path(),false,false,false,&update);
        QCOMPARE(startup.root,update.installedRoot);QVERIFY(!startup.checkAfterFirstFrame);
    }
    void explicitCancelStopsFirstInstall() {
        QTemporaryDir temp;
        UnavailableUpdate update(temp.path());
        update.delayMs = 2000;
        QTimer::singleShot(80, this, [] {
            if (auto* window = startupWindow()) QMetaObject::invokeMethod(window, "quitRequested");
        });
        QVERIFY(sidera::prepareResources(*qGuiApp,temp.path(),false,false,false,&update).root.isEmpty());
        QVERIFY(update.isFinished());
    }
    void firstInstallFailureStillRequiresResources() {
        QTemporaryDir temp;UnavailableUpdate update(temp.path());bool failed=false,canUseExisting=true;
        QTimer action;action.setSingleShot(true);connect(&action,&QTimer::timeout,this,[&]{if(auto* window=startupWindow()){
            failed=window->property("failed").toBool();canUseExisting=window->findChild<QObject*>("resourceOffline")!=nullptr;QMetaObject::invokeMethod(window,"quitRequested");
        }});action.start(150);
        QVERIFY(sidera::prepareResources(*qGuiApp,temp.path(),false,false,false,&update).root.isEmpty());QVERIFY(failed);QVERIFY(!canUseExisting);
    }
    void verifiedArchiveOpenFailureKeepsDownload() {
        QTemporaryDir temp;UnavailableUpdate update(temp.path());
        update.failure=QStringLiteral("无法读取资源包。");
        update.requestTrace={"extract verified=1 reason=open attempt=4"};
        QString displayed,retry;
        QTimer::singleShot(350,this,[&] {
            if(auto* window=startupWindow()){
                if(auto* status=window->findChild<QObject*>("resourceStatus"))displayed=status->property("text").toString();
                if(auto* button=window->findChild<QObject*>("resourceRetry"))retry=button->property("text").toString();
                const auto captures=qEnvironmentVariable("YGO_TEST_CAPTURE_DIR");
                if(!captures.isEmpty())window->grabWindow().save(captures+"/resource-open.png");
                QMetaObject::invokeMethod(window,"quitRequested");
            }
        });
        QVERIFY(sidera::prepareResources(*qGuiApp,temp.path(),false,false,false,&update).root.isEmpty());
        QVERIFY(displayed.contains("校验通过"));QCOMPARE(retry,QStringLiteral("继续解包"));
    }
    void firstInstallIdentifiesFailedManifest() {
        QTemporaryDir temp;UnavailableUpdate update(temp.path());
        update.failure=QStringLiteral("暂时无法获取正式版资源清单，请稍后重试。");
        update.requestTrace={"manifest sapi.moecube.com:443 HTTP=0 Qt=3 bytes=0"};
        bool copyVisible=false;
        QString displayed;
        QTimer::singleShot(180,this,[&] {
            if(auto* window=startupWindow()){
                if(auto* status=window->findChild<QObject*>("resourceStatus"))displayed=status->property("text").toString();
                if(auto* copy=window->findChild<QObject*>("copyResourceDiagnostics"))copyVisible=copy->property("visible").toBool();
                QMetaObject::invokeMethod(window,"quitRequested");
            }
        });
        QVERIFY(sidera::prepareResources(*qGuiApp,temp.path(),false,false,false,&update).root.isEmpty());
        QVERIFY2(displayed.contains(QStringLiteral("正式版资源清单")),qPrintable(displayed));
        QVERIFY(copyVisible);
    }
    void explicitBackgroundUpdateReportsFailure() {
        QTemporaryDir temp;makeCachedResources(temp.path());UnavailableUpdate update(temp.path());
        QVERIFY(sidera::prepareResources(*qGuiApp,temp.path(),true,false,false,&update).root.isEmpty());
    }
    void firstInstallWaitsForCompletionWithoutSecondCheck() {
        QTemporaryDir temp;
        UnavailableUpdate update(temp.path());
        update.complete = true;
        update.installedRoot = temp.filePath("installed");
        update.delayMs = 250;
        const auto startup = sidera::prepareResources(*qGuiApp, temp.path(), false, false, false, &update);
        QVERIFY(update.succeeded);
        QCOMPARE(startup.root, update.installedRoot);
        QVERIFY(!startup.checkAfterFirstFrame);
    }
    void liveMetadataOnStandardHttps() {
        if(!qEnvironmentVariableIsSet("SIDERA_TEST_LIVE_RESOURCE_STARTUP"))QSKIP("按需验证标准 HTTPS 端口");
        QTemporaryDir temp;LiveCheckUpdate update(temp.path());update.checkOnly=true;update.simulateBlockedPort=true;
        update.start();update.wait();
        QVERIFY2(update.succeeded,qPrintable(update.error));
        QCOMPARE(update.recoveredManifests,2);
    }
    void liveMetadataCheckDoesNotBlockCachedStartup() {
        if(!qEnvironmentVariableIsSet("SIDERA_TEST_LIVE_RESOURCE_STARTUP"))QSKIP("仅显式启用时检查真实资源服务器，不下载资源包");
        QFile manifest(qEnvironmentVariable("SIDERA_TEST_RESOURCE_MANIFEST"));QVERIFY(manifest.open(QIODevice::ReadOnly));
        const auto id=QString::fromLatin1(QCryptographicHash::hash(manifest.readAll(),QCryptographicHash::Sha256).toHex());
        QTemporaryDir temp;const auto expected=makeCachedResources(temp.path(),id);LiveCheckUpdate update(temp.path());update.checkOnly=true;QElapsedTimer elapsed;elapsed.start();
        QCOMPARE(sidera::prepareResources(*qGuiApp,temp.path(),false,false,false,&update).root,expected);
        QVERIFY(elapsed.elapsed() < 500);
        update.start();
        update.wait();
        QVERIFY2(update.succeeded, qPrintable(update.error));
        QCOMPARE(update.resultRoot, expected);
    }
};
QTEST_MAIN(ResourceStartupTest)
#include "resource_startup_test.moc"
