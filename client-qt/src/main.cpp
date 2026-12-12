#include "client_controller.h"
#include "card_tone_provider.h"
#include "app_identity.h"
#include "duel_audio.h"
#include "resource_startup.h"
#include "resource_update.h"
#include <QCommandLineParser>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QTimer>
#include <QImage>
#include <QLockFile>
#include <QSettings>
#include <QTemporaryDir>
#include <cstdio>
#include <cstring>
#include <memory>

int main(int argc, char* argv[]) {
    for(int i=1;i<argc;++i)if(std::strcmp(argv[i],"--update-resources")==0 || std::strcmp(argv[i],"--repair-resources")==0 || std::strcmp(argv[i],"--resource-startup-smoke")==0){qputenv("QT_QPA_PLATFORM","offscreen");qputenv("QT_QUICK_BACKEND","software");qputenv("QT_QPA_FONTDIR",(qEnvironmentVariable("SystemRoot")+"/Fonts").toUtf8());}
    // 截图或显卡兼容性诊断时可选择软件渲染；正常启动仍使用 Qt 默认后端。
    for(int i = 1; i < argc; ++i)
        if(std::strcmp(argv[i], "--software") == 0) qputenv("QT_QUICK_BACKEND", "software");
    qInstallMessageHandler([](QtMsgType, const QMessageLogContext&, const QString& message) {
        const auto utf8 = message.toUtf8();
        std::fprintf(stderr, "%s\n", utf8.constData());
        std::fflush(stderr);
    });
    QGuiApplication app(argc, argv);
    QGuiApplication::setApplicationDisplayName("Sidera YGO");
    QQuickStyle::setStyle("Basic");
    QCommandLineParser parser;
    parser.setApplicationDescription(QStringLiteral("Sidera YGO — SRDS"));
    parser.addOptions({{"help", QStringLiteral("显示帮助")},
                       {"resource-home", QStringLiteral("Sidera 自有资源和玩家数据目录"), "directory"},
                       {"update-resources", QStringLiteral("无窗口检查资源更新，无更新时快速退出")},
                       {"repair-resources", QStringLiteral("无窗口完整校验并修复自有资源，然后退出")},
                       {"offline", QStringLiteral("使用已有自有资源，跳过本次更新检查")},
                       {"resource-startup-smoke", QStringLiteral("离屏验证资源下载界面，不联网")},
                       {"data-root", QStringLiteral("包含 cards.cdb 的 YGOPro 资源目录"), "directory"},
                       {{"h", "host"}, QStringLiteral("服务器地址"), "host", "mygo.superpre.pro"},
                       {{"p", "port"}, QStringLiteral("服务器端口"), "port", "888"},
                       {{"n", "nickname"}, QStringLiteral("玩家昵称"), "name", "Player"},
                       {{"w", "password"}, QStringLiteral("房间入房参数"), "password"},
                       {{"d", "deck"}, QStringLiteral("卡组名称或文件"), "deck"},
                       {"deck-category", QStringLiteral("卡组子目录"), "category"},
                       {{"j", "join"}, QStringLiteral("启动后加入服务器")},
                       {{"k", "keep"}, QStringLiteral("离开房间后保留窗口（默认行为）")},
                       {"spectate", QStringLiteral("请求以观战身份加入")},
                       {"protocol-version", QStringLiteral("服务器协议版本，支持 0x 前缀"), "version", "0x1362"},
                       {"connection-check", QStringLiteral("验证入房后退出，仅供测试房间使用")},
                       {"smoke-test", QStringLiteral("载入窗口并执行本地交互检查后退出")},
                       {"home-smoke-test", QStringLiteral("验证启动首帧为空桌准备界面后退出")},
                       {"software", QStringLiteral("使用软件渲染兼容模式")},
                       {"capture", QStringLiteral("保存窗口截图，仅供本地验证"), "path"},
                       {"window-size", QStringLiteral("初始窗口大小，如 1280x800"), "size"}});
    parser.process(app);
    if(parser.isSet("help")) parser.showHelp();
    if(parser.isSet("resource-startup-smoke"))return sidera::resourceStartupSmoke(app,parser.value("capture"));
    if(parser.isSet("join") && (parser.value("host").isEmpty() || parser.isSet("smoke-test"))) {
        qWarning("连接需要指定服务器，且不能同时运行示例场面测试"); return 2;
    }
    QString root = parser.value("data-root");
    QString managedHome;
    std::unique_ptr<QLockFile> resourceSession;
    const bool resourceOnly=parser.isSet("update-resources") || parser.isSet("repair-resources");
    if(resourceOnly && (!root.isEmpty() || parser.isSet("offline") || parser.isSet("smoke-test") || parser.isSet("home-smoke-test") || parser.isSet("connection-check"))){qWarning("资源更新不能与其他启动模式同时使用。");return 2;}
    if(root.isEmpty() && !parser.isSet("smoke-test") && !parser.isSet("home-smoke-test") && !parser.isSet("connection-check")) {
        managedHome=parser.value("resource-home");
        if(managedHome.isEmpty())managedHome=sidera::resourceHomeForRuntime(QCoreApplication::applicationDirPath());
        managedHome=QDir(managedHome).absolutePath();
        try{sidera::validateResourceLocation(managedHome+"/session.lock");}catch(const std::exception& e){qWarning("%s",e.what());return 2;}
        if(!QDir().mkpath(managedHome)){qWarning("软件资源目录不可写。");return 2;}
        resourceSession=std::make_unique<QLockFile>(managedHome+"/session.lock");resourceSession->setStaleLockTime(0);
        if(!resourceSession->tryLock()){qWarning("此资源目录已有 Sidera 进程正在使用。");return 2;}
        root=sidera::prepareResources(app,managedHome,resourceOnly,parser.isSet("offline"),parser.isSet("repair-resources"));
        if(root.isEmpty())return 2;
        if(resourceOnly){qInfo().noquote()<<"Sidera resource update: PASS; root="+root;return 0;}
    }
    if(root.isEmpty())root=QCoreApplication::applicationDirPath();
    std::unique_ptr<QTemporaryDir> smokeProfile;
    if(parser.isSet("smoke-test") || parser.isSet("home-smoke-test")){
        // 无人值守验收不读取/迁移正式账号，也不更改用户的卡组选择。
        smokeProfile=std::make_unique<QTemporaryDir>();if(!smokeProfile->isValid())return 2;
        QCoreApplication::setOrganizationName("SRDS.Tests");QCoreApplication::setApplicationName("SideraSmoke");
        QSettings::setDefaultFormat(QSettings::IniFormat);QSettings::setPath(QSettings::IniFormat,QSettings::UserScope,smokeProfile->path());
    }else sidera::initializeIdentity();
    sidera::ClientController controller;
    if(!managedHome.isEmpty()) {
        // 离线启动和复用缓存时不一定执行资源更新，也需要可用的玩家目录。
        const auto user=managedHome+"/user";
        for(const auto& directory:{user+"/deck",user+"/replay"}) {
            try { sidera::validateResourceLocation(directory); }
            catch(const std::exception& e) { qWarning("%s",e.what());return 2; }
            if(!QDir().mkpath(directory)) {qWarning("无法创建本地数据目录");return 2;}
        }
        controller.setManagedUserRoot(user);
    }
    controller.duelSession().setPresentationEnabled(true);
    controller.loadData(QUrl::fromLocalFile(root));
    // 在 QML 窗口创建前准备首页，首帧不再短暂显示示例对局。
    if(!parser.isSet("smoke-test"))controller.enableHome();
    std::unique_ptr<sidera::DuelAudio> audio;
    // 后台自动验证不打开音频设备，也不打扰用户正在使用的电脑。
    if(QGuiApplication::platformName()!="offscreen" && !parser.isSet("smoke-test") && !parser.isSet("connection-check")) {
        audio=std::make_unique<sidera::DuelAudio>();audio->setRoot(controller.dataRoot());
        QObject::connect(&controller,&sidera::ClientController::catalogChanged,&app,[&]{audio->setRoot(controller.dataRoot());});
        QObject::connect(&controller,&sidera::ClientController::uiSoundRequested,audio.get(),[&](const QString& name){audio->play(name);});
        QObject::connect(&controller.duelSession(),&sidera::DuelSession::soundRequested,audio.get(),[&](const QString& name){
            const auto& session=controller.duelSession();
            audio->play(name,session.replayMode()?float(session.replaySpeed()):1.f);
        });
        const auto updateMusic=[&]{
            const auto info=controller.duelSession().info();QString scene="menu";
            if(info.value("finished").toBool())scene=info.value("winner").toInt()==0?"win":"lose";
            else if(controller.duelSession().inDuel()) {
                const auto own=info.value("ownLP").toLongLong(),other=info.value("opponentLP").toLongLong();
                scene=own>0 && other>0 && own<=other/2?"disadvantage":own>0 && other>0 && own>=other*2?"advantage":"duel";
            }
            audio->setScene(scene);
        };
        QObject::connect(&controller.duelSession(),&sidera::DuelSession::changed,&app,updateMusic);updateMusic();
    }
    QQmlApplicationEngine engine;
    engine.addImageProvider("cardtone", new sidera::CardToneProvider);
    bool qmlWarning = false;
    QObject::connect(&engine, &QQmlEngine::warnings, &app, [&qmlWarning](const QList<QQmlError>&) { qmlWarning = true; });
    engine.rootContext()->setContextProperty("client", &controller);
    engine.loadFromModule("Sidera.Client", "Main");
    if(engine.rootObjects().isEmpty()) return 1;
    auto window = qobject_cast<QQuickWindow*>(engine.rootObjects().first());
    if(!window) return 1;
    if(parser.isSet("window-size")) {
        const auto dimensions = parser.value("window-size").split('x');
        if(dimensions.size() == 2) window->resize(dimensions[0].toInt(), dimensions[1].toInt());
    }
    if(parser.isSet("join")) {
        auto& session=controller.duelSession();
        if(parser.isSet("deck")) {
            QString deck=parser.value("deck");
            if(!deck.endsWith(".ydk",Qt::CaseInsensitive)) deck+=".ydk";
            if(!QFileInfo(deck).isAbsolute()) {
                const auto category=parser.value("deck-category");
                deck=QDir(controller.deckDirectory().toLocalFile()).filePath(category.isEmpty()?deck:category+"/"+deck);
            }
            auto submitted=std::make_shared<bool>(false);
            QObject::connect(&session,&sidera::DuelSession::changed,&app,[&,deck,submitted]{
                if(session.joined()&&!session.observer()&&!*submitted) {
                    *submitted=true; session.submitDeck(QUrl::fromLocalFile(deck));
                }
            });
        }
        if(parser.isSet("connection-check")) {
            auto scheduled=std::make_shared<bool>(false);
            auto finished=std::make_shared<bool>(false);
            QObject::connect(&session,&sidera::DuelSession::changed,&app,[&,scheduled,finished]{
                if(*finished) return;
                if(!session.error().isEmpty()) {*finished=true;qWarning("Connection check: FAIL; %s",qPrintable(session.error()));app.exit(3);}
                else if(session.joined()&&!*scheduled) {
                    *scheduled=true;
                    QTimer::singleShot(1000,&app,[&,finished]{
                        if(*finished) return;
                        *finished=true;
                        const bool ok=session.joined()&&session.error().isEmpty();
                        qInfo("Connection check: %s; observer=%d",ok?"PASS":"FAIL",session.observer());
                        session.leave(); app.exit(ok?0:3);
                    });
                }
            });
            QTimer::singleShot(15000,&app,[&]{qWarning("Connection check: TIMEOUT");app.exit(3);});
        }
        QTimer::singleShot(0,&app,[&]{
            bool validPort=false,validVersion=false;
            const int port=parser.value("port").toInt(&validPort);
            const int version=parser.value("protocol-version").toInt(&validVersion,0);
            if(!validPort||!validVersion) {qWarning("端口或协议版本无效");app.exit(2);return;}
            session.join(parser.value("host"),port,parser.value("nickname"),parser.value("password"),parser.isSet("spectate"),version);
        });
    }
    if(parser.isSet("smoke-test")) {
        QTimer::singleShot(1200, &app, [&] {
            bool ok = controller.cardCount() > 0 && !qmlWarning;
            controller.beginSelection();
            ok &= !controller.canConfirm();
            controller.activateCard(11);
            controller.activateCard(12);
            ok &= controller.selectedCount() == 2 && controller.canConfirm();
            ok &= controller.confirmSelection() && !controller.selecting();
            controller.activateCard(105);
            ok &= controller.detail().value("code").toUInt() == 0 && controller.detail().value("image").toString().isEmpty();
            controller.inspectCode(10045474);
            QTimer::singleShot(300, &app, [&, ok] {
                bool captureOk = true;
                if(parser.isSet("capture")) {
                    const auto capture = window->grabWindow();
                    captureOk = !capture.isNull() && capture.save(parser.value("capture"));
                }
                qInfo("Sidera YGO smoke test: %s; cards=%d", (ok && !qmlWarning && captureOk) ? "PASS" : "FAIL", controller.cardCount());
                app.exit(ok && !qmlWarning && captureOk ? 0 : 2);
            });
        });
    }
    if(parser.isSet("home-smoke-test")) {
        auto checked=std::make_shared<bool>(false);
        QObject::connect(window,&QQuickWindow::frameSwapped,&app,[&,checked]{
            if(*checked)return;*checked=true;
            const auto scene=controller.scene();
            bool ok=controller.homeMode() && !controller.duelSession().active() && !qmlWarning
                && scene.value("ownHand").toList().isEmpty() && scene.value("ownMonsters").toList().isEmpty()
                && scene.value("opponentHand").toList().isEmpty();
            if(parser.isSet("capture"))ok=window->grabWindow().save(parser.value("capture")) && ok;
            qInfo("Home first frame: %s",ok?"PASS":"FAIL");app.exit(ok?0:2);
        });
        QTimer::singleShot(10000,&app,[&]{qWarning("Home first frame: TIMEOUT");app.exit(2);});
    }
    return app.exec();
}
