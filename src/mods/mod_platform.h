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

struct ModpackVersionInfo {
    std::string version_id;
    std::string version_number;
    std::string name;
    std::string mc_version;
    std::string loader;
};

struct InstalledModpackSpec {
    std::string name;
    std::string mc_version;
    std::string loader = "Vanilla";
    std::string loader_version;
    std::string version_id;
    std::string version_number;
};

using ModProgressCallback = std::function<void(const std::string& stage, int percent)>;

class ModPlatform {
public:
    static bool SearchProjects(const std::string& platform,
                               const std::string& query,
                               const std::string& project_type,
                               const std::string& mc_version,
                               const std::string& loader,
                               const std::string& cf_api_key,
                               std::vector<ModSearchHit>& out_hits,
                               std::string& out_error);

    static bool FetchModpackVersions(const std::string& platform,
                                     const std::string& project_id,
                                     const std::string& cf_api_key,
                                     std::vector<ModpackVersionInfo>& out_versions,
                                     std::string& out_error);

    static bool InstallProjectToInstance(const std::string& platform,
                                         const std::string& project_id,
                                         const std::string& project_type,
                                         const std::filesystem::path& instance_game_dir,
                                         const std::string& mc_version,
                                         const std::string& loader,
                                         const std::string& cf_api_key,
                                         std::string& out_installed_filename,
                                         std::string& out_error);

    static bool DownloadAndExtractModpack(const std::string& platform,
                                          const std::string& project_id,
                                          const std::string& mc_version_filter,
                                          const std::string& cf_api_key,
                                          std::function<std::filesystem::path(const InstalledModpackSpec& spec)> create_instance_dir_fn,
                                          ModProgressCallback on_progress,
                                          const std::atomic<bool>& cancel_flag,
                                          InstalledModpackSpec& out_spec,
                                          std::string& out_error,
                                          const std::string& specific_version_id = "");

    static bool InstallModpackArchive(const std::filesystem::path& archive_path,
                                      const std::string& cf_api_key,
                                      std::function<std::filesystem::path(const InstalledModpackSpec& spec)> create_instance_dir_fn,
                                      ModProgressCallback on_progress,
                                      const std::atomic<bool>& cancel_flag,
                                      InstalledModpackSpec& out_spec,
                                      std::string& out_error);
};

} // namespace blaze::mods
