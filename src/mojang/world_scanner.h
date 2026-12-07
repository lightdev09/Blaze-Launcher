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
    int64_t play_time_seconds = 0;
    std::string play_time_label;
    int64_t last_played_ms = 0;
    std::string last_played_label;
    std::filesystem::path world_dir;
    std::string icon_file_url;    // file:/// URL to icon.png if present
    bool has_icon = false;
};

struct InstanceServerEntry {
    std::string instance_id;
    std::string name;
    std::string address;
    std::string icon_data_url;    // data:image/png;base64,... if present
    bool has_icon = false;
    std::string motd;             // Plain MOTD text (for filtering/fallback)
    std::string motd_html;        // Rich HTML MOTD with Minecraft colors & styles intact
    bool online = false;
    int players_online = -1;
    int players_max = -1;
    int ping_ms = -1;
    int64_t play_time_seconds = 0;
    std::string play_time_label;
    int64_t last_played_ms = 0;
    std::string last_played_label;
};

struct InstanceWorldsGroup {
    std::string instance_id;
    std::string instance_name;
    std::string mc_version;
    std::string loader;
    std::string badge;
    std::vector<WorldInfo> worlds;
    std::vector<InstanceServerEntry> servers;
};

struct WorldBackupInfo {
    std::string file_name;
    std::filesystem::path file_path;
    uint64_t size_bytes = 0;
    std::string size_label;
    std::string created_label;
    int64_t modified_epoch = 0;
};

class WorldScanner {
public:
    static std::vector<WorldInfo> ScanInstanceWorlds(const instances::Instance& inst,
                                                     const std::filesystem::path& game_dir);

    static std::vector<InstanceServerEntry> ScanInstanceServers(const instances::Instance& inst,
                                                                const std::filesystem::path& game_dir);

    static bool PingMinecraftServer(const std::string& address,
                                    std::string& out_motd,
                                    std::string& out_motd_html,
                                    std::string& out_favicon_data_url,
                                    int& out_players_online,
                                    int& out_players_max,
                                    int& out_ping_ms);

    static std::string FormatPlayTime(int64_t seconds);
    static std::string FormatLastPlayedMs(int64_t ms);

    static std::vector<InstanceWorldsGroup> ScanAllGrouped(const instances::InstanceManager& manager);

    static bool DeleteWorld(const std::filesystem::path& world_dir, std::string& out_error);

    static std::filesystem::path WorldBackupsDir(const std::filesystem::path& instance_game_dir,
                                                 const std::string& world_folder);

    static std::vector<WorldBackupInfo> ListWorldBackups(const std::filesystem::path& instance_game_dir,
                                                         const std::string& world_folder);

    static bool CreateWorldBackup(const std::filesystem::path& world_dir,
                                  const std::filesystem::path& instance_game_dir,
                                  const std::string& world_folder,
                                  std::filesystem::path& out_backup_path,
                                  std::string& out_error);

    static bool RestoreWorldBackup(const std::filesystem::path& backup_zip,
                                   const std::filesystem::path& instance_game_dir,
                                   const std::string& world_folder,
                                   std::string& out_error);

    static bool DeleteWorldBackup(const std::filesystem::path& backup_zip, std::string& out_error);

    static bool ExportWorldZip(const std::filesystem::path& world_dir,
                               const std::filesystem::path& dest_zip,
                               std::string& out_error);

    static bool ImportWorldZip(const std::filesystem::path& source_zip,
                               const std::filesystem::path& saves_dir,
                               std::string& out_folder_name,
                               std::string& out_error);
};

} // namespace blaze::mojang
