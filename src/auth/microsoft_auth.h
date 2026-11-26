#pragma once

#include <atomic>
#include <cstdint>
#include <filesystem>
#include <functional>
#include <optional>
#include <string>
#include <vector>

namespace blaze::auth {

struct CapeInfo {
    std::string id;
    std::string alias;
    std::string url;
    std::string state; // "ACTIVE" or "INACTIVE"
    std::string cached_path;
};

struct Account {
    std::string id;               // Internal ID (usually uuid without dashes)
    std::string username;
    std::string uuid;             // Dashed UUID
    bool is_microsoft = false;

    std::string ms_refresh_token; // Plaintext in memory, DPAPI-encrypted on disk
    std::string mc_access_token;  // Plaintext in memory, DPAPI-encrypted on disk
    int64_t mc_expires_epoch = 0;
    std::string xuid;

    std::string skin_url;
    std::string cape_url;
    std::string active_cape_id;
    bool skin_slim = false;
    std::string cached_skin_path;
    std::string cached_cape_path;
    std::vector<CapeInfo> capes;
};

struct DeviceCodeSession {
    std::string device_code;
    std::string user_code;
    std::string verification_uri;
    int interval_sec = 5;
    int expires_in_sec = 900;
    std::string message;
};

using StatusCallback = std::function<void(const std::string& status_msg)>;
using OpenUrlCallback = std::function<void(const std::string& url)>;

class MicrosoftAuth {
public:
    // Method A (Recommended): OAuth2 Authorization Code + PKCE with localhost loopback listener
    static bool LoginWithBrowserPkce(const std::string& client_id,
                                     const std::atomic<bool>& cancel_flag,
                                     OpenUrlCallback on_open_url,
                                     StatusCallback on_status,
                                     Account& out_account,
                                     std::string& out_error);

    // Method B: Microsoft OAuth2 Device Code Flow (scope: XboxLive.signin offline_access)
    static bool RequestDeviceCode(const std::string& client_id,
                                  DeviceCodeSession& out_session,
                                  std::string& out_error);

    static bool PollAndCompleteLogin(const std::string& client_id,
                                     const DeviceCodeSession& session,
                                     const std::atomic<bool>& cancel_flag,
                                     StatusCallback on_status,
                                     Account& out_account,
                                     std::string& out_error);

    // Refresh Minecraft access token using saved MS refresh token if needed
    static bool EnsureFreshToken(const std::string& client_id,
                                 Account& account,
                                 StatusCallback on_status,
                                 std::string& out_error);

    // Re-fetch /minecraft/profile (updates skins, owned capes, active cape, and local PNG caches)
    static bool RefreshMinecraftProfile(Account& account, std::string& out_error);

    // Download active skin & cape PNGs into cache folder (best-effort)
    static void CacheAccountSkin(Account& account);

    // Create a local singleplayer test profile
    static Account CreateDevOfflineAccount(const std::string& username);

private:
    static bool ExchangeTokensToMinecraft(const std::string& ms_access_token,
                                          const std::string& ms_refresh_token,
                                          StatusCallback on_status,
                                          Account& out_account,
                                          std::string& out_error);
};

class AccountStore {
public:
    void Load();
    void Save() const;

    const std::vector<Account>& Accounts() const { return accounts_; }
    std::vector<Account>& Accounts() { return accounts_; }

    std::string ActiveAccountId() const { return active_id_; }
    void SetActiveAccountId(const std::string& id);

    Account* ActiveAccount();
    const Account* ActiveAccount() const;

    void UpsertAccount(const Account& account, bool make_active = true);
    void RemoveAccount(const std::string& id);

private:
    std::vector<Account> accounts_;
    std::string active_id_;
};

} // namespace blaze::auth
