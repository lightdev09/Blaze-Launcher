#pragma once

#include <atomic>
#include <cstdint>
#include <filesystem>
#include <functional>
#include <map>
#include <set>
#include <string>
#include <utility>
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
    bool is_modpack = true;
    int kept_files = 0;
    int downloaded_files = 0;
    int removed_files = 0;
};

struct InstalledContentMeta {
    std::string category;        // "mods", "resourcepacks", "shaderpacks"
    std::string platform;        // "modrinth" or "curseforge"
    std::string project_id;      // Modrinth project_id or CurseForge numeric modId
    std::string slug;
    std::string title;
    std::string author;
    std::string icon_url;
    std::string version_id;      // Installed Modrinth version_id or CurseForge file_id
    std::string version_number;
    std::string file_name;       // Base filename without ".disabled"
    std::string sha1;            // Lowercase hex SHA-1 digest of installed file
    std::string installed_loader;
    bool pinned = false;         // When true, skipped by Update All & Bulk Update
    bool has_update = false;
    std::string latest_version_id;
    std::string latest_version_number;
};

struct ProjectGalleryImage {
    std::string url;
    std::string raw_url;
    std::string title;
    std::string description;
    std::string created;
    bool featured = false;
    int ordering = 0;
};

struct ProjectMemberInfo {
    std::string username;
    std::string role;
    std::string avatar_url;
};

struct ProjectDependencyInfo {
    std::string project_id;
    std::string slug;
    std::string title;
    std::string author;
    std::string icon_url;
    std::string project_type;
    std::string dependency_type; // "required", "optional", "incompatible", "embedded"
};

struct ProjectVersionInfo {
    std::string version_id;
    std::string name;
    std::string version_number;
    std::string version_type; // "release", "beta", "alpha"
    std::string changelog;
    std::string date_published;
    uint64_t downloads = 0;
    uint64_t file_size = 0;
    std::string file_name;
    bool featured = false;
    std::vector<std::string> game_versions;
    std::vector<std::string> loaders;
    std::vector<std::pair<std::string, std::string>> dependencies;
};

struct ProjectLinkInfo {
    std::string label;
    std::string url;
};

struct MissingDependencyInfo {
    std::string platform;     // "modrinth" or "curseforge"
    std::string project_id;
    std::string version_id;   // optional pinned version_id
    std::string slug;
    std::string title;
    std::string summary;
    std::string icon_url;
    std::string project_type; // "mod", "resourcepack", "shader"
};

struct ProjectFullDetails {
    std::string platform;
    std::string project_id;
    std::string slug;
    std::string project_type;
    std::string title;
    std::string summary;
    std::string body;
    bool body_is_html = false;
    std::string icon_url;
    std::string client_side;
    std::string server_side;
    std::string license_id;
    std::string license_name;
    std::string license_url;
    std::string published;
    std::string updated;
    std::string project_url;
    uint64_t downloads = 0;
    uint64_t followers = 0;
    std::vector<std::string> categories;
    std::vector<std::string> game_versions;
    std::vector<std::string> loaders;
    std::vector<ProjectLinkInfo> links;
    std::vector<ProjectLinkInfo> donation_links;
    std::vector<ProjectMemberInfo> members;
    std::vector<ProjectGalleryImage> gallery;
    std::vector<ProjectDependencyInfo> dependencies;
    std::vector<ProjectVersionInfo> versions;
};

using ModProgressCallback = std::function<void(const std::string& stage, int percent)>;

struct MrpackExportOptions {
    std::string pack_name;
    std::string version_id = "1.0.0";
    std::string summary;
    std::string mc_version;
    std::string loader = "Vanilla";
    std::string loader_version;
    bool include_configs = true;
    bool include_saves = false;
};

struct MrpackExportResult {
    int indexed_files = 0;   // Resolved to official Modrinth CDN URLs in modrinth.index.json
    int override_files = 0;  // Bundled inside overrides/
};

class ModPlatform {
public:
    static std::string CategoryForProjectType(const std::string& project_type);
    static std::string ProjectTypeForCategory(const std::string& category);

    static std::vector<InstalledContentMeta> LoadContentManifest(const std::filesystem::path& instance_game_dir);
    static void SaveContentManifest(const std::filesystem::path& instance_game_dir,
                                    const std::vector<InstalledContentMeta>& entries);

    // Tracks files bundled/installed by a 3rd-party modpack (lowercase base filenames without ".disabled")
    // keyed by category ("mods", "resourcepacks", "shaderpacks") in blaze-modpack-files.json.
    using ModpackFileMap = std::map<std::string, std::set<std::string>>;
    static ModpackFileMap LoadModpackFilesManifest(const std::filesystem::path& instance_game_dir);
    static void SaveModpackFilesManifest(const std::filesystem::path& instance_game_dir,
                                         const ModpackFileMap& files);
    static ModpackFileMap EnsureModpackFilesManifest(const std::filesystem::path& instance_game_dir);
    static bool IsModpackManagedFile(const ModpackFileMap& manifest,
                                     const std::string& category,
                                     const std::string& file_name);

    // Scans mods/, resourcepacks/, shaderpacks/, identifies untracked files via SHA-1 (Modrinth batch API),
    // checks latest compatible versions for update availability, and persists blaze-content.json.
    static void SyncAndCheckInstalledContent(const std::filesystem::path& instance_game_dir,
                                             const std::string& mc_version,
                                             const std::string& loader,
                                             const std::string& cf_api_key,
                                             std::vector<InstalledContentMeta>& in_out_entries);

    static bool SearchProjects(const std::string& platform,
                               const std::string& query,
                               const std::string& project_type,
                               const std::string& mc_version,
                               const std::string& loader,
                               const std::string& cf_api_key,
                               std::vector<ModSearchHit>& out_hits,
                               std::string& out_error,
                               const std::string& sort_by = "",
                               int page = 1,
                               int page_size = 20,
                               int* out_total_hits = nullptr,
                               const std::vector<std::string>& categories = {},
                               const std::string& environment = "");

    static bool FetchProjectDetails(const std::string& platform,
                                    const std::string& project_id,
                                    const std::string& cf_api_key,
                                    ProjectFullDetails& out_details,
                                    std::string& out_error);

    static bool FetchVersionDetails(const std::string& platform,
                                    const std::string& project_id,
                                    const std::string& version_id,
                                    const std::string& cf_api_key,
                                    ProjectVersionInfo& out_version,
                                    bool& out_is_html,
                                    std::string& out_error);

    static bool FetchProjectVersions(const std::string& platform,
                                     const std::string& project_id,
                                     const std::string& cf_api_key,
                                     std::vector<ProjectVersionInfo>& out_versions,
                                     std::string& out_error);

    static bool InstallDatapackToWorld(const std::string& platform,
                                       const std::string& project_id,
                                       const std::filesystem::path& world_datapacks_dir,
                                       const std::string& mc_version,
                                       const std::string& cf_api_key,
                                       std::string& out_installed_filename,
                                       std::string& out_error,
                                       const std::string& specific_version_id = "");

    static std::string FetchProjectIconUrl(const std::string& platform,
                                           const std::string& project_id,
                                           const std::string& cf_api_key);

    static bool FetchModpackVersions(const std::string& platform,
                                     const std::string& project_id,
                                     const std::string& cf_api_key,
                                     std::vector<ModpackVersionInfo>& out_versions,
                                     std::string& out_error);

    static bool ResolveMissingRequiredDependencies(const std::string& platform,
                                                   const std::string& project_id,
                                                   const std::string& project_type,
                                                   const std::string& specific_version_id,
                                                   const std::filesystem::path& instance_game_dir,
                                                   const std::string& mc_version,
                                                   const std::string& loader,
                                                   const std::string& cf_api_key,
                                                   std::vector<MissingDependencyInfo>& out_missing,
                                                   std::string& out_error);

    static bool InstallProjectToInstance(const std::string& platform,
                                         const std::string& project_id,
                                         const std::string& project_type,
                                         const std::filesystem::path& instance_game_dir,
                                         const std::string& mc_version,
                                         const std::string& loader,
                                         const std::string& cf_api_key,
                                         std::string& out_installed_filename,
                                         std::string& out_error,
                                         InstalledContentMeta* out_meta = nullptr,
                                         const std::string& old_file_to_replace = "",
                                         const std::string& specific_version_id = "");

    static bool DownloadAndExtractModpack(const std::string& platform,
                                          const std::string& project_id,
                                          const std::string& mc_version_filter,
                                          const std::string& cf_api_key,
                                          std::function<std::filesystem::path(const InstalledModpackSpec& spec)> create_instance_dir_fn,
                                          ModProgressCallback on_progress,
                                          const std::atomic<bool>& cancel_flag,
                                          InstalledModpackSpec& out_spec,
                                          std::string& out_error,
                                          const std::string& specific_version_id = "",
                                          bool reconfigure_existing = false);

    static bool InstallModpackArchive(const std::filesystem::path& archive_path,
                                      const std::string& cf_api_key,
                                      std::function<std::filesystem::path(const InstalledModpackSpec& spec)> create_instance_dir_fn,
                                      ModProgressCallback on_progress,
                                      const std::atomic<bool>& cancel_flag,
                                      InstalledModpackSpec& out_spec,
                                      std::string& out_error,
                                      bool reconfigure_existing = false);

    // Export any instance as a standard Modrinth .mrpack (formatVersion 1).
    // Automatically resolves enabled mods/resourcepacks/shaderpacks against Modrinth's SHA-1 API
    // so Modrinth files become lightweight index downloads and local/custom files go into overrides/.
    static bool ExportModrinthMrpack(const std::filesystem::path& game_dir,
                                     const std::filesystem::path& destination_mrpack,
                                     const MrpackExportOptions& options,
                                     ModProgressCallback on_progress,
                                     MrpackExportResult& out_result,
                                     std::string& out_error);
};

} // namespace blaze::mods
