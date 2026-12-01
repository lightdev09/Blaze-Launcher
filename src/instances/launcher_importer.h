#pragma once

#include <atomic>
#include <filesystem>
#include <functional>
#include <string>
#include <vector>

namespace blaze::instances {

struct DetectedLauncher {
    std::string id;           // "prism", "multimc", "modrinth", "curseforge", "atlauncher", "official"
    std::string display_name; // "Prism Launcher", "Modrinth App", etc.
    std::filesystem::path root_dir;
    int instance_count = 0;
};

struct ExternalInstanceInfo {
    std::string id;
    std::string launcher_id;
    std::string launcher_name;
    std::string name;
    std::string mc_version;
    std::string loader = "Vanilla";
    std::string loader_version;
    std::filesystem::path source_dir;
    std::filesystem::path game_dir;
    std::filesystem::path icon_path;
    int mod_count = 0;
    int world_count = 0;
    int ram_mb = 4096;
    std::string extra_jvm_args;
};

using ImportProgressCallback = std::function<void(const std::string& status, int percent)>;

class LauncherImporter {
public:
    // Auto-detect installed external Minecraft launchers on this PC
    static std::vector<DetectedLauncher> DetectExternalLaunchers();

    // Scan a specific launcher directory (or auto-detect format when launcher_id == "custom")
    static std::vector<ExternalInstanceInfo> ScanLauncherDirectory(const std::string& launcher_id,
                                                                   const std::filesystem::path& root_dir);

    // Copy game data (mods, config, resourcepacks, shaderpacks, options.txt, servers.dat,
    // and optional saves/ & screenshots/) from an external instance into a Blaze instance directory.
    static bool ImportExternalInstance(const ExternalInstanceInfo& ext,
                                       const std::filesystem::path& target_game_dir,
                                       bool copy_saves,
                                       bool copy_screenshots,
                                       ImportProgressCallback on_progress,
                                       const std::atomic<bool>& cancel_flag,
                                       std::string& out_error);
};

} // namespace blaze::instances
