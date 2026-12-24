#include "room_stream.h"
#include <QJsonDocument>
#include <QJsonObject>
#include <QMutexLocker>
#include <memory>
#ifdef Q_OS_WIN
#include <qt_windows.h>
#include <winhttp.h>
#endif

namespace sidera {
void RoomStream::stop() {
    requestInterruption();
#ifdef Q_OS_WIN
    QMutexLocker lock(&mutex_);
    if(socket_) WinHttpWebSocketShutdown(socket_,WINHTTP_WEB_SOCKET_SUCCESS_CLOSE_STATUS,nullptr,0);
#endif
}

void RoomStream::run() {
#ifdef Q_OS_WIN
    using Handle=std::unique_ptr<void,decltype(&WinHttpCloseHandle)>;
    Handle session(WinHttpOpen(L"SideraYGO",WINHTTP_ACCESS_TYPE_DEFAULT_PROXY,
        WINHTTP_NO_PROXY_NAME,WINHTTP_NO_PROXY_BYPASS,0),WinHttpCloseHandle);
    if(!session || !WinHttpSetTimeouts(session.get(),5000,6000,6000,12000))return;
    Handle host(WinHttpConnect(session.get(),L"tiramisu.moecube.com",8923,0),WinHttpCloseHandle);
    if(!host || isInterruptionRequested())return;
    Handle request(WinHttpOpenRequest(host.get(),L"GET",L"/?filter=started",nullptr,
        WINHTTP_NO_REFERER,WINHTTP_DEFAULT_ACCEPT_TYPES,WINHTTP_FLAG_SECURE),WinHttpCloseHandle);
    DWORD redirects=WINHTTP_OPTION_REDIRECT_POLICY_NEVER;
    if(!request || !WinHttpSetOption(request.get(),WINHTTP_OPTION_REDIRECT_POLICY,&redirects,sizeof redirects)
       || !WinHttpSetOption(request.get(),WINHTTP_OPTION_UPGRADE_TO_WEB_SOCKET,nullptr,0)
       || !WinHttpSendRequest(request.get(),WINHTTP_NO_ADDITIONAL_HEADERS,0,nullptr,0,0,0)
       || !WinHttpReceiveResponse(request.get(),nullptr) || isInterruptionRequested())return;
    Handle socket(WinHttpWebSocketCompleteUpgrade(request.get(),0),WinHttpCloseHandle);
    if(!socket)return;
    request.reset();
    {
        QMutexLocker lock(&mutex_);
        socket_=socket.get();
    }
    QByteArray message;
    char buffer[16384];
    while(!isInterruptionRequested()) {
        DWORD bytes=0;
        WINHTTP_WEB_SOCKET_BUFFER_TYPE type;
        if(WinHttpWebSocketReceive(socket.get(),buffer,sizeof buffer,&bytes,&type)!=NO_ERROR
            || (type!=WINHTTP_WEB_SOCKET_UTF8_FRAGMENT_BUFFER_TYPE && type!=WINHTTP_WEB_SOCKET_UTF8_MESSAGE_BUFFER_TYPE))break;
        message.append(buffer,bytes);
        if(message.size()>2*1024*1024)break;
        if(type==WINHTTP_WEB_SOCKET_UTF8_FRAGMENT_BUFFER_TYPE)continue;
        const auto document=QJsonDocument::fromJson(message);
        if(!document.isObject())break;
        emit eventReceived(document.object());
        message.clear();
    }
    QMutexLocker lock(&mutex_);
    socket_=nullptr;
#endif
}
}
