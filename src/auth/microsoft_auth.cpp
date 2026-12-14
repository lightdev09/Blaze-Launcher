#include "auth/microsoft_auth.h"
#include "core/crypto.h"
#include "core/http_client.h"
#include "core/paths.h"

#include <nlohmann/json.hpp>

#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
#endif

#include <algorithm>
#include <chrono>
#include <fstream>
#include <sstream>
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

std::string UrlDecode(const std::string& s) {
    std::string out;
    out.reserve(s.size());
    for (size_t i = 0; i < s.size(); ++i) {
        if (s[i] == '+') {
            out.push_back(' ');
        } else if (s[i] == '%' && i + 2 < s.size()) {
            char hex[3] = {s[i + 1], s[i + 2], '\0'};
            char* end = nullptr;
            long val = std::strtol(hex, &end, 16);
            if (end == hex + 2) {
                out.push_back(static_cast<char>(val));
                i += 2;
            } else {
                out.push_back(s[i]);
            }
        } else {
            out.push_back(s[i]);
        }
    }
    return out;
}

std::string ExtractQueryParam(const std::string& query, const std::string& key) {
    std::stringstream ss(query);
    std::string kv;
    while (std::getline(ss, kv, '&')) {
        size_t eq = kv.find('=');
        if (eq != std::string::npos && kv.substr(0, eq) == key) {
            return UrlDecode(kv.substr(eq + 1));
        }
    }
    return {};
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

bool MicrosoftAuth::LoginWithBrowserPkce(const std::string& client_id,
                                         const std::atomic<bool>& cancel_flag,
                                         OpenUrlCallback on_open_url,
                                         StatusCallback on_status,
                                         Account& out_account,
                                         std::string& out_error) {
    if (client_id.empty()) {
        out_error = "No Microsoft Azure Client ID configured. Enter your Azure Client ID in Settings (with http://localhost redirect URI enabled).";
        return false;
    }

#ifdef _WIN32
    WSADATA wsa{};
    if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) {
        out_error = "Failed to initialize Winsock2 for OAuth loopback listener.";
        return false;
    }

    SOCKET listen_sock = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (listen_sock == INVALID_SOCKET) {
        WSACleanup();
        out_error = "Could not open local loopback socket for Microsoft OAuth callback.";
        return false;
    }

    sockaddr_in addr{};
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    addr.sin_port = 0; // Let Windows assign a free ephemeral port

    if (bind(listen_sock, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) == SOCKET_ERROR ||
        listen(listen_sock, 1) == SOCKET_ERROR) {
        closesocket(listen_sock);
        WSACleanup();
        out_error = "Could not bind local loopback port on 127.0.0.1.";
        return false;
    }

    int addr_len = sizeof(addr);
    getsockname(listen_sock, reinterpret_cast<sockaddr*>(&addr), &addr_len);
    int port = ntohs(addr.sin_port);

    const std::string redirect_uri = "http://localhost:" + std::to_string(port);
    const std::string code_verifier = crypto::GeneratePkceVerifier();
    const std::string code_challenge = crypto::ComputePkceChallenge(code_verifier);

    std::string auth_url =
        "https://login.microsoftonline.com/consumers/oauth2/v2.0/authorize"
        "?client_id=" + http::Client::UrlEncode(client_id) +
        "&response_type=code"
        "&redirect_uri=" + http::Client::UrlEncode(redirect_uri) +
        "&response_mode=query"
        "&scope=" + http::Client::UrlEncode("XboxLive.signin offline_access") +
        "&code_challenge=" + http::Client::UrlEncode(code_challenge) +
        "&code_challenge_method=S256"
        "&prompt=select_account";

    if (on_status) {
        on_status("Browser opened. Complete Microsoft sign-in in your browser window...");
    }
    if (on_open_url) {
        on_open_url(auth_url);
    }

    std::string auth_code;
    std::string oauth_err;
    const int64_t deadline = NowEpochSec() + 300;

    while (NowEpochSec() < deadline) {
        if (cancel_flag.load()) {
            closesocket(listen_sock);
            WSACleanup();
            out_error = "Sign-in cancelled.";
            return false;
        }

        fd_set rfds;
        FD_ZERO(&rfds);
        FD_SET(listen_sock, &rfds);
        timeval tv{};
        tv.tv_sec = 0;
        tv.tv_usec = 150000; // 150 ms slice

        int sel = select(0, &rfds, nullptr, nullptr, &tv);
        if (sel <= 0) continue;

        SOCKET client_sock = accept(listen_sock, nullptr, nullptr);
        if (client_sock == INVALID_SOCKET) continue;

        char buf[8192]{};
        int received = recv(client_sock, buf, sizeof(buf) - 1, 0);
        if (received > 0) {
            std::string req(buf, static_cast<size_t>(received));
            size_t first_line_end = req.find("\r\n");
            std::string req_line = req.substr(0, first_line_end);
            // Parse "GET /?code=... HTTP/1.1"
            size_t qmark = req_line.find('?');
            size_t sp_after = req_line.find(' ', qmark == std::string::npos ? 4 : qmark);
            if (qmark != std::string::npos && sp_after != std::string::npos && sp_after > qmark) {
                std::string query = req_line.substr(qmark + 1, sp_after - qmark - 1);
                auth_code = ExtractQueryParam(query, "code");
                oauth_err = ExtractQueryParam(query, "error_description");
                if (oauth_err.empty()) oauth_err = ExtractQueryParam(query, "error");
            }

            const bool ok_page = !auth_code.empty();
            std::string html = ok_page
                ? "<html><head><title>Blaze Launcher</title></head>"
                  "<body style='background:#0B0B11;color:#F4F4FC;font-family:Segoe UI,sans-serif;display:flex;align-items:center;justify-content:center;height:90vh;'>"
                  "<div style='background:#12121C;border:1px solid #6945FF;padding:28px 36px;'>"
                  "<h2 style='margin:0 0 8px 0;color:#9F87FF;'>Sign-in received</h2>"
                  "<p style='margin:0;color:#A8A8C4;'>Return to Blaze Launcher. You can close this browser tab.</p>"
                  "</div></body></html>"
                : "<html><head><title>Blaze Launcher</title></head>"
                  "<body style='background:#0B0B11;color:#FFD4D8;font-family:Segoe UI,sans-serif;padding:40px;'>"
                  "<h2>Sign-in did not complete</h2><p>" + oauth_err + "</p></body></html>";

            std::ostringstream http_resp;
            http_resp << "HTTP/1.1 200 OK\r\n"
                      << "Content-Type: text/html; charset=utf-8\r\n"
                      << "Content-Length: " << html.size() << "\r\n"
                      << "Connection: close\r\n\r\n"
                      << html;
            std::string raw_resp = http_resp.str();
            send(client_sock, raw_resp.data(), static_cast<int>(raw_resp.size()), 0);
        }
        closesocket(client_sock);
        if (!auth_code.empty() || !oauth_err.empty()) {
            break;
        }
    }

    closesocket(listen_sock);
    WSACleanup();

    if (!oauth_err.empty() && auth_code.empty()) {
        out_error = "Microsoft OAuth error: " + oauth_err;
        return false;
    }
    if (auth_code.empty()) {
        out_error = "Browser sign-in timed out before completing redirect.";
        return false;
    }

    if (on_status) on_status("Exchanging OAuth2 PKCE authorization code...");
    auto tok_resp = http::Client::PostForm(
        "https://login.microsoftonline.com/consumers/oauth2/v2.0/token",
        {
            {"client_id", client_id},
            {"grant_type", "authorization_code"},
            {"code", auth_code},
            {"redirect_uri", redirect_uri},
            {"code_verifier", code_verifier},
            {"scope", "XboxLive.signin offline_access"}
        });

    if (!tok_resp.Ok()) {
        out_error = "PKCE token exchange failed (HTTP " + std::to_string(tok_resp.status_code) + "): " + tok_resp.body;
        return false;
    }

    try {
        auto j = json::parse(tok_resp.body);
        std::string ms_access = j.at("access_token").get<std::string>();
        std::string ms_refresh = j.value("refresh_token", "");
        return ExchangeTokensToMinecraft(ms_access, ms_refresh, std::move(on_status), out_account, out_error);
    } catch (const std::exception& e) {
        out_error = std::string("Invalid PKCE token JSON: ") + e.what();
        return false;
    }
#else
    (void)cancel_flag;
    (void)on_open_url;
    (void)on_status;
    (void)out_account;
    out_error = "PKCE loopback listener is currently implemented on Windows.";
    return false;
#endif
}

bool MicrosoftAuth::RequestDeviceCode(const std::string& client_id,
                                      DeviceCodeSession& out_session,
                                      std::string& out_error) {
    if (client_id.empty()) {
        out_error = "No Microsoft Azure Client ID configured. Set your Azure Client ID in Settings.";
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

bool MicrosoftAuth::RefreshMinecraftProfile(Account& account, std::string& out_error) {
    if (!account.is_microsoft || account.mc_access_token.empty()) {
        out_error = "Sign in with a Microsoft account first.";
        return false;
    }

    auto prof_resp = http::Client::Get(
        "https://api.minecraftservices.com/minecraft/profile",
        {{"Authorization", "Bearer " + account.mc_access_token}});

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
        account.id = StripDashes(raw_id);
        account.uuid = FormatDashedUuid(raw_id);
        account.username = j.at("name").get<std::string>();

        account.skin_url.clear();
        account.skin_slim = false;
        if (j.contains("skins") && j["skins"].is_array()) {
            for (const auto& s : j["skins"]) {
                if (s.value("state", "") == "ACTIVE") {
                    account.skin_url = s.value("url", "");
                    account.skin_slim = (s.value("variant", "CLASSIC") == "SLIM");
                    break;
                }
            }
        }

        account.capes.clear();
        account.cape_url.clear();
        account.active_cape_id.clear();
        account.cached_cape_path.clear();
        if (j.contains("capes") && j["capes"].is_array()) {
            for (const auto& c : j["capes"]) {
                CapeInfo ci;
                ci.id = c.value("id", "");
                ci.alias = c.value("alias", "Cape");
                ci.url = c.value("url", "");
                ci.state = c.value("state", "INACTIVE");
                if (!ci.id.empty()) {
                    if (ci.state == "ACTIVE") {
                        account.active_cape_id = ci.id;
                        account.cape_url = ci.url;
                    }
                    account.capes.push_back(std::move(ci));
                }
            }
        }
    } catch (const std::exception& e) {
        out_error = std::string("Failed to parse Minecraft profile: ") + e.what();
        return false;
    }

    CacheAccountSkin(account);
    return true;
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

    out_account.is_microsoft = true;
    out_account.ms_refresh_token = ms_refresh_token;
    out_account.mc_access_token = mc_token;
    out_account.mc_expires_epoch = NowEpochSec() + expires_in;
    out_account.xuid = xuid;

    if (on_status) on_status("Loading Minecraft profile, skins, and capes...");
    return RefreshMinecraftProfile(out_account, out_error);
}

void MicrosoftAuth::CacheAccountSkin(Account& account) {
    // Mojang texture URLs identify immutable images. Give a new skin a new
    // path so the 3D viewport and QML portrait cache both see the change.
    account.cached_skin_path.clear();
    if (!account.skin_url.empty()) {
        auto dest = paths::SkinsCacheDir() / ("skin_" + crypto::Sha1Hex(account.skin_url) + ".png");
        std::string err;
        std::error_code ec;
        if (std::filesystem::is_regular_file(dest, ec) || http::Client::DownloadFile(account.skin_url, dest, err)) {
            account.cached_skin_path = dest.string();
        }
    }

    for (auto& cape : account.capes) {
        if (cape.url.empty()) continue;
        std::string safe_id = StripDashes(cape.id);
        auto cdest = paths::SkinsCacheDir() / ("cape_" + safe_id + ".png");
        std::string err;
        if (std::filesystem::exists(cdest) || http::Client::DownloadFile(cape.url, cdest, err)) {
            cape.cached_path = cdest.string();
            if (cape.id == account.active_cape_id || cape.state == "ACTIVE") {
                account.cached_cape_path = cdest.string();
            }
        }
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
                acc.active_cape_id = a.value("active_cape_id", "");
                acc.skin_slim = a.value("skin_slim", false);
                acc.cached_skin_path = a.value("cached_skin_path", "");
                acc.cached_cape_path = a.value("cached_cape_path", "");
                if (a.contains("capes") && a["capes"].is_array()) {
                    for (const auto& cj : a["capes"]) {
                        CapeInfo ci;
                        ci.id = cj.value("id", "");
                        ci.alias = cj.value("alias", "Cape");
                        ci.url = cj.value("url", "");
                        ci.state = cj.value("state", "INACTIVE");
                        ci.cached_path = cj.value("cached_path", "");
                        if (!ci.id.empty()) acc.capes.push_back(std::move(ci));
                    }
                }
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
        json capes_arr = json::array();
        for (const auto& c : acc.capes) {
            capes_arr.push_back({
                {"id", c.id},
                {"alias", c.alias},
                {"url", c.url},
                {"state", c.state},
                {"cached_path", c.cached_path}
            });
        }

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
            {"active_cape_id", acc.active_cape_id},
            {"skin_slim", acc.skin_slim},
            {"cached_skin_path", acc.cached_skin_path},
            {"cached_cape_path", acc.cached_cape_path},
            {"capes", capes_arr}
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
