#pragma once

#include "instances/instance_manager.h"

#include <filesystem>
#include <set>
#include <string>
#include <vector>

namespace blaze::instances {

struct SettingsSyncScope {
    bool keybinds = true;
    bool controls = true;
    bool video = true;
    bool audio = true;
    bool servers_dat = true;
    bool launcher_settings = false;

    bool HasOptionCategories() const {
        return keybinds || controls || video || audio;
    }
    bool HasAny() const {
        return HasOptionCategories() || servers_dat || launcher_settings;
    }
};

struct SettingsProfile {
    std::string id;
    std::string name;
    std::string description;
    std::string source_instance_name;
    std::string created_at;
    std::string updated_at;
    SettingsSyncScope scope;

    bool has_options_txt = false;
    bool has_servers_dat = false;
    int option_key_count = 0;

    // Optional launcher-level settings snapshot
    int min_ram_mb = 512;
    int ram_mb = 4096;
    std::string extra_jvm_args;
    bool fullscreen = false;
    bool custom_window_size = false;
    int window_width = 854;
    int window_height = 480;
};

struct SettingsSyncResult {
    int updated_count = 0;
    int skipped_running_count = 0;
    std::vector<std::string> updated_names;
    std::vector<std::string> skipped_names;
    std::string error;
};

class SettingsProfileManager {
public:
    enum class OptionCategory {
        Keybinds,
        Controls,
        Video,
        Audio,
        Other
    };

    void Load();

    const std::vector<SettingsProfile>& Profiles() const { return profiles_; }
    const SettingsProfile* FindById(const std::string& id) const;

    static OptionCategory ClassifyOptionKey(const std::string& key);
    static bool KeyMatchesScope(const std::string& key, const SettingsSyncScope& scope);

    // Line-level category merge for Minecraft options.txt.
    // Creates a .blaze-bak backup before overwriting an existing destination file.
    static bool MergeOptionsFile(const std::filesystem::path& src_options,
                                 const std::filesystem::path& dst_options,
                                 const SettingsSyncScope& scope,
                                 int& out_keys_applied,
                                 std::string& out_error);

    // Copies servers.dat with a .blaze-bak backup if the destination already exists.
    static bool CopyServersDat(const std::filesystem::path& src_servers,
                               const std::filesystem::path& dst_servers,
                               std::string& out_error);

    bool SaveProfileFromInstance(const std::string& name,
                                 const std::string& description,
                                 const Instance& source_inst,
                                 const std::filesystem::path& source_game_dir,
                                 const SettingsSyncScope& scope,
                                 const std::string& overwrite_id,
                                 SettingsProfile& out_profile,
                                 std::string& out_error);

    bool RenameProfile(const std::string& id,
                       const std::string& new_name,
                       std::string& out_error);

    bool DeleteProfile(const std::string& id, std::string& out_error);

    bool ApplyProfileToInstance(const std::string& profile_id,
                                Instance& target_inst,
                                const std::filesystem::path& target_game_dir,
                                bool& out_instance_config_changed,
                                std::string& out_error) const;

    bool ApplyProfileToAllInstances(const std::string& profile_id,
                                    InstanceManager& manager,
                                    const std::set<std::string>& running_ids,
                                    SettingsSyncResult& out_result) const;

    bool SyncFromInstanceToAll(const Instance& source_inst,
                               InstanceManager& manager,
                               const std::set<std::string>& running_ids,
                               const SettingsSyncScope& scope,
                               SettingsSyncResult& out_result) const;

    std::filesystem::path ProfileDir(const std::string& id) const;

private:
    bool WriteMetaFile(const SettingsProfile& profile, std::string& out_error) const;
    std::string MakeUniqueProfileId(const std::string& name) const;
    void SortProfiles();

    std::vector<SettingsProfile> profiles_;
};

} // namespace blaze::instances
