#include "instances/github_sync_manager.h"
#include "core/crypto.h"
#include "core/http_client.h"
#include "core/paths.h"
#include "mods/mod_platform.h"
#include "servers/server_manager.h"

#include <nlohmann/json.hpp>

#include <algorithm>
#include <cctype>
#include <chrono>
#include <fstream>
#include <map>
#include <set>
#include <unordered_map>
#include <unordered_set>

namespace blaze::instances {

namespace {

using json = nlohmann::json;

std::string Lower(std::string s) {
    for (char& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

std::string Trim(std::string s) {
    while (!s.empty() && std::isspace(static_cast<unsigned char>(s.front()))) s.erase(s.begin());
    while (!s.empty() && std::isspace(static_cast<unsigned char>(s.back()))) s.pop_back();
    return s;
}

std::string StripDisabledLower(std::string s) {
    s = Lower(std::move(s));
    if (s.size() > 9 && s.compare(s.size() - 9, 9, ".disabled") == 0) {
        s.resize(s.size() - 9);
    }
    return s;
}

std::string Base64Encode(const std::string& in) {
    static const char kTbl[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    std::string out;
    out.reserve(((in.size() + 2) / 3) * 4);
    size_t i = 0;
    while (i < in.size()) {
        uint32_t a = static_cast<unsigned char>(in[i++]);
        uint32_t b = (i < in.size()) ? static_cast<unsigned char>(in[i++]) : 0;
        uint32_t c = (i < in.size()) ? static_cast<unsigned char>(in[i++]) : 0;
        uint32_t triple = (a << 16) | (b << 8) | c;
        out.push_back(kTbl[(triple >> 18) & 0x3F]);
        out.push_back(kTbl[(triple >> 12) & 0x3F]);
        out.push_back(kTbl[(triple >> 6) & 0x3F]);
        out.push_back(kTbl[triple & 0x3F]);
    }
    const size_t mod = in.size() % 3;
    if (mod == 1) {
        out[out.size() - 1] = '=';
        out[out.size() - 2] = '=';
    } else if (mod == 2) {
        out[out.size() - 1] = '=';
    }
    return out;
}

std::map<std::string, std::string> GitHubHeaders(const std::string& token, const std::string& accept = "application/vnd.github+json") {
    std::map<std::string, std::string> h = {
        {"Accept", accept},
        {"User-Agent", "BlazeLauncher/0.2.0"},
        {"X-GitHub-Api-Version", "2022-11-28"}
    };
    if (!token.empty()) {
        h["Authorization"] = "Bearer " + token;
    }
    return h;
}

std::string ReadFileBytes(const std::filesystem::path& p) {
    std::ifstream ifs(p, std::ios::binary);
    if (!ifs) return {};
    return std::string((std::istreambuf_iterator<char>(ifs)), std::istreambuf_iterator<char>());
}

std::filesystem::path InstanceRootFromGameDir(const std::filesystem::path& game_dir) {
    std::string leaf = Lower(game_dir.filename().string());
    if (leaf == ".minecraft" || leaf == "minecraft") {
        auto parent = game_dir.parent_path();
        if (!parent.empty()) return parent;
    }
    return game_dir;
}

std::string NormalizeRelPath(std::string p) {
    for (char& c : p) {
        if (c == '\\') c = '/';
    }
    while (!p.empty() && p.front() == '/') p.erase(p.begin());
    return p;
}

bool IsSafeRelPath(const std::string& rel) {
    if (rel.empty()) return false;
    if (rel.front() == '/' || rel.front() == '\\') return false;
    if (rel.find("..") != std::string::npos) return false;
    if (rel.find(':') != std::string::npos) return false;
    return true;
}

// Known client-only visual/HUD/performance config prefixes that must NEVER leak or overwrite a friend's settings
bool MatchesClientConfigKeyword(const std::string& low_path, const std::unordered_set<std::string>& excluded_mod_ids) {
    static const std::vector<std::string> kClientConfigTokens = {
        "iris", "sodium", "reeses_sodium", "reeses-sodium", "indium", "oculus", "rubidium", "embeddium",
        "xaero", "voxelmap", "journeymap", "entityculling", "entity_culling", "immediatelyfast",
        "modmenu", "dynamic_fps", "dynamicfps", "zoomify", "ok_zoomer", "lambdynlights",
        "sound_physics", "soundphysics", "presencefootsteps", "ambientsounds", "visuality",
        "citresewn", "continuity", "entity_model_features", "entity_texture_features",
        "emf", "etf", "capes", "essential", "replaymod", "litematica", "minihud", "tweakeroo",
        "malilib", "appleskin", "jade", "wthit", "emi", "roughlyenoughitems", "rei",
        "jei-client", "distanthorizons", "bobby", "shader", "blur", "fpsreducer", "betterf3",
        "chat_heads", "chatheads", "shulkerboxtooltip", "legendarytooltips", "prism",
        "eatinganimation", "firstperson", "notenoughanimations", "skinlayers", "3dskinlayers",
        "particlerain", "falling_leaves", "fallingleaves", "waveycapes", "camerautils",
        "freecam", "fullbright", "gammautils", "mouse_tweaks", "mousetweaks", "controlling",
        "searchables", "screenshot", "fabrishot", "borderlessmining", "cubes-without-borders",
        "language-reload", "languagereload", "yacl", "cloth-config", "cloth_config"
    };

    // Extract filename stem & first subfolder under config/
    std::string fname = low_path;
    auto slash = low_path.rfind('/');
    if (slash != std::string::npos) fname = low_path.substr(slash + 1);

    if (fname.find("-client.") != std::string::npos ||
        fname.find("_client.") != std::string::npos ||
        fname == "client.toml" || fname == "client.json" || fname == "client.json5" ||
        low_path.find("/client/") != std::string::npos) {
        return true;
    }

    for (const auto& tok : kClientConfigTokens) {
        if (fname.find(tok) != std::string::npos || low_path.find("config/" + tok) == 0) {
            return true;
        }
    }

    for (const auto& mid : excluded_mod_ids) {
        if (mid.size() >= 3 && (fname.find(mid) != std::string::npos || low_path.find("config/" + mid + "/") == 0)) {
            return true;
        }
    }
    return false;
}

// Configs that only affect world creation, biome generation, structures, or boss spawning (world-only, skip for players by default)
bool MatchesWorldOnlyConfigKeyword(const std::string& low_path) {
    static const std::vector<std::string> kWorldOnlyTokens = {
        "worldgen", "world_gen", "world-gen", "biome", "biomes", "terrablender", "terralith",
        "tectonic", "biomesoplenty", "biomes_o_plenty", "byg", "oh_the_biomes", "incendium",
        "nullscape", "structory", "yungs", "dungeon", "dungeons", "structure", "structures",
        "cataclysm", "boss", "bosses", "mowzie", "l_ender", "ender_cataclysm", "twilightforest",
        "aether-server", "chunky", "spark", "lithium", "ferritecore", "c2me", "noisium",
        "pregen", "chunkpregen", "oregen", "ore_gen", "-world.", "_world.", "-worldgen.",
        "-server.", "_server."
    };
    std::string fname = low_path;
    auto slash = low_path.rfind('/');
    if (slash != std::string::npos) fname = low_path.substr(slash + 1);

    for (const auto& tok : kWorldOnlyTokens) {
        if (fname.find(tok) != std::string::npos || low_path.find("/" + tok) != std::string::npos) {
            return true;
        }
    }
    return false;
}

bool FetchRawFromGitHub(const std::string& owner,
                        const std::string& repo,
                        const std::string& branch,
                        const std::string& path,
                        const std::string& token,
                        std::string& out_body,
                        int& out_status,
                        std::string& out_error) {
    out_body.clear();
    out_status = 0;

    // Encode each path segment cleanly
    std::string enc_path;
    size_t pos = 0;
    while (pos < path.size()) {
        auto next = path.find('/', pos);
        std::string seg = (next == std::string::npos) ? path.substr(pos) : path.substr(pos, next - pos);
        if (!enc_path.empty()) enc_path.push_back('/');
        enc_path += http::Client::UrlEncode(seg);
        if (next == std::string::npos) break;
        pos = next + 1;
    }

    if (!token.empty()) {
        std::string api_url = "https://api.github.com/repos/" + http::Client::UrlEncode(owner) + "/" +
                              http::Client::UrlEncode(repo) + "/contents/" + enc_path +
                              "?ref=" + http::Client::UrlEncode(branch);
        auto resp = http::Client::Get(api_url, GitHubHeaders(token, "application/vnd.github.raw+json"));
        out_status = resp.status_code;
        if (resp.Ok()) {
            out_body = std::move(resp.body);
            return true;
        }
        out_error = resp.error.empty() ? ("GitHub HTTP " + std::to_string(resp.status_code)) : resp.error;
        if (resp.status_code == 404) return false;
    }

    // Public fast CDN path (zero API rate limit!)
    std::string raw_url = "https://raw.githubusercontent.com/" + http::Client::UrlEncode(owner) + "/" +
                          http::Client::UrlEncode(repo) + "/" + http::Client::UrlEncode(branch) + "/" + enc_path;
    auto resp = http::Client::Get(raw_url, {{"User-Agent", "BlazeLauncher/0.2.0"}, {"Cache-Control", "no-cache"}});
    out_status = resp.status_code;
    if (resp.Ok()) {
        out_body = std::move(resp.body);
        return true;
    }
    out_error = resp.error.empty() ? ("GitHub HTTP " + std::to_string(resp.status_code)) : resp.error;
    return false;
}

std::string ParseGitHubErrorMessage(const http::Response& resp) {
    if (!resp.error.empty()) return resp.error;
    try {
        auto j = json::parse(resp.body);
        if (j.is_object() && j.contains("message") && j["message"].is_string()) {
            std::string m = j["message"].get<std::string>();
            if (j.contains("errors") && j["errors"].is_array() && !j["errors"].empty() && j["errors"][0].is_object()) {
                std::string em = j["errors"][0].value("message", "");
                if (!em.empty()) m += " (" + em + ")";
            }
            return m;
        }
    } catch (...) {
    }
    return "GitHub HTTP " + std::to_string(resp.status_code);
}

struct SavedSyncRules {
    std::unordered_map<std::string, bool> mod_overrides;
    std::unordered_map<std::string, bool> config_overrides;
};

SavedSyncRules LoadSyncRules(const std::filesystem::path& instance_game_dir) {
    SavedSyncRules r;
    auto path = InstanceRootFromGameDir(instance_game_dir) / "blaze-sync-rules.json";
    std::ifstream ifs(path, std::ios::binary);
    if (!ifs) return r;
    try {
        auto j = json::parse(ifs);
        if (j.contains("mods") && j["mods"].is_object()) {
            for (auto& [k, v] : j["mods"].items()) {
                if (v.is_boolean()) r.mod_overrides[Lower(k)] = v.get<bool>();
            }
        }
        if (j.contains("configs") && j["configs"].is_object()) {
            for (auto& [k, v] : j["configs"].items()) {
                if (v.is_boolean()) r.config_overrides[Lower(k)] = v.get<bool>();
            }
        }
    } catch (...) {
    }
    return r;
}

void SaveSyncRules(const std::filesystem::path& instance_game_dir,
                   const std::vector<SyncModCandidate>& selected_mods,
                   const std::vector<std::string>& selected_config_paths) {
    auto path = InstanceRootFromGameDir(instance_game_dir) / "blaze-sync-rules.json";
    json mods_obj = json::object();
    for (const auto& m : selected_mods) {
        if (!m.file_name.empty()) mods_obj[Lower(m.file_name)] = true;
    }
    json cfg_obj = json::object();
    for (const auto& cp : selected_config_paths) {
        if (!cp.empty()) cfg_obj[Lower(NormalizeRelPath(cp))] = true;
    }
    json root = {{"schema", 1}, {"mods", mods_obj}, {"configs", cfg_obj}};
    std::ofstream ofs(path, std::ios::binary | std::ios::trunc);
    if (ofs) ofs << root.dump(2);
}

struct SyncStateData {
    std::string last_manifest_hash;
    std::string last_commit_sha;
    std::string last_local_fingerprint;
    std::vector<std::string> managed_mod_files;
    std::vector<std::string> known_share_mods;
    std::vector<std::string> known_share_rpacks;
    std::vector<std::string> known_share_shaders;
};

std::string CombineManifestHashes(const std::string& sync_body, const std::string& full_body) {
    const std::string sh = sync_body.empty() ? std::string{} : Lower(crypto::Sha1Hex(sync_body));
    const std::string fh = full_body.empty() ? std::string{} : Lower(crypto::Sha1Hex(full_body));
    if (fh.empty()) return sh;
    if (sh.empty()) return fh;
    return Lower(crypto::Sha1Hex(sh + "|" + fh));
}

bool IsSafeConfigDestPath(const std::string& low_dst) {
    if (!IsSafeRelPath(low_dst)) return false;
    static const char* kBlockedExact[] = {
        "options.txt", "optionsof.txt", "optionsshaders.txt", "servers.dat", "servers.dat_old",
        "usercache.json", "realms_persistence.json", "hotbar.nbt", "command_history.txt"
    };
    for (const char* ex : kBlockedExact) {
        if (low_dst == ex) return false;
    }
    return low_dst.rfind("config/", 0) == 0 ||
           low_dst.rfind("defaultconfigs/", 0) == 0 ||
           low_dst.rfind("kubejs/", 0) == 0 ||
           low_dst.rfind("scripts/", 0) == 0 ||
           (low_dst.rfind("shaderpacks/", 0) == 0 && low_dst.size() > 4 &&
            low_dst.compare(low_dst.size() - 4, 4, ".txt") == 0);
}

SyncStateData LoadSyncState(const std::filesystem::path& instance_game_dir) {
    SyncStateData st;
    auto path = InstanceRootFromGameDir(instance_game_dir) / "blaze-sync-state.json";
    std::ifstream ifs(path, std::ios::binary);
    if (!ifs) return st;
    try {
        auto j = json::parse(ifs);
        st.last_manifest_hash = j.value("last_manifest_hash", "");
        st.last_commit_sha = j.value("last_commit_sha", "");
        st.last_local_fingerprint = j.value("last_local_fingerprint", "");
        auto read_str_arr = [&](const char* key, std::vector<std::string>& dst) {
            if (j.contains(key) && j[key].is_array()) {
                for (const auto& f : j[key]) {
                    if (f.is_string()) dst.push_back(f.get<std::string>());
                }
            }
        };
        read_str_arr("managed_mod_files", st.managed_mod_files);
        read_str_arr("known_share_mods", st.known_share_mods);
        read_str_arr("known_share_rpacks", st.known_share_rpacks);
        read_str_arr("known_share_shaders", st.known_share_shaders);
    } catch (...) {
    }
    return st;
}

void SaveSyncState(const std::filesystem::path& instance_game_dir, const SyncStateData& st) {
    auto path = InstanceRootFromGameDir(instance_game_dir) / "blaze-sync-state.json";
    json root = {
        {"schema", 2},
        {"last_manifest_hash", st.last_manifest_hash},
        {"last_commit_sha", st.last_commit_sha},
        {"last_local_fingerprint", st.last_local_fingerprint},
        {"managed_mod_files", st.managed_mod_files},
        {"known_share_mods", st.known_share_mods},
        {"known_share_rpacks", st.known_share_rpacks},
        {"known_share_shaders", st.known_share_shaders}
    };
    std::ofstream ofs(path, std::ios::binary | std::ios::trunc);
    if (ofs) ofs << root.dump(2);
}

} // namespace

std::filesystem::path GitHubSyncManager::AuthFilePath() {
    return paths::DataDir() / "github_auth.json";
}

GitHubAccount GitHubSyncManager::LoadAccount() {
    GitHubAccount acc;
    std::ifstream ifs(AuthFilePath(), std::ios::binary);
    if (!ifs) return acc;
    try {
        auto j = json::parse(ifs);
        std::string enc = j.value("access_token_dpapi", "");
        if (!enc.empty()) {
            acc.access_token = crypto::UnprotectSecret(enc);
        } else {
            acc.access_token = j.value("access_token", "");
        }
        acc.username = j.value("username", "");
        acc.avatar_url = j.value("avatar_url", "");
    } catch (...) {
    }
    return acc;
}

bool GitHubSyncManager::SaveAccount(const GitHubAccount& acc) {
    json j = {
        {"access_token_dpapi", acc.access_token.empty() ? "" : crypto::ProtectSecret(acc.access_token)},
        {"username", acc.username},
        {"avatar_url", acc.avatar_url}
    };
    std::ofstream ofs(AuthFilePath(), std::ios::binary | std::ios::trunc);
    if (!ofs) return false;
    ofs << j.dump(2);
    return true;
}

void GitHubSyncManager::ClearAccount() {
    std::error_code ec;
    std::filesystem::remove(AuthFilePath(), ec);
}

bool GitHubSyncManager::RequestDeviceCode(const std::string& client_id,
                                          GitHubDeviceCode& out_code,
                                          std::string& out_error) {
    if (client_id.empty()) {
        out_error = "GitHub OAuth Client ID is not configured.";
        return false;
    }
    auto resp = http::Client::PostForm(
        "https://github.com/login/device/code",
        {{"client_id", client_id}, {"scope", "repo"}},
        {{"Accept", "application/json"}, {"User-Agent", "BlazeLauncher/0.2.0"}});
    if (!resp.Ok()) {
        out_error = ParseGitHubErrorMessage(resp);
        return false;
    }
    try {
        auto j = json::parse(resp.body);
        if (j.contains("error")) {
            out_error = j.value("error_description", j.value("error", "GitHub device code failed."));
            return false;
        }
        out_code.device_code = j.value("device_code", "");
        out_code.user_code = j.value("user_code", "");
        out_code.verification_uri = j.value("verification_uri", "https://github.com/login/device");
        out_code.expires_in = j.value("expires_in", 900);
        out_code.interval = std::max(5, j.value("interval", 5));
        if (out_code.device_code.empty() || out_code.user_code.empty()) {
            out_error = "Invalid response from GitHub Device Flow.";
            return false;
        }
        return true;
    } catch (const std::exception& e) {
        out_error = std::string("Failed to parse GitHub device code response: ") + e.what();
        return false;
    }
}

bool GitHubSyncManager::PollDeviceToken(const std::string& client_id,
                                        const std::string& device_code,
                                        std::string& out_access_token,
                                        bool& out_pending,
                                        bool& out_slow_down,
                                        std::string& out_error) {
    out_access_token.clear();
    out_pending = false;
    out_slow_down = false;

    auto resp = http::Client::PostForm(
        "https://github.com/login/oauth/access_token",
        {
            {"client_id", client_id},
            {"device_code", device_code},
            {"grant_type", "urn:ietf:params:oauth:grant-type:device_code"}
        },
        {{"Accept", "application/json"}, {"User-Agent", "BlazeLauncher/0.2.0"}});
    if (!resp.Ok()) {
        out_error = ParseGitHubErrorMessage(resp);
        return false;
    }
    try {
        auto j = json::parse(resp.body);
        if (j.contains("access_token") && j["access_token"].is_string()) {
            out_access_token = j["access_token"].get<std::string>();
            return !out_access_token.empty();
        }
        std::string err = j.value("error", "");
        if (err == "authorization_pending") {
            out_pending = true;
            return false;
        }
        if (err == "slow_down") {
            out_pending = true;
            out_slow_down = true;
            return false;
        }
        out_error = j.value("error_description", err.empty() ? "GitHub authorization failed." : err);
        return false;
    } catch (...) {
        out_error = "Failed to parse GitHub token response.";
        return false;
    }
}

bool GitHubSyncManager::FetchAuthenticatedUser(const std::string& access_token,
                                               std::string& out_username,
                                               std::string& out_avatar_url,
                                               std::string& out_error) {
    auto resp = http::Client::Get("https://api.github.com/user", GitHubHeaders(access_token));
    if (!resp.Ok()) {
        out_error = ParseGitHubErrorMessage(resp);
        return false;
    }
    try {
        auto j = json::parse(resp.body);
        out_username = j.value("login", "");
        out_avatar_url = j.value("avatar_url", "");
        if (out_username.empty()) {
            out_error = "Could not read GitHub username.";
            return false;
        }
        return true;
    } catch (...) {
        out_error = "Failed to parse GitHub user profile.";
        return false;
    }
}

bool GitHubSyncManager::ParseOriginUrl(const std::string& raw,
                                       std::string& out_owner,
                                       std::string& out_repo,
                                       std::string& out_branch) {
    out_owner.clear();
    out_repo.clear();
    out_branch = "main";

    std::string s = Trim(raw);
    if (s.empty()) return false;

    // Optional @branch suffix (e.g. "owner/repo@main")
    auto at = s.rfind('@');
    if (at != std::string::npos && at > s.rfind('/')) {
        std::string br = Trim(s.substr(at + 1));
        if (!br.empty()) out_branch = br;
        s = s.substr(0, at);
    }

    // Strip scheme + github.com prefix
    std::string low = Lower(s);
    for (const char* pref : {"https://github.com/", "http://github.com/", "https://www.github.com/", "github.com/"}) {
        std::string p(pref);
        if (low.rfind(p, 0) == 0) {
            s = s.substr(p.size());
            break;
        }
    }
    while (!s.empty() && s.front() == '/') s.erase(s.begin());
    while (!s.empty() && s.back() == '/') s.pop_back();

    // Split by '/'
    std::vector<std::string> parts;
    size_t pos = 0;
    while (pos < s.size()) {
        auto next = s.find('/', pos);
        std::string seg = (next == std::string::npos) ? s.substr(pos) : s.substr(pos, next - pos);
        if (!seg.empty()) parts.push_back(seg);
        if (next == std::string::npos) break;
        pos = next + 1;
    }
    if (parts.size() < 2) return false;

    out_owner = parts[0];
    out_repo = parts[1];
    if (out_repo.size() > 4 && Lower(out_repo.substr(out_repo.size() - 4)) == ".git") {
        out_repo.resize(out_repo.size() - 4);
    }
    if (parts.size() >= 4 && Lower(parts[2]) == "tree") {
        out_branch = parts[3];
    }
    return !out_owner.empty() && !out_repo.empty();
}

std::string GitHubSyncManager::NormalizeOriginUrl(const std::string& owner, const std::string& repo) {
    return "https://github.com/" + owner + "/" + repo;
}

bool GitHubSyncManager::CreateRepository(const std::string& access_token,
                                         const std::string& repo_name,
                                         const std::string& description,
                                         bool is_private,
                                         std::string& out_html_url,
                                         std::string& out_default_branch,
                                         std::string& out_error) {
    if (access_token.empty()) {
        out_error = "Sign in with GitHub first to create a repository.";
        return false;
    }
    std::string clean_name = Trim(repo_name);
    if (clean_name.empty()) {
        out_error = "Enter a repository name.";
        return false;
    }
    json body = {
        {"name", clean_name},
        {"description", description.empty() ? "Blaze Launcher Minecraft server sync repository" : description},
        {"private", is_private},
        {"auto_init", true}
    };
    auto resp = http::Client::PostJson("https://api.github.com/user/repos", body.dump(), GitHubHeaders(access_token));
    if (!resp.Ok()) {
        out_error = ParseGitHubErrorMessage(resp);
        return false;
    }
    try {
        auto j = json::parse(resp.body);
        out_html_url = j.value("html_url", "");
        out_default_branch = j.value("default_branch", "main");
        return !out_html_url.empty();
    } catch (...) {
        out_error = "Repository was created, but response could not be parsed.";
        return false;
    }
}

bool GitHubSyncManager::IsHardBlockedPersonalPath(const std::string& rel_path) {
    std::string low = Lower(NormalizeRelPath(rel_path));
    if (!IsSafeRelPath(low)) return true;

    static const std::vector<std::string> kBlockedPrefixes = {
        "saves/", "screenshots/", "shaderpacks/", "resourcepacks/", "logs/", "crash-reports/",
        "downloads/", ".blaze", "mods/"
    };
    for (const auto& bp : kBlockedPrefixes) {
        if (low.rfind(bp, 0) == 0) return true;
    }

    static const std::vector<std::string> kBlockedExact = {
        "options.txt", "optionsof.txt", "optionsshaders.txt", "servers.dat", "servers.dat_old",
        "usercache.json", "realms_persistence.json", "hotbar.nbt", "command_history.txt"
    };
    for (const auto& ex : kBlockedExact) {
        if (low == ex) return true;
    }

    // Only allow safe config/script roots
    const bool in_allowed_root =
        low.rfind("config/", 0) == 0 ||
        low.rfind("defaultconfigs/", 0) == 0 ||
        low.rfind("kubejs/", 0) == 0 ||
        low.rfind("scripts/", 0) == 0;
    if (!in_allowed_root) return true;

    std::unordered_set<std::string> empty_ids;
    return MatchesClientConfigKeyword(low, empty_ids);
}

std::string GitHubSyncManager::ComputeLocalSyncFingerprint(const std::filesystem::path& instance_game_dir) {
    std::vector<std::string> records;
    std::error_code ec;

    // 1. Enabled mod JARs (filename + size + mtime)
    const auto mods_dir = instance_game_dir / "mods";
    if (std::filesystem::exists(mods_dir, ec) && std::filesystem::is_directory(mods_dir, ec)) {
        for (const auto& entry : std::filesystem::directory_iterator(mods_dir, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            std::string fn = entry.path().filename().string();
            std::string low = Lower(fn);
            if (low.size() < 4 || low.compare(low.size() - 4, 4, ".jar") != 0) continue;
            auto sz = entry.file_size(ec);
            auto mt = entry.last_write_time(ec).time_since_epoch().count();
            records.push_back("M|" + low + "|" + std::to_string(sz) + "|" + std::to_string(mt));
        }
    }

    // 1b. Resource packs & shader packs (non-recursive)
    for (const auto& pack_spec : std::vector<std::pair<const char*, const char*>>{{"resourcepacks", "R|"}, {"shaderpacks", "S|"}}) {
        const auto pdir = instance_game_dir / pack_spec.first;
        if (!std::filesystem::exists(pdir, ec) || !std::filesystem::is_directory(pdir, ec)) continue;
        for (const auto& entry : std::filesystem::directory_iterator(pdir, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            std::string low = Lower(entry.path().filename().string());
            const bool is_zip = low.size() >= 4 && low.compare(low.size() - 4, 4, ".zip") == 0;
            const bool is_shader_txt = std::string(pack_spec.first) == "shaderpacks" &&
                                       low.size() >= 4 && low.compare(low.size() - 4, 4, ".txt") == 0;
            if (!is_zip && !is_shader_txt) continue;
            auto sz = entry.file_size(ec);
            auto mt = entry.last_write_time(ec).time_since_epoch().count();
            records.push_back(std::string(pack_spec.second) + low + "|" + std::to_string(sz) + "|" + std::to_string(mt));
        }
    }

    // 2. Non-personal config/script files (rel_path + size + mtime)
    static const char* kConfigRoots[] = {"config", "defaultconfigs", "kubejs", "scripts"};
    for (const char* root_name : kConfigRoots) {
        auto root_dir = instance_game_dir / root_name;
        if (!std::filesystem::exists(root_dir, ec) || !std::filesystem::is_directory(root_dir, ec)) continue;
        for (const auto& entry : std::filesystem::recursive_directory_iterator(root_dir, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            auto sz = entry.file_size(ec);
            if (ec || sz == 0 || sz > 1024ULL * 1024ULL) continue;
            auto rel = std::filesystem::relative(entry.path(), instance_game_dir, ec);
            if (ec) continue;
            std::string low = Lower(NormalizeRelPath(rel.generic_string()));
            if (!IsSafeConfigDestPath(low)) continue;
            std::string ext = Lower(entry.path().extension().string());
            if (ext == ".png" || ext == ".jpg" || ext == ".jar" || ext == ".zip" || ext == ".gz" ||
                ext == ".dat" || ext == ".lock" || ext == ".log" || ext == ".db" || ext == ".sqlite" ||
                ext == ".bak" || ext == ".tmp") {
                continue;
            }
            auto mt = entry.last_write_time(ec).time_since_epoch().count();
            records.push_back("C|" + low + "|" + std::to_string(sz) + "|" + std::to_string(mt));
        }
    }

    std::sort(records.begin(), records.end());
    std::string combined;
    combined.reserve(records.size() * 48);
    for (const auto& r : records) {
        combined += r;
        combined.push_back('\n');
    }
    return Lower(crypto::Sha1Hex(combined));
}

bool GitHubSyncManager::HasLocalChangesSinceLastSync(const std::filesystem::path& instance_game_dir,
                                                     const std::string& last_manifest_hash) {
    if (last_manifest_hash.empty()) return true;
    const auto st = LoadSyncState(instance_game_dir);
    if (st.last_local_fingerprint.empty()) return true;
    return ComputeLocalSyncFingerprint(instance_game_dir) != st.last_local_fingerprint;
}

void GitHubSyncManager::AnalyzeInstanceForSync(const std::filesystem::path& instance_game_dir,
                                               const std::string& cf_api_key,
                                               std::vector<SyncModCandidate>& out_mods,
                                               std::vector<SyncConfigCandidate>& out_configs) {
    out_mods.clear();
    out_configs.clear();

    const auto rules = LoadSyncRules(instance_game_dir);

    // 1. Analyze all enabled mods using our 3-layer client-only scanner + manifest metadata
    const auto analyzed_mods = servers::ServerManager::AnalyzeInstanceModsForServer(instance_game_dir, true);
    const auto manifest = mods::ModPlatform::LoadContentManifest(instance_game_dir);
    std::unordered_map<std::string, mods::InstalledContentMeta> meta_by_file;
    for (const auto& m : manifest) {
        if (m.category == "mods" && !m.file_name.empty()) {
            meta_by_file[StripDisabledLower(m.file_name)] = m;
        }
    }

    const auto mods_dir = instance_game_dir / "mods";
    std::vector<SyncModCandidate> mods_list;
    mods_list.reserve(analyzed_mods.size());
    json hashes_arr = json::array();
    std::unordered_map<std::string, size_t> sha1_to_idx;

    for (const auto& am : analyzed_mods) {
        SyncModCandidate c;
        c.file_name = am.file_name;
        c.display_name = am.display_name.empty() ? am.file_name : am.display_name;
        c.mod_id = Lower(am.mod_id);
        c.version_number = am.version;
        if (auto mit = meta_by_file.find(StripDisabledLower(am.file_name)); mit != meta_by_file.end()) {
            c.platform = mit->second.platform;
            c.project_id = mit->second.project_id;
            c.version_id = mit->second.version_id;
            if (!mit->second.title.empty()) c.title = mit->second.title;
            c.author = mit->second.author;
            c.slug = mit->second.slug;
            c.icon_url = mit->second.icon_url;
            c.sha1 = Lower(mit->second.sha1);
            if (!mit->second.version_number.empty()) c.version_number = mit->second.version_number;
        }
        if (c.sha1.empty()) {
            if (auto h = crypto::Sha1FileHex(mods_dir / am.file_name)) {
                c.sha1 = Lower(*h);
            }
        }
        if (am.client_only) {
            c.category = "client_only";
            c.include = true;
            c.reason = am.reason.empty() ? "Client-only mod (Full Instance sync only)" : am.reason;
        } else {
            c.category = "gameplay";
            c.include = true;
            c.reason = am.reason.empty() ? "Required for server & players" : am.reason;
        }

        if (!c.sha1.empty()) {
            sha1_to_idx[c.sha1] = mods_list.size();
            hashes_arr.push_back(c.sha1);
        }
        mods_list.push_back(std::move(c));
    }

    // Batch resolve exact Modrinth download URLs & client_side/server_side flags via SHA-1
    if (!hashes_arr.empty()) {
        json req = {{"hashes", hashes_arr}, {"algorithm", "sha1"}};
        auto vresp = http::Client::PostJson("https://api.modrinth.com/v2/version_files", req.dump());
        std::set<std::string> proj_ids;
        if (vresp.Ok()) {
            try {
                auto vj = json::parse(vresp.body);
                if (vj.is_object()) {
                    for (auto& [hkey, vobj] : vj.items()) {
                        auto it = sha1_to_idx.find(Lower(hkey));
                        if (it == sha1_to_idx.end() || !vobj.is_object()) continue;
                        auto& c = mods_list[it->second];
                        c.platform = "modrinth";
                        c.project_id = vobj.value("project_id", c.project_id);
                        c.version_id = vobj.value("id", c.version_id);
                        if (vobj.contains("version_number") && vobj["version_number"].is_string()) {
                            c.version_number = vobj["version_number"].get<std::string>();
                        }
                        if (vobj.contains("files") && vobj["files"].is_array()) {
                            for (const auto& f : vobj["files"]) {
                                if (!f.is_object()) continue;
                                std::string u = f.value("url", "");
                                bool prim = f.value("primary", false);
                                if (c.download_url.empty() || prim) c.download_url = u;
                            }
                        }
                        if (!c.project_id.empty()) proj_ids.insert(c.project_id);
                    }
                }
            } catch (...) {
            }
        }

        if (!proj_ids.empty()) {
            json id_arr = json::array();
            for (const auto& pid : proj_ids) id_arr.push_back(pid);
            auto presp = http::Client::Get(
                "https://api.modrinth.com/v2/projects?ids=" + http::Client::UrlEncode(id_arr.dump()));
            if (presp.Ok()) {
                try {
                    auto parr = json::parse(presp.body);
                    if (parr.is_array()) {
                        std::unordered_map<std::string, json> by_id;
                        for (const auto& p : parr) {
                            if (p.is_object()) {
                                std::string pid = p.value("id", "");
                                if (!pid.empty()) by_id[pid] = p;
                            }
                        }
                        for (auto& c : mods_list) {
                            auto pit = by_id.find(c.project_id);
                            if (pit == by_id.end()) continue;
                            const auto& p = pit->second;
                            if (c.title.empty()) c.title = p.value("title", "");
                            if (!c.title.empty()) c.display_name = c.title;
                            if (c.slug.empty()) c.slug = p.value("slug", "");
                            if (c.icon_url.empty()) c.icon_url = p.value("icon_url", "");
                            std::string cside = Lower(p.value("client_side", ""));
                            std::string sside = Lower(p.value("server_side", ""));
                            if (sside == "unsupported") {
                                c.category = "client_only";
                                c.include = true;
                                c.reason = "Modrinth: client-only (Full Instance sync only)";
                            } else if (cside == "unsupported") {
                                c.category = "server_only";
                                c.include = false;
                                c.reason = "Modrinth: server-only (not needed by players)";
                            }
                        }
                    }
                } catch (...) {
                }
            }
        }
    }

    // For CurseForge mods without download_url, check if we have project_id + version_id (resolvable via CF API)
    std::unordered_set<std::string> excluded_client_mod_ids;
    for (auto& c : mods_list) {
        const bool can_download = !c.download_url.empty() ||
                                  (c.platform == "curseforge" && !c.project_id.empty() && !c.version_id.empty()) ||
                                  (c.platform == "modrinth" && !c.version_id.empty());
        if (!can_download) {
            c.category = "unresolvable";
            c.include = false;
            c.reason = "Local JAR not found on Modrinth/CurseForge (cannot auto-download)";
        }
        // Respect saved Admin rule overrides for all downloadable mods
        if (can_download) {
            if (auto rit = rules.mod_overrides.find(Lower(c.file_name)); rit != rules.mod_overrides.end()) {
                c.include = rit->second;
            }
        }
        if (c.category == "client_only" && !c.mod_id.empty()) {
            excluded_client_mod_ids.insert(c.mod_id);
        }
    }
    (void)cf_api_key;

    // Sort: gameplay first, then client_only, then server_only, then unresolvable
    auto cat_rank = [](const std::string& cat) {
        if (cat == "gameplay") return 0;
        if (cat == "client_only") return 1;
        if (cat == "server_only") return 2;
        return 3;
    };
    std::sort(mods_list.begin(), mods_list.end(), [&](const SyncModCandidate& a, const SyncModCandidate& b) {
        int ra = cat_rank(a.category), rb = cat_rank(b.category);
        if (ra != rb) return ra < rb;
        return Lower(a.display_name) < Lower(b.display_name);
    });
    out_mods = std::move(mods_list);

    // 2. Scan safe config/script folders & shader settings, classifying Gameplay vs Client/Visual vs World-Only
    static const char* kConfigRoots[] = {"config", "defaultconfigs", "kubejs", "scripts"};
    std::error_code ec;
    auto push_cfg_candidate = [&](const std::filesystem::path& full_path, const std::string& rel_s, uint64_t sz, bool force_client) {
        std::string low = Lower(rel_s);
        if (!IsSafeConfigDestPath(low)) return;
        std::string ext = Lower(full_path.extension().string());
        if (ext == ".png" || ext == ".jpg" || ext == ".jar" || ext == ".zip" || ext == ".gz" ||
            ext == ".dat" || ext == ".lock" || ext == ".log" || ext == ".db" || ext == ".sqlite" ||
            ext == ".bak" || ext == ".tmp") {
            return;
        }
        SyncConfigCandidate cc;
        cc.rel_path = rel_s;
        cc.size_bytes = sz;
        if (force_client || IsHardBlockedPersonalPath(low) || MatchesClientConfigKeyword(low, excluded_client_mod_ids)) {
            cc.category = "client";
            cc.include = true;
            cc.reason = force_client ? "Shader preset settings (Full Instance only)"
                                     : "Client/visual config (Full Instance only)";
        } else if (MatchesWorldOnlyConfigKeyword(low)) {
            cc.category = "world_only";
            cc.include = false;
            cc.reason = "World/biome/boss generation config (optional)";
        } else {
            cc.category = "gameplay";
            cc.include = true;
            cc.reason = (low.rfind("kubejs/", 0) == 0 || low.rfind("scripts/", 0) == 0)
                            ? "Gameplay script (Server & Full Instance)"
                            : "Gameplay config (Server & Full Instance)";
        }
        if (auto rit = rules.config_overrides.find(low); rit != rules.config_overrides.end()) {
            cc.include = rit->second;
        }
        out_configs.push_back(std::move(cc));
    };

    for (const char* root_name : kConfigRoots) {
        auto root_dir = instance_game_dir / root_name;
        if (!std::filesystem::exists(root_dir, ec) || !std::filesystem::is_directory(root_dir, ec)) continue;
        for (const auto& entry : std::filesystem::recursive_directory_iterator(root_dir, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            auto sz = entry.file_size(ec);
            if (ec || sz == 0 || sz > 1024ULL * 1024ULL) continue;
            auto rel = std::filesystem::relative(entry.path(), instance_game_dir, ec);
            if (ec) continue;
            push_cfg_candidate(entry.path(), NormalizeRelPath(rel.generic_string()), sz, false);
        }
    }
    const auto sp_dir = instance_game_dir / "shaderpacks";
    if (std::filesystem::exists(sp_dir, ec) && std::filesystem::is_directory(sp_dir, ec)) {
        for (const auto& entry : std::filesystem::directory_iterator(sp_dir, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            if (Lower(entry.path().extension().string()) != ".txt") continue;
            auto sz = entry.file_size(ec);
            if (ec || sz == 0 || sz > 512ULL * 1024ULL) continue;
            auto rel = std::filesystem::relative(entry.path(), instance_game_dir, ec);
            if (ec) continue;
            push_cfg_candidate(entry.path(), NormalizeRelPath(rel.generic_string()), sz, true);
        }
    }

    auto cfg_rank = [](const std::string& cat) {
        if (cat == "gameplay") return 0;
        if (cat == "client") return 1;
        return 2;
    };
    std::sort(out_configs.begin(), out_configs.end(), [&](const SyncConfigCandidate& a, const SyncConfigCandidate& b) {
        int ra = cfg_rank(a.category), rb = cfg_rank(b.category);
        if (ra != rb) return ra < rb;
        return Lower(a.rel_path) < Lower(b.rel_path);
    });
}

namespace {

json CollectShareContentCategory(const std::filesystem::path& instance_game_dir,
                                 const std::string& category,
                                 const std::vector<mods::InstalledContentMeta>& manifest) {
    json out = json::array();
    std::error_code ec;
    const auto dir = instance_game_dir / category;
    if (!std::filesystem::exists(dir, ec) || !std::filesystem::is_directory(dir, ec)) return out;

    std::unordered_map<std::string, mods::InstalledContentMeta> meta_by_file;
    for (const auto& m : manifest) {
        if (m.category == category && !m.file_name.empty()) {
            meta_by_file[StripDisabledLower(m.file_name)] = m;
        }
    }

    struct PackItem {
        std::string file_name;
        std::string title;
        std::string author;
        std::string slug;
        std::string icon_url;
        std::string platform;
        std::string project_id;
        std::string version_id;
        std::string version_number;
        std::string sha1;
        std::string download_url;
    };
    std::vector<PackItem> items;
    json hashes = json::array();
    std::unordered_map<std::string, size_t> hash_idx;

    for (const auto& entry : std::filesystem::directory_iterator(dir, ec)) {
        if (!entry.is_regular_file(ec)) continue;
        std::string fn = entry.path().filename().string();
        std::string low = Lower(fn);
        if (low.size() < 4 || low.compare(low.size() - 4, 4, ".zip") != 0) continue;

        PackItem pi;
        pi.file_name = fn;
        pi.title = fn;
        if (auto mit = meta_by_file.find(StripDisabledLower(fn)); mit != meta_by_file.end()) {
            if (!mit->second.title.empty()) pi.title = mit->second.title;
            pi.author = mit->second.author;
            pi.slug = mit->second.slug;
            pi.icon_url = mit->second.icon_url;
            pi.platform = mit->second.platform;
            pi.project_id = mit->second.project_id;
            pi.version_id = mit->second.version_id;
            pi.version_number = mit->second.version_number;
            pi.sha1 = Lower(mit->second.sha1);
        }
        if (pi.sha1.empty()) {
            if (auto h = crypto::Sha1FileHex(entry.path())) pi.sha1 = Lower(*h);
        }
        if (!pi.sha1.empty()) {
            hash_idx[pi.sha1] = items.size();
            hashes.push_back(pi.sha1);
        }
        items.push_back(std::move(pi));
    }

    if (!hashes.empty()) {
        json req = {{"hashes", hashes}, {"algorithm", "sha1"}};
        auto vresp = http::Client::PostJson("https://api.modrinth.com/v2/version_files", req.dump());
        if (vresp.Ok()) {
            try {
                auto vj = json::parse(vresp.body);
                if (vj.is_object()) {
                    for (auto& [hkey, vobj] : vj.items()) {
                        auto it = hash_idx.find(Lower(hkey));
                        if (it == hash_idx.end() || !vobj.is_object()) continue;
                        auto& pi = items[it->second];
                        pi.platform = "modrinth";
                        pi.project_id = vobj.value("project_id", pi.project_id);
                        pi.version_id = vobj.value("id", pi.version_id);
                        if (vobj.contains("version_number") && vobj["version_number"].is_string()) {
                            pi.version_number = vobj["version_number"].get<std::string>();
                        }
                        if (vobj.contains("files") && vobj["files"].is_array()) {
                            for (const auto& f : vobj["files"]) {
                                if (!f.is_object()) continue;
                                std::string u = f.value("url", "");
                                if (pi.download_url.empty() || f.value("primary", false)) pi.download_url = u;
                            }
                        }
                    }
                }
            } catch (...) {
            }
        }
    }

    for (const auto& pi : items) {
        const bool downloadable = !pi.download_url.empty() ||
                                  (pi.platform == "curseforge" && !pi.project_id.empty() && !pi.version_id.empty()) ||
                                  (pi.platform == "modrinth" && !pi.version_id.empty());
        if (!downloadable) continue;
        out.push_back({
            {"file_name", pi.file_name},
            {"title", pi.title},
            {"author", pi.author},
            {"slug", pi.slug},
            {"icon_url", pi.icon_url},
            {"platform", pi.platform},
            {"project_id", pi.project_id},
            {"version_id", pi.version_id},
            {"version_number", pi.version_number},
            {"sha1", pi.sha1},
            {"download_url", pi.download_url}
        });
    }
    return out;
}

bool DownloadTrackedContentItem(const json& mj,
                                const std::string& category,
                                const std::string& loader_low,
                                const std::filesystem::path& dest_dir,
                                const std::string& cf_api_key,
                                const std::atomic<bool>& cancel_flag,
                                std::vector<mods::InstalledContentMeta>& local_manifest,
                                bool& manifest_dirty) {
    if (!mj.is_object()) return false;
    std::string fn = mj.value("file_name", "");
    if (fn.empty() || fn.find('/') != std::string::npos || fn.find('\\') != std::string::npos || fn.find("..") != std::string::npos) {
        return false;
    }
    std::string title = mj.value("title", "");
    std::string author = mj.value("author", "");
    std::string slug = mj.value("slug", "");
    std::string icon_url = mj.value("icon_url", "");
    std::string platform = Lower(mj.value("platform", ""));
    std::string project_id = mj.value("project_id", "");
    std::string version_id = mj.value("version_id", "");
    std::string version_number = mj.value("version_number", "");
    std::string sha1 = Lower(mj.value("sha1", ""));
    std::string url = mj.value("download_url", "");

    std::error_code ec;
    std::filesystem::create_directories(dest_dir, ec);
    const auto dst = dest_dir / fn;

    bool already_matches = false;
    if (std::filesystem::exists(dst, ec)) {
        if (sha1.empty()) {
            already_matches = true;
        } else if (auto lh = crypto::Sha1FileHex(dst); lh && Lower(*lh) == sha1) {
            already_matches = true;
        }
    }

    if (!already_matches) {
        if (url.empty() && platform == "modrinth" && !version_id.empty()) {
            auto vr = http::Client::Get("https://api.modrinth.com/v2/version/" + http::Client::UrlEncode(version_id));
            if (vr.Ok()) {
                try {
                    auto vj = json::parse(vr.body);
                    if (vj.contains("files") && vj["files"].is_array()) {
                        for (const auto& f : vj["files"]) {
                            if (!f.is_object()) continue;
                            std::string u = f.value("url", "");
                            if (url.empty() || f.value("primary", false)) url = u;
                        }
                    }
                } catch (...) {
                }
            }
        } else if (url.empty() && platform == "curseforge" && !project_id.empty() && !version_id.empty() && !cf_api_key.empty()) {
            auto fr = http::Client::Get(
                "https://api.curseforge.com/v1/mods/" + project_id + "/files/" + version_id + "/download-url",
                {{"x-api-key", cf_api_key}});
            if (fr.Ok()) {
                try {
                    auto fj = json::parse(fr.body);
                    if (fj.contains("data") && fj["data"].is_string()) url = fj["data"].get<std::string>();
                } catch (...) {
                }
            }
        }
        std::string dl_err;
        if (url.empty() || !http::Client::DownloadFile(url, dst, dl_err, nullptr, &cancel_flag, {}, sha1)) {
            return false;
        }
    }

    const std::string base = StripDisabledLower(fn);
    auto mit = std::find_if(local_manifest.begin(), local_manifest.end(), [&](const mods::InstalledContentMeta& e) {
        return e.category == category && StripDisabledLower(e.file_name) == base;
    });
    if (mit == local_manifest.end()) {
        mods::InstalledContentMeta nm;
        nm.category = category;
        nm.file_name = fn;
        nm.platform = platform;
        nm.project_id = project_id;
        nm.version_id = version_id;
        nm.version_number = version_number;
        nm.title = title;
        nm.author = author;
        nm.slug = slug;
        nm.icon_url = icon_url;
        nm.sha1 = sha1;
        nm.installed_loader = loader_low;
        local_manifest.push_back(std::move(nm));
        manifest_dirty = true;
    }
    return true;
}

} // namespace

SyncPushResult GitHubSyncManager::PushToOrigin(const Instance& inst,
                                               const std::filesystem::path& instance_game_dir,
                                               const std::string& access_token,
                                               const std::string& origin_url,
                                               const std::string& branch_in,
                                               const std::string& commit_message,
                                               const std::vector<SyncModCandidate>& selected_mods,
                                               const std::vector<std::string>& selected_config_paths,
                                               bool include_full_share,
                                               const std::vector<SyncModCandidate>& all_analyzed_mods,
                                               SyncStatusCallback on_status) {
    SyncPushResult res;
    if (access_token.empty()) {
        res.error = "Sign in with GitHub first before publishing.";
        return res;
    }

    std::string owner, repo, parsed_branch;
    if (!ParseOriginUrl(origin_url, owner, repo, parsed_branch)) {
        res.error = "Invalid GitHub repository URL.";
        return res;
    }
    std::string branch = branch_in.empty() ? parsed_branch : branch_in;
    const auto headers = GitHubHeaders(access_token);
    const std::string repo_api = "https://api.github.com/repos/" + http::Client::UrlEncode(owner) + "/" + http::Client::UrlEncode(repo);

    if (on_status) on_status("Connecting to GitHub repository...", 10);

    // 1. Resolve HEAD commit SHA on target branch
    auto ref_resp = http::Client::Get(repo_api + "/git/ref/heads/" + http::Client::UrlEncode(branch), headers);
    if (!ref_resp.Ok() && ref_resp.status_code == 404) {
        // Check repo's actual default branch
        auto repo_resp = http::Client::Get(repo_api, headers);
        if (repo_resp.Ok()) {
            try {
                auto rj = json::parse(repo_resp.body);
                std::string def_br = rj.value("default_branch", "");
                if (!def_br.empty() && def_br != branch) {
                    branch = def_br;
                    ref_resp = http::Client::Get(repo_api + "/git/ref/heads/" + http::Client::UrlEncode(branch), headers);
                }
            } catch (...) {
            }
        }
    }
    if (!ref_resp.Ok()) {
        res.error = "Could not access branch '" + branch + "': " + ParseGitHubErrorMessage(ref_resp) +
                    ". Make sure the repository exists and has at least one initial commit.";
        return res;
    }

    std::string head_sha;
    try {
        auto rj = json::parse(ref_resp.body);
        if (rj.contains("object") && rj["object"].is_object()) {
            head_sha = rj["object"].value("sha", "");
        }
    } catch (...) {
    }
    if (head_sha.empty()) {
        res.error = "Could not read HEAD commit SHA from GitHub.";
        return res;
    }

    // 2. Build blaze-sync.json manifest (strictly server-required mods + gameplay configs)
    if (on_status) on_status("Building sync manifest...", 20);

    json mods_json = json::array();
    std::vector<std::string> managed_files;
    for (const auto& m : selected_mods) {
        if (m.file_name.empty()) continue;
        if (m.category == "client_only" || m.category == "server_only" || m.category == "unresolvable") continue;
        mods_json.push_back({
            {"file_name", m.file_name},
            {"title", m.title.empty() ? m.display_name : m.title},
            {"author", m.author},
            {"slug", m.slug},
            {"icon_url", m.icon_url},
            {"platform", m.platform},
            {"project_id", m.project_id},
            {"version_id", m.version_id},
            {"version_number", m.version_number},
            {"sha1", Lower(m.sha1)},
            {"download_url", m.download_url}
        });
        managed_files.push_back(m.file_name);
    }

    struct BlobToUpload {
        std::string repo_path;
        std::string content_bytes;
    };
    std::vector<BlobToUpload> blobs;
    json configs_json = json::array();
    std::vector<std::string> clean_cfg_paths;
    std::vector<std::string> share_only_cfg_paths;
    std::unordered_map<std::string, std::string> synced_cfg_sha1_by_low;
    std::error_code ec;

    for (const auto& raw_cp : selected_config_paths) {
        std::string cp = NormalizeRelPath(raw_cp);
        std::string low = Lower(cp);
        if (!IsSafeConfigDestPath(low)) continue;
        auto full = instance_game_dir / std::filesystem::path(cp);
        if (!std::filesystem::exists(full, ec) || !std::filesystem::is_regular_file(full, ec)) continue;
        clean_cfg_paths.push_back(cp);
        if (IsHardBlockedPersonalPath(low)) {
            share_only_cfg_paths.push_back(cp);
            continue;
        }
        std::string bytes = ReadFileBytes(full);
        auto h = crypto::Sha1FileHex(full);
        std::string hlow = h ? Lower(*h) : "";
        configs_json.push_back({
            {"path", cp},
            {"sha1", hlow}
        });
        synced_cfg_sha1_by_low[low] = hlow;
        blobs.push_back({cp, std::move(bytes)});
    }

    const int64_t now_epoch = std::chrono::duration_cast<std::chrono::seconds>(
                                  std::chrono::system_clock::now().time_since_epoch())
                                  .count();
    std::string msg = Trim(commit_message);
    if (msg.empty()) {
        msg = "Instance update (" + std::to_string(selected_mods.size()) + " mods, " +
              std::to_string(clean_cfg_paths.size()) + " configs)";
    }

    json manifest_obj = {
        {"schema", 1},
        {"instance_name", inst.name},
        {"mc_version", inst.mc_version},
        {"loader", inst.loader},
        {"loader_version", inst.loader_version},
        {"updated_at", now_epoch},
        {"message", msg},
        {"mods", mods_json},
        {"configs", configs_json}
    };
    const std::string manifest_text = manifest_obj.dump(2);
    std::string share_text;
    std::vector<std::string> known_share_mods;
    std::vector<std::string> known_share_rpacks;
    std::vector<std::string> known_share_shaders;

    blobs.insert(blobs.begin(), {"blaze-sync.json", manifest_text});

    // 2b. Build blaze-instance.json (full instance: all selected mods + resource packs + shaders + all selected configs)
    if (include_full_share) {
        if (on_status) on_status("Building full instance manifest...", 26);
        const auto local_manifest = mods::ModPlatform::LoadContentManifest(instance_game_dir);

        json full_mods_json = json::array();
        const auto& mod_pool = !selected_mods.empty() ? selected_mods : all_analyzed_mods;
        for (const auto& m : mod_pool) {
            if (m.file_name.empty()) continue;
            const bool can_dl = !m.download_url.empty() ||
                                (m.platform == "curseforge" && !m.project_id.empty() && !m.version_id.empty()) ||
                                (m.platform == "modrinth" && !m.version_id.empty());
            if (!can_dl) continue;
            full_mods_json.push_back({
                {"file_name", m.file_name},
                {"title", m.title.empty() ? m.display_name : m.title},
                {"author", m.author},
                {"slug", m.slug},
                {"icon_url", m.icon_url},
                {"platform", m.platform},
                {"project_id", m.project_id},
                {"version_id", m.version_id},
                {"version_number", m.version_number},
                {"sha1", Lower(m.sha1)},
                {"download_url", m.download_url}
            });
            known_share_mods.push_back(m.file_name);
        }

        json rpacks_json = CollectShareContentCategory(instance_game_dir, "resourcepacks", local_manifest);
        json shaders_json = CollectShareContentCategory(instance_game_dir, "shaderpacks", local_manifest);
        for (const auto& r : rpacks_json) {
            std::string fn = r.value("file_name", "");
            if (!fn.empty()) known_share_rpacks.push_back(std::move(fn));
        }
        for (const auto& s : shaders_json) {
            std::string fn = s.value("file_name", "");
            if (!fn.empty()) known_share_shaders.push_back(std::move(fn));
        }

        json full_configs_json = json::array();
        // Reuse already-uploaded gameplay configs directly (zero duplicate blobs!)
        for (const auto& c : configs_json) {
            std::string cp = c.value("path", "");
            full_configs_json.push_back({
                {"path", cp},
                {"repo_path", cp},
                {"sha1", c.value("sha1", "")}
            });
        }

        // Upload selected client/visual configs & shader .txt settings under share-configs/
        std::unordered_set<std::string> seen_full_cfgs;
        for (const auto& [k, _] : synced_cfg_sha1_by_low) seen_full_cfgs.insert(k);

        for (const auto& rel_s : share_only_cfg_paths) {
            std::string low = Lower(rel_s);
            if (!IsSafeConfigDestPath(low) || seen_full_cfgs.count(low) > 0) continue;
            const auto full_path = instance_game_dir / std::filesystem::path(rel_s);
            auto sz = std::filesystem::file_size(full_path, ec);
            if (ec || sz == 0 || sz > 1024ULL * 1024ULL) continue;
            std::string bytes = ReadFileBytes(full_path);
            auto h = crypto::Sha1FileHex(full_path);
            std::string repo_p = "share-configs/" + rel_s;
            full_configs_json.push_back({
                {"path", rel_s},
                {"repo_path", repo_p},
                {"sha1", h ? Lower(*h) : ""}
            });
            blobs.push_back({repo_p, std::move(bytes)});
            seen_full_cfgs.insert(low);
        }

        json share_obj = {
            {"schema", 1},
            {"instance_name", inst.name},
            {"mc_version", inst.mc_version},
            {"loader", inst.loader},
            {"loader_version", inst.loader_version},
            {"updated_at", now_epoch},
            {"message", msg},
            {"mods", full_mods_json},
            {"resourcepacks", rpacks_json},
            {"shaderpacks", shaders_json},
            {"configs", full_configs_json}
        };
        share_text = share_obj.dump(2);
        blobs.insert(blobs.begin() + 1, {"blaze-instance.json", share_text});
        res.share_mods_published = static_cast<int>(full_mods_json.size());
        res.share_packs_published = static_cast<int>(rpacks_json.size() + shaders_json.size());
        res.share_configs_published = static_cast<int>(full_configs_json.size());
    }
    const std::string manifest_hash =
        (inst.sync_mode == "full")
            ? CombineManifestHashes(manifest_text, share_text)
            : Lower(crypto::Sha1Hex(manifest_text));

    // 3. Upload all blobs to GitHub Git Data API
    json tree_entries = json::array();
    for (size_t i = 0; i < blobs.size(); ++i) {
        int pct = 30 + static_cast<int>((i * 55) / std::max<size_t>(1, blobs.size()));
        if (on_status) on_status("Uploading " + blobs[i].repo_path + "...", pct);

        json blob_req = {
            {"content", Base64Encode(blobs[i].content_bytes)},
            {"encoding", "base64"}
        };
        auto bresp = http::Client::PostJson(repo_api + "/git/blobs", blob_req.dump(), headers);
        if (!bresp.Ok()) {
            res.error = "Failed uploading '" + blobs[i].repo_path + "': " + ParseGitHubErrorMessage(bresp);
            return res;
        }
        std::string bsha;
        try {
            bsha = json::parse(bresp.body).value("sha", "");
        } catch (...) {
        }
        if (bsha.empty()) {
            res.error = "GitHub returned empty blob SHA for '" + blobs[i].repo_path + "'.";
            return res;
        }
        tree_entries.push_back({
            {"path", blobs[i].repo_path},
            {"mode", "100644"},
            {"type", "blob"},
            {"sha", bsha}
        });
    }

    // Preserve README.md from existing tree if present
    auto head_commit_resp = http::Client::Get(repo_api + "/git/commits/" + head_sha, headers);
    if (head_commit_resp.Ok()) {
        try {
            std::string base_tree = json::parse(head_commit_resp.body)["tree"].value("sha", "");
            if (!base_tree.empty()) {
                auto tr_resp = http::Client::Get(repo_api + "/git/trees/" + base_tree, headers);
                if (tr_resp.Ok()) {
                    auto trj = json::parse(tr_resp.body);
                    if (trj.contains("tree") && trj["tree"].is_array()) {
                        for (const auto& te : trj["tree"]) {
                            std::string p = te.value("path", "");
                            if (Lower(p) == "readme.md" && te.value("type", "") == "blob") {
                                tree_entries.push_back({
                                    {"path", p},
                                    {"mode", te.value("mode", "100644")},
                                    {"type", "blob"},
                                    {"sha", te.value("sha", "")}
                                });
                                break;
                            }
                        }
                    }
                }
            }
        } catch (...) {
        }
    }

    // 4. Create new tree, commit, and move branch ref atomically
    if (on_status) on_status("Creating commit on GitHub...", 90);
    auto tree_resp = http::Client::PostJson(repo_api + "/git/trees", json({{"tree", tree_entries}}).dump(), headers);
    if (!tree_resp.Ok()) {
        res.error = "Failed to create GitHub tree: " + ParseGitHubErrorMessage(tree_resp);
        return res;
    }
    std::string new_tree_sha;
    try {
        new_tree_sha = json::parse(tree_resp.body).value("sha", "");
    } catch (...) {
    }
    if (new_tree_sha.empty()) {
        res.error = "GitHub returned empty tree SHA.";
        return res;
    }

    json commit_req = {
        {"message", msg},
        {"tree", new_tree_sha},
        {"parents", json::array({head_sha})}
    };
    auto cresp = http::Client::PostJson(repo_api + "/git/commits", commit_req.dump(), headers);
    if (!cresp.Ok()) {
        res.error = "Failed to create GitHub commit: " + ParseGitHubErrorMessage(cresp);
        return res;
    }
    std::string new_commit_sha;
    try {
        new_commit_sha = json::parse(cresp.body).value("sha", "");
    } catch (...) {
    }
    if (new_commit_sha.empty()) {
        res.error = "GitHub returned empty commit SHA.";
        return res;
    }

    auto patch_resp = http::Client::PatchJson(
        repo_api + "/git/refs/heads/" + http::Client::UrlEncode(branch),
        json({{"sha", new_commit_sha}, {"force", false}}).dump(),
        headers);
    if (!patch_resp.Ok()) {
        res.error = "Failed to update branch '" + branch + "': " + ParseGitHubErrorMessage(patch_resp);
        return res;
    }

    // Save local rules & state so admin doesn't see false updates and remembers selections
    SaveSyncRules(instance_game_dir, selected_mods, clean_cfg_paths);
    SyncStateData st;
    st.last_manifest_hash = manifest_hash;
    st.last_commit_sha = new_commit_sha;
    st.last_local_fingerprint = ComputeLocalSyncFingerprint(instance_game_dir);
    st.managed_mod_files = std::move(managed_files);
    st.known_share_mods = std::move(known_share_mods);
    st.known_share_rpacks = std::move(known_share_rpacks);
    st.known_share_shaders = std::move(known_share_shaders);
    SaveSyncState(instance_game_dir, st);

    if (on_status) on_status("Published update to GitHub!", 100);
    res.ok = true;
    res.commit_sha = new_commit_sha;
    res.manifest_hash = manifest_hash;
    res.mods_published = static_cast<int>(mods_json.size());
    res.configs_published = static_cast<int>(configs_json.size());
    return res;
}

SyncCheckResult GitHubSyncManager::CheckOriginUpdate(const std::string& origin_url,
                                                     const std::string& branch_in,
                                                     const std::string& local_manifest_hash,
                                                     const std::string& optional_token,
                                                     bool full_instance_mode) {
    SyncCheckResult out;
    std::string owner, repo, parsed_branch;
    if (!ParseOriginUrl(origin_url, owner, repo, parsed_branch)) {
        out.error = "Invalid GitHub origin URL.";
        return out;
    }
    std::string branch = branch_in.empty() ? parsed_branch : branch_in;

    std::string sync_body;
    int sync_status = 0;
    std::string sync_err;
    const bool has_sync = FetchRawFromGitHub(owner, repo, branch, "blaze-sync.json", optional_token, sync_body, sync_status, sync_err);
    if (!has_sync) sync_body.clear();

    std::string full_body;
    int full_status = 0;
    std::string full_err;
    bool has_full = false;
    if (full_instance_mode || !has_sync) {
        has_full = FetchRawFromGitHub(owner, repo, branch, "blaze-instance.json", optional_token, full_body, full_status, full_err);
        if (!has_full) full_body.clear();
    }

    if (!has_sync && !has_full) {
        if (sync_status == 404 || full_status == 404) {
            out.ok = true;
            out.has_manifest = false;
            out.has_update = false;
            return out;
        }
        out.error = !sync_err.empty() ? sync_err : full_err;
        return out;
    }

    try {
        json primary = json::object();
        if (!sync_body.empty()) {
            primary = json::parse(sync_body);
        } else {
            primary = json::parse(full_body);
        }
        if (!primary.is_object()) {
            out.error = "Invalid manifest in origin repository.";
            return out;
        }
        out.ok = true;
        out.has_manifest = true;
        out.manifest_hash = full_instance_mode
                                ? CombineManifestHashes(sync_body, full_body)
                                : (!sync_body.empty() ? Lower(crypto::Sha1Hex(sync_body)) : Lower(crypto::Sha1Hex(full_body)));
        out.message = primary.value("message", "");
        out.updated_at = primary.value("updated_at", int64_t{0});
        out.mod_count = (primary.contains("mods") && primary["mods"].is_array()) ? static_cast<int>(primary["mods"].size()) : 0;
        out.config_count = (primary.contains("configs") && primary["configs"].is_array()) ? static_cast<int>(primary["configs"].size()) : 0;
        out.has_update = (!out.manifest_hash.empty() && Lower(local_manifest_hash) != out.manifest_hash);
        return out;
    } catch (...) {
        out.error = "Could not parse manifest from origin.";
        return out;
    }
}

namespace {

struct PullConfigSpec {
    std::string rel_path;
    std::string repo_path;
    std::string sha1;
    std::string category; // "gameplay" or "share"
};

std::vector<PullConfigSpec> CollectPullConfigSpecs(const json& sync_j, const json& full_j) {
    std::vector<PullConfigSpec> out;
    std::unordered_set<std::string> seen;

    auto add_from = [&](const json& root, const char* cat) {
        if (!root.is_object() || !root.contains("configs") || !root["configs"].is_array()) return;
        for (const auto& cj : root["configs"]) {
            if (!cj.is_object()) continue;
            std::string cp = NormalizeRelPath(cj.value("path", ""));
            std::string rp = NormalizeRelPath(cj.value("repo_path", cp));
            std::string low = Lower(cp);
            if (!IsSafeConfigDestPath(low) || !IsSafeRelPath(Lower(rp))) continue;
            if (seen.count(low) > 0) continue;
            seen.insert(low);
            out.push_back({cp, rp, Lower(cj.value("sha1", "")), cat});
        }
    };

    add_from(sync_j, "gameplay");
    add_from(full_j, "share");
    std::sort(out.begin(), out.end(), [](const PullConfigSpec& a, const PullConfigSpec& b) {
        if (a.category != b.category) return a.category == "gameplay";
        return Lower(a.rel_path) < Lower(b.rel_path);
    });
    return out;
}

bool ShouldSyncShareItem(const std::filesystem::path& dir,
                         const std::string& fn,
                         const std::string& expected_sha1,
                         const std::unordered_set<std::string>& known_set,
                         bool check_disabled_variant) {
    if (fn.empty() || fn.find('/') != std::string::npos || fn.find('\\') != std::string::npos || fn.find("..") != std::string::npos) {
        return false;
    }
    std::error_code ec;
    const auto dst = dir / fn;
    if (std::filesystem::exists(dst, ec)) {
        if (expected_sha1.empty()) return false;
        if (auto lh = crypto::Sha1FileHex(dst); lh && Lower(*lh) == expected_sha1) return false;
        return true; // Present locally with older SHA-1 -> update
    }
    if (check_disabled_variant && std::filesystem::exists(dir / (fn + ".disabled"), ec)) {
        return false; // User disabled this mod intentionally
    }
    // Only install if not already previously known (newly added by admin)
    return known_set.count(StripDisabledLower(fn)) == 0;
}

} // namespace

SyncPullPreview GitHubSyncManager::PreviewPullFromOrigin(const std::filesystem::path& instance_game_dir,
                                                         const std::string& origin_url,
                                                         const std::string& branch_in,
                                                         const std::string& optional_token,
                                                         bool full_instance_mode) {
    SyncPullPreview out;
    std::string owner, repo, parsed_branch;
    if (!ParseOriginUrl(origin_url, owner, repo, parsed_branch)) {
        out.error = "Invalid GitHub origin URL.";
        return out;
    }
    std::string branch = branch_in.empty() ? parsed_branch : branch_in;

    std::string sync_body, full_body, sync_err, full_err;
    int sync_stat = 0, full_stat = 0;
    const bool has_sync = FetchRawFromGitHub(owner, repo, branch, "blaze-sync.json", optional_token, sync_body, sync_stat, sync_err);
    if (!has_sync) sync_body.clear();
    const bool has_full = FetchRawFromGitHub(owner, repo, branch, "blaze-instance.json", optional_token, full_body, full_stat, full_err);
    if (!has_full) full_body.clear();
    out.has_full_manifest = has_full;

    if (!has_sync && !has_full) {
        out.error = (sync_stat == 404 || full_stat == 404)
                        ? "No manifest found in this repository yet. Ask the admin to publish an update first."
                        : ("Failed to fetch origin manifest: " + (!sync_err.empty() ? sync_err : full_err));
        return out;
    }

    json sync_j = json::object();
    json full_j = json::object();
    try {
        if (!sync_body.empty()) sync_j = json::parse(sync_body);
        if (!full_body.empty()) full_j = json::parse(full_body);
    } catch (...) {
        out.error = "Failed to parse origin manifest JSON.";
        return out;
    }

    out.commit_message = sync_j.value("message", full_j.value("message", ""));
    const auto prev_state = LoadSyncState(instance_game_dir);

    std::error_code ec;
    const auto mods_dir = instance_game_dir / "mods";
    std::unordered_set<std::string> remote_sync_mod_bases;

    // 1. Count server-required mods to add/update
    if (sync_j.contains("mods") && sync_j["mods"].is_array()) {
        for (const auto& mj : sync_j["mods"]) {
            if (!mj.is_object()) continue;
            std::string fn = mj.value("file_name", "");
            if (fn.empty() || fn.find('/') != std::string::npos || fn.find('\\') != std::string::npos || fn.find("..") != std::string::npos) {
                continue;
            }
            remote_sync_mod_bases.insert(StripDisabledLower(fn));
            std::string sha1 = Lower(mj.value("sha1", ""));
            const auto dst = mods_dir / fn;
            bool matches = false;
            if (std::filesystem::exists(dst, ec)) {
                if (sha1.empty()) matches = true;
                else if (auto lh = crypto::Sha1FileHex(dst); lh && Lower(*lh) == sha1) matches = true;
            }
            if (!matches) ++out.mods_to_add;
        }
    }

    // 2. Count origin-managed mods removed by admin
    for (const auto& old_fn : prev_state.managed_mod_files) {
        std::string old_base = StripDisabledLower(old_fn);
        if (remote_sync_mod_bases.count(old_base) > 0) continue;
        if (std::filesystem::exists(mods_dir, ec)) {
            for (const auto& entry : std::filesystem::directory_iterator(mods_dir, ec)) {
                if (entry.is_regular_file(ec) && StripDisabledLower(entry.path().filename().string()) == old_base) {
                    ++out.mods_to_remove;
                    break;
                }
            }
        }
    }

    // 3. Count newly added share mods, resource packs, and shader packs from blaze-instance.json (Full Instance mode only)
    std::unordered_set<std::string> known_mods, known_rpacks, known_shaders;
    for (const auto& s : prev_state.known_share_mods) known_mods.insert(StripDisabledLower(s));
    for (const auto& s : prev_state.known_share_rpacks) known_rpacks.insert(StripDisabledLower(s));
    for (const auto& s : prev_state.known_share_shaders) known_shaders.insert(StripDisabledLower(s));

    if (full_instance_mode && full_j.is_object()) {
        if (full_j.contains("mods") && full_j["mods"].is_array()) {
            for (const auto& mj : full_j["mods"]) {
                if (!mj.is_object()) continue;
                std::string fn = mj.value("file_name", "");
                if (remote_sync_mod_bases.count(StripDisabledLower(fn)) > 0) continue;
                if (ShouldSyncShareItem(mods_dir, fn, Lower(mj.value("sha1", "")), known_mods, true)) {
                    ++out.mods_to_add;
                }
            }
        }
        if (full_j.contains("resourcepacks") && full_j["resourcepacks"].is_array()) {
            const auto rp_dir = instance_game_dir / "resourcepacks";
            for (const auto& rj : full_j["resourcepacks"]) {
                if (!rj.is_object()) continue;
                if (ShouldSyncShareItem(rp_dir, rj.value("file_name", ""), Lower(rj.value("sha1", "")), known_rpacks, false)) {
                    ++out.resourcepacks_to_add;
                }
            }
        }
        if (full_j.contains("shaderpacks") && full_j["shaderpacks"].is_array()) {
            const auto sp_dir = instance_game_dir / "shaderpacks";
            for (const auto& sj : full_j["shaderpacks"]) {
                if (!sj.is_object()) continue;
                if (ShouldSyncShareItem(sp_dir, sj.value("file_name", ""), Lower(sj.value("sha1", "")), known_shaders, false)) {
                    ++out.shaderpacks_to_add;
                }
            }
        }
    }

    // 4. List differing or new admin configs (user chooses which ones to override!)
    const auto cfg_specs = CollectPullConfigSpecs(sync_j, full_instance_mode ? full_j : json::object());
    for (const auto& cs : cfg_specs) {
        const auto dst = instance_game_dir / std::filesystem::path(cs.rel_path);
        const bool exists = std::filesystem::exists(dst, ec);
        if (exists && !cs.sha1.empty()) {
            if (auto lh = crypto::Sha1FileHex(dst); lh && Lower(*lh) == cs.sha1) {
                continue; // Identical to admin's version
            }
        }
        out.changed_configs.push_back({cs.rel_path, cs.repo_path, exists, cs.category});
    }

    out.ok = true;
    return out;
}

SyncPullResult GitHubSyncManager::PullFromOrigin(const Instance& inst,
                                                 const std::filesystem::path& instance_game_dir,
                                                 const std::string& origin_url,
                                                 const std::string& branch_in,
                                                 const std::string& optional_token,
                                                 const std::string& cf_api_key,
                                                 const std::atomic<bool>& cancel_flag,
                                                 SyncStatusCallback on_status,
                                                 const std::set<std::string>& override_config_paths,
                                                 bool install_missing_sync_configs,
                                                 bool full_instance_mode) {
    SyncPullResult res;
    std::string owner, repo, parsed_branch;
    if (!ParseOriginUrl(origin_url, owner, repo, parsed_branch)) {
        res.error = "Invalid GitHub origin URL.";
        return res;
    }
    std::string branch = branch_in.empty() ? parsed_branch : branch_in;

    if (on_status) on_status("Fetching sync manifest from GitHub...", 8);
    std::string sync_body, full_body, sync_err, full_err;
    int sync_stat = 0, full_stat = 0;
    const bool has_sync = FetchRawFromGitHub(owner, repo, branch, "blaze-sync.json", optional_token, sync_body, sync_stat, sync_err);
    if (!has_sync) sync_body.clear();
    bool has_full = false;
    if (full_instance_mode || !has_sync) {
        has_full = FetchRawFromGitHub(owner, repo, branch, "blaze-instance.json", optional_token, full_body, full_stat, full_err);
        if (!has_full) full_body.clear();
    }

    if (!has_sync && !has_full) {
        res.error = (sync_stat == 404 || full_stat == 404)
                        ? "No Blaze manifest found in this repository yet. Ask the admin to publish an update first."
                        : ("Failed to fetch manifest: " + (!sync_err.empty() ? sync_err : full_err));
        return res;
    }

    json j = json::object();
    json full_j = json::object();
    try {
        if (!sync_body.empty()) j = json::parse(sync_body);
        if (!full_body.empty()) full_j = json::parse(full_body);
        if ((!sync_body.empty() && !j.is_object()) || (!full_body.empty() && !full_j.is_object())) {
            res.error = "Malformed manifest in origin repository.";
            return res;
        }
    } catch (...) {
        res.error = "Failed to parse manifest from origin.";
        return res;
    }

    const std::string remote_hash = full_instance_mode
                                        ? CombineManifestHashes(sync_body, full_body)
                                        : (!sync_body.empty() ? Lower(crypto::Sha1Hex(sync_body)) : Lower(crypto::Sha1Hex(full_body)));
    res.commit_message = j.value("message", full_j.value("message", ""));
    const auto prev_state = LoadSyncState(instance_game_dir);

    std::error_code ec;
    const auto mods_dir = instance_game_dir / "mods";
    std::filesystem::create_directories(mods_dir, ec);

    // 1. Build set of required server mods from blaze-sync.json
    struct RemoteMod {
        std::string file_name;
        std::string title;
        std::string author;
        std::string slug;
        std::string icon_url;
        std::string platform;
        std::string project_id;
        std::string version_id;
        std::string version_number;
        std::string sha1;
        std::string download_url;
    };
    std::vector<RemoteMod> remote_mods;
    std::unordered_set<std::string> remote_mod_bases;
    if (j.contains("mods") && j["mods"].is_array()) {
        for (const auto& mj : j["mods"]) {
            if (!mj.is_object()) continue;
            RemoteMod rm;
            rm.file_name = mj.value("file_name", "");
            if (rm.file_name.empty() || rm.file_name.find('/') != std::string::npos ||
                rm.file_name.find('\\') != std::string::npos || rm.file_name.find("..") != std::string::npos) {
                continue;
            }
            rm.title = mj.value("title", "");
            rm.author = mj.value("author", "");
            rm.slug = mj.value("slug", "");
            rm.icon_url = mj.value("icon_url", "");
            rm.platform = Lower(mj.value("platform", ""));
            rm.project_id = mj.value("project_id", "");
            rm.version_id = mj.value("version_id", "");
            rm.version_number = mj.value("version_number", "");
            rm.sha1 = Lower(mj.value("sha1", ""));
            rm.download_url = mj.value("download_url", "");
            remote_mod_bases.insert(StripDisabledLower(rm.file_name));
            remote_mods.push_back(std::move(rm));
        }
    }

    // 2. Remove ONLY previously origin-managed mods that were removed by the admin (leaves user's personal client mods untouched!)
    auto local_manifest = mods::ModPlatform::LoadContentManifest(instance_game_dir);
    bool manifest_dirty = false;

    for (const auto& old_fn : prev_state.managed_mod_files) {
        std::string old_base = StripDisabledLower(old_fn);
        if (remote_mod_bases.count(old_base) > 0) continue;
        for (const auto& entry : std::filesystem::directory_iterator(mods_dir, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            if (StripDisabledLower(entry.path().filename().string()) == old_base) {
                std::filesystem::remove(entry.path(), ec);
                if (!ec) ++res.mods_removed;
            }
        }
        const size_t before = local_manifest.size();
        local_manifest.erase(
            std::remove_if(local_manifest.begin(), local_manifest.end(), [&](const mods::InstalledContentMeta& e) {
                return e.category == "mods" && StripDisabledLower(e.file_name) == old_base;
            }),
            local_manifest.end());
        if (local_manifest.size() != before) manifest_dirty = true;
    }

    // 3. Download missing or changed required origin mods
    std::vector<std::string> new_managed_files;
    new_managed_files.reserve(remote_mods.size());
    for (size_t i = 0; i < remote_mods.size(); ++i) {
        if (cancel_flag.load()) {
            res.error = "Sync cancelled.";
            return res;
        }
        const auto& rm = remote_mods[i];
        new_managed_files.push_back(rm.file_name);

        const auto dst = mods_dir / rm.file_name;
        bool already_matches = false;
        if (std::filesystem::exists(dst, ec)) {
            if (rm.sha1.empty()) {
                already_matches = true;
            } else if (auto local_h = crypto::Sha1FileHex(dst); local_h && Lower(*local_h) == rm.sha1) {
                already_matches = true;
            }
        }

        if (!already_matches) {
            int pct = 15 + static_cast<int>((i * 40) / std::max<size_t>(1, remote_mods.size()));
            if (on_status) on_status("Downloading " + (rm.title.empty() ? rm.file_name : rm.title) + "...", pct);

            std::string url = rm.download_url;
            if (url.empty() && rm.platform == "modrinth" && !rm.version_id.empty()) {
                auto vr = http::Client::Get("https://api.modrinth.com/v2/version/" + http::Client::UrlEncode(rm.version_id));
                if (vr.Ok()) {
                    try {
                        auto vj = json::parse(vr.body);
                        if (vj.contains("files") && vj["files"].is_array()) {
                            for (const auto& f : vj["files"]) {
                                if (!f.is_object()) continue;
                                std::string u = f.value("url", "");
                                if (url.empty() || f.value("primary", false)) url = u;
                            }
                        }
                    } catch (...) {
                    }
                }
            } else if (url.empty() && rm.platform == "curseforge" && !rm.project_id.empty() && !rm.version_id.empty() && !cf_api_key.empty()) {
                auto fr = http::Client::Get(
                    "https://api.curseforge.com/v1/mods/" + rm.project_id + "/files/" + rm.version_id + "/download-url",
                    {{"x-api-key", cf_api_key}});
                if (fr.Ok()) {
                    try {
                        auto fj = json::parse(fr.body);
                        if (fj.contains("data") && fj["data"].is_string()) url = fj["data"].get<std::string>();
                    } catch (...) {
                    }
                }
            }

            std::string dl_err;
            if (!url.empty() && http::Client::DownloadFile(url, dst, dl_err, nullptr, &cancel_flag, {}, rm.sha1)) {
                ++res.mods_added_or_updated;
            } else {
                ++res.mods_failed;
                continue;
            }
        }

        // Keep local blaze-content.json updated so icons & titles show right away
        const std::string base = StripDisabledLower(rm.file_name);
        auto mit = std::find_if(local_manifest.begin(), local_manifest.end(), [&](const mods::InstalledContentMeta& e) {
            return e.category == "mods" && StripDisabledLower(e.file_name) == base;
        });
        if (mit == local_manifest.end()) {
            mods::InstalledContentMeta nm;
            nm.category = "mods";
            nm.file_name = rm.file_name;
            nm.platform = rm.platform;
            nm.project_id = rm.project_id;
            nm.version_id = rm.version_id;
            nm.version_number = rm.version_number;
            nm.title = rm.title;
            nm.author = rm.author;
            nm.slug = rm.slug;
            nm.icon_url = rm.icon_url;
            nm.sha1 = rm.sha1;
            nm.installed_loader = Lower(inst.loader);
            local_manifest.push_back(std::move(nm));
            manifest_dirty = true;
        }
    }

    // 3b. Sync newly added mods, resource packs, and shader packs from blaze-instance.json (without reinstalling deleted optional packs!)
    std::unordered_set<std::string> known_mods, known_rpacks, known_shaders;
    for (const auto& s : prev_state.known_share_mods) known_mods.insert(StripDisabledLower(s));
    for (const auto& s : prev_state.known_share_rpacks) known_rpacks.insert(StripDisabledLower(s));
    for (const auto& s : prev_state.known_share_shaders) known_shaders.insert(StripDisabledLower(s));

    std::vector<std::string> next_known_mods = prev_state.known_share_mods;
    std::vector<std::string> next_known_rpacks = prev_state.known_share_rpacks;
    std::vector<std::string> next_known_shaders = prev_state.known_share_shaders;
    const std::string loader_low = Lower(inst.loader);

    if (full_instance_mode && full_j.is_object()) {
        next_known_mods.clear();
        next_known_rpacks.clear();
        next_known_shaders.clear();
        if (full_j.contains("mods") && full_j["mods"].is_array()) {
            for (const auto& mj : full_j["mods"]) {
                if (cancel_flag.load()) { res.error = "Sync cancelled."; return res; }
                if (!mj.is_object()) continue;
                std::string fn = mj.value("file_name", "");
                if (!fn.empty()) next_known_mods.push_back(fn);
                if (remote_mod_bases.count(StripDisabledLower(fn)) > 0) continue;
                if (ShouldSyncShareItem(mods_dir, fn, Lower(mj.value("sha1", "")), known_mods, true)) {
                    if (on_status) on_status("Downloading mod " + mj.value("title", fn) + "...", 60);
                    if (DownloadTrackedContentItem(mj, "mods", loader_low, mods_dir, cf_api_key, cancel_flag, local_manifest, manifest_dirty)) {
                        ++res.mods_added_or_updated;
                    } else {
                        ++res.mods_failed;
                    }
                }
            }
        }
        if (full_j.contains("resourcepacks") && full_j["resourcepacks"].is_array()) {
            const auto rp_dir = instance_game_dir / "resourcepacks";
            for (const auto& rj : full_j["resourcepacks"]) {
                if (cancel_flag.load()) { res.error = "Sync cancelled."; return res; }
                if (!rj.is_object()) continue;
                std::string fn = rj.value("file_name", "");
                if (!fn.empty()) next_known_rpacks.push_back(fn);
                if (ShouldSyncShareItem(rp_dir, fn, Lower(rj.value("sha1", "")), known_rpacks, false)) {
                    if (on_status) on_status("Downloading resource pack " + rj.value("title", fn) + "...", 68);
                    if (DownloadTrackedContentItem(rj, "resourcepacks", "minecraft", rp_dir, cf_api_key, cancel_flag, local_manifest, manifest_dirty)) {
                        ++res.resourcepacks_added;
                    } else {
                        ++res.mods_failed;
                    }
                }
            }
        }
        if (full_j.contains("shaderpacks") && full_j["shaderpacks"].is_array()) {
            const auto sp_dir = instance_game_dir / "shaderpacks";
            for (const auto& sj : full_j["shaderpacks"]) {
                if (cancel_flag.load()) { res.error = "Sync cancelled."; return res; }
                if (!sj.is_object()) continue;
                std::string fn = sj.value("file_name", "");
                if (!fn.empty()) next_known_shaders.push_back(fn);
                if (ShouldSyncShareItem(sp_dir, fn, Lower(sj.value("sha1", "")), known_shaders, false)) {
                    if (on_status) on_status("Downloading shader pack " + sj.value("title", fn) + "...", 74);
                    if (DownloadTrackedContentItem(sj, "shaderpacks", "iris", sp_dir, cf_api_key, cancel_flag, local_manifest, manifest_dirty)) {
                        ++res.shaderpacks_added;
                    } else {
                        ++res.mods_failed;
                    }
                }
            }
        }
    }

    if (manifest_dirty) {
        mods::ModPlatform::SaveContentManifest(instance_game_dir, local_manifest);
    }

    // 4. Configs: NEVER override existing user configs unless explicitly chosen in override_config_paths!
    std::unordered_set<std::string> override_low;
    for (const auto& op : override_config_paths) {
        override_low.insert(Lower(NormalizeRelPath(op)));
    }

    const auto cfg_specs = CollectPullConfigSpecs(j, full_instance_mode ? full_j : json::object());
    for (size_t i = 0; i < cfg_specs.size(); ++i) {
        if (cancel_flag.load()) {
            res.error = "Sync cancelled.";
            return res;
        }
        const auto& cs = cfg_specs[i];
        const std::string low_rel = Lower(cs.rel_path);
        const auto dst = instance_game_dir / std::filesystem::path(cs.rel_path);
        const bool exists_locally = std::filesystem::exists(dst, ec);
        const bool user_requested = override_low.count(low_rel) > 0;

        if (exists_locally) {
            if (!user_requested) continue; // Strict protection: keep user's local config!
        } else {
            const bool allow_initial = install_missing_sync_configs && cs.category == "gameplay";
            if (!user_requested && !allow_initial) continue;
        }

        if (exists_locally && !cs.sha1.empty()) {
            if (auto local_h = crypto::Sha1FileHex(dst); local_h && Lower(*local_h) == cs.sha1) {
                continue;
            }
        }

        int pct = 78 + static_cast<int>((i * 20) / std::max<size_t>(1, cfg_specs.size()));
        if (on_status) on_status("Applying config " + cs.rel_path + "...", pct);

        std::string cbody;
        int cstat = 0;
        std::string cerr;
        if (FetchRawFromGitHub(owner, repo, branch, cs.repo_path, optional_token, cbody, cstat, cerr)) {
            std::filesystem::create_directories(dst.parent_path(), ec);
            std::ofstream ofs(dst, std::ios::binary | std::ios::trunc);
            if (ofs) {
                ofs.write(cbody.data(), static_cast<std::streamsize>(cbody.size()));
                ++res.configs_updated;
            }
        }
    }

    SyncStateData next_state;
    next_state.last_manifest_hash = remote_hash;
    next_state.last_local_fingerprint = ComputeLocalSyncFingerprint(instance_game_dir);
    next_state.managed_mod_files = std::move(new_managed_files);
    next_state.known_share_mods = std::move(next_known_mods);
    next_state.known_share_rpacks = std::move(next_known_rpacks);
    next_state.known_share_shaders = std::move(next_known_shaders);
    SaveSyncState(instance_game_dir, next_state);

    if (on_status) on_status("Synced with origin!", 100);
    res.ok = true;
    res.manifest_hash = remote_hash;
    return res;
}

GitHubOriginPreview GitHubSyncManager::PreviewOriginForImport(const std::string& origin_url,
                                                              const std::string& optional_token) {
    GitHubOriginPreview out;
    std::string owner, repo, branch;
    if (!ParseOriginUrl(origin_url, owner, repo, branch)) {
        out.error = "Enter a valid GitHub repository URL (e.g. https://github.com/user/repo or user/repo).";
        return out;
    }
    out.origin_url = NormalizeOriginUrl(owner, repo);
    out.branch = branch;

    auto try_fetch_manifests = [&](const std::string& br, std::string& full_body, std::string& sync_body, std::string& last_err) {
        int fstat = 0, sstat = 0;
        std::string ferr, serr;
        bool has_f = FetchRawFromGitHub(owner, repo, br, "blaze-instance.json", optional_token, full_body, fstat, ferr);
        bool has_s = FetchRawFromGitHub(owner, repo, br, "blaze-sync.json", optional_token, sync_body, sstat, serr);
        if (!has_f) full_body.clear();
        if (!has_s) sync_body.clear();
        last_err = !serr.empty() ? serr : ferr;
        return has_f || has_s;
    };

    std::string full_body, sync_body, last_err;
    if (!try_fetch_manifests(branch, full_body, sync_body, last_err) && branch == "main") {
        if (try_fetch_manifests("master", full_body, sync_body, last_err)) {
            branch = "master";
            out.branch = branch;
        }
    }

    if (full_body.empty() && sync_body.empty()) {
        out.error = "No Blaze manifest (blaze-instance.json or blaze-sync.json) found in " + owner + "/" + repo +
                    ". If this is a private repository, sign in to GitHub first.";
        return out;
    }

    auto fill_meta = [&](const json& j) {
        if (out.instance_name.empty()) out.instance_name = j.value("instance_name", repo);
        if (out.mc_version.empty()) out.mc_version = j.value("mc_version", "");
        if (out.loader.empty()) out.loader = j.value("loader", "Vanilla");
        if (out.loader_version.empty()) out.loader_version = j.value("loader_version", "");
        if (out.message.empty()) out.message = j.value("message", "");
    };

    if (!full_body.empty()) {
        try {
            auto fj = json::parse(full_body);
            if (fj.is_object()) {
                out.has_full_manifest = true;
                fill_meta(fj);
                if (fj.contains("mods") && fj["mods"].is_array()) out.full_mod_count = static_cast<int>(fj["mods"].size());
                if (fj.contains("resourcepacks") && fj["resourcepacks"].is_array()) out.resourcepack_count = static_cast<int>(fj["resourcepacks"].size());
                if (fj.contains("shaderpacks") && fj["shaderpacks"].is_array()) out.shaderpack_count = static_cast<int>(fj["shaderpacks"].size());
                if (fj.contains("configs") && fj["configs"].is_array()) out.full_config_count = static_cast<int>(fj["configs"].size());
            }
        } catch (...) {
        }
    }

    if (!sync_body.empty()) {
        try {
            auto sj = json::parse(sync_body);
            if (sj.is_object()) {
                out.has_sync_manifest = true;
                fill_meta(sj);
                if (sj.contains("mods") && sj["mods"].is_array()) out.sync_mod_count = static_cast<int>(sj["mods"].size());
                if (sj.contains("configs") && sj["configs"].is_array()) out.sync_config_count = static_cast<int>(sj["configs"].size());
            }
        } catch (...) {
        }
    }

    out.ok = (out.has_full_manifest || out.has_sync_manifest);
    if (!out.ok) out.error = "Manifest files in this repository could not be parsed.";
    return out;
}

SyncImportResult GitHubSyncManager::ImportNewInstanceFromOrigin(const Instance& inst,
                                                                const std::filesystem::path& instance_game_dir,
                                                                const std::string& origin_url,
                                                                const std::string& branch_in,
                                                                bool use_full_manifest,
                                                                const std::string& optional_token,
                                                                const std::string& cf_api_key,
                                                                const std::atomic<bool>& cancel_flag,
                                                                SyncStatusCallback on_status) {
    SyncImportResult res;
    std::string owner, repo, parsed_branch;
    if (!ParseOriginUrl(origin_url, owner, repo, parsed_branch)) {
        res.error = "Invalid GitHub origin URL.";
        return res;
    }
    std::string branch = branch_in.empty() ? parsed_branch : branch_in;

    // If user chose Server-Required Only, or if blaze-instance.json doesn't exist, delegate directly to PullFromOrigin
    std::string full_body;
    int fstat = 0;
    std::string ferr;
    const bool has_full = use_full_manifest &&
                          FetchRawFromGitHub(owner, repo, branch, "blaze-instance.json", optional_token, full_body, fstat, ferr);
    if (!has_full) {
        auto pr = PullFromOrigin(inst, instance_game_dir, origin_url, branch, optional_token, cf_api_key, cancel_flag, on_status, {}, true);
        res.ok = pr.ok;
        res.mods_installed = pr.mods_added_or_updated;
        res.resourcepacks_installed = pr.resourcepacks_added;
        res.shaderpacks_installed = pr.shaderpacks_added;
        res.configs_installed = pr.configs_updated;
        res.items_failed = pr.mods_failed;
        res.sync_manifest_hash = pr.manifest_hash;
        res.error = pr.error;
        return res;
    }

    json fj;
    try {
        fj = json::parse(full_body);
        if (!fj.is_object()) {
            res.error = "Malformed blaze-instance.json.";
            return res;
        }
    } catch (...) {
        res.error = "Could not parse blaze-instance.json.";
        return res;
    }

    const std::string loader_low = Lower(inst.loader);
    auto local_manifest = mods::ModPlatform::LoadContentManifest(instance_game_dir);
    bool manifest_dirty = false;

    const auto mods_arr = (fj.contains("mods") && fj["mods"].is_array()) ? fj["mods"] : json::array();
    const auto rp_arr = (fj.contains("resourcepacks") && fj["resourcepacks"].is_array()) ? fj["resourcepacks"] : json::array();
    const auto sp_arr = (fj.contains("shaderpacks") && fj["shaderpacks"].is_array()) ? fj["shaderpacks"] : json::array();
    const auto cfg_arr = (fj.contains("configs") && fj["configs"].is_array()) ? fj["configs"] : json::array();

    const size_t total_dl = std::max<size_t>(1, mods_arr.size() + rp_arr.size() + sp_arr.size() + cfg_arr.size());
    size_t done_dl = 0;

    // 1. Download all mods (server + client mods)
    for (const auto& mj : mods_arr) {
        if (cancel_flag.load()) { res.error = "Import cancelled."; return res; }
        int pct = 10 + static_cast<int>((done_dl++ * 82) / total_dl);
        if (on_status) on_status("Downloading mod " + mj.value("title", mj.value("file_name", "")) + "...", pct);
        if (DownloadTrackedContentItem(mj, "mods", loader_low, instance_game_dir / "mods", cf_api_key, cancel_flag, local_manifest, manifest_dirty)) {
            ++res.mods_installed;
        } else {
            ++res.items_failed;
        }
    }

    // 2. Download all resource packs
    for (const auto& rj : rp_arr) {
        if (cancel_flag.load()) { res.error = "Import cancelled."; return res; }
        int pct = 10 + static_cast<int>((done_dl++ * 82) / total_dl);
        if (on_status) on_status("Downloading resource pack " + rj.value("title", rj.value("file_name", "")) + "...", pct);
        if (DownloadTrackedContentItem(rj, "resourcepacks", "minecraft", instance_game_dir / "resourcepacks", cf_api_key, cancel_flag, local_manifest, manifest_dirty)) {
            ++res.resourcepacks_installed;
        } else {
            ++res.items_failed;
        }
    }

    // 3. Download all shader packs
    for (const auto& sj : sp_arr) {
        if (cancel_flag.load()) { res.error = "Import cancelled."; return res; }
        int pct = 10 + static_cast<int>((done_dl++ * 82) / total_dl);
        if (on_status) on_status("Downloading shader pack " + sj.value("title", sj.value("file_name", "")) + "...", pct);
        if (DownloadTrackedContentItem(sj, "shaderpacks", "iris", instance_game_dir / "shaderpacks", cf_api_key, cancel_flag, local_manifest, manifest_dirty)) {
            ++res.shaderpacks_installed;
        } else {
            ++res.items_failed;
        }
    }

    if (manifest_dirty) {
        mods::ModPlatform::SaveContentManifest(instance_game_dir, local_manifest);
    }

    // 4. Download all initial configs (gameplay configs + share-configs client/shader settings — never options.txt!)
    std::error_code ec;
    for (const auto& cj : cfg_arr) {
        if (cancel_flag.load()) { res.error = "Import cancelled."; return res; }
        if (!cj.is_object()) continue;
        std::string dst_rel = NormalizeRelPath(cj.value("path", ""));
        std::string repo_rel = NormalizeRelPath(cj.value("repo_path", dst_rel));
        std::string low_dst = Lower(dst_rel);
        if (!IsSafeRelPath(low_dst) || !IsSafeRelPath(Lower(repo_rel))) continue;
        const bool safe_init_root =
            low_dst.rfind("config/", 0) == 0 ||
            low_dst.rfind("defaultconfigs/", 0) == 0 ||
            low_dst.rfind("kubejs/", 0) == 0 ||
            low_dst.rfind("scripts/", 0) == 0 ||
            (low_dst.rfind("shaderpacks/", 0) == 0 && low_dst.size() > 4 && low_dst.compare(low_dst.size() - 4, 4, ".txt") == 0);
        if (!safe_init_root) continue;

        int pct = 10 + static_cast<int>((done_dl++ * 82) / total_dl);
        if (on_status) on_status("Installing " + dst_rel + "...", pct);

        std::string cbody;
        int cstat = 0;
        std::string cerr;
        if (FetchRawFromGitHub(owner, repo, branch, repo_rel, optional_token, cbody, cstat, cerr)) {
            const auto dst = instance_game_dir / std::filesystem::path(dst_rel);
            std::filesystem::create_directories(dst.parent_path(), ec);
            std::ofstream ofs(dst, std::ios::binary | std::ios::trunc);
            if (ofs) {
                ofs.write(cbody.data(), static_cast<std::streamsize>(cbody.size()));
                ++res.configs_installed;
            }
        }
    }

    // 5. Record ongoing sync baseline so future updates detect changes in either manifest and never overwrite user configs!
    std::string sync_body;
    int sstat = 0;
    std::string serr;
    const bool has_sync = FetchRawFromGitHub(owner, repo, branch, "blaze-sync.json", optional_token, sync_body, sstat, serr);
    if (!has_sync) sync_body.clear();

    SyncStateData st;
    st.last_manifest_hash = CombineManifestHashes(sync_body, full_body);
    st.last_local_fingerprint = ComputeLocalSyncFingerprint(instance_game_dir);
    if (has_sync) {
        try {
            auto sj = json::parse(sync_body);
            if (sj.contains("mods") && sj["mods"].is_array()) {
                for (const auto& m : sj["mods"]) {
                    if (m.is_object()) {
                        std::string fn = m.value("file_name", "");
                        if (!fn.empty()) st.managed_mod_files.push_back(std::move(fn));
                    }
                }
            }
        } catch (...) {
        }
    }
    for (const auto& m : mods_arr) {
        if (m.is_object()) {
            std::string fn = m.value("file_name", "");
            if (!fn.empty()) st.known_share_mods.push_back(std::move(fn));
        }
    }
    for (const auto& r : rp_arr) {
        if (r.is_object()) {
            std::string fn = r.value("file_name", "");
            if (!fn.empty()) st.known_share_rpacks.push_back(std::move(fn));
        }
    }
    for (const auto& s : sp_arr) {
        if (s.is_object()) {
            std::string fn = s.value("file_name", "");
            if (!fn.empty()) st.known_share_shaders.push_back(std::move(fn));
        }
    }
    SaveSyncState(instance_game_dir, st);
    res.sync_manifest_hash = st.last_manifest_hash;

    if (on_status) on_status("Instance imported cleanly!", 100);
    res.ok = true;
    return res;
}

} // namespace blaze::instances
