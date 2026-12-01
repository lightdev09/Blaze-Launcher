#pragma once

#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <mutex>
#include <string>
#include <thread>

namespace blaze::core {

struct DiscordActivity {
    std::string details;
    std::string state;
    int64_t start_timestamp = 0; // Unix epoch seconds (0 = omit)
    std::string large_image;     // Optional Discord Art Asset key
    std::string large_text;      // Tooltip for large image
};

// Lightweight, zero-dependency native Discord Rich Presence IPC client.
// Communicates directly over Windows Named Pipes (\\.\pipe\discord-ipc-0..9)
// on a low-overhead background thread so the Qt UI thread is never blocked.
class DiscordRpcClient {
public:
    static constexpr const char* kDefaultApplicationId = "1577338734574043136";

    DiscordRpcClient();
    ~DiscordRpcClient();

    DiscordRpcClient(const DiscordRpcClient&) = delete;
    DiscordRpcClient& operator=(const DiscordRpcClient&) = delete;

    void Start(const std::string& application_id = kDefaultApplicationId);
    void Shutdown();

    void SetEnabled(bool enabled);
    void SetActivity(const DiscordActivity& activity);
    void ClearActivity();

    bool IsConnected() const { return connected_.load(); }
    std::string ApplicationId() const;

private:
    void WorkerLoop();
    bool TryConnectAndHandshake(const std::string& app_id);
    void ClosePipe();
    bool SendFrame(uint32_t opcode, const std::string& json_payload);
    bool ReadFrameWithTimeout(uint32_t& out_opcode, std::string& out_payload, int timeout_ms);
    bool DrainIncomingNonBlocking();
    bool SendCurrentPresence(bool has_activity, const DiscordActivity& activity);

    mutable std::mutex mutex_;
    std::condition_variable cv_;
    std::thread worker_;

    std::string app_id_ = kDefaultApplicationId;
    bool started_ = false;
    bool stop_requested_ = false;
    bool enabled_ = false;
    bool has_activity_ = false;
    bool dirty_ = false;
    DiscordActivity activity_;
    uint64_t nonce_counter_ = 1;

    std::atomic<bool> connected_{false};
    void* pipe_handle_ = nullptr; // HANDLE on Windows (INVALID_HANDLE_VALUE stored as nullptr)
};

} // namespace blaze::core
