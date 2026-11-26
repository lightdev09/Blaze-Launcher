#include "auth/microsoft_auth.h"
#include "core/crypto.h"
#include "core/http_client.h"
#include "core/paths.h"

#include <nlohmann/json.hpp>

#include <algorithm>
#include <chrono>
#include <fstream>
#include <thread>

namespace blaze::auth {

namespace {

using json = nlohmann::json;

int64_t NowEpochSec() {
    return std::chrono::duration_cast<std::chrono::seconds>(
               std::chrono::system_clock::now().time_since_epoch())
        .count();
}

std::string FormatDashedUuid(const std::string& raw) {
    std::string clean;
    clean.reserve(32);
    for (char c : raw) {
        if (c != '-') clean.push_back(c);
    }
    if (clean.size() != 32) return raw;
    return clean.substr(0, 8) + "-" + clean.substr(8, 4) + "-" + clean.substr(12, 4) + "-" +
           clean.substr(16, 4) + "-" + clean.substr(20, 12);
}

std::string StripDashes(const std::string& uuid) {
    std::string clean;
    for (char c : uuid) {
        if (c != '-') clean.push_back(c);
    }
    return clean;
}

std::string DecodeXstsError(uint64_t xerr) {
    switch (xerr) {
        case 2148916233ULL:
            return "This Microsoft account does not have an Xbox profile. Sign into xbox.com once to create one.";
        case 2148916235ULL:
            return "Xbox Live is unavailable in your account's region.";
        case 2148916236ULL:
        case 2148916237ULL:
            return "This Microsoft account requires adult verification on Xbox.";
        case 2148916238ULL:
            return "This is a child Microsoft account and must be added to a Microsoft Family by an adult.";
        default:
            return "Xbox XSTS authorization failed (XErr " + std::to_string(xerr) + ").";
    }
}

} // namespace

bool MicrosoftAuth::RequestDeviceCode(const std::string& client_id,
                                      DeviceCodeSession& out_session,
                                      std::string& out_error) {
    if (client_id.empty()) {
        out_error = "No Microsoft Azure Client ID configured. Set it in Settings (see README for aka.ms/mce-reviewappid) or use a Dev Offline Profile.";
        return false;
    }

    auto resp = http::Client::PostForm(
        "https://login.microsoftonline.com/consumers/oauth2/v2.0/devicecode",
        {
            {"client_id", client_id},
            {"scope", "XboxLive.signin offline_access"}
        });

    if (!resp.Ok()) {
        out_error = resp.error.empty()
                        ? ("Microsoft device code request failed (HTTP " + std::to_string(resp.status_code) + "): " + resp.body)
                        : resp.error;
        return false;
    }

    try {
        auto j = json::parse(resp.body);
        out_session.device_code = j.at("device_code").get<std::string>();
        out_session.user_code = j.at("user_code").get<std::string>();
        out_session.verification_uri = j.value("verification_uri", "https://www.microsoft.com/link");
        out_session.interval_sec = std::max(3, j.value("interval", 5));
        out_session.expires_in_sec = j.value("expires_in", 900);
        out_session.message = j.value("message", "");
        return true;
    } catch (const std::exception& e) {
        out_error = std::string("Invalid device code JSON: ") + e.what();
        return false;
    }
}

bool MicrosoftAuth::PollAndCompleteLogin(const std::string& client_id,
                                         const DeviceCodeSession& session,
                                         const std::atomic<bool>& cancel_flag,
                                         StatusCallback on_status,
                                         Account& out_account,
                                         std::string& out_error) {
    const int64_t deadline = NowEpochSec() + session.expires_in_sec;
    int interval = std::max(3, session.interval_sec);

    if (on_status) {
        on_status("Enter code " + session.user_code + " at " + session.verification_uri);
    }

    std::string ms_access;
    std::string ms_refresh;

    while (NowEpochSec() < deadline) {
        for (int i = 0; i < interval * 10; ++i) {
            if (cancel_flag.load()) {
                out_error = "Sign-in cancelled.";
                return false;
            }
            std::this_thread::sleep_for(std::chrono::milliseconds(100));
        }

        auto resp = http::Client::PostForm(
            "https://login.microsoftonline.com/consumers/oauth2/v2.0/token",
            {
                {"grant_type", "urn:ietf:params:oauth:grant-type:device_code"},
                {"client_id", client_id},
                {"device_code", session.device_code}
            });

        if (!resp.error.empty()) {
            out_error = resp.error;
            return false;
        }

        try {
            auto j = json::parse(resp.body);
            if (resp.Ok() && j.contains("access_token")) {
                ms_access = j.at("access_token").get<std::string>();
                ms_refresh = j.value("refresh_token", "");
                break;
            }
            std::string err = j.value("error", "unknown_error");
            if (err == "authorization_pending") {
                continue;
            } else if (err == "slow_down") {
                interval += 5;
                continue;
            } else if (err == "authorization_declined") {
                out_error = "Microsoft sign-in was declined.";
                return false;
            } else if (err == "expired_token") {
                out_error = "Sign-in code expired. Please try again.";
                return false;
            } else {
                out_error = "Microsoft OAuth error: " + j.value("error_description", err);
                return false;
            }
        } catch (const std::exception& e) {
            out_error = std::string("Unexpected OAuth token response: ") + e.what();
            return false;
        }
    }

    if (ms_access.empty()) {
        out_error = "Sign-in timed out.";
        return false;
    }

    return ExchangeTokensToMinecraft(ms_access, ms_refresh, std::move(on_status), out_account, out_error);
}

bool MicrosoftAuth::EnsureFreshToken(const std::string& client_id,
                                     Account& account,
                                     StatusCallback on_status,
                                     std::string& out_error) {
    if (!account.is_microsoft) return true;
    // Still valid with at least 5 minutes left
    if (!account.mc_access_token.empty() && account.mc_expires_epoch > NowEpochSec() + 300) {
        return true;
    }
    if (account.ms_refresh_token.empty() || client_id.empty()) {
        out_error = "Microsoft session expired. Please sign in again.";
        return false;
    }

    if (on_status) on_status("Refreshing Microsoft session...");
    auto resp = http::Client::PostForm(
        "https://login.microsoftonline.com/consumers/oauth2/v2.0/token",
        {
            {"client_id", client_id},
            {"grant_type", "refresh_token"},
            {"refresh_token", account.ms_refresh_token},
            {"scope", "XboxLive.signin offline_access"}
        });

    if (!resp.Ok()) {
        out_error = "Failed to refresh Microsoft token (HTTP " + std::to_string(resp.status_code) + "). Please sign in again.";
        return false;
    }

    try {
        auto j = json::parse(resp.body);
        std::string ms_access = j.at("access_token").get<std::string>();
        std::string ms_refresh = j.value("refresh_token", account.ms_refresh_token);
        return ExchangeTokensToMinecraft(ms_access, ms_refresh, std::move(on_status), account, out_error);
    } catch (const std::exception& e) {
        out_error = std::string("Invalid refresh response: ") + e.what();
        return false;
    }
}

bool MicrosoftAuth::ExchangeTokensToMinecraft(const std::string& ms_access_token,
                                              const std::string& ms_refresh_token,
                                              StatusCallback on_status,
                                              Account& out_account,
                                              std::string& out_error) {
    // Step 2: Xbox Live Authentication
    if (on_status) on_status("Authenticating with Xbox Live...");
    json xbl_req = {
        {"Properties", {
            {"AuthMethod", "RPS"},
            {"SiteName", "user.auth.xboxlive.com"},
            {"RpsTicket", "d=" + ms_access_token}
        }},
        {"RelyingParty", "http://auth.xboxlive.com"},
        {"TokenType", "JWT"}
    };

    auto xbl_resp = http::Client::PostJson("https://user.auth.xboxlive.com/user/authenticate", xbl_req.dump());
    if (!xbl_resp.Ok()) {
        out_error = "Xbox Live authentication failed (HTTP " + std::to_string(xbl_resp.status_code) + ").";
        return false;
    }

    std::string xbl_token;
    std::string uhs;
    try {
        auto j = json::parse(xbl_resp.body);
        xbl_token = j.at("Token").get<std::string>();
        uhs = j.at("DisplayClaims").at("xui").at(0).at("uhs").get<std::string>();
    } catch (const std::exception& e) {
        out_error = std::string("Failed to parse Xbox Live response: ") + e.what();
        return false;
    }

    // Step 3: XSTS Token
    if (on_status) on_status("Requesting XSTS authorization...");
    json xsts_req = {
        {"Properties", {
            {"SandboxId", "RETAIL"},
            {"UserTokens", json::array({xbl_token})}
        }},
        {"RelyingParty", "rp://api.minecraftservices.com/"},
        {"TokenType", "JWT"}
    };

    auto xsts_resp = http::Client::PostJson("https://xsts.auth.xboxlive.com/xsts/authorize", xsts_req.dump());
    if (!xsts_resp.Ok()) {
        try {
            auto ej = json::parse(xsts_resp.body);
            if (ej.contains("XErr")) {
                out_error = DecodeXstsError(ej.at("XErr").get<uint64_t>());
                return false;
            }
        } catch (...) {}
        out_error = "XSTS authorization failed (HTTP " + std::to_string(xsts_resp.status_code) + ").";
        return false;
    }

    std::string xsts_token;
    std::string xuid;
    try {
        auto j = json::parse(xsts_resp.body);
        xsts_token = j.at("Token").get<std::string>();
        if (j.contains("DisplayClaims") && j["DisplayClaims"].contains("xui") && !j["DisplayClaims"]["xui"].empty()) {
            xuid = j["DisplayClaims"]["xui"][0].value("xid", "");
        }
    } catch (const std::exception& e) {
        out_error = std::string("Failed to parse XSTS response: ") + e.what();
        return false;
    }

    // Step 4: Minecraft Services Login
    if (on_status) on_status("Signing into Minecraft Services...");
    json mc_req = {
        {"identityToken", "XBL3.0 x=" + uhs + ";" + xsts_token}
    };

    auto mc_resp = http::Client::PostJson("https://api.minecraftservices.com/authentication/login_with_xbox", mc_req.dump());
    if (!mc_resp.Ok()) {
        if (mc_resp.status_code == 403) {
            out_error = "Mojang returned HTTP 403 (Invalid App Registration). Your Azure Client ID must be approved via https://aka.ms/mce-reviewappid.";
        } else {
            out_error = "Minecraft Services login failed (HTTP " + std::to_string(mc_resp.status_code) + "): " + mc_resp.body;
        }
        return false;
    }

    std::string mc_token;
    int64_t expires_in = 86400;
    try {
        auto j = json::parse(mc_resp.body);
        mc_token = j.at("access_token").get<std::string>();
        expires_in = j.value("expires_in", 86400);
    } catch (const std::exception& e) {
        out_error = std::string("Failed to parse Minecraft login response: ") + e.what();
        return false;
    }

    // Step 5: Minecraft Profile & Game Ownership
    if (on_status) on_status("Loading Minecraft profile...");
    auto prof_resp = http::Client::Get(
        "https://api.minecraftservices.com/minecraft/profile",
        {{"Authorization", "Bearer " + mc_token}});

    if (!prof_resp.Ok()) {
        if (prof_resp.status_code == 404) {
            out_error = "This Microsoft account does not own Minecraft: Java Edition (or has not set a profile name).";
        } else {
            out_error = "Failed to fetch Minecraft profile (HTTP " + std::to_string(prof_resp.status_code) + ").";
        }
        return false;
    }

    try {
        auto j = json::parse(prof_resp.body);
        std::string raw_id = j.at("id").get<std::string>();
        out_account.id = StripDashes(raw_id);
        out_account.uuid = FormatDashedUuid(raw_id);
        out_account.username = j.at("name").get<std::string>();
        out_account.is_microsoft = true;
        out_account.ms_refresh_token = ms_refresh_token;
        out_account.mc_access_token = mc_token;
        out_account.mc_expires_epoch = NowEpochSec() + expires_in;
        out_account.xuid = xuid;

        if (j.contains("skins") && j["skins"].is_array()) {
            for (const auto& s : j["skins"]) {
                if (s.value("state", "") == "ACTIVE") {
                    out_account.skin_url = s.value("url", "");
                    out_account.skin_slim = (s.value("variant", "CLASSIC") == "SLIM");
                    break;
                }
            }
        }
        if (j.contains("capes") && j["capes"].is_array()) {
            for (const auto& c : j["capes"]) {
                if (c.value("state", "") == "ACTIVE") {
                    out_account.cape_url = c.value("url", "");
                    break;
                }
            }
        }
    } catch (const std::exception& e) {
        out_error = std::string("Failed to parse Minecraft profile: ") + e.what();
        return false;
    }

    CacheAccountSkin(out_account);
    return true;
}

void MicrosoftAuth::CacheAccountSkin(Account& account) {
    if (account.skin_url.empty()) return;
    auto dest = paths::SkinsCacheDir() / (account.id + ".png");
    std::string err;
    if (http::Client::DownloadFile(account.skin_url, dest, err)) {
        account.cached_skin_path = dest.string();
    }
}

Account MicrosoftAuth::CreateDevOfflineAccount(const std::string& username) {
    std::string clean_name = username;
    if (clean_name.empty()) clean_name = "BlazePlayer";
    if (clean_name.size() > 16) clean_name.resize(16);

    Account acc;
    acc.username = clean_name;
    acc.uuid = crypto::OfflineMinecraftUuid(clean_name);
    acc.id = "offline_" + StripDashes(acc.uuid);
    acc.is_microsoft = false;
    acc.mc_access_token = "0";
    acc.xuid = "0";
    return acc;
}

// -----------------------------------------------------------------------------
// AccountStore
// -----------------------------------------------------------------------------

void AccountStore::Load() {
    accounts_.clear();
    active_id_.clear();

    std::ifstream ifs(paths::AccountsFile());
    if (!ifs) return;

    try {
        json j;
        ifs >> j;
        active_id_ = j.value("active_id", "");
        if (j.contains("accounts") && j["accounts"].is_array()) {
            for (const auto& a : j["accounts"]) {
                Account acc;
                acc.id = a.value("id", "");
                acc.username = a.value("username", "");
                acc.uuid = a.value("uuid", "");
                acc.is_microsoft = a.value("is_microsoft", false);
                acc.ms_refresh_token = crypto::UnprotectSecret(a.value("ms_refresh_enc", ""));
                acc.mc_access_token = crypto::UnprotectSecret(a.value("mc_access_enc", ""));
                acc.mc_expires_epoch = a.value("mc_expires_epoch", static_cast<int64_t>(0));
                acc.xuid = a.value("xuid", "");
                acc.skin_url = a.value("skin_url", "");
                acc.cape_url = a.value("cape_url", "");
                acc.skin_slim = a.value("skin_slim", false);
                acc.cached_skin_path = a.value("cached_skin_path", "");
                if (!acc.id.empty() && !acc.username.empty()) {
                    accounts_.push_back(std::move(acc));
                }
            }
        }
        if (active_id_.empty() && !accounts_.empty()) {
            active_id_ = accounts_.front().id;
        }
    } catch (...) {
        accounts_.clear();
    }
}

void AccountStore::Save() const {
    paths::EnsureBaseDirs();
    json arr = json::array();
    for (const auto& acc : accounts_) {
        arr.push_back({
            {"id", acc.id},
            {"username", acc.username},
            {"uuid", acc.uuid},
            {"is_microsoft", acc.is_microsoft},
            {"ms_refresh_enc", crypto::ProtectSecret(acc.ms_refresh_token)},
            {"mc_access_enc", crypto::ProtectSecret(acc.mc_access_token)},
            {"mc_expires_epoch", acc.mc_expires_epoch},
            {"xuid", acc.xuid},
            {"skin_url", acc.skin_url},
            {"cape_url", acc.cape_url},
            {"skin_slim", acc.skin_slim},
            {"cached_skin_path", acc.cached_skin_path}
        });
    }

    json root = {
        {"active_id", active_id_},
        {"accounts", arr}
    };

    std::ofstream ofs(paths::AccountsFile(), std::ios::trunc);
    if (ofs) {
        ofs << root.dump(2);
    }
}

void AccountStore::SetActiveAccountId(const std::string& id) {
    active_id_ = id;
    Save();
}

Account* AccountStore::ActiveAccount() {
    for (auto& a : accounts_) {
        if (a.id == active_id_) return &a;
    }
    return accounts_.empty() ? nullptr : &accounts_.front();
}

const Account* AccountStore::ActiveAccount() const {
    for (const auto& a : accounts_) {
        if (a.id == active_id_) return &a;
    }
    return accounts_.empty() ? nullptr : &accounts_.front();
}

void AccountStore::UpsertAccount(const Account& account, bool make_active) {
    bool found = false;
    for (auto& a : accounts_) {
        if (a.id == account.id) {
            a = account;
            found = true;
            break;
        }
    }
    if (!found) {
        accounts_.push_back(account);
    }
    if (make_active || active_id_.empty()) {
        active_id_ = account.id;
    }
    Save();
}

void AccountStore::RemoveAccount(const std::string& id) {
    accounts_.erase(
        std::remove_if(accounts_.begin(), accounts_.end(), [&](const Account& a) { return a.id == id; }),
        accounts_.end());
    if (active_id_ == id) {
        active_id_ = accounts_.empty() ? "" : accounts_.front().id;
    }
    Save();
}

} // namespace blaze::auth
