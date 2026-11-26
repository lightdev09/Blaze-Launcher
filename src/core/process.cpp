#include "core/process.h"
#include "core/paths.h"

#include <array>

#ifdef _WIN32
#include <windows.h>
#include <shellapi.h>
#endif

namespace blaze::proc {

namespace {

#ifdef _WIN32
// Properly quote a single Windows CreateProcess argument (MSDN CommandLineToArgvW rules)
std::wstring QuoteWindowsArg(const std::wstring& arg) {
    if (arg.empty()) return L"\"\"";
    bool needs_quotes = false;
    for (wchar_t c : arg) {
        if (c == L' ' || c == L'\t' || c == L'\n' || c == L'\v' || c == L'"') {
            needs_quotes = true;
            break;
        }
    }
    if (!needs_quotes) return arg;

    std::wstring out = L"\"";
    size_t backslashes = 0;
    for (wchar_t c : arg) {
        if (c == L'\\') {
            ++backslashes;
        } else if (c == L'"') {
            out.append(backslashes * 2 + 1, L'\\');
            out.push_back(L'"');
            backslashes = 0;
        } else {
            out.append(backslashes, L'\\');
            out.push_back(c);
            backslashes = 0;
        }
    }
    out.append(backslashes * 2, L'\\');
    out.push_back(L'"');
    return out;
}

std::wstring BuildCommandLine(const std::filesystem::path& exe, const std::vector<std::string>& args) {
    std::wstring cmd = QuoteWindowsArg(exe.wstring());
    for (const auto& a : args) {
        cmd.push_back(L' ');
        cmd += QuoteWindowsArg(paths::Utf8ToWide(a));
    }
    return cmd;
}
#endif

} // namespace

ProcessRunner::~ProcessRunner() {
    Stop();
    if (reader_thread_.joinable()) {
        reader_thread_.join();
    }
}

bool ProcessRunner::Start(const std::filesystem::path& executable,
                          const std::vector<std::string>& args,
                          const std::filesystem::path& working_dir,
                          LogCallback on_log,
                          ExitCallback on_exit,
                          std::string& out_error) {
    if (running_.load()) {
        out_error = "A Minecraft instance is already running";
        return false;
    }
    if (reader_thread_.joinable()) {
        reader_thread_.join();
    }

#ifdef _WIN32
    SECURITY_ATTRIBUTES sa{};
    sa.nLength = sizeof(sa);
    sa.bInheritHandle = TRUE;

    HANDLE read_pipe = nullptr;
    HANDLE write_pipe = nullptr;
    if (!CreatePipe(&read_pipe, &write_pipe, &sa, 0)) {
        out_error = "CreatePipe failed";
        return false;
    }
    SetHandleInformation(read_pipe, HANDLE_FLAG_INHERIT, 0);

    STARTUPINFOW si{};
    si.cb = sizeof(si);
    si.dwFlags = STARTF_USESTDHANDLES | STARTF_USESHOWWINDOW;
    si.wShowWindow = SW_HIDE;
    si.hStdOutput = write_pipe;
    si.hStdError = write_pipe;
    si.hStdInput = GetStdHandle(STD_INPUT_HANDLE);

    PROCESS_INFORMATION pi{};
    std::wstring cmd_line = BuildCommandLine(executable, args);
    std::wstring work_dir = working_dir.wstring();

    BOOL ok = CreateProcessW(
        executable.wstring().c_str(),
        cmd_line.data(),
        nullptr,
        nullptr,
        TRUE,
        CREATE_NO_WINDOW,
        nullptr,
        work_dir.empty() ? nullptr : work_dir.c_str(),
        &si,
        &pi);

    CloseHandle(write_pipe);

    if (!ok) {
        CloseHandle(read_pipe);
        out_error = "CreateProcessW failed (error " + std::to_string(GetLastError()) + ")";
        return false;
    }

    CloseHandle(pi.hThread);
    {
        std::lock_guard<std::mutex> lock(handle_mutex_);
        process_handle_ = pi.hProcess;
    }
    running_.store(true);

    reader_thread_ = std::thread([this, read_pipe, proc_handle = pi.hProcess, on_log = std::move(on_log), on_exit = std::move(on_exit)]() {
        std::array<char, 4096> buf{};
        std::string pending;
        DWORD bytes_read = 0;
        while (ReadFile(read_pipe, buf.data(), static_cast<DWORD>(buf.size()), &bytes_read, nullptr) && bytes_read > 0) {
            pending.append(buf.data(), bytes_read);
            size_t pos = 0;
            while ((pos = pending.find('\n')) != std::string::npos) {
                std::string line = pending.substr(0, pos);
                if (!line.empty() && line.back() == '\r') line.pop_back();
                if (on_log) on_log(line);
                pending.erase(0, pos + 1);
            }
        }
        if (!pending.empty() && on_log) {
            if (pending.back() == '\r') pending.pop_back();
            on_log(pending);
        }
        CloseHandle(read_pipe);

        WaitForSingleObject(proc_handle, INFINITE);
        DWORD exit_code = 0;
        GetExitCodeProcess(proc_handle, &exit_code);
        {
            std::lock_guard<std::mutex> lock(handle_mutex_);
            CloseHandle(proc_handle);
            process_handle_ = nullptr;
        }
        running_.store(false);
        if (on_exit) on_exit(static_cast<int>(exit_code));
    });

    return true;
#else
    out_error = "ProcessRunner not implemented on this platform yet";
    return false;
#endif
}

void ProcessRunner::Stop() {
#ifdef _WIN32
    std::lock_guard<std::mutex> lock(handle_mutex_);
    if (process_handle_) {
        TerminateProcess(static_cast<HANDLE>(process_handle_), 1);
    }
#endif
}

bool RunCaptureOutput(const std::filesystem::path& executable,
                      const std::vector<std::string>& args,
                      std::string& out_output,
                      int& out_exit_code) {
    out_output.clear();
    out_exit_code = -1;
#ifdef _WIN32
    SECURITY_ATTRIBUTES sa{};
    sa.nLength = sizeof(sa);
    sa.bInheritHandle = TRUE;

    HANDLE read_pipe = nullptr;
    HANDLE write_pipe = nullptr;
    if (!CreatePipe(&read_pipe, &write_pipe, &sa, 0)) return false;
    SetHandleInformation(read_pipe, HANDLE_FLAG_INHERIT, 0);

    STARTUPINFOW si{};
    si.cb = sizeof(si);
    si.dwFlags = STARTF_USESTDHANDLES | STARTF_USESHOWWINDOW;
    si.wShowWindow = SW_HIDE;
    si.hStdOutput = write_pipe;
    si.hStdError = write_pipe;

    PROCESS_INFORMATION pi{};
    std::wstring cmd_line = BuildCommandLine(executable, args);
    BOOL ok = CreateProcessW(
        executable.wstring().c_str(),
        cmd_line.data(),
        nullptr,
        nullptr,
        TRUE,
        CREATE_NO_WINDOW,
        nullptr,
        nullptr,
        &si,
        &pi);

    CloseHandle(write_pipe);
    if (!ok) {
        CloseHandle(read_pipe);
        return false;
    }

    std::array<char, 2048> buf{};
    DWORD bytes_read = 0;
    while (ReadFile(read_pipe, buf.data(), static_cast<DWORD>(buf.size()), &bytes_read, nullptr) && bytes_read > 0) {
        out_output.append(buf.data(), bytes_read);
    }
    CloseHandle(read_pipe);

    WaitForSingleObject(pi.hProcess, 5000);
    DWORD exit_code = 0;
    GetExitCodeProcess(pi.hProcess, &exit_code);
    out_exit_code = static_cast<int>(exit_code);
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
    return true;
#else
    return false;
#endif
}

void OpenUrlInBrowser(const std::string& url) {
#ifdef _WIN32
    std::wstring wurl = paths::Utf8ToWide(url);
    ShellExecuteW(nullptr, L"open", wurl.c_str(), nullptr, nullptr, SW_SHOWNORMAL);
#endif
}

void OpenFolderInExplorer(const std::filesystem::path& folder) {
#ifdef _WIN32
    std::error_code ec;
    std::filesystem::create_directories(folder, ec);
    ShellExecuteW(nullptr, L"open", folder.wstring().c_str(), nullptr, nullptr, SW_SHOWNORMAL);
#endif
}

} // namespace blaze::proc
