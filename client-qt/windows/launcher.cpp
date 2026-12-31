#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <string>
#include <fstream>

int WINAPI wWinMain(HINSTANCE,HINSTANCE,PWSTR arguments,int) {
    wchar_t path[32768];const auto length=GetModuleFileNameW(nullptr,path,32768);
    if(!length || length>=32768)return 2;
    std::wstring directory(path,length);directory.resize(directory.find_last_of(L"\\/"));
    const auto runtime=directory+L"\\build\\sideraygo-portable";
    std::wstring programDirectory=runtime;
    std::ifstream pointer((runtime+L"\\current.txt").c_str());std::string version;
    if(pointer.good()) {
        std::getline(pointer,version);if(!version.empty() && version.back()=='\r')version.pop_back();
        if(version.size()!=32 || version.find_first_not_of("0123456789abcdef")!=std::string::npos)return 2;
        programDirectory+=L"\\versions\\"+std::wstring(version.begin(),version.end());
    }
    const auto application=programDirectory+L"\\SideraYGO.exe";
    const bool check=std::wstring(arguments)==L"--check";
    const std::wstring args(arguments);
    const bool mcp=args==L"--mcp" || args.rfind(L"--mcp ",0)==0;
    if(GetFileAttributesW(application.c_str())==INVALID_FILE_ATTRIBUTES){
        if(!check && !mcp)MessageBoxW(nullptr,L"找不到运行包。请先运行 Package 生成测试版。",L"Sidera YGO",MB_OK|MB_ICONERROR);
        return 2;
    }
    if(check)return 0;
    // 用户双击的普通入口，不经过 CMD，也不强制指定测试资源。
    SetEnvironmentVariableW(L"QT_QPA_PLATFORM",nullptr);SetEnvironmentVariableW(L"QT_QUICK_BACKEND",nullptr);
    auto command=L"\""+application+L"\" "+arguments;
    STARTUPINFOW startup{};startup.cb=sizeof(startup);PROCESS_INFORMATION process{};
    if(mcp) {
        startup.dwFlags=STARTF_USESTDHANDLES;
        startup.hStdInput=GetStdHandle(STD_INPUT_HANDLE);
        startup.hStdOutput=GetStdHandle(STD_OUTPUT_HANDLE);
        startup.hStdError=GetStdHandle(STD_ERROR_HANDLE);
    }
    if(!CreateProcessW(application.c_str(),command.data(),nullptr,nullptr,mcp,0,nullptr,programDirectory.c_str(),&startup,&process)){
        if(mcp)return 3;
        MessageBoxW(nullptr,L"无法启动 Sidera YGO，请重新生成完整运行包。",L"Sidera YGO",MB_OK|MB_ICONERROR);return 3;
    }
    CloseHandle(process.hThread);
    DWORD code=0;
    if(mcp) {
        WaitForSingleObject(process.hProcess,INFINITE);
        GetExitCodeProcess(process.hProcess,&code);
    }
    CloseHandle(process.hProcess);return int(code);
}
