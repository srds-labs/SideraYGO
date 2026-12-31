#include "client_controller.h"
#ifdef Q_OS_WIN
#include "practice_pipe.h"
#endif
#include "card_tone_provider.h"
#include "card_picture_provider.h"
#include "app_identity.h"
#include "duel_audio.h"
#include "replay_video.h"
#include "resource_startup.h"
#include "client_release.h"
#include "window_display.h"
#include "resource_update.h"
#include "tab_focus_filter.h"
#include <QCommandLineParser>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QTimer>
#include <QStandardPaths>
#include <QImage>
#include <QImageReader>
#include <QLockFile>
#include <QSettings>
#include <QTemporaryDir>
#include <cstdio>
#include <cstring>
#include <memory>

int main(int argc, char* argv[]) {
#ifdef Q_OS_WIN
    bool nativeMcp=false,showMcp=false,attachMcp=false;
    for(int i=1;i<argc;++i) {
        if(!std::strcmp(argv[i],"--mcp"))nativeMcp=true;
        if(!std::strcmp(argv[i],"--show"))showMcp=true;
        if(!std::strcmp(argv[i],"--attach"))attachMcp=true;
    }
    if(attachMcp)return nativeMcp?sidera::LocalPractice::relay():2;
    if(nativeMcp && !showMcp) {
        qputenv("QT_QPA_PLATFORM","offscreen");
        qputenv("QT_QUICK_BACKEND","software");
    }
#else
    constexpr bool nativeMcp=false;
#endif
    const bool renderVideo=argc>1 && std::strcmp(argv[1],"--render-replay")==0;
    if(renderVideo) {
        qputenv("QT_QPA_PLATFORM","offscreen");
        qputenv("QT_QUICK_BACKEND","software");
        qputenv("QT_QPA_FONTDIR",(qEnvironmentVariable("SystemRoot")+"/Fonts").toUtf8());
        qputenv("QT_SCALE_FACTOR","1");
    }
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
    if(qEnvironmentVariableIsSet("SIDERA_CHECK_WEBP") && !QImageReader::supportedImageFormats().contains("webp")) {
        qWarning("WebP plugin missing");
        return 2;
    }
    sidera::TabFocusFilter tabFocusFilter(&app);
    QGuiApplication::setApplicationDisplayName("Sidera YGO");
    QGuiApplication::setWindowIcon(QIcon(QStringLiteral(":/qt/qml/Sidera/Client/qml/art/sidera.ico")));
    QQuickStyle::setStyle("Basic");
    if(renderVideo)return sidera::renderReplayVideo(app.arguments());
    QCommandLineParser parser;
#ifdef Q_OS_WIN
    parser.addOption({"mcp-profile",QStringLiteral("MCP 隔离测试的卡组和录像目录，需同时指定 --data-root"),"directory"});
    parser.addOption({"agent-pipe", QStringLiteral("MCP 本地练习子进程")});
    parser.addOption({"mcp", QStringLiteral("内置 MCP 标准输入输出服务")});
    parser.addOption({"show", QStringLiteral("显示 MCP 练习窗口")});
    parser.addOption({"allow-mcp", QStringLiteral("本次运行允许本地 AI 连接练习窗口")});
    parser.addOption({"allow-room-mcp", QStringLiteral("配合 --allow-mcp，仅本次运行允许 AI 操作自定义联机房间")});
#endif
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
    const bool agent = nativeMcp || app.arguments().contains("--agent-pipe");
    QString mcpHome, testProfile;
#ifdef Q_OS_WIN
    if(parser.isSet("mcp-profile")) {
        if(root.isEmpty() || parser.value("mcp-profile").isEmpty() || parser.isSet("join")
           || (!agent && (!parser.isSet("allow-mcp") || !parser.isSet("offline"))))return 2;
        testProfile=QDir(parser.value("mcp-profile")).absolutePath();
    }
#endif
    if(nativeMcp) {
        if(parser.isSet("agent-pipe") || parser.isSet("join") || parser.isSet("connection-check")
            || parser.isSet("update-resources") || parser.isSet("repair-resources"))return 2;
        if(root.isEmpty()) {
            mcpHome=sidera::resourceHomeForRuntime(QCoreApplication::applicationDirPath());
            try {
                root=sidera::activeResourceRoot(mcpHome);
                if(root.isEmpty() || sidera::activeSuperPreRoot(mcpHome).isEmpty()) {
                    qWarning("Start Sidera normally to install resources first.");return 2;
                }
                sidera::validateResourceLocation(mcpHome+"/user/deck");
            } catch(const std::exception& e){qWarning("%s",e.what());return 2;}
        }
    } else if(agent && (root.isEmpty() || !parser.isSet("offline") || parser.isSet("join"))) return 2;
    QString managedHome;
    std::unique_ptr<QLockFile> resourceSession;
    std::unique_ptr<sidera::ResourceUpdate> backgroundResources, replayCompatibility;
    const bool resourceOnly=parser.isSet("update-resources") || parser.isSet("repair-resources");
    const auto startupFailure=[resourceOnly](const QString& message) {
        qWarning().noquote()<<message;
        if(!resourceOnly && QGuiApplication::platformName()!="offscreen")
            sidera::showStartupError(message);
        return 2;
    };
    if(resourceOnly && (!root.isEmpty() || parser.isSet("offline") || parser.isSet("smoke-test") || parser.isSet("home-smoke-test") || parser.isSet("connection-check"))){qWarning("资源更新不能与其他启动模式同时使用。");return 2;}
    if(root.isEmpty() && !parser.isSet("smoke-test") && !parser.isSet("home-smoke-test") && !parser.isSet("connection-check")) {
        managedHome=parser.value("resource-home");
        if(managedHome.isEmpty())managedHome=sidera::resourceHomeForRuntime(QCoreApplication::applicationDirPath());
        managedHome=QDir(managedHome).absolutePath();
        resourceSession=std::make_unique<QLockFile>(managedHome+"/session.lock");
        if(const auto message=sidera::lockResourceHome(managedHome,*resourceSession); !message.isEmpty())
            return startupFailure(message);
        const auto startup = sidera::prepareResources(app, managedHome, resourceOnly, parser.isSet("offline"), parser.isSet("repair-resources"));
        if(!startup.error.isEmpty())return startupFailure(startup.error);
        root = startup.root;
        if (startup.checkAfterFirstFrame)
            backgroundResources = std::make_unique<sidera::ResourceUpdate>(managedHome);
        if(root.isEmpty())return 2;
        if(resourceOnly) {
            sidera::ResourceUpdate compatibility(managedHome);
            compatibility.startReplayCompatibility();
            compatibility.wait();
            if(!compatibility.succeeded)qWarning("未能补齐旧录像脚本，稍后联网启动时再试");
            qInfo().noquote()<<"Sidera resource update: PASS; root="+root;
            return 0;
        }
    }
    if(root.isEmpty())root=QCoreApplication::applicationDirPath();
    std::unique_ptr<QTemporaryDir> smokeProfile;
    if(agent || !testProfile.isEmpty() || parser.isSet("smoke-test") || parser.isSet("home-smoke-test")){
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
            catch(const std::exception& e) {
                qWarning("%s",e.what());
                return startupFailure(QStringLiteral("无法访问玩家数据，请检查卡组和录像目录是否包含链接。"));
            }
            if(!QDir().mkpath(directory))
                return startupFailure(QStringLiteral("无法创建卡组或录像目录，请检查文件夹的写入权限和剩余空间。"));
        }
        controller.setManagedUserRoot(user,parser.isSet("resource-home") ? sidera::MyCardLibrary{}
            : sidera::MyCardLibrary::fromAppData(qEnvironmentVariable("APPDATA")));
        if(!smokeProfile && !parser.isSet("connection-check")) {
            auto* replays=static_cast<sidera::ReplayIndex*>(controller.replayIndex());
            replays->setTitleSource(parser.isSet("offline") ? QUrl{} :
                QUrl(QStringLiteral("https://ygo.xyk.one/mc/api/deck-names")));
        }
    }
    if(!smokeProfile && !parser.isSet("connection-check")) {
        const auto cache=managedHome.isEmpty()?QStandardPaths::writableLocation(QStandardPaths::CacheLocation):managedHome;
        controller.cardDisplay()->initialize(cache+"/card-display",parser.isSet("offline"));
    }
    if(!testProfile.isEmpty())controller.setManagedUserRoot(testProfile,sidera::MyCardLibrary{});
    controller.duelSession().setPresentationEnabled(true);
    if(!mcpHome.isEmpty()) {
        controller.setManagedUserRoot(smokeProfile->path());
        if(!controller.loadResources(QUrl::fromLocalFile(root),sidera::activeSuperPreRoot(mcpHome),
                                     sidera::replayScriptRoot(mcpHome)))return 2;
    } else if(managedHome.isEmpty()) {
        if(!controller.loadData(QUrl::fromLocalFile(root)) && agent)return 2;
    }
    else {
        try {
            if(!controller.loadResources(QUrl::fromLocalFile(root),sidera::activeSuperPreRoot(managedHome),
                                         sidera::replayScriptRoot(managedHome))) {
                qWarning().noquote()<<controller.error();
                return startupFailure(QStringLiteral("无法加载卡库，请修复游戏资源后重试。"));
            }
        } catch(const std::exception& e){
            qWarning("%s",e.what());
            return startupFailure(QStringLiteral("无法访问游戏资源，请检查资源目录后重试。"));
        }
    }
#ifdef Q_OS_WIN
    QQmlPropertyMap localMcp;
    localMcp.insert("available",false);
    std::unique_ptr<sidera::PracticePipe> practicePipe;
    if(agent) {
        QString decks;
        if(nativeMcp)decks=mcpHome.isEmpty()?controller.deckDirectory().toLocalFile():mcpHome+"/user/deck";
        practicePipe=std::make_unique<sidera::PracticePipe>(controller,decks);
        if(QGuiApplication::platformName()=="offscreen") {
            controller.duelSession().setPresentationEnabled(false);
            return app.exec();
        }
    } else if(parser.isSet("smoke-test") && parser.isSet("allow-mcp")) {
        practicePipe=std::make_unique<sidera::PracticePipe>(controller,smokeProfile->path()+"/deck",&localMcp);
    } else if((!testProfile.isEmpty() || (!managedHome.isEmpty() && !smokeProfile)) && !parser.isSet("connection-check")) {
        practicePipe=std::make_unique<sidera::PracticePipe>(controller,controller.deckDirectory().toLocalFile(),
            &localMcp,parser.isSet("allow-mcp"));
        if(parser.isSet("allow-mcp") && parser.isSet("allow-room-mcp") && localMcp.value("enabled").toBool())
            localMcp.insert("network",true);
    }
#endif
    // 在 QML 窗口创建前准备首页，首帧不再短暂显示示例对局。
    if(!smokeProfile && !parser.isSet("offline") && !parser.isSet("connection-check"))controller.enableLadder();
    if(!parser.isSet("smoke-test"))controller.enableHome();
    // 后台自动验证不打开音频设备，也不打扰用户正在使用的电脑。
    if(QGuiApplication::platformName()!="offscreen" && !parser.isSet("smoke-test") && !parser.isSet("connection-check")) {
        auto* audio=controller.audio();
        audio->setRoot(controller.dataRoot());
        QObject::connect(&controller,&sidera::ClientController::catalogChanged,audio,[&controller,audio]{audio->setRoot(controller.dataRoot());});
        const auto play=[&controller,audio](const QString& name){audio->play(controller.soundPaths(name));};
        QObject::connect(&controller,&sidera::ClientController::uiSoundRequested,audio,play);
        QObject::connect(&controller.duelSession(),&sidera::DuelSession::soundRequested,audio,play);
        const auto updateMusic=[&controller,audio]{
            const auto info=controller.duelSession().info();QString scene="menu";
            if(info.value("finished").toBool())scene=info.value("winner").toInt()==0?"win":"lose";
            else if(controller.duelSession().inDuel()) {
                const auto own=info.value("ownLP").toLongLong(),other=info.value("opponentLP").toLongLong();
                scene=own>0 && other>0 && own<=other/2?"disadvantage":own>0 && other>0 && own>=other*2?"advantage":"duel";
            }
            audio->setScene(scene);
        };
        QObject::connect(&controller.duelSession(),&sidera::DuelSession::changed,audio,updateMusic);updateMusic();
    }
    sidera::ReplayVideo video(controller);
    sidera::ClientRelease clientRelease;
    QQmlApplicationEngine engine;
    engine.addImageProvider("cardtone", new sidera::CardToneProvider);
    engine.addImageProvider("cardpicture", new sidera::CardPictureProvider);
    bool qmlWarning = false;
    QObject::connect(&engine, &QQmlEngine::warnings, &app, [&qmlWarning](const QList<QQmlError>&) { qmlWarning = true; });
    engine.rootContext()->setContextProperty("client", &controller);
#ifdef Q_OS_WIN
    engine.rootContext()->setContextProperty("localMcp",&localMcp);
#endif
    const bool useDisplaySettings = !smokeProfile && !parser.isSet("connection-check") && !parser.isSet("window-size");
    const auto initialVisibility = useDisplaySettings && QSettings().value("display/fullScreen").toBool()
        ? QWindow::FullScreen : QWindow::Maximized;
    engine.setInitialProperties({{QStringLiteral("visibility"), QVariant::fromValue(initialVisibility)},
                                 {QStringLiteral("runningBuild"),sidera::runningBuild(QCoreApplication::applicationDirPath())},
                                 {QStringLiteral("startupAnimation"), !smokeProfile && !parser.isSet("join") && !parser.isSet("connection-check")},
                                 {QStringLiteral("videoExport"),QVariant::fromValue<QObject*>(&video)},
                                 {QStringLiteral("clientUpdater"),QVariant::fromValue<QObject*>(&clientRelease)}});
    engine.loadFromModule("Sidera.Client", "Main");
    if(engine.rootObjects().isEmpty()) return 1;
    auto window = qobject_cast<QQuickWindow*>(engine.rootObjects().first());
    if(!window) return 1;
    const int slowFrameMs=qEnvironmentVariableIntValue("SIDERA_SLOW_FRAME_MS");
    if(slowFrameMs>0) {
        if(auto* layer=window->findChild<QObject*>("duelAnimations"))
            layer->setProperty("slowFrameMs",slowFrameMs);
    }
    if (useDisplaySettings) {
        if (auto* display = window->findChild<sidera::WindowDisplay*>()) display->restore();
    }
    if (!managedHome.isEmpty() && !parser.isSet("resource-home") && !parser.isSet("join")
        && !parser.isSet("connection-check")) {
        sidera::afterFirstFrame(*window,[&controller]{controller.legacyImport()->discover();});
    }
    if (!managedHome.isEmpty() && !parser.isSet("offline")) {
        sidera::afterFirstFrame(*window, [&] {
            replayCompatibility=std::make_unique<sidera::ResourceUpdate>(managedHome);
            qobject_cast<sidera::EngineService*>(controller.engine())->setReplayPreparation(replayCompatibility.get());
            replayCompatibility->startReplayCompatibility();
            if (backgroundResources) {
                // 安装线程先备好卡库，回到空闲首页后再连同引擎路径一起切换。
                auto* update = backgroundResources.get();
                update->checkOnly=true;
                QObject::connect(window,SIGNAL(installResources()),update,SLOT(installPending()));
                QObject::connect(update,&sidera::ResourceUpdate::progress,window,[update,window](const QString& text,double fraction) {
                    if(update->checkOnly)return;
                    window->setProperty("resourceProgress",fraction);
                    window->setProperty("resourceStatus",text);
                });
                QObject::connect(update,&QThread::finished,window,[update,window,&controller] {
                    if(!update->succeeded)qWarning().noquote()<<"后台资源更新失败"<<update->error;
                    if(update->checkOnly) {
                        if(!update->succeeded || update->changes.isEmpty())return;
                        window->setProperty("resourceItems",update->changes);
                        window->setProperty("resourcePhase","available");
                    } else if(update->succeeded && update->prepared) {
                        controller.queueResourceUpdate(std::move(update->prepared));
                        window->setProperty("resourcePhase","pending");
                    } else {
                        window->setProperty("resourcePhase","failed");
                    }
                });
                update->start(QThread::LowPriority);
            }
            if (!parser.isSet("resource-home")) {
                auto* service=qobject_cast<sidera::EngineService*>(controller.engine());
                service->watchEngineUpdates(QCoreApplication::applicationDirPath());
                QObject::connect(service,&sidera::EngineService::engineFailed,
                                 &clientRelease,&sidera::ClientRelease::checkAfterEngineFailure);
                clientRelease.check();
            }
        });
    }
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
#ifdef Q_OS_WIN
            if(parser.isSet("allow-mcp")) {
                auto *sky=window->property("background").value<QObject*>();
                auto *toggle=window->findChild<QObject*>("localMcpSwitch");
                auto *netToggle=window->findChild<QObject*>("networkMcpSwitch");
                bool tested=sky && toggle && QMetaObject::invokeMethod(sky,"configureDuel")
                    && !localMcp.value("enabled").toBool()
                    && QMetaObject::invokeMethod(toggle,"click") && localMcp.value("enabled").toBool()
                    && netToggle && !localMcp.value("network").toBool()
                    && QMetaObject::invokeMethod(netToggle,"click") && localMcp.value("network").toBool()
                    && QMetaObject::invokeMethod(toggle,"click") && !localMcp.value("enabled").toBool()
                    && !localMcp.value("network").toBool();
                if(sky)QMetaObject::invokeMethod(sky,"closeSettings");
                qInfo("MCP settings switch: %s",tested?"PASS":"FAIL");
                ok &= tested;
            }
#endif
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
            bool ok=window->visibility() == QWindow::Maximized
                && controller.homeMode() && !controller.duelSession().active() && !qmlWarning
                && scene.value("ownHand").toList().isEmpty() && scene.value("ownMonsters").toList().isEmpty()
                && scene.value("opponentHand").toList().isEmpty();
            if(parser.isSet("capture"))ok=window->grabWindow().save(parser.value("capture")) && ok;
            qInfo("Home first frame: %s",ok?"PASS":"FAIL");app.exit(ok?0:2);
        });
        QTimer::singleShot(10000,&app,[&]{qWarning("Home first frame: TIMEOUT");app.exit(2);});
    }
    const int exitCode = app.exec();
    if(replayCompatibility) {
        replayCompatibility->requestInterruption();
        replayCompatibility->wait();
    }
    if (backgroundResources) {
        backgroundResources->requestInterruption();
        backgroundResources->wait();
    }
    if (clientRelease.restartRequested()) {
        // 等待资源任务退出，再释放独占锁，避免新窗口误报游戏正在运行。
        resourceSession->unlock();
        if (!clientRelease.launchUpdated())
            return startupFailure(QStringLiteral("无法自动重启，请重新打开 Sidera YGO。"));
    }
    return exitCode;
}
