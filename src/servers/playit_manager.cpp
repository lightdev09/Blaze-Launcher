#include "servers/playit_manager.h"
#include "core/http_client.h"
#include "core/paths.h"

#include <nlohmann/json.hpp>

#include <algorithm>
#include <cctype>
#include <chrono>
#include <fstream>
#include <iomanip>
#include <random>
#include <sstream>
#include <thread>

namespace blaze::servers {

namespace {

using json = nlohmann::json;

constexpr const char* kPlayitApiBase = "https://api.playit.gg";
constexpr const char* kFallbackPlayitdUrl =
    "https://github.com/playit-cloud/playit-agent/releases/download/v2.1.0/playitd-windows-x86_64-signed.exe";

std::string Lower(std::string s) {
    for (char& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

std::string Trim(const std::string& s) {
    size_t b = 0;
    while (b < s.size() && std::isspace(static_cast<unsigned char>(s[b]))) ++b;
    size_t e = s.size();
    while (e > b && std::isspace(static_cast<unsigned char>(s[e - 1]))) --e;
    return s.substr(b, e - b);
}

std::string JStr(const json& obj, const char* key) {
    if (!obj.is_object()) return {};
    auto it = obj.find(key);
    if (it != obj.end() && it->is_string()) return it->get<std::string>();
    return {};
}

std::map<std::string, std::string> AgentHeaders(const std::string& secret_key) {
    return {
        {"Accept", "application/json"},
        {"Authorization", "agent-key " + secret_key}
    };
}

std::string ExtractConnectAddress(const json& tunnel_obj) {
    // 1. Prefer direct display_address from AgentRunDataV1 if non-empty
    std::string disp = Trim(JStr(tunnel_obj, "display_address"));
    if (!disp.empty()) return disp;

    // 2. Otherwise inspect connect_addresses array from AccountTunnelV1
    if (tunnel_obj.contains("connect_addresses") && tunnel_obj["connect_addresses"].is_array()) {
        std::string best_domain;
        std::string best_auto;
        std::string best_addr;
        std::string best_ip;
        for (const auto& entry : tunnel_obj["connect_addresses"]) {
            if (!entry.is_object()) continue;
            std::string type = Lower(JStr(entry, "type"));
            const json* val = entry.contains("value") && entry["value"].is_object() ? &entry["value"] : &entry;
            std::string addr = Trim(JStr(*val, "address"));
            if (addr.empty()) addr = Trim(JStr(*val, "domain"));
            if (addr.empty()) continue;

            if (type == "domain") {
                if (best_domain.empty()) best_domain = addr;
            } else if (type == "auto") {
                if (best_auto.empty()) best_auto = addr;
            } else if (type == "addr4" || type == "addr6") {
                if (best_addr.empty()) best_addr = addr;
            } else if (type == "ip4" || type == "ip6") {
                int port = val->contains("default_port") && (*val)["default_port"].is_number_integer()
                               ? (*val)["default_port"].get<int>()
                               : 0;
                std::string formatted = (port > 0 && port != 25565) ? (addr + ":" + std::to_string(port)) : addr;
                if (best_ip.empty()) best_ip = formatted;
            }
        }
        if (!best_domain.empty()) return best_domain;
        if (!best_auto.empty()) return best_auto;
        if (!best_addr.empty()) return best_addr;
        if (!best_ip.empty()) return best_ip;
    }

    return {};
}

void ParseConfigFields(const json& cfg_obj, std::string& out_ip, int& out_port) {
    if (!cfg_obj.is_object() || !cfg_obj.contains("fields") || !cfg_obj["fields"].is_array()) return;
    for (const auto& f : cfg_obj["fields"]) {
        if (!f.is_object()) continue;
        std::string name = Lower(JStr(f, "name"));
        std::string val = Trim(JStr(f, "value"));
        if (name == "local_ip" && !val.empty()) {
            out_ip = val;
        } else if (name == "local_port" && !val.empty()) {
            try {
                out_port = std::stoi(val);
            } catch (...) {}
        }
    }
}

bool UpdateTunnelLocalTarget(const std::string& secret_key,
                             const std::string& tunnel_id,
                             int local_port,
                             std::string& out_error) {
    json req = {
        {"tunnel_id", tunnel_id},
        {"new_config", {
            {"fields", json::array({
                {{"name", "local_ip"}, {"value", "127.0.0.1"}},
                {{"name", "local_port"}, {"value", std::to_string(local_port)}}
            })}
        }}
    };

    auto resp = http::Client::PostJson(std::string(kPlayitApiBase) + "/v1/tunnels/config",
                                       req.dump(),
                                       AgentHeaders(secret_key));
    if (!resp.Ok()) {
        out_error = !resp.error.empty()
                        ? resp.error
                        : ("Failed to update tunnel port (HTTP " + std::to_string(resp.status_code) + ").");
        return false;
    }
    try {
        auto j = json::parse(resp.body);
        std::string st = Lower(JStr(j, "status"));
        if (st == "success") return true;
        out_error = "playit.gg rejected tunnel config update: " + resp.body;
        return false;
    } catch (const std::exception& e) {
        out_error = std::string("Invalid playit.gg config response: ") + e.what();
        return false;
    }
}

} // namespace

std::filesystem::path PlayitManager::PlayitDir() {
    auto d = paths::DataDir() / "tools" / "playit";
    std::error_code ec;
    std::filesystem::create_directories(d, ec);
    return d;
}

std::filesystem::path PlayitManager::DaemonExePath() {
    return PlayitDir() / "playitd.exe";
}

std::filesystem::path PlayitManager::SecretTomlPath() {
    return PlayitDir() / "playit.toml";
}

std::filesystem::path PlayitManager::ConfigJsonPath() {
    return PlayitDir() / "playit-config.json";
}

std::filesystem::path PlayitManager::PidFilePath() {
    return PlayitDir() / ".blaze-playit.pid";
}

bool PlayitManager::LoadStoredAccount(PlayitStoredAccount& out_account) {
    out_account = {};
    std::ifstream ifs(ConfigJsonPath(), std::ios::binary);
    if (!ifs) return false;
    try {
        auto j = json::parse(ifs);
        out_account.secret_key = Trim(JStr(j, "secret_key"));
        out_account.agent_id = Trim(JStr(j, "agent_id"));
        out_account.is_guest = j.value("is_guest", false);
        return !out_account.secret_key.empty();
    } catch (...) {
        return false;
    }
}

bool PlayitManager::SaveStoredAccount(const PlayitStoredAccount& account, std::string& out_error) {
    auto dir = PlayitDir();
    std::error_code ec;
    std::filesystem::create_directories(dir, ec);

    json j = {
        {"secret_key", account.secret_key},
        {"agent_id", account.agent_id},
        {"is_guest", account.is_guest}
    };
    {
        std::ofstream ofs(ConfigJsonPath(), std::ios::binary | std::ios::trunc);
        if (!ofs) {
            out_error = "Failed to write playit-config.json";
            return false;
        }
        ofs << j.dump(2) << "\n";
    }
    // Also write playit.toml so playitd.exe reads the secret from disk (never exposed in command line)
    {
        std::ofstream tofs(SecretTomlPath(), std::ios::binary | std::ios::trunc);
        if (!tofs) {
            out_error = "Failed to write playit.toml";
            return false;
        }
        tofs << "secret_key = \"" << account.secret_key << "\"\n";
    }
    return true;
}

void PlayitManager::ClearStoredAccount() {
    std::error_code ec;
    std::filesystem::remove(ConfigJsonPath(), ec);
    std::filesystem::remove(SecretTomlPath(), ec);
}

bool PlayitManager::HasStoredSecret() {
    PlayitStoredAccount acc;
    return LoadStoredAccount(acc) && !acc.secret_key.empty();
}

std::string PlayitManager::GenerateClaimCode() {
    std::random_device rd;
    std::mt19937_64 gen(rd());
    std::uniform_int_distribution<uint64_t> dist;
    uint64_t val = dist(gen);
    std::ostringstream oss;
    oss << std::hex << std::setfill('0') << std::setw(16) << val;
    return oss.str();
}

std::string PlayitManager::BuildClaimUrl(const std::string& claim_code) {
    return "https://playit.gg/claim/" + claim_code;
}

bool PlayitManager::EnsureDaemonBinary(PlayitStatusCallback on_status,
                                       const std::atomic<bool>& cancel_flag,
                                       std::filesystem::path& out_exe_path,
                                       std::string& out_error) {
    auto exe_path = DaemonExePath();
    std::error_code ec;
    if (std::filesystem::exists(exe_path, ec) && std::filesystem::file_size(exe_path, ec) > 256 * 1024) {
        out_exe_path = exe_path;
        return true;
    }

    if (on_status) on_status("Fetching latest playit.gg agent release...");
    std::string download_url = kFallbackPlayitdUrl;
    auto rel_resp = http::Client::Get(
        "https://api.github.com/repos/playit-cloud/playit-agent/releases/latest",
        {{"Accept", "application/vnd.github+json"}});
    if (rel_resp.Ok()) {
        try {
            auto rj = json::parse(rel_resp.body);
            if (rj.contains("assets") && rj["assets"].is_array()) {
                std::string unsigned_fallback;
                for (const auto& a : rj["assets"]) {
                    if (!a.is_object()) continue;
                    std::string name = Lower(JStr(a, "name"));
                    std::string url = JStr(a, "browser_download_url");
                    if (url.empty()) continue;
                    if (name == "playitd-windows-x86_64-signed.exe") {
                        download_url = url;
                        break;
                    }
                    if (name == "playitd-windows-x86_64.exe") {
                        unsigned_fallback = url;
                    }
                }
                if (download_url == kFallbackPlayitdUrl && !unsigned_fallback.empty()) {
                    download_url = unsigned_fallback;
                }
            }
        } catch (...) {}
    }

    if (cancel_flag.load()) {
        out_error = "Cancelled.";
        return false;
    }

    auto tmp_path = PlayitDir() / "playitd.exe.part";
    if (on_status) on_status("Downloading playit.gg tunnel daemon...");
    bool ok = http::Client::DownloadFile(
        download_url,
        tmp_path,
        out_error,
        [&](uint64_t dl, uint64_t total) {
            if (!on_status) return;
            if (total > 0) {
                int pct = static_cast<int>((dl * 100ULL) / total);
                on_status("Downloading playit.gg daemon (" + std::to_string(pct) + "%)...");
            }
        },
        &cancel_flag);
    if (!ok) {
        std::filesystem::remove(tmp_path, ec);
        return false;
    }

    std::filesystem::remove(exe_path, ec);
    std::filesystem::rename(tmp_path, exe_path, ec);
    if (ec) {
        out_error = "Failed to finalize playitd.exe: " + ec.message();
        std::filesystem::remove(tmp_path, ec);
        return false;
    }

    out_exe_path = exe_path;
    return true;
}

PlayitClaimState PlayitManager::PollClaimSetup(const std::string& claim_code, std::string& out_error) {
    out_error.clear();
    json req = {
        {"code", claim_code},
        {"agent_type", "self-managed"},
        {"version", "BlazeLauncher-0.2.0"}
    };
    auto resp = http::Client::PostJson(std::string(kPlayitApiBase) + "/claim/setup",
                                       req.dump(),
                                       {{"Accept", "application/json"}});
    if (!resp.Ok()) {
        out_error = !resp.error.empty()
                        ? resp.error
                        : ("playit.gg claim setup failed (HTTP " + std::to_string(resp.status_code) + ").");
        return PlayitClaimState::Error;
    }

    try {
        auto j = json::parse(resp.body);
        std::string status = Lower(JStr(j, "status"));
        if (status == "success") {
            std::string data = JStr(j, "data");
            if (data == "UserAccepted") return PlayitClaimState::UserAccepted;
            if (data == "WaitingForUser") return PlayitClaimState::WaitingForUser;
            if (data == "WaitingForUserVisit") return PlayitClaimState::WaitingForUserVisit;
            if (data == "UserRejected") return PlayitClaimState::UserRejected;
            return PlayitClaimState::WaitingForUserVisit;
        }
        if (status == "fail") {
            std::string reason = JStr(j, "data");
            if (reason == "CodeExpired" || reason == "InvalidCode") {
                return PlayitClaimState::ExpiredOrInvalid;
            }
            out_error = "playit.gg claim failed: " + reason;
            return PlayitClaimState::Error;
        }
        out_error = "Unexpected playit.gg claim response.";
        return PlayitClaimState::Error;
    } catch (const std::exception& e) {
        out_error = std::string("Invalid playit.gg claim JSON: ") + e.what();
        return PlayitClaimState::Error;
    }
}

bool PlayitManager::ExchangeClaimForSecret(const std::string& claim_code,
                                           std::string& out_secret_key,
                                           std::string& out_error) {
    out_secret_key.clear();
    out_error.clear();
    json req = {{"code", claim_code}};
    auto resp = http::Client::PostJson(std::string(kPlayitApiBase) + "/claim/exchange",
                                       req.dump(),
                                       {{"Accept", "application/json"}});
    if (!resp.Ok()) {
        out_error = !resp.error.empty()
                        ? resp.error
                        : ("playit.gg claim exchange failed (HTTP " + std::to_string(resp.status_code) + ").");
        return false;
    }
    try {
        auto j = json::parse(resp.body);
        if (Lower(JStr(j, "status")) == "success" && j.contains("data") && j["data"].is_object()) {
            out_secret_key = Trim(JStr(j["data"], "secret_key"));
            if (!out_secret_key.empty()) return true;
        }
        out_error = "playit.gg did not return an agent secret key yet.";
        return false;
    } catch (const std::exception& e) {
        out_error = std::string("Invalid playit.gg exchange JSON: ") + e.what();
        return false;
    }
}

bool PlayitManager::FetchRunData(const std::string& secret_key,
                                 PlayitRunData& out_data,
                                 bool& out_auth_invalid,
                                 std::string& out_error) {
    out_data = {};
    out_auth_invalid = false;
    out_error.clear();

    auto resp = http::Client::PostJson(std::string(kPlayitApiBase) + "/v1/agents/rundata",
                                       "{}",
                                       AgentHeaders(secret_key));
    if (resp.status_code == 401 || resp.status_code == 403) {
        out_auth_invalid = true;
        out_error = "Saved playit.gg agent key was revoked or expired. Please claim again.";
        return false;
    }
    if (!resp.Ok()) {
        out_error = !resp.error.empty()
                        ? resp.error
                        : ("Could not query playit.gg agent data (HTTP " + std::to_string(resp.status_code) + ").");
        return false;
    }

    try {
        auto j = json::parse(resp.body);
        std::string status = Lower(JStr(j, "status"));
        if (status != "success" || !j.contains("data") || !j["data"].is_object()) {
            if (status == "error" && resp.body.find("auth") != std::string::npos) {
                out_auth_invalid = true;
            }
            out_error = "playit.gg returned an error while loading agent data.";
            return false;
        }
        const auto& d = j["data"];
        out_data.agent_id = Trim(JStr(d, "agent_id"));
        if (d.contains("permissions") && d["permissions"].is_object()) {
            out_data.account_status = Lower(JStr(d["permissions"], "account_status"));
            out_data.is_guest = (out_data.account_status == "guest");
            out_data.email_verified = (out_data.account_status != "email-not-verified" &&
                                       out_data.account_status != "emailnotverified");
        }
        if (d.contains("tunnels") && d["tunnels"].is_array()) {
            for (const auto& t : d["tunnels"]) {
                if (!t.is_object()) continue;
                PlayitTunnelInfo ti;
                ti.id = Trim(JStr(t, "id"));
                ti.name = Trim(JStr(t, "name"));
                ti.tunnel_type = Lower(JStr(t, "tunnel_type"));
                ti.display_address = ExtractConnectAddress(t);
                ti.disabled_reason = Trim(JStr(t, "disabled_reason"));
                ti.enabled = ti.disabled_reason.empty();
                if (t.contains("agent_config")) {
                    ParseConfigFields(t["agent_config"], ti.local_ip, ti.local_port);
                }
                if (!ti.id.empty()) out_data.tunnels.push_back(std::move(ti));
            }
        }
        return true;
    } catch (const std::exception& e) {
        out_error = std::string("Invalid playit.gg rundata JSON: ") + e.what();
        return false;
    }
}

bool PlayitManager::FetchAccountTunnels(const std::string& secret_key,
                                        std::vector<PlayitTunnelInfo>& out_tunnels,
                                        std::string& out_error) {
    out_tunnels.clear();
    out_error.clear();

    auto resp = http::Client::PostJson(std::string(kPlayitApiBase) + "/v1/tunnels/list",
                                       "{}",
                                       AgentHeaders(secret_key));
    if (!resp.Ok()) {
        out_error = !resp.error.empty()
                        ? resp.error
                        : ("Could not list playit.gg tunnels (HTTP " + std::to_string(resp.status_code) + ").");
        return false;
    }
    try {
        auto j = json::parse(resp.body);
        if (Lower(JStr(j, "status")) != "success" || !j.contains("data") || !j["data"].is_object()) {
            out_error = "playit.gg returned an error while listing tunnels.";
            return false;
        }
        const auto& d = j["data"];
        if (d.contains("tunnels") && d["tunnels"].is_array()) {
            for (const auto& t : d["tunnels"]) {
                if (!t.is_object()) continue;
                PlayitTunnelInfo ti;
                ti.id = Trim(JStr(t, "id"));
                ti.name = Trim(JStr(t, "name"));
                ti.tunnel_type = Lower(JStr(t, "tunnel_type"));
                ti.display_address = ExtractConnectAddress(t);
                ti.enabled = t.value("user_enabled", true);
                if (t.contains("origin") && t["origin"].is_object()) {
                    const auto& orig = t["origin"];
                    if (orig.contains("data") && orig["data"].is_object() && orig["data"].contains("config")) {
                        ParseConfigFields(orig["data"]["config"], ti.local_ip, ti.local_port);
                    }
                }
                if (!ti.id.empty()) out_tunnels.push_back(std::move(ti));
            }
        }
        return true;
    } catch (const std::exception& e) {
        out_error = std::string("Invalid playit.gg tunnels JSON: ") + e.what();
        return false;
    }
}

bool PlayitManager::EnsureMinecraftJavaTunnel(const std::string& secret_key,
                                              const std::string& agent_id,
                                              const std::string& server_name,
                                              int local_port,
                                              const std::string& preferred_tunnel_id,
                                              const std::atomic<bool>& cancel_flag,
                                              PlayitStatusCallback on_status,
                                              PlayitTunnelInfo& out_tunnel,
                                              bool& out_limit_reached,
                                              std::vector<PlayitTunnelInfo>& out_existing_tunnels,
                                              std::string& out_error) {
    out_tunnel = {};
    out_limit_reached = false;
    out_existing_tunnels.clear();
    out_error.clear();

    auto find_tunnel_by_id = [](const std::vector<PlayitTunnelInfo>& list, const std::string& tid) -> const PlayitTunnelInfo* {
        if (tid.empty()) return nullptr;
        for (const auto& t : list) {
            if (t.tunnel_type == "minecraft-java" && t.id == tid) return &t;
        }
        return nullptr;
    };

    if (on_status) on_status("Checking playit.gg tunnels for this server...");

    std::vector<PlayitTunnelInfo> acct_tunnels;
    std::string list_err;
    FetchAccountTunnels(secret_key, acct_tunnels, list_err);

    PlayitRunData rdata;
    bool auth_bad = false;
    std::string run_err;
    FetchRunData(secret_key, rdata, auth_bad, run_err);

    // Prefer AgentRunDataV1 (which only returns tunnels bound to this agent), enriched with AccountTunnelsV1 addresses
    std::vector<PlayitTunnelInfo> merged = rdata.tunnels;
    for (auto& mt : merged) {
        if (mt.display_address.empty()) {
            for (const auto& at : acct_tunnels) {
                if (at.id == mt.id && !at.display_address.empty()) {
                    mt.display_address = at.display_address;
                    break;
                }
            }
        }
    }
    if (merged.empty()) merged = acct_tunnels;

    for (const auto& t : merged) {
        if (t.tunnel_type == "minecraft-java" && !t.id.empty() && !t.display_address.empty()) {
            out_existing_tunnels.push_back(t);
        }
    }

    bool created_new_tunnel = false;

    // Strict per-server match: only reuse the tunnel explicitly bound to this server
    if (const auto* existing = find_tunnel_by_id(merged, preferred_tunnel_id)) {
        out_tunnel = *existing;
        // Keep local_ip/local_port synced with this server's port automatically
        if (out_tunnel.local_port != local_port || (out_tunnel.local_ip != "127.0.0.1" && out_tunnel.local_ip != "localhost")) {
            if (on_status) on_status("Syncing playit.gg tunnel to port " + std::to_string(local_port) + "...");
            std::string cfg_err;
            if (UpdateTunnelLocalTarget(secret_key, out_tunnel.id, local_port, cfg_err)) {
                out_tunnel.local_ip = "127.0.0.1";
                out_tunnel.local_port = local_port;
            }
        }
        if (!out_tunnel.display_address.empty()) {
            return true;
        }
    } else {
        // No dedicated tunnel assigned to this server yet -> create a new Minecraft Java tunnel on this agent
        if (on_status) on_status("Creating dedicated playit.gg tunnel for " + server_name + "...");
        std::string tname = Trim(server_name).empty() ? "Minecraft Server" : Trim(server_name);
        if (tname.size() > 48) tname.resize(48);

        json create_req = {
            {"name", tname},
            {"protocol", {
                {"type", "tunnel-type"},
                {"details", "minecraft-java"}
            }},
            {"origin", {
                {"type", "agent"},
                {"data", {
                    {"agent_id", agent_id},
                    {"config", {
                        {"fields", json::array({
                            {{"name", "local_ip"}, {"value", "127.0.0.1"}},
                            {{"name", "local_port"}, {"value", std::to_string(local_port)}}
                        })}
                    }}
                }}
            }},
            {"endpoint", {
                {"type", "region"},
                {"details", {
                    {"region", "global"},
                    {"port", nullptr}
                }}
            }},
            {"enabled", true},
            {"firewall_id", nullptr}
        };

        bool created_ok = false;
        bool api_rejected = false;
        std::string last_create_err;
        std::string last_raw_body;
        for (int attempt = 0; attempt < 5; ++attempt) {
            if (cancel_flag.load()) {
                out_error = "Cancelled.";
                return false;
            }
            auto cresp = http::Client::PostJson(std::string(kPlayitApiBase) + "/v1/tunnels/create",
                                                create_req.dump(),
                                                AgentHeaders(secret_key));
            if (!cresp.Ok()) {
                last_raw_body = cresp.body;
                last_create_err = !cresp.error.empty()
                                      ? cresp.error
                                      : ("Could not create playit.gg tunnel (HTTP " + std::to_string(cresp.status_code) + ").");
                if (cresp.status_code == 400 || cresp.status_code == 402 || cresp.status_code == 403 || cresp.status_code == 429) {
                    api_rejected = true;
                    break;
                }
            } else {
                last_raw_body = cresp.body;
                try {
                    auto cj = json::parse(cresp.body);
                    std::string st = Lower(JStr(cj, "status"));
                    if (st == "success") {
                        if (cj.contains("data") && cj["data"].is_object()) {
                            out_tunnel.id = Trim(JStr(cj["data"], "id"));
                        }
                        created_ok = true;
                        created_new_tunnel = true;
                        break;
                    }
                    last_create_err = "playit.gg could not create tunnel: " + cresp.body;
                    // Retry while newly connected playitd finishes initial agent registration
                    if (cresp.body.find("AgentVersionUnknown") != std::string::npos ||
                        cresp.body.find("AgentNotFound") != std::string::npos) {
                        if (on_status) on_status("Waiting for playit.gg agent handshake...");
                        for (int w = 0; w < 20 && !cancel_flag.load(); ++w) {
                            std::this_thread::sleep_for(std::chrono::milliseconds(100));
                        }
                        continue;
                    }
                    api_rejected = true;
                    break;
                } catch (const std::exception& e) {
                    last_create_err = std::string("Invalid playit.gg create response: ") + e.what();
                    break;
                }
            }
            for (int w = 0; w < 15 && !cancel_flag.load(); ++w) {
                std::this_thread::sleep_for(std::chrono::milliseconds(100));
            }
        }
        if (!created_ok) {
            const std::string low_body = Lower(last_raw_body);
            const bool looks_like_limit =
                low_body.find("limit") != std::string::npos ||
                low_body.find("max") != std::string::npos ||
                low_body.find("quota") != std::string::npos ||
                low_body.find("upgrade") != std::string::npos ||
                low_body.find("subscription") != std::string::npos ||
                low_body.find("too_many") != std::string::npos ||
                low_body.find("toomany") != std::string::npos ||
                low_body.find("verified") != std::string::npos ||
                low_body.find("not_allowed") != std::string::npos ||
                (api_rejected && !out_existing_tunnels.empty());

            if (looks_like_limit && !out_existing_tunnels.empty()) {
                out_limit_reached = true;
                out_error = "Your playit.gg account reached its tunnel limit. Choose an existing tunnel below to reuse for this server, or delete an unused tunnel on playit.gg.";
            } else {
                out_error = last_create_err.empty()
                                ? "playit.gg could not create a new tunnel (check your free tunnel limit on playit.gg)."
                                : last_create_err;
            }
            return false;
        }
    }

    // Poll specifically for this server's tunnel ID until Playit finishes assigning its public address.
    // Note: playit.gg's /v1/tunnels/create can return success for an over-limit 5th tunnel as "pending"
    // and then drop or refuse to allocate it a few seconds later (tunnel_count=4, pending_tunnel_count=1 -> 0).
    const std::string target_tunnel_id = out_tunnel.id;
    if (on_status) on_status("Waiting for playit.gg to assign public address...");
    for (int attempt = 0; attempt < 10; ++attempt) {
        if (cancel_flag.load()) {
            out_error = "Cancelled.";
            return false;
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(1000));

        std::vector<PlayitTunnelInfo> polled;
        std::string perr;
        const bool list_ok = FetchAccountTunnels(secret_key, polled, perr);
        if (list_ok) {
            if (const auto* found = find_tunnel_by_id(polled, target_tunnel_id); found && !found->display_address.empty()) {
                out_tunnel = *found;
                return true;
            }
        }
        PlayitRunData prd;
        bool ab = false;
        if (FetchRunData(secret_key, prd, ab, perr)) {
            if (const auto* found = find_tunnel_by_id(prd.tunnels, target_tunnel_id); found && !found->display_address.empty()) {
                out_tunnel = *found;
                return true;
            }
        }

        // If Playit already dropped the newly created pending tunnel (over free limit), stop polling early
        if (created_new_tunnel && attempt >= 3 && list_ok && !out_existing_tunnels.empty()) {
            bool still_present = false;
            for (const auto& t : polled) {
                if (t.id == target_tunnel_id) {
                    still_present = true;
                    break;
                }
            }
            if (!still_present) {
                out_limit_reached = true;
                out_error = "Your playit.gg account reached its tunnel limit. Choose an existing tunnel below to reuse for this server, or delete an unused tunnel on playit.gg.";
                return false;
            }
        }
    }

    if (created_new_tunnel && !out_existing_tunnels.empty()) {
        // Best-effort cleanup of any unallocated over-limit pending tunnel
        if (!target_tunnel_id.empty()) {
            json del_req = {{"tunnel_id", target_tunnel_id}};
            http::Client::PostJson(std::string(kPlayitApiBase) + "/v1/tunnels/delete",
                                   del_req.dump(),
                                   AgentHeaders(secret_key));
        }
        out_limit_reached = true;
        out_error = "Your playit.gg account reached its tunnel limit. Choose an existing tunnel below to reuse for this server, or delete an unused tunnel on playit.gg.";
        return false;
    }

    out_error = "playit.gg created the tunnel, but its public address is still provisioning. Try again in a moment.";
    return false;
}

bool PlayitManager::EnsureVoiceUdpTunnel(const std::string& secret_key,
                                         const std::string& agent_id,
                                         const std::string& server_name,
                                         int local_udp_port,
                                         const std::string& preferred_tunnel_id,
                                         const std::atomic<bool>& cancel_flag,
                                         PlayitStatusCallback on_status,
                                         PlayitTunnelInfo& out_tunnel,
                                         std::string& out_error) {
    out_tunnel = {};
    out_error.clear();

    auto find_by_id = [](const std::vector<PlayitTunnelInfo>& list, const std::string& tid) -> const PlayitTunnelInfo* {
        if (tid.empty()) return nullptr;
        for (const auto& t : list) {
            if (t.id == tid) return &t;
        }
        return nullptr;
    };

    if (on_status) on_status("Checking playit.gg voice UDP tunnel...");
    std::vector<PlayitTunnelInfo> acct_tunnels;
    std::string list_err;
    FetchAccountTunnels(secret_key, acct_tunnels, list_err);

    PlayitRunData rdata;
    bool auth_bad = false;
    std::string run_err;
    FetchRunData(secret_key, rdata, auth_bad, run_err);

    std::vector<PlayitTunnelInfo> merged = rdata.tunnels;
    for (auto& mt : merged) {
        if (mt.display_address.empty()) {
            for (const auto& at : acct_tunnels) {
                if (at.id == mt.id && !at.display_address.empty()) {
                    mt.display_address = at.display_address;
                    break;
                }
            }
        }
    }
    if (merged.empty()) merged = acct_tunnels;

    if (const auto* existing = find_by_id(merged, preferred_tunnel_id)) {
        out_tunnel = *existing;
        if (out_tunnel.local_port != local_udp_port || (out_tunnel.local_ip != "127.0.0.1" && out_tunnel.local_ip != "localhost")) {
            std::string cfg_err;
            if (UpdateTunnelLocalTarget(secret_key, out_tunnel.id, local_udp_port, cfg_err)) {
                out_tunnel.local_ip = "127.0.0.1";
                out_tunnel.local_port = local_udp_port;
            }
        }
        if (!out_tunnel.display_address.empty()) return true;
    } else {
        if (on_status) on_status("Creating playit.gg UDP tunnel for voice chat (port " + std::to_string(local_udp_port) + ")...");
        std::string tname = (Trim(server_name).empty() ? "Minecraft" : Trim(server_name)) + " Voice";
        if (tname.size() > 48) tname.resize(48);

        json create_req = {
            {"name", tname},
            {"protocol", {
                {"type", "port-type"},
                {"details", "udp"}
            }},
            {"origin", {
                {"type", "agent"},
                {"data", {
                    {"agent_id", agent_id},
                    {"config", {
                        {"fields", json::array({
                            {{"name", "local_ip"}, {"value", "127.0.0.1"}},
                            {{"name", "local_port"}, {"value", std::to_string(local_udp_port)}}
                        })}
                    }}
                }}
            }},
            {"endpoint", {
                {"type", "region"},
                {"details", {
                    {"region", "global"},
                    {"port", nullptr}
                }}
            }},
            {"enabled", true},
            {"firewall_id", nullptr}
        };

        auto cresp = http::Client::PostJson(std::string(kPlayitApiBase) + "/v1/tunnels/create",
                                            create_req.dump(),
                                            AgentHeaders(secret_key));
        if (!cresp.Ok()) {
            out_error = !cresp.error.empty()
                            ? cresp.error
                            : ("Could not create voice UDP tunnel (HTTP " + std::to_string(cresp.status_code) + ").");
            return false;
        }
        try {
            auto cj = json::parse(cresp.body);
            if (Lower(JStr(cj, "status")) != "success") {
                out_error = "playit.gg could not create voice UDP tunnel (check your free 4-tunnel limit on playit.gg).";
                return false;
            }
            if (cj.contains("data") && cj["data"].is_object()) {
                out_tunnel.id = Trim(JStr(cj["data"], "id"));
            }
        } catch (const std::exception& e) {
            out_error = std::string("Invalid playit.gg voice tunnel response: ") + e.what();
            return false;
        }
    }

    const std::string target_id = out_tunnel.id;
    for (int attempt = 0; attempt < 10; ++attempt) {
        if (cancel_flag.load()) {
            out_error = "Cancelled.";
            return false;
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(1000));
        std::vector<PlayitTunnelInfo> polled;
        std::string perr;
        const bool list_ok = FetchAccountTunnels(secret_key, polled, perr);
        if (list_ok) {
            if (const auto* found = find_by_id(polled, target_id); found && !found->display_address.empty()) {
                out_tunnel = *found;
                return true;
            }
            if (attempt >= 3) {
                bool still_present = false;
                for (const auto& t : polled) {
                    if (t.id == target_id) { still_present = true; break; }
                }
                if (!still_present) {
                    out_error = "playit.gg could not allocate the voice UDP tunnel (likely free 4-tunnel limit reached).";
                    return false;
                }
            }
        }
    }

    if (!target_id.empty()) {
        json del_req = {{"tunnel_id", target_id}};
        http::Client::PostJson(std::string(kPlayitApiBase) + "/v1/tunnels/delete",
                               del_req.dump(),
                               AgentHeaders(secret_key));
    }
    out_error = "playit.gg voice UDP tunnel did not receive an address (check your free 4-tunnel limit on playit.gg).";
    return false;
}

} // namespace blaze::servers
