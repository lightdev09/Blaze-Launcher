#pragma once

#include <atomic>
#include <cstdint>
#include <filesystem>
#include <functional>
#include <string>
#include <vector>

namespace blaze::servers {

struct PlayitTunnelInfo {
    std::string id;
    std::string name;
    std::string tunnel_type;
    std::string display_address;
    std::string local_ip;
    int local_port = 0;
    bool enabled = true;
    std::string disabled_reason;
};

struct PlayitRunData {
    std::string agent_id;
    std::string account_status; // "verified", "guest", "email-not-verified", etc.
    bool is_guest = false;
    bool email_verified = true;
    std::vector<PlayitTunnelInfo> tunnels;
};

struct PlayitStoredAccount {
    std::string secret_key;
    std::string agent_id;
    bool is_guest = false;
};

enum class PlayitClaimState {
    WaitingForUserVisit,
    WaitingForUser,
    UserAccepted,
    UserRejected,
    ExpiredOrInvalid,
    Error
};

using PlayitStatusCallback = std::function<void(const std::string& status)>;

class PlayitManager {
public:
    static std::filesystem::path PlayitDir();
    static std::filesystem::path DaemonExePath();
    static std::filesystem::path SecretTomlPath();
    static std::filesystem::path ConfigJsonPath();
    static std::filesystem::path PidFilePath();

    // Persistence of the machine-level playit.gg agent secret
    static bool LoadStoredAccount(PlayitStoredAccount& out_account);
    static bool SaveStoredAccount(const PlayitStoredAccount& account, std::string& out_error);
    static void ClearStoredAccount();
    static bool HasStoredSecret();

    // Generates a 16-hex-character random claim code and builds the claim URL
    static std::string GenerateClaimCode();
    static std::string BuildClaimUrl(const std::string& claim_code);

    // Ensures the official signed playitd.exe binary is downloaded into <DataDir>/tools/playit/playitd.exe
    static bool EnsureDaemonBinary(PlayitStatusCallback on_status,
                                   const std::atomic<bool>& cancel_flag,
                                   std::filesystem::path& out_exe_path,
                                   std::string& out_error);

    // Claim handshake against https://api.playit.gg
    static PlayitClaimState PollClaimSetup(const std::string& claim_code, std::string& out_error);
    static bool ExchangeClaimForSecret(const std::string& claim_code,
                                       std::string& out_secret_key,
                                       std::string& out_error);

    // Authenticated Agent API calls (Authorization: agent-key <secret>)
    static bool FetchRunData(const std::string& secret_key,
                             PlayitRunData& out_data,
                             bool& out_auth_invalid,
                             std::string& out_error);

    static bool FetchAccountTunnels(const std::string& secret_key,
                                    std::vector<PlayitTunnelInfo>& out_tunnels,
                                    std::string& out_error);

    // Ensures a minecraft-java tunnel exists for this agent pointing to 127.0.0.1:<local_port>.
    // Automatically creates one via /v1/tunnels/create if none exists, or updates local_port via
    // /v1/tunnels/config if the existing tunnel points to a different port.
    static bool EnsureMinecraftJavaTunnel(const std::string& secret_key,
                                          const std::string& agent_id,
                                          const std::string& server_name,
                                          int local_port,
                                          const std::string& preferred_tunnel_id,
                                          const std::atomic<bool>& cancel_flag,
                                          PlayitStatusCallback on_status,
                                          PlayitTunnelInfo& out_tunnel,
                                          std::string& out_error);
};

} // namespace blaze::servers
