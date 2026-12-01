#include "instances/settings_profile_manager.h"
#include "core/paths.h"

#include <nlohmann/json.hpp>

#include <algorithm>
#include <cctype>
#include <chrono>
#include <ctime>
#include <fstream>
#include <iomanip>
#include <sstream>
#include <unordered_map>
#include <unordered_set>

namespace blaze::instances {

namespace {

using json = nlohmann::json;

std::string TrimAscii(const std::string& s) {
    size_t b = 0;
    while (b < s.size() && std::isspace(static_cast<unsigned char>(s[b]))) ++b;
    size_t e = s.size();
    while (e > b && std::isspace(static_cast<unsigned char>(s[e - 1]))) --e;
    return s.substr(b, e - b);
}

std::string StripCr(std::string line) {
    if (!line.empty() && line.back() == '\r') {
        line.pop_back();
    }
    return line;
}

std::string FormatTimestampNow() {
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

std::string MakeProfileSlug(const std::string& name) {
    std::string slug;
    for (unsigned char c : name) {
        if (std::isalnum(c)) {
            slug.push_back(static_cast<char>(std::tolower(c)));
        } else if (c == ' ' || c == '-' || c == '_') {
            if (!slug.empty() && slug.back() != '-') slug.push_back('-');
        }
    }
    while (!slug.empty() && slug.back() == '-') slug.pop_back();
    if (slug.empty()) slug = "profile";
    if (slug.size() > 40) slug.resize(40);
    return slug;
}

bool IsProtectedInstanceKey(const std::string& key) {
    return key == "version" ||
           key == "lastServer" ||
           key == "resourcePacks" ||
           key == "incompatibleResourcePacks";
}

struct ParsedOptionLine {
    std::string raw_line;
    std::string key;
    std::string value;
    bool has_kv = false;
};

bool ReadOptionsLines(const std::filesystem::path& file_path,
                      std::vector<ParsedOptionLine>& out_lines,
                      std::string& out_error) {
    out_lines.clear();
    std::ifstream ifs(file_path, std::ios::binary);
    if (!ifs) {
        out_error = "Could not open options file: " + file_path.string();
        return false;
    }
    std::string line;
    while (std::getline(ifs, line)) {
        line = StripCr(std::move(line));
        ParsedOptionLine entry;
        entry.raw_line = line;
        size_t colon = line.find(':');
        if (colon != std::string::npos && colon > 0) {
            entry.key = line.substr(0, colon);
            entry.value = line.substr(colon + 1);
            entry.has_kv = true;
        }
        out_lines.push_back(std::move(entry));
    }
    return true;
}

void CreateBackupIfExists(const std::filesystem::path& target_file) {
    std::error_code ec;
    if (!std::filesystem::exists(target_file, ec) || !std::filesystem::is_regular_file(target_file, ec)) {
        return;
    }
    auto bak_path = target_file;
    bak_path += ".blaze-bak";
    std::filesystem::copy_file(target_file, bak_path, std::filesystem::copy_options::overwrite_existing, ec);
}

void ApplyLauncherFieldsFromSource(const Instance& src, Instance& dst) {
    dst.min_ram_mb = std::clamp(src.min_ram_mb, 256, 32768);
    dst.ram_mb = std::clamp(src.ram_mb, 1024, 32768);
    if (dst.min_ram_mb > dst.ram_mb) dst.min_ram_mb = dst.ram_mb;
    dst.extra_jvm_args = src.extra_jvm_args;
    dst.fullscreen = src.fullscreen;
    dst.custom_window_size = src.custom_window_size;
    dst.window_width = std::clamp(src.window_width, 320, 7680);
    dst.window_height = std::clamp(src.window_height, 240, 4320);
}

void ApplyLauncherFieldsFromProfile(const SettingsProfile& p, Instance& dst) {
    dst.min_ram_mb = std::clamp(p.min_ram_mb, 256, 32768);
    dst.ram_mb = std::clamp(p.ram_mb, 1024, 32768);
    if (dst.min_ram_mb > dst.ram_mb) dst.min_ram_mb = dst.ram_mb;
    dst.extra_jvm_args = p.extra_jvm_args;
    dst.fullscreen = p.fullscreen;
    dst.custom_window_size = p.custom_window_size;
    dst.window_width = std::clamp(p.window_width, 320, 7680);
    dst.window_height = std::clamp(p.window_height, 240, 4320);
}

} // namespace

SettingsProfileManager::OptionCategory SettingsProfileManager::ClassifyOptionKey(const std::string& key) {
    if (key.empty() || IsProtectedInstanceKey(key)) {
        return OptionCategory::Other;
    }

    // 1. Keybinds (all Minecraft key_* entries)
    if (key.rfind("key_", 0) == 0) {
        return OptionCategory::Keybinds;
    }

    // 2. Audio (soundCategory_* + accessibility/audio toggles)
    if (key.rfind("soundCategory_", 0) == 0) {
        return OptionCategory::Audio;
    }
    static const std::unordered_set<std::string> kAudioKeys = {
        "showSubtitles",
        "directionalAudio",
        "soundDevice",
        "narrator",
        "narratorHotkey",
        "musicFrequency",
        "showNowPlayingToast"
    };
    if (kAudioKeys.count(key) > 0) {
        return OptionCategory::Audio;
    }

    // 3. Controls & mouse/input
    static const std::unordered_set<std::string> kControlKeys = {
        "mouseSensitivity",
        "invertYMouse",
        "touchscreen",
        "discrete_mouse_scroll",
        "mouseWheelSensitivity",
        "rawMouseInput",
        "autoJump",
        "toggleCrouch",
        "toggleSprint",
        "operatorItemsTab",
        "autoSuggestions",
        "highContrastBlockOutline",
        "allowServerListing"
    };
    if (kControlKeys.count(key) > 0) {
        return OptionCategory::Controls;
    }

    // 4. Video, graphics & HUD display
    static const std::unordered_set<std::string> kVideoKeys = {
        "fov",
        "renderDistance",
        "simulationDistance",
        "entityDistanceScaling",
        "guiScale",
        "particles",
        "maxFps",
        "graphicsMode",
        "ao",
        "renderClouds",
        "enableVsync",
        "fullscreen",
        "overrideWidth",
        "overrideHeight",
        "gamma",
        "mipmapLevels",
        "biomeBlendRadius",
        "entityShadows",
        "bobView",
        "darknessEffectScale",
        "fovEffectScale",
        "glintSpeed",
        "glintStrength",
        "damageTiltStrength",
        "prioritizeChunkUpdates",
        "inactivityFpsLimit",
        "cloudHeight",
        "menuBackgroundBlurriness",
        "screenEffectScale",
        "chatScale",
        "chatWidth",
        "chatHeightFocused",
        "chatHeightUnfocused",
        "chatOpacity",
        "textBackgroundOpacity",
        "backgroundForChatOnly",
        "chatLineSpacing",
        "chatDelay",
        "reducedDebugInfo",
        "fboEnable",
        "fancyGraphics",
        "useVbo",
        "attackIndicator",
        "mainHand",
        "highContrast",
        "hideLightningFlash",
        "darkMojangStudiosBackground",
        "showAutosaveIndicator",
        "telemetryOptInExtra"
    };
    if (kVideoKeys.count(key) > 0) {
        return OptionCategory::Video;
    }

    return OptionCategory::Other;
}

bool SettingsProfileManager::KeyMatchesScope(const std::string& key, const SettingsSyncScope& scope) {
    if (IsProtectedInstanceKey(key)) return false;
    switch (ClassifyOptionKey(key)) {
        case OptionCategory::Keybinds: return scope.keybinds;
        case OptionCategory::Controls: return scope.controls;
        case OptionCategory::Video:    return scope.video;
        case OptionCategory::Audio:    return scope.audio;
        case OptionCategory::Other:    return false;
    }
    return false;
}

bool SettingsProfileManager::MergeOptionsFile(const std::filesystem::path& src_options,
                                              const std::filesystem::path& dst_options,
                                              const SettingsSyncScope& scope,
                                              int& out_keys_applied,
                                              std::string& out_error) {
    out_keys_applied = 0;
    if (!scope.HasOptionCategories()) {
        return true;
    }

    std::error_code ec;
    if (!std::filesystem::exists(src_options, ec)) {
        return true; // Nothing to merge
    }

    std::vector<ParsedOptionLine> src_lines;
    if (!ReadOptionsLines(src_options, src_lines, out_error)) {
        return false;
    }

    std::unordered_map<std::string, std::string> filtered_src;
    std::vector<std::string> filtered_order;
    for (const auto& entry : src_lines) {
        if (!entry.has_kv) continue;
        if (!KeyMatchesScope(entry.key, scope)) continue;
        if (filtered_src.find(entry.key) == filtered_src.end()) {
            filtered_order.push_back(entry.key);
        }
        filtered_src[entry.key] = entry.value;
    }

    if (filtered_src.empty()) {
        return true;
    }

    std::vector<std::string> output_lines;
    std::unordered_set<std::string> written_keys;

    if (std::filesystem::exists(dst_options, ec)) {
        std::vector<ParsedOptionLine> dst_lines;
        if (!ReadOptionsLines(dst_options, dst_lines, out_error)) {
            return false;
        }
        for (const auto& d : dst_lines) {
            if (d.has_kv) {
                auto it = filtered_src.find(d.key);
                if (it != filtered_src.end()) {
                    output_lines.push_back(d.key + ":" + it->second);
                    written_keys.insert(d.key);
                    ++out_keys_applied;
                    continue;
                }
            }
            output_lines.push_back(d.raw_line);
        }
    }

    for (const auto& key : filtered_order) {
        if (written_keys.count(key) == 0) {
            output_lines.push_back(key + ":" + filtered_src[key]);
            ++out_keys_applied;
        }
    }

    std::filesystem::create_directories(dst_options.parent_path(), ec);
    CreateBackupIfExists(dst_options);

    std::ofstream ofs(dst_options, std::ios::binary | std::ios::trunc);
    if (!ofs) {
        out_error = "Could not write options.txt: " + dst_options.string();
        return false;
    }
    for (const auto& line : output_lines) {
        ofs << line << "\n";
    }
    if (!ofs.good()) {
        out_error = "Write error while saving options.txt: " + dst_options.string();
        return false;
    }
    return true;
}

bool SettingsProfileManager::CopyServersDat(const std::filesystem::path& src_servers,
                                            const std::filesystem::path& dst_servers,
                                            std::string& out_error) {
    std::error_code ec;
    if (!std::filesystem::exists(src_servers, ec)) {
        return true; // Source has no servers.dat; silently skip
    }
    std::filesystem::create_directories(dst_servers.parent_path(), ec);
    CreateBackupIfExists(dst_servers);
    std::filesystem::copy_file(src_servers, dst_servers, std::filesystem::copy_options::overwrite_existing, ec);
    if (ec) {
        out_error = "Failed to copy servers.dat: " + ec.message();
        return false;
    }
    return true;
}

std::filesystem::path SettingsProfileManager::ProfileDir(const std::string& id) const {
    return paths::SettingsProfilesDir() / id;
}

void SettingsProfileManager::SortProfiles() {
    std::sort(profiles_.begin(), profiles_.end(), [](const SettingsProfile& a, const SettingsProfile& b) {
        if (a.updated_at != b.updated_at) return a.updated_at > b.updated_at;
        return a.name < b.name;
    });
}

void SettingsProfileManager::Load() {
    paths::EnsureBaseDirs();
    profiles_.clear();

    const auto root = paths::SettingsProfilesDir();
    std::error_code ec;
    if (!std::filesystem::exists(root, ec)) return;

    for (const auto& entry : std::filesystem::directory_iterator(root, ec)) {
        if (!entry.is_directory(ec)) continue;
        const auto meta_file = entry.path() / "meta.json";
        if (!std::filesystem::exists(meta_file, ec)) continue;

        std::ifstream ifs(meta_file);
        if (!ifs) continue;
        try {
            json j;
            ifs >> j;
            SettingsProfile p;
            p.id = j.value("id", entry.path().filename().string());
            p.name = j.value("name", p.id);
            p.description = j.value("description", "");
            p.source_instance_name = j.value("source_instance_name", "");
            p.created_at = j.value("created_at", "");
            p.updated_at = j.value("updated_at", p.created_at);

            if (j.contains("scope") && j["scope"].is_object()) {
                const auto& sc = j["scope"];
                p.scope.keybinds = sc.value("keybinds", true);
                p.scope.controls = sc.value("controls", true);
                p.scope.video = sc.value("video", true);
                p.scope.audio = sc.value("audio", true);
                p.scope.servers_dat = sc.value("servers_dat", true);
                p.scope.launcher_settings = sc.value("launcher_settings", false);
            }

            p.option_key_count = j.value("option_key_count", 0);
            p.min_ram_mb = std::clamp(j.value("min_ram_mb", 512), 256, 32768);
            p.ram_mb = std::clamp(j.value("ram_mb", 4096), 1024, 32768);
            p.extra_jvm_args = j.value("extra_jvm_args", "");
            p.fullscreen = j.value("fullscreen", false);
            p.custom_window_size = j.value("custom_window_size", false);
            p.window_width = std::clamp(j.value("window_width", 854), 320, 7680);
            p.window_height = std::clamp(j.value("window_height", 480), 240, 4320);

            p.has_options_txt = std::filesystem::exists(entry.path() / "options.txt", ec);
            p.has_servers_dat = std::filesystem::exists(entry.path() / "servers.dat", ec);

            if (!p.id.empty()) {
                profiles_.push_back(std::move(p));
            }
        } catch (...) {
            // Skip malformed profile directory
        }
    }

    SortProfiles();
}

const SettingsProfile* SettingsProfileManager::FindById(const std::string& id) const {
    for (const auto& p : profiles_) {
        if (p.id == id) return &p;
    }
    return nullptr;
}

std::string SettingsProfileManager::MakeUniqueProfileId(const std::string& name) const {
    std::string base = MakeProfileSlug(name);
    std::string candidate = base;
    int suffix = 2;
    while (FindById(candidate) != nullptr) {
        candidate = base + "-" + std::to_string(suffix++);
    }
    return candidate;
}

bool SettingsProfileManager::WriteMetaFile(const SettingsProfile& profile, std::string& out_error) const {
    const auto dir = ProfileDir(profile.id);
    std::error_code ec;
    std::filesystem::create_directories(dir, ec);

    json j = {
        {"id", profile.id},
        {"name", profile.name},
        {"description", profile.description},
        {"source_instance_name", profile.source_instance_name},
        {"created_at", profile.created_at},
        {"updated_at", profile.updated_at},
        {"scope", {
            {"keybinds", profile.scope.keybinds},
            {"controls", profile.scope.controls},
            {"video", profile.scope.video},
            {"audio", profile.scope.audio},
            {"servers_dat", profile.scope.servers_dat},
            {"launcher_settings", profile.scope.launcher_settings}
        }},
        {"option_key_count", profile.option_key_count},
        {"min_ram_mb", profile.min_ram_mb},
        {"ram_mb", profile.ram_mb},
        {"extra_jvm_args", profile.extra_jvm_args},
        {"fullscreen", profile.fullscreen},
        {"custom_window_size", profile.custom_window_size},
        {"window_width", profile.window_width},
        {"window_height", profile.window_height}
    };

    std::ofstream ofs(dir / "meta.json", std::ios::trunc);
    if (!ofs) {
        out_error = "Failed to write profile metadata file.";
        return false;
    }
    ofs << j.dump(2);
    return ofs.good();
}

bool SettingsProfileManager::SaveProfileFromInstance(const std::string& name,
                                                     const std::string& description,
                                                     const Instance& source_inst,
                                                     const std::filesystem::path& source_game_dir,
                                                     const SettingsSyncScope& scope,
                                                     const std::string& overwrite_id,
                                                     SettingsProfile& out_profile,
                                                     std::string& out_error) {
    if (!scope.HasAny()) {
        out_error = "Select at least one settings category to save.";
        return false;
    }

    const SettingsProfile* existing = overwrite_id.empty() ? nullptr : FindById(overwrite_id);
    std::string clean_name = TrimAscii(name);
    if (clean_name.empty() && existing) {
        clean_name = existing->name;
    }
    if (clean_name.empty()) {
        out_error = "Enter a name for the settings profile.";
        return false;
    }

    const std::filesystem::path src_options = source_game_dir / "options.txt";
    const std::filesystem::path src_servers = source_game_dir / "servers.dat";

    std::error_code ec;
    const bool src_has_options = scope.HasOptionCategories() && std::filesystem::exists(src_options, ec);
    const bool src_has_servers = scope.servers_dat && std::filesystem::exists(src_servers, ec);

    // Collect filtered options.txt lines from source
    std::vector<std::string> captured_options;
    if (src_has_options) {
        std::vector<ParsedOptionLine> lines;
        if (!ReadOptionsLines(src_options, lines, out_error)) {
            return false;
        }
        std::unordered_set<std::string> seen;
        for (const auto& line : lines) {
            if (!line.has_kv) continue;
            if (!KeyMatchesScope(line.key, scope)) continue;
            if (seen.insert(line.key).second) {
                captured_options.push_back(line.key + ":" + line.value);
            }
        }
    }

    if (captured_options.empty() && !src_has_servers && !scope.launcher_settings) {
        out_error = "No matching settings found in '" + source_inst.name +
                    "'. Launch the instance once to generate options.txt, or include RAM/JVM settings.";
        return false;
    }

    SettingsProfile prof;
    const std::string now_ts = FormatTimestampNow();
    if (existing) {
        prof.id = existing->id;
        prof.created_at = existing->created_at.empty() ? now_ts : existing->created_at;
    } else {
        prof.id = MakeUniqueProfileId(clean_name);
        prof.created_at = now_ts;
    }
    prof.name = clean_name;
    prof.description = TrimAscii(description);
    prof.source_instance_name = source_inst.name;
    prof.updated_at = now_ts;
    prof.scope = scope;
    prof.option_key_count = static_cast<int>(captured_options.size());

    prof.min_ram_mb = source_inst.min_ram_mb;
    prof.ram_mb = source_inst.ram_mb;
    prof.extra_jvm_args = source_inst.extra_jvm_args;
    prof.fullscreen = source_inst.fullscreen;
    prof.custom_window_size = source_inst.custom_window_size;
    prof.window_width = source_inst.window_width;
    prof.window_height = source_inst.window_height;

    const auto dir = ProfileDir(prof.id);
    std::filesystem::create_directories(dir, ec);
    if (ec) {
        out_error = "Failed to create profile directory: " + ec.message();
        return false;
    }

    const auto dst_options = dir / "options.txt";
    if (!captured_options.empty()) {
        std::ofstream ofs(dst_options, std::ios::binary | std::ios::trunc);
        if (!ofs) {
            out_error = "Failed to save profile options.txt.";
            return false;
        }
        for (const auto& l : captured_options) {
            ofs << l << "\n";
        }
        prof.has_options_txt = true;
    } else {
        std::filesystem::remove(dst_options, ec);
        prof.has_options_txt = false;
    }

    const auto dst_servers = dir / "servers.dat";
    if (src_has_servers) {
        std::filesystem::copy_file(src_servers, dst_servers, std::filesystem::copy_options::overwrite_existing, ec);
        if (ec) {
            out_error = "Failed to save profile servers.dat: " + ec.message();
            return false;
        }
        prof.has_servers_dat = true;
    } else {
        std::filesystem::remove(dst_servers, ec);
        prof.has_servers_dat = false;
    }

    if (!WriteMetaFile(prof, out_error)) {
        return false;
    }

    auto it = std::find_if(profiles_.begin(), profiles_.end(), [&](const SettingsProfile& p) {
        return p.id == prof.id;
    });
    if (it != profiles_.end()) {
        *it = prof;
    } else {
        profiles_.push_back(prof);
    }
    SortProfiles();
    out_profile = prof;
    return true;
}

bool SettingsProfileManager::RenameProfile(const std::string& id,
                                           const std::string& new_name,
                                           std::string& out_error) {
    std::string clean = TrimAscii(new_name);
    if (clean.empty()) {
        out_error = "Profile name cannot be empty.";
        return false;
    }
    for (auto& p : profiles_) {
        if (p.id == id) {
            p.name = clean;
            p.updated_at = FormatTimestampNow();
            if (!WriteMetaFile(p, out_error)) {
                return false;
            }
            SortProfiles();
            return true;
        }
    }
    out_error = "Settings profile not found.";
    return false;
}

bool SettingsProfileManager::DeleteProfile(const std::string& id, std::string& out_error) {
    auto it = std::find_if(profiles_.begin(), profiles_.end(), [&](const SettingsProfile& p) {
        return p.id == id;
    });
    if (it == profiles_.end()) {
        out_error = "Settings profile not found.";
        return false;
    }
    std::error_code ec;
    std::filesystem::remove_all(ProfileDir(id), ec);
    profiles_.erase(it);
    return true;
}

bool SettingsProfileManager::ApplyProfileToInstance(const std::string& profile_id,
                                                    Instance& target_inst,
                                                    const std::filesystem::path& target_game_dir,
                                                    bool& out_instance_config_changed,
                                                    std::string& out_error) const {
    out_instance_config_changed = false;
    const auto* prof = FindById(profile_id);
    if (!prof) {
        out_error = "Settings profile not found.";
        return false;
    }

    const auto dir = ProfileDir(prof->id);
    if (prof->scope.HasOptionCategories() && prof->has_options_txt) {
        int keys_applied = 0;
        if (!MergeOptionsFile(dir / "options.txt", target_game_dir / "options.txt",
                              prof->scope, keys_applied, out_error)) {
            return false;
        }
    }

    if (prof->scope.servers_dat && prof->has_servers_dat) {
        if (!CopyServersDat(dir / "servers.dat", target_game_dir / "servers.dat", out_error)) {
            return false;
        }
    }

    if (prof->scope.launcher_settings) {
        ApplyLauncherFieldsFromProfile(*prof, target_inst);
        out_instance_config_changed = true;
    }

    return true;
}

bool SettingsProfileManager::ApplyProfileToAllInstances(const std::string& profile_id,
                                                        InstanceManager& manager,
                                                        const std::set<std::string>& running_ids,
                                                        SettingsSyncResult& out_result) const {
    out_result = SettingsSyncResult{};
    const auto* prof = FindById(profile_id);
    if (!prof) {
        out_result.error = "Settings profile not found.";
        return false;
    }

    bool any_config_changed = false;
    for (auto& inst : manager.Instances()) {
        if (running_ids.count(inst.id) > 0) {
            ++out_result.skipped_running_count;
            out_result.skipped_names.push_back(inst.name);
            continue;
        }
        bool cfg_changed = false;
        std::string err;
        if (!ApplyProfileToInstance(profile_id, inst, manager.InstanceGameDir(inst), cfg_changed, err)) {
            out_result.error = "Failed on '" + inst.name + "': " + err;
            if (any_config_changed) manager.Save();
            return false;
        }
        if (cfg_changed) any_config_changed = true;
        ++out_result.updated_count;
        out_result.updated_names.push_back(inst.name);
    }

    if (any_config_changed) {
        manager.Save();
    }
    return true;
}

bool SettingsProfileManager::SyncFromInstanceToAll(const Instance& source_inst,
                                                   InstanceManager& manager,
                                                   const std::set<std::string>& running_ids,
                                                   const SettingsSyncScope& scope,
                                                   SettingsSyncResult& out_result) const {
    out_result = SettingsSyncResult{};
    if (!scope.HasAny()) {
        out_result.error = "Select at least one settings category to sync.";
        return false;
    }

    const auto src_dir = manager.InstanceGameDir(source_inst);
    const auto src_options = src_dir / "options.txt";
    const auto src_servers = src_dir / "servers.dat";

    std::error_code ec;
    const bool has_opts = scope.HasOptionCategories() && std::filesystem::exists(src_options, ec);
    const bool has_srvs = scope.servers_dat && std::filesystem::exists(src_servers, ec);

    if (!has_opts && !has_srvs && !scope.launcher_settings) {
        out_result.error = "Source instance '" + source_inst.name +
                           "' has no matching options.txt or servers.dat yet. Launch it once or include RAM/JVM settings.";
        return false;
    }

    // Copy source snapshot fields in case source_inst lives inside manager.Instances()
    const Instance src_copy = source_inst;
    bool any_config_changed = false;

    for (auto& target : manager.Instances()) {
        if (target.id == src_copy.id) continue;
        if (running_ids.count(target.id) > 0) {
            ++out_result.skipped_running_count;
            out_result.skipped_names.push_back(target.name);
            continue;
        }

        const auto dst_dir = manager.InstanceGameDir(target);
        std::string err;

        if (has_opts) {
            int applied = 0;
            if (!MergeOptionsFile(src_options, dst_dir / "options.txt", scope, applied, err)) {
                out_result.error = "Failed syncing options.txt to '" + target.name + "': " + err;
                if (any_config_changed) manager.Save();
                return false;
            }
        }

        if (has_srvs) {
            if (!CopyServersDat(src_servers, dst_dir / "servers.dat", err)) {
                out_result.error = "Failed syncing servers.dat to '" + target.name + "': " + err;
                if (any_config_changed) manager.Save();
                return false;
            }
        }

        if (scope.launcher_settings) {
            ApplyLauncherFieldsFromSource(src_copy, target);
            any_config_changed = true;
        }

        ++out_result.updated_count;
        out_result.updated_names.push_back(target.name);
    }

    if (any_config_changed) {
        manager.Save();
    }
    return true;
}

} // namespace blaze::instances
