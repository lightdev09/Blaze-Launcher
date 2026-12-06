#include "core/process.h"
#include "core/paths.h"

#include <array>
#include <chrono>
#include <condition_variable>

#ifdef _WIN32
#include <windows.h>
#include <psapi.h>
#include <shellapi.h>
#endif

namespace blaze::proc {

namespace {

#ifdef _WIN32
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
                          std::string& out_error,
                          bool kill_on_parent_exit) {
    if (running_.load()) {
        out_error = "Process is already running";
        return false;
    }
    if (reader_thread_.joinable()) {
        reader_thread_.join();
    }

#ifdef _WIN32
    SECURITY_ATTRIBUTES sa{};
    sa.nLength = sizeof(sa);
    sa.bInheritHandle = TRUE;

    HANDLE stdout_read = nullptr;
    HANDLE stdout_write = nullptr;
    if (!CreatePipe(&stdout_read, &stdout_write, &sa, 65536)) {
        out_error = "CreatePipe (stdout) failed";
        return false;
    }
    SetHandleInformation(stdout_read, HANDLE_FLAG_INHERIT, 0);

    HANDLE stdin_read = nullptr;
    HANDLE stdin_write = nullptr;
    if (!CreatePipe(&stdin_read, &stdin_write, &sa, 0)) {
        CloseHandle(stdout_read);
        CloseHandle(stdout_write);
        out_error = "CreatePipe (stdin) failed";
        return false;
    }
    SetHandleInformation(stdin_write, HANDLE_FLAG_INHERIT, 0);

    STARTUPINFOW si{};
    si.cb = sizeof(si);
    si.dwFlags = STARTF_USESTDHANDLES | STARTF_USESHOWWINDOW;
    si.wShowWindow = SW_HIDE;
    si.hStdOutput = stdout_write;
    si.hStdError = stdout_write;
    si.hStdInput = stdin_read;

    PROCESS_INFORMATION pi{};
    std::wstring cmd_line = BuildCommandLine(executable, args);
    std::wstring work_dir = working_dir.wstring();

    DWORD create_flags = CREATE_NO_WINDOW | (kill_on_parent_exit ? CREATE_SUSPENDED : 0);

    BOOL ok = CreateProcessW(
        executable.wstring().c_str(),
        cmd_line.data(),
        nullptr,
        nullptr,
        TRUE,
        create_flags,
        nullptr,
        work_dir.empty() ? nullptr : work_dir.c_str(),
        &si,
        &pi);

    CloseHandle(stdout_write);
    CloseHandle(stdin_read);

    if (!ok) {
        CloseHandle(stdout_read);
        CloseHandle(stdin_write);
        out_error = "CreateProcessW failed (error " + std::to_string(GetLastError()) + ")";
        return false;
    }

    HANDLE job_handle = nullptr;
    if (kill_on_parent_exit) {
        job_handle = CreateJobObjectW(nullptr, nullptr);
        if (job_handle) {
            JOBOBJECT_EXTENDED_LIMIT_INFORMATION jeli{};
            jeli.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
            SetInformationJobObject(job_handle, JobObjectExtendedLimitInformation, &jeli, sizeof(jeli));
            if (!AssignProcessToJobObject(job_handle, pi.hProcess)) {
                CloseHandle(job_handle);
                job_handle = nullptr;
            }
        }
        ResumeThread(pi.hThread);
    }

    CloseHandle(pi.hThread);
    {
        std::lock_guard<std::mutex> lock(handle_mutex_);
        process_handle_ = pi.hProcess;
        stdin_write_handle_ = stdin_write;
        job_handle_ = job_handle;
        prev_proc_time_100ns_ = 0;
        prev_sample_steady_ms_ = 0;
    }
    pid_.store(static_cast<uint32_t>(pi.dwProcessId));
    running_.store(true);

    reader_thread_ = std::thread([this, stdout_read, proc_handle = pi.hProcess, on_log = std::move(on_log), on_exit = std::move(on_exit)]() {
        std::array<char, 16384> buf{};
        std::string pending;
        pending.reserve(32768);
        DWORD bytes_read = 0;
        while (ReadFile(stdout_read, buf.data(), static_cast<DWORD>(buf.size()), &bytes_read, nullptr) && bytes_read > 0) {
            pending.append(buf.data(), bytes_read);
            size_t start = 0;
            size_t pos = 0;
            while ((pos = pending.find('\n', start)) != std::string::npos) {
                size_t line_len = pos - start;
                if (line_len > 0 && pending[start + line_len - 1] == '\r') {
                    --line_len;
                }
                if (on_log) {
                    on_log(pending.substr(start, line_len));
                }
                start = pos + 1;
            }
            if (start > 0) {
                pending.erase(0, start);
            }
            if (pending.size() > 262144) {
                if (on_log) on_log(pending);
                pending.clear();
            }
        }
        if (!pending.empty() && on_log) {
            if (pending.back() == '\r') pending.pop_back();
            on_log(pending);
        }
        CloseHandle(stdout_read);

        WaitForSingleObject(proc_handle, INFINITE);
        DWORD exit_code = 0;
        GetExitCodeProcess(proc_handle, &exit_code);
        {
            std::lock_guard<std::mutex> lock(handle_mutex_);
            if (stdin_write_handle_) {
                CloseHandle(static_cast<HANDLE>(stdin_write_handle_));
                stdin_write_handle_ = nullptr;
            }
            if (job_handle_) {
                CloseHandle(static_cast<HANDLE>(job_handle_));
                job_handle_ = nullptr;
            }
            CloseHandle(proc_handle);
            process_handle_ = nullptr;
        }
        pid_.store(0);
        running_.store(false);
        if (on_exit) on_exit(static_cast<int>(exit_code));
    });

    return true;
#else
    (void)kill_on_parent_exit;
    out_error = "ProcessRunner not implemented on this platform yet";
    return false;
#endif
}

bool ProcessRunner::WriteStdin(const std::string& line) {
#ifdef _WIN32
    std::lock_guard<std::mutex> lock(handle_mutex_);
    if (!running_.load() || !stdin_write_handle_) return false;
    std::string payload = line;
    if (payload.empty() || payload.back() != '\n') payload.push_back('\n');
    DWORD written = 0;
    BOOL ok = WriteFile(
        static_cast<HANDLE>(stdin_write_handle_),
        payload.data(),
        static_cast<DWORD>(payload.size()),
        &written,
        nullptr);
    FlushFileBuffers(static_cast<HANDLE>(stdin_write_handle_));
    return ok && written == payload.size();
#else
    (void)line;
    return false;
#endif
}

bool ProcessRunner::GetStats(ProcessStats& out_stats) {
    out_stats = {};
#ifdef _WIN32
    std::lock_guard<std::mutex> lock(handle_mutex_);
    if (!running_.load() || !process_handle_) return false;
    HANDLE h = static_cast<HANDLE>(process_handle_);

    PROCESS_MEMORY_COUNTERS pmc{};
    pmc.cb = sizeof(pmc);
    if (K32GetProcessMemoryInfo(h, &pmc, sizeof(pmc))) {
        out_stats.ram_bytes = static_cast<uint64_t>(pmc.WorkingSetSize);
    }

    FILETIME ft_create{}, ft_exit{}, ft_kernel{}, ft_user{};
    if (GetProcessTimes(h, &ft_create, &ft_exit, &ft_kernel, &ft_user)) {
        auto to_u64 = [](const FILETIME& ft) -> uint64_t {
            return (static_cast<uint64_t>(ft.dwHighDateTime) << 32) | ft.dwLowDateTime;
        };
        uint64_t cur_proc_100ns = to_u64(ft_kernel) + to_u64(ft_user);
        int64_t now_ms = std::chrono::duration_cast<std::chrono::milliseconds>(
                             std::chrono::steady_clock::now().time_since_epoch())
                             .count();
        if (prev_sample_steady_ms_ > 0 && now_ms > prev_sample_steady_ms_) {
            uint64_t dt_proc = (cur_proc_100ns >= prev_proc_time_100ns_) ? (cur_proc_100ns - prev_proc_time_100ns_) : 0;
            double dt_wall_100ns = static_cast<double>(now_ms - prev_sample_steady_ms_) * 10000.0;
            SYSTEM_INFO si{};
            GetSystemInfo(&si);
            double cores = std::max(1.0, static_cast<double>(si.dwNumberOfProcessors));
            double pct = (dt_wall_100ns > 0.0) ? (100.0 * static_cast<double>(dt_proc) / (dt_wall_100ns * cores)) : 0.0;
            if (pct < 0.0) pct = 0.0;
            if (pct > 100.0) pct = 100.0;
            out_stats.cpu_percent = pct;
        }
        prev_proc_time_100ns_ = cur_proc_100ns;
        prev_sample_steady_ms_ = now_ms;
    }
    return true;
#else
    return false;
#endif
}

void ProcessRunner::Stop() {
#ifdef _WIN32
    std::lock_guard<std::mutex> lock(handle_mutex_);
    if (stdin_write_handle_) {
        CloseHandle(static_cast<HANDLE>(stdin_write_handle_));
        stdin_write_handle_ = nullptr;
    }
    if (process_handle_) {
        TerminateProcess(static_cast<HANDLE>(process_handle_), 1);
    }
    if (job_handle_) {
        CloseHandle(static_cast<HANDLE>(job_handle_));
        job_handle_ = nullptr;
    }
#endif
}

bool TerminateStaleJavaProcess(uint32_t pid) {
    return TerminateStaleProcessByExeName(pid, "java.exe") ||
           TerminateStaleProcessByExeName(pid, "javaw.exe");
}

bool TerminateStaleProcessByExeName(uint32_t pid, const std::string& expected_exe_lower) {
    if (pid == 0 || expected_exe_lower.empty()) return false;
#ifdef _WIN32
    HANDLE h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_TERMINATE | SYNCHRONIZE, FALSE, pid);
    if (!h) return false;
    wchar_t img[MAX_PATH * 2]{};
    DWORD sz = static_cast<DWORD>(std::size(img));
    std::wstring expected = L"\\" + paths::Utf8ToWide(expected_exe_lower);
    for (wchar_t& c : expected) c = static_cast<wchar_t>(towlower(c));
    bool matched = false;
    if (QueryFullProcessImageNameW(h, 0, img, &sz) && sz > 0) {
        std::wstring p(img, sz);
        for (wchar_t& c : p) c = static_cast<wchar_t>(towlower(c));
        if (p.size() >= expected.size() &&
            p.compare(p.size() - expected.size(), expected.size(), expected) == 0) {
            matched = true;
        }
    }
    bool killed = false;
    if (matched) {
        if (TerminateProcess(h, 1)) {
            WaitForSingleObject(h, 3000);
            killed = true;
        }
    }
    CloseHandle(h);
    return killed;
#else
    (void)expected_exe_lower;
    return false;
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

bool RunProcessSync(const std::filesystem::path& executable,
                    const std::vector<std::string>& args,
                    const std::filesystem::path& working_dir,
                    LogCallback on_log,
                    const std::atomic<bool>& cancel_flag,
                    int& out_exit_code,
                    std::string& out_error) {
    out_exit_code = -1;
    ProcessRunner runner;
    std::mutex mtx;
    std::condition_variable cv;
    bool done = false;
    int code = -1;

    if (!runner.Start(
            executable,
            args,
            working_dir,
            std::move(on_log),
            [&](int ec) {
                {
                    std::lock_guard<std::mutex> lk(mtx);
                    code = ec;
                    done = true;
                }
                cv.notify_all();
            },
            out_error)) {
        return false;
    }

    std::unique_lock<std::mutex> lk(mtx);
    while (!done) {
        if (cancel_flag.load()) {
            lk.unlock();
            runner.Stop();
            lk.lock();
            cv.wait_for(lk, std::chrono::seconds(3), [&]() { return done; });
            out_error = "Operation cancelled.";
            return false;
        }
        cv.wait_for(lk, std::chrono::milliseconds(100), [&]() { return done; });
    }

    out_exit_code = code;
    return true;
}

bool RunShellCommand(const std::string& command_line,
                     const std::filesystem::path& working_dir,
                     LogCallback on_log,
                     int& out_exit_code) {
    out_exit_code = 0;
    if (command_line.empty()) return true;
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

    std::wstring full_cmd = L"cmd.exe /C " + paths::Utf8ToWide(command_line);
    std::wstring work_dir = working_dir.wstring();
    PROCESS_INFORMATION pi{};

    BOOL ok = CreateProcessW(
        nullptr,
        full_cmd.data(),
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
        out_exit_code = -1;
        return false;
    }

    std::array<char, 2048> buf{};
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

    WaitForSingleObject(pi.hProcess, 30000);
    DWORD code = 0;
    GetExitCodeProcess(pi.hProcess, &code);
    out_exit_code = static_cast<int>(code);
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
    return out_exit_code == 0;
#else
    (void)working_dir;
    (void)on_log;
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
