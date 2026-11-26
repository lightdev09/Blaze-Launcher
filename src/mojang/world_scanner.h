#pragma once

#include "instances/instance_manager.h"

#include <cstdint>
#include <filesystem>
#include <string>
#include <vector>

namespace blaze::mojang {

struct WorldInfo {
    std::string instance_id;
    std::string folder_name;
    std::string display_name;
    std::string game_mode;        // "Survival", "Creative", "Hardcore", "Adventure", "Spectator"
    std::string mc_version;       // Version read from level.dat (if present)
    int64_t last_played_ms = 0;
    std::string last_played_label;
    std::filesystem::path world_dir;
    std::string icon_file_url;    // file:/// URL to icon.png if present
    bool has_icon = false;
};

struct InstanceWorldsGroup {
    std::string instance_id;
    std::string instance_name;
    std::string mc_version;
    std::string loader;
    std::string badge;
    std::vector<WorldInfo> worlds;
};

class WorldScanner {
public:
    static std::vector<WorldInfo> ScanInstanceWorlds(const instances::Instance& inst,
                                                     const std::filesystem::path& game_dir);

    static std::vector<InstanceWorldsGroup> ScanAllGrouped(const instances::InstanceManager& manager);

    static bool DeleteWorld(const std::filesystem::path& world_dir, std::string& out_error);
};

} // namespace blaze::mojang
