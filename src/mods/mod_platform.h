#pragma once

#include <atomic>
#include <cstdint>
#include <filesystem>
#include <functional>
#include <string>
#include <vector>

namespace blaze::mods {

struct ModSearchHit {
    std::string platform;     // "modrinth" or "curseforge"
    std::string project_id;   // Modrinth id/slug or CurseForge numeric modId
    std::string slug;
    std::string title;
    std::string author;
    std::string summary;
    std::string icon_url;
    std::string project_type; // "mod", "modpack", "resourcepack", "shader"
    uint64_t downloads = 0;
};

struct InstalledModpackSpec {
    std::string name;
    std::string mc_version;
    std::string loader = "Vanilla";
    std::string loader_version;
};

using ModProgressCallback = std::function<void(const std::string& stage, int percent)>;

class ModPlatform {
public:
    // Search Modrinth API v2 or CurseForge Core API v1
    static bool SearchProjects(const std::string& platform,
                               const std::string& query,
                               const std::string& project_type,
                               const std::string& mc_version,
                               const std::string& loader,
                               const std::string& cf_api_key,
                               std::vector<ModSearchHit>& out_hits,
                               std::string& out_error);

    // Resolve best matching file and download into <game_dir>/{mods,resourcepacks,shaderpacks}
    static bool InstallProjectToInstance(const std::string& platform,
                                         const std::string& project_id,
                                         const std::string& project_type,
                                         const std::filesystem::path& instance_game_dir,
                                         const std::string& mc_version,
                                         const std::string& loader,
                                         const std::string& cf_api_key,
                                         std::string& out_installed_filename,
                                         std::string& out_error);

    // Download latest modpack archive (.mrpack or CurseForge .zip) from Modrinth/CurseForge
    // to a temp file and extract/install it into a newly created instance directory.
    static bool DownloadAndExtractModpack(const std::string& platform,
                                          const std::string& project_id,
                                          const std::string& mc_version_filter,
                                          const std::string& cf_api_key,
                                          std::function<std::filesystem::path(const InstalledModpackSpec& spec)> create_instance_dir_fn,
                                          ModProgressCallback on_progress,
                                          const std::atomic<bool>& cancel_flag,
                                          InstalledModpackSpec& out_spec,
                                          std::string& out_error);

    // Install a local .mrpack (Modrinth) or .zip (CurseForge manifest.json) modpack archive
    static bool InstallModpackArchive(const std::filesystem::path& archive_path,
                                      const std::string& cf_api_key,
                                      std::function<std::filesystem::path(const InstalledModpackSpec& spec)> create_instance_dir_fn,
                                      ModProgressCallback on_progress,
                                      const std::atomic<bool>& cancel_flag,
                                      InstalledModpackSpec& out_spec,
                                      std::string& out_error);
};

} // namespace blaze::mods
