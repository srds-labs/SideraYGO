#include "config.h"
#include "data_manager.h"
#include "deck_manager.h"
#include "netserver.h"
#include "content.h"
#include <QCoreApplication>
#include <QDir>
#include <QTextStream>
#include <thread>
unsigned int enable_log=1;
int main(int argc,char** argv) {
    QCoreApplication app(argc,argv);
    QCoreApplication::setApplicationName("SideraEngine");QCoreApplication::setOrganizationName("SRDS");
    const auto args=app.arguments();
    auto option=[&](const QString& flag){const int i=args.indexOf(flag);return i>=0?args.value(i+1):QString();};
    try {
        if(args.contains("--check-engine"))return sidera::engine::checkEngine()?0:2;
        sidera::engine::loadContent(option("--data"),option("--super-pre"),
            option("--replay-scripts"),args.contains("--formal"));
        if(args.contains("--synchro-probe")){sidera::engine::probeSynchro();return 0;}
        if(args.contains("--summon-probe")){sidera::engine::probeSummon();return 0;}
        if(args.contains("--shadow-duel")){sidera::engine::shadowDuel();return 0;}
        if(args.contains("--practice-live")){sidera::engine::practiceStream(option("--practice-live"),option("--output"));return 0;}
        if(args.contains("--practice")){sidera::engine::practice(option("--practice"),option("--output"));return 0;}
        if(args.contains("--replay")){sidera::engine::replay(option("--replay"),option("--output"),option("--player-root"));return 0;}
        bool ok=false;const int port=option("--host").toInt(&ok);if(!ok || port<1 || port>65535)throw std::runtime_error("本机服务端口无效");
        QDir::setCurrent(option("--data"));ygo::deckManager.LoadLFList();
        const auto work=option("--work");if(work.isEmpty() || !QDir().mkpath(work) || !QDir::setCurrent(work))throw std::runtime_error("无法创建本机房间工作目录");
        WSADATA sockets{};if(WSAStartup(MAKEWORD(2,2),&sockets))throw std::runtime_error("网络初始化失败");
        evthread_use_windows_threads();
        if(!ygo::NetServer::StartServer(port,args.contains("--loopback")))throw std::runtime_error("本机端口已被占用，无法创建房间");
        std::printf("READY\n");std::fflush(stdout);
        // 父客户端关闭写端即结束后台服务，不遗留无人管理的房间进程。
        std::thread([]{while(std::getchar()!=EOF){} std::_Exit(0);}).detach();
        return app.exec();
    } catch(const std::exception& error){QTextStream(stderr)<<QString::fromUtf8(error.what())<<Qt::endl;return 2;}
}
