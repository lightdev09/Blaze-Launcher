#include "core/file_batch.h"
#include "instances/snapshot_manager.h"

#include "core/crypto.h"
#include "debug/crash_analyzer.h"
#include "mods/mod_platform.h"

#include <nlohmann/json.hpp>

#include <algorithm>
#include <chrono>
#include <cctype>
#include <ctime>
#include <fstream>
#include <iomanip>
#include <map>
#include <random>
#include <set>
#include <sstream>
#include <unordered_map>
#include <unordered_set>

namespace blaze::instances {

namespace {

using json = nlohmann::json;

std::string ToLower(std::string s) {
    for (char& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

std::string Trim(const std::string& s) {
    size_t b = 0;
    while (b < s.size() && std::isspace(static_cast<unsigned char>(s[b]))) ++b;
    size_t e = s.size();
    while (e > b && std::isspace(static_cast<unsigned char>(s[e - 1]))) --e;
    return s.substr(b, e - b);
}

std::string StripDisabled(std::string fn) {
    if (fn.size() > 9 && ToLower(fn.substr(fn.size() - 9)) == ".disabled") {
        fn.resize(fn.size() - 9);
    }
    return fn;
}

std::string NowIsoLocal() {
    auto now = std::chrono::system_clock::now();
    std::time_t t = std::chrono::system_clock::to_time_t(now);
    std::tm lt{};
#ifdef _WIN32
    localtime_s(&lt, &t);
#else
    localtime_r(&t, &lt);
#endif
    std::ostringstream os;
    os << std::put_time(&lt, "%Y-%m-%d %H:%M:%S");
    return os.str();
}

std::string MakeSnapshotId() {
    auto now = std::chrono::system_clock::now();
    std::time_t t = std::chrono::system_clock::to_time_t(now);
    std::tm lt{};
#ifdef _WIN32
    localtime_s(&lt, &t);
#else
    localtime_r(&t, &lt);
#endif
    static thread_local std::mt19937 rng{std::random_device{}()};
    std::uniform_int_distribution<uint32_t> dist(0, 0xFFFF);
    std::ostringstream os;
    os << "snap_" << std::put_time(&lt, "%Y%m%d_%H%M%S") << "_"
       << std::hex << std::setw(4) << std::setfill('0') << dist(rng);
    return os.str();
}

bool IsLikelyBinaryData(const std::string& bytes) {
    size_t sample = std::min<size_t>(bytes.size(), 4096);
    for (size_t i = 0; i < sample; ++i) {
        if (bytes[i] == '\0') return true;
    }
    return false;
}

bool IsLikelyBinaryRelPath(const std::string& rel_path) {
    std::string low = ToLower(rel_path);
    static const char* kBinExts[] = {
        ".png", ".jpg", ".jpeg", ".gif", ".webp", ".bmp", ".ico",
        ".jar", ".zip", ".gz", ".7z", ".rar", ".tar", ".ogg", ".wav", ".mp3",
        ".dat", ".nbt", ".mca", ".db", ".sqlite", ".bin", ".exe", ".dll", ".ttf", ".otf"
    };
    for (const char* ext : kBinExts) {
        std::string e(ext);
        if (low.size() >= e.size() && low.substr(low.size() - e.size()) == e) return true;
    }
    return false;
}

bool ReadFileBytes(const std::filesystem::path& p, std::string& out) {
    std::ifstream ifs(p, std::ios::binary);
    if (!ifs) return false;
    out.assign((std::istreambuf_iterator<char>(ifs)), std::istreambuf_iterator<char>());
    return true;
}

bool WriteTextAtomic(const std::filesystem::path& p, const std::string& content) {
    return files::WriteAtomic(p, content);
}

struct SnapshotManifestData {
    std::string capture_error;
    bool has_runtime = false;
    SnapshotRuntimeState runtime;
    std::vector<SnapshotModEntry> mods;
    std::vector<SnapshotFileEntry> files;
};

struct IgnoreRule {
    std::string pattern; // lowercase, forward slashes, trimmed of leading ! / and trailing /
    bool negated = false;
    bool dir_only = false;
    bool has_slash = false; // anchored or path-scoped pattern
};

std::string NormalizeRelPath(std::string p) {
    for (char& c : p) {
        if (c == '\\') c = '/';
    }
    while (!p.empty() && p.front() == '/') p.erase(p.begin());
    while (p.size() > 1 && p.back() == '/') p.pop_back();
    return ToLower(std::move(p));
}

// Glob match supporting ** (across /), * (within segment), ? (single non-/ char)
bool GlobMatchImpl(const std::string& pat, size_t pi, const std::string& str, size_t si) {
    while (pi < pat.size()) {
        // Special case: "**/" matches zero or more directory prefixes
        if (pi + 2 < pat.size() && pat[pi] == '*' && pat[pi + 1] == '*' && pat[pi + 2] == '/') {
            if (GlobMatchImpl(pat, pi + 3, str, si)) return true;
            for (size_t k = si; k < str.size(); ++k) {
                if (str[k] == '/' && GlobMatchImpl(pat, pi + 3, str, k + 1)) return true;
            }
            return false;
        }
        // "**" at end or before non-slash matches any sequence including '/'
        if (pi + 1 < pat.size() && pat[pi] == '*' && pat[pi + 1] == '*') {
            size_t next_pi = pi + 2;
            while (next_pi < pat.size() && pat[next_pi] == '*') ++next_pi;
            if (next_pi == pat.size()) return true;
            for (size_t k = si; k <= str.size(); ++k) {
                if (GlobMatchImpl(pat, next_pi, str, k)) return true;
            }
            return false;
        }
        if (pat[pi] == '*') {
            size_t next_pi = pi + 1;
            if (GlobMatchImpl(pat, next_pi, str, si)) return true;
            for (size_t k = si; k < str.size() && str[k] != '/'; ++k) {
                if (GlobMatchImpl(pat, next_pi, str, k + 1)) return true;
            }
            return false;
        }
        if (pat[pi] == '?') {
            if (si >= str.size() || str[si] == '/') return false;
            ++pi;
            ++si;
            continue;
        }
        if (si >= str.size() || pat[pi] != str[si]) return false;
        ++pi;
        ++si;
    }
    return si == str.size();
}

std::vector<IgnoreRule> ParseIgnoreRules(const std::string& text) {
    std::vector<IgnoreRule> rules;
    std::istringstream iss(text);
    std::string line;
    while (std::getline(iss, line)) {
        if (!line.empty() && line.back() == '\r') line.pop_back();
        std::string t = Trim(line);
        if (t.empty() || t[0] == '#') continue;

        IgnoreRule r;
        if (t[0] == '!') {
            r.negated = true;
            t = Trim(t.substr(1));
            if (t.empty()) continue;
        }
        for (char& c : t) {
            if (c == '\\') c = '/';
        }
        if (!t.empty() && t.front() == '/') {
            r.has_slash = true;
            while (!t.empty() && t.front() == '/') t.erase(t.begin());
        }
        if (!t.empty() && t.back() == '/') {
            r.dir_only = true;
            while (!t.empty() && t.back() == '/') t.pop_back();
        }
        if (t.empty()) continue;
        if (t.find('/') != std::string::npos) r.has_slash = true;
        r.pattern = ToLower(std::move(t));
        rules.push_back(std::move(r));
    }
    return rules;
}

bool RuleMatchesPath(const IgnoreRule& r, const std::string& norm_path) {
    if (norm_path.empty() || r.pattern.empty()) return false;

    // Collect directory prefixes & directory segments
    std::vector<std::string> dir_prefixes;
    std::vector<std::string> dir_segments;
    size_t seg_start = 0;
    for (size_t i = 0; i < norm_path.size(); ++i) {
        if (norm_path[i] == '/') {
            dir_prefixes.push_back(norm_path.substr(0, i));
            dir_segments.push_back(norm_path.substr(seg_start, i - seg_start));
            seg_start = i + 1;
        }
    }
    const std::string basename = norm_path.substr(seg_start);

    if (r.dir_only) {
        if (r.has_slash) {
            for (const auto& dp : dir_prefixes) {
                if (GlobMatchImpl(r.pattern, 0, dp, 0)) return true;
            }
            return false;
        }
        for (const auto& seg : dir_segments) {
            if (GlobMatchImpl(r.pattern, 0, seg, 0)) return true;
        }
        return false;
    }

    if (r.has_slash) {
        if (GlobMatchImpl(r.pattern, 0, norm_path, 0)) return true;
        for (const auto& dp : dir_prefixes) {
            if (GlobMatchImpl(r.pattern, 0, dp, 0)) return true;
        }
        return false;
    }

    if (GlobMatchImpl(r.pattern, 0, basename, 0)) return true;
    if (GlobMatchImpl(r.pattern, 0, norm_path, 0)) return true;
    for (const auto& seg : dir_segments) {
        if (GlobMatchImpl(r.pattern, 0, seg, 0)) return true;
    }
    return false;
}

bool MatchesIgnoreRules(const std::string& rel_path, const std::vector<IgnoreRule>& rules) {
    const std::string norm = NormalizeRelPath(rel_path);
    if (norm.empty()) return false;
    bool ignored = false;
    for (const auto& r : rules) {
        if (RuleMatchesPath(r, norm)) {
            ignored = !r.negated;
        }
    }
    return ignored;
}

json MetaToJson(const SnapshotMeta& m) {
    return json{
        {"id", m.id},
        {"parent_id", m.parent_id},
        {"label", m.label},
        {"trigger", m.trigger},
        {"is_auto", m.is_auto},
        {"created_at", m.created_at},
        {"mc_version", m.mc_version},
        {"loader", m.loader},
        {"loader_version", m.loader_version},
        {"extra_jvm_args", m.extra_jvm_args},
        {"mod_count", m.mod_count},
        {"resourcepack_count", m.resourcepack_count},
        {"shader_count", m.shader_count},
        {"datapack_count", m.datapack_count},
        {"config_file_count", m.config_file_count},
        {"jar_backup_count", m.jar_backup_count},
        {"has_jar_backups", m.has_jar_backups}
    };
}

SnapshotMeta MetaFromJson(const json& j) {
    SnapshotMeta m;
    m.id = j.value("id", "");
    m.parent_id = j.value("parent_id", "");
    m.label = j.value("label", "");
    m.trigger = j.value("trigger", "manual");
    m.is_auto = j.value("is_auto", false);
    m.created_at = j.value("created_at", "");
    m.mc_version = j.value("mc_version", "");
    m.loader = j.value("loader", "");
    m.loader_version = j.value("loader_version", "");
    m.extra_jvm_args = j.value("extra_jvm_args", "");
    m.mod_count = j.value("mod_count", 0);
    m.resourcepack_count = j.value("resourcepack_count", 0);
    m.shader_count = j.value("shader_count", 0);
    m.datapack_count = j.value("datapack_count", 0);
    m.config_file_count = j.value("config_file_count", 0);
    m.jar_backup_count = j.value("jar_backup_count", 0);
    m.has_jar_backups = j.value("has_jar_backups", false);
    return m;
}

struct SnapshotIndexData {
    std::string head_id;
    std::vector<SnapshotMeta> snapshots;
};

SnapshotIndexData LoadIndexData(const std::filesystem::path& root) {
    SnapshotIndexData idx;
    std::string raw;
    if (!ReadFileBytes(root / "index.json", raw)) return idx;
    try {
        auto j = json::parse(raw);
        idx.head_id = j.value("head_id", "");
        bool has_explicit_parents = false;
        if (j.contains("snapshots") && j["snapshots"].is_array()) {
            for (const auto& item : j["snapshots"]) {
                auto m = MetaFromJson(item);
                if (item.contains("parent_id")) has_explicit_parents = true;
                if (!m.id.empty()) idx.snapshots.push_back(std::move(m));
            }
        }
        // Backward-compat migration for v1 snapshots saved before parent_id existed
        if (!has_explicit_parents && idx.snapshots.size() > 1) {
            for (size_t i = 0; i + 1 < idx.snapshots.size(); ++i) {
                idx.snapshots[i].parent_id = idx.snapshots[i + 1].id;
            }
        }
        // Ensure head_id points to a valid snapshot if any exist
        bool head_valid = false;
        for (const auto& m : idx.snapshots) {
            if (m.id == idx.head_id) { head_valid = true; break; }
        }
        if (!head_valid && !idx.snapshots.empty()) {
            idx.head_id = idx.snapshots.front().id;
        }
        for (auto& m : idx.snapshots) {
            m.is_head = (!idx.head_id.empty() && m.id == idx.head_id);
        }
    } catch (...) {}
    return idx;
}

bool SaveIndexData(const std::filesystem::path& root, const SnapshotIndexData& idx) {
    json arr = json::array();
    for (const auto& m : idx.snapshots) arr.push_back(MetaToJson(m));
    json doc = {{"schema", 2}, {"head_id", idx.head_id}, {"snapshots", arr}};
    return WriteTextAtomic(root / "index.json", doc.dump(2));
}

bool LoadManifest(const std::filesystem::path& root,
                  const std::string& snapshot_id,
                  SnapshotManifestData& out) {
    out.has_runtime = false;
    out.runtime = SnapshotRuntimeState{};
    out.mods.clear();
    out.files.clear();
    std::string raw;
    if (!ReadFileBytes(root / snapshot_id / "manifest.json", raw)) return false;
    try {
        auto j = json::parse(raw);
        if (!j.contains("mods") || !j["mods"].is_array() ||
            !j.contains("files") || !j["files"].is_array()) return false;
        if (j.contains("runtime") && j["runtime"].is_object()) {
            const auto& jr = j["runtime"];
            out.has_runtime = true;
            out.runtime.mc_version = jr.value("mc_version", "");
            out.runtime.loader = jr.value("loader", "");
            out.runtime.loader_version = jr.value("loader_version", "");
            out.runtime.extra_jvm_args = jr.value("extra_jvm_args", "");
        }
        if (j.contains("mods") && j["mods"].is_array()) {
            for (const auto& jm : j["mods"]) {
                SnapshotModEntry e;
                e.category = jm.value("category", "mods");
                e.world_name = jm.value("world_name", "");
                e.file_name = jm.value("file_name", "");
                e.base_name = jm.value("base_name", StripDisabled(e.file_name));
                e.enabled = jm.value("enabled", true);
                e.is_dir = jm.value("is_dir", false);
                e.mod_id = jm.value("mod_id", "");
                e.display_name = jm.value("display_name", "");
                e.version = jm.value("version", "");
                e.platform = jm.value("platform", "");
                e.project_id = jm.value("project_id", "");
                e.slug = jm.value("slug", "");
                e.author = jm.value("author", "");
                e.icon_url = jm.value("icon_url", "");
                e.version_id = jm.value("version_id", "");
                e.sha1 = jm.value("sha1", "");
                e.pinned = jm.value("pinned", false);
                e.jar_backed_up = jm.value("jar_backed_up", false);
                out.mods.push_back(std::move(e));
            }
        }
        if (j.contains("files") && j["files"].is_array()) {
            for (const auto& jf : j["files"]) {
                SnapshotFileEntry f;
                f.rel_path = jf.value("rel_path", "");
                f.sha1 = jf.value("sha1", "");
                f.size_bytes = jf.value("size_bytes", uint64_t{0});
                if (f.rel_path.empty()) return false;
                out.files.push_back(std::move(f));
            }
        }
        return true;
    } catch (...) {
        return false;
    }
}

bool SaveManifest(const std::filesystem::path& root,
                  const std::string& snapshot_id,
                  const SnapshotManifestData& data) {
    json mods_arr = json::array();
    for (const auto& e : data.mods) {
        mods_arr.push_back({
            {"category", e.category},
            {"world_name", e.world_name},
            {"file_name", e.file_name},
            {"base_name", e.base_name},
            {"enabled", e.enabled},
            {"is_dir", e.is_dir},
            {"mod_id", e.mod_id},
            {"display_name", e.display_name},
            {"version", e.version},
            {"platform", e.platform},
            {"project_id", e.project_id},
            {"slug", e.slug},
            {"author", e.author},
            {"icon_url", e.icon_url},
            {"version_id", e.version_id},
            {"sha1", e.sha1},
            {"pinned", e.pinned},
            {"jar_backed_up", e.jar_backed_up}
        });
    }
    json files_arr = json::array();
    for (const auto& f : data.files) {
        files_arr.push_back({
            {"rel_path", f.rel_path},
            {"sha1", f.sha1},
            {"size_bytes", f.size_bytes}
        });
    }
    json doc = {
        {"schema", 2},
        {"runtime", {
            {"mc_version", data.runtime.mc_version},
            {"loader", data.runtime.loader},
            {"loader_version", data.runtime.loader_version},
            {"extra_jvm_args", data.runtime.extra_jvm_args}
        }},
        {"mods", mods_arr},
        {"files", files_arr}
    };
    return WriteTextAtomic(root / snapshot_id / "manifest.json", doc.dump(2));
}

// Enumerates all tracked config/script/options/shader-settings/global-pack files in game_dir
std::vector<std::filesystem::path> EnumerateTrackedConfigRelPaths(const std::filesystem::path& game_dir,
                                                                  const std::vector<IgnoreRule>& ignore_rules) {
    std::vector<std::filesystem::path> rels;
    std::error_code ec;
    constexpr uint64_t kMaxTrackedFileBytes = 16ULL * 1024ULL * 1024ULL; // 16 MB safety guard

    auto add_if_regular = [&](const std::filesystem::path& abs_path, const std::string& rel_str) {
        if (!std::filesystem::exists(abs_path, ec) || !std::filesystem::is_regular_file(abs_path, ec)) return;
        uint64_t sz = std::filesystem::file_size(abs_path, ec);
        if (ec || sz > kMaxTrackedFileBytes) return;
        if (MatchesIgnoreRules(rel_str, ignore_rules)) return;
        rels.emplace_back(rel_str);
    };

    // 1. options.txt (keybinds, video & audio settings) and optional dedicated-server root configs
    add_if_regular(game_dir / "options.txt", "options.txt");
    static const char* kServerRootConfigs[] = {
        "server.properties", "bukkit.yml", "spigot.yml", "purpur.yml", "paper.yml",
        "commands.yml", "permissions.yml", "help.yml", "eula.txt",
        "ops.json", "whitelist.json", "banned-players.json", "banned-ips.json"
    };
    for (const char* sfile : kServerRootConfigs) {
        add_if_regular(game_dir / sfile, sfile);
    }

    // 2. Recursive directories: config/, defaultconfigs/, kubejs/, scripts/, global_packs/
    static const char* kDirs[] = {"config", "defaultconfigs", "kubejs", "scripts", "global_packs"};
    for (const char* dname : kDirs) {
        auto dir = game_dir / dname;
        if (!std::filesystem::exists(dir, ec) || !std::filesystem::is_directory(dir, ec)) continue;
        for (auto it = std::filesystem::recursive_directory_iterator(
                 dir, std::filesystem::directory_options::skip_permission_denied, ec);
             !ec && it != std::filesystem::recursive_directory_iterator();
             it.increment(ec)) {
            if (!it->is_regular_file(ec)) continue;
            auto rel = std::filesystem::relative(it->path(), game_dir, ec);
            if (ec) continue;
            std::string rel_s = rel.generic_string();
            add_if_regular(it->path(), rel_s);
        }
    }

    // 2b. Dedicated server plugin config subfolders: plugins/<PluginName>/*.yml|json|toml|properties|conf|cfg|ini|txt|lang|sk|js|lua|xml|csv
    auto plugins_dir = game_dir / "plugins";
    if (std::filesystem::exists(plugins_dir, ec) && std::filesystem::is_directory(plugins_dir, ec)) {
        constexpr uint64_t kMaxPluginCfgBytes = 4ULL * 1024ULL * 1024ULL;
        auto is_plugin_cfg_ext = [](const std::string& low_ext) {
            return low_ext == ".yml" || low_ext == ".yaml" || low_ext == ".json" ||
                   low_ext == ".toml" || low_ext == ".properties" || low_ext == ".conf" ||
                   low_ext == ".cfg" || low_ext == ".ini" || low_ext == ".txt" ||
                   low_ext == ".lang" || low_ext == ".xml" || low_ext == ".sk" ||
                   low_ext == ".js" || low_ext == ".lua" || low_ext == ".csv";
        };
        for (const auto& sub : std::filesystem::directory_iterator(plugins_dir, ec)) {
            if (!sub.is_directory(ec)) continue;
            std::string sub_name = ToLower(sub.path().filename().string());
            if (sub_name.empty() || sub_name[0] == '.' || sub_name == ".paper-remapped" || sub_name == "update") continue;
            for (auto it = std::filesystem::recursive_directory_iterator(
                     sub.path(), std::filesystem::directory_options::skip_permission_denied, ec);
                 !ec && it != std::filesystem::recursive_directory_iterator();
                 it.increment(ec)) {
                if (!it->is_regular_file(ec)) continue;
                std::string ext = ToLower(it->path().extension().string());
                if (!is_plugin_cfg_ext(ext)) continue;
                uint64_t sz = it->file_size(ec);
                if (ec || sz > kMaxPluginCfgBytes) continue;
                auto rel = std::filesystem::relative(it->path(), game_dir, ec);
                if (ec) continue;
                std::string rel_s = rel.generic_string();
                std::string rel_low = ToLower(rel_s);
                if (rel_low.find("/logs/") != std::string::npos ||
                    rel_low.find("/cache/") != std::string::npos ||
                    rel_low.find("/backups/") != std::string::npos) continue;
                add_if_regular(it->path(), rel_s);
            }
        }
    }

    // 3. Shader & resourcepack settings files: shaderpacks/*.txt, resourcepacks/*.txt
    static const char* kPackCfgDirs[] = {"shaderpacks", "resourcepacks"};
    for (const char* pdir : kPackCfgDirs) {
        auto sp_dir = game_dir / pdir;
        if (std::filesystem::exists(sp_dir, ec) && std::filesystem::is_directory(sp_dir, ec)) {
            for (const auto& entry : std::filesystem::directory_iterator(sp_dir, ec)) {
                if (!entry.is_regular_file(ec)) continue;
                std::string fn = entry.path().filename().string();
                std::string fn_low = ToLower(fn);
                if (fn_low.size() > 4 && fn_low.substr(fn_low.size() - 4) == ".txt") {
                    add_if_regular(entry.path(), std::string(pdir) + "/" + fn);
                }
            }
        }
    }

    std::sort(rels.begin(), rels.end(), [](const auto& a, const auto& b) {
        return a.generic_string() < b.generic_string();
    });
    return rels;
}

std::string NormalizeStorageMode(const std::string& raw) {
    std::string low = ToLower(Trim(raw));
    return low == "redownload" ? low : "copy";
}

// Detach old hard links when an existing cache entry is reused.
bool StoreBinaryFile(const std::filesystem::path& src, const std::filesystem::path& dst,
                     const std::string& hash) {
    std::error_code ec;
    if (std::filesystem::hard_link_count(dst, ec) == 1 && !ec && crypto::Sha1FileHex(dst) == hash)
        return true;
    files::FileBatch batch(dst.parent_path());
    std::string error;
    if (!batch.Stage(src, dst, error, hash) || !batch.Apply(error)) return false;
    batch.Commit();
    return true;
}

// Captures live runtime, mods, resourcepacks, shaderpacks, datapacks & config manifest
SnapshotManifestData CaptureLiveState(const std::filesystem::path& game_dir,
                                      const SnapshotRuntimeState& runtime,
                                      const std::vector<IgnoreRule>& ignore_rules,
                                      const std::filesystem::path& store_root,
                                      bool backup_jars,
                                      const std::string& storage_mode_raw,
                                      int& out_jar_backups) {
    out_jar_backups = 0;
    const std::string storage_mode = NormalizeStorageMode(storage_mode_raw);
    SnapshotManifestData data;
    data.has_runtime = true;
    data.runtime = runtime;
    std::error_code ec;

    const auto indexed = debug::CrashAnalyzer::IndexInstanceMods(game_dir);
    const auto tracked = mods::ModPlatform::LoadContentManifest(game_dir);
    std::unordered_map<std::string, const mods::InstalledContentMeta*> tracked_by_cat_base;
    for (const auto& tm : tracked) {
        tracked_by_cat_base[ToLower(tm.category) + "|" + ToLower(StripDisabled(tm.file_name))] = &tm;
    }

    const auto mods_dir = game_dir / "mods";
    const auto jars_dir = store_root.empty() ? std::filesystem::path{} : (store_root / "jars");
    const auto packs_dir = store_root.empty() ? std::filesystem::path{} : (store_root / "packs");
    const auto blobs_dir = store_root.empty() ? std::filesystem::path{} : (store_root / "blobs");
    if (!store_root.empty()) {
        std::filesystem::create_directories(blobs_dir, ec);
        if (backup_jars) {
            std::filesystem::create_directories(jars_dir, ec);
            std::filesystem::create_directories(packs_dir, ec);
        }
    }

    auto apply_tracked_meta = [&](SnapshotModEntry& e) {
        const std::string key = ToLower(e.category) + "|" + ToLower(e.base_name);
        if (auto it = tracked_by_cat_base.find(key); it != tracked_by_cat_base.end()) {
            const auto& tm = *it->second;
            e.platform = tm.platform;
            e.project_id = tm.project_id;
            e.slug = tm.slug;
            e.author = tm.author;
            e.icon_url = tm.icon_url;
            e.version_id = tm.version_id;
            e.sha1 = tm.sha1;
            e.pinned = tm.pinned;
            if (!tm.title.empty()) e.display_name = tm.title;
            if (!tm.version_number.empty()) e.version = tm.version_number;
        }
    };

    // 1. Mods (mods/*.jar / *.jar.disabled)
    for (const auto& im : indexed) {
        if (MatchesIgnoreRules("mods/" + im.file_name, ignore_rules)) continue;
        SnapshotModEntry e;
        e.category = "mods";
        e.file_name = im.file_name;
        e.base_name = StripDisabled(im.file_name);
        e.enabled = im.enabled;
        e.mod_id = im.mod_id;
        e.display_name = im.display_name;
        e.version = im.version;
        apply_tracked_meta(e);

        const auto jar_path = mods_dir / im.file_name;
        if (e.sha1.empty() || !store_root.empty()) {
            if (auto h = crypto::Sha1FileHex(jar_path)) e.sha1 = *h;
            else data.capture_error = "Could not hash " + e.file_name;
        }

        const bool is_online_tracked = !e.platform.empty() && !e.project_id.empty() && !e.version_id.empty();
        const bool should_store_bin = !store_root.empty() && backup_jars && !e.sha1.empty() &&
                                      !(storage_mode == "redownload" && is_online_tracked);
        if (should_store_bin) {
            auto dst_jar = jars_dir / (e.sha1 + ".jar");
            if (StoreBinaryFile(jar_path, dst_jar, e.sha1)) {
                e.jar_backed_up = true;
                ++out_jar_backups;
            } else data.capture_error = "Could not back up " + e.file_name;
        }
        data.mods.push_back(std::move(e));
    }

    // 1b. Dedicated server plugins (plugins/*.jar / *.jar.disabled) if present
    auto plugins_dir = game_dir / "plugins";
    if (std::filesystem::exists(plugins_dir, ec) && std::filesystem::is_directory(plugins_dir, ec)) {
        for (const auto& entry : std::filesystem::directory_iterator(plugins_dir, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            std::string fn = entry.path().filename().string();
            std::string low = ToLower(fn);
            bool is_jar = (low.size() > 4 && low.substr(low.size() - 4) == ".jar") ||
                          (low.size() > 13 && low.substr(low.size() - 13) == ".jar.disabled");
            if (!is_jar) continue;
            if (MatchesIgnoreRules("plugins/" + fn, ignore_rules)) continue;

            SnapshotModEntry e;
            e.category = "plugins";
            e.file_name = fn;
            e.base_name = StripDisabled(fn);
            e.enabled = !(low.size() > 9 && low.substr(low.size() - 9) == ".disabled");
            e.display_name = e.base_name;
            if (e.display_name.size() > 4 && ToLower(e.display_name.substr(e.display_name.size() - 4)) == ".jar") {
                e.display_name = e.display_name.substr(0, e.display_name.size() - 4);
            }
            apply_tracked_meta(e);
            if (e.sha1.empty() || !store_root.empty()) {
                if (auto h = crypto::Sha1FileHex(entry.path())) e.sha1 = *h;
                else data.capture_error = "Could not hash " + e.file_name;
            }
            const bool should_store_bin = !store_root.empty() && backup_jars && !e.sha1.empty();
            if (should_store_bin) {
                auto dst_jar = jars_dir / (e.sha1 + ".jar");
                if (StoreBinaryFile(entry.path(), dst_jar, e.sha1)) {
                    e.jar_backed_up = true;
                    ++out_jar_backups;
                } else data.capture_error = "Could not back up " + e.file_name;
            }
            data.mods.push_back(std::move(e));
        }
    }

    // 2. Resource Packs & Shader Packs (zip/disabled + folder packs; skip *.txt which are tracked as configs)
    auto scan_pack_dir = [&](const std::filesystem::path& dir,
                             const std::string& category,
                             const std::string& world_name) {
        if (!std::filesystem::exists(dir, ec) || !std::filesystem::is_directory(dir, ec)) return;
        for (const auto& entry : std::filesystem::directory_iterator(dir, ec)) {
            std::string fn = entry.path().filename().string();
            if (fn.empty() || fn[0] == '.') continue;
            std::string fn_low = ToLower(fn);
            if (fn_low.size() > 4 && fn_low.substr(fn_low.size() - 4) == ".txt") continue;
            if (fn_low.size() > 5 && fn_low.substr(fn_low.size() - 5) == ".part") continue;
            std::string rel_pack;
            if (world_name.empty()) {
                rel_pack = category + "/" + fn;
            } else if (world_name.rfind("server:", 0) == 0) {
                rel_pack = world_name.substr(7) + "/datapacks/" + fn;
            } else {
                rel_pack = "saves/" + world_name + "/datapacks/" + fn;
            }
            if (MatchesIgnoreRules(rel_pack, ignore_rules)) continue;

            bool is_dir = entry.is_directory(ec);
            bool is_file = entry.is_regular_file(ec);
            if (!is_dir && !is_file) continue;

            SnapshotModEntry e;
            e.category = category;
            e.world_name = world_name;
            e.file_name = fn;
            e.base_name = StripDisabled(fn);
            e.enabled = (e.base_name == fn);
            e.is_dir = is_dir;
            e.display_name = e.base_name;
            if (e.display_name.size() > 4 && ToLower(e.display_name.substr(e.display_name.size() - 4)) == ".zip") {
                e.display_name.resize(e.display_name.size() - 4);
            }
            apply_tracked_meta(e);

            if (is_file) {
                if (e.sha1.empty() || !store_root.empty()) {
                    if (auto h = crypto::Sha1FileHex(entry.path())) e.sha1 = *h;
                    else data.capture_error = "Could not hash " + e.file_name;
                }
                const bool is_online_pack = !e.platform.empty() && !e.project_id.empty() && !e.version_id.empty() &&
                                            (category == "resourcepacks" || category == "shaderpacks");
                const bool should_store_pack = !store_root.empty() && backup_jars && !e.sha1.empty() &&
                                               !(storage_mode == "redownload" && is_online_pack);
                if (should_store_pack) {
                    auto dst_pack = packs_dir / (e.sha1 + ".pack");
                    if (StoreBinaryFile(entry.path(), dst_pack, e.sha1)) {
                        e.jar_backed_up = true;
                        ++out_jar_backups;
                    } else data.capture_error = "Could not back up " + e.file_name;
                }
            }
            data.mods.push_back(std::move(e));
        }
    };

    scan_pack_dir(game_dir / "resourcepacks", "resourcepacks", "");
    scan_pack_dir(game_dir / "shaderpacks", "shaderpacks", "");
    scan_pack_dir(game_dir / "datapacks", "datapacks", "");

    // 3. Per-world Data Packs (client saves/<world>/datapacks/ and server <level-name>/datapacks/)
    auto saves_dir = game_dir / "saves";
    if (std::filesystem::exists(saves_dir, ec) && std::filesystem::is_directory(saves_dir, ec)) {
        for (const auto& w_entry : std::filesystem::directory_iterator(saves_dir, ec)) {
            if (!w_entry.is_directory(ec)) continue;
            std::string wname = w_entry.path().filename().string();
            if (wname.empty() || wname[0] == '.') continue;
            scan_pack_dir(w_entry.path() / "datapacks", "datapacks", wname);
        }
    }
    if (std::filesystem::exists(game_dir / "server.properties", ec)) {
        std::string level_name = "world";
        std::ifstream sp_ifs(game_dir / "server.properties");
        std::string line;
        while (std::getline(sp_ifs, line)) {
            if (!line.empty() && line.back() == '\r') line.pop_back();
            if (line.rfind("level-name=", 0) == 0) {
                std::string lv = Trim(line.substr(11));
                if (!lv.empty() && lv.find("..") == std::string::npos) level_name = lv;
                break;
            }
        }
        auto srv_dp_dir = game_dir / level_name / "datapacks";
        if (std::filesystem::exists(srv_dp_dir, ec) && std::filesystem::is_directory(srv_dp_dir, ec)) {
            scan_pack_dir(srv_dp_dir, "datapacks", "server:" + level_name);
        }
    }

    std::sort(data.mods.begin(), data.mods.end(), [](const auto& a, const auto& b) {
        if (a.category != b.category) return a.category < b.category;
        if (a.world_name != b.world_name) return a.world_name < b.world_name;
        return ToLower(a.display_name) < ToLower(b.display_name);
    });

    const auto rel_paths = EnumerateTrackedConfigRelPaths(game_dir, ignore_rules);
    for (const auto& rel : rel_paths) {
        std::string rel_s = rel.generic_string();
        auto abs_p = game_dir / rel;
        std::string bytes;
        if (!ReadFileBytes(abs_p, bytes)) {
            data.capture_error = "Cannot read " + rel_s;
            return data;
        }
        std::string h = crypto::Sha1Hex(bytes);

        if (!store_root.empty()) {
            auto blob_p = blobs_dir / h;
            if (crypto::Sha1FileHex(blob_p) != h && !WriteTextAtomic(blob_p, bytes)) {
                data.capture_error = "Cannot store " + rel_s;
                return data;
            }
        }

        SnapshotFileEntry f;
        f.rel_path = std::move(rel_s);
        f.sha1 = std::move(h);
        f.size_bytes = bytes.size();
        data.files.push_back(std::move(f));
    }

    return data;
}

std::string ModIdentityKey(const SnapshotModEntry& m) {
    std::string prefix = ToLower(m.category.empty() ? "mods" : m.category) + "|";
    if (!m.world_name.empty()) prefix += ToLower(m.world_name) + "|";
    if (!m.platform.empty() && !m.project_id.empty()) {
        return prefix + "pid:" + ToLower(m.platform) + ":" + m.project_id;
    }
    if (!m.mod_id.empty()) {
        return prefix + "mid:" + ToLower(m.mod_id);
    }
    if (!m.slug.empty()) {
        return prefix + "slug:" + ToLower(m.slug);
    }
    return prefix + "file:" + ToLower(m.base_name);
}

std::vector<std::string> SplitLinesKeep(const std::string& text) {
    std::vector<std::string> out;
    if (text.empty()) return out;
    size_t start = 0;
    while (start <= text.size()) {
        size_t nl = text.find('\n', start);
        if (nl == std::string::npos) {
            std::string line = text.substr(start);
            if (!line.empty() && line.back() == '\r') line.pop_back();
            out.push_back(std::move(line));
            break;
        }
        std::string line = text.substr(start, nl - start);
        if (!line.empty() && line.back() == '\r') line.pop_back();
        out.push_back(std::move(line));
        start = nl + 1;
        if (start == text.size()) break;
    }
    return out;
}

struct LineChangeUnit {
    int change_id = -1;
    size_t right_pos = 0;         // 0-based start line index in right (live) file
    size_t right_remove_count = 0; // number of lines to remove from right file
    std::vector<std::string> left_replacement; // lines from snapshot (left) to insert in place
};

bool IsFlatLineConfigPath(const std::string& rel_path) {
    std::string low = ToLower(rel_path);
    static const char* kFlatExts[] = {".txt", ".properties", ".cfg", ".ini", ".toml", ".conf"};
    for (const char* ext : kFlatExts) {
        std::string e(ext);
        if (low.size() >= e.size() && low.substr(low.size() - e.size()) == e) return true;
    }
    return false;
}

// Emits paired side-by-side rows and granular selectable change units for a diff hunk
void FlushChangeHunk(const std::vector<std::pair<int, std::string>>& removed,
                     const std::vector<std::pair<int, std::string>>& added,
                     size_t right_anchor_idx, // 0-based index in `b` where this hunk starts
                     bool split_pure_lines,
                     int& next_change_id,
                     std::vector<SideBySideDiffRow>& rows,
                     std::vector<LineChangeUnit>* out_units) {
    if (removed.empty() && added.empty()) return;

    // 1) 1-to-1 line edits (e.g., multiple adjacent config options changed):
    //    split each line pair into its own selectable option so users can revert individual options!
    if (removed.size() == added.size()) {
        for (size_t i = 0; i < removed.size(); ++i) {
            int cid = next_change_id++;
            SideBySideDiffRow r;
            r.change_id = cid;
            r.is_change_head = true;
            r.left_line = removed[i].first;
            r.left_text = removed[i].second;
            r.left_kind = "removed";
            r.right_line = added[i].first;
            r.right_text = added[i].second;
            r.right_kind = "added";
            rows.push_back(std::move(r));
            if (out_units) {
                LineChangeUnit u;
                u.change_id = cid;
                u.right_pos = static_cast<size_t>(added[i].first - 1);
                u.right_remove_count = 1;
                u.left_replacement = {removed[i].second};
                out_units->push_back(std::move(u));
            }
        }
        return;
    }

    // 2) Pure additions or pure deletions in flat key-value configs (.txt, .properties, .cfg, .toml):
    //    split each individual added/removed option line into its own selectable change!
    if (split_pure_lines && (removed.empty() || added.empty())) {
        if (removed.empty()) {
            for (size_t i = 0; i < added.size(); ++i) {
                int cid = next_change_id++;
                SideBySideDiffRow r;
                r.change_id = cid;
                r.is_change_head = true;
                r.left_line = 0;
                r.left_kind = "empty";
                r.right_line = added[i].first;
                r.right_text = added[i].second;
                r.right_kind = "added";
                rows.push_back(std::move(r));
                if (out_units) {
                    LineChangeUnit u;
                    u.change_id = cid;
                    u.right_pos = static_cast<size_t>(added[i].first - 1);
                    u.right_remove_count = 1;
                    out_units->push_back(std::move(u));
                }
            }
        } else {
            for (size_t i = 0; i < removed.size(); ++i) {
                int cid = next_change_id++;
                SideBySideDiffRow r;
                r.change_id = cid;
                r.is_change_head = true;
                r.left_line = removed[i].first;
                r.left_text = removed[i].second;
                r.left_kind = "removed";
                r.right_line = 0;
                r.right_kind = "empty";
                rows.push_back(std::move(r));
                if (out_units) {
                    LineChangeUnit u;
                    u.change_id = cid;
                    u.right_pos = right_anchor_idx;
                    u.right_remove_count = 0;
                    u.left_replacement = {removed[i].second};
                    out_units->push_back(std::move(u));
                }
            }
        }
        return;
    }

    // 3) Multi-line asymmetric structural hunk (e.g. JSON block or KubeJS function): keep atomic
    const int cid = next_change_id++;
    const size_t n = std::max(removed.size(), added.size());
    for (size_t i = 0; i < n; ++i) {
        SideBySideDiffRow r;
        r.change_id = cid;
        r.is_change_head = (i == 0);
        if (i < removed.size()) {
            r.left_line = removed[i].first;
            r.left_text = removed[i].second;
            r.left_kind = "removed";
        } else {
            r.left_line = 0;
            r.left_kind = "empty";
        }
        if (i < added.size()) {
            r.right_line = added[i].first;
            r.right_text = added[i].second;
            r.right_kind = "added";
        } else {
            r.right_line = 0;
            r.right_kind = "empty";
        }
        rows.push_back(std::move(r));
    }
    if (out_units) {
        LineChangeUnit u;
        u.change_id = cid;
        u.right_pos = added.empty() ? right_anchor_idx : static_cast<size_t>(added.front().first - 1);
        u.right_remove_count = added.size();
        for (const auto& p : removed) u.left_replacement.push_back(p.second);
        out_units->push_back(std::move(u));
    }
}

void ComputeLcsSideBySide(const std::vector<std::string>& a,
                          const std::vector<std::string>& b,
                          bool split_pure_lines,
                          SideBySideFileDiff& out,
                          std::vector<LineChangeUnit>* out_units = nullptr) {
    int next_change_id = 0;
    // 1. Trim identical prefix & suffix for speed
    size_t prefix = 0;
    while (prefix < a.size() && prefix < b.size() && a[prefix] == b[prefix]) {
        ++prefix;
    }
    size_t suffix = 0;
    while (suffix < (a.size() - prefix) && suffix < (b.size() - prefix) &&
           a[a.size() - 1 - suffix] == b[b.size() - 1 - suffix]) {
        ++suffix;
    }

    const size_t n = a.size() - prefix - suffix;
    const size_t m = b.size() - prefix - suffix;

    auto emit_same = [&](size_t a_idx, size_t b_idx) {
        SideBySideDiffRow r;
        r.change_id = -1;
        r.is_change_head = false;
        r.left_line = static_cast<int>(a_idx + 1);
        r.left_text = a[a_idx];
        r.left_kind = "same";
        r.right_line = static_cast<int>(b_idx + 1);
        r.right_text = b[b_idx];
        r.right_kind = "same";
        out.rows.push_back(std::move(r));
    };

    for (size_t i = 0; i < prefix; ++i) emit_same(i, i);

    constexpr size_t kMaxDpCells = 4500000ULL;
    if (n == 0 || m == 0) {
        std::vector<std::pair<int, std::string>> rem, add;
        for (size_t i = 0; i < n; ++i) {
            rem.emplace_back(static_cast<int>(prefix + i + 1), a[prefix + i]);
            ++out.lines_removed;
        }
        for (size_t j = 0; j < m; ++j) {
            add.emplace_back(static_cast<int>(prefix + j + 1), b[prefix + j]);
            ++out.lines_added;
        }
        FlushChangeHunk(rem, add, prefix, split_pure_lines, next_change_id, out.rows, out_units);
    } else if (static_cast<uint64_t>(n + 1) * static_cast<uint64_t>(m + 1) <= kMaxDpCells) {
        const size_t cols = m + 1;
        std::vector<uint32_t> dp((n + 1) * cols, 0);
        for (size_t i = n; i-- > 0;) {
            const auto& ai = a[prefix + i];
            uint32_t* row = &dp[i * cols];
            const uint32_t* next_row = &dp[(i + 1) * cols];
            for (size_t j = m; j-- > 0;) {
                if (ai == b[prefix + j]) {
                    row[j] = next_row[j + 1] + 1;
                } else {
                    row[j] = std::max(next_row[j], row[j + 1]);
                }
            }
        }

        std::vector<std::pair<int, std::string>> rem, add;
        size_t i = 0, j = 0;
        size_t hunk_right_anchor = prefix;
        while (i < n || j < m) {
            if (i < n && j < m && a[prefix + i] == b[prefix + j]) {
                if (!rem.empty() || !add.empty()) {
                    FlushChangeHunk(rem, add, hunk_right_anchor, split_pure_lines, next_change_id, out.rows, out_units);
                    rem.clear();
                    add.clear();
                }
                emit_same(prefix + i, prefix + j);
                ++i;
                ++j;
                hunk_right_anchor = prefix + j;
            } else if (i < n && (j == m || dp[(i + 1) * cols + j] >= dp[i * cols + (j + 1)])) {
                if (rem.empty() && add.empty()) hunk_right_anchor = prefix + j;
                rem.emplace_back(static_cast<int>(prefix + i + 1), a[prefix + i]);
                ++out.lines_removed;
                ++i;
            } else {
                if (rem.empty() && add.empty()) hunk_right_anchor = prefix + j;
                add.emplace_back(static_cast<int>(prefix + j + 1), b[prefix + j]);
                ++out.lines_added;
                ++j;
            }
        }
        if (!rem.empty() || !add.empty()) {
            FlushChangeHunk(rem, add, hunk_right_anchor, split_pure_lines, next_change_id, out.rows, out_units);
        }
    } else {
        out.truncated = true;
        const size_t cap = std::min<size_t>(std::max(n, m), 800);
        std::vector<std::pair<int, std::string>> rem, add;
        size_t hunk_right_anchor = prefix;
        for (size_t k = 0; k < cap; ++k) {
            if (k < n && k < m && a[prefix + k] == b[prefix + k]) {
                if (!rem.empty() || !add.empty()) {
                    FlushChangeHunk(rem, add, hunk_right_anchor, split_pure_lines, next_change_id, out.rows, out_units);
                    rem.clear();
                    add.clear();
                }
                emit_same(prefix + k, prefix + k);
                hunk_right_anchor = prefix + k + 1;
            } else {
                if (rem.empty() && add.empty()) hunk_right_anchor = prefix + std::min(k, m);
                if (k < n) {
                    rem.emplace_back(static_cast<int>(prefix + k + 1), a[prefix + k]);
                    ++out.lines_removed;
                }
                if (k < m) {
                    add.emplace_back(static_cast<int>(prefix + k + 1), b[prefix + k]);
                    ++out.lines_added;
                }
            }
        }
        if (!rem.empty() || !add.empty()) {
            FlushChangeHunk(rem, add, hunk_right_anchor, split_pure_lines, next_change_id, out.rows, out_units);
        }
    }

    for (size_t s = 0; s < suffix; ++s) {
        emit_same(a.size() - suffix + s, b.size() - suffix + s);
    }
    out.change_count = next_change_id;
}

} // namespace

std::string SnapshotManager::DefaultIgnorePatterns() {
    return
        "# Temporary, backup, lock & OS metadata files\n"
        "*.tmp\n"
        "*.bak\n"
        "*.old\n"
        "*.part\n"
        "*.lock\n"
        "*.lck\n"
        "*.blaze-bak\n"
        "Thumbs.db\n"
        ".DS_Store\n"
        "desktop.ini\n"
        "\n"
        "# Logs, caches, backups & profiler dumps\n"
        "logs/**\n"
        "crash-reports/**\n"
        "debug/**\n"
        "**/cache/**\n"
        "**/.cache/**\n"
        "**/backups/**\n"
        "kubejs/cache/**\n"
        "kubejs/exported/**\n"
        "kubejs/local/**\n"
        "scripts/.vscode/**\n"
        "*.log\n"
        "*.log.gz\n"
        "*.sparkprofile\n"
        "*.jfr\n"
        "*.hprof\n"
        "\n"
        "# Heavy map/cosmetic caches & volatile auth/session files\n"
        "config/essential/**\n"
        "config/spark/**\n"
        "config/crashassistant/**\n"
        "journeymap/data/**\n"
        "XaeroWorldMap/**\n"
        "XaeroWaypoints/**\n"
        "usercache.json\n"
        "usernamecache.json\n"
        "*.token\n"
        "*.secret\n";
}

std::string SnapshotManager::DefaultServerIgnorePatterns() {
    return
        "# Temporary, backup, lock & OS metadata files\n"
        "*.tmp\n"
        "*.bak\n"
        "*.old\n"
        "*.part\n"
        "*.lock\n"
        "*.lck\n"
        "*.blaze-bak\n"
        "Thumbs.db\n"
        ".DS_Store\n"
        "desktop.ini\n"
        "\n"
        "# Server logs, crash dumps, caches & runtime libraries\n"
        "logs/**\n"
        "crash-reports/**\n"
        "debug/**\n"
        "cache/**\n"
        "**/cache/**\n"
        "**/.cache/**\n"
        "**/backups/**\n"
        "libraries/**\n"
        "versions/**\n"
        "*.log\n"
        "*.log.gz\n"
        "*.sparkprofile\n"
        "*.jfr\n"
        "*.hprof\n"
        "\n"
        "# Remapped plugins, metrics & volatile player/auth caches\n"
        "plugins/.paper-remapped/**\n"
        "plugins/bStats/**\n"
        "plugins/spark/**\n"
        "config/spark/**\n"
        "usercache.json\n"
        "usernamecache.json\n"
        "*.token\n"
        "*.secret\n";
}

bool SnapshotManager::IsPathIgnored(const std::string& rel_path, const std::string& ignore_patterns_text) {
    auto rules = ParseIgnoreRules(ignore_patterns_text);
    return MatchesIgnoreRules(rel_path, rules);
}

std::filesystem::path SnapshotManager::SnapshotsRoot(const std::filesystem::path& game_dir) {
    auto fn = ToLower(game_dir.filename().string());
    if (fn == ".minecraft" && game_dir.has_parent_path()) {
        return game_dir.parent_path() / "snapshots";
    }
    return game_dir / ".blaze-snapshots";
}

std::vector<SnapshotMeta> SnapshotManager::ListSnapshots(const std::filesystem::path& game_dir) {
    return LoadIndexData(SnapshotsRoot(game_dir)).snapshots;
}

std::string SnapshotManager::GetHeadSnapshotId(const std::filesystem::path& game_dir) {
    return LoadIndexData(SnapshotsRoot(game_dir)).head_id;
}

uint64_t SnapshotManager::GetTotalStorageBytes(const std::filesystem::path& game_dir) {
    const auto root = SnapshotsRoot(game_dir);
    std::error_code ec;
    if (!std::filesystem::exists(root, ec)) return 0;
    const auto jars_dir = root / "jars";
    const auto packs_dir = root / "packs";
    uint64_t total = 0;
    for (auto it = std::filesystem::recursive_directory_iterator(
             root, std::filesystem::directory_options::skip_permission_denied, ec);
         !ec && it != std::filesystem::recursive_directory_iterator();
         it.increment(ec)) {
        if (!it->is_regular_file(ec)) continue;
        // Hard-linked JAR/pack backups shared with the live instance take 0 extra disk bytes
        auto parent = it->path().parent_path();
        if (parent == jars_dir || parent == packs_dir) {
            std::error_code lec;
            auto links = std::filesystem::hard_link_count(it->path(), lec);
            if (!lec && links > 1) continue;
        }
        uint64_t sz = it->file_size(ec);
        if (!ec) total += sz;
    }
    return total;
}

bool SnapshotManager::CreateSnapshot(const std::filesystem::path& game_dir,
                                     const SnapshotRuntimeState& runtime,
                                     const std::string& label,
                                     const std::string& trigger,
                                     bool is_auto,
                                     bool backup_jars,
                                     const std::string& storage_mode,
                                     int max_auto_snapshots,
                                     const std::string& ignore_patterns,
                                     SnapshotMeta& out_meta,
                                     std::string& out_error) {
    const auto root = SnapshotsRoot(game_dir);
    std::error_code ec;
    std::filesystem::create_directories(root, ec);
    if (ec) {
        out_error = "Failed to create snapshots directory: " + ec.message();
        return false;
    }

    auto idx = LoadIndexData(root);
    const auto rules = ParseIgnoreRules(ignore_patterns);

    int jar_backups = 0;
    SnapshotManifestData manifest = CaptureLiveState(game_dir, runtime, rules, root, backup_jars, storage_mode, jar_backups);
    if (!manifest.capture_error.empty()) {
        out_error = manifest.capture_error;
        return false;
    }

    SnapshotMeta meta;
    meta.id = MakeSnapshotId();
    meta.parent_id = idx.head_id; // Strict Git commit parent: builds on top of active HEAD
    meta.label = Trim(label).empty() ? ("Snapshot " + NowIsoLocal()) : Trim(label);
    meta.trigger = trigger.empty() ? (is_auto ? "auto_update" : "manual") : trigger;
    meta.is_auto = is_auto;
    meta.is_head = true;
    meta.created_at = NowIsoLocal();
    meta.mc_version = runtime.mc_version;
    meta.loader = runtime.loader;
    meta.loader_version = runtime.loader_version;
    meta.extra_jvm_args = runtime.extra_jvm_args;
    for (const auto& e : manifest.mods) {
        if (e.category == "resourcepacks") ++meta.resourcepack_count;
        else if (e.category == "shaderpacks") ++meta.shader_count;
        else if (e.category == "datapacks") ++meta.datapack_count;
        else ++meta.mod_count;
    }
    meta.config_file_count = static_cast<int>(manifest.files.size());
    meta.jar_backup_count = jar_backups;
    meta.has_jar_backups = backup_jars && jar_backups > 0;

    if (!SaveManifest(root, meta.id, manifest)) {
        out_error = "Failed to write snapshot manifest.";
        return false;
    }

    for (auto& existing : idx.snapshots) existing.is_head = false;
    idx.snapshots.insert(idx.snapshots.begin(), meta);
    idx.head_id = meta.id;

    // Retention pruning for auto-snapshots only (manual snapshots are preserved)
    std::vector<std::string> pruned;
    if (is_auto && max_auto_snapshots > 0) {
        int auto_seen = 0;
        std::vector<SnapshotMeta> kept;
        kept.reserve(idx.snapshots.size());
        std::unordered_map<std::string, std::string> pruned_parents;
        for (const auto& m : idx.snapshots) {
            if (m.is_auto) {
                ++auto_seen;
                if (auto_seen > max_auto_snapshots) {
                    pruned_parents[m.id] = m.parent_id;
                    pruned.push_back(m.id);
                    continue;
                }
            }
            kept.push_back(m);
        }
        // Re-link any surviving child whose parent was pruned
        for (auto& m : kept) {
            while (!m.parent_id.empty() && pruned_parents.count(m.parent_id)) {
                m.parent_id = pruned_parents[m.parent_id];
            }
        }
        idx.snapshots = std::move(kept);
    }

    if (!SaveIndexData(root, idx)) {
        out_error = "Failed to update snapshots index.";
        return false;
    }
    if (!pruned.empty()) {
        for (const auto& id : pruned) std::filesystem::remove_all(root / id, ec);
        GarbageCollect(game_dir);
    }

    out_meta = std::move(meta);
    return true;
}

bool SnapshotManager::RenameSnapshot(const std::filesystem::path& game_dir,
                                     const std::string& snapshot_id,
                                     const std::string& new_label,
                                     std::string& out_error) {
    const std::string clean = Trim(new_label);
    if (clean.empty()) {
        out_error = "Snapshot name cannot be empty.";
        return false;
    }
    const auto root = SnapshotsRoot(game_dir);
    auto idx = LoadIndexData(root);
    bool found = false;
    for (auto& m : idx.snapshots) {
        if (m.id == snapshot_id) {
            m.label = clean;
            found = true;
            break;
        }
    }
    if (!found) {
        out_error = "Snapshot not found.";
        return false;
    }
    if (!SaveIndexData(root, idx)) {
        out_error = "Failed to save renamed snapshot.";
        return false;
    }
    return true;
}

bool SnapshotManager::DeleteSnapshot(const std::filesystem::path& game_dir,
                                     const std::string& snapshot_id,
                                     std::string& out_error) {
    const auto root = SnapshotsRoot(game_dir);
    auto idx = LoadIndexData(root);
    std::string deleted_parent;
    bool found = false;
    for (const auto& m : idx.snapshots) {
        if (m.id == snapshot_id) {
            deleted_parent = m.parent_id;
            found = true;
            break;
        }
    }
    if (!found) {
        out_error = "Snapshot not found.";
        return false;
    }
    idx.snapshots.erase(std::remove_if(idx.snapshots.begin(), idx.snapshots.end(), [&](const SnapshotMeta& m) {
        return m.id == snapshot_id;
    }), idx.snapshots.end());

    // Re-link any child commit pointing to the deleted snapshot
    for (auto& m : idx.snapshots) {
        if (m.parent_id == snapshot_id) {
            m.parent_id = deleted_parent;
        }
    }
    if (idx.head_id == snapshot_id) {
        idx.head_id = !deleted_parent.empty() ? deleted_parent
                                              : (!idx.snapshots.empty() ? idx.snapshots.front().id : "");
    }

    std::error_code ec;
    std::filesystem::remove_all(root / snapshot_id, ec);
    if (!SaveIndexData(root, idx)) {
        out_error = "Failed to update snapshots index.";
        return false;
    }
    GarbageCollect(game_dir);
    return true;
}

void SnapshotManager::GarbageCollect(const std::filesystem::path& game_dir) {
    const auto root = SnapshotsRoot(game_dir);
    auto metas = ListSnapshots(game_dir);
    std::unordered_set<std::string> live_blobs;
    std::unordered_set<std::string> live_jars;
    std::unordered_set<std::string> live_packs;

    for (const auto& m : metas) {
        SnapshotManifestData data;
        if (!LoadManifest(root, m.id, data)) continue;
        for (const auto& f : data.files) {
            if (!f.sha1.empty()) live_blobs.insert(f.sha1);
        }
        for (const auto& mod : data.mods) {
            if (mod.jar_backed_up && !mod.sha1.empty()) {
                if (mod.category == "mods") live_jars.insert(mod.sha1 + ".jar");
                else live_packs.insert(mod.sha1 + ".pack");
            }
        }
    }

    std::error_code ec;
    auto blobs_dir = root / "blobs";
    if (std::filesystem::exists(blobs_dir, ec)) {
        for (const auto& entry : std::filesystem::directory_iterator(blobs_dir, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            if (!live_blobs.count(entry.path().filename().string())) {
                std::filesystem::remove(entry.path(), ec);
            }
        }
    }
    auto jars_dir = root / "jars";
    if (std::filesystem::exists(jars_dir, ec)) {
        for (const auto& entry : std::filesystem::directory_iterator(jars_dir, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            if (!live_jars.count(entry.path().filename().string())) {
                std::filesystem::remove(entry.path(), ec);
            }
        }
    }
    auto packs_dir = root / "packs";
    if (std::filesystem::exists(packs_dir, ec)) {
        for (const auto& entry : std::filesystem::directory_iterator(packs_dir, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            if (!live_packs.count(entry.path().filename().string())) {
                std::filesystem::remove(entry.path(), ec);
            }
        }
    }
}

bool SnapshotManager::ComputeDiff(const std::filesystem::path& game_dir,
                                  const std::string& base_snapshot_id,
                                  const std::string& target_snapshot_id,
                                  const SnapshotRuntimeState& current_runtime,
                                  const std::string& ignore_patterns,
                                  SnapshotDiffResult& out_diff,
                                  std::string& out_error) {
    out_diff = SnapshotDiffResult{};
    const auto root = SnapshotsRoot(game_dir);
    const auto metas = ListSnapshots(game_dir);

    auto find_meta = [&](const std::string& sid) -> const SnapshotMeta* {
        for (const auto& m : metas) {
            if (m.id == sid) return &m;
        }
        return nullptr;
    };

    SnapshotManifestData base_data;
    if (base_snapshot_id == "__EMPTY__") {
        out_diff.base_label = "Initial State";
    } else {
        if (!LoadManifest(root, base_snapshot_id, base_data)) {
            out_error = "Could not load base snapshot manifest.";
            return false;
        }
        if (const auto* bm = find_meta(base_snapshot_id)) {
            out_diff.base_label = bm->label;
            if (!base_data.has_runtime) {
                base_data.runtime.mc_version = bm->mc_version;
                base_data.runtime.loader = bm->loader;
                base_data.runtime.loader_version = bm->loader_version;
                base_data.runtime.extra_jvm_args = bm->extra_jvm_args;
            }
        } else {
            out_diff.base_label = base_snapshot_id;
        }
    }

    SnapshotManifestData target_data;
    if (target_snapshot_id.empty()) {
        int dummy = 0;
        const auto rules = ParseIgnoreRules(ignore_patterns);
        target_data = CaptureLiveState(game_dir, current_runtime, rules, {}, false, "copy", dummy);
        out_diff.target_label = "Working Tree (Uncommitted)";
    } else {
        if (!LoadManifest(root, target_snapshot_id, target_data)) {
            out_error = "Could not load target snapshot manifest.";
            return false;
        }
        if (const auto* tm = find_meta(target_snapshot_id)) {
            out_diff.target_label = tm->label;
            if (!target_data.has_runtime) {
                target_data.runtime.mc_version = tm->mc_version;
                target_data.runtime.loader = tm->loader;
                target_data.runtime.loader_version = tm->loader_version;
                target_data.runtime.extra_jvm_args = tm->extra_jvm_args;
            }
        } else {
            out_diff.target_label = target_snapshot_id;
        }
    }

    out_diff.base_snapshot_id = base_snapshot_id;
    out_diff.target_snapshot_id = target_snapshot_id;

    // 0. Diff Runtime Settings (Minecraft version, Mod Loader, Loader Version, Custom JVM Args)
    auto push_rt_diff = [&](const std::string& field, const std::string& label,
                            const std::string& old_v, const std::string& new_v) {
        if (Trim(old_v) != Trim(new_v)) {
            RuntimeDiffItem rd;
            rd.field = field;
            rd.label = label;
            rd.old_value = Trim(old_v);
            rd.new_value = Trim(new_v);
            out_diff.runtime_diffs.push_back(std::move(rd));
        }
    };
    const bool is_empty_base = (base_snapshot_id == "__EMPTY__");
    const bool full_rt = is_empty_base || (base_data.has_runtime && target_data.has_runtime);
    push_rt_diff("mc_version", "Minecraft Version", base_data.runtime.mc_version, target_data.runtime.mc_version);
    push_rt_diff("loader", "Mod Loader", base_data.runtime.loader, target_data.runtime.loader);
    if (full_rt) {
        push_rt_diff("loader_version", "Loader Version", base_data.runtime.loader_version, target_data.runtime.loader_version);
        push_rt_diff("extra_jvm_args", "Custom JVM Arguments", base_data.runtime.extra_jvm_args, target_data.runtime.extra_jvm_args);
    }

    // 1. Diff Mods, Resource Packs, Shaders, and Data Packs
    std::map<std::string, const SnapshotModEntry*> base_mods, target_mods;
    for (const auto& m : base_data.mods) base_mods[ModIdentityKey(m)] = &m;
    for (const auto& m : target_data.mods) target_mods[ModIdentityKey(m)] = &m;

    auto bump_cat_count = [&](const std::string& cat) {
        if (cat == "resourcepacks") ++out_diff.packs_changed;
        else if (cat == "shaderpacks") ++out_diff.shaders_changed;
        else if (cat == "datapacks") ++out_diff.datapacks_changed;
    };

    for (const auto& [k, bm] : base_mods) {
        auto it = target_mods.find(k);
        if (it == target_mods.end()) {
            ModDiffItem d;
            d.category = bm->category;
            d.world_name = bm->world_name;
            d.status = "removed";
            d.mod_id = bm->mod_id;
            d.display_name = bm->display_name.empty() ? bm->base_name : bm->display_name;
            d.old_version = bm->version.empty() ? bm->base_name : bm->version;
            d.old_file = bm->file_name;
            d.old_enabled = bm->enabled;
            bump_cat_count(d.category);
            out_diff.mod_diffs.push_back(std::move(d));
            ++out_diff.mods_removed;
        } else {
            const auto* tm = it->second;
            bool ver_changed = (bm->base_name != tm->base_name) ||
                               (!bm->sha1.empty() && !tm->sha1.empty() && bm->sha1 != tm->sha1) ||
                               (!bm->version.empty() && !tm->version.empty() && bm->version != tm->version);
            bool tog_changed = (bm->enabled != tm->enabled);
            if (ver_changed) {
                ModDiffItem d;
                d.category = tm->category;
                d.world_name = tm->world_name;
                d.status = "updated";
                d.mod_id = tm->mod_id.empty() ? bm->mod_id : tm->mod_id;
                d.display_name = !tm->display_name.empty() ? tm->display_name : bm->display_name;
                d.old_version = bm->version.empty() ? bm->base_name : bm->version;
                d.new_version = tm->version.empty() ? tm->base_name : tm->version;
                d.old_file = bm->file_name;
                d.new_file = tm->file_name;
                d.old_enabled = bm->enabled;
                d.new_enabled = tm->enabled;
                bump_cat_count(d.category);
                out_diff.mod_diffs.push_back(std::move(d));
                ++out_diff.mods_updated;
            } else if (tog_changed) {
                ModDiffItem d;
                d.category = tm->category;
                d.world_name = tm->world_name;
                d.status = "toggled";
                d.mod_id = tm->mod_id.empty() ? bm->mod_id : tm->mod_id;
                d.display_name = !tm->display_name.empty() ? tm->display_name : bm->display_name;
                d.old_version = bm->version.empty() ? bm->base_name : bm->version;
                d.new_version = tm->version.empty() ? tm->base_name : tm->version;
                d.old_file = bm->file_name;
                d.new_file = tm->file_name;
                d.old_enabled = bm->enabled;
                d.new_enabled = tm->enabled;
                bump_cat_count(d.category);
                out_diff.mod_diffs.push_back(std::move(d));
                ++out_diff.mods_toggled;
            }
        }
    }
    for (const auto& [k, tm] : target_mods) {
        if (base_mods.find(k) == base_mods.end()) {
            ModDiffItem d;
            d.category = tm->category;
            d.world_name = tm->world_name;
            d.status = "added";
            d.mod_id = tm->mod_id;
            d.display_name = tm->display_name.empty() ? tm->base_name : tm->display_name;
            d.new_version = tm->version.empty() ? tm->base_name : tm->version;
            d.new_file = tm->file_name;
            d.new_enabled = tm->enabled;
            bump_cat_count(d.category);
            out_diff.mod_diffs.push_back(std::move(d));
            ++out_diff.mods_added;
        }
    }

    auto cat_order = [](const std::string& c) {
        if (c == "mods") return 0;
        if (c == "resourcepacks") return 1;
        if (c == "shaderpacks") return 2;
        return 3;
    };
    auto mod_order = [](const std::string& st) {
        if (st == "updated") return 0;
        if (st == "removed") return 1;
        if (st == "added") return 2;
        return 3;
    };
    std::sort(out_diff.mod_diffs.begin(), out_diff.mod_diffs.end(), [&](const auto& a, const auto& b) {
        if (cat_order(a.category) != cat_order(b.category)) return cat_order(a.category) < cat_order(b.category);
        if (mod_order(a.status) != mod_order(b.status)) return mod_order(a.status) < mod_order(b.status);
        return ToLower(a.display_name) < ToLower(b.display_name);
    });

    // 2. Diff Config / Script Files
    std::map<std::string, const SnapshotFileEntry*> base_files, target_files;
    for (const auto& f : base_data.files) base_files[f.rel_path] = &f;
    for (const auto& f : target_data.files) target_files[f.rel_path] = &f;

    for (const auto& [rel, bf] : base_files) {
        auto it = target_files.find(rel);
        if (it == target_files.end()) {
            FileDiffSummary fs;
            fs.rel_path = rel;
            fs.status = "removed";
            fs.old_size = bf->size_bytes;
            fs.is_binary = IsLikelyBinaryRelPath(rel);
            out_diff.file_diffs.push_back(std::move(fs));
            ++out_diff.files_removed;
        } else if (bf->sha1 != it->second->sha1) {
            FileDiffSummary fs;
            fs.rel_path = rel;
            fs.status = "modified";
            fs.old_size = bf->size_bytes;
            fs.new_size = it->second->size_bytes;
            fs.is_binary = IsLikelyBinaryRelPath(rel);
            out_diff.file_diffs.push_back(std::move(fs));
            ++out_diff.files_modified;
        }
    }
    for (const auto& [rel, tf] : target_files) {
        if (base_files.find(rel) == base_files.end()) {
            FileDiffSummary fs;
            fs.rel_path = rel;
            fs.status = "added";
            fs.new_size = tf->size_bytes;
            fs.is_binary = IsLikelyBinaryRelPath(rel);
            out_diff.file_diffs.push_back(std::move(fs));
            ++out_diff.files_added;
        }
    }

    auto file_order = [](const std::string& st) {
        if (st == "modified") return 0;
        if (st == "removed") return 1;
        return 2;
    };
    std::sort(out_diff.file_diffs.begin(), out_diff.file_diffs.end(), [&](const auto& a, const auto& b) {
        if (file_order(a.status) != file_order(b.status)) return file_order(a.status) < file_order(b.status);
        return a.rel_path < b.rel_path;
    });

    return true;
}

bool SnapshotManager::ComputeCommitDiff(const std::filesystem::path& game_dir,
                                        const std::string& snapshot_id,
                                        SnapshotDiffResult& out_diff,
                                        std::string& out_error) {
    const auto metas = ListSnapshots(game_dir);
    for (const auto& m : metas) {
        if (m.id == snapshot_id) {
            std::string base_id = m.parent_id.empty() ? "__EMPTY__" : m.parent_id;
            return ComputeDiff(game_dir, base_id, snapshot_id, SnapshotRuntimeState{}, std::string{}, out_diff, out_error);
        }
    }
    out_error = "Snapshot not found.";
    return false;
}

bool SnapshotManager::ComputeFileSideBySideDiff(const std::filesystem::path& game_dir,
                                                const std::string& base_snapshot_id,
                                                const std::string& target_snapshot_id,
                                                const std::string& rel_path,
                                                SideBySideFileDiff& out_diff,
                                                std::string& out_error) {
    out_diff = SideBySideFileDiff{};
    out_diff.rel_path = rel_path;

    const auto root = SnapshotsRoot(game_dir);
    bool has_old = false;
    std::string old_bytes;
    if (base_snapshot_id != "__EMPTY__") {
        SnapshotManifestData base_data;
        if (!LoadManifest(root, base_snapshot_id, base_data)) {
            out_error = "Could not load snapshot manifest.";
            return false;
        }
        for (const auto& f : base_data.files) {
            if (f.rel_path == rel_path) {
                has_old = ReadFileBytes(root / "blobs" / f.sha1, old_bytes);
                break;
            }
        }
    }

    bool has_new = false;
    std::string new_bytes;
    if (target_snapshot_id.empty()) {
        has_new = ReadFileBytes(game_dir / rel_path, new_bytes);
    } else {
        SnapshotManifestData target_data;
        if (LoadManifest(root, target_snapshot_id, target_data)) {
            for (const auto& f : target_data.files) {
                if (f.rel_path == rel_path) {
                    has_new = ReadFileBytes(root / "blobs" / f.sha1, new_bytes);
                    break;
                }
            }
        }
    }

    if (!has_old && !has_new) {
        out_diff.status = "unchanged";
        return true;
    }
    if (!has_old && has_new) out_diff.status = "added";
    else if (has_old && !has_new) out_diff.status = "removed";
    else if (old_bytes == new_bytes) out_diff.status = "unchanged";
    else out_diff.status = "modified";

    if (IsLikelyBinaryRelPath(rel_path) || IsLikelyBinaryData(old_bytes) || IsLikelyBinaryData(new_bytes)) {
        out_diff.is_binary = true;
        return true;
    }

    auto old_lines = has_old ? SplitLinesKeep(old_bytes) : std::vector<std::string>{};
    auto new_lines = has_new ? SplitLinesKeep(new_bytes) : std::vector<std::string>{};
    ComputeLcsSideBySide(old_lines, new_lines, IsFlatLineConfigPath(rel_path), out_diff);
    return true;
}

bool SnapshotManager::RestoreSingleFile(const std::filesystem::path& game_dir,
                                        const std::string& snapshot_id,
                                        const std::string& rel_path,
                                        std::string& out_error) {
    if (rel_path.empty() || rel_path.find("..") != std::string::npos) {
        out_error = "Invalid file path.";
        return false;
    }
    const auto root = SnapshotsRoot(game_dir);
    SnapshotManifestData data;
    if (!LoadManifest(root, snapshot_id, data)) {
        out_error = "Snapshot manifest not found.";
        return false;
    }

    const auto dst = game_dir / rel_path;
    std::error_code ec;
    for (const auto& f : data.files) {
        if (f.rel_path == rel_path) {
            std::string bytes;
            if (!ReadFileBytes(root / "blobs" / f.sha1, bytes)) {
                out_error = "Snapshot blob missing for " + rel_path;
                return false;
            }
            if (!WriteTextAtomic(dst, bytes)) {
                out_error = "Failed to write restored file: " + rel_path;
                return false;
            }
            return true;
        }
    }

    // File did not exist in snapshot -> delete it to restore snapshot state
    if (std::filesystem::exists(dst, ec)) {
        std::filesystem::remove(dst, ec);
        if (ec) {
            out_error = "Failed to remove added file: " + ec.message();
            return false;
        }
    }
    return true;
}

bool SnapshotManager::RestoreFileSelectedChanges(const std::filesystem::path& game_dir,
                                                 const std::string& snapshot_id,
                                                 const std::string& rel_path,
                                                 const std::vector<int>& change_ids,
                                                 int& out_applied_count,
                                                 std::string& out_error) {
    out_applied_count = 0;
    if (rel_path.empty() || rel_path.find("..") != std::string::npos || change_ids.empty()) {
        out_error = "Select at least one config option/change to restore.";
        return false;
    }

    const auto root = SnapshotsRoot(game_dir);
    SnapshotManifestData snap_data;
    if (!LoadManifest(root, snapshot_id, snap_data)) {
        out_error = "Snapshot manifest not found.";
        return false;
    }

    bool has_old = false;
    std::string old_bytes;
    for (const auto& f : snap_data.files) {
        if (f.rel_path == rel_path) {
            has_old = ReadFileBytes(root / "blobs" / f.sha1, old_bytes);
            break;
        }
    }

    std::string new_bytes;
    bool has_new = ReadFileBytes(game_dir / rel_path, new_bytes);
    if (!has_old && !has_new) {
        out_error = "Target config file does not exist.";
        return false;
    }
    if (IsLikelyBinaryRelPath(rel_path) || IsLikelyBinaryData(old_bytes) || IsLikelyBinaryData(new_bytes)) {
        out_error = "Per-option revert is only supported for text config files.";
        return false;
    }

    auto old_lines = has_old ? SplitLinesKeep(old_bytes) : std::vector<std::string>{};
    auto new_lines = has_new ? SplitLinesKeep(new_bytes) : std::vector<std::string>{};

    SideBySideFileDiff tmp_diff;
    std::vector<LineChangeUnit> units;
    ComputeLcsSideBySide(old_lines, new_lines, IsFlatLineConfigPath(rel_path), tmp_diff, &units);

    std::unordered_set<int> wanted(change_ids.begin(), change_ids.end());
    std::vector<LineChangeUnit> selected;
    for (const auto& u : units) {
        if (wanted.count(u.change_id)) selected.push_back(u);
    }
    if (selected.empty()) {
        out_error = "Selected config options already match the snapshot.";
        return false;
    }

    // Apply edits from bottom of file to top so earlier line indices remain exact
    std::stable_sort(selected.begin(), selected.end(), [](const LineChangeUnit& a, const LineChangeUnit& b) {
        if (a.right_pos != b.right_pos) return a.right_pos > b.right_pos;
        return a.change_id > b.change_id;
    });

    for (const auto& u : selected) {
        size_t pos = std::min(u.right_pos, new_lines.size());
        size_t end = std::min(pos + u.right_remove_count, new_lines.size());
        new_lines.erase(new_lines.begin() + static_cast<std::ptrdiff_t>(pos),
                        new_lines.begin() + static_cast<std::ptrdiff_t>(end));
        new_lines.insert(new_lines.begin() + static_cast<std::ptrdiff_t>(pos),
                         u.left_replacement.begin(), u.left_replacement.end());
        ++out_applied_count;
    }

    // Preserve line ending style from existing live file (or snapshot)
    const std::string& style_ref = has_new ? new_bytes : old_bytes;
    const std::string eol = (style_ref.find("\r\n") != std::string::npos) ? "\r\n" : "\n";
    const bool trailing_nl = style_ref.empty() || style_ref.back() == '\n';

    std::ostringstream oss;
    for (size_t i = 0; i < new_lines.size(); ++i) {
        if (i > 0) oss << eol;
        oss << new_lines[i];
    }
    if (trailing_nl && !new_lines.empty()) oss << eol;

    if (!WriteTextAtomic(game_dir / rel_path, oss.str())) {
        out_error = "Failed to save updated config file: " + rel_path;
        return false;
    }
    return true;
}

CheckoutJournalInfo SnapshotManager::GetPendingCheckoutJournal(const std::filesystem::path& game_dir) {
    CheckoutJournalInfo info;
    const auto jp = SnapshotsRoot(game_dir) / ".checkout-journal.json";
    std::string raw;
    if (!ReadFileBytes(jp, raw)) return info;
    try {
        auto j = json::parse(raw);
        info.target_snapshot_id = j.value("target_snapshot_id", "");
        info.target_label = j.value("target_label", "");
        info.safety_snapshot_id = j.value("safety_snapshot_id", "");
        info.restore_mods = j.value("restore_mods", true);
        info.restore_configs = j.value("restore_configs", true);
        info.started_at = j.value("started_at", "");
        info.active = !info.target_snapshot_id.empty();
    } catch (...) {}
    return info;
}

void SnapshotManager::ClearCheckoutJournal(const std::filesystem::path& game_dir) {
    std::error_code ec;
    std::filesystem::remove(SnapshotsRoot(game_dir) / ".checkout-journal.json", ec);
}

bool SnapshotManager::RollbackSnapshot(const std::filesystem::path& game_dir,
                                       const SnapshotRuntimeState& current_runtime,
                                       const std::string& snapshot_id,
                                       bool restore_mods,
                                       bool restore_configs,
                                       bool create_safety_snapshot,
                                       bool backup_jars,
                                       const std::string& storage_mode_raw,
                                       const std::string& cf_api_key,
                                       int max_auto_snapshots,
                                       const std::string& ignore_patterns,
                                       SnapshotRollbackResult& out_result,
                                       std::string& out_error,
                                       bool create_revert_commit) {
    out_result = SnapshotRollbackResult{};
    const auto root = SnapshotsRoot(game_dir);
    const auto rules = ParseIgnoreRules(ignore_patterns);
    const std::string storage_mode = NormalizeStorageMode(storage_mode_raw);

    auto metas = ListSnapshots(game_dir);
    SnapshotMeta target_meta;
    bool found = false;
    for (const auto& m : metas) {
        if (m.id == snapshot_id) {
            target_meta = m;
            found = true;
            break;
        }
    }
    if (!found) {
        out_error = "Snapshot not found.";
        return false;
    }

    SnapshotManifestData snap;
    if (!LoadManifest(root, snapshot_id, snap)) {
        out_error = "Could not load snapshot manifest.";
        return false;
    }

    std::error_code ec;

    // A partial manifest must never be interpreted as a request to empty a category.
    const auto expected_entries = static_cast<size_t>(target_meta.mod_count) +
        target_meta.resourcepack_count + target_meta.shader_count + target_meta.datapack_count;
    if ((restore_mods && snap.mods.size() != expected_entries) ||
        (restore_configs && snap.files.size() != static_cast<size_t>(target_meta.config_file_count))) {
        out_error = "Snapshot contents do not match the index.";
        return false;
    }
    for (const auto& entry : snap.mods) {
        if (entry.file_name.empty() || (!entry.is_dir && entry.sha1.empty()) ||
            (entry.category != "mods" && entry.category != "plugins" && entry.category != "resourcepacks" &&
             entry.category != "shaderpacks" && entry.category != "datapacks")) {
            out_error = "Invalid or incomplete snapshot entry: " + entry.file_name;
            return false;
        }
    }

    // Resolve target runtime state up front
    if (restore_mods) {
        if (snap.has_runtime) {
            out_result.has_restored_runtime = true;
            out_result.restored_runtime = snap.runtime;
        } else if (!target_meta.mc_version.empty()) {
            out_result.has_restored_runtime = true;
            out_result.restored_runtime = current_runtime;
            out_result.restored_runtime.mc_version = target_meta.mc_version;
            if (!target_meta.loader.empty()) out_result.restored_runtime.loader = target_meta.loader;
            if (!target_meta.loader_version.empty()) out_result.restored_runtime.loader_version = target_meta.loader_version;
        }
    }
    const std::string effective_mc = out_result.has_restored_runtime && !out_result.restored_runtime.mc_version.empty()
                                         ? out_result.restored_runtime.mc_version
                                         : current_runtime.mc_version;
    const std::string effective_loader = out_result.has_restored_runtime && !out_result.restored_runtime.loader.empty()
                                             ? out_result.restored_runtime.loader
                                             : current_runtime.loader;

    // -------------------------------------------------------------------------
    // PHASE A: Download-Before-Mutate & SHA-1 Verification
    // Pre-fetch and hash-verify ALL missing remote files BEFORE touching any
    // live instance files so network drops leave the instance 100% untouched.
    // -------------------------------------------------------------------------
    QTemporaryDir downloads(QString::fromStdWString((root / "_preflight_XXXXXX").wstring()));
    if (!downloads.isValid()) {
        out_error = "Unable to create a snapshot staging directory.";
        return false;
    }
    const std::filesystem::path preflight_dir(downloads.path().toStdWString());
    std::unordered_map<size_t, std::filesystem::path> preflight_files;
    int preflight_redownloaded = 0;

    if (restore_mods) {
        auto dir_for_entry = [&](const SnapshotModEntry& sm) -> std::filesystem::path {
            if (sm.category == "datapacks" && !sm.world_name.empty()) {
                if (sm.world_name.starts_with("server:")) return game_dir / sm.world_name.substr(7) / "datapacks";
                return game_dir / "saves" / sm.world_name / "datapacks";
            }
            return game_dir / (sm.category.empty() ? "mods" : sm.category);
        };

        // Pre-index live SHA-1 hashes per category directory so we don't re-hash per item
        std::map<std::string, std::unordered_set<std::string>> live_shas_by_dir;
        auto has_live_sha = [&](const std::filesystem::path& dir, const std::string& sha) -> bool {
            if (sha.empty()) return false;
            std::string key = ToLower(dir.generic_string());
            auto it = live_shas_by_dir.find(key);
            if (it == live_shas_by_dir.end()) {
                std::unordered_set<std::string> shas;
                if (std::filesystem::exists(dir, ec) && std::filesystem::is_directory(dir, ec)) {
                    for (const auto& e : std::filesystem::directory_iterator(dir, ec)) {
                        if (!e.is_regular_file(ec)) continue;
                        if (auto h = crypto::Sha1FileHex(e.path())) shas.insert(ToLower(*h));
                    }
                }
                it = live_shas_by_dir.emplace(key, std::move(shas)).first;
            }
            return it->second.count(ToLower(sha)) > 0;
        };

        for (size_t i = 0; i < snap.mods.size(); ++i) {
            const auto& sm = snap.mods[i];
            if (sm.is_dir) continue;
            const bool is_mods_cat = (sm.category.empty() || sm.category == "mods" || sm.category == "plugins");
            auto cached = is_mods_cat ? (root / "jars" / (sm.sha1 + ".jar"))
                                      : (root / "packs" / (sm.sha1 + ".pack"));
            if (!sm.sha1.empty() && crypto::Sha1FileHex(cached) == ToLower(sm.sha1)) continue;

            const auto target_dir = dir_for_entry(sm);
            if (has_live_sha(target_dir, sm.sha1)) continue;

            // Missing locally: if it has remote coordinates, download & SHA-1 verify right now
            if (!sm.platform.empty() && !sm.project_id.empty() && !sm.version_id.empty() &&
                (sm.category == "mods" || sm.category == "plugins" ||
                 sm.category == "resourcepacks" || sm.category == "shaderpacks")) {
                auto item_dl_root = preflight_dir / ("item_" + std::to_string(i));
                std::filesystem::create_directories(item_dl_root, ec);
                std::string installed_fn;
                std::string dl_err;
                std::string pt = mods::ModPlatform::ProjectTypeForCategory(sm.category);
                bool dl_ok = mods::ModPlatform::InstallProjectToInstance(
                    sm.platform, sm.project_id, pt, item_dl_root,
                    effective_mc, effective_loader, cf_api_key,
                    installed_fn, dl_err, nullptr, "", sm.version_id);

                auto dl_file = item_dl_root / sm.category / installed_fn;
                if (!dl_ok || installed_fn.empty() || !std::filesystem::exists(dl_file, ec)) {

                    const std::string item_name = sm.display_name.empty() ? sm.base_name : sm.display_name;
                    out_error = "Rollback aborted (instance left untouched): failed to re-download '" +
                                item_name + "'" + (dl_err.empty() ? "." : (": " + dl_err));
                    return false;
                }

                // Re-verify SHA-1 integrity of the re-downloaded binary
                if (!sm.sha1.empty()) {
                    auto actual_sha = crypto::Sha1FileHex(dl_file);
                    if (!actual_sha || ToLower(*actual_sha) != ToLower(sm.sha1)) {

                        const std::string item_name = sm.display_name.empty() ? sm.base_name : sm.display_name;
                        out_error = "Rollback aborted (instance left untouched): SHA-1 checksum mismatch for re-downloaded '" +
                                    item_name + "'. Upstream file changed or download was corrupted.";
                        return false;
                    }
                }

                preflight_files[i] = dl_file;
                ++preflight_redownloaded;
            }
        }
    }

    // -------------------------------------------------------------------------
    // Prepare every category and config before changing the live tree.
    files::FileBatch batch(root);
    std::vector<mods::InstalledContentMeta> existing_manifest;
    if (restore_configs) {
        std::unordered_set<std::string> snap_rels;
        for (const auto& f : snap.files) {
            snap_rels.insert(ToLower(f.rel_path));
            if (f.sha1.empty() || !batch.Stage(root / "blobs" / f.sha1, game_dir / f.rel_path, out_error, f.sha1)) {
                if (f.sha1.empty()) out_error = "Missing checksum for " + f.rel_path;
                return false;
            }
            ++out_result.files_restored;
        }

        // Remove tracked (non-ignored) config/script files that were added after this snapshot
        auto current_rels = EnumerateTrackedConfigRelPaths(game_dir, rules);
        for (const auto& rel : current_rels) {
            std::string rel_s = rel.generic_string();
            if (!snap_rels.count(ToLower(rel_s))) {
                if (!batch.Remove(game_dir / rel, out_error)) return false;
                ++out_result.files_removed;
            }
        }
    }

    if (restore_mods) {
        std::vector<mods::InstalledContentMeta> restored_all_meta;
        std::unordered_set<std::string> restored_categories;

        auto restore_category_dir = [&](const std::filesystem::path& target_dir,
                                        const std::string& category,
                                        const std::string& world_name,
                                        bool is_mods_cat) {
            std::vector<size_t> desired_indices;
            for (size_t i = 0; i < snap.mods.size(); ++i) {
                if (snap.mods[i].category == category && snap.mods[i].world_name == world_name) {
                    desired_indices.push_back(i);
                }
            }
            const bool exists = std::filesystem::exists(target_dir, ec);
            if (ec) { out_error = ec.message(); return false; }
            if (desired_indices.empty() && !exists) return true;

            // Index current (non-ignored) files by SHA-1 so unchanged files are preserved even without backup
            std::unordered_map<std::string, std::filesystem::path> cur_by_sha;
            std::vector<std::filesystem::path> cur_files;
            if (exists) for (const auto& entry : std::filesystem::directory_iterator(target_dir, ec)) {
                if (!entry.is_regular_file(ec)) continue;
                std::string fn = entry.path().filename().string();
                std::string fn_low = ToLower(fn);
                if (is_mods_cat) {
                    bool is_mod = (fn_low.size() > 4 && fn_low.substr(fn_low.size() - 4) == ".jar") ||
                                  (fn_low.size() > 13 && fn_low.substr(fn_low.size() - 13) == ".jar.disabled");
                    if (!is_mod) continue;
                } else {
                    if (fn.empty() || fn[0] == '.') continue;
                    if (fn_low.size() > 4 && fn_low.substr(fn_low.size() - 4) == ".txt") continue;
                }
                std::string rel_item;
                if (world_name.empty()) {
                    rel_item = category + "/" + fn;
                } else if (world_name.rfind("server:", 0) == 0) {
                    rel_item = world_name.substr(7) + "/datapacks/" + fn;
                } else {
                    rel_item = "saves/" + world_name + "/datapacks/" + fn;
                }
                if (MatchesIgnoreRules(rel_item, rules)) continue;
                cur_files.push_back(entry.path());
                if (auto h = crypto::Sha1FileHex(entry.path())) {
                    cur_by_sha[ToLower(*h)] = entry.path();
                }
            }

            if (ec) { out_error = ec.message(); return false; }
            std::unordered_set<std::string> desired_names_low;
            for (size_t idx : desired_indices) {
                const auto& sm = snap.mods[idx];
                if (sm.is_dir) continue; // unpacked folders left untouched in place
                std::filesystem::path src_file;
                auto cached = is_mods_cat ? (root / "jars" / (sm.sha1 + ".jar"))
                                          : (root / "packs" / (sm.sha1 + ".pack"));
                if (!sm.sha1.empty() && crypto::Sha1FileHex(cached) == ToLower(sm.sha1)) {
                    src_file = cached;
                } else if (auto pit = preflight_files.find(idx); pit != preflight_files.end() && std::filesystem::exists(pit->second, ec)) {
                    src_file = pit->second;
                } else if (!sm.sha1.empty() && cur_by_sha.count(ToLower(sm.sha1))) {
                    src_file = cur_by_sha[ToLower(sm.sha1)];
                }

                if (src_file.empty()) {
                    ++out_result.mods_missing_jar;
                    out_error = "Rollback stopped. No backup or matching file for " + sm.file_name;
                    return false;
                }
                if (!batch.Stage(src_file, target_dir / sm.file_name, out_error, sm.sha1)) return false;

                desired_names_low.insert(ToLower(sm.file_name));
                ++out_result.mods_restored;

                if ((category == "mods" || category == "resourcepacks" || category == "shaderpacks") &&
                    (!sm.project_id.empty() || sm.pinned || !sm.sha1.empty())) {
                    mods::InstalledContentMeta m;
                    m.category = category;
                    m.platform = sm.platform;
                    m.project_id = sm.project_id;
                    m.slug = sm.slug;
                    m.title = sm.display_name;
                    m.author = sm.author;
                    m.icon_url = sm.icon_url;
                    m.version_id = sm.version_id;
                    m.version_number = sm.version;
                    m.file_name = sm.base_name;
                    m.sha1 = sm.sha1;
                    m.installed_loader = ToLower(effective_loader);
                    m.pinned = sm.pinned;
                    restored_all_meta.push_back(std::move(m));
                }
            }

            for (const auto& p : cur_files) {
                if (!desired_names_low.count(ToLower(p.filename().string()))) {
                    if (!batch.Remove(p, out_error)) return false;
                    ++out_result.mods_removed;
                }
            }
            restored_categories.insert(category);
            return true;
        };

        for (const std::string category : {"mods", "plugins", "resourcepacks", "shaderpacks", "datapacks"}) {
            if (!restore_category_dir(game_dir / category, category, "", category == "mods" || category == "plugins"))
                return false;
        }

        // Restore per-world datapacks for any worlds present in snapshot, saves/, or server <level-name>/datapacks/
        std::set<std::string> worlds;
        for (const auto& sm : snap.mods) {
            if (sm.category == "datapacks" && !sm.world_name.empty()) worlds.insert(sm.world_name);
        }
        auto saves_dir = game_dir / "saves";
        if (std::filesystem::exists(saves_dir, ec) && std::filesystem::is_directory(saves_dir, ec)) {
            for (const auto& we : std::filesystem::directory_iterator(saves_dir, ec)) {
                if (we.is_directory(ec)) worlds.insert(we.path().filename().string());
            }
        }
        if (std::filesystem::exists(game_dir / "server.properties", ec)) {
            std::string level_name = "world";
            std::ifstream sp_ifs(game_dir / "server.properties");
            std::string line;
            while (std::getline(sp_ifs, line)) {
                if (!line.empty() && line.back() == '\r') line.pop_back();
                if (line.rfind("level-name=", 0) == 0) {
                    std::string lv = Trim(line.substr(11));
                    if (!lv.empty() && lv.find("..") == std::string::npos) level_name = lv;
                    break;
                }
            }
            if (std::filesystem::exists(game_dir / level_name / "datapacks", ec)) {
                worlds.insert("server:" + level_name);
            }
        }
        for (const auto& w : worlds) {
            if (w.rfind("server:", 0) == 0) {
                if (!restore_category_dir(game_dir / w.substr(7) / "datapacks", "datapacks", w, false)) return false;
            } else {
                if (!restore_category_dir(saves_dir / w / "datapacks", "datapacks", w, false)) return false;
            }
        }

        // Update blaze-content.json for restored categories
        existing_manifest = mods::ModPlatform::LoadContentManifest(game_dir);
        existing_manifest.erase(
            std::remove_if(existing_manifest.begin(), existing_manifest.end(), [&](const mods::InstalledContentMeta& m) {
                return restored_categories.count(ToLower(m.category)) > 0;
            }),
            existing_manifest.end());
        for (auto& m : restored_all_meta) existing_manifest.push_back(std::move(m));

        out_result.mods_redownloaded = preflight_redownloaded;
    }

    // -------------------------------------------------------------------------
    // PHASE B: Dirty Working Tree Safety Backup + Checkout Transaction Journal
    // -------------------------------------------------------------------------
    if (create_safety_snapshot) {
        std::string head_id = GetHeadSnapshotId(game_dir);
        bool dirty = head_id.empty();
        if (!head_id.empty()) {
            SnapshotDiffResult head_diff;
            std::string derr;
            if (ComputeDiff(game_dir, head_id, "", current_runtime, ignore_patterns, head_diff, derr)) {
                dirty = !head_diff.runtime_diffs.empty() || !head_diff.mod_diffs.empty() || !head_diff.file_diffs.empty();
            } else {
                dirty = true;
            }
        }
        if (dirty) {
            // Defer retention to the next regular auto-snapshot. Pruning here
            // could delete the rollback target while switching to it.
            SnapshotMeta safety_meta;
            std::string safety_err;
            if (CreateSnapshot(game_dir, current_runtime,
                               "Safety backup before rollback to '" + target_meta.label + "'",
                               "auto_rollback", true, backup_jars, storage_mode, 0,
                               ignore_patterns, safety_meta, safety_err)) {
                out_result.safety_snapshot_id = safety_meta.id;
            } else {
                out_error = "Safety snapshot failed: " + safety_err;
                return false;
            }
        }
    }

    // Write transaction journal BEFORE mutating live files for crash/power-loss recovery
    {
        json jdoc = {
            {"target_snapshot_id", snapshot_id},
            {"target_label", target_meta.label},
            {"safety_snapshot_id", out_result.safety_snapshot_id},
            {"restore_mods", restore_mods},
            {"restore_configs", restore_configs},
            {"started_at", NowIsoLocal()}
        };
        if (!WriteTextAtomic(root / ".checkout-journal.json", jdoc.dump(2))) {
            out_error = "Cannot write the snapshot recovery journal.";
            return false;
        }
    }

    // PHASE C: Install staged files and metadata together.
    if (!batch.Apply(out_error)) return false;
    if (restore_mods && !mods::ModPlatform::SaveContentManifest(game_dir, existing_manifest)) {
        out_error = "Cannot save restored content metadata.";
        return false;
    }
    batch.Commit();

    // PHASE D: Non-Destructive Revert Commit OR Switch HEAD Pointer
    // -------------------------------------------------------------------------
    if (create_revert_commit) {
        const SnapshotRuntimeState post_rt = out_result.has_restored_runtime ? out_result.restored_runtime : current_runtime;
        SnapshotMeta rev_meta;
        std::string rev_err;
        if (CreateSnapshot(game_dir, post_rt,
                           "Restored from '" + target_meta.label + "'",
                           "manual", false, backup_jars, storage_mode, max_auto_snapshots,
                           ignore_patterns, rev_meta, rev_err)) {
            out_result.revert_commit_id = rev_meta.id;
        } else {
            out_error = "Files restored, but revert snapshot failed: " + rev_err;
            return false;
        }
    } else if (restore_mods && restore_configs) {
        auto idx = LoadIndexData(root);
        idx.head_id = snapshot_id;
        if (!SaveIndexData(root, idx)) {
            out_error = "Files restored, but snapshot index update failed.";
            return false;
        }
    }

    // -------------------------------------------------------------------------
    // PHASE E: Clear Checkout Transaction Journal on Clean Completion
    // -------------------------------------------------------------------------
    ClearCheckoutJournal(game_dir);

    return true;
}

} // namespace blaze::instances
