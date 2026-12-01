#include "instances/launcher_importer.h"
#include "core/paths.h"

#include <nlohmann/json.hpp>

#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <fstream>
#include <regex>
#include <set>
#include <sstream>

namespace blaze::instances {

namespace {

using json = nlohmann::json;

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

std::filesystem::path EnvPath(const wchar_t* wname, const char* cname) {
#ifdef _WIN32
    if (const wchar_t* v = _wgetenv(wname); v && *v) {
        return std::filesystem::path(v);
    }
    (void)cname;
#else
    (void)wname;
    if (const char* v = std::getenv(cname); v && *v) {
        return std::filesystem::path(v);
    }
#endif
    return {};
}

int CountModsInGameDir(const std::filesystem::path& game_dir) {
    std::error_code ec;
    auto mods_dir = game_dir / "mods";
    if (!std::filesystem::exists(mods_dir, ec) || !std::filesystem::is_directory(mods_dir, ec)) return 0;
    int count = 0;
    for (const auto& e : std::filesystem::directory_iterator(mods_dir, ec)) {
        if (!e.is_regular_file(ec)) continue;
        std::string low = Lower(e.path().filename().string());
        if ((low.size() >= 4 && low.substr(low.size() - 4) == ".jar") ||
            (low.size() >= 13 && low.substr(low.size() - 13) == ".jar.disabled")) {
            ++count;
        }
    }
    return count;
}

int CountWorldsInGameDir(const std::filesystem::path& game_dir) {
    std::error_code ec;
    auto saves_dir = game_dir / "saves";
    if (!std::filesystem::exists(saves_dir, ec) || !std::filesystem::is_directory(saves_dir, ec)) return 0;
    int count = 0;
    for (const auto& e : std::filesystem::directory_iterator(saves_dir, ec)) {
        if (e.is_directory(ec) && std::filesystem::exists(e.path() / "level.dat", ec)) {
            ++count;
        }
    }
    return count;
}

std::filesystem::path FindIconInFolder(const std::filesystem::path& dir) {
    std::error_code ec;
    for (const char* name : {"icon.png", "icon.jpg", "icon.webp", "instance.png"}) {
        auto p = dir / name;
        if (std::filesystem::exists(p, ec) && std::filesystem::is_regular_file(p, ec)) {
            return p;
        }
    }
    return {};
}

// Parse combined version IDs like "fabric-loader-0.16.10-1.21.4", "1.20.1-forge-47.3.0", "neoforge-21.1.72"
void ParseCombinedVersionId(const std::string& raw_ver,
                            std::string& out_mc,
                            std::string& out_loader,
                            std::string& out_loader_ver) {
    std::string v = Trim(raw_ver);
    std::string low = Lower(v);
    if (v.empty()) return;

    if (low.rfind("fabric-loader-", 0) == 0) {
        out_loader = "Fabric";
        std::string rest = v.substr(14);
        size_t dash = rest.find('-');
        if (dash != std::string::npos) {
            out_loader_ver = rest.substr(0, dash);
            out_mc = rest.substr(dash + 1);
        }
        return;
    }
    if (low.rfind("quilt-loader-", 0) == 0) {
        out_loader = "Quilt";
        std::string rest = v.substr(13);
        size_t dash = rest.find('-');
        if (dash != std::string::npos) {
            out_loader_ver = rest.substr(0, dash);
            out_mc = rest.substr(dash + 1);
        }
        return;
    }
    if (low.rfind("neoforge-", 0) == 0) {
        out_loader = "NeoForge";
        out_loader_ver = v.substr(9);
        // NeoForge 21.1.x -> MC 1.21.1, 20.4.x -> MC 1.20.4
        std::smatch m;
        if (std::regex_search(out_loader_ver, m, std::regex(R"(^(\d+)\.(\d+))"))) {
            int maj = std::stoi(m[1].str());
            int min = std::stoi(m[2].str());
            if (maj >= 20 && maj <= 25) {
                out_mc = (min == 0) ? ("1." + std::to_string(maj)) : ("1." + std::to_string(maj) + "." + std::to_string(min));
            }
        }
        return;
    }
    size_t forge_pos = low.find("-forge-");
    if (forge_pos != std::string::npos) {
        out_loader = "Forge";
        out_mc = v.substr(0, forge_pos);
        out_loader_ver = v.substr(forge_pos + 7);
        return;
    }
    if (low != "latest-release" && low != "latest-snapshot") {
        out_mc = v;
    }
}

void ParseCurseForgeModLoaderName(const std::string& raw, std::string& out_loader, std::string& out_ver) {
    std::string low = Lower(Trim(raw));
    if (low.rfind("fabric-", 0) == 0) {
        out_loader = "Fabric";
        out_ver = raw.substr(7);
    } else if (low.rfind("quilt-", 0) == 0) {
        out_loader = "Quilt";
        out_ver = raw.substr(6);
    } else if (low.rfind("neoforge-", 0) == 0) {
        out_loader = "NeoForge";
        out_ver = raw.substr(9);
    } else if (low.rfind("forge-", 0) == 0) {
        out_loader = "Forge";
        out_ver = raw.substr(6);
    }
}

// Heuristic detection of MC version & loader from logs/latest.log or .fabric/remappedJars
void InferVersionAndLoaderFromGameDir(const std::filesystem::path& game_dir,
                                      std::string& io_mc,
                                      std::string& io_loader,
                                      std::string& io_loader_ver) {
    std::error_code ec;

    // 1. Check .fabric/remappedJars/minecraft-<ver>-...
    auto remapped = game_dir / ".fabric" / "remappedJars";
    if (std::filesystem::exists(remapped, ec) && std::filesystem::is_directory(remapped, ec)) {
        if (io_loader == "Vanilla" || io_loader.empty()) io_loader = "Fabric";
        for (const auto& e : std::filesystem::directory_iterator(remapped, ec)) {
            std::string fn = e.path().filename().string();
            std::smatch m;
            if (std::regex_search(fn, m, std::regex(R"(minecraft-([0-9]+\.[0-9]+(?:\.[0-9]+)?)-)"))) {
                if (io_mc.empty()) io_mc = m[1].str();
                break;
            }
        }
    }

    // 2. Check logs/latest.log first 40 lines for Fabric/Quilt/NeoForge/Forge/Minecraft version
    auto latest_log = game_dir / "logs" / "latest.log";
    if (std::filesystem::exists(latest_log, ec)) {
        std::ifstream ifs(latest_log);
        std::string line;
        int lines_read = 0;
        while (ifs && std::getline(ifs, line) && lines_read++ < 60) {
            std::smatch m;
            if (std::regex_search(line, m, std::regex(R"(Loading Minecraft ([0-9]+\.[0-9]+(?:\.[0-9]+)?) with Fabric Loader ([0-9A-Za-z._+-]+))"))) {
                if (io_mc.empty()) io_mc = m[1].str();
                if (io_loader == "Vanilla" || io_loader.empty()) io_loader = "Fabric";
                if (io_loader_ver.empty()) io_loader_ver = m[2].str();
                break;
            }
            if (std::regex_search(line, m, std::regex(R"(Loading Minecraft ([0-9]+\.[0-9]+(?:\.[0-9]+)?) with Quilt Loader ([0-9A-Za-z._+-]+))"))) {
                if (io_mc.empty()) io_mc = m[1].str();
                if (io_loader == "Vanilla" || io_loader.empty()) io_loader = "Quilt";
                if (io_loader_ver.empty()) io_loader_ver = m[2].str();
                break;
            }
            if (line.find("NeoForge") != std::string::npos || line.find("neoforge") != std::string::npos) {
                if (io_loader == "Vanilla" || io_loader.empty()) io_loader = "NeoForge";
            } else if (line.find("MinecraftForge") != std::string::npos || line.find("fml.loading") != std::string::npos) {
                if (io_loader == "Vanilla" || io_loader.empty()) io_loader = "Forge";
            }
            if (io_mc.empty() && std::regex_search(line, m, std::regex(R"(--version[,\s]+([0-9]+\.[0-9]+(?:\.[0-9]+)?))"))) {
                io_mc = m[1].str();
            }
        }
    }

    // 3. Check config/neoforge-common.toml or fml.toml as fallback hint
    if (io_loader == "Vanilla" || io_loader.empty()) {
        if (std::filesystem::exists(game_dir / "config" / "neoforge-client.toml", ec)) io_loader = "NeoForge";
        else if (std::filesystem::exists(game_dir / "config" / "forge-client.toml", ec)) io_loader = "Forge";
        else if (std::filesystem::exists(game_dir / "config" / "fabric", ec)) io_loader = "Fabric";
    }
}

bool TryParsePrismOrMultiMcFolder(const std::filesystem::path& inst_dir,
                                  const std::string& launcher_id,
                                  const std::string& launcher_name,
                                  ExternalInstanceInfo& out) {
    std::error_code ec;
    auto cfg_path = inst_dir / "instance.cfg";
    auto pack_path = inst_dir / "mmc-pack.json";
    if (!std::filesystem::exists(cfg_path, ec) && !std::filesystem::exists(pack_path, ec)) {
        return false;
    }

    std::filesystem::path game_dir = inst_dir / ".minecraft";
    if (!std::filesystem::exists(game_dir, ec)) {
        game_dir = inst_dir / "minecraft";
    }
    if (!std::filesystem::exists(game_dir, ec)) {
        game_dir = inst_dir;
    }

    out = ExternalInstanceInfo{};
    out.launcher_id = launcher_id;
    out.launcher_name = launcher_name;
    out.source_dir = inst_dir;
    out.game_dir = game_dir;
    out.name = inst_dir.filename().string();
    out.id = launcher_id + ":" + inst_dir.filename().string();

    // Parse instance.cfg (key=value INI)
    if (std::ifstream ifs(cfg_path); ifs) {
        std::string line;
        while (std::getline(ifs, line)) {
            size_t eq = line.find('=');
            if (eq == std::string::npos) continue;
            std::string k = Trim(line.substr(0, eq));
            std::string v = Trim(line.substr(eq + 1));
            if (k == "name" && !v.empty()) out.name = v;
            else if (k == "MaxMemAlloc" && !v.empty()) {
                try { out.ram_mb = std::clamp(std::stoi(v), 1024, 32768); } catch (...) {}
            } else if (k == "JvmArgs" && !v.empty()) {
                out.extra_jvm_args = v;
            }
        }
    }

    // Parse mmc-pack.json components
    if (std::ifstream ifs(pack_path); ifs) {
        try {
            json pj;
            ifs >> pj;
            if (pj.contains("components") && pj["components"].is_array()) {
                for (const auto& comp : pj["components"]) {
                    std::string uid = comp.value("uid", "");
                    std::string ver = comp.value("version", "");
                    if (uid == "net.minecraft") {
                        out.mc_version = ver;
                    } else if (uid == "net.fabricmc.fabric-loader") {
                        out.loader = "Fabric";
                        out.loader_version = ver;
                    } else if (uid == "org.quiltmc.quilt-loader") {
                        out.loader = "Quilt";
                        out.loader_version = ver;
                    } else if (uid == "net.neoforged") {
                        out.loader = "NeoForge";
                        out.loader_version = ver;
                    } else if (uid == "net.minecraftforge") {
                        out.loader = "Forge";
                        out.loader_version = ver;
                    }
                }
            }
        } catch (...) {}
    }

    if (out.mc_version.empty()) {
        InferVersionAndLoaderFromGameDir(game_dir, out.mc_version, out.loader, out.loader_version);
    }
    if (out.mc_version.empty()) out.mc_version = "1.21.4";
    out.icon_path = FindIconInFolder(inst_dir);
    out.mod_count = CountModsInGameDir(game_dir);
    out.world_count = CountWorldsInGameDir(game_dir);
    return true;
}

bool TryParseCurseForgeFolder(const std::filesystem::path& inst_dir, ExternalInstanceInfo& out) {
    std::error_code ec;
    auto meta_path = inst_dir / "minecraftinstance.json";
    if (!std::filesystem::exists(meta_path, ec)) return false;

    out = ExternalInstanceInfo{};
    out.launcher_id = "curseforge";
    out.launcher_name = "CurseForge App";
    out.source_dir = inst_dir;
    out.game_dir = inst_dir;
    out.name = inst_dir.filename().string();
    out.id = "curseforge:" + inst_dir.filename().string();

    if (std::ifstream ifs(meta_path); ifs) {
        try {
            json j;
            ifs >> j;
            std::string nm = j.value("name", "");
            if (!nm.empty()) out.name = nm;
            out.mc_version = j.value("gameVersion", "");
            if (out.mc_version.empty() && j.contains("baseModLoader") && j["baseModLoader"].is_object()) {
                out.mc_version = j["baseModLoader"].value("minecraftVersion", "");
            }
            if (j.contains("baseModLoader") && j["baseModLoader"].is_object()) {
                std::string ldr_name = j["baseModLoader"].value("name", "");
                ParseCurseForgeModLoaderName(ldr_name, out.loader, out.loader_version);
            }
            int alloc = j.value("allocatedMemory", 0);
            if (alloc >= 1024) out.ram_mb = std::clamp(alloc, 1024, 32768);
        } catch (...) {}
    }

    if (out.mc_version.empty()) {
        InferVersionAndLoaderFromGameDir(inst_dir, out.mc_version, out.loader, out.loader_version);
    }
    if (out.mc_version.empty()) out.mc_version = "1.21.4";
    out.icon_path = FindIconInFolder(inst_dir);
    out.mod_count = CountModsInGameDir(inst_dir);
    out.world_count = CountWorldsInGameDir(inst_dir);
    return true;
}

bool TryParseAtLauncherFolder(const std::filesystem::path& inst_dir, ExternalInstanceInfo& out) {
    std::error_code ec;
    auto meta_path = inst_dir / "instance.json";
    if (!std::filesystem::exists(meta_path, ec)) return false;

    out = ExternalInstanceInfo{};
    out.launcher_id = "atlauncher";
    out.launcher_name = "ATLauncher";
    out.source_dir = inst_dir;
    out.game_dir = inst_dir;
    out.name = inst_dir.filename().string();
    out.id = "atlauncher:" + inst_dir.filename().string();

    if (std::ifstream ifs(meta_path); ifs) {
        try {
            json j;
            ifs >> j;
            out.mc_version = j.value("id", "");
            if (j.contains("launcher") && j["launcher"].is_object()) {
                const auto& l = j["launcher"];
                std::string nm = l.value("name", "");
                if (!nm.empty()) out.name = nm;
                if (l.contains("loaderVersion") && l["loaderVersion"].is_object()) {
                    std::string t = Lower(l["loaderVersion"].value("type", ""));
                    std::string v = l["loaderVersion"].value("version", "");
                    if (t == "fabric") out.loader = "Fabric";
                    else if (t == "quilt") out.loader = "Quilt";
                    else if (t == "neoforge") out.loader = "NeoForge";
                    else if (t == "forge") out.loader = "Forge";
                    out.loader_version = v;
                }
                int max_mem = l.value("maximumMemory", 0);
                if (max_mem >= 1024) out.ram_mb = std::clamp(max_mem, 1024, 32768);
            }
        } catch (...) {}
    }

    if (out.mc_version.empty()) {
        InferVersionAndLoaderFromGameDir(inst_dir, out.mc_version, out.loader, out.loader_version);
    }
    if (out.mc_version.empty()) out.mc_version = "1.21.4";
    out.icon_path = FindIconInFolder(inst_dir);
    out.mod_count = CountModsInGameDir(inst_dir);
    out.world_count = CountWorldsInGameDir(inst_dir);
    return true;
}

bool TryParseModrinthProfileFolder(const std::filesystem::path& inst_dir, ExternalInstanceInfo& out) {
    std::error_code ec;
    if (!std::filesystem::is_directory(inst_dir, ec)) return false;

    // Modrinth profiles contain mods/, saves/, options.txt, profile.json, or .fabric/
    bool looks_like_profile =
        std::filesystem::exists(inst_dir / "profile.json", ec) ||
        std::filesystem::exists(inst_dir / "mods", ec) ||
        std::filesystem::exists(inst_dir / "saves", ec) ||
        std::filesystem::exists(inst_dir / "options.txt", ec) ||
        std::filesystem::exists(inst_dir / "config", ec);
    if (!looks_like_profile) return false;

    out = ExternalInstanceInfo{};
    out.launcher_id = "modrinth";
    out.launcher_name = "Modrinth App";
    out.source_dir = inst_dir;
    out.game_dir = inst_dir;
    out.name = inst_dir.filename().string();
    out.id = "modrinth:" + inst_dir.filename().string();

    auto prof_json = inst_dir / "profile.json";
    if (std::ifstream ifs(prof_json); ifs) {
        try {
            json j;
            ifs >> j;
            if (j.contains("metadata") && j["metadata"].is_object()) {
                const auto& m = j["metadata"];
                std::string nm = m.value("name", "");
                if (!nm.empty()) out.name = nm;
                out.mc_version = m.value("game_version", "");
                std::string ldr = Lower(m.value("loader", ""));
                if (ldr == "fabric") out.loader = "Fabric";
                else if (ldr == "quilt") out.loader = "Quilt";
                else if (ldr == "neoforge") out.loader = "NeoForge";
                else if (ldr == "forge") out.loader = "Forge";
                if (m.contains("loader_version") && m["loader_version"].is_object()) {
                    out.loader_version = m["loader_version"].value("id", "");
                } else if (m.contains("loader_version") && m["loader_version"].is_string()) {
                    out.loader_version = m["loader_version"].get<std::string>();
                }
            } else {
                std::string nm = j.value("name", "");
                if (!nm.empty()) out.name = nm;
                out.mc_version = j.value("game_version", "");
                std::string ldr = Lower(j.value("loader", ""));
                if (ldr == "fabric") out.loader = "Fabric";
                else if (ldr == "quilt") out.loader = "Quilt";
                else if (ldr == "neoforge") out.loader = "NeoForge";
                else if (ldr == "forge") out.loader = "Forge";
                out.loader_version = j.value("loader_version", "");
            }
        } catch (...) {}
    }

    if (out.mc_version.empty() || out.loader == "Vanilla") {
        InferVersionAndLoaderFromGameDir(inst_dir, out.mc_version, out.loader, out.loader_version);
    }
    if (out.mc_version.empty()) out.mc_version = "1.21.4";
    out.icon_path = FindIconInFolder(inst_dir);
    out.mod_count = CountModsInGameDir(inst_dir);
    out.world_count = CountWorldsInGameDir(inst_dir);
    return true;
}

std::vector<ExternalInstanceInfo> ScanOfficialMinecraftDir(const std::filesystem::path& mc_dir) {
    std::vector<ExternalInstanceInfo> out;
    std::error_code ec;
    auto prof_file = mc_dir / "launcher_profiles.json";
    if (!std::filesystem::exists(prof_file, ec)) return out;

    std::ifstream ifs(prof_file);
    if (!ifs) return out;
    try {
        json j;
        ifs >> j;
        if (!j.contains("profiles") || !j["profiles"].is_object()) return out;
        for (auto it = j["profiles"].begin(); it != j["profiles"].end(); ++it) {
            const auto& p = it.value();
            if (!p.is_object()) continue;
            ExternalInstanceInfo info;
            info.launcher_id = "official";
            info.launcher_name = "Official Minecraft Launcher";
            info.id = "official:" + it.key();
            info.name = p.value("name", it.key());
            if (info.name.empty()) {
                std::string type = p.value("type", "");
                info.name = (type == "latest-release") ? "Latest Release" :
                            (type == "latest-snapshot") ? "Latest Snapshot" : it.key();
            }

            std::string gdir_str = p.value("gameDir", "");
            info.game_dir = gdir_str.empty() ? mc_dir : std::filesystem::path(paths::Utf8ToWide(gdir_str));
            info.source_dir = info.game_dir;
            if (!std::filesystem::exists(info.game_dir, ec)) continue;

            std::string last_ver = p.value("lastVersionId", "");
            ParseCombinedVersionId(last_ver, info.mc_version, info.loader, info.loader_version);
            if (info.mc_version.empty()) {
                InferVersionAndLoaderFromGameDir(info.game_dir, info.mc_version, info.loader, info.loader_version);
            }
            if (info.mc_version.empty()) info.mc_version = "1.21.4";
            info.extra_jvm_args = p.value("javaArgs", "");
            info.mod_count = CountModsInGameDir(info.game_dir);
            info.world_count = CountWorldsInGameDir(info.game_dir);
            out.push_back(std::move(info));
        }
    } catch (...) {}
    return out;
}

} // namespace

std::vector<DetectedLauncher> LauncherImporter::DetectExternalLaunchers() {
    std::vector<DetectedLauncher> found;
    std::error_code ec;

    auto appdata = EnvPath(L"APPDATA", "HOME");
    auto userprofile = EnvPath(L"USERPROFILE", "HOME");

    struct Candidate {
        std::string id;
        std::string name;
        std::vector<std::filesystem::path> paths;
    };

    std::vector<Candidate> candidates = {
        {"prism", "Prism Launcher", {
            appdata / "PrismLauncher" / "instances",
            userprofile / "PrismLauncher" / "instances"
        }},
        {"modrinth", "Modrinth App", {
            appdata / "ModrinthApp" / "profiles",
            appdata / "com.modrinth.theseus" / "profiles"
        }},
        {"curseforge", "CurseForge App", {
            userprofile / "curseforge" / "minecraft" / "Instances",
            userprofile / "Documents" / "curseforge" / "minecraft" / "Instances"
        }},
        {"atlauncher", "ATLauncher", {
            appdata / "ATLauncher" / "instances"
        }},
        {"multimc", "MultiMC", {
            appdata / "MultiMC" / "instances",
            userprofile / "MultiMC" / "instances"
        }},
        {"official", "Official Minecraft", {
            appdata / ".minecraft"
        }}
    };

    for (const auto& c : candidates) {
        for (const auto& p : c.paths) {
            if (p.empty() || !std::filesystem::exists(p, ec) || !std::filesystem::is_directory(p, ec)) continue;
            auto scanned = ScanLauncherDirectory(c.id, p);
            if (!scanned.empty()) {
                DetectedLauncher dl;
                dl.id = c.id;
                dl.display_name = c.name;
                dl.root_dir = p;
                dl.instance_count = static_cast<int>(scanned.size());
                found.push_back(std::move(dl));
                break;
            }
        }
    }

    return found;
}

std::vector<ExternalInstanceInfo> LauncherImporter::ScanLauncherDirectory(const std::string& launcher_id,
                                                                          const std::filesystem::path& root_dir) {
    std::vector<ExternalInstanceInfo> out;
    std::error_code ec;
    if (root_dir.empty() || !std::filesystem::exists(root_dir, ec) || !std::filesystem::is_directory(root_dir, ec)) {
        return out;
    }

    std::string lid = Lower(launcher_id);

    // If user picked a launcher root that contains an "instances" or "profiles" folder, descend cleanly
    std::filesystem::path scan_root = root_dir;
    if (lid == "custom") {
        if (std::filesystem::exists(root_dir / "launcher_profiles.json", ec)) {
            return ScanOfficialMinecraftDir(root_dir);
        }
        // Check if user directly selected a single instance directory
        ExternalInstanceInfo single;
        if (TryParsePrismOrMultiMcFolder(root_dir, "prism", "Prism / MultiMC", single) ||
            TryParseCurseForgeFolder(root_dir, single) ||
            TryParseAtLauncherFolder(root_dir, single)) {
            out.push_back(std::move(single));
            return out;
        }
        if (std::filesystem::exists(root_dir / "instances", ec) && std::filesystem::is_directory(root_dir / "instances", ec)) {
            scan_root = root_dir / "instances";
        } else if (std::filesystem::exists(root_dir / "profiles", ec) && std::filesystem::is_directory(root_dir / "profiles", ec)) {
            scan_root = root_dir / "profiles";
        } else if (std::filesystem::exists(root_dir / "Instances", ec) && std::filesystem::is_directory(root_dir / "Instances", ec)) {
            scan_root = root_dir / "Instances";
        }
    }

    if (lid == "official") {
        return ScanOfficialMinecraftDir(scan_root);
    }

    for (const auto& entry : std::filesystem::directory_iterator(scan_root, ec)) {
        if (!entry.is_directory(ec)) continue;
        std::string fname = entry.path().filename().string();
        if (fname.empty() || fname.front() == '.' || fname == "_LAUNCHER_TEMP") continue;

        ExternalInstanceInfo info;
        bool matched = false;
        if (lid == "prism") {
            matched = TryParsePrismOrMultiMcFolder(entry.path(), "prism", "Prism Launcher", info);
        } else if (lid == "multimc") {
            matched = TryParsePrismOrMultiMcFolder(entry.path(), "multimc", "MultiMC", info);
        } else if (lid == "curseforge") {
            matched = TryParseCurseForgeFolder(entry.path(), info);
        } else if (lid == "atlauncher") {
            matched = TryParseAtLauncherFolder(entry.path(), info);
        } else if (lid == "modrinth") {
            matched = TryParseModrinthProfileFolder(entry.path(), info);
        } else {
            // Auto-detect any format for custom directory browse
            matched = TryParsePrismOrMultiMcFolder(entry.path(), "prism", "Prism / MultiMC", info) ||
                      TryParseCurseForgeFolder(entry.path(), info) ||
                      TryParseAtLauncherFolder(entry.path(), info) ||
                      TryParseModrinthProfileFolder(entry.path(), info);
        }
        if (matched) {
            out.push_back(std::move(info));
        }
    }

    // Fallback: if custom folder itself is a plain .minecraft game folder (with mods/ or saves/)
    if (out.empty() && lid == "custom") {
        ExternalInstanceInfo plain;
        if (TryParseModrinthProfileFolder(root_dir, plain)) {
            plain.launcher_id = "custom";
            plain.launcher_name = "Local Folder";
            plain.id = "custom:" + root_dir.filename().string();
            out.push_back(std::move(plain));
        }
    }

    std::sort(out.begin(), out.end(), [](const ExternalInstanceInfo& a, const ExternalInstanceInfo& b) {
        return Lower(a.name) < Lower(b.name);
    });
    return out;
}

bool LauncherImporter::ImportExternalInstance(const ExternalInstanceInfo& ext,
                                              const std::filesystem::path& target_game_dir,
                                              bool copy_saves,
                                              bool copy_screenshots,
                                              ImportProgressCallback on_progress,
                                              const std::atomic<bool>& cancel_flag,
                                              std::string& out_error) {
    auto report = [&](const std::string& st, int pct) {
        if (on_progress) on_progress(st, pct);
    };

    std::error_code ec;
    if (!std::filesystem::exists(ext.game_dir, ec) || !std::filesystem::is_directory(ext.game_dir, ec)) {
        out_error = "Source instance game directory no longer exists: " + ext.game_dir.string();
        return false;
    }

    std::filesystem::create_directories(target_game_dir, ec);
    report("Scanning files in '" + ext.name + "'...", 6);

    std::vector<std::string> subdirs = {"mods", "config", "resourcepacks", "shaderpacks", "datapacks", "schematics"};
    if (copy_saves) subdirs.push_back("saves");
    if (copy_screenshots) subdirs.push_back("screenshots");

    std::vector<std::pair<std::filesystem::path, std::filesystem::path>> files_to_copy;

    for (const auto& sub : subdirs) {
        auto src_sub = ext.game_dir / sub;
        if (!std::filesystem::exists(src_sub, ec) || !std::filesystem::is_directory(src_sub, ec)) continue;
        for (const auto& entry : std::filesystem::recursive_directory_iterator(
                 src_sub, std::filesystem::directory_options::skip_permission_denied, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            if (entry.path().filename().string() == "session.lock") continue;
            auto rel = std::filesystem::relative(entry.path(), ext.game_dir, ec);
            if (ec || rel.empty()) continue;
            files_to_copy.emplace_back(entry.path(), target_game_dir / rel);
        }
    }

    for (const char* root_file : {"options.txt", "servers.dat", "optionsof.txt", "optionsshaders.txt"}) {
        auto fp = ext.game_dir / root_file;
        if (std::filesystem::exists(fp, ec) && std::filesystem::is_regular_file(fp, ec)) {
            files_to_copy.emplace_back(fp, target_game_dir / root_file);
        }
    }

    const size_t total = files_to_copy.size();
    size_t done = 0;
    for (const auto& [src, dst] : files_to_copy) {
        if (cancel_flag.load()) {
            out_error = "Import cancelled.";
            return false;
        }
        std::filesystem::create_directories(dst.parent_path(), ec);
        std::filesystem::remove(dst, ec);
        ec.clear();
        std::filesystem::copy_file(src, dst, std::filesystem::copy_options::overwrite_existing, ec);
        ++done;
        if (done == total || (done % 12) == 0) {
            int pct = 12 + static_cast<int>((static_cast<double>(done) / std::max<size_t>(1, total)) * 84.0);
            report("Copying files (" + std::to_string(done) + "/" + std::to_string(total) + ")...", pct);
        }
    }

    report("Imported '" + ext.name + "' (" + std::to_string(done) + " files).", 100);
    return true;
}

} // namespace blaze::instances
