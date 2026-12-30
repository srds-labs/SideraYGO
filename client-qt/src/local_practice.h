#pragma once
#include <QByteArray>
#include <QCryptographicHash>
#include <QString>
#include <qt_windows.h>
#include <sddl.h>
#include <cstdio>

namespace sidera {
// One endpoint per installed runtime and Windows logon. Never accept remote SMB clients.
class LocalPractice {
    HANDLE pipe=INVALID_HANDLE_VALUE;
    bool connected=false;
    QByteArray pending;
    static QString image(HANDLE process) {
        wchar_t path[32768]; DWORD n=32768;
        if(!QueryFullProcessImageNameW(process,0,path,&n))return {};
        return QString::fromWCharArray(path,int(n)).toLower();
    }
    static QString endpoint() {
        HANDLE token=nullptr;
        if(!OpenProcessToken(GetCurrentProcess(),TOKEN_QUERY,&token))return {};
        TOKEN_STATISTICS stat{};DWORD size=0;
        bool ok=GetTokenInformation(token,TokenStatistics,&stat,sizeof(stat),&size);
        CloseHandle(token);
        auto exe=image(GetCurrentProcess());
        if(!ok || exe.isEmpty())return {};
        auto hash=QCryptographicHash::hash(exe.toUtf8(),QCryptographicHash::Sha256).toHex();
        return QStringLiteral("\\\\.\\pipe\\Sidera.practice.%1.%2.%3")
            .arg(stat.AuthenticationId.HighPart).arg(stat.AuthenticationId.LowPart).arg(QString::fromLatin1(hash));
    }
    static bool sameClient(HANDLE h,bool server) {
        ULONG pid=0;
        if(!(server?GetNamedPipeClientProcessId(h,&pid):GetNamedPipeServerProcessId(h,&pid)))return false;
        auto process=OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION,FALSE,pid);
        if(!process)return false;
        auto path=image(process);
        CloseHandle(process);
        return !path.isEmpty() && path==image(GetCurrentProcess());
    }
    static bool flush(HANDLE h,QByteArray& queue) {
        if(queue.isEmpty())return true;
        DWORD n=0;
        if(!WriteFile(h,queue.constData(),DWORD(qMin<qsizetype>(queue.size(),65536)),&n,nullptr))
            return false;
        queue.remove(0,n);
        return true;
    }
public:
    ~LocalPractice(){close();}
    bool listening() const {return pipe!=INVALID_HANDLE_VALUE;}
    bool attached() const {return connected;}
    bool listen() {
        if(listening())return true;
        auto name=endpoint().toStdWString();
        if(name.empty())return false;
        PSECURITY_DESCRIPTOR security=nullptr;
        if(!ConvertStringSecurityDescriptorToSecurityDescriptorW(
            L"D:P(A;;GA;;;OW)",SDDL_REVISION_1,&security,nullptr))return false;
        SECURITY_ATTRIBUTES attrs{sizeof(SECURITY_ATTRIBUTES),security,FALSE};
        pipe=CreateNamedPipeW(name.c_str(),PIPE_ACCESS_DUPLEX|FILE_FLAG_FIRST_PIPE_INSTANCE,
            PIPE_TYPE_BYTE|PIPE_READMODE_BYTE|PIPE_NOWAIT|PIPE_REJECT_REMOTE_CLIENTS,
            1,131072,131072,0,&attrs);
        LocalFree(security);
        return listening();
    }
    void disconnect() {
        if(listening())DisconnectNamedPipe(pipe);
        connected=false;
        pending.clear();
    }
    void close() {
        disconnect();
        if(listening())CloseHandle(pipe);
        pipe=INVALID_HANDLE_VALUE;
    }
    bool accept() {
        if(!listening() || connected)return connected;
        if(!ConnectNamedPipe(pipe,nullptr)) {
            auto err=GetLastError();
            if(err==ERROR_NO_DATA)disconnect();
            if(err!=ERROR_PIPE_CONNECTED)return false;
        }
        if(!sameClient(pipe,true)){disconnect();return false;}
        connected=true;
        return true;
    }
    void enqueue(const QByteArray& bytes) {pending+=bytes;}
    bool exchange(QByteArray& incoming) {
        if(pending.size()>16*1024*1024 || !flush(pipe,pending))return false;
        DWORD available=0;
        if(!PeekNamedPipe(pipe,nullptr,0,nullptr,&available,nullptr))return false;
        if(!available || pending.size()>1024*1024)return true;
        char bytes[65536];DWORD read=0;
        if(!ReadFile(pipe,bytes,qMin<DWORD>(available,sizeof bytes),&read,nullptr))return false;
        incoming.append(bytes,int(read));
        return true;
    }

    // Separate --mcp --attach process. Its stdio lifetime never owns the game.
    static int relay() {
        auto name=endpoint().toStdWString();
        HANDLE h=CreateFileW(name.c_str(),GENERIC_READ|GENERIC_WRITE,0,nullptr,OPEN_EXISTING,
                             SECURITY_SQOS_PRESENT|SECURITY_IDENTIFICATION,nullptr);
        if(h==INVALID_HANDLE_VALUE) {
            std::fprintf(stderr,GetLastError()==ERROR_PIPE_BUSY ?
                "Sidera: another MCP client is attached.\n":
                "Sidera: no accessible window. Enable local AI in Settings > Accessibility first.\n");
            return 3;
        }
        DWORD mode=PIPE_READMODE_BYTE|PIPE_NOWAIT;
        if(!sameClient(h,false) || !SetNamedPipeHandleState(h,&mode,nullptr,nullptr)){
            std::fprintf(stderr,"Sidera: cannot verify the local window.\n");
            CloseHandle(h);return 4;
        }
        auto input=GetStdHandle(STD_INPUT_HANDLE),output=GetStdHandle(STD_OUTPUT_HANDLE);
        QByteArray queue;
        char bytes[65536];
        for(;;) {
            DWORD n=0,read=0;
            if(!PeekNamedPipe(input,nullptr,0,nullptr,&n,nullptr))break;
            if(n && queue.size()<1024*1024) {
                if(!ReadFile(input,bytes,qMin<DWORD>(n,sizeof bytes),&read,nullptr))break;
                queue.append(bytes,int(read));
            }
            if(!flush(h,queue) || !PeekNamedPipe(h,nullptr,0,nullptr,&n,nullptr))break;
            if(n) {
                if(!ReadFile(h,bytes,qMin<DWORD>(n,sizeof bytes),&read,nullptr))break;
                DWORD written=0;
                if(!WriteFile(output,bytes,read,&written,nullptr)||written!=read)break;
            } else Sleep(10);
        }
        CloseHandle(h);
        return 0;
    }
};
}
