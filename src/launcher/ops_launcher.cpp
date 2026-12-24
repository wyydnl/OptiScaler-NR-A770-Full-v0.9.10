#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shellapi.h>
#include <string>
#include <vector>

static bool FileExistsW(const std::wstring& path)
{
    DWORD attr = GetFileAttributesW(path.c_str());
    return attr != INVALID_FILE_ATTRIBUTES && !(attr & FILE_ATTRIBUTE_DIRECTORY);
}

static std::wstring GetExeDirectoryW()
{
    std::vector<wchar_t> buf(32768, 0);
    DWORD len = GetModuleFileNameW(nullptr, buf.data(), (DWORD)buf.size());
    std::wstring full(buf.data(), len);
    size_t pos = full.find_last_of(L"\\/");
    return (pos == std::wstring::npos) ? L"." : full.substr(0, pos);
}

static std::wstring QuoteArgW(const std::wstring& s)
{
    std::wstring out = L"\"";
    for (wchar_t ch : s) {
        if (ch == L'"') out += L"\\\"";
        else out += ch;
    }
    out += L"\"";
    return out;
}

int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR, int)
{
    const std::wstring exeDir = GetExeDirectoryW();
    const std::wstring mgrPs1 = exeDir + L"\\A770-Small-Manager.ps1";
    const std::wstring payloadDll = exeDir + L"\\payload\\OptiScaler.dll";

    int argc = 0;
    LPWSTR* argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    bool checkOnly = false;
    bool selfTestXaml = false;
    std::wstring initialTarget;

    if (argv) {
        for (int i = 1; i < argc; ++i) {
            std::wstring arg = argv[i];
            if (_wcsicmp(arg.c_str(), L"--check-only") == 0) {
                checkOnly = true;
            } else if (_wcsicmp(arg.c_str(), L"--selftest-xaml") == 0) {
                selfTestXaml = true;
            } else if (arg.rfind(L"--", 0) != 0 && initialTarget.empty()) {
                initialTarget = arg;
            }
        }
        LocalFree(argv);
    }

    const bool filesOk = FileExistsW(mgrPs1) && FileExistsW(payloadDll);
    if (checkOnly) {
        return filesOk ? 0 : 2;
    }

    if (!filesOk) {
        MessageBoxW(
            nullptr,
            L"检测到文件不完整！请先将压缩包完整解压到普通文件夹，切勿在压缩软件中直接双击运行。\n\n"
            L"缺少关键文件：\n"
            L"• A770-Small-Manager.ps1\n"
            L"• payload\\OptiScaler.dll\n\n"
            L"该项目由安曦和布丁制作完成\n"
            L"制作：@布丁/安曦  |  全程指导：@安曦  |  资料提供：@灰葉白鸠、@安曦、@CC",
            L"OptiScaler-NR Intel Arc A770 启动器 | 该项目由安曦和布丁制作完成",
            MB_OK | MB_ICONERROR
        );
        return 2;
    }

    std::wstring psExe;
    {
        wchar_t sysDir[MAX_PATH]{};
        UINT n = GetSystemDirectoryW(sysDir, MAX_PATH);
        if (n > 0) {
            std::wstring candidate = std::wstring(sysDir) + L"\\WindowsPowerShell\\v1.0\\powershell.exe";
            if (FileExistsW(candidate)) psExe = candidate;
        }
        if (psExe.empty()) psExe = L"powershell.exe";
    }

    std::wstring cmdLine = QuoteArgW(psExe) +
        L" -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File " +
        QuoteArgW(mgrPs1);

    if (selfTestXaml) {
        cmdLine += L" -SelfTestXaml";
    } else if (!initialTarget.empty()) {
        cmdLine += L" -InitialTarget " + QuoteArgW(initialTarget);
    }

    STARTUPINFOW si{};
    si.cb = sizeof(si);
    si.dwFlags = STARTF_USESHOWWINDOW;
    si.wShowWindow = SW_HIDE;
    PROCESS_INFORMATION pi{};

    std::vector<wchar_t> mutableCmd(cmdLine.begin(), cmdLine.end());
    mutableCmd.push_back(L'\0');

    BOOL ok = CreateProcessW(
        nullptr,
        mutableCmd.data(),
        nullptr,
        nullptr,
        FALSE,
        CREATE_NO_WINDOW,
        nullptr,
        exeDir.c_str(),
        &si,
        &pi
    );

    if (!ok) {
        DWORD err = GetLastError();
        wchar_t msg[512]{};
        _snwprintf_s(
            msg, _countof(msg), _TRUNCATE,
            L"无法启动管理器后端（错误码：%lu）。\n请确认系统自带 Windows PowerShell 5.1 正常可用。\n\n"
            L"该项目由安曦和布丁制作完成 | 制作：@布丁/安曦 · 全程指导：@安曦 · 资料提供：@灰葉白鸠、@安曦、@CC",
            (unsigned long)err
        );
        MessageBoxW(nullptr, msg, L"OptiScaler-NR Intel Arc A770 启动器 | 该项目由安曦和布丁制作完成", MB_OK | MB_ICONERROR);
        return 3;
    }

    DWORD exitCode = 0;
    if (selfTestXaml) {
        WaitForSingleObject(pi.hProcess, 60000);
        GetExitCodeProcess(pi.hProcess, &exitCode);
    }

    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
    return (int)exitCode;
}
