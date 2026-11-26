#pragma once

#include "auth/microsoft_auth.h"
#include "mojang/java_finder.h"
#include "mojang/version_manifest.h"

#include <cstdint>
#include <filesystem>
#include <string>
#include <vector>

namespace blaze::instances {

struct LauncherConfig {
    std::string ms_client_id;
    std::string cf_api_key;
    int default_ram_mb = 4096;
    std::string custom_java_path;
    bool show_snapshots = false;
};

struct Instance {
    std::string id;
    std::string name;
    std::string mc_version;
    std::string loader = "Vanilla";
    std::string loader_version;
    std::string icon_path;
    std::string banner_path;
    std::string modpack_platform;
    std::string modpack_project_id;
    std::string modpack_version_id;
    std::string modpack_version_name;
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
};

struct LaunchCommand {
    std::filesystem::path java_exe;
    std::filesystem::path game_dir;
    std::vector<std::string> args;
};

class InstanceManager {
public:
    void Load();
    void Save() const;

    LauncherConfig& Config() { return config_; }
    const LauncherConfig& Config() const { return config_; }
    void SaveConfig() const;

    const std::vector<Instance>& Instances() const { return instances_; }
    std::vector<Instance>& Instances() { return instances_; }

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
                             const std::string& loader_version = "");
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
                            const std::string& quick_play_world = "") const;

private:
    LauncherConfig config_;
    std::vector<Instance> instances_;
    std::string selected_id_;
};

} // namespace blaze::instances
