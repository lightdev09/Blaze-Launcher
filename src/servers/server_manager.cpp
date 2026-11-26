#include "servers/server_manager.h"
#include "core/crypto.h"
#include "core/http_client.h"
#include "core/paths.h"

#include <nlohmann/json.hpp>

#include <algorithm>
#include <cctype>
#include <fstream>
#include <map>
#include <sstream>

namespace blaze::servers {

namespace {

using json = nlohmann::json;

std::filesystem::path ServersRootDir() {
    auto d = paths::DataDir() / "servers";
    std::error_code ec;
    std::filesystem::create_directories(d, ec);
    return d;
}

std::filesystem::path ServersIndexFile() {
    return ServersRootDir() / "servers.json";
}

std::string Lower(std::string s) {
    for (char& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

std::string MakeSlug(const std::string& name) {
    std::string slug;
    for (unsigned char c : name) {
        if (std::isalnum(c)) {
            slug.push_back(static_cast<char>(std::tolower(c)));
        } else if (c == ' ' || c == '-' || c == '_') {
            if (!slug.empty() && slug.back() != '-') slug.push_back('-');
        }
    }
    while (!slug.empty() && slug.back() == '-') slug.pop_back();
    if (slug.empty()) slug = "mc-server";
    return slug;
}

void InferJavaRequirement(const std::string& mc_version, int& out_major, std::string& out_comp) {
    out_major = 21;
    out_comp = "java-runtime-delta";
    try {
        size_t dot = mc_version.find('.');
        if (dot != std::string::npos) {
            int first = std::stoi(mc_version.substr(0, dot));
            if (first >= 26) {
                out_major = 25;
                out_comp = "java-runtime-epsilon";
                return;
            }
            if (first == 1) {
                std::string rest = mc_version.substr(dot + 1);
                int minor = std::stoi(rest);
                if (minor >= 21) {
                    out_major = 21;
                    out_comp = "java-runtime-delta";
                } else if (minor == 20) {
                    size_t dot2 = rest.find('.');
                    int patch = (dot2 != std::string::npos) ? std::stoi(rest.substr(dot2 + 1)) : 0;
                    if (patch >= 5) {
                        out_major = 21;
                        out_comp = "java-runtime-delta";
                    } else {
                        out_major = 17;
                        out_comp = "java-runtime-gamma";
                    }
                } else if (minor >= 17) {
                    out_major = 17;
                    out_comp = "java-runtime-gamma";
                } else {
                    out_major = 8;
                    out_comp = "jre-legacy";
                }
            }
        }
    } catch (...) {}
}

} // namespace

void ServerManager::Load() {
    servers_.clear();
    selected_id_.clear();

    std::ifstream ifs(ServersIndexFile());
    if (!ifs) return;

    try {
        json j;
        ifs >> j;
        selected_id_ = j.value("selected_id", "");
        if (j.contains("servers") && j["servers"].is_array()) {
            for (const auto& it : j["servers"]) {
                ServerInstance s;
                s.id = it.value("id", "");
                s.name = it.value("name", "Local Server");
                s.platform = it.value("platform", "Paper");
                s.mc_version = it.value("mc_version", "1.21.4");
                s.ram_mb = std::clamp(it.value("ram_mb", 4096), 1024, 32768);
                s.port = std::clamp(it.value("port", 25565), 1024, 65535);
                s.motd = it.value("motd", "A Blaze Launcher Server");
                s.max_players = std::clamp(it.value("max_players", 20), 1, 1000);
                s.gamemode = it.value("gamemode", "survival");
                s.difficulty = it.value("difficulty", "normal");
                s.online_mode = it.value("online_mode", true);
                s.eula_accepted = it.value("eula_accepted", true);
                if (!s.id.empty()) {
                    servers_.push_back(std::move(s));
                }
            }
        }
        if (selected_id_.empty() && !servers_.empty()) {
            selected_id_ = servers_.front().id;
        }
    } catch (...) {
        servers_.clear();
    }
}

void ServerManager::Save() const {
    json arr = json::array();
    for (const auto& s : servers_) {
        arr.push_back({
            {"id", s.id},
            {"name", s.name},
            {"platform", s.platform},
            {"mc_version", s.mc_version},
            {"ram_mb", s.ram_mb},
            {"port", s.port},
            {"motd", s.motd},
            {"max_players", s.max_players},
            {"gamemode", s.gamemode},
            {"difficulty", s.difficulty},
            {"online_mode", s.online_mode},
            {"eula_accepted", s.eula_accepted}
        });
    }
    json root = {
        {"selected_id", selected_id_},
        {"servers", arr}
    };
    std::ofstream ofs(ServersIndexFile(), std::ios::trunc);
    if (ofs) ofs << root.dump(2);
}

void ServerManager::SetSelectedServerId(const std::string& id) {
    if (!FindById(id)) return;
    selected_id_ = id;
    Save();
}

ServerInstance* ServerManager::SelectedServer() {
    if (auto* s = FindById(selected_id_)) return s;
    return servers_.empty() ? nullptr : &servers_.front();
}

const ServerInstance* ServerManager::SelectedServer() const {
    if (const auto* s = FindById(selected_id_)) return s;
    return servers_.empty() ? nullptr : &servers_.front();
}

ServerInstance* ServerManager::FindById(const std::string& id) {
    for (auto& s : servers_) {
        if (s.id == id) return &s;
    }
    return nullptr;
}

const ServerInstance* ServerManager::FindById(const std::string& id) const {
    for (const auto& s : servers_) {
        if (s.id == id) return &s;
    }
    return nullptr;
}

ServerInstance& ServerManager::CreateServer(const std::string& name,
                                            const std::string& platform,
                                            const std::string& mc_version,
                                            int ram_mb,
                                            int port,
                                            bool eula_accepted) {
    std::string base = MakeSlug(name);
    std::string id = base;
    int suffix = 2;
    while (FindById(id) != nullptr) {
        id = base + "-" + std::to_string(suffix++);
    }

    ServerInstance srv;
    srv.id = id;
    srv.name = name.empty() ? (platform + " " + mc_version + " Server") : name;
    srv.platform = platform.empty() ? "Vanilla" : platform;
    srv.mc_version = mc_version.empty() ? "1.21.4" : mc_version;
    srv.ram_mb = std::clamp(ram_mb, 1024, 32768);
    srv.port = std::clamp(port, 1024, 65535);
    srv.eula_accepted = eula_accepted;
    srv.motd = srv.name + " - Powered by Blaze Launcher";

    std::error_code ec;
    auto dir = ServerDir(srv);
    std::filesystem::create_directories(dir, ec);
    if (Lower(srv.platform) == "fabric") {
        std::filesystem::create_directories(dir / "mods", ec);
    } else if (Lower(srv.platform) == "paper" || Lower(srv.platform) == "purpur") {
        std::filesystem::create_directories(dir / "plugins", ec);
    }

    WriteConfigFiles(srv);
    servers_.push_back(std::move(srv));
    selected_id_ = servers_.back().id;
    Save();
    return servers_.back();
}

bool ServerManager::DeleteServer(const std::string& id) {
    auto it = std::find_if(servers_.begin(), servers_.end(), [&](const ServerInstance& s) { return s.id == id; });
    if (it == servers_.end()) return false;
    std::error_code ec;
    std::filesystem::remove_all(ServerDir(*it), ec);
    servers_.erase(it);
    if (selected_id_ == id) {
        selected_id_ = servers_.empty() ? "" : servers_.front().id;
    }
    Save();
    return true;
}

std::filesystem::path ServerManager::ServerDir(const ServerInstance& srv) const {
    return ServersRootDir() / srv.id;
}

void ServerManager::WriteConfigFiles(const ServerInstance& srv) const {
    auto dir = ServerDir(srv);
    std::error_code ec;
    std::filesystem::create_directories(dir, ec);

    // 1. eula.txt
    {
        std::ofstream eula_ofs(dir / "eula.txt", std::ios::trunc);
        if (eula_ofs) {
            eula_ofs << "# Managed by Blaze Launcher (https://aka.ms/MinecraftEULA)\n";
            eula_ofs << "eula=" << (srv.eula_accepted ? "true" : "false") << "\n";
        }
    }

    // 2. server.properties (preserve any existing custom lines while updating managed keys)
    auto props_path = dir / "server.properties";
    std::vector<std::string> existing_lines;
    if (std::ifstream pifs(props_path); pifs) {
        std::string line;
        while (std::getline(pifs, line)) {
            if (!line.empty() && line.back() == '\r') line.pop_back();
            existing_lines.push_back(line);
        }
    }

    std::map<std::string, std::string> overrides = {
        {"server-port", std::to_string(srv.port)},
        {"query.port", std::to_string(srv.port)},
        {"motd", srv.motd},
        {"max-players", std::to_string(srv.max_players)},
        {"gamemode", Lower(srv.gamemode)},
        {"difficulty", Lower(srv.difficulty)},
        {"online-mode", srv.online_mode ? "true" : "false"}
    };

    std::ofstream pofs(props_path, std::ios::trunc);
    if (!pofs) return;

    for (const auto& line : existing_lines) {
        if (line.empty() || line.front() == '#') {
            pofs << line << "\n";
            continue;
        }
        size_t eq = line.find('=');
        if (eq == std::string::npos) {
            pofs << line << "\n";
            continue;
        }
        std::string key = line.substr(0, eq);
        auto it = overrides.find(key);
        if (it != overrides.end()) {
            pofs << key << "=" << it->second << "\n";
            overrides.erase(it);
        } else {
            pofs << line << "\n";
        }
    }

    for (const auto& [k, v] : overrides) {
        pofs << k << "=" << v << "\n";
    }
}

bool ServerManager::EnsureServerJar(const ServerInstance& srv,
                                    const std::filesystem::path& srv_dir,
                                    const mojang::VersionManifest& manifest,
                                    ServerStatusCallback on_status,
                                    const std::atomic<bool>& cancel_flag,
                                    int& out_required_java_major,
                                    std::string& out_java_component,
                                    std::string& out_error) {
    InferJavaRequirement(srv.mc_version, out_required_java_major, out_java_component);

    auto jar_path = srv_dir / "server.jar";
    std::error_code ec;
    if (std::filesystem::exists(jar_path, ec) && std::filesystem::file_size(jar_path, ec) > 1024) {
        return true;
    }

    std::string plat = Lower(srv.platform);

    // 1. VANILLA SERVER
    if (plat == "vanilla") {
        if (on_status) on_status("Fetching Mojang Vanilla server metadata for " + srv.mc_version + "...");
        std::string vjson_url;
        if (const auto* sum = manifest.Find(srv.mc_version)) {
            vjson_url = sum->url;
        }
        auto cached_vjson = paths::VersionsDir() / srv.mc_version / (srv.mc_version + ".json");
        if (!std::filesystem::exists(cached_vjson, ec)) {
            if (vjson_url.empty()) {
                out_error = "Minecraft version " + srv.mc_version + " was not found in Mojang's manifest.";
                return false;
            }
            if (!http::Client::DownloadFile(vjson_url, cached_vjson, out_error, nullptr, &cancel_flag)) {
                return false;
            }
        }

        std::ifstream ifs(cached_vjson);
        if (!ifs) {
            out_error = "Could not open Mojang version JSON for " + srv.mc_version;
            return false;
        }
        std::string srv_url;
        try {
            json vj;
            ifs >> vj;
            if (vj.contains("javaVersion") && vj["javaVersion"].is_object()) {
                out_required_java_major = vj["javaVersion"].value("majorVersion", out_required_java_major);
                out_java_component = vj["javaVersion"].value("component", out_java_component);
            }
            if (vj.contains("downloads") && vj["downloads"].contains("server")) {
                srv_url = vj["downloads"]["server"].value("url", "");
            }
        } catch (const std::exception& e) {
            out_error = std::string("Invalid Mojang version JSON: ") + e.what();
            return false;
        }

        if (srv_url.empty()) {
            out_error = "Mojang does not publish a standalone server JAR for version " + srv.mc_version + ".";
            return false;
        }

        if (on_status) on_status("Downloading official Vanilla server.jar (" + srv.mc_version + ")...");
        return http::Client::DownloadFile(srv_url, jar_path, out_error, nullptr, &cancel_flag);
    }

    // 2. FABRIC SERVER (Direct executable server launcher JAR from Fabric Meta v2)
    if (plat == "fabric") {
        if (on_status) on_status("Resolving latest Fabric server loader & installer for " + srv.mc_version + "...");
        auto ldr_resp = http::Client::Get(
            "https://meta.fabricmc.net/v2/versions/loader/" + http::Client::UrlEncode(srv.mc_version));
        auto inst_resp = http::Client::Get("https://meta.fabricmc.net/v2/versions/installer");
        if (!ldr_resp.Ok() || !inst_resp.Ok()) {
            out_error = "Failed to query Fabric Meta API for Minecraft " + srv.mc_version + ".";
            return false;
        }

        std::string loader_ver;
        std::string installer_ver;
        try {
            auto lj = json::parse(ldr_resp.body);
            if (lj.is_array() && !lj.empty() && lj[0].contains("loader")) {
                loader_ver = lj[0]["loader"].value("version", "");
            }
            auto ij = json::parse(inst_resp.body);
            if (ij.is_array() && !ij.empty()) {
                installer_ver = ij[0].value("version", "");
            }
        } catch (...) {}

        if (loader_ver.empty() || installer_ver.empty()) {
            out_error = "Fabric does not support Minecraft " + srv.mc_version + " yet (try Vanilla or an earlier release).";
            return false;
        }

        std::string jar_url = "https://meta.fabricmc.net/v2/versions/loader/" +
                              http::Client::UrlEncode(srv.mc_version) + "/" +
                              http::Client::UrlEncode(loader_ver) + "/" +
                              http::Client::UrlEncode(installer_ver) + "/server/jar";

        if (on_status) on_status("Downloading Fabric Server Launcher JAR (" + loader_ver + ")...");
        return http::Client::DownloadFile(jar_url, jar_path, out_error, nullptr, &cancel_flag);
    }

    // 3. PAPER SERVER (PaperMC API v2)
    if (plat == "paper") {
        if (on_status) on_status("Querying PaperMC builds for Minecraft " + srv.mc_version + "...");
        auto b_resp = http::Client::Get(
            "https://api.papermc.io/v2/projects/paper/versions/" + http::Client::UrlEncode(srv.mc_version) + "/builds");
        if (!b_resp.Ok()) {
            out_error = "PaperMC does not have builds for Minecraft " + srv.mc_version +
                        " yet (Paper usually supports stable 1.21.x / latest releases once ported; try Vanilla or Fabric for brand-new drops).";
            return false;
        }

        int build_num = 0;
        std::string dl_name;
        try {
            auto bj = json::parse(b_resp.body);
            if (bj.contains("builds") && bj["builds"].is_array() && !bj["builds"].empty()) {
                const auto& latest = bj["builds"].back();
                build_num = latest.value("build", 0);
                if (latest.contains("downloads") && latest["downloads"].contains("application")) {
                    dl_name = latest["downloads"]["application"].value("name", "");
                }
            }
        } catch (...) {}

        if (build_num <= 0 || dl_name.empty()) {
            out_error = "No downloadable PaperMC build found for " + srv.mc_version + ".";
            return false;
        }

        std::string jar_url = "https://api.papermc.io/v2/projects/paper/versions/" +
                              http::Client::UrlEncode(srv.mc_version) + "/builds/" +
                              std::to_string(build_num) + "/downloads/" +
                              http::Client::UrlEncode(dl_name);

        if (on_status) on_status("Downloading Paper build #" + std::to_string(build_num) + "...");
        return http::Client::DownloadFile(jar_url, jar_path, out_error, nullptr, &cancel_flag);
    }

    // 4. PURPUR SERVER (PurpurMC API v2)
    if (plat == "purpur") {
        std::string jar_url = "https://api.purpurmc.org/v2/purpur/" +
                              http::Client::UrlEncode(srv.mc_version) + "/latest/download";
        if (on_status) on_status("Downloading Purpur server JAR for " + srv.mc_version + "...");
        if (!http::Client::DownloadFile(jar_url, jar_path, out_error, nullptr, &cancel_flag)) {
            out_error = "Purpur does not have a build for Minecraft " + srv.mc_version + " yet.";
            return false;
        }
        return true;
    }

    out_error = "Unknown server platform: " + srv.platform;
    return false;
}

} // namespace blaze::servers
