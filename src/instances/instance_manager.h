#pragma once

#include "auth/microsoft_auth.h"
#include "blaze_build_secrets.h"
#include "mojang/java_finder.h"
#include "mojang/version_manifest.h"

#include <algorithm>
#include <cstdint>
#include <filesystem>
#include <string>
#include <vector>

namespace blaze::instances {

struct LauncherConfig {
    std::string ms_client_id;
    std::string cf_api_key;
    int default_min_ram_mb = 512;
    int default_ram_mb = 4096;
    std::string custom_java_path;
    std::string default_extra_jvm_args;
    bool default_fullscreen = false;
    bool default_custom_window_size = false;
    int default_window_width = 854;
    int default_window_height = 480;
    std::string default_pre_launch_cmd;
    std::string default_wrapper_cmd;
    std::string default_post_exit_cmd;
    std::string on_launch_behavior = "stay";
    void SetLaunchBehavior(const std::string& mode) {
        on_launch_behavior = (mode == "minimize" || mode == "tray") ? mode : "stay";
    }
    bool refocus_on_exit = true;
    bool show_playtime = true;
    bool auto_open_logs_on_crash = false;
    bool show_snapshots = false;
    std::string dependency_install_policy = "ask"; // "ask", "always", "never"
    std::string accent_color = "#DC4E02";          // Hex #RRGGBB (default matches Blaze icon)
    std::string theme_id = "volcanic";             // "volcanic", "classic", "modern"
    std::string theme_mode = "dark";               // "dark", "light", "system", "high_contrast"
    std::string default_settings_profile_id;       // Optional settings profile auto-applied to new instances
    bool discord_rpc_enabled = true;
    bool discord_rpc_show_idle = true;
    bool discord_rpc_show_instance_name = true;
    bool auto_snapshot_before_updates = true;
    int max_auto_snapshots = 15;
    bool snapshot_backup_jars = true;
    std::string snapshot_storage_mode = "copy"; // "redownload", "copy"
    bool snapshot_ignore_customized = false;
    std::string snapshot_ignore_patterns;

    // Independent Global Server Snapshot Settings
    bool server_auto_snapshot_before_updates = true;
    int server_max_auto_snapshots = 15;
    bool server_snapshot_backup_jars = true;
    std::string server_snapshot_storage_mode = "copy"; // "redownload", "copy"
    bool server_snapshot_ignore_customized = false;
    std::string server_snapshot_ignore_patterns;
    bool hide_server_network_guide = false;
    bool auto_reuse_playit_tunnel = true;

    // Blaze Bar Overlay & Streamer Privacy Mode
    bool blaze_bar_enabled = true;
    std::string blaze_bar_hotkey = "Alt+B";
    std::string privacy_hotkey = "Alt+Shift+P";
    std::string blaze_bar_edge = "right"; // "right" | "left"
    int blaze_bar_dim_percent = 35;       // 0 (no dim) .. 70 (max dim)
    bool privacy_mode = false;
    std::string pin_layout = "labels";
    int pin_limit = 4;
    int pin_seconds = 5;
    int pin_icon_size = 32;
    // Fractions of the space the panel can travel inside Minecraft.
    double pin_x = 1.0;
    double pin_y = 0.0;

    void SetPinPosition(double x, double y) {
        pin_x = std::clamp(x, 0.0, 1.0);
        pin_y = std::clamp(y, 0.0, 1.0);
    }
    void SetPinIconSize(int size) { pin_icon_size = std::clamp(size, 16, 64); }

    void SetPinDisplay(const std::string& layout, int limit, int seconds) {
        pin_layout = (layout == "tiles" || layout == "text") ? layout : "labels";
        pin_limit = std::clamp(limit, 1, 12);
        pin_seconds = std::clamp(seconds, 2, 30);
    }

    std::string EffectiveMsClientId() const {
        if constexpr (blaze::build_config::kIsOfficialRelease) {
            return std::string(blaze::build_config::kDefaultMsClientId);
        }
        return !ms_client_id.empty() ? ms_client_id : std::string(blaze::build_config::kDefaultMsClientId);
    }
    std::string EffectiveCfApiKey() const {
        if constexpr (blaze::build_config::kIsOfficialRelease) {
            return std::string(blaze::build_config::kDefaultCfApiKey);
        }
        return !cf_api_key.empty() ? cf_api_key : std::string(blaze::build_config::kDefaultCfApiKey);
    }
};

struct Instance {
    std::string id;
    std::string name;
    std::string mc_version;
    std::string loader = "Vanilla";
    std::string loader_version;
    std::string group;
    std::string icon_path;
    std::string banner_path;
    std::string modpack_platform;
    std::string modpack_project_id;
    std::string modpack_version_id;
    std::string modpack_version_name;
    bool modpack_unlocked = false;
    int min_ram_mb = 512;
    int ram_mb = 4096;
    std::string java_path_override;
    std::string extra_jvm_args;
    bool custom_window_size = false;
    int window_width = 854;
    int window_height = 480;
    bool fullscreen = false;
    std::string pre_launch_cmd;
    std::string wrapper_cmd;
    std::string post_exit_cmd;
    bool enable_jdwp_debug = false;
    int jdwp_port = 5005;
    bool verbose_logging = false;
    int64_t play_time_seconds = 0;
    std::string last_played;
    std::string badge = "MC";
    std::string snapshot_auto_mode = "inherit";        // "inherit", "always", "never"
    int snapshot_max_auto_override = 0;                // 0 = inherit global
    std::string snapshot_backup_jars_mode = "inherit"; // "inherit", "always", "never"
    std::string snapshot_ignore_mode = "inherit";      // "inherit", "extend", "custom"
    std::string snapshot_ignore_patterns;
    std::string sync_origin_url;                       // GitHub remote sync repo URL
    std::string sync_origin_branch = "main";           // GitHub branch (default "main")
    bool sync_auto_enabled = false;                    // Auto-sync on launch/update when available
    std::string sync_mode = "server";                  // "server" (required only) | "full" (full instance)
    bool sync_is_owner = true;                         // false for instances imported from an origin
    std::string sync_last_manifest_hash;               // Last synced manifest SHA-1
};

struct LaunchCommand {
    std::filesystem::path java_exe;
    std::filesystem::path game_dir;
    std::vector<std::string> args;
};

class InstanceManager {
public:
    static constexpr const char* kGroupVanilla = "Vanilla";
    static constexpr const char* kGroupModpacks = "Modpacks";
    static constexpr const char* kGroupUngrouped = "Ungrouped";

    static bool IsBuiltInGroup(const std::string& name);
    static std::string CanonicalGroupName(const std::string& raw);
    static std::string DefaultGroupForInstance(const Instance& inst);

    void Load();
    void Save() const;

    LauncherConfig& Config() { return config_; }
    const LauncherConfig& Config() const { return config_; }
    void SaveConfig() const;

    const std::vector<Instance>& Instances() const { return instances_; }
    std::vector<Instance>& Instances() { return instances_; }

    std::vector<std::string> AllGroups() const;
    const std::vector<std::string>& CustomGroups() const { return custom_groups_; }
    bool CreateGroup(const std::string& name, std::string& out_canonical);
    bool RenameGroup(const std::string& old_name, const std::string& new_name);
    bool DeleteGroup(const std::string& name);
    bool SetInstanceGroup(const std::string& id, const std::string& group_name);

    std::string SelectedInstanceId() const { return selected_id_; }
    void SetSelectedInstanceId(const std::string& id);

    Instance* SelectedInstance();
    const Instance* SelectedInstance() const;
    Instance* FindById(const std::string& id);
    const Instance* FindById(const std::string& id) const;

    Instance& CreateInstance(const std::string& name,
                             const std::string& mc_version,
                             int ram_mb,
                             const std::string& loader = "Vanilla",
                             const std::string& loader_version = "",
                             const std::string& group = "");
    Instance* DuplicateInstance(const std::string& id);
    bool SetInstanceVersion(const std::string& id, const std::string& mc_version);
    bool DeleteInstance(const std::string& id);
    void EnsureDefaultInstance(const std::string& latest_release_version);
    void TouchLastPlayed(const std::string& id);
    void AddPlayTime(const std::string& id, int64_t delta_seconds);

    std::filesystem::path InstanceGameDir(const Instance& inst) const;

    bool BuildLaunchCommand(const Instance& inst,
                            const mojang::VersionDetails& details,
                            const auth::Account& account,
                            const std::vector<mojang::JavaRuntime>& runtimes,
                            LaunchCommand& out_cmd,
                            std::string& out_error,
                            const std::string& quick_play_world = "",
                            const std::string& quick_play_multiplayer = "") const;

private:
    void RegisterCustomGroupIfNeeded(const std::string& canonical_name);

    LauncherConfig config_;
    std::vector<Instance> instances_;
    std::vector<std::string> custom_groups_;
    std::string selected_id_;
};

} // namespace blaze::instances
