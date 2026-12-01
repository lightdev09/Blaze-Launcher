#include "core/paths.h"

#include <nlohmann/json.hpp>

#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <fstream>
#include <mutex>
#include <vector>

#ifdef _WIN32
#include <windows.h>
#endif

namespace blaze::paths {

namespace {

using json = nlohmann::json;

std::mutex g_data_dir_mutex;
std::filesystem::path g_custom_data_dir;
bool g_initialized = false;

std::string NormalizePathKey(const std::filesystem::path& p) {
    std::error_code ec;
    auto canon = std::filesystem::weakly_canonical(p, ec);
    std::string s = (ec ? p : canon).lexically_normal().generic_string();
    while (s.size() > 1 && s.back() == '/') s.pop_back();
#ifdef _WIN32
    for (char& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
#endif
    return s;
}

bool IsSubPathOf(const std::filesystem::path& child, const std::filesystem::path& parent) {
    std::string c = NormalizePathKey(child);
    std::string p = NormalizePathKey(parent);
    if (c.size() <= p.size()) return false;
    return c.rfind(p, 0) == 0 && c[p.size()] == '/';
}

std::string RewritePathPrefix(const std::string& raw,
                              const std::filesystem::path& old_root,
                              const std::filesystem::path& new_root) {
    if (raw.empty()) return raw;
    std::filesystem::path orig(raw);
    std::string orig_norm = NormalizePathKey(orig);
    std::string old_norm = NormalizePathKey(old_root);
    if (orig_norm == old_norm) {
        return new_root.string();
    }
    if (orig_norm.size() > old_norm.size() &&
        orig_norm.rfind(old_norm, 0) == 0 &&
        orig_norm[old_norm.size()] == '/') {
        std::error_code ec;
        auto rel = std::filesystem::relative(orig, old_root, ec);
        if (!ec && !rel.empty()) {
            return (new_root / rel).string();
        }
        std::string tail = orig.generic_string();
        std::string old_gen = old_root.generic_string();
        if (tail.size() > old_gen.size()) {
            std::string sub = tail.substr(old_gen.size());
            while (!sub.empty() && (sub.front() == '/' || sub.front() == '\\')) sub.erase(sub.begin());
            return (new_root / std::filesystem::path(sub)).string();
        }
    }
    return raw;
}

void RewriteJsonPathsInDir(const std::filesystem::path& new_root, const std::filesystem::path& old_root) {
    auto rewrite_file = [&](const std::filesystem::path& file_path, auto&& mutator) {
        std::ifstream ifs(file_path);
        if (!ifs) return;
        try {
            json j;
            ifs >> j;
            ifs.close();
            if (mutator(j)) {
                std::ofstream ofs(file_path, std::ios::trunc);
                if (ofs) ofs << j.dump(2);
            }
        } catch (...) {}
    };

    rewrite_file(new_root / "instances.json", [&](json& j) {
        bool changed = false;
        if (j.contains("instances") && j["instances"].is_array()) {
            for (auto& it : j["instances"]) {
                for (const char* key : {"icon_path", "banner_path"}) {
                    if (it.contains(key) && it[key].is_string()) {
                        std::string v = it[key].get<std::string>();
                        std::string nv = RewritePathPrefix(v, old_root, new_root);
                        if (nv != v) {
                            it[key] = nv;
                            changed = true;
                        }
                    }
                }
            }
        }
        return changed;
    });

    rewrite_file(new_root / "accounts.json", [&](json& j) {
        bool changed = false;
        if (j.contains("accounts") && j["accounts"].is_array()) {
            for (auto& a : j["accounts"]) {
                for (const char* key : {"cached_skin_path", "cached_cape_path"}) {
                    if (a.contains(key) && a[key].is_string()) {
                        std::string v = a[key].get<std::string>();
                        std::string nv = RewritePathPrefix(v, old_root, new_root);
                        if (nv != v) {
                            a[key] = nv;
                            changed = true;
                        }
                    }
                }
                if (a.contains("capes") && a["capes"].is_array()) {
                    for (auto& c : a["capes"]) {
                        if (c.contains("cached_path") && c["cached_path"].is_string()) {
                            std::string v = c["cached_path"].get<std::string>();
                            std::string nv = RewritePathPrefix(v, old_root, new_root);
                            if (nv != v) {
                                c["cached_path"] = nv;
                                changed = true;
                            }
                        }
                    }
                }
            }
        }
        return changed;
    });

    rewrite_file(new_root / "skins_library" / "wardrobe.json", [&](json& j) {
        bool changed = false;
        if (j.is_array()) {
            for (auto& s : j) {
                if (s.contains("png_path") && s["png_path"].is_string()) {
                    std::string v = s["png_path"].get<std::string>();
                    std::string nv = RewritePathPrefix(v, old_root, new_root);
                    if (nv != v) {
                        s["png_path"] = nv;
                        changed = true;
                    }
                }
            }
        }
        return changed;
    });
}

} // namespace

std::wstring Utf8ToWide(const std::string& utf8) {
    if (utf8.empty()) return {};
#ifdef _WIN32
    int len = MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
    if (len <= 0) return {};
    std::wstring wide(static_cast<size_t>(len), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), wide.data(), len);
    return wide;
#else
    return std::wstring(utf8.begin(), utf8.end());
#endif
}

std::string WideToUtf8(const std::wstring& wide) {
    if (wide.empty()) return {};
#ifdef _WIN32
    int len = WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), nullptr, 0, nullptr, nullptr);
    if (len <= 0) return {};
    std::string utf8(static_cast<size_t>(len), '\0');
    WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), utf8.data(), len, nullptr, nullptr);
    return utf8;
#else
    return std::string(wide.begin(), wide.end());
#endif
}

std::filesystem::path ExeDir() {
#ifdef _WIN32
    std::vector<wchar_t> buf(32768, L'\0');
    DWORD len = GetModuleFileNameW(nullptr, buf.data(), static_cast<DWORD>(buf.size()));
    if (len > 0 && len < buf.size()) {
        return std::filesystem::path(std::wstring(buf.data(), len)).parent_path();
    }
#endif
    return std::filesystem::current_path();
}

std::filesystem::path DefaultDataDir() {
#ifdef _WIN32
    if (const wchar_t* appdata = _wgetenv(L"APPDATA"); appdata && *appdata) {
        return std::filesystem::path(appdata) / L"BlazeLauncher";
    }
#else
    if (const char* home = std::getenv("HOME"); home && *home) {
        return std::filesystem::path(home) / ".local" / "share" / "BlazeLauncher";
    }
#endif
    return ExeDir() / "blaze_data";
}

std::filesystem::path StoragePointerFile() {
    return DefaultDataDir() / "storage_location.json";
}

void InitDataDir() {
    std::lock_guard<std::mutex> lk(g_data_dir_mutex);
    g_initialized = true;
    g_custom_data_dir.clear();

    std::ifstream ifs(StoragePointerFile());
    if (!ifs) return;
    try {
        json j;
        ifs >> j;
        std::string custom = j.value("data_dir", "");
        if (!custom.empty()) {
            std::filesystem::path p(Utf8ToWide(custom));
            if (NormalizePathKey(p) != NormalizePathKey(DefaultDataDir())) {
                std::error_code ec;
                std::filesystem::create_directories(p, ec);
                if (!ec && std::filesystem::is_directory(p, ec)) {
                    g_custom_data_dir = p;
                }
            }
        }
    } catch (...) {}
}

std::filesystem::path DataDir() {
    std::lock_guard<std::mutex> lk(g_data_dir_mutex);
    if (!g_initialized) {
        g_initialized = true;
        std::ifstream ifs(StoragePointerFile());
        if (ifs) {
            try {
                json j;
                ifs >> j;
                std::string custom = j.value("data_dir", "");
                if (!custom.empty()) {
                    std::filesystem::path p(Utf8ToWide(custom));
                    if (NormalizePathKey(p) != NormalizePathKey(DefaultDataDir())) {
                        std::error_code ec;
                        if (std::filesystem::exists(p, ec) && std::filesystem::is_directory(p, ec)) {
                            g_custom_data_dir = p;
                        }
                    }
                }
            } catch (...) {}
        }
    }
    return g_custom_data_dir.empty() ? DefaultDataDir() : g_custom_data_dir;
}

bool IsCustomDataDir() {
    return NormalizePathKey(DataDir()) != NormalizePathKey(DefaultDataDir());
}

bool SetCustomDataDir(const std::filesystem::path& new_dir, std::string& out_error) {
    std::filesystem::path target = new_dir.empty() ? DefaultDataDir() : new_dir.lexically_normal();
    const bool is_default = (NormalizePathKey(target) == NormalizePathKey(DefaultDataDir()));

    std::error_code ec;
    std::filesystem::create_directories(target, ec);
    if (ec || !std::filesystem::is_directory(target, ec)) {
        out_error = "Could not create or access target folder: " + target.string();
        return false;
    }

    // Verify write permission with a temporary probe file
    auto probe = target / ".blaze_write_test.tmp";
    {
        std::ofstream test_ofs(probe, std::ios::trunc);
        if (!test_ofs) {
            out_error = "Target folder is not writable: " + target.string();
            return false;
        }
        test_ofs << "ok";
    }
    std::filesystem::remove(probe, ec);

    std::filesystem::create_directories(DefaultDataDir(), ec);
    if (is_default) {
        std::filesystem::remove(StoragePointerFile(), ec);
        std::lock_guard<std::mutex> lk(g_data_dir_mutex);
        g_initialized = true;
        g_custom_data_dir.clear();
    } else {
        json ptr = {{"data_dir", WideToUtf8(target.wstring())}};
        std::ofstream ofs(StoragePointerFile(), std::ios::trunc);
        if (!ofs) {
            out_error = "Failed to save storage pointer file in " + DefaultDataDir().string();
            return false;
        }
        ofs << ptr.dump(2);
        std::lock_guard<std::mutex> lk(g_data_dir_mutex);
        g_initialized = true;
        g_custom_data_dir = target;
    }

    EnsureBaseDirs();
    return true;
}

bool RelocateDataDir(const std::filesystem::path& new_dir,
                     bool copy_existing,
                     bool remove_old_after_copy,
                     std::function<void(const std::string& status, int percent)> on_progress,
                     std::string& out_error) {
    auto report = [&](const std::string& st, int pct) {
        if (on_progress) on_progress(st, pct);
    };

    const std::filesystem::path old_dir = DataDir();
    const std::filesystem::path target = new_dir.empty() ? DefaultDataDir() : new_dir.lexically_normal();

    if (NormalizePathKey(old_dir) == NormalizePathKey(target)) {
        out_error = "Selected folder is already the active Blaze Launcher data directory.";
        return false;
    }
    if (copy_existing && (IsSubPathOf(target, old_dir) || IsSubPathOf(old_dir, target))) {
        out_error = "Cannot copy data into a nested subfolder or parent of the current data directory. Choose a separate folder.";
        return false;
    }

    report("Verifying target storage folder...", 5);
    std::error_code ec;
    std::filesystem::create_directories(target, ec);
    if (ec || !std::filesystem::is_directory(target, ec)) {
        out_error = "Could not create target directory: " + target.string();
        return false;
    }

    auto probe = target / ".blaze_write_test.tmp";
    {
        std::ofstream test_ofs(probe, std::ios::trunc);
        if (!test_ofs) {
            out_error = "Target folder is not writable: " + target.string();
            return false;
        }
        test_ofs << "ok";
    }
    std::filesystem::remove(probe, ec);

    std::vector<std::filesystem::path> copied_top_entries;
    if (copy_existing && std::filesystem::exists(old_dir, ec)) {
        report("Scanning existing launcher files...", 10);
        std::vector<std::filesystem::path> files_to_copy;
        for (const auto& top : std::filesystem::directory_iterator(old_dir, ec)) {
            std::string fname = top.path().filename().string();
            if (fname == "storage_location.json" || fname == ".blaze_write_test.tmp") continue;
            copied_top_entries.push_back(top.path());
            if (top.is_regular_file(ec)) {
                files_to_copy.push_back(top.path());
            } else if (top.is_directory(ec)) {
                for (const auto& entry : std::filesystem::recursive_directory_iterator(
                         top.path(), std::filesystem::directory_options::skip_permission_denied, ec)) {
                    if (entry.is_regular_file(ec)) {
                        std::string ef = entry.path().filename().string();
                        if (ef == "session.lock") continue;
                        files_to_copy.push_back(entry.path());
                    }
                }
            }
        }

        const size_t total = files_to_copy.size();
        size_t done = 0;
        for (const auto& src : files_to_copy) {
            auto rel = std::filesystem::relative(src, old_dir, ec);
            if (ec || rel.empty()) continue;
            auto dst = target / rel;
            std::filesystem::create_directories(dst.parent_path(), ec);
            std::filesystem::remove(dst, ec);
            ec.clear();
            std::filesystem::copy_file(src, dst, std::filesystem::copy_options::overwrite_existing, ec);
            if (ec) {
                out_error = "Failed copying '" + rel.generic_string() + "': " + ec.message();
                return false;
            }
            ++done;
            if (done == total || (done % 16) == 0) {
                int pct = 12 + static_cast<int>((static_cast<double>(done) / std::max<size_t>(1, total)) * 74.0);
                report("Copying files (" + std::to_string(done) + "/" + std::to_string(total) + ")...", pct);
            }
        }

        report("Updating cached instance & skin paths...", 90);
        RewriteJsonPathsInDir(target, old_dir);
    }

    report("Saving new storage location...", 94);
    if (!SetCustomDataDir(target, out_error)) {
        return false;
    }

    if (copy_existing && remove_old_after_copy) {
        report("Cleaning up old storage location...", 97);
        for (const auto& entry : copied_top_entries) {
            std::error_code rec;
            std::filesystem::remove_all(entry, rec);
        }
    }

    report("Storage relocation complete.", 100);
    return true;
}

std::filesystem::path AssetsUiDir() {
    auto next_to_exe = ExeDir() / "assets" / "ui";
    if (std::filesystem::exists(next_to_exe)) {
        return next_to_exe;
    }
    auto cwd_assets = std::filesystem::current_path() / "assets" / "ui";
    if (std::filesystem::exists(cwd_assets)) {
        return cwd_assets;
    }
    return next_to_exe;
}

std::filesystem::path VersionsDir() { return DataDir() / "versions"; }
std::filesystem::path LibrariesDir() { return DataDir() / "libraries"; }
std::filesystem::path AssetsDir() { return DataDir() / "assets"; }
std::filesystem::path InstancesDir() { return DataDir() / "instances"; }
std::filesystem::path SettingsProfilesDir() { return DataDir() / "settings_profiles"; }
std::filesystem::path RuntimesDir() { return DataDir() / "runtime"; }
std::filesystem::path SkinsCacheDir() { return DataDir() / "cache" / "skins"; }

std::filesystem::path ConfigFile() { return DataDir() / "config.json"; }
std::filesystem::path AccountsFile() { return DataDir() / "accounts.json"; }
std::filesystem::path InstancesFile() { return DataDir() / "instances.json"; }

void EnsureBaseDirs() {
    std::error_code ec;
    std::filesystem::create_directories(DataDir(), ec);
    std::filesystem::create_directories(VersionsDir(), ec);
    std::filesystem::create_directories(LibrariesDir(), ec);
    std::filesystem::create_directories(AssetsDir() / "indexes", ec);
    std::filesystem::create_directories(AssetsDir() / "objects", ec);
    std::filesystem::create_directories(InstancesDir(), ec);
    std::filesystem::create_directories(SettingsProfilesDir(), ec);
    std::filesystem::create_directories(RuntimesDir(), ec);
    std::filesystem::create_directories(SkinsCacheDir(), ec);
}

} // namespace blaze::paths
