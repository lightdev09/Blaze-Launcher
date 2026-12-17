#include "instances/instance_manager.h"
#include "instances/snapshot_manager.h"
#include "core/paths.h"

#include <nlohmann/json.hpp>

#include <algorithm>
#include <cctype>
#include <chrono>
#include <ctime>
#include <fstream>
#include <iomanip>
#include <map>
#include <set>
#include <sstream>

namespace blaze::instances {

namespace {

using json = nlohmann::json;

std::string MakeSlugId(const std::string& name) {
    std::string slug;
    for (unsigned char c : name) {
        if (std::isalnum(c)) {
            slug.push_back(static_cast<char>(std::tolower(c)));
        } else if (c == ' ' || c == '-' || c == '_') {
            if (!slug.empty() && slug.back() != '-') slug.push_back('-');
        }
    }
    while (!slug.empty() && slug.back() == '-') slug.pop_back();
    if (slug.empty()) slug = "instance";
    return slug;
}

std::string FormatTodayLabel() {
    auto now = std::chrono::system_clock::now();
    std::time_t tt = std::chrono::system_clock::to_time_t(now);
    std::tm tm_buf{};
#ifdef _WIN32
    localtime_s(&tm_buf, &tt);
#else
    localtime_r(&tt, &tm_buf);
#endif
    std::ostringstream oss;
    oss << std::put_time(&tm_buf, "%Y-%m-%d %H:%M");
    return oss.str();
}

std::string ReplaceVars(std::string input, const std::map<std::string, std::string>& vars) {
    for (const auto& [key, value] : vars) {
        std::string token = "${" + key + "}";
        size_t pos = 0;
        while ((pos = input.find(token, pos)) != std::string::npos) {
            input.replace(pos, token.size(), value);
            pos += value.size();
        }
    }
    return input;
}

std::string MakeBadge(const std::string& name) {
    std::string out;
    bool take = true;
    for (unsigned char c : name) {
        if (std::isalnum(c) && take) {
            out.push_back(static_cast<char>(std::toupper(c)));
            take = false;
            if (out.size() >= 2) break;
        } else if (c == ' ' || c == '-' || c == '_') {
            take = true;
        }
    }
    if (out.empty()) out = "BL";
    return out;
}

std::string TrimAscii(const std::string& s) {
    size_t b = 0;
    while (b < s.size() && std::isspace(static_cast<unsigned char>(s[b]))) ++b;
    size_t e = s.size();
    while (e > b && std::isspace(static_cast<unsigned char>(s[e - 1]))) --e;
    return s.substr(b, e - b);
}

std::string LowerAscii(std::string s) {
    for (char& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

} // namespace

bool InstanceManager::IsBuiltInGroup(const std::string& name) {
    const std::string low = LowerAscii(TrimAscii(name));
    return low == "vanilla" || low == "modpacks" || low == "modpack" || low == "ungrouped";
}

std::string InstanceManager::CanonicalGroupName(const std::string& raw) {
    std::string t = TrimAscii(raw);
    if (t.empty()) return "";
    const std::string low = LowerAscii(t);
    if (low == "vanilla") return kGroupVanilla;
    if (low == "modpacks" || low == "modpack") return kGroupModpacks;
    if (low == "ungrouped") return kGroupUngrouped;
    return t;
}

std::string InstanceManager::DefaultGroupForInstance(const Instance& inst) {
    if (!inst.modpack_project_id.empty()) return kGroupModpacks;
    const std::string low_ldr = LowerAscii(TrimAscii(inst.loader));
    if (low_ldr.empty() || low_ldr == "vanilla") return kGroupVanilla;
    return kGroupUngrouped;
}

void InstanceManager::RegisterCustomGroupIfNeeded(const std::string& canonical_name) {
    if (canonical_name.empty() || IsBuiltInGroup(canonical_name)) return;
    const std::string low = LowerAscii(canonical_name);
    for (const auto& g : custom_groups_) {
        if (LowerAscii(g) == low) return;
    }
    custom_groups_.push_back(canonical_name);
}

std::vector<std::string> InstanceManager::AllGroups() const {
    std::vector<std::string> out = {kGroupVanilla, kGroupModpacks, kGroupUngrouped};
    for (const auto& g : custom_groups_) {
        if (!g.empty() && !IsBuiltInGroup(g)) out.push_back(g);
    }
    return out;
}

bool InstanceManager::CreateGroup(const std::string& name, std::string& out_canonical) {
    std::string canon = CanonicalGroupName(name);
    if (canon.empty()) return false;
    out_canonical = canon;
    if (IsBuiltInGroup(canon)) return false;
    const std::string low = LowerAscii(canon);
    for (const auto& g : custom_groups_) {
        if (LowerAscii(g) == low) {
            out_canonical = g;
            return false;
        }
    }
    custom_groups_.push_back(canon);
    Save();
    return true;
}

bool InstanceManager::RenameGroup(const std::string& old_name, const std::string& new_name) {
    std::string old_c = CanonicalGroupName(old_name);
    std::string new_c = CanonicalGroupName(new_name);
    if (old_c.empty() || new_c.empty() || IsBuiltInGroup(old_c) || IsBuiltInGroup(new_c)) return false;

    const std::string old_low = LowerAscii(old_c);
    const std::string new_low = LowerAscii(new_c);
    if (old_low != new_low) {
        for (const auto& g : custom_groups_) {
            if (LowerAscii(g) == new_low) return false;
        }
    }

    bool found = false;
    for (auto& g : custom_groups_) {
        if (LowerAscii(g) == old_low) {
            g = new_c;
            found = true;
            break;
        }
    }
    if (!found) return false;

    for (auto& inst : instances_) {
        if (LowerAscii(inst.group) == old_low) {
            inst.group = new_c;
        }
    }
    Save();
    return true;
}

bool InstanceManager::DeleteGroup(const std::string& name) {
    std::string canon = CanonicalGroupName(name);
    if (canon.empty() || IsBuiltInGroup(canon)) return false;
    const std::string low = LowerAscii(canon);

    auto prev_sz = custom_groups_.size();
    custom_groups_.erase(
        std::remove_if(custom_groups_.begin(), custom_groups_.end(),
                       [&](const std::string& g) { return LowerAscii(g) == low; }),
        custom_groups_.end());
    if (custom_groups_.size() == prev_sz) return false;

    for (auto& inst : instances_) {
        if (LowerAscii(inst.group) == low) {
            inst.group = DefaultGroupForInstance(inst);
        }
    }
    Save();
    return true;
}

bool InstanceManager::SetInstanceGroup(const std::string& id, const std::string& group_name) {
    auto* inst = FindById(id);
    if (!inst) return false;
    std::string canon = CanonicalGroupName(group_name);
    if (canon.empty()) canon = DefaultGroupForInstance(*inst);
    RegisterCustomGroupIfNeeded(canon);
    // Match exact existing custom group casing if present
    const std::string low = LowerAscii(canon);
    for (const auto& g : custom_groups_) {
        if (LowerAscii(g) == low) {
            canon = g;
            break;
        }
    }
    inst->group = canon;
    Save();
    return true;
}

void InstanceManager::Load() {
    paths::EnsureBaseDirs();

    // Load config.json
    if (std::ifstream ifs(paths::ConfigFile()); ifs) {
        try {
            json cj;
            ifs >> cj;
            config_.ms_client_id = cj.value("ms_client_id", "");
            config_.cf_api_key = cj.value("cf_api_key", "");
            config_.default_min_ram_mb = std::clamp(cj.value("default_min_ram_mb", 512), 256, 32768);
            config_.default_ram_mb = std::clamp(cj.value("default_ram_mb", 4096), 1024, 32768);
            if (config_.default_min_ram_mb > config_.default_ram_mb) {
                config_.default_min_ram_mb = config_.default_ram_mb;
            }
            config_.custom_java_path = cj.value("custom_java_path", "");
            config_.default_extra_jvm_args = cj.value("default_extra_jvm_args", "");
            config_.default_fullscreen = cj.value("default_fullscreen", false);
            config_.default_custom_window_size = cj.value("default_custom_window_size", false);
            config_.default_window_width = std::clamp(cj.value("default_window_width", 854), 320, 7680);
            config_.default_window_height = std::clamp(cj.value("default_window_height", 480), 240, 4320);
            config_.default_pre_launch_cmd = cj.value("default_pre_launch_cmd", "");
            config_.default_wrapper_cmd = cj.value("default_wrapper_cmd", "");
            config_.default_post_exit_cmd = cj.value("default_post_exit_cmd", "");
            std::string launch_beh = LowerAscii(TrimAscii(cj.value("on_launch_behavior", "stay")));
            config_.SetLaunchBehavior(launch_beh);
            config_.refocus_on_exit = cj.value("refocus_on_exit", true);
            config_.show_playtime = cj.value("show_playtime", true);
            config_.auto_open_logs_on_crash = cj.value("auto_open_logs_on_crash", false);
            config_.show_snapshots = cj.value("show_snapshots", false);
            std::string dep_pol = LowerAscii(TrimAscii(cj.value("dependency_install_policy", "ask")));
            if (dep_pol == "always" || dep_pol == "never" || dep_pol == "ask") {
                config_.dependency_install_policy = dep_pol;
            } else {
                config_.dependency_install_policy = "ask";
            }
            std::string acc_hex = TrimAscii(cj.value("accent_color", "#DC4E02"));
            bool valid_hex = (acc_hex.size() == 7 && acc_hex[0] == '#');
            for (size_t i = 1; valid_hex && i < 7; ++i) {
                valid_hex = std::isxdigit(static_cast<unsigned char>(acc_hex[i])) != 0;
            }
            if (valid_hex) {
                for (size_t i = 1; i < 7; ++i) {
                    acc_hex[i] = static_cast<char>(std::toupper(static_cast<unsigned char>(acc_hex[i])));
                }
                config_.accent_color = acc_hex;
            } else {
                config_.accent_color = "#DC4E02";
            }
            std::string tid = LowerAscii(TrimAscii(cj.value("theme_id", "volcanic")));
            config_.theme_id = (tid == "classic" || tid == "modern" || tid == "volcanic") ? tid : "volcanic";
            std::string tmode = LowerAscii(TrimAscii(cj.value("theme_mode", "dark")));
            config_.theme_mode = (tmode == "light" || tmode == "system" || tmode == "high_contrast" || tmode == "dark") ? tmode : "dark";
            config_.default_settings_profile_id = TrimAscii(cj.value("default_settings_profile_id", ""));
            config_.discord_rpc_enabled = cj.value("discord_rpc_enabled", true);
            config_.discord_rpc_show_idle = cj.value("discord_rpc_show_idle", true);
            config_.discord_rpc_show_instance_name = cj.value("discord_rpc_show_instance_name", true);
            config_.auto_snapshot_before_updates = cj.value("auto_snapshot_before_updates", true);
            config_.max_auto_snapshots = std::clamp(cj.value("max_auto_snapshots", 15), 1, 100);
            config_.snapshot_backup_jars = cj.value("snapshot_backup_jars", true);
            {
                std::string ssm = LowerAscii(TrimAscii(cj.value("snapshot_storage_mode", "copy")));
                config_.snapshot_storage_mode = ssm == "redownload" ? "redownload" : "copy";
            }
            config_.snapshot_ignore_customized = cj.value("snapshot_ignore_customized", false);
            if (config_.snapshot_ignore_customized && cj.contains("snapshot_ignore_patterns")) {
                config_.snapshot_ignore_patterns = cj.value("snapshot_ignore_patterns", "");
            } else {
                config_.snapshot_ignore_patterns = SnapshotManager::DefaultIgnorePatterns();
            }

            config_.server_auto_snapshot_before_updates = cj.value("server_auto_snapshot_before_updates", true);
            config_.server_max_auto_snapshots = std::clamp(cj.value("server_max_auto_snapshots", 15), 1, 100);
            config_.server_snapshot_backup_jars = cj.value("server_snapshot_backup_jars", true);
            {
                std::string ssm = LowerAscii(TrimAscii(cj.value("server_snapshot_storage_mode", "copy")));
                config_.server_snapshot_storage_mode = ssm == "redownload" ? "redownload" : "copy";
            }
            config_.server_snapshot_ignore_customized = cj.value("server_snapshot_ignore_customized", false);
            if (config_.server_snapshot_ignore_customized && cj.contains("server_snapshot_ignore_patterns")) {
                config_.server_snapshot_ignore_patterns = cj.value("server_snapshot_ignore_patterns", "");
            } else {
                config_.server_snapshot_ignore_patterns = SnapshotManager::DefaultServerIgnorePatterns();
            }
            config_.hide_server_network_guide = cj.value("hide_server_network_guide", false);
            config_.auto_reuse_playit_tunnel = cj.value("auto_reuse_playit_tunnel", true);
            config_.blaze_bar_enabled = cj.value("blaze_bar_enabled", true);
            config_.blaze_bar_hotkey = TrimAscii(cj.value("blaze_bar_hotkey", "Alt+B"));
            if (config_.blaze_bar_hotkey.empty()) config_.blaze_bar_hotkey = "Alt+B";
            config_.privacy_hotkey = TrimAscii(cj.value("privacy_hotkey", "Alt+Shift+P"));
            if (config_.privacy_hotkey.empty()) config_.privacy_hotkey = "Alt+Shift+P";
            {
                std::string edge = LowerAscii(TrimAscii(cj.value("blaze_bar_edge", "right")));
                config_.blaze_bar_edge = (edge == "left") ? "left" : "right";
            }
            config_.blaze_bar_dim_percent = std::clamp(cj.value("blaze_bar_dim_percent", 35), 0, 70);
            config_.privacy_mode = cj.value("privacy_mode", false);
            config_.SetPinDisplay(cj.value("pin_layout", "labels"), cj.value("pin_limit", 4),
                                  cj.value("pin_seconds", 5));
            config_.SetPinIconSize(cj.value("pin_icon_size", 32));
            config_.SetPinPosition(cj.value("pin_x", 1.0), cj.value("pin_y", 0.0));
        } catch (...) {}
    }
    if (!config_.snapshot_ignore_customized && config_.snapshot_ignore_patterns.empty()) {
        config_.snapshot_ignore_patterns = SnapshotManager::DefaultIgnorePatterns();
    }
    if (!config_.server_snapshot_ignore_customized && config_.server_snapshot_ignore_patterns.empty()) {
        config_.server_snapshot_ignore_patterns = SnapshotManager::DefaultServerIgnorePatterns();
    }

    // Load instances.json
    instances_.clear();
    custom_groups_.clear();
    selected_id_.clear();
    bool migrated_groups = false;
    if (std::ifstream ifs(paths::InstancesFile()); ifs) {
        try {
            json ij;
            ifs >> ij;
            selected_id_ = ij.value("selected_id", "");
            if (ij.contains("custom_groups") && ij["custom_groups"].is_array()) {
                for (const auto& cg : ij["custom_groups"]) {
                    if (cg.is_string()) {
                        RegisterCustomGroupIfNeeded(CanonicalGroupName(cg.get<std::string>()));
                    }
                }
            }
            if (ij.contains("instances") && ij["instances"].is_array()) {
                for (const auto& it : ij["instances"]) {
                    Instance inst;
                    inst.id = it.value("id", "");
                    inst.name = it.value("name", "Untitled");
                    inst.mc_version = it.value("mc_version", "1.21.4");
                    inst.loader = it.value("loader", "Vanilla");
                    inst.loader_version = it.value("loader_version", "");
                    inst.group = CanonicalGroupName(it.value("group", ""));
                    inst.icon_path = it.value("icon_path", "");
                    inst.banner_path = it.value("banner_path", "");
                    inst.modpack_platform = it.value("modpack_platform", "");
                    inst.modpack_project_id = it.value("modpack_project_id", "");
                    inst.modpack_version_id = it.value("modpack_version_id", "");
                    inst.modpack_version_name = it.value("modpack_version_name", "");
                    inst.modpack_unlocked = it.value("modpack_unlocked", false);
                    inst.min_ram_mb = std::clamp(it.value("min_ram_mb", 512), 256, 32768);
                    inst.ram_mb = std::clamp(it.value("ram_mb", config_.default_ram_mb), 1024, 32768);
                    inst.java_path_override = it.value("java_path_override", "");
                    inst.extra_jvm_args = it.value("extra_jvm_args", "");
                    inst.custom_window_size = it.value("custom_window_size", false);
                    inst.window_width = std::clamp(it.value("window_width", 854), 320, 7680);
                    inst.window_height = std::clamp(it.value("window_height", 480), 240, 4320);
                    inst.fullscreen = it.value("fullscreen", false);
                    inst.pre_launch_cmd = it.value("pre_launch_cmd", "");
                    inst.wrapper_cmd = it.value("wrapper_cmd", "");
                    inst.post_exit_cmd = it.value("post_exit_cmd", "");
                    inst.enable_jdwp_debug = it.value("enable_jdwp_debug", false);
                    inst.jdwp_port = std::clamp(it.value("jdwp_port", 5005), 1024, 65535);
                    inst.verbose_logging = it.value("verbose_logging", false);
                    inst.play_time_seconds = std::max<int64_t>(0, it.value("play_time_seconds", static_cast<int64_t>(0)));
                    inst.last_played = it.value("last_played", "Never played");
                    inst.badge = it.value("badge", MakeBadge(inst.name));
                    {
                        std::string sm = LowerAscii(TrimAscii(it.value("snapshot_auto_mode", "inherit")));
                        inst.snapshot_auto_mode = (sm == "always" || sm == "never") ? sm : "inherit";
                        inst.snapshot_max_auto_override = std::clamp(it.value("snapshot_max_auto_override", 0), 0, 100);
                        std::string jm = LowerAscii(TrimAscii(it.value("snapshot_backup_jars_mode", "inherit")));
                        inst.snapshot_backup_jars_mode = (jm == "always" || jm == "never") ? jm : "inherit";
                        std::string im = LowerAscii(TrimAscii(it.value("snapshot_ignore_mode", "inherit")));
                        inst.snapshot_ignore_mode = (im == "extend" || im == "custom") ? im : "inherit";
                        inst.snapshot_ignore_patterns = it.value("snapshot_ignore_patterns", "");
                        inst.sync_origin_url = it.value("sync_origin_url", "");
                        inst.sync_origin_branch = it.value("sync_origin_branch", "main");
                        if (inst.sync_origin_branch.empty()) inst.sync_origin_branch = "main";
                        inst.sync_auto_enabled = it.value("sync_auto_enabled", false);
                        inst.sync_mode = it.value("sync_mode", "server");
                        if (inst.sync_mode != "full") inst.sync_mode = "server";
                        inst.sync_is_owner = it.value("sync_is_owner", true);
                        inst.sync_last_manifest_hash = it.value("sync_last_manifest_hash", "");
                    }
                    if (inst.group.empty()) {
                        inst.group = DefaultGroupForInstance(inst);
                        migrated_groups = true;
                    } else {
                        RegisterCustomGroupIfNeeded(inst.group);
                    }
                    if (!inst.id.empty()) {
                        instances_.push_back(std::move(inst));
                    }
                }
            }
            if (selected_id_.empty() && !instances_.empty()) {
                selected_id_ = instances_.front().id;
            }
        } catch (...) {
            instances_.clear();
        }
    }
    if (migrated_groups && !instances_.empty()) {
        Save();
    }
}

void InstanceManager::SaveConfig() const {
    paths::EnsureBaseDirs();
    json cj = {
        {"ms_client_id", config_.ms_client_id},
        {"cf_api_key", config_.cf_api_key},
        {"default_min_ram_mb", config_.default_min_ram_mb},
        {"default_ram_mb", config_.default_ram_mb},
        {"custom_java_path", config_.custom_java_path},
        {"default_extra_jvm_args", config_.default_extra_jvm_args},
        {"default_fullscreen", config_.default_fullscreen},
        {"default_custom_window_size", config_.default_custom_window_size},
        {"default_window_width", config_.default_window_width},
        {"default_window_height", config_.default_window_height},
        {"default_pre_launch_cmd", config_.default_pre_launch_cmd},
        {"default_wrapper_cmd", config_.default_wrapper_cmd},
        {"default_post_exit_cmd", config_.default_post_exit_cmd},
        {"on_launch_behavior", config_.on_launch_behavior},
        {"refocus_on_exit", config_.refocus_on_exit},
        {"show_playtime", config_.show_playtime},
        {"auto_open_logs_on_crash", config_.auto_open_logs_on_crash},
        {"show_snapshots", config_.show_snapshots},
        {"dependency_install_policy", config_.dependency_install_policy},
        {"accent_color", config_.accent_color},
        {"theme_id", config_.theme_id},
        {"theme_mode", config_.theme_mode},
        {"default_settings_profile_id", config_.default_settings_profile_id},
        {"discord_rpc_enabled", config_.discord_rpc_enabled},
        {"discord_rpc_show_idle", config_.discord_rpc_show_idle},
        {"discord_rpc_show_instance_name", config_.discord_rpc_show_instance_name},
        {"auto_snapshot_before_updates", config_.auto_snapshot_before_updates},
        {"max_auto_snapshots", config_.max_auto_snapshots},
        {"snapshot_backup_jars", config_.snapshot_backup_jars},
        {"snapshot_storage_mode", config_.snapshot_storage_mode},
        {"snapshot_ignore_customized", config_.snapshot_ignore_customized},
        {"snapshot_ignore_patterns", config_.snapshot_ignore_patterns},
        {"server_auto_snapshot_before_updates", config_.server_auto_snapshot_before_updates},
        {"server_max_auto_snapshots", config_.server_max_auto_snapshots},
        {"server_snapshot_backup_jars", config_.server_snapshot_backup_jars},
        {"server_snapshot_storage_mode", config_.server_snapshot_storage_mode},
        {"server_snapshot_ignore_customized", config_.server_snapshot_ignore_customized},
        {"server_snapshot_ignore_patterns", config_.server_snapshot_ignore_patterns},
        {"hide_server_network_guide", config_.hide_server_network_guide},
        {"auto_reuse_playit_tunnel", config_.auto_reuse_playit_tunnel},
        {"blaze_bar_enabled", config_.blaze_bar_enabled},
        {"blaze_bar_hotkey", config_.blaze_bar_hotkey},
        {"privacy_hotkey", config_.privacy_hotkey},
        {"blaze_bar_edge", config_.blaze_bar_edge},
        {"blaze_bar_dim_percent", config_.blaze_bar_dim_percent},
        {"pin_layout", config_.pin_layout},
        {"pin_limit", config_.pin_limit},
        {"pin_seconds", config_.pin_seconds},
        {"pin_icon_size", config_.pin_icon_size},
        {"pin_x", config_.pin_x},
        {"pin_y", config_.pin_y},
        {"privacy_mode", config_.privacy_mode}
    };
    std::ofstream ofs(paths::ConfigFile(), std::ios::trunc);
    if (ofs) ofs << cj.dump(2);
}

void InstanceManager::Save() const {
    SaveConfig();
    json arr = json::array();
    for (const auto& inst : instances_) {
        arr.push_back({
            {"id", inst.id},
            {"name", inst.name},
            {"mc_version", inst.mc_version},
            {"loader", inst.loader},
            {"loader_version", inst.loader_version},
            {"group", inst.group.empty() ? DefaultGroupForInstance(inst) : inst.group},
            {"icon_path", inst.icon_path},
            {"banner_path", inst.banner_path},
            {"modpack_platform", inst.modpack_platform},
            {"modpack_project_id", inst.modpack_project_id},
            {"modpack_version_id", inst.modpack_version_id},
            {"modpack_version_name", inst.modpack_version_name},
            {"modpack_unlocked", inst.modpack_unlocked},
            {"min_ram_mb", inst.min_ram_mb},
            {"ram_mb", inst.ram_mb},
            {"java_path_override", inst.java_path_override},
            {"extra_jvm_args", inst.extra_jvm_args},
            {"custom_window_size", inst.custom_window_size},
            {"window_width", inst.window_width},
            {"window_height", inst.window_height},
            {"fullscreen", inst.fullscreen},
            {"pre_launch_cmd", inst.pre_launch_cmd},
            {"wrapper_cmd", inst.wrapper_cmd},
            {"post_exit_cmd", inst.post_exit_cmd},
            {"enable_jdwp_debug", inst.enable_jdwp_debug},
            {"jdwp_port", inst.jdwp_port},
            {"verbose_logging", inst.verbose_logging},
            {"play_time_seconds", inst.play_time_seconds},
            {"last_played", inst.last_played},
            {"badge", inst.badge},
            {"snapshot_auto_mode", inst.snapshot_auto_mode},
            {"snapshot_max_auto_override", inst.snapshot_max_auto_override},
            {"snapshot_backup_jars_mode", inst.snapshot_backup_jars_mode},
            {"snapshot_ignore_mode", inst.snapshot_ignore_mode},
            {"snapshot_ignore_patterns", inst.snapshot_ignore_patterns},
            {"sync_origin_url", inst.sync_origin_url},
            {"sync_origin_branch", inst.sync_origin_branch},
            {"sync_auto_enabled", inst.sync_auto_enabled},
            {"sync_mode", inst.sync_mode.empty() ? "server" : inst.sync_mode},
            {"sync_is_owner", inst.sync_is_owner},
            {"sync_last_manifest_hash", inst.sync_last_manifest_hash}
        });
    }
    json root = {
        {"selected_id", selected_id_},
        {"custom_groups", custom_groups_},
        {"instances", arr}
    };
    std::ofstream ofs(paths::InstancesFile(), std::ios::trunc);
    if (ofs) ofs << root.dump(2);
}

void InstanceManager::SetSelectedInstanceId(const std::string& id) {
    if (!FindById(id)) return;
    if (selected_id_ == id) return;
    selected_id_ = id;
    Save();
}

Instance* InstanceManager::SelectedInstance() {
    if (auto* inst = FindById(selected_id_)) return inst;
    return instances_.empty() ? nullptr : &instances_.front();
}

const Instance* InstanceManager::SelectedInstance() const {
    for (const auto& inst : instances_) {
        if (inst.id == selected_id_) return &inst;
    }
    return instances_.empty() ? nullptr : &instances_.front();
}

Instance* InstanceManager::FindById(const std::string& id) {
    for (auto& inst : instances_) {
        if (inst.id == id) return &inst;
    }
    return nullptr;
}

const Instance* InstanceManager::FindById(const std::string& id) const {
    for (const auto& inst : instances_) {
        if (inst.id == id) return &inst;
    }
    return nullptr;
}

Instance& InstanceManager::CreateInstance(const std::string& name,
                                          const std::string& mc_version,
                                          int ram_mb,
                                          const std::string& loader,
                                          const std::string& loader_version,
                                          const std::string& group) {
    std::string base = MakeSlugId(name);
    std::string id = base;
    int suffix = 2;
    while (FindById(id) != nullptr) {
        id = base + "-" + std::to_string(suffix++);
    }

    Instance inst;
    inst.id = id;
    inst.name = name.empty() ? ("Minecraft " + mc_version) : name;
    inst.mc_version = mc_version;
    inst.loader = loader.empty() ? "Vanilla" : loader;
    inst.loader_version = loader_version;
    std::string canon_group = CanonicalGroupName(group);
    if (canon_group.empty()) {
        canon_group = DefaultGroupForInstance(inst);
    } else {
        RegisterCustomGroupIfNeeded(canon_group);
    }
    inst.group = canon_group;
    inst.ram_mb = std::clamp(ram_mb, 1024, 32768);
    inst.min_ram_mb = std::clamp(config_.default_min_ram_mb, 256, inst.ram_mb);
    inst.extra_jvm_args = config_.default_extra_jvm_args;
    inst.fullscreen = config_.default_fullscreen;
    inst.custom_window_size = config_.default_custom_window_size;
    inst.window_width = config_.default_window_width;
    inst.window_height = config_.default_window_height;
    inst.last_played = "Ready to play";
    inst.badge = MakeBadge(inst.name);

    std::error_code ec;
    std::filesystem::create_directories(InstanceGameDir(inst), ec);
    std::filesystem::create_directories(InstanceGameDir(inst) / "mods", ec);
    std::filesystem::create_directories(InstanceGameDir(inst) / "resourcepacks", ec);
    std::filesystem::create_directories(InstanceGameDir(inst) / "shaderpacks", ec);

    instances_.push_back(std::move(inst));
    selected_id_ = instances_.back().id;
    Save();
    return instances_.back();
}

Instance* InstanceManager::DuplicateInstance(const std::string& id) {
    const Instance* src = FindById(id);
    if (!src) return nullptr;

    Instance src_copy = *src;
    std::string copy_name = src_copy.name + " (Copy)";
    std::string base = MakeSlugId(copy_name);
    std::string new_id = base;
    int suffix = 2;
    while (FindById(new_id) != nullptr) {
        new_id = base + "-" + std::to_string(suffix++);
    }

    Instance dup = src_copy;
    dup.id = new_id;
    dup.name = copy_name;
    dup.play_time_seconds = 0;
    dup.last_played = "Ready to play";
    dup.badge = MakeBadge(dup.name);

    std::filesystem::path src_dir = InstanceGameDir(src_copy);
    std::filesystem::path dst_dir = InstanceGameDir(dup);
    std::error_code ec;
    std::filesystem::create_directories(dst_dir, ec);

    for (const char* sub : {"mods", "config", "resourcepacks", "shaderpacks"}) {
        if (std::filesystem::exists(src_dir / sub, ec)) {
            std::filesystem::copy(
                src_dir / sub,
                dst_dir / sub,
                std::filesystem::copy_options::recursive | std::filesystem::copy_options::overwrite_existing,
                ec);
        }
    }
    if (std::filesystem::exists(src_dir / "options.txt", ec)) {
        std::filesystem::remove(dst_dir / "options.txt", ec);
        std::filesystem::copy_file(
            src_dir / "options.txt", dst_dir / "options.txt", std::filesystem::copy_options::overwrite_existing, ec);
    }

    instances_.push_back(std::move(dup));
    selected_id_ = instances_.back().id;
    Save();
    return &instances_.back();
}

bool InstanceManager::SetInstanceVersion(const std::string& id, const std::string& mc_version) {
    if (mc_version.empty()) return false;
    auto* inst = FindById(id);
    if (!inst || inst->mc_version == mc_version) return false;
    inst->mc_version = mc_version;
    Save();
    return true;
}

bool InstanceManager::DeleteInstance(const std::string& id) {
    auto it = std::find_if(instances_.begin(), instances_.end(), [&](const Instance& i) { return i.id == id; });
    if (it == instances_.end()) return false;
    instances_.erase(it);
    if (selected_id_ == id) {
        selected_id_ = instances_.empty() ? "" : instances_.front().id;
    }
    Save();
    return true;
}

void InstanceManager::EnsureDefaultInstance(const std::string& latest_release_version) {
    if (!instances_.empty()) return;
    std::string ver = latest_release_version.empty() ? "1.21.4" : latest_release_version;
    CreateInstance("Survival Vanilla", ver, config_.default_ram_mb);
}

void InstanceManager::TouchLastPlayed(const std::string& id) {
    if (auto* inst = FindById(id)) {
        inst->last_played = FormatTodayLabel();
        Save();
    }
}

void InstanceManager::AddPlayTime(const std::string& id, int64_t delta_seconds) {
    if (delta_seconds <= 0) return;
    if (auto* inst = FindById(id)) {
        inst->play_time_seconds += delta_seconds;
        Save();
    }
}

std::filesystem::path InstanceManager::InstanceGameDir(const Instance& inst) const {
    return paths::InstancesDir() / inst.id / ".minecraft";
}

bool SupportsQuickPlay(const std::string& version_id) {
    // Supported natively in Minecraft 1.20+ (and year-versioned 26.x+)
    try {
        size_t dot = version_id.find('.');
        if (dot == std::string::npos) return false;
        int first = std::stoi(version_id.substr(0, dot));
        if (first >= 26) return true;
        if (first == 1) {
            std::string rest = version_id.substr(dot + 1);
            int minor = std::stoi(rest);
            return minor >= 20;
        }
    } catch (...) {}
    return false;
}

bool InstanceManager::BuildLaunchCommand(const Instance& inst,
                                         const mojang::VersionDetails& details,
                                         const auth::Account& account,
                                         const std::vector<mojang::JavaRuntime>& runtimes,
                                         LaunchCommand& out_cmd,
                                         std::string& out_error,
                                         const std::string& quick_play_world,
                                         const std::string& quick_play_multiplayer) const {
    std::string java_override = !inst.java_path_override.empty() ? inst.java_path_override : config_.custom_java_path;
    auto selected_java = mojang::JavaFinder::SelectBest(runtimes, details.java_major_version, java_override);
    if (!selected_java) {
        out_error = "No Java installation found. Install Java " + std::to_string(details.java_major_version) + " or set a custom Java path in Settings.";
        return false;
    }

    // Prefer java.exe over javaw.exe so ProcessRunner (CREATE_NO_WINDOW) captures live stdout/stderr logs
    std::filesystem::path java_exe = selected_java->executable;
    std::error_code ec;
    if (java_exe.filename() == "javaw.exe") {
        auto console_java = java_exe.parent_path() / "java.exe";
        if (std::filesystem::exists(console_java, ec)) {
            java_exe = console_java;
        }
    }

    auto game_dir = InstanceGameDir(inst);
    std::filesystem::create_directories(game_dir, ec);
    auto natives_dir = paths::VersionsDir() / details.id / "natives";
    std::filesystem::create_directories(natives_dir, ec);

    // Build classpath (libraries + client JAR, deduplicated)
#ifdef _WIN32
    const std::string cp_sep = ";";
#else
    const std::string cp_sep = ":";
#endif
    std::string classpath;
    std::set<std::string> seen_cp;
    auto add_cp = [&](const std::filesystem::path& p) {
        std::string s = p.string();
        if (seen_cp.insert(s).second) {
            if (!classpath.empty()) classpath += cp_sep;
            classpath += s;
        }
    };
    for (const auto& lib : details.libraries) {
        if (std::filesystem::exists(lib.path, ec)) {
            add_cp(lib.path);
        }
    }
    if (!details.exclude_client_jar_from_cp && std::filesystem::exists(details.client_jar.path, ec)) {
        add_cp(details.client_jar.path);
    }

    std::map<std::string, std::string> vars = {
        {"natives_directory", natives_dir.string()},
        {"launcher_name", "BlazeLauncher"},
        {"launcher_version", BLAZE_VERSION_STRING},
        {"classpath", classpath},
        {"classpath_separator", cp_sep},
        {"library_directory", paths::LibrariesDir().string()},
        {"auth_player_name", account.username},
        {"version_name", details.id},
        {"game_directory", game_dir.string()},
        {"assets_root", paths::AssetsDir().string()},
        {"game_assets", (paths::AssetsDir() / "virtual" / "legacy").string()},
        {"assets_index_name", details.asset_index_id},
        {"auth_uuid", account.uuid},
        {"auth_access_token", account.mc_access_token.empty() ? "0" : account.mc_access_token},
        {"clientid", config_.EffectiveMsClientId().empty() ? "0" : config_.EffectiveMsClientId()},
        {"auth_xuid", account.xuid.empty() ? "0" : account.xuid},
        {"user_type", account.is_microsoft ? "msa" : "legacy"},
        {"version_type", "Blaze " + details.type},
        {"user_properties", "{}"},
        {"resolution_width", std::to_string(inst.window_width)},
        {"resolution_height", std::to_string(inst.window_height)}
    };

    out_cmd = LaunchCommand{};
    out_cmd.java_exe = java_exe;
    out_cmd.game_dir = game_dir;

    // Memory & modern GC defaults
    int xms = std::clamp(inst.min_ram_mb, 256, inst.ram_mb);
    out_cmd.args.push_back("-Xms" + std::to_string(xms) + "M");
    out_cmd.args.push_back("-Xmx" + std::to_string(inst.ram_mb) + "M");
    out_cmd.args.push_back("-XX:+UseG1GC");

    // Optional JDWP remote debugger & verbose diagnostics
    if (inst.enable_jdwp_debug) {
        out_cmd.args.push_back("-agentlib:jdwp=transport=dt_socket,server=y,suspend=n,address=*:" +
                               std::to_string(inst.jdwp_port));
    }
    if (inst.verbose_logging) {
        out_cmd.args.push_back("-Dfabric.log.level=debug");
        out_cmd.args.push_back("-Dfml.debugExit=true");
    }

    // Optional custom user JVM flags (instance override or global default)
    const std::string& effective_jvm_args = !inst.extra_jvm_args.empty()
                                                ? inst.extra_jvm_args
                                                : config_.default_extra_jvm_args;
    if (!effective_jvm_args.empty()) {
        std::stringstream ss(effective_jvm_args);
        std::string tok;
        while (ss >> tok) out_cmd.args.push_back(tok);
    }

    // Mojang JVM args
    bool has_cp = false;
    for (const auto& arg : details.jvm_args) {
        std::string resolved = ReplaceVars(arg, vars);
        if (resolved == "-cp" || resolved == "-classpath") has_cp = true;
        out_cmd.args.push_back(std::move(resolved));
    }
    if (!has_cp) {
        out_cmd.args.push_back("-Djava.library.path=" + natives_dir.string());
        out_cmd.args.push_back("-cp");
        out_cmd.args.push_back(classpath);
    }

    // Main class
    out_cmd.args.push_back(details.main_class);

    // Game args
    bool has_width = false;
    bool has_height = false;
    for (const auto& arg : details.game_args) {
        std::string resolved = ReplaceVars(arg, vars);
        if (resolved == "--width") has_width = true;
        if (resolved == "--height") has_height = true;
        out_cmd.args.push_back(std::move(resolved));
    }

    if (inst.fullscreen) {
        out_cmd.args.push_back("--fullscreen");
    } else if (inst.custom_window_size) {
        if (!has_width) {
            out_cmd.args.push_back("--width");
            out_cmd.args.push_back(std::to_string(inst.window_width));
        }
        if (!has_height) {
            out_cmd.args.push_back("--height");
            out_cmd.args.push_back(std::to_string(inst.window_height));
        }
    }

    // Optional Quick-Play directly into a saved singleplayer world or multiplayer server
    if (!quick_play_world.empty() && SupportsQuickPlay(details.id)) {
        out_cmd.args.push_back("--quickPlaySingleplayer");
        out_cmd.args.push_back(quick_play_world);
    } else if (!quick_play_multiplayer.empty()) {
        if (SupportsQuickPlay(details.id)) {
            out_cmd.args.push_back("--quickPlayMultiplayer");
            out_cmd.args.push_back(quick_play_multiplayer);
        } else {
            std::string host = quick_play_multiplayer;
            std::string port = "25565";
            if (!host.empty() && host.front() == '[') {
                auto rb = host.find(']');
                if (rb != std::string::npos) {
                    if (rb + 2 <= host.size() && host[rb + 1] == ':') port = host.substr(rb + 2);
                    host = host.substr(1, rb - 1);
                }
            } else {
                auto colon = host.rfind(':');
                if (colon != std::string::npos) {
                    port = host.substr(colon + 1);
                    host = host.substr(0, colon);
                }
            }
            if (!host.empty()) {
                out_cmd.args.push_back("--server");
                out_cmd.args.push_back(host);
                out_cmd.args.push_back("--port");
                out_cmd.args.push_back(port.empty() ? "25565" : port);
            }
        }
    }

    return true;
}

} // namespace blaze::instances
