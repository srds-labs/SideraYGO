#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <string>

int WINAPI wWinMain(HINSTANCE,HINSTANCE,PWSTR arguments,int) {
    wchar_t path[32768];const auto length=GetModuleFileNameW(nullptr,path,32768);
    if(!length || length>=32768)return 2;
    std::wstring directory(path,length);directory.resize(directory.find_last_of(L"\\/"));
    const auto runtime=directory+L"\\build\\sideraygo-portable";
    const auto application=runtime+L"\\SideraYGO.exe";
    const bool check=std::wstring(arguments)==L"--check";
    if(GetFileAttributesW(application.c_str())==INVALID_FILE_ATTRIBUTES){
        if(!check)MessageBoxW(nullptr,L"找不到运行包。请先运行 Package 生成测试版。",L"Sidera YGO",MB_OK|MB_ICONERROR);
        return 2;
    }
    if(check)return 0;
    // 用户双击的普通入口，不经过 CMD，也不强制指定测试资源。
    SetEnvironmentVariableW(L"QT_QPA_PLATFORM",nullptr);SetEnvironmentVariableW(L"QT_QUICK_BACKEND",nullptr);
    auto command=L"\""+application+L"\" "+arguments;
    STARTUPINFOW startup{};startup.cb=sizeof(startup);PROCESS_INFORMATION process{};
    if(!CreateProcessW(application.c_str(),command.data(),nullptr,nullptr,FALSE,0,nullptr,runtime.c_str(),&startup,&process)){
        MessageBoxW(nullptr,L"无法启动 Sidera YGO，请重新生成完整运行包。",L"Sidera YGO",MB_OK|MB_ICONERROR);return 3;
    }
    CloseHandle(process.hThread);CloseHandle(process.hProcess);return 0;
}
