#include "core/discord_rpc.h"

#include <nlohmann/json.hpp>

#include <chrono>
#include <cstring>
#include <vector>

#ifdef _WIN32
#include <windows.h>
#endif

namespace blaze::core {

namespace {

using json = nlohmann::json;

constexpr uint32_t kOpHandshake = 0;
constexpr uint32_t kOpFrame = 1;
constexpr uint32_t kOpClose = 2;
constexpr uint32_t kOpPing = 3;
constexpr uint32_t kOpPong = 4;

std::string TruncateUtf8Safe(const std::string& s, size_t max_bytes) {
    if (s.size() <= max_bytes) return s;
    size_t len = max_bytes;
    while (len > 0 && (static_cast<unsigned char>(s[len]) & 0xC0) == 0x80) {
        --len;
    }
    return s.substr(0, len);
}

} // namespace

DiscordRpcClient::DiscordRpcClient() = default;

DiscordRpcClient::~DiscordRpcClient() {
    Shutdown();
}

std::string DiscordRpcClient::ApplicationId() const {
    std::lock_guard<std::mutex> lk(mutex_);
    return app_id_;
}

void DiscordRpcClient::Start(const std::string& application_id) {
    std::lock_guard<std::mutex> lk(mutex_);
    if (!application_id.empty()) {
        app_id_ = application_id;
    }
    if (started_) return;
    started_ = true;
    stop_requested_ = false;
    worker_ = std::thread(&DiscordRpcClient::WorkerLoop, this);
}

void DiscordRpcClient::Shutdown() {
    {
        std::lock_guard<std::mutex> lk(mutex_);
        if (!started_) return;
        stop_requested_ = true;
    }
    cv_.notify_all();
    if (worker_.joinable()) {
        worker_.join();
    }
    std::lock_guard<std::mutex> lk(mutex_);
    started_ = false;
    connected_.store(false);
}

void DiscordRpcClient::SetEnabled(bool enabled) {
    {
        std::lock_guard<std::mutex> lk(mutex_);
        if (enabled_ == enabled) return;
        enabled_ = enabled;
        dirty_ = true;
    }
    cv_.notify_all();
}

void DiscordRpcClient::SetActivity(const DiscordActivity& activity) {
    {
        std::lock_guard<std::mutex> lk(mutex_);
        has_activity_ = true;
        activity_ = activity;
        dirty_ = true;
    }
    cv_.notify_all();
}

void DiscordRpcClient::ClearActivity() {
    {
        std::lock_guard<std::mutex> lk(mutex_);
        has_activity_ = false;
        activity_ = DiscordActivity{};
        dirty_ = true;
    }
    cv_.notify_all();
}

void DiscordRpcClient::ClosePipe() {
#ifdef _WIN32
    if (pipe_handle_ != nullptr) {
        HANDLE h = static_cast<HANDLE>(pipe_handle_);
        CloseHandle(h);
        pipe_handle_ = nullptr;
    }
#endif
    connected_.store(false);
}

bool DiscordRpcClient::SendFrame(uint32_t opcode, const std::string& json_payload) {
#ifdef _WIN32
    if (pipe_handle_ == nullptr) return false;
    HANDLE h = static_cast<HANDLE>(pipe_handle_);

    const uint32_t len = static_cast<uint32_t>(json_payload.size());
    std::vector<char> packet(8 + len);
    std::memcpy(packet.data(), &opcode, 4);
    std::memcpy(packet.data() + 4, &len, 4);
    if (len > 0) {
        std::memcpy(packet.data() + 8, json_payload.data(), len);
    }

    size_t total_written = 0;
    while (total_written < packet.size()) {
        DWORD written = 0;
        BOOL ok = WriteFile(
            h,
            packet.data() + total_written,
            static_cast<DWORD>(packet.size() - total_written),
            &written,
            nullptr);
        if (!ok || written == 0) {
            return false;
        }
        total_written += written;
    }
    return true;
#else
    (void)opcode;
    (void)json_payload;
    return false;
#endif
}

bool DiscordRpcClient::ReadFrameWithTimeout(uint32_t& out_opcode,
                                            std::string& out_payload,
                                            int timeout_ms) {
#ifdef _WIN32
    if (pipe_handle_ == nullptr) return false;
    HANDLE h = static_cast<HANDLE>(pipe_handle_);

    auto deadline = std::chrono::steady_clock::now() + std::chrono::milliseconds(timeout_ms);
    while (true) {
        DWORD avail = 0;
        if (!PeekNamedPipe(h, nullptr, 0, nullptr, &avail, nullptr)) {
            return false;
        }
        if (avail >= 8) break;
        if (std::chrono::steady_clock::now() >= deadline) {
            return false;
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(15));
    }

    uint32_t header[2] = {0, 0};
    DWORD read_bytes = 0;
    if (!ReadFile(h, header, 8, &read_bytes, nullptr) || read_bytes != 8) {
        return false;
    }

    out_opcode = header[0];
    const uint32_t payload_len = header[1];
    if (payload_len > 1024 * 1024) {
        return false;
    }

    out_payload.assign(payload_len, '\0');
    size_t total_read = 0;
    while (total_read < payload_len) {
        DWORD chunk = 0;
        if (!ReadFile(h,
                      out_payload.data() + total_read,
                      static_cast<DWORD>(payload_len - total_read),
                      &chunk,
                      nullptr) || chunk == 0) {
            return false;
        }
        total_read += chunk;
    }
    return true;
#else
    (void)out_opcode;
    (void)out_payload;
    (void)timeout_ms;
    return false;
#endif
}

bool DiscordRpcClient::DrainIncomingNonBlocking() {
#ifdef _WIN32
    if (pipe_handle_ == nullptr) return false;
    HANDLE h = static_cast<HANDLE>(pipe_handle_);

    while (true) {
        DWORD avail = 0;
        if (!PeekNamedPipe(h, nullptr, 0, nullptr, &avail, nullptr)) {
            return false;
        }
        if (avail < 8) return true;

        uint32_t op = 0;
        std::string payload;
        if (!ReadFrameWithTimeout(op, payload, 200)) {
            return false;
        }
        if (op == kOpPing) {
            if (!SendFrame(kOpPong, payload)) return false;
        } else if (op == kOpClose) {
            return false;
        }
    }
#else
    return false;
#endif
}

bool DiscordRpcClient::TryConnectAndHandshake(const std::string& app_id) {
#ifdef _WIN32
    if (app_id.empty()) return false;
    ClosePipe();

    HANDLE handle = INVALID_HANDLE_VALUE;
    for (int i = 0; i < 10; ++i) {
        std::wstring pipe_name = L"\\\\.\\pipe\\discord-ipc-" + std::to_wstring(i);
        handle = CreateFileW(
            pipe_name.c_str(),
            GENERIC_READ | GENERIC_WRITE,
            0,
            nullptr,
            OPEN_EXISTING,
            0,
            nullptr);
        if (handle != INVALID_HANDLE_VALUE) {
            break;
        }
    }

    if (handle == INVALID_HANDLE_VALUE) {
        return false;
    }

    pipe_handle_ = static_cast<void*>(handle);

    json hs = {
        {"v", 1},
        {"client_id", app_id}
    };
    if (!SendFrame(kOpHandshake, hs.dump())) {
        ClosePipe();
        return false;
    }

    uint32_t resp_op = 0;
    std::string resp_payload;
    if (!ReadFrameWithTimeout(resp_op, resp_payload, 1500) || resp_op != kOpFrame) {
        ClosePipe();
        return false;
    }

    connected_.store(true);
    return true;
#else
    (void)app_id;
    return false;
#endif
}

bool DiscordRpcClient::SendCurrentPresence(bool has_activity, const DiscordActivity& activity) {
#ifdef _WIN32
    if (!connected_.load() || pipe_handle_ == nullptr) return false;

    json args;
    args["pid"] = static_cast<uint64_t>(GetCurrentProcessId());

    if (has_activity) {
        json act = json::object();
        if (!activity.details.empty()) {
            act["details"] = TruncateUtf8Safe(activity.details, 128);
        }
        if (!activity.state.empty()) {
            act["state"] = TruncateUtf8Safe(activity.state, 128);
        }
        if (activity.start_timestamp > 0) {
            act["timestamps"] = {{"start", activity.start_timestamp}};
        }
        if (!activity.large_image.empty()) {
            json assets = {{"large_image", activity.large_image}};
            if (!activity.large_text.empty()) {
                assets["large_text"] = TruncateUtf8Safe(activity.large_text, 128);
            }
            act["assets"] = std::move(assets);
        }
        args["activity"] = std::move(act);
    } else {
        args["activity"] = nullptr;
    }

    json frame = {
        {"cmd", "SET_ACTIVITY"},
        {"args", std::move(args)},
        {"nonce", "blaze-" + std::to_string(++nonce_counter_)}
    };

    if (!SendFrame(kOpFrame, frame.dump())) {
        return false;
    }

    // Read immediate response (non-fatal if delayed)
    uint32_t resp_op = 0;
    std::string resp_payload;
    if (ReadFrameWithTimeout(resp_op, resp_payload, 250)) {
        if (resp_op == kOpClose) return false;
        if (resp_op == kOpPing) {
            SendFrame(kOpPong, resp_payload);
        }
    }
    return true;
#else
    (void)has_activity;
    (void)activity;
    return false;
#endif
}

void DiscordRpcClient::WorkerLoop() {
    while (true) {
        bool should_stop = false;
        bool is_enabled = false;
        bool has_act = false;
        bool is_dirty = false;
        DiscordActivity act_copy;
        std::string app_id_copy;

        {
            std::unique_lock<std::mutex> lk(mutex_);
            if (!stop_requested_ && !dirty_) {
                if (enabled_) {
                    // Wake periodically to auto-connect if Discord opens later or respond to pings
                    cv_.wait_for(lk, std::chrono::seconds(connected_.load() ? 20 : 12), [this]() {
                        return stop_requested_ || dirty_;
                    });
                } else {
                    cv_.wait(lk, [this]() {
                        return stop_requested_ || dirty_;
                    });
                }
            }
            should_stop = stop_requested_;
            is_enabled = enabled_;
            has_act = has_activity_;
            is_dirty = dirty_;
            act_copy = activity_;
            app_id_copy = app_id_;
            dirty_ = false;
        }

        if (should_stop) {
            if (connected_.load()) {
                SendCurrentPresence(false, DiscordActivity{});
                SendFrame(kOpClose, "{}");
            }
            ClosePipe();
            break;
        }

        if (!is_enabled) {
            if (connected_.load()) {
                SendCurrentPresence(false, DiscordActivity{});
                SendFrame(kOpClose, "{}");
                ClosePipe();
            }
            continue;
        }

        if (!connected_.load()) {
            if (TryConnectAndHandshake(app_id_copy)) {
                is_dirty = true;
            } else {
                continue;
            }
        } else {
            if (!DrainIncomingNonBlocking()) {
                ClosePipe();
                continue;
            }
        }

        if (is_dirty) {
            if (!SendCurrentPresence(has_act, act_copy)) {
                ClosePipe();
            }
        }
    }
}

} // namespace blaze::core
