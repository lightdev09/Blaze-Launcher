#include "servers/server_manager.h"
#include "core/crypto.h"
#include "core/http_client.h"
#include "core/paths.h"
#include "core/process.h"
#include "core/zip_util.h"
#include "mods/mod_platform.h"
#include "mojang/loader_installer.h"

#include <nlohmann/json.hpp>

#include <algorithm>
#include <array>
#include <cctype>
#include <chrono>
#include <ctime>
#include <fstream>
#include <iomanip>
#include <map>
#include <regex>
#include <set>
#include <sstream>
#include <unordered_map>
#include <unordered_set>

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

std::string Trim(const std::string& s) {
    size_t b = 0;
    while (b < s.size() && std::isspace(static_cast<unsigned char>(s[b]))) ++b;
    size_t e = s.size();
    while (e > b && std::isspace(static_cast<unsigned char>(s[e - 1]))) --e;
    return s.substr(b, e - b);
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

std::vector<std::string> SplitArgsString(const std::string& raw) {
    std::vector<std::string> out;
    std::string cur;
    bool in_quotes = false;
    char quote_char = 0;
    for (size_t i = 0; i < raw.size(); ++i) {
        char c = raw[i];
        if (in_quotes) {
            if (c == quote_char) {
                in_quotes = false;
            } else {
                cur.push_back(c);
            }
        } else {
            if (c == '"' || c == '\'') {
                in_quotes = true;
                quote_char = c;
            } else if (std::isspace(static_cast<unsigned char>(c))) {
                if (!cur.empty()) {
                    out.push_back(cur);
                    cur.clear();
                }
            } else {
                cur.push_back(c);
            }
        }
    }
    if (!cur.empty()) out.push_back(cur);
    return out;
}

void InferJavaRequirementFromVersion(const std::string& mc_version, int& out_major, std::string& out_comp) {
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

std::string NormalizeForgeFullVersion(const std::string& mc_version, const std::string& loader_ver) {
    std::string prefix = mc_version + "-";
    if (loader_ver.rfind(prefix, 0) == 0) return loader_ver;
    return prefix + loader_ver;
}

std::string NormalizeNeoForgeCoordVersion(const std::string& mc_version, const std::string& loader_ver) {
    if (mc_version == "1.20.1") {
        std::string prefix = "1.20.1-";
        if (loader_ver.rfind(prefix, 0) == 0) return loader_ver;
        return prefix + loader_ver;
    }
    return loader_ver;
}

// Finds modern Forge/NeoForge @libraries/.../win_args.txt (or unix_args.txt fallback) inside srv_dir
std::string FindForgeStyleArgsFile(const std::filesystem::path& srv_dir, bool prefer_neoforge) {
    std::error_code ec;
    const char* subpaths[2] = {
        prefer_neoforge ? "libraries/net/neoforged/neoforge" : "libraries/net/minecraftforge/forge",
        prefer_neoforge ? "libraries/net/neoforged/forge" : "libraries/net/neoforged/neoforge"
    };
    for (const char* sub : subpaths) {
        auto root = srv_dir / sub;
        if (!std::filesystem::exists(root, ec) || !std::filesystem::is_directory(root, ec)) continue;
        std::filesystem::path best_args;
        std::filesystem::file_time_type best_time{};
        for (const auto& entry : std::filesystem::recursive_directory_iterator(
                 root, std::filesystem::directory_options::skip_permission_denied, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            std::string fn = Lower(entry.path().filename().string());
#ifdef _WIN32
            if (fn != "win_args.txt") continue;
#else
            if (fn != "unix_args.txt") continue;
#endif
            auto ft = entry.last_write_time(ec);
            if (best_args.empty() || ft > best_time) {
                best_args = entry.path();
                best_time = ft;
            }
        }
        if (!best_args.empty()) {
            auto rel = std::filesystem::relative(best_args, srv_dir, ec);
            if (!ec) return rel.generic_string();
        }
    }
    return {};
}

// Finds legacy Forge <= 1.16.5 executable server JAR (e.g. forge-1.16.5-36.2.42.jar) in srv_dir
std::string FindLegacyForgeJar(const std::filesystem::path& srv_dir) {
    std::error_code ec;
    if (!std::filesystem::exists(srv_dir, ec)) return {};
    for (const auto& entry : std::filesystem::directory_iterator(srv_dir, ec)) {
        if (!entry.is_regular_file(ec)) continue;
        std::string fn = entry.path().filename().string();
        std::string low = Lower(fn);
        if (low.rfind("forge-", 0) == 0 && low.size() > 4 && low.substr(low.size() - 4) == ".jar" &&
            low.find("installer") == std::string::npos && low.find("minecraft_server") == std::string::npos) {
            return fn;
        }
    }
    return {};
}

std::string ExtractXmlTag(const std::string& xml, const std::string& tag) {
    std::string open = "<" + tag + ">";
    std::string close = "</" + tag + ">";
    size_t b = xml.find(open);
    if (b == std::string::npos) return {};
    b += open.size();
    size_t e = xml.find(close, b);
    if (e == std::string::npos) return {};
    return Trim(xml.substr(b, e - b));
}

// Simple TOML key-value helper for mods.toml / neoforge.mods.toml
struct ParsedModsToml {
    std::string mod_id;
    std::string display_name;
    std::string version;
    bool client_only = false;
    std::string client_reason;
};

ParsedModsToml ParseForgeNeoModsToml(const std::string& toml) {
    ParsedModsToml res;
    std::istringstream iss(toml);
    std::string line;
    std::string current_section;
    bool in_first_mod = false;
    bool saw_first_mod = false;
    bool dep_is_mc_or_loader = false;
    bool dep_mandatory = true;
    std::string dep_side;

    auto flush_dep = [&]() {
        if (dep_is_mc_or_loader && dep_mandatory && Lower(dep_side) == "client") {
            res.client_only = true;
            res.client_reason = "mods.toml: side=\"CLIENT\"";
        }
        dep_is_mc_or_loader = false;
        dep_mandatory = true;
        dep_side.clear();
    };

    auto strip_quotes = [](std::string v) {
        v = Trim(v);
        // strip trailing inline comment outside quotes
        if (!v.empty() && (v.front() == '"' || v.front() == '\'')) {
            char q = v.front();
            size_t end = v.find(q, 1);
            if (end != std::string::npos) return v.substr(1, end - 1);
        }
        size_t hash = v.find('#');
        if (hash != std::string::npos) v = Trim(v.substr(0, hash));
        return v;
    };

    while (std::getline(iss, line)) {
        std::string t = Trim(line);
        if (t.empty() || t[0] == '#') continue;

        if (t.front() == '[') {
            if (current_section.rfind("[[dependencies", 0) == 0) flush_dep();
            current_section = Lower(t);
            if (current_section == "[[mods]]") {
                if (!saw_first_mod) {
                    in_first_mod = true;
                    saw_first_mod = true;
                } else {
                    in_first_mod = false;
                }
            } else {
                in_first_mod = false;
            }
            continue;
        }

        size_t eq = t.find('=');
        if (eq == std::string::npos) continue;
        std::string key = Lower(Trim(t.substr(0, eq)));
        std::string val = strip_quotes(t.substr(eq + 1));

        if (key == "clientsideonly" && Lower(val) == "true") {
            res.client_only = true;
            res.client_reason = "mods.toml: clientSideOnly=true";
        }

        if (in_first_mod) {
            if (key == "modid" && res.mod_id.empty()) res.mod_id = val;
            else if (key == "displayname" && res.display_name.empty()) res.display_name = val;
            else if (key == "version" && res.version.empty() && val.find("${") == std::string::npos) res.version = val;
        } else if (current_section.rfind("[[dependencies", 0) == 0) {
            if (key == "modid") {
                std::string lv = Lower(val);
                if (lv == "minecraft" || lv == "forge" || lv == "neoforge") dep_is_mc_or_loader = true;
            } else if (key == "mandatory" || key == "type") {
                std::string lv = Lower(val);
                if (lv == "false" || lv == "optional") dep_mandatory = false;
            } else if (key == "side") {
                dep_side = val;
            }
        }
    }
    if (current_section.rfind("[[dependencies", 0) == 0) flush_dep();
    return res;
}

// Curated set of pure client-only mod IDs / filename stems (catches Forge/NeoForge mods that only use @Mod(dist = Dist.CLIENT))
const std::unordered_set<std::string>& KnownClientOnlyModIds() {
    static const std::unordered_set<std::string> kIds = {
        "sodium", "embeddium", "rubidium", "magnesium", "chlorine",
        "iris", "oculus", "optifine", "optifabric",
        "indium", "reeses-sodium-options", "reeses_sodium_options", "sodium-extra", "sodium_extra",
        "sodiumoptionsapi", "embeddium_extra", "rubidium_extra", "textrue_embeddium_options",
        "entityculling", "entity_model_features", "entity_texture_features", "emf", "etf",
        "immediatelyfast", "lambdynlights", "lambdynamiclights", "dynamiclights",
        "modmenu", "replaymod", "flashback",
        "sound_physics_remastered", "ambientsounds", "presencefootsteps", "visuality",
        "fallingleaves", "falling_leaves", "particular", "subtle_effects", "effective",
        "firstperson", "firstpersonmod", "notenoughanimations", "skinlayers3d", "3dskinlayers",
        "capes", "waveycapes", "essential", "e4mc_minecraft", "e4mc", "world-host", "world_host",
        "bobby", "farsight", "zoomify", "ok_zoomer", "okzoomer", "wi_zoom", "logical_zoom",
        "controlling", "searchables", "mousetweaks", "betterf3", "blur", "blurplus",
        "cherishedworlds", "continuity", "cullleaves", "moreculling", "dynamic_fps", "dynamicfps",
        "polytone", "animatica", "citresewn", "colormatic", "enhancedblockentities", "ebe",
        "fabrishot", "fancymenu", "drippyloadingscreen", "melody",
        "legendarytooltips", "prism", "chat_heads", "eatinganimationid", "eatinganimation",
        "held-item-info", "status-effect-bars", "pickupnotifier", "raised", "smoothboot",
        "borderlessmining", "cubes-without-borders", "fullscreenwindowed", "fastquit",
        "make_bubbles_pop", "modelfix", "itemphysiclite", "betterthirdperson", "cameraoverhaul",
        "freelook", "shulkerboxtooltip", "appleskin_client", "xaerominimap", "xaeroworldmap",
        "equipmentcompare", "advancementplaques", "itemborders", "highlight", "lightoverlay",
        "minihud", "litematica", "tweakeroo", "itemscroller", "malilib",
        "mainmenucredits", "packmenu", "custommainmenu", "resourceloader",
        "irisflw", "oculusflw", "flywheel_client", "badoptimizations", "nvidium", "vulkanmod",
        "c2me_client", "noxesium", "authme", "reauth", "in-game-account-switcher", "ias"
    };
    return kIds;
}

bool MatchesKnownClientOnly(const std::string& mod_id, const std::string& file_name) {
    const auto& ids = KnownClientOnlyModIds();
    std::string id_low = Lower(mod_id);
    if (!id_low.empty()) {
        if (ids.count(id_low) > 0) return true;
        std::string id_dash = id_low;
        std::replace(id_dash.begin(), id_dash.end(), '_', '-');
        if (ids.count(id_dash) > 0) return true;
        std::string id_under = id_low;
        std::replace(id_under.begin(), id_under.end(), '-', '_');
        if (ids.count(id_under) > 0) return true;
    }

    // Filename stem prefix fallback when mod_id wasn't extracted
    std::string fn_low = Lower(file_name);
    if (fn_low.size() > 4 && fn_low.substr(fn_low.size() - 4) == ".jar") {
        fn_low = fn_low.substr(0, fn_low.size() - 4);
    }
    // Check clean token prefix before version separator (-, +, _)
    for (const auto& kid : ids) {
        if (kid.size() < 4) continue;
        if (fn_low == kid ||
            fn_low.rfind(kid + "-", 0) == 0 ||
            fn_low.rfind(kid + "_", 0) == 0 ||
            fn_low.rfind(kid + "+", 0) == 0) {
            return true;
        }
    }
    return false;
}

std::string CurrentUtcTimestampIso() {
    auto now = std::chrono::system_clock::now();
    std::time_t tt = std::chrono::system_clock::to_time_t(now);
    std::tm tm_utc{};
#ifdef _WIN32
    gmtime_s(&tm_utc, &tt);
#else
    gmtime_r(&tt, &tm_utc);
#endif
    std::ostringstream oss;
    oss << std::put_time(&tm_utc, "%Y-%m-%d %H:%M:%S +0000");
    return oss.str();
}

std::string FormatDashedUuid(const std::string& hex32) {
    std::string clean;
    for (char c : hex32) {
        if (std::isxdigit(static_cast<unsigned char>(c))) clean.push_back(static_cast<char>(std::tolower(static_cast<unsigned char>(c))));
    }
    if (clean.size() != 32) return hex32;
    return clean.substr(0, 8) + "-" + clean.substr(8, 4) + "-" +
           clean.substr(12, 4) + "-" + clean.substr(16, 4) + "-" + clean.substr(20, 12);
}

// Deterministic offline-mode UUID (uses SHA-1 hash formatted as UUID v3/v5 fallback when Mojang API is unavailable)
std::string OfflineFallbackUuid(const std::string& username) {
    std::string h = crypto::Sha1Hex("OfflinePlayer:" + username);
    if (h.size() < 32) h.append(32 - h.size(), '0');
    std::string u = h.substr(0, 32);
    // Set version nibble to 3 and variant bits to RFC 4122
    u[12] = '3';
    int v = std::stoi(u.substr(16, 1), nullptr, 16);
    v = (v & 0x3) | 0x8;
    const char* hex = "0123456789abcdef";
    u[16] = hex[v];
    return FormatDashedUuid(u);
}

json ReadJsonArrayFile(const std::filesystem::path& path) {
    std::ifstream ifs(path);
    if (!ifs) return json::array();
    try {
        json j;
        ifs >> j;
        if (j.is_array()) return j;
    } catch (...) {}
    return json::array();
}

bool WriteJsonFile(const std::filesystem::path& path, const json& j, std::string& out_error) {
    std::error_code ec;
    std::filesystem::create_directories(path.parent_path(), ec);
    std::ofstream ofs(path, std::ios::trunc);
    if (!ofs) {
        out_error = "Failed to open file for writing: " + path.string();
        return false;
    }
    ofs << j.dump(2) << "\n";
    return true;
}

} // namespace

bool ServerManager::IsModdedPlatform(const std::string& platform) {
    std::string p = Lower(platform);
    return p == "fabric" || p == "quilt" || p == "forge" || p == "neoforge";
}

bool ServerManager::IsPluginPlatform(const std::string& platform) {
    std::string p = Lower(platform);
    return p == "paper" || p == "purpur";
}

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
                s.loader_version = it.value("loader_version", "");
                s.source_instance_id = it.value("source_instance_id", "");
                s.auto_sync_from_instance = it.value("auto_sync_from_instance", false);
                s.ram_mb = std::clamp(it.value("ram_mb", 4096), 1024, 32768);
                s.port = std::clamp(it.value("port", 25565), 1024, 65535);
                s.ram_allocation_mode = it.value("ram_allocation_mode", "progressive");
                if (s.ram_allocation_mode != "all_in" && s.ram_allocation_mode != "progressive") {
                    s.ram_allocation_mode = "progressive";
                }
                s.jvm_preset = it.value("jvm_preset", "aikar");
                s.custom_jvm_args = it.value("custom_jvm_args", "");

                s.motd = it.value("motd", "A Blaze Launcher Server");
                s.max_players = std::clamp(it.value("max_players", 20), 1, 1000);
                s.gamemode = it.value("gamemode", "survival");
                s.difficulty = it.value("difficulty", "normal");
                s.online_mode = it.value("online_mode", true);
                s.eula_accepted = it.value("eula_accepted", true);

                s.pvp = it.value("pvp", true);
                s.white_list = it.value("white_list", false);
                s.allow_flight = it.value("allow_flight", false);
                s.hardcore = it.value("hardcore", false);
                s.enable_command_block = it.value("enable_command_block", false);
                s.view_distance = std::clamp(it.value("view_distance", 10), 3, 32);
                s.simulation_distance = std::clamp(it.value("simulation_distance", 10), 3, 32);
                s.spawn_protection = std::clamp(it.value("spawn_protection", 16), 0, 256);
                s.level_seed = it.value("level_seed", "");
                s.level_type = it.value("level_type", "minecraft:normal");
                s.enforce_secure_profile = it.value("enforce_secure_profile", true);
                s.resource_pack = it.value("resource_pack", "");

                s.snapshot_auto_mode = it.value("snapshot_auto_mode", "inherit");
                s.snapshot_max_auto = std::clamp(it.value("snapshot_max_auto", 0), 0, 100);
                s.snapshot_backup_jars_mode = it.value("snapshot_backup_jars_mode", "inherit");
                s.snapshot_ignore_mode = it.value("snapshot_ignore_mode", "inherit");
                s.snapshot_ignore_patterns = it.value("snapshot_ignore_patterns", "");

                s.network_mode = it.value("network_mode", "localhost");
                if (s.network_mode != "playit" && s.network_mode != "port_forward" && s.network_mode != "localhost") {
                    s.network_mode = "localhost";
                }
                s.playit_auto_start = it.value("playit_auto_start", false);
                s.playit_tunnel_id = it.value("playit_tunnel_id", "");
                s.playit_public_address = it.value("playit_public_address", "");
                s.playit_voice_tunnel_id = it.value("playit_voice_tunnel_id", "");
                s.playit_voice_address = it.value("playit_voice_address", "");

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
            {"loader_version", s.loader_version},
            {"source_instance_id", s.source_instance_id},
            {"auto_sync_from_instance", s.auto_sync_from_instance},
            {"ram_mb", s.ram_mb},
            {"port", s.port},
            {"ram_allocation_mode", s.ram_allocation_mode},
            {"jvm_preset", s.jvm_preset},
            {"custom_jvm_args", s.custom_jvm_args},
            {"motd", s.motd},
            {"max_players", s.max_players},
            {"gamemode", s.gamemode},
            {"difficulty", s.difficulty},
            {"online_mode", s.online_mode},
            {"eula_accepted", s.eula_accepted},
            {"pvp", s.pvp},
            {"white_list", s.white_list},
            {"allow_flight", s.allow_flight},
            {"hardcore", s.hardcore},
            {"enable_command_block", s.enable_command_block},
            {"view_distance", s.view_distance},
            {"simulation_distance", s.simulation_distance},
            {"spawn_protection", s.spawn_protection},
            {"level_seed", s.level_seed},
            {"level_type", s.level_type},
            {"enforce_secure_profile", s.enforce_secure_profile},
            {"resource_pack", s.resource_pack},
            {"snapshot_auto_mode", s.snapshot_auto_mode},
            {"snapshot_max_auto", s.snapshot_max_auto},
            {"snapshot_backup_jars_mode", s.snapshot_backup_jars_mode},
            {"snapshot_ignore_mode", s.snapshot_ignore_mode},
            {"snapshot_ignore_patterns", s.snapshot_ignore_patterns},
            {"network_mode", s.network_mode},
            {"playit_auto_start", s.playit_auto_start},
            {"playit_tunnel_id", s.playit_tunnel_id},
            {"playit_public_address", s.playit_public_address},
            {"playit_voice_tunnel_id", s.playit_voice_tunnel_id},
            {"playit_voice_address", s.playit_voice_address}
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
                                            bool eula_accepted,
                                            const std::string& loader_version,
                                            const std::string& source_instance_id) {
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
    srv.loader_version = loader_version;
    srv.source_instance_id = source_instance_id;
    srv.ram_mb = std::clamp(ram_mb, 1024, 32768);
    srv.port = std::clamp(port, 1024, 65535);
    srv.eula_accepted = eula_accepted;
    srv.motd = srv.name + " - Powered by Blaze Launcher";

    std::error_code ec;
    auto dir = ServerDir(srv);
    std::filesystem::create_directories(dir, ec);
    if (IsModdedPlatform(srv.platform)) {
        std::filesystem::create_directories(dir / "mods", ec);
    } else if (IsPluginPlatform(srv.platform)) {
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

namespace {

// Encodes UTF-8 string into Java .properties value format:
//   - Real newlines -> \n
//   - Non-ASCII codepoints (such as § U+00A7, ★ U+2605, » U+00BB, etc.) -> \uXXXX so Minecraft's
//     ISO-8859-1 .properties parser always renders colors & ASCII/Unicode symbols cleanly!
std::string EscapeJavaPropertiesValue(const std::string& utf8) {
    std::ostringstream out;
    const size_t n = utf8.size();
    for (size_t i = 0; i < n; ) {
        unsigned char c = static_cast<unsigned char>(utf8[i]);
        if (c == '\r') {
            ++i;
            continue;
        }
        if (c == '\n') {
            out << "\\n";
            ++i;
            continue;
        }
        if (c == '\t') {
            out << "\\t";
            ++i;
            continue;
        }
        if (c < 0x80) {
            out << static_cast<char>(c);
            ++i;
            continue;
        }
        // Decode UTF-8 codepoint
        uint32_t cp = 0;
        size_t adv = 1;
        if ((c & 0xE0) == 0xC0 && i + 1 < n) {
            cp = ((c & 0x1F) << 6) | (static_cast<unsigned char>(utf8[i + 1]) & 0x3F);
            adv = 2;
        } else if ((c & 0xF0) == 0xE0 && i + 2 < n) {
            cp = ((c & 0x0F) << 12) |
                 ((static_cast<unsigned char>(utf8[i + 1]) & 0x3F) << 6) |
                 (static_cast<unsigned char>(utf8[i + 2]) & 0x3F);
            adv = 3;
        } else if ((c & 0xF8) == 0xF0 && i + 3 < n) {
            cp = ((c & 0x07) << 18) |
                 ((static_cast<unsigned char>(utf8[i + 1]) & 0x3F) << 12) |
                 ((static_cast<unsigned char>(utf8[i + 2]) & 0x3F) << 6) |
                 (static_cast<unsigned char>(utf8[i + 3]) & 0x3F);
            adv = 4;
        } else {
            cp = c;
            adv = 1;
        }
        i += adv;
        if (cp <= 0xFFFF) {
            out << "\\u" << std::hex << std::nouppercase << std::setw(4) << std::setfill('0') << cp << std::dec;
        } else {
            // Surrogate pair
            uint32_t v = cp - 0x10000;
            uint32_t hi = 0xD800 | (v >> 10);
            uint32_t lo = 0xDC00 | (v & 0x3FF);
            out << "\\u" << std::hex << std::nouppercase << std::setw(4) << std::setfill('0') << hi
                << "\\u" << std::setw(4) << std::setfill('0') << lo << std::dec;
        }
    }
    return out.str();
}

void AppendUtf8(std::string& out, uint32_t cp) {
    if (cp <= 0x7F) {
        out.push_back(static_cast<char>(cp));
    } else if (cp <= 0x7FF) {
        out.push_back(static_cast<char>(0xC0 | (cp >> 6)));
        out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    } else if (cp <= 0xFFFF) {
        out.push_back(static_cast<char>(0xE0 | (cp >> 12)));
        out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
        out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    } else {
        out.push_back(static_cast<char>(0xF0 | (cp >> 18)));
        out.push_back(static_cast<char>(0x80 | ((cp >> 12) & 0x3F)));
        out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
        out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    }
}

std::string UnescapeJavaPropertiesValue(const std::string& raw) {
    std::string out;
    out.reserve(raw.size());
    for (size_t i = 0; i < raw.size(); ++i) {
        if (raw[i] == '\\' && i + 1 < raw.size()) {
            char nxt = raw[i + 1];
            if (nxt == 'n') { out.push_back('\n'); ++i; continue; }
            if (nxt == 't') { out.push_back('\t'); ++i; continue; }
            if (nxt == 'r') { ++i; continue; }
            if (nxt == ':' || nxt == '=' || nxt == '\\') { out.push_back(nxt); ++i; continue; }
            if (nxt == 'u' && i + 5 < raw.size()) {
                std::string hex4 = raw.substr(i + 2, 4);
                bool ok = true;
                for (char hc : hex4) {
                    if (!std::isxdigit(static_cast<unsigned char>(hc))) { ok = false; break; }
                }
                if (ok) {
                    uint32_t cp = static_cast<uint32_t>(std::stoul(hex4, nullptr, 16));
                    i += 5;
                    // Handle surrogate pair
                    if (cp >= 0xD800 && cp <= 0xDBFF && i + 6 < raw.size() && raw[i + 1] == '\\' && raw[i + 2] == 'u') {
                        std::string hex4b = raw.substr(i + 3, 4);
                        bool okb = true;
                        for (char hc : hex4b) {
                            if (!std::isxdigit(static_cast<unsigned char>(hc))) { okb = false; break; }
                        }
                        if (okb) {
                            uint32_t lo = static_cast<uint32_t>(std::stoul(hex4b, nullptr, 16));
                            if (lo >= 0xDC00 && lo <= 0xDFFF) {
                                cp = 0x10000 + (((cp - 0xD800) << 10) | (lo - 0xDC00));
                                i += 6;
                            }
                        }
                    }
                    AppendUtf8(out, cp);
                    continue;
                }
            }
        }
        out.push_back(raw[i]);
    }
    return out;
}

} // namespace

std::map<std::string, std::string> ServerManager::DefaultServerProperties() {
    return {
        {"accepts-transfers", "false"},
        {"allow-flight", "false"},
        {"allow-nether", "true"},
        {"broadcast-console-to-ops", "true"},
        {"broadcast-rcon-to-ops", "true"},
        {"bug-report-link", ""},
        {"difficulty", "normal"},
        {"enable-command-block", "false"},
        {"enable-jmx-monitoring", "false"},
        {"enable-query", "false"},
        {"enable-rcon", "false"},
        {"enable-status", "true"},
        {"enforce-secure-profile", "true"},
        {"enforce-whitelist", "false"},
        {"entity-broadcast-range-percentage", "100"},
        {"force-gamemode", "false"},
        {"function-permission-level", "2"},
        {"gamemode", "survival"},
        {"generate-structures", "true"},
        {"generator-settings", "{}"},
        {"hardcore", "false"},
        {"hide-online-players", "false"},
        {"initial-disabled-packs", ""},
        {"initial-enabled-packs", "vanilla"},
        {"level-name", "world"},
        {"level-seed", ""},
        {"level-type", "minecraft:normal"},
        {"log-ips", "true"},
        {"max-chained-neighbor-updates", "1000000"},
        {"max-players", "20"},
        {"max-tick-time", "60000"},
        {"max-world-size", "29999984"},
        {"motd", "A Blaze Launcher Server"},
        {"network-compression-threshold", "256"},
        {"online-mode", "true"},
        {"op-permission-level", "4"},
        {"pause-when-empty-seconds", "60"},
        {"player-idle-timeout", "0"},
        {"prevent-proxy-connections", "false"},
        {"pvp", "true"},
        {"query.port", "25565"},
        {"rate-limit", "0"},
        {"rcon.password", ""},
        {"rcon.port", "25575"},
        {"region-file-compression", "deflate"},
        {"require-resource-pack", "false"},
        {"resource-pack", ""},
        {"resource-pack-id", ""},
        {"resource-pack-prompt", ""},
        {"resource-pack-sha1", ""},
        {"server-ip", ""},
        {"server-port", "25565"},
        {"simulation-distance", "10"},
        {"spawn-animals", "true"},
        {"spawn-monsters", "true"},
        {"spawn-npcs", "true"},
        {"spawn-protection", "16"},
        {"sync-chunk-writes", "true"},
        {"text-filtering-config", ""},
        {"text-filtering-version", "0"},
        {"use-native-transport", "true"},
        {"view-distance", "10"},
        {"white-list", "false"}
    };
}

std::map<std::string, std::string> ServerManager::ReadAllProperties(const std::filesystem::path& server_dir,
                                                                    const ServerInstance* fallback_srv) {
    auto props = DefaultServerProperties();
    if (fallback_srv) {
        auto bstr = [](bool v) { return std::string(v ? "true" : "false"); };
        props["server-port"] = std::to_string(fallback_srv->port);
        props["query.port"] = std::to_string(fallback_srv->port);
        props["motd"] = fallback_srv->motd;
        props["max-players"] = std::to_string(fallback_srv->max_players);
        props["gamemode"] = Lower(fallback_srv->gamemode);
        props["difficulty"] = Lower(fallback_srv->difficulty);
        props["online-mode"] = bstr(fallback_srv->online_mode);
        props["pvp"] = bstr(fallback_srv->pvp);
        props["white-list"] = bstr(fallback_srv->white_list);
        props["allow-flight"] = bstr(fallback_srv->allow_flight);
        props["hardcore"] = bstr(fallback_srv->hardcore);
        props["enable-command-block"] = bstr(fallback_srv->enable_command_block);
        props["view-distance"] = std::to_string(fallback_srv->view_distance);
        props["simulation-distance"] = std::to_string(fallback_srv->simulation_distance);
        props["spawn-protection"] = std::to_string(fallback_srv->spawn_protection);
        props["level-seed"] = fallback_srv->level_seed;
        props["level-type"] = fallback_srv->level_type.empty() ? "minecraft:normal" : fallback_srv->level_type;
        props["enforce-secure-profile"] = bstr(fallback_srv->enforce_secure_profile);
        props["resource-pack"] = fallback_srv->resource_pack;
    }

    std::ifstream ifs(server_dir / "server.properties");
    if (!ifs) return props;

    std::string line;
    while (std::getline(ifs, line)) {
        if (!line.empty() && line.back() == '\r') line.pop_back();
        std::string t = Trim(line);
        if (t.empty() || t[0] == '#' || t[0] == '!') continue;
        size_t eq = line.find('=');
        if (eq == std::string::npos) continue;
        std::string key = Trim(line.substr(0, eq));
        std::string raw_val = line.substr(eq + 1);
        if (!key.empty()) {
            props[key] = UnescapeJavaPropertiesValue(raw_val);
        }
    }
    return props;
}

bool ServerManager::WriteAllProperties(const std::filesystem::path& server_dir,
                                       const std::map<std::string, std::string>& props,
                                       bool eula_accepted,
                                       std::string& out_error) {
    std::error_code ec;
    std::filesystem::create_directories(server_dir, ec);

    // 1. eula.txt
    {
        std::ofstream eula_ofs(server_dir / "eula.txt", std::ios::trunc);
        if (eula_ofs) {
            eula_ofs << "# Managed by Blaze Launcher (https://aka.ms/MinecraftEULA)\n";
            eula_ofs << "eula=" << (eula_accepted ? "true" : "false") << "\n";
        }
    }

    // 2. server.properties (preserve comments & any extra keys)
    auto props_path = server_dir / "server.properties";
    std::vector<std::string> existing_lines;
    if (std::ifstream pifs(props_path); pifs) {
        std::string line;
        while (std::getline(pifs, line)) {
            if (!line.empty() && line.back() == '\r') line.pop_back();
            existing_lines.push_back(line);
        }
    }

    auto format_val = [](const std::string& key, const std::string& val) -> std::string {
        if (key == "motd" || key == "resource-pack-prompt") {
            return EscapeJavaPropertiesValue(val);
        }
        return val;
    };

    std::map<std::string, std::string> remaining = props;
    std::ofstream pofs(props_path, std::ios::trunc);
    if (!pofs) {
        out_error = "Failed to open server.properties for writing.";
        return false;
    }

    if (existing_lines.empty()) {
        pofs << "# Minecraft server properties (Managed by Blaze Launcher)\n";
    } else {
        for (const auto& line : existing_lines) {
            if (line.empty() || line.front() == '#' || line.front() == '!') {
                pofs << line << "\n";
                continue;
            }
            size_t eq = line.find('=');
            if (eq == std::string::npos) {
                pofs << line << "\n";
                continue;
            }
            std::string key = Trim(line.substr(0, eq));
            auto it = remaining.find(key);
            if (it != remaining.end()) {
                pofs << key << "=" << format_val(key, it->second) << "\n";
                remaining.erase(it);
            } else {
                pofs << line << "\n";
            }
        }
    }

    for (const auto& [k, v] : remaining) {
        pofs << k << "=" << format_val(k, v) << "\n";
    }
    return true;
}

void ServerManager::WriteConfigFiles(const ServerInstance& srv) const {
    auto dir = ServerDir(srv);
    auto props = ReadAllProperties(dir, &srv);
    auto bstr = [](bool v) { return std::string(v ? "true" : "false"); };
    props["server-port"] = std::to_string(srv.port);
    props["motd"] = srv.motd;
    props["max-players"] = std::to_string(srv.max_players);
    props["gamemode"] = Lower(srv.gamemode);
    props["difficulty"] = Lower(srv.difficulty);
    props["online-mode"] = bstr(srv.online_mode);
    props["pvp"] = bstr(srv.pvp);
    props["white-list"] = bstr(srv.white_list);
    props["allow-flight"] = bstr(srv.allow_flight);
    props["hardcore"] = bstr(srv.hardcore);
    props["enable-command-block"] = bstr(srv.enable_command_block);
    props["view-distance"] = std::to_string(srv.view_distance);
    props["simulation-distance"] = std::to_string(srv.simulation_distance);
    props["spawn-protection"] = std::to_string(srv.spawn_protection);
    props["level-seed"] = srv.level_seed;
    props["level-type"] = srv.level_type.empty() ? "minecraft:normal" : srv.level_type;
    props["enforce-secure-profile"] = bstr(srv.enforce_secure_profile);
    props["resource-pack"] = srv.resource_pack;
    std::string err;
    WriteAllProperties(dir, props, srv.eula_accepted, err);
}

void ServerManager::InferJavaRequirement(const std::string& mc_version,
                                         const mojang::VersionManifest& /*manifest*/,
                                         int& out_major,
                                         std::string& out_component) {
    InferJavaRequirementFromVersion(mc_version, out_major, out_component);
    std::error_code ec;
    auto cached_vjson = paths::VersionsDir() / mc_version / (mc_version + ".json");
    if (std::filesystem::exists(cached_vjson, ec)) {
        std::ifstream ifs(cached_vjson);
        if (ifs) {
            try {
                json vj;
                ifs >> vj;
                if (vj.contains("javaVersion") && vj["javaVersion"].is_object()) {
                    out_major = vj["javaVersion"].value("majorVersion", out_major);
                    out_component = vj["javaVersion"].value("component", out_component);
                }
            } catch (...) {}
        }
    }
}

std::vector<std::string> ServerManager::BuildJvmArgs(const ServerInstance& srv, int java_major) {
    std::vector<std::string> args;
    const int ram = std::clamp(srv.ram_mb, 1024, 32768);
    const bool all_in = (Lower(srv.ram_allocation_mode) == "all_in");
    // Progressive: start at 512 MB and grow on demand up to -Xmx; All-in: reserve full -Xms = -Xmx at startup
    const int init_ram = all_in ? ram : std::min(512, ram);
    const std::string preset = Lower(srv.jvm_preset);

    if (preset == "aikar") {
        const bool high_ram = (ram >= 12288);
        args = {
            "-Xms" + std::to_string(init_ram) + "M",
            "-Xmx" + std::to_string(ram) + "M",
            "-XX:+UseG1GC",
            "-XX:+ParallelRefProcEnabled",
            "-XX:MaxGCPauseMillis=200",
            "-XX:+UnlockExperimentalVMOptions",
            "-XX:+DisableExplicitGC",
            high_ram ? "-XX:G1NewSizePercent=40" : "-XX:G1NewSizePercent=30",
            high_ram ? "-XX:G1MaxNewSizePercent=50" : "-XX:G1MaxNewSizePercent=40",
            high_ram ? "-XX:G1HeapRegionSize=16M" : "-XX:G1HeapRegionSize=8M",
            high_ram ? "-XX:G1ReservePercent=15" : "-XX:G1ReservePercent=20",
            "-XX:G1HeapWastePercent=5",
            "-XX:G1MixedGCCountTarget=4",
            high_ram ? "-XX:InitiatingHeapOccupancyPercent=20" : "-XX:InitiatingHeapOccupancyPercent=15",
            "-XX:G1MixedGCLiveThresholdPercent=90",
            "-XX:G1RSetUpdatingPauseTimePercent=5",
            "-XX:SurvivorRatio=32",
            "-XX:+PerfDisableSharedMem",
            "-XX:MaxTenuringThreshold=1"
        };
        if (all_in) {
            args.push_back("-XX:+AlwaysPreTouch");
        } else if (java_major >= 12) {
            args.push_back("-XX:G1PeriodicGCInterval=60000");
        }
    } else if (preset == "zgc") {
        args.push_back("-Xms" + std::to_string(init_ram) + "M");
        args.push_back("-Xmx" + std::to_string(ram) + "M");
        if (java_major >= 21) {
            args.push_back("-XX:+UseZGC");
            if (java_major < 24) {
                // Generational ZGC became default in Java 24 (flag deprecated in 24)
                args.push_back("-XX:+ZGenerational");
            }
        } else if (java_major >= 17) {
            args.push_back("-XX:+UseZGC");
        } else {
            args.push_back("-XX:+UseG1GC");
        }
        if (all_in) {
            args.push_back("-XX:+AlwaysPreTouch");
        }
    } else if (preset == "custom") {
        args.push_back("-Xms" + std::to_string(init_ram) + "M");
        args.push_back("-Xmx" + std::to_string(ram) + "M");
        if (all_in) {
            args.push_back("-XX:+AlwaysPreTouch");
        }
    } else {
        // Default G1GC
        args = {
            "-Xms" + std::to_string(init_ram) + "M",
            "-Xmx" + std::to_string(ram) + "M",
            "-XX:+UseG1GC"
        };
        if (all_in) {
            args.push_back("-XX:+AlwaysPreTouch");
        } else if (java_major >= 12) {
            args.push_back("-XX:G1PeriodicGCInterval=60000");
        }
    }

    if (!Trim(srv.custom_jvm_args).empty()) {
        auto extra = SplitArgsString(srv.custom_jvm_args);
        for (auto& a : extra) args.push_back(std::move(a));
    }

    return args;
}

bool ServerManager::EnsureServerPrepared(const ServerInstance& srv,
                                         const std::filesystem::path& srv_dir,
                                         const mojang::VersionManifest& manifest,
                                         const std::filesystem::path& java_exe,
                                         int java_major,
                                         ServerStatusCallback on_status,
                                         ServerLogCallback on_log,
                                         const std::atomic<bool>& cancel_flag,
                                         std::vector<std::string>& out_launch_args,
                                         std::string& out_error) {
    out_launch_args.clear();
    std::error_code ec;
    std::filesystem::create_directories(srv_dir, ec);

    const std::string plat = Lower(srv.platform);
    auto jvm_args = BuildJvmArgs(srv, java_major);

    // -------------------------------------------------------------------------
    // 1. FORGE / NEOFORGE (Installer-based --installServer -> @win_args.txt or legacy JAR)
    // -------------------------------------------------------------------------
    if (plat == "forge" || plat == "neoforge") {
        const bool is_neo = (plat == "neoforge");
        std::string args_rel = FindForgeStyleArgsFile(srv_dir, is_neo);
        std::string legacy_jar = is_neo ? std::string{} : FindLegacyForgeJar(srv_dir);

        if (args_rel.empty() && legacy_jar.empty()) {
            std::string loader_ver = Trim(srv.loader_version);
            if (loader_ver.empty()) {
                if (on_status) on_status("Resolving latest " + srv.platform + " version for Minecraft " + srv.mc_version + "...");
                std::vector<std::string> vers;
                if (!mojang::LoaderInstaller::FetchLoaderVersions(srv.platform, srv.mc_version, vers, out_error) || vers.empty()) {
                    if (out_error.empty()) {
                        out_error = srv.platform + " has no server builds available for Minecraft " + srv.mc_version + ".";
                    }
                    return false;
                }
                loader_ver = vers.front();
            }

            std::string installer_url;
            if (is_neo) {
                std::string coord_ver = NormalizeNeoForgeCoordVersion(srv.mc_version, loader_ver);
                if (srv.mc_version == "1.20.1") {
                    installer_url = "https://maven.neoforged.net/releases/net/neoforged/forge/" + coord_ver +
                                    "/forge-" + coord_ver + "-installer.jar";
                } else {
                    installer_url = "https://maven.neoforged.net/releases/net/neoforged/neoforge/" + coord_ver +
                                    "/neoforge-" + coord_ver + "-installer.jar";
                }
            } else {
                std::string full_ver = NormalizeForgeFullVersion(srv.mc_version, loader_ver);
                installer_url = "https://maven.minecraftforge.net/net/minecraftforge/forge/" + full_ver +
                                "/forge-" + full_ver + "-installer.jar";
            }

            auto installer_jar = srv_dir / (plat + "-installer.jar");
            if (on_status) on_status("Downloading " + srv.platform + " " + loader_ver + " server installer...");
            if (on_log) on_log("[SERVER] Downloading " + installer_url);
            if (!http::Client::DownloadFile(installer_url, installer_jar, out_error, nullptr, &cancel_flag)) {
                return false;
            }

            if (on_status) on_status("Installing " + srv.platform + " server files (this takes 20-60 seconds)...");
            if (on_log) on_log("[SERVER] Running " + srv.platform + " --installServer...");
            int exit_code = -1;
            std::vector<std::string> inst_args = {"-jar", installer_jar.filename().string(), "--installServer"};
            bool ran = proc::RunProcessSync(java_exe, inst_args, srv_dir, on_log, cancel_flag, exit_code, out_error);
            // Clean up installer jar after install (keep log only if failed)
            if (ran && exit_code == 0) {
                std::filesystem::remove(installer_jar, ec);
            } else {
                if (out_error.empty()) {
                    out_error = srv.platform + " server installer failed with exit code " + std::to_string(exit_code) + ".";
                }
                return false;
            }

            args_rel = FindForgeStyleArgsFile(srv_dir, is_neo);
            legacy_jar = is_neo ? std::string{} : FindLegacyForgeJar(srv_dir);
        }

        if (!args_rel.empty()) {
            out_launch_args = std::move(jvm_args);
            out_launch_args.push_back("@" + args_rel);
            out_launch_args.push_back("nogui");
            return true;
        }
        if (!legacy_jar.empty()) {
            out_launch_args = std::move(jvm_args);
            out_launch_args.push_back("-jar");
            out_launch_args.push_back(legacy_jar);
            out_launch_args.push_back("nogui");
            return true;
        }

        out_error = srv.platform + " installation finished, but no server launch args or JAR was found in " + srv_dir.string();
        return false;
    }

    // -------------------------------------------------------------------------
    // 2. QUILT SERVER (Quilt Installer CLI -> quilt-server-launch.jar)
    // -------------------------------------------------------------------------
    if (plat == "quilt") {
        auto quilt_jar = srv_dir / "quilt-server-launch.jar";
        if (!std::filesystem::exists(quilt_jar, ec) || std::filesystem::file_size(quilt_jar, ec) <= 1024) {
            std::string loader_ver = Trim(srv.loader_version);
            if (loader_ver.empty()) {
                if (on_status) on_status("Resolving latest Quilt loader for Minecraft " + srv.mc_version + "...");
                std::vector<std::string> vers;
                if (!mojang::LoaderInstaller::FetchLoaderVersions("Quilt", srv.mc_version, vers, out_error) || vers.empty()) {
                    if (out_error.empty()) {
                        out_error = "Quilt does not support Minecraft " + srv.mc_version + " yet.";
                    }
                    return false;
                }
                loader_ver = vers.front();
            }

            if (on_status) on_status("Fetching latest Quilt server installer...");
            auto meta_resp = http::Client::Get(
                "https://maven.quiltmc.org/repository/release/org/quiltmc/quilt-installer/maven-metadata.xml");
            std::string inst_ver = meta_resp.Ok() ? ExtractXmlTag(meta_resp.body, "release") : "";
            if (inst_ver.empty() && meta_resp.Ok()) inst_ver = ExtractXmlTag(meta_resp.body, "latest");
            if (inst_ver.empty()) inst_ver = "0.9.1";

            std::string inst_url = "https://maven.quiltmc.org/repository/release/org/quiltmc/quilt-installer/" +
                                   inst_ver + "/quilt-installer-" + inst_ver + ".jar";
            auto installer_jar = srv_dir / "quilt-installer.jar";
            if (!http::Client::DownloadFile(inst_url, installer_jar, out_error, nullptr, &cancel_flag)) {
                return false;
            }

            if (on_status) on_status("Installing Quilt server (" + loader_ver + ")...");
            if (on_log) on_log("[SERVER] Running quilt-installer " + inst_ver + " for " + srv.mc_version + " / " + loader_ver);
            int exit_code = -1;
            std::vector<std::string> inst_args = {
                "-jar", installer_jar.filename().string(),
                "install", "server", srv.mc_version, loader_ver,
                "--install-dir=.", "--download-server"
            };
            bool ran = proc::RunProcessSync(java_exe, inst_args, srv_dir, on_log, cancel_flag, exit_code, out_error);
            if (ran && exit_code == 0) {
                std::filesystem::remove(installer_jar, ec);
            } else {
                if (out_error.empty()) {
                    out_error = "Quilt server installer failed with exit code " + std::to_string(exit_code) + ".";
                }
                return false;
            }
        }

        if (!std::filesystem::exists(quilt_jar, ec)) {
            out_error = "Quilt installation completed, but quilt-server-launch.jar was not created.";
            return false;
        }
        out_launch_args = std::move(jvm_args);
        out_launch_args.push_back("-jar");
        out_launch_args.push_back("quilt-server-launch.jar");
        out_launch_args.push_back("nogui");
        return true;
    }

    // -------------------------------------------------------------------------
    // 3. VANILLA / FABRIC / PAPER / PURPUR (Single server.jar)
    // -------------------------------------------------------------------------
    int dummy_major = java_major;
    std::string dummy_comp;
    if (!EnsureServerJar(srv, srv_dir, manifest, on_status, cancel_flag, dummy_major, dummy_comp, out_error)) {
        return false;
    }

    out_launch_args = std::move(jvm_args);
    out_launch_args.push_back("-jar");
    out_launch_args.push_back("server.jar");
    out_launch_args.push_back("nogui");
    return true;
}

bool ServerManager::EnsureServerJar(const ServerInstance& srv,
                                    const std::filesystem::path& srv_dir,
                                    const mojang::VersionManifest& manifest,
                                    ServerStatusCallback on_status,
                                    const std::atomic<bool>& cancel_flag,
                                    int& out_required_java_major,
                                    std::string& out_java_component,
                                    std::string& out_error) {
    InferJavaRequirement(srv.mc_version, manifest, out_required_java_major, out_java_component);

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
        if (on_status) on_status("Resolving Fabric server loader & installer for " + srv.mc_version + "...");
        auto inst_resp = http::Client::Get("https://meta.fabricmc.net/v2/versions/installer");
        if (!inst_resp.Ok()) {
            out_error = "Failed to query Fabric Meta installer API.";
            return false;
        }

        std::string loader_ver = Trim(srv.loader_version);
        if (loader_ver.empty()) {
            auto ldr_resp = http::Client::Get(
                "https://meta.fabricmc.net/v2/versions/loader/" + http::Client::UrlEncode(srv.mc_version));
            if (!ldr_resp.Ok()) {
                out_error = "Failed to query Fabric Meta API for Minecraft " + srv.mc_version + ".";
                return false;
            }
            try {
                auto lj = json::parse(ldr_resp.body);
                if (lj.is_array() && !lj.empty() && lj[0].contains("loader")) {
                    loader_ver = lj[0]["loader"].value("version", "");
                }
            } catch (...) {}
        }

        std::string installer_ver;
        try {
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

    // 3. PAPER SERVER (PaperMC Fill API v3)
    if (plat == "paper") {
        if (on_status) on_status("Querying PaperMC builds for Minecraft " + srv.mc_version + "...");
        auto b_resp = http::Client::Get(
            "https://fill.papermc.io/v3/projects/paper/versions/" + http::Client::UrlEncode(srv.mc_version) + "/builds",
            {{"Accept", "application/json"}});
        if (!b_resp.Ok()) {
            out_error = "PaperMC does not have builds for Minecraft " + srv.mc_version +
                        " yet (HTTP " + std::to_string(b_resp.status_code) + ").";
            return false;
        }

        int build_num = 0;
        std::string jar_url;
        try {
            auto bj = json::parse(b_resp.body);
            if (bj.is_array() && !bj.empty()) {
                const json* chosen = nullptr;
                // Prefer the latest STABLE build that has a server:default download URL
                for (const auto& b : bj) {
                    if (!b.is_object()) continue;
                    if (!b.contains("downloads") || !b["downloads"].is_object()) continue;
                    const auto& dls = b["downloads"];
                    if (!dls.contains("server:default") || !dls["server:default"].is_object()) continue;
                    const auto& sd = dls["server:default"];
                    if (!sd.contains("url") || !sd["url"].is_string() || sd["url"].get<std::string>().empty()) continue;
                    std::string ch = b.contains("channel") && b["channel"].is_string() ? Lower(b["channel"].get<std::string>()) : "";
                    if (!chosen) chosen = &b;
                    if (ch == "stable" || ch == "default") {
                        chosen = &b;
                        break;
                    }
                }
                if (chosen) {
                    build_num = chosen->value("id", 0);
                    jar_url = (*chosen)["downloads"]["server:default"].value("url", "");
                }
            }
        } catch (...) {}

        if (jar_url.empty()) {
            out_error = "No downloadable PaperMC build found for Minecraft " + srv.mc_version + ".";
            return false;
        }

        if (on_status) {
            on_status(build_num > 0 ? ("Downloading Paper build #" + std::to_string(build_num) + "...")
                                    : ("Downloading Paper server JAR for " + srv.mc_version + "..."));
        }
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

bool ServerManager::FetchAvailablePlatformVersions(const std::string& platform,
                                                   const mojang::VersionManifest& manifest,
                                                   bool include_snapshots,
                                                   std::vector<std::string>& out_versions,
                                                   std::string& out_error) {
    out_versions.clear();
    out_error.clear();

    const std::string plat = Lower(Trim(platform));

    auto is_prerelease_like = [](const std::string& v) {
        std::string lv = Lower(v);
        return lv.find("-pre") != std::string::npos ||
               lv.find("-rc") != std::string::npos ||
               lv.find("snapshot") != std::string::npos ||
               lv.find("experimental") != std::string::npos ||
               lv.find("combat") != std::string::npos ||
               lv.find("craftmine") != std::string::npos ||
               (lv.size() >= 6 && std::isdigit(static_cast<unsigned char>(lv[0])) &&
                std::isdigit(static_cast<unsigned char>(lv[1])) && lv[2] == 'w');
    };

    // Parse dotted numeric prefix (e.g. "26.3" -> {26,3}, "1.21.11-rc3" -> {1,21,11}) for newest-first sorting
    auto parse_mc_tuple = [](const std::string& v, bool& out_has_suffix) {
        std::vector<int> nums;
        out_has_suffix = false;
        size_t i = 0;
        while (i < v.size()) {
            if (std::isdigit(static_cast<unsigned char>(v[i]))) {
                int val = 0;
                while (i < v.size() && std::isdigit(static_cast<unsigned char>(v[i]))) {
                    val = val * 10 + (v[i] - '0');
                    ++i;
                }
                nums.push_back(val);
                if (i < v.size() && v[i] == '.') {
                    ++i;
                } else {
                    if (i < v.size()) out_has_suffix = true;
                    break;
                }
            } else {
                out_has_suffix = true;
                break;
            }
        }
        return nums;
    };

    auto version_newer_first = [&](const std::string& a, const std::string& b) {
        bool sa = false, sb = false;
        auto na = parse_mc_tuple(a, sa);
        auto nb = parse_mc_tuple(b, sb);
        size_t n = std::max(na.size(), nb.size());
        for (size_t i = 0; i < n; ++i) {
            int va = i < na.size() ? na[i] : 0;
            int vb = i < nb.size() ? nb[i] : 0;
            if (va != vb) return va > vb;
        }
        // Release (no suffix) ranks newer than pre/rc of same numeric version
        if (sa != sb) return !sa;
        return a > b;
    };

    auto finalize_list = [&](std::vector<std::string>& raw, bool already_ordered) {
        std::unordered_set<std::string> seen;
        std::vector<std::string> dedup;
        dedup.reserve(raw.size());
        for (auto& v : raw) {
            v = Trim(v);
            if (v.empty()) continue;
            if (!include_snapshots && is_prerelease_like(v)) continue;
            if (seen.insert(v).second) dedup.push_back(std::move(v));
        }
        if (!already_ordered) {
            std::sort(dedup.begin(), dedup.end(), version_newer_first);
        }
        out_versions = std::move(dedup);
    };

    // 1. VANILLA (Mojang manifest — already newest-first)
    if (plat.empty() || plat == "vanilla") {
        std::vector<std::string> raw;
        for (const auto& v : manifest.versions) {
            if (v.type == "release" || (include_snapshots && v.type == "snapshot")) {
                raw.push_back(v.id);
                if (raw.size() >= 120) break;
            }
        }
        out_versions = std::move(raw);
        if (out_versions.empty()) {
            out_error = "Minecraft version manifest is not loaded yet.";
            return false;
        }
        return true;
    }

    // 2. PAPER (PaperMC Fill v3 API)
    if (plat == "paper") {
        auto resp = http::Client::Get("https://fill.papermc.io/v3/projects/paper",
                                      {{"Accept", "application/json"}});
        if (!resp.Ok()) {
            out_error = !resp.error.empty()
                            ? resp.error
                            : ("Could not fetch PaperMC versions (HTTP " + std::to_string(resp.status_code) + ").");
            return false;
        }
        std::vector<std::string> raw;
        try {
            auto j = json::parse(resp.body);
            if (j.contains("versions") && j["versions"].is_object()) {
                for (auto& [grp, arr] : j["versions"].items()) {
                    if (!arr.is_array()) continue;
                    for (const auto& v : arr) {
                        if (v.is_string()) raw.push_back(v.get<std::string>());
                    }
                }
            }
        } catch (const std::exception& e) {
            out_error = std::string("Invalid PaperMC version list: ") + e.what();
            return false;
        }
        finalize_list(raw, false);
        if (out_versions.empty()) {
            out_error = "PaperMC returned no available Minecraft versions.";
            return false;
        }
        return true;
    }

    // 3. PURPUR (PurpurMC API v2)
    if (plat == "purpur") {
        auto resp = http::Client::Get("https://api.purpurmc.org/v2/purpur",
                                      {{"Accept", "application/json"}});
        if (!resp.Ok()) {
            out_error = !resp.error.empty()
                            ? resp.error
                            : ("Could not fetch Purpur versions (HTTP " + std::to_string(resp.status_code) + ").");
            return false;
        }
        std::vector<std::string> raw;
        try {
            auto j = json::parse(resp.body);
            if (j.contains("versions") && j["versions"].is_array()) {
                for (const auto& v : j["versions"]) {
                    if (v.is_string()) raw.push_back(v.get<std::string>());
                }
            }
        } catch (const std::exception& e) {
            out_error = std::string("Invalid Purpur version list: ") + e.what();
            return false;
        }
        finalize_list(raw, false);
        if (out_versions.empty()) {
            out_error = "Purpur returned no available Minecraft versions.";
            return false;
        }
        return true;
    }

    // 4. FABRIC / QUILT (Official Meta APIs — already newest-first)
    if (plat == "fabric" || plat == "quilt") {
        const std::string url = (plat == "quilt")
                                    ? "https://meta.quiltmc.org/v3/versions/game"
                                    : "https://meta.fabricmc.net/v2/versions/game";
        auto resp = http::Client::Get(url, {{"Accept", "application/json"}});
        if (!resp.Ok()) {
            out_error = !resp.error.empty()
                            ? resp.error
                            : ("Could not fetch " + platform + " game versions (HTTP " + std::to_string(resp.status_code) + ").");
            return false;
        }
        std::vector<std::string> raw;
        try {
            auto arr = json::parse(resp.body);
            if (arr.is_array()) {
                for (const auto& entry : arr) {
                    if (!entry.is_object()) continue;
                    std::string ver = (entry.contains("version") && entry["version"].is_string())
                                          ? entry["version"].get<std::string>()
                                          : "";
                    bool stable = entry.value("stable", false);
                    if (ver.empty()) continue;
                    if (!include_snapshots && !stable) continue;
                    raw.push_back(std::move(ver));
                }
            }
        } catch (const std::exception& e) {
            out_error = std::string("Invalid ") + platform + " version list: " + e.what();
            return false;
        }
        finalize_list(raw, true);
        if (out_versions.empty()) {
            out_error = platform + " returned no available Minecraft versions.";
            return false;
        }
        return true;
    }

    // 5. FORGE (Official promotions_slim.json)
    if (plat == "forge") {
        auto resp = http::Client::Get(
            "https://files.minecraftforge.net/net/minecraftforge/forge/promotions_slim.json",
            {{"Accept", "application/json"}});
        if (!resp.Ok()) {
            out_error = !resp.error.empty()
                            ? resp.error
                            : ("Could not fetch Forge versions (HTTP " + std::to_string(resp.status_code) + ").");
            return false;
        }
        std::vector<std::string> raw;
        try {
            auto j = json::parse(resp.body);
            if (j.contains("promos") && j["promos"].is_object()) {
                for (auto& [key, val] : j["promos"].items()) {
                    if (!val.is_string() || val.get<std::string>().empty()) continue;
                    std::string mc;
                    if (key.size() > 7 && key.substr(key.size() - 7) == "-latest") {
                        mc = key.substr(0, key.size() - 7);
                    } else if (key.size() > 12 && key.substr(key.size() - 12) == "-recommended") {
                        mc = key.substr(0, key.size() - 12);
                    }
                    if (!mc.empty()) raw.push_back(std::move(mc));
                }
            }
        } catch (const std::exception& e) {
            out_error = std::string("Invalid Forge promotions JSON: ") + e.what();
            return false;
        }
        finalize_list(raw, false);
        if (out_versions.empty()) {
            out_error = "Forge returned no available Minecraft versions.";
            return false;
        }
        return true;
    }

    // 6. NEOFORGE (Official NeoForged Maven API)
    if (plat == "neoforge") {
        auto resp = http::Client::Get(
            "https://maven.neoforged.net/api/maven/versions/releases/net/neoforged/neoforge",
            {{"Accept", "application/json"}});
        if (!resp.Ok()) {
            out_error = !resp.error.empty()
                            ? resp.error
                            : ("Could not fetch NeoForge versions (HTTP " + std::to_string(resp.status_code) + ").");
            return false;
        }
        std::vector<std::string> raw;
        try {
            auto j = json::parse(resp.body);
            if (j.contains("versions") && j["versions"].is_array()) {
                for (const auto& entry : j["versions"]) {
                    if (!entry.is_string()) continue;
                    std::string v = entry.get<std::string>();
                    // Split first 3 numeric segments: e.g. "21.4.123" -> 1.21.4, "21.0.14" -> 1.21, "26.1.0.5" -> 26.1, "26.1.1.3" -> 26.1.1
                    std::vector<int> segs;
                    size_t pos = 0;
                    bool ok = true;
                    for (int k = 0; k < 3 && pos < v.size(); ++k) {
                        if (!std::isdigit(static_cast<unsigned char>(v[pos]))) { ok = false; break; }
                        int num = 0;
                        while (pos < v.size() && std::isdigit(static_cast<unsigned char>(v[pos]))) {
                            num = num * 10 + (v[pos] - '0');
                            ++pos;
                        }
                        segs.push_back(num);
                        if (pos < v.size() && v[pos] == '.') ++pos;
                        else break;
                    }
                    if (!ok || segs.size() < 2 || segs[0] == 0) continue; // skip 0.25w14craftmine etc.
                    if (segs[0] >= 26) {
                        if (segs.size() >= 3 && segs[2] > 0) {
                            raw.push_back(std::to_string(segs[0]) + "." + std::to_string(segs[1]) + "." + std::to_string(segs[2]));
                        } else {
                            raw.push_back(std::to_string(segs[0]) + "." + std::to_string(segs[1]));
                        }
                    } else if (segs[0] >= 20) {
                        if (segs[1] == 0) {
                            raw.push_back("1." + std::to_string(segs[0]));
                        } else {
                            raw.push_back("1." + std::to_string(segs[0]) + "." + std::to_string(segs[1]));
                        }
                    }
                }
            }
        } catch (const std::exception& e) {
            out_error = std::string("Invalid NeoForge version list: ") + e.what();
            return false;
        }
        // NeoForge also publishes legacy 1.20.1 builds under net/neoforged/forge
        auto resp1201 = http::Client::Get(
            "https://maven.neoforged.net/api/maven/versions/releases/net/neoforged/forge",
            {{"Accept", "application/json"}});
        if (resp1201.Ok() && resp1201.body.find("1.20.1-") != std::string::npos) {
            raw.push_back("1.20.1");
        }
        finalize_list(raw, false);
        if (out_versions.empty()) {
            out_error = "NeoForge returned no available Minecraft versions.";
            return false;
        }
        return true;
    }

    out_error = "Unknown server platform: " + platform;
    return false;
}

// =============================================================================
// 3-Layer Client-to-Server Mod Stripper
// =============================================================================
std::vector<ModServerAnalysis> ServerManager::AnalyzeInstanceModsForServer(
    const std::filesystem::path& instance_game_dir,
    bool allow_network) {
    std::vector<ModServerAnalysis> results;
    std::error_code ec;
    auto mods_dir = instance_game_dir / "mods";
    if (!std::filesystem::exists(mods_dir, ec) || !std::filesystem::is_directory(mods_dir, ec)) {
        return results;
    }

    // Load tracked Modrinth/CurseForge metadata from blaze-content.json
    auto manifest = mods::ModPlatform::LoadContentManifest(instance_game_dir);
    std::unordered_map<std::string, mods::InstalledContentMeta> meta_by_file;
    std::vector<std::string> modrinth_ids;
    std::set<std::string> seen_mr_ids;
    for (const auto& m : manifest) {
        if (Lower(m.category) != "mods") continue;
        meta_by_file[Lower(m.file_name)] = m;
        if (Lower(m.platform) == "modrinth" && !m.project_id.empty() && seen_mr_ids.insert(m.project_id).second) {
            modrinth_ids.push_back(m.project_id);
        }
    }

    // Layer 1: Batch query Modrinth for live server_side / client_side tags (single fast HTTP request per 100 mods)
    std::unordered_map<std::string, std::pair<std::string, std::string>> mr_sides; // project_id -> {client_side, server_side}
    if (allow_network && !modrinth_ids.empty()) {
        for (size_t offset = 0; offset < modrinth_ids.size(); offset += 100) {
            json id_arr = json::array();
            size_t end = std::min(modrinth_ids.size(), offset + 100);
            for (size_t i = offset; i < end; ++i) id_arr.push_back(modrinth_ids[i]);
            std::string url = "https://api.modrinth.com/v2/projects?ids=" + http::Client::UrlEncode(id_arr.dump());
            auto resp = http::Client::Get(url);
            if (!resp.Ok()) continue;
            try {
                auto arr = json::parse(resp.body);
                if (arr.is_array()) {
                    for (const auto& p : arr) {
                        std::string pid = p.value("id", "");
                        if (!pid.empty()) {
                            mr_sides[pid] = {
                                Lower(p.value("client_side", "")),
                                Lower(p.value("server_side", ""))
                            };
                        }
                    }
                }
            } catch (...) {}
        }
    }

    // Inspect each enabled .jar file in <instance>/mods/
    for (const auto& entry : std::filesystem::directory_iterator(mods_dir, ec)) {
        if (!entry.is_regular_file(ec)) continue;
        std::string fn = entry.path().filename().string();
        std::string low = Lower(fn);
        if (low.size() <= 4 || low.substr(low.size() - 4) != ".jar") continue; // Skip .disabled or non-jar files

        ModServerAnalysis item;
        item.file_name = fn;
        item.display_name = fn.substr(0, fn.size() - 4);
        item.size_bytes = entry.file_size(ec);
        item.reason = "Server / Both";

        // Apply tracked title if present
        std::string mr_project_id;
        if (auto mit = meta_by_file.find(low); mit != meta_by_file.end()) {
            if (!mit->second.title.empty()) item.display_name = mit->second.title;
            if (!mit->second.version_number.empty()) item.version = mit->second.version_number;
            if (Lower(mit->second.platform) == "modrinth") mr_project_id = mit->second.project_id;
        }

        // Layer 2: Direct in-JAR manifest inspection (Fabric, Quilt, NeoForge, Forge)
        std::string jar_text;
        bool jar_checked_client_only = false;
        std::string jar_reason;

        if (zip::ReadArchiveEntry(entry.path(), "fabric.mod.json", jar_text)) {
            try {
                auto fj = json::parse(jar_text);
                if (fj.is_object()) {
                    item.mod_id = fj.value("id", "");
                    if (fj.contains("name") && fj["name"].is_string() && !fj["name"].get<std::string>().empty()) {
                        item.display_name = fj["name"].get<std::string>();
                    }
                    if (item.version.empty() && fj.contains("version") && fj["version"].is_string()) {
                        item.version = fj["version"].get<std::string>();
                    }
                    std::string env = Lower(fj.value("environment", "*"));
                    if (env == "client") {
                        jar_checked_client_only = true;
                        jar_reason = "fabric.mod.json: environment=client";
                    } else if (fj.contains("entrypoints") && fj["entrypoints"].is_object()) {
                        const auto& ep = fj["entrypoints"];
                        bool has_client = ep.contains("client") && ep["client"].is_array() && !ep["client"].empty();
                        bool has_main = ep.contains("main") && ep["main"].is_array() && !ep["main"].empty();
                        bool has_server = ep.contains("server") && ep["server"].is_array() && !ep["server"].empty();
                        bool has_prelaunch = ep.contains("preLaunch") && ep["preLaunch"].is_array() && !ep["preLaunch"].empty();
                        if (has_client && !has_main && !has_server && !has_prelaunch) {
                            // Double-check mixins aren't shared mixins before flagging
                            bool has_non_client_mixin = false;
                            if (fj.contains("mixins") && fj["mixins"].is_array()) {
                                for (const auto& mx : fj["mixins"]) {
                                    if (mx.is_string()) {
                                        if (Lower(mx.get<std::string>()).find("client") == std::string::npos) {
                                            has_non_client_mixin = true;
                                        }
                                    } else if (mx.is_object()) {
                                        if (Lower(mx.value("environment", "*")) != "client") {
                                            has_non_client_mixin = true;
                                        }
                                    }
                                }
                            }
                            if (!has_non_client_mixin) {
                                jar_checked_client_only = true;
                                jar_reason = "fabric.mod.json: client-only entrypoints";
                            }
                        }
                    }
                }
            } catch (...) {}
        } else if (zip::ReadArchiveEntry(entry.path(), "quilt.mod.json", jar_text)) {
            try {
                auto qj = json::parse(jar_text);
                if (qj.is_object()) {
                    if (qj.contains("quilt_loader") && qj["quilt_loader"].is_object()) {
                        const auto& ql = qj["quilt_loader"];
                        item.mod_id = ql.value("id", "");
                        if (ql.contains("metadata") && ql["metadata"].is_object()) {
                            std::string qname = ql["metadata"].value("name", "");
                            if (!qname.empty()) item.display_name = qname;
                        }
                        if (item.version.empty()) item.version = ql.value("version", "");
                    }
                    if (qj.contains("minecraft") && qj["minecraft"].is_object()) {
                        if (Lower(qj["minecraft"].value("environment", "*")) == "client") {
                            jar_checked_client_only = true;
                            jar_reason = "quilt.mod.json: environment=client";
                        }
                    }
                }
            } catch (...) {}
        } else if (zip::ReadArchiveEntry(entry.path(), "META-INF/neoforge.mods.toml", jar_text) ||
                   zip::ReadArchiveEntry(entry.path(), "META-INF/mods.toml", jar_text)) {
            auto parsed = ParseForgeNeoModsToml(jar_text);
            if (!parsed.mod_id.empty()) item.mod_id = parsed.mod_id;
            if (!parsed.display_name.empty()) item.display_name = parsed.display_name;
            if (item.version.empty() && !parsed.version.empty()) item.version = parsed.version;
            if (parsed.client_only) {
                jar_checked_client_only = true;
                jar_reason = parsed.client_reason;
            }
        }

        // Combine Layer 1 (Modrinth), Layer 2 (JAR), and Layer 3 (Curated client-only IDs)
        bool is_mr_client_only = false;
        bool is_mr_server_supported = false;
        if (!mr_project_id.empty()) {
            if (auto sit = mr_sides.find(mr_project_id); sit != mr_sides.end()) {
                if (sit->second.second == "unsupported") {
                    is_mr_client_only = true;
                } else if (sit->second.second == "required" || sit->second.second == "optional") {
                    is_mr_server_supported = true;
                }
            }
        }

        if (jar_checked_client_only) {
            item.client_only = true;
            item.include = false;
            item.reason = jar_reason;
        } else if (is_mr_client_only) {
            item.client_only = true;
            item.include = false;
            item.reason = "Modrinth metadata: server_side=unsupported";
        } else if (!is_mr_server_supported && MatchesKnownClientOnly(item.mod_id, item.file_name)) {
            item.client_only = true;
            item.include = false;
            item.reason = "Known client-only mod";
        } else {
            item.client_only = false;
            item.include = true;
            item.reason = is_mr_server_supported ? "Modrinth: server supported" : "Server / Both";
        }

        results.push_back(std::move(item));
    }

    // Sort: Server mods first (alphabetical), then auto-skipped client-only mods (alphabetical)
    std::sort(results.begin(), results.end(), [](const ModServerAnalysis& a, const ModServerAnalysis& b) {
        if (a.client_only != b.client_only) return !a.client_only;
        return Lower(a.display_name) < Lower(b.display_name);
    });
    return results;
}

bool ServerManager::SyncFilesFromInstance(const std::filesystem::path& instance_game_dir,
                                          const std::filesystem::path& server_dir,
                                          const std::set<std::string>& included_mod_files,
                                          bool copy_configs,
                                          bool clean_removed_mods,
                                          int& out_mods_copied,
                                          int& out_config_files_copied,
                                          std::string& out_error) {
    out_mods_copied = 0;
    out_config_files_copied = 0;
    std::error_code ec;

    auto src_mods = instance_game_dir / "mods";
    auto dst_mods = server_dir / "mods";
    std::filesystem::create_directories(dst_mods, ec);

    if (clean_removed_mods && std::filesystem::exists(dst_mods, ec)) {
        for (const auto& entry : std::filesystem::directory_iterator(dst_mods, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            std::string fn = entry.path().filename().string();
            std::string low = Lower(fn);
            bool is_jar = (low.size() > 4 && low.substr(low.size() - 4) == ".jar") ||
                          (low.size() > 13 && low.substr(low.size() - 13) == ".jar.disabled");
            if (is_jar && included_mod_files.count(fn) == 0) {
                std::filesystem::remove(entry.path(), ec);
            }
        }
    }

    if (std::filesystem::exists(src_mods, ec)) {
        for (const auto& fn : included_mod_files) {
            auto src_f = src_mods / fn;
            if (!std::filesystem::exists(src_f, ec) || !std::filesystem::is_regular_file(src_f, ec)) continue;
            auto dst_f = dst_mods / fn;
            ec.clear();
            std::filesystem::copy_file(src_f, dst_f, std::filesystem::copy_options::overwrite_existing, ec);
            if (!ec) {
                ++out_mods_copied;
            }
        }
    }

    // Copy tracked Modrinth/CurseForge metadata (icons, titles, authors, project IDs) for synced mods
    {
        auto strip_dis = [](std::string s) {
            s = Lower(std::move(s));
            if (s.size() > 9 && s.substr(s.size() - 9) == ".disabled") s.resize(s.size() - 9);
            return s;
        };
        std::set<std::string> included_low;
        for (const auto& fn : included_mod_files) included_low.insert(strip_dis(fn));

        auto src_manifest = mods::ModPlatform::LoadContentManifest(instance_game_dir);
        auto dst_manifest = mods::ModPlatform::LoadContentManifest(server_dir);

        if (clean_removed_mods) {
            dst_manifest.erase(
                std::remove_if(dst_manifest.begin(), dst_manifest.end(), [&](const mods::InstalledContentMeta& m) {
                    if (m.category != "mods") return false;
                    return !std::filesystem::exists(dst_mods / m.file_name, ec) &&
                           !std::filesystem::exists(dst_mods / (m.file_name + ".disabled"), ec);
                }),
                dst_manifest.end());
        }

        bool manifest_changed = clean_removed_mods;
        for (const auto& sm : src_manifest) {
            if (sm.category != "mods") continue;
            std::string key = strip_dis(sm.file_name);
            if (included_low.count(key) == 0) continue;
            auto it = std::find_if(dst_manifest.begin(), dst_manifest.end(), [&](const mods::InstalledContentMeta& dm) {
                return dm.category == "mods" && strip_dis(dm.file_name) == key;
            });
            if (it == dst_manifest.end()) {
                dst_manifest.push_back(sm);
                manifest_changed = true;
            } else {
                *it = sm;
                manifest_changed = true;
            }
        }
        if (manifest_changed) {
            mods::ModPlatform::SaveContentManifest(server_dir, dst_manifest);
        }
    }

    if (copy_configs) {
        static const char* kSyncDirs[] = {"config", "defaultconfigs", "kubejs", "scripts", "global_packs"};
        for (const char* dname : kSyncDirs) {
            auto sdir = instance_game_dir / dname;
            if (!std::filesystem::exists(sdir, ec) || !std::filesystem::is_directory(sdir, ec)) continue;
            for (auto it = std::filesystem::recursive_directory_iterator(
                     sdir, std::filesystem::directory_options::skip_permission_denied, ec);
                 !ec && it != std::filesystem::recursive_directory_iterator();
                 it.increment(ec)) {
                if (!it->is_regular_file(ec)) continue;
                auto rel = std::filesystem::relative(it->path(), instance_game_dir, ec);
                if (ec) continue;
                auto dst_p = server_dir / rel;
                std::filesystem::create_directories(dst_p.parent_path(), ec);
                ec.clear();
                std::filesystem::copy_file(it->path(), dst_p, std::filesystem::copy_options::overwrite_existing, ec);
                if (!ec) ++out_config_files_copied;
            }
        }
    }

    (void)out_error;
    return true;
}

// =============================================================================
// Crash-Log Client-Only Mod Detector
// =============================================================================
ClientCrashModDetection ServerManager::DetectClientOnlyCrashMod(
    const std::filesystem::path& server_dir,
    const std::vector<std::string>& recent_logs) {
    ClientCrashModDetection out;
    if (recent_logs.empty()) return out;

    // 1. Check whether the recent logs contain a client-on-dedicated-server crash signature
    bool has_client_crash = false;
    std::string crash_reason;
    std::string combined;
    size_t start_idx = recent_logs.size() > 250 ? recent_logs.size() - 250 : 0;
    for (size_t i = start_idx; i < recent_logs.size(); ++i) {
        const auto& l = recent_logs[i];
        combined += l + "\n";
        std::string low = Lower(l);
        if (low.find("invalid dist dedicated_server") != std::string::npos) {
            has_client_crash = true;
            crash_reason = "Attempted to load client-only class on DEDICATED_SERVER";
        } else if (low.find("classnotfoundexception: net.minecraft.client") != std::string::npos ||
                   low.find("noclassdeffounderror: net/minecraft/client") != std::string::npos ||
                   low.find("cannot load class net.minecraft.client") != std::string::npos ||
                   low.find("cannot load class net/minecraft/client") != std::string::npos) {
            has_client_crash = true;
            if (crash_reason.empty()) crash_reason = "Client class (net.minecraft.client.*) loaded on dedicated server";
        } else if (low.find("in environment type server") != std::string::npos &&
                   (low.find("client") != std::string::npos || low.find("mixin") != std::string::npos)) {
            has_client_crash = true;
            if (crash_reason.empty()) crash_reason = "Client-only mixin or class applied in SERVER environment";
        } else if (low.find("dist.dedicated_server") != std::string::npos &&
                   low.find("client") != std::string::npos) {
            has_client_crash = true;
            if (crash_reason.empty()) crash_reason = "Mod attempted client operation on Dist.DEDICATED_SERVER";
        }
    }
    if (!has_client_crash) return out;

    // 2. Index installed enabled JARs in <server_dir>/mods/ (mod_id, display_name, filename)
    auto mods = AnalyzeInstanceModsForServer(server_dir, false);
    if (mods.empty()) return out;

    std::string combined_low = Lower(combined);

    // 2a. Explicit JAR filename match in logs (e.g. "Mod File: /.../mods/foo.jar" or "mods/foo.jar")
    for (const auto& m : mods) {
        std::string fn_low = Lower(m.file_name);
        if (combined_low.find(fn_low) != std::string::npos) {
            out.found = true;
            out.mod_file = m.file_name;
            out.mod_id = m.mod_id;
            out.mod_name = m.display_name;
            out.reason = crash_reason;
            return out;
        }
    }

    // 2b. Explicit mod ID / failure message patterns:
    //     "Failure message: <Name> (<modid>)"
    //     "from mod <modid>" / "in mod '<modid>'" / "mod '<modid>'" / "caused by mod <modid>"
    static const std::regex kModPatterns[] = {
        std::regex(R"(Failure message:.*?\(([a-zA-Z0-9_\-]+)\))", std::regex::icase),
        std::regex(R"((?:from|in|by)\s+mod\s+['"]?([a-zA-Z0-9_\-]+)['"]?)", std::regex::icase),
        std::regex(R"(mixin\s+config\s+([a-zA-Z0-9_\-\.]+)\.mixins\.json)", std::regex::icase),
        std::regex(R"(entrypoint\s+'[^']+'\s+for\s+mod\s+'([a-zA-Z0-9_\-]+)')", std::regex::icase)
    };

    std::vector<std::string> candidate_ids;
    for (const auto& rx : kModPatterns) {
        auto begin = std::sregex_iterator(combined.begin(), combined.end(), rx);
        auto end = std::sregex_iterator();
        for (auto it = begin; it != end; ++it) {
            if (it->size() >= 2) {
                std::string cid = Lower((*it)[1].str());
                if (!cid.empty() && cid != "minecraft" && cid != "forge" && cid != "neoforge" &&
                    cid != "fabric" && cid != "fabricloader" && cid != "java") {
                    candidate_ids.push_back(cid);
                }
            }
        }
    }

    for (const auto& cid : candidate_ids) {
        for (const auto& m : mods) {
            std::string mid = Lower(m.mod_id);
            std::string fn = Lower(m.file_name);
            if ((!mid.empty() && mid == cid) || (cid.size() >= 4 && fn.find(cid) != std::string::npos)) {
                out.found = true;
                out.mod_file = m.file_name;
                out.mod_id = m.mod_id;
                out.mod_name = m.display_name;
                out.reason = crash_reason;
                return out;
            }
        }
    }

    // 2c. Stack trace package token match against installed mod IDs (prefer client-flagged mods first)
    for (int pass = 0; pass < 2; ++pass) {
        for (const auto& m : mods) {
            if (pass == 0 && !m.client_only) continue;
            std::string mid = Lower(m.mod_id);
            if (mid.size() < 4) continue;
            if (combined_low.find("." + mid + ".") != std::string::npos ||
                combined_low.find("/" + mid + "/") != std::string::npos) {
                out.found = true;
                out.mod_file = m.file_name;
                out.mod_id = m.mod_id;
                out.mod_name = m.display_name;
                out.reason = crash_reason;
                return out;
            }
        }
    }

    return out;
}

// =============================================================================
// Server Players Management (ops.json, whitelist.json, banned-players.json)
// =============================================================================
ServerPlayersState ServerManager::LoadPlayersState(const std::filesystem::path& server_dir) {
    ServerPlayersState st;

    std::map<std::string, ServerPlayerEntry> known_by_lower;
    auto upsert_known = [&](const std::string& name, const std::string& uuid) -> ServerPlayerEntry& {
        std::string key = Lower(name);
        auto& entry = known_by_lower[key];
        if (entry.name.empty()) entry.name = name;
        if (entry.uuid.empty() && !uuid.empty()) entry.uuid = uuid;
        return entry;
    };

    // 1. Players who have joined before (usercache.json written automatically by Minecraft server)
    for (const auto& it : ReadJsonArrayFile(server_dir / "usercache.json")) {
        if (!it.is_object()) continue;
        std::string name = it.value("name", "");
        std::string uuid = it.value("uuid", "");
        if (name.empty()) continue;
        auto& k = upsert_known(name, uuid);
        k.last_seen = it.value("expiresOn", "");
    }

    for (const auto& it : ReadJsonArrayFile(server_dir / "ops.json")) {
        if (!it.is_object()) continue;
        ServerPlayerEntry e;
        e.uuid = it.value("uuid", "");
        e.name = it.value("name", "");
        e.op_level = it.value("level", 4);
        e.bypasses_limit = it.value("bypassesPlayerLimit", false);
        e.is_op = true;
        if (!e.name.empty()) {
            auto& k = upsert_known(e.name, e.uuid);
            k.is_op = true;
            k.op_level = e.op_level;
            st.ops.push_back(std::move(e));
        }
    }

    for (const auto& it : ReadJsonArrayFile(server_dir / "whitelist.json")) {
        if (!it.is_object()) continue;
        ServerPlayerEntry e;
        e.uuid = it.value("uuid", "");
        e.name = it.value("name", "");
        e.is_whitelisted = true;
        if (!e.name.empty()) {
            auto& k = upsert_known(e.name, e.uuid);
            k.is_whitelisted = true;
            st.whitelist.push_back(std::move(e));
        }
    }

    for (const auto& it : ReadJsonArrayFile(server_dir / "banned-players.json")) {
        if (!it.is_object()) continue;
        ServerPlayerEntry e;
        e.uuid = it.value("uuid", "");
        e.name = it.value("name", "");
        e.ban_created = it.value("created", "");
        e.ban_reason = it.value("reason", "Banned by an operator.");
        e.is_banned = true;
        if (!e.name.empty()) {
            auto& k = upsert_known(e.name, e.uuid);
            k.is_banned = true;
            k.ban_reason = e.ban_reason;
            st.banned.push_back(std::move(e));
        }
    }

    for (auto& [_, entry] : known_by_lower) {
        st.known_players.push_back(std::move(entry));
    }
    std::sort(st.known_players.begin(), st.known_players.end(), [](const ServerPlayerEntry& a, const ServerPlayerEntry& b) {
        return Lower(a.name) < Lower(b.name);
    });

    return st;
}

std::string ServerManager::ResolvePlayerUuid(const std::string& username, bool online_mode) {
    std::string trimmed = Trim(username);
    if (trimmed.empty()) return {};
    if (online_mode) {
        auto resp = http::Client::Get("https://api.mojang.com/users/profiles/minecraft/" + http::Client::UrlEncode(trimmed));
        if (resp.Ok()) {
            try {
                auto j = json::parse(resp.body);
                std::string raw_id = j.value("id", "");
                if (raw_id.size() == 32) {
                    return FormatDashedUuid(raw_id);
                }
            } catch (...) {}
        }
    }
    return OfflineFallbackUuid(trimmed);
}

bool ServerManager::AddOp(const std::filesystem::path& server_dir,
                          const std::string& username,
                          int level,
                          bool online_mode,
                          std::string& out_error) {
    std::string name = Trim(username);
    if (name.empty()) {
        out_error = "Username cannot be empty.";
        return false;
    }
    auto path = server_dir / "ops.json";
    auto arr = ReadJsonArrayFile(path);
    std::string low = Lower(name);
    for (auto& it : arr) {
        if (it.is_object() && Lower(it.value("name", "")) == low) {
            it["level"] = std::clamp(level, 1, 4);
            return WriteJsonFile(path, arr, out_error);
        }
    }
    arr.push_back({
        {"uuid", ResolvePlayerUuid(name, online_mode)},
        {"name", name},
        {"level", std::clamp(level, 1, 4)},
        {"bypassesPlayerLimit", false}
    });
    return WriteJsonFile(path, arr, out_error);
}

bool ServerManager::RemoveOp(const std::filesystem::path& server_dir,
                             const std::string& username,
                             std::string& out_error) {
    auto path = server_dir / "ops.json";
    auto arr = ReadJsonArrayFile(path);
    std::string low = Lower(Trim(username));
    json next = json::array();
    for (const auto& it : arr) {
        if (it.is_object() && Lower(it.value("name", "")) == low) continue;
        next.push_back(it);
    }
    return WriteJsonFile(path, next, out_error);
}

bool ServerManager::AddWhitelist(const std::filesystem::path& server_dir,
                                 const std::string& username,
                                 bool online_mode,
                                 std::string& out_error) {
    std::string name = Trim(username);
    if (name.empty()) {
        out_error = "Username cannot be empty.";
        return false;
    }
    auto path = server_dir / "whitelist.json";
    auto arr = ReadJsonArrayFile(path);
    std::string low = Lower(name);
    for (const auto& it : arr) {
        if (it.is_object() && Lower(it.value("name", "")) == low) return true;
    }
    arr.push_back({
        {"uuid", ResolvePlayerUuid(name, online_mode)},
        {"name", name}
    });
    return WriteJsonFile(path, arr, out_error);
}

bool ServerManager::RemoveWhitelist(const std::filesystem::path& server_dir,
                                    const std::string& username,
                                    std::string& out_error) {
    auto path = server_dir / "whitelist.json";
    auto arr = ReadJsonArrayFile(path);
    std::string low = Lower(Trim(username));
    json next = json::array();
    for (const auto& it : arr) {
        if (it.is_object() && Lower(it.value("name", "")) == low) continue;
        next.push_back(it);
    }
    return WriteJsonFile(path, next, out_error);
}

bool ServerManager::AddBan(const std::filesystem::path& server_dir,
                           const std::string& username,
                           const std::string& reason,
                           bool online_mode,
                           std::string& out_error) {
    std::string name = Trim(username);
    if (name.empty()) {
        out_error = "Username cannot be empty.";
        return false;
    }
    auto path = server_dir / "banned-players.json";
    auto arr = ReadJsonArrayFile(path);
    std::string low = Lower(name);
    for (const auto& it : arr) {
        if (it.is_object() && Lower(it.value("name", "")) == low) return true;
    }
    arr.push_back({
        {"uuid", ResolvePlayerUuid(name, online_mode)},
        {"name", name},
        {"created", CurrentUtcTimestampIso()},
        {"source", "Blaze Launcher"},
        {"expires", "forever"},
        {"reason", Trim(reason).empty() ? "Banned by an operator." : Trim(reason)}
    });
    return WriteJsonFile(path, arr, out_error);
}

bool ServerManager::RemoveBan(const std::filesystem::path& server_dir,
                              const std::string& username,
                              std::string& out_error) {
    auto path = server_dir / "banned-players.json";
    auto arr = ReadJsonArrayFile(path);
    std::string low = Lower(Trim(username));
    json next = json::array();
    for (const auto& it : arr) {
        if (it.is_object() && Lower(it.value("name", "")) == low) continue;
        next.push_back(it);
    }
    return WriteJsonFile(path, next, out_error);
}

} // namespace blaze::servers
