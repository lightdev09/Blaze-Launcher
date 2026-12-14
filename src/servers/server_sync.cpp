#include "servers/server_manager.h"
#include "core/crypto.h"
#include "core/file_batch.h"
#include "mods/mod_platform.h"

#include <algorithm>
#include <cctype>
#include <unordered_map>
#include <unordered_set>

namespace blaze::servers {
namespace fs = std::filesystem;
namespace {
std::string Lower(std::string s) {
    for (char& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

std::string StripDisabledLower(std::string s) {
    s = Lower(s);
    if (s.ends_with(".disabled")) s.resize(s.size() - 9);
    return s;
}

bool SingleName(const fs::path& name) {
    return !name.empty() && name == name.filename() && name != "." && name != "..";
}
} // namespace

bool ServerManager::ImportWorld(const fs::path& instance_dir, const fs::path& server_dir,
                                const std::string& world, std::string& error) {
    error.clear();
    const auto source = instance_dir / "saves" / world;
    const auto target = server_dir / "world";
    std::error_code ec;
    if (!SingleName(world) || !fs::is_regular_file(source / "level.dat", ec)) {
        error = "Missing or invalid source world: " + world;
        return false;
    }
    QTemporaryDir temp(QString::fromStdWString((server_dir / ".world-XXXXXX").wstring()));
    if (!temp.isValid() || fs::exists(target, ec) || ec) {
        error = "Cannot stage world import or destination already exists.";
        return false;
    }
    const auto staged = fs::path(temp.path().toStdWString()) / "world";
    fs::copy(source, staged, fs::copy_options::recursive | fs::copy_options::skip_symlinks, ec);
    if (!ec) fs::remove(staged / "session.lock", ec);
    if (!ec) fs::rename(staged, target, ec);
    if (ec) {
        error = "World import failed for " + world + ": " + ec.message();
        return false;
    }
    return true;
}

bool ServerManager::SyncFilesFromInstance(const std::filesystem::path& instance_game_dir,
                                          const std::filesystem::path& server_dir,
                                          const std::set<std::string>& included_mod_files,
                                          bool copy_configs,
                                          bool clean_removed_mods,
                                          int& out_mods_copied,
                                          int& out_config_files_copied,
                                          std::string& out_error) {
    out_mods_copied = 0;
    out_config_files_copied = 0;
    out_error.clear();
    std::error_code ec;
    fs::create_directories(server_dir, ec);
    if (ec) { out_error = ec.message(); return false; }
    files::FileBatch batch(server_dir);
    const auto dst_mods = server_dir / "mods";
    int configs = 0;
    try {
        for (const auto& name : included_mod_files) {
            if (!SingleName(name)) { out_error = "Invalid mod name: " + name; return false; }
            if (!batch.Stage(instance_game_dir / "mods" / name, dst_mods / name, out_error)) return false;
        }
        if (clean_removed_mods && fs::exists(dst_mods)) {
            for (const auto& entry : fs::directory_iterator(dst_mods)) {
                if (!entry.is_regular_file()) continue;
                auto name = entry.path().filename().string();
                if (StripDisabledLower(name).ends_with(".jar") && !included_mod_files.count(name) &&
                    !batch.Remove(entry.path(), out_error)) return false;
            }
        }
        if (copy_configs) {
            for (const auto* name : {"config", "defaultconfigs", "kubejs", "scripts", "global_packs"}) {
                const auto dir = instance_game_dir / name;
                if (!fs::exists(dir)) continue;
                for (const auto& entry : fs::recursive_directory_iterator(dir)) {
                    if (!entry.is_regular_file()) continue;
                    auto rel = entry.path().lexically_relative(instance_game_dir);
                    if (!batch.Stage(entry.path(), server_dir / rel, out_error)) return false;
                    ++configs;
                }
            }
        }
    } catch (const fs::filesystem_error& e) {
        out_error = e.what();
        return false;
    }
    if (!batch.Apply(out_error)) return false;

    // Copy tracked Modrinth/CurseForge metadata (icons, titles, authors, project IDs) for synced mods
    {
        std::set<std::string> included_low;
        for (const auto& fn : included_mod_files) included_low.insert(StripDisabledLower(fn));

        auto src_manifest = mods::ModPlatform::LoadContentManifest(instance_game_dir);
        auto dst_manifest = mods::ModPlatform::LoadContentManifest(server_dir);

        if (clean_removed_mods) {
            dst_manifest.erase(
                std::remove_if(dst_manifest.begin(), dst_manifest.end(), [&](const mods::InstalledContentMeta& m) {
                    if (m.category != "mods") return false;
                    return !std::filesystem::exists(dst_mods / m.file_name, ec) &&
                           !std::filesystem::exists(dst_mods / (m.file_name + ".disabled"), ec);
                }),
                dst_manifest.end());
        }

        bool manifest_changed = clean_removed_mods;
        for (const auto& sm : src_manifest) {
            if (sm.category != "mods") continue;
            std::string key = StripDisabledLower(sm.file_name);
            if (included_low.count(key) == 0) continue;
            auto it = std::find_if(dst_manifest.begin(), dst_manifest.end(), [&](const mods::InstalledContentMeta& dm) {
                return dm.category == "mods" && StripDisabledLower(dm.file_name) == key;
            });
            if (it == dst_manifest.end()) {
                dst_manifest.push_back(sm);
                manifest_changed = true;
            } else {
                *it = sm;
                manifest_changed = true;
            }
        }
        if (manifest_changed && !mods::ModPlatform::SaveContentManifest(server_dir, dst_manifest)) {
            out_error = "Cannot save server content metadata.";
            return false;
        }
    }
    batch.Commit();
    out_mods_copied = static_cast<int>(included_mod_files.size());
    out_config_files_copied = configs;
    return true;
}

bool ServerManager::SyncInstanceModsToServerIncremental(const std::filesystem::path& inst_dir,
                                         const std::filesystem::path& srv_dir,
                                         const std::string& srv_platform,
                                         const std::vector<std::string>& removed_files,
                                         int& out_copied,
                                         int& out_removed,
                                         int& out_skipped_client,
                                         bool& out_needs_meta_lookup, std::string& error) try {
    error.clear();
    out_copied = 0;
    out_removed = 0;
    out_skipped_client = 0;
    out_needs_meta_lookup = false;

    if (!IsModdedPlatform(srv_platform)) return true;

    std::error_code ec;
    const auto inst_mods = inst_dir / "mods";
    const auto srv_mods = srv_dir / "mods";
    if (!fs::exists(inst_mods)) return true;
    fs::create_directories(srv_mods);
    files::FileBatch batch(srv_dir);

    // 1. Analyze enabled instance mods (3-layer client-only filter)
    const auto analyzed = servers::ServerManager::AnalyzeInstanceModsForServer(inst_dir, true);

    // 2. Load source instance manifest & server manifest so icons/titles/authors travel immediately
    const auto inst_manifest = mods::ModPlatform::LoadContentManifest(inst_dir);
    std::unordered_map<std::string, mods::InstalledContentMeta> inst_meta_by_base;
    for (const auto& entry : inst_manifest) {
        if (entry.category == "mods" && !entry.file_name.empty()) {
            inst_meta_by_base[StripDisabledLower(entry.file_name)] = entry;
        }
    }

    auto srv_manifest = mods::ModPlatform::LoadContentManifest(srv_dir);
    std::unordered_map<std::string, size_t> srv_meta_idx;
    for (size_t i = 0; i < srv_manifest.size(); ++i) {
        if (srv_manifest[i].category == "mods" && !srv_manifest[i].file_name.empty()) {
            srv_meta_idx[StripDisabledLower(srv_manifest[i].file_name)] = i;
        }
    }
    bool manifest_dirty = false;

    // 3. Copy or update compatible mods (skipping client-only and server-disabled mods)
    for (const auto& m : analyzed) {
        if (m.client_only) {
            ++out_skipped_client;
            continue;
        }
        const auto src = inst_mods / m.file_name;

        const auto dst_disabled = srv_mods / (m.file_name + ".disabled");
        if (std::filesystem::exists(dst_disabled, ec)) {
            // Respect explicit disable on the server side
            continue;
        }

        const auto dst = srv_mods / m.file_name;
        const auto hash = crypto::Sha1FileHex(src);
        if (!hash) { error = "Cannot read " + src.string(); return false; }
        if (crypto::Sha1FileHex(dst) != hash) {
            if (!batch.Stage(src, dst, error, *hash)) return false;
            ++out_copied;
        }

        const std::string base = StripDisabledLower(m.file_name);
        auto im_it = inst_meta_by_base.find(base);
        auto sm_it = srv_meta_idx.find(base);
        if (im_it != inst_meta_by_base.end()) {
            if (sm_it == srv_meta_idx.end()) {
                mods::InstalledContentMeta copy_meta = im_it->second;
                copy_meta.category = "mods";
                copy_meta.file_name = m.file_name;
                copy_meta.pinned = false;
                srv_meta_idx[base] = srv_manifest.size();
                srv_manifest.push_back(std::move(copy_meta));
                manifest_dirty = true;
            } else {
                auto& dst_meta = srv_manifest[sm_it->second];
                if (dst_meta.sha1 != *hash) {
                    dst_meta.sha1 = *hash;
                    dst_meta.version_id = im_it->second.version_id;
                    dst_meta.version_number = im_it->second.version_number;
                    manifest_dirty = true;
                }
                if (dst_meta.icon_url.empty() && !im_it->second.icon_url.empty()) {
                    dst_meta.icon_url = im_it->second.icon_url;
                    manifest_dirty = true;
                }
                if (dst_meta.title.empty() && !im_it->second.title.empty()) {
                    dst_meta.title = im_it->second.title;
                    manifest_dirty = true;
                }
                if (dst_meta.author.empty() && !im_it->second.author.empty()) {
                    dst_meta.author = im_it->second.author;
                    manifest_dirty = true;
                }
                if (dst_meta.project_id.empty() && !im_it->second.project_id.empty()) {
                    dst_meta.platform = im_it->second.platform;
                    dst_meta.project_id = im_it->second.project_id;
                    dst_meta.slug = im_it->second.slug;
                    dst_meta.version_id = im_it->second.version_id;
                    dst_meta.version_number = im_it->second.version_number;
                    manifest_dirty = true;
                }
            }
        } else if (sm_it == srv_meta_idx.end() || srv_manifest[sm_it->second].icon_url.empty()) {
            out_needs_meta_lookup = true;
        }
    }

    // 4. Remove explicitly removed/disabled mods & any mod currently .disabled in the instance
    std::unordered_set<std::string> remove_bases;
    for (const auto& rf : removed_files) {
        std::string b = StripDisabledLower(rf);
        if (!b.empty()) remove_bases.insert(std::move(b));
    }
    for (const auto& entry : std::filesystem::directory_iterator(inst_mods, ec)) {
        if (!entry.is_regular_file(ec)) continue;
        std::string fn = entry.path().filename().string();
        std::string low = fn;
        for (char& c : low) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        if (low.size() > 13 && low.compare(low.size() - 13, 13, ".jar.disabled") == 0) {
            remove_bases.insert(StripDisabledLower(fn));
        }
    }

    if (!remove_bases.empty()) {
        for (const auto& entry : std::filesystem::directory_iterator(srv_mods, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            const std::string base = StripDisabledLower(entry.path().filename().string());
            if (remove_bases.count(base) > 0) {
                if (!batch.Remove(entry.path(), error)) return false;
                ++out_removed;
            }
        }
        const size_t before = srv_manifest.size();
        srv_manifest.erase(
            std::remove_if(srv_manifest.begin(), srv_manifest.end(), [&](const mods::InstalledContentMeta& e) {
                return e.category == "mods" && remove_bases.count(StripDisabledLower(e.file_name)) > 0;
            }),
            srv_manifest.end());
        if (srv_manifest.size() != before) manifest_dirty = true;
    }

    if (!batch.Apply(error)) return false;
    if (manifest_dirty && !mods::ModPlatform::SaveContentManifest(srv_dir, srv_manifest)) {
        error = "Cannot save synced server metadata.";
        return false;
    }
    batch.Commit();
    return true;
} catch (const fs::filesystem_error& e) {
    error = e.what();
    return false;
}

} // namespace blaze::servers
