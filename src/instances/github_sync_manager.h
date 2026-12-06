#pragma once

#include "instances/instance_manager.h"

#include <atomic>
#include <cstdint>
#include <filesystem>
#include <functional>
#include <set>
#include <string>
#include <vector>

namespace blaze::instances {

struct GitHubAccount {
    std::string access_token;
    std::string username;
    std::string avatar_url;

    bool IsSignedIn() const { return !access_token.empty(); }
};

struct GitHubDeviceCode {
    std::string device_code;
    std::string user_code;
    std::string verification_uri;
    int expires_in = 900;
    int interval = 5;
};

struct SyncModCandidate {
    std::string file_name;
    std::string display_name;
    std::string mod_id;
    std::string platform;     // "modrinth", "curseforge", or ""
    std::string project_id;
    std::string version_id;
    std::string version_number;
    std::string title;
    std::string author;
    std::string slug;
    std::string icon_url;
    std::string sha1;
    std::string download_url;
    std::string category;     // "gameplay", "client_only", "server_only", "unresolvable"
    bool include = true;
    std::string reason;
};

struct SyncConfigCandidate {
    std::string rel_path;     // e.g. "config/create-common.toml", "kubejs/server_scripts/recipes.js"
    std::string category;     // "gameplay" or "world_only"
    bool include = true;
    std::string reason;
    uint64_t size_bytes = 0;
};

struct SyncCheckResult {
    bool ok = false;
    bool has_manifest = false;
    bool has_update = false;
    std::string manifest_hash;
    std::string message;
    int64_t updated_at = 0;
    int mod_count = 0;
    int config_count = 0;
    std::string error;
};

struct SyncPullConfigOption {
    std::string rel_path;
    std::string repo_path;
    bool exists_locally = false;
    std::string category; // "gameplay" or "share"
};

struct SyncPullPreview {
    bool ok = false;
    bool has_full_manifest = false;
    std::string commit_message;
    int mods_to_add = 0;
    int mods_to_remove = 0;
    int resourcepacks_to_add = 0;
    int shaderpacks_to_add = 0;
    std::vector<SyncPullConfigOption> changed_configs;
    std::string error;
};

struct SyncPullResult {
    bool ok = false;
    int mods_added_or_updated = 0;
    int mods_removed = 0;
    int resourcepacks_added = 0;
    int shaderpacks_added = 0;
    int configs_updated = 0;
    int mods_failed = 0;
    std::string manifest_hash;
    std::string commit_message;
    std::string error;
};

struct SyncPushResult {
    bool ok = false;
    std::string commit_sha;
    std::string manifest_hash;
    int mods_published = 0;
    int configs_published = 0;
    int share_mods_published = 0;
    int share_packs_published = 0;
    int share_configs_published = 0;
    std::string error;
};

struct GitHubOriginPreview {
    bool ok = false;
    std::string origin_url;
    std::string branch;
    std::string instance_name;
    std::string mc_version;
    std::string loader;
    std::string loader_version;
    std::string message;
    bool has_full_manifest = false;
    bool has_sync_manifest = false;
    int full_mod_count = 0;
    int resourcepack_count = 0;
    int shaderpack_count = 0;
    int full_config_count = 0;
    int sync_mod_count = 0;
    int sync_config_count = 0;
    std::string error;
};

struct SyncImportResult {
    bool ok = false;
    int mods_installed = 0;
    int resourcepacks_installed = 0;
    int shaderpacks_installed = 0;
    int configs_installed = 0;
    int items_failed = 0;
    std::string sync_manifest_hash;
    std::string error;
};

using SyncStatusCallback = std::function<void(const std::string& status, int pct)>;

class GitHubSyncManager {
public:
    static std::filesystem::path AuthFilePath();
    static GitHubAccount LoadAccount();
    static bool SaveAccount(const GitHubAccount& acc);
    static void ClearAccount();

    static bool RequestDeviceCode(const std::string& client_id,
                                  GitHubDeviceCode& out_code,
                                  std::string& out_error);

    static bool PollDeviceToken(const std::string& client_id,
                                const std::string& device_code,
                                std::string& out_access_token,
                                bool& out_pending,
                                bool& out_slow_down,
                                std::string& out_error);

    static bool FetchAuthenticatedUser(const std::string& access_token,
                                       std::string& out_username,
                                       std::string& out_avatar_url,
                                       std::string& out_error);

    static bool ParseOriginUrl(const std::string& raw,
                               std::string& out_owner,
                               std::string& out_repo,
                               std::string& out_branch);

    static std::string NormalizeOriginUrl(const std::string& owner, const std::string& repo);

    static bool CreateRepository(const std::string& access_token,
                                 const std::string& repo_name,
                                 const std::string& description,
                                 bool is_private,
                                 std::string& out_html_url,
                                 std::string& out_default_branch,
                                 std::string& out_error);

    static bool IsHardBlockedPersonalPath(const std::string& rel_path);

    static std::string ComputeLocalSyncFingerprint(const std::filesystem::path& instance_game_dir);
    static bool HasLocalChangesSinceLastSync(const std::filesystem::path& instance_game_dir,
                                             const std::string& last_manifest_hash);

    static void AnalyzeInstanceForSync(const std::filesystem::path& instance_game_dir,
                                       const std::string& cf_api_key,
                                       std::vector<SyncModCandidate>& out_mods,
                                       std::vector<SyncConfigCandidate>& out_configs);

    static SyncPushResult PushToOrigin(const Instance& inst,
                                       const std::filesystem::path& instance_game_dir,
                                       const std::string& access_token,
                                       const std::string& origin_url,
                                       const std::string& branch,
                                       const std::string& commit_message,
                                       const std::vector<SyncModCandidate>& selected_mods,
                                       const std::vector<std::string>& selected_config_paths,
                                       bool include_full_share,
                                       const std::vector<SyncModCandidate>& all_analyzed_mods,
                                       SyncStatusCallback on_status);

    static GitHubOriginPreview PreviewOriginForImport(const std::string& origin_url,
                                                      const std::string& optional_token = "");

    static SyncImportResult ImportNewInstanceFromOrigin(const Instance& inst,
                                                        const std::filesystem::path& instance_game_dir,
                                                        const std::string& origin_url,
                                                        const std::string& branch,
                                                        bool use_full_manifest,
                                                        const std::string& optional_token,
                                                        const std::string& cf_api_key,
                                                        const std::atomic<bool>& cancel_flag,
                                                        SyncStatusCallback on_status);

    static SyncCheckResult CheckOriginUpdate(const std::string& origin_url,
                                             const std::string& branch,
                                             const std::string& local_manifest_hash,
                                             const std::string& optional_token = "",
                                             bool full_instance_mode = false);

    static SyncPullPreview PreviewPullFromOrigin(const std::filesystem::path& instance_game_dir,
                                                 const std::string& origin_url,
                                                 const std::string& branch,
                                                 const std::string& optional_token = "",
                                                 bool full_instance_mode = false);

    static SyncPullResult PullFromOrigin(const Instance& inst,
                                         const std::filesystem::path& instance_game_dir,
                                         const std::string& origin_url,
                                         const std::string& branch,
                                         const std::string& optional_token,
                                         const std::string& cf_api_key,
                                         const std::atomic<bool>& cancel_flag,
                                         SyncStatusCallback on_status,
                                         const std::set<std::string>& override_config_paths = {},
                                         bool install_missing_sync_configs = false,
                                         bool full_instance_mode = false);
};

} // namespace blaze::instances
