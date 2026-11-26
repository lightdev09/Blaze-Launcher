#pragma once

#include <atomic>
#include <filesystem>
#include <functional>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

namespace blaze::proc {

using LogCallback = std::function<void(const std::string& line)>;
using ExitCallback = std::function<void(int exit_code)>;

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
               std::string& out_error);

    void Stop();
    bool IsRunning() const { return running_.load(); }

private:
    std::atomic<bool> running_{false};
    std::mutex handle_mutex_;
    void* process_handle_ = nullptr;
    std::thread reader_thread_;
};

// Run a quick command synchronously and capture combined stdout+stderr (used for `java -version`)
bool RunCaptureOutput(const std::filesystem::path& executable,
                      const std::vector<std::string>& args,
                      std::string& out_output,
                      int& out_exit_code);

// Open a URL or local folder in the user's OS browser/file explorer
void OpenUrlInBrowser(const std::string& url);
void OpenFolderInExplorer(const std::filesystem::path& folder);

} // namespace blaze::proc
