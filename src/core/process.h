#pragma once

#include <atomic>
#include <cstdint>
#include <filesystem>
#include <functional>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

namespace blaze::proc {

using LogCallback = std::function<void(const std::string& line)>;
using ExitCallback = std::function<void(int exit_code)>;

struct ProcessStats {
    uint64_t ram_bytes = 0;
    double cpu_percent = 0.0;
};

class ProcessRunner {
public:
    ProcessRunner() = default;
    ~ProcessRunner();

    ProcessRunner(const ProcessRunner&) = delete;
    ProcessRunner& operator=(const ProcessRunner&) = delete;

    bool Start(const std::filesystem::path& executable,
               const std::vector<std::string>& args,
               const std::filesystem::path& working_dir,
               LogCallback on_log,
               ExitCallback on_exit,
               std::string& out_error,
               bool kill_on_parent_exit = false);

    // Send a line/command to child process stdin (e.g. Minecraft server console commands)
    bool WriteStdin(const std::string& line);

    // Query live RAM (working set bytes) and CPU usage % for the running child process
    bool GetStats(ProcessStats& out_stats);

    uint32_t Pid() const { return pid_.load(); }
    void Stop();
    bool IsRunning() const { return running_.load(); }

private:
    std::atomic<bool> running_{false};
    std::atomic<uint32_t> pid_{0};
    std::mutex handle_mutex_;
    void* process_handle_ = nullptr;
    void* stdin_write_handle_ = nullptr;
    void* job_handle_ = nullptr;
    uint64_t prev_proc_time_100ns_ = 0;
    int64_t prev_sample_steady_ms_ = 0;
    std::thread reader_thread_;
};

// Safely terminates a stale orphaned java.exe / javaw.exe process by PID (verifies image name before terminating)
bool TerminateStaleJavaProcess(uint32_t pid);

// Safely terminates a stale orphaned process by PID if its executable filename matches expected_exe_lower (e.g. "playitd.exe")
bool TerminateStaleProcessByExeName(uint32_t pid, const std::string& expected_exe_lower);

// Run a quick command synchronously and capture combined stdout+stderr (used for `java -version`)
bool RunCaptureOutput(const std::filesystem::path& executable,
                      const std::vector<std::string>& args,
                      std::string& out_output,
                      int& out_exit_code);

// Run a potentially long-running process synchronously (e.g. Forge/NeoForge installer processors),
// streaming stdout/stderr to on_log and respecting cancel_flag.
bool RunProcessSync(const std::filesystem::path& executable,
                    const std::vector<std::string>& args,
                    const std::filesystem::path& working_dir,
                    LogCallback on_log,
                    const std::atomic<bool>& cancel_flag,
                    int& out_exit_code,
                    std::string& out_error);

// Execute a custom shell command (pre-launch / post-exit hook) via cmd.exe /C in working_dir
bool RunShellCommand(const std::string& command_line,
                     const std::filesystem::path& working_dir,
                     LogCallback on_log,
                     int& out_exit_code);

// Open a URL or local folder in the user's OS browser/file explorer
void OpenUrlInBrowser(const std::string& url);
void OpenFolderInExplorer(const std::filesystem::path& folder);

} // namespace blaze::proc
