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
    std::error_code ec;
    std::filesystem::create_directories(p.parent_path(), ec);
    auto tmp = p;
    tmp += ".tmp";
    {
        std::ofstream ofs(tmp, std::ios::binary | std::ios::trunc);
        if (!ofs) return false;
        ofs.write(content.data(), static_cast<std::streamsize>(content.size()));
        if (!ofs.good()) return false;
    }
    std::filesystem::rename(tmp, p, ec);
    if (ec) {
        std::filesystem::remove(p, ec);
        ec.clear();
        std::filesystem::rename(tmp, p, ec);
    }
    return !ec;
}

struct SnapshotManifestData {
    std::vector<SnapshotModEntry> mods;
    std::vector<SnapshotFileEntry> files;
};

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
        {"mod_count", m.mod_count},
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
    m.mod_count = j.value("mod_count", 0);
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
    out.mods.clear();
    out.files.clear();
    std::string raw;
    if (!ReadFileBytes(root / snapshot_id / "manifest.json", raw)) return false;
    try {
        auto j = json::parse(raw);
        if (j.contains("mods") && j["mods"].is_array()) {
            for (const auto& jm : j["mods"]) {
                SnapshotModEntry e;
                e.file_name = jm.value("file_name", "");
                e.base_name = jm.value("base_name", StripDisabled(e.file_name));
                e.enabled = jm.value("enabled", true);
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
                if (!f.rel_path.empty()) out.files.push_back(std::move(f));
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
            {"file_name", e.file_name},
            {"base_name", e.base_name},
            {"enabled", e.enabled},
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
    json doc = {{"schema", 1}, {"mods", mods_arr}, {"files", files_arr}};
    return WriteTextAtomic(root / snapshot_id / "manifest.json", doc.dump(2));
}

bool ShouldSkipTrackedSubpath(const std::string& rel_low) {
    if (rel_low.find("/.blaze-bak") != std::string::npos ||
        rel_low.rfind(".blaze-bak") == rel_low.size() - 10) {
        return true;
    }
    if (rel_low.rfind("kubejs/cache/", 0) == 0 ||
        rel_low.rfind("kubejs/exported/", 0) == 0 ||
        rel_low.rfind("kubejs/local/", 0) == 0) {
        return true;
    }
    return false;
}

// Enumerates all tracked config/script/options/shader-settings files in game_dir
std::vector<std::filesystem::path> EnumerateTrackedConfigRelPaths(const std::filesystem::path& game_dir) {
    std::vector<std::filesystem::path> rels;
    std::error_code ec;
    constexpr uint64_t kMaxTrackedFileBytes = 8ULL * 1024ULL * 1024ULL; // 8 MB safety guard

    auto add_if_regular = [&](const std::filesystem::path& abs_path, const std::string& rel_str) {
        if (!std::filesystem::exists(abs_path, ec) || !std::filesystem::is_regular_file(abs_path, ec)) return;
        uint64_t sz = std::filesystem::file_size(abs_path, ec);
        if (ec || sz > kMaxTrackedFileBytes) return;
        if (ShouldSkipTrackedSubpath(ToLower(rel_str))) return;
        rels.emplace_back(rel_str);
    };

    // 1. options.txt
    add_if_regular(game_dir / "options.txt", "options.txt");

    // 2. Recursive directories: config/, defaultconfigs/, kubejs/
    static const char* kDirs[] = {"config", "defaultconfigs", "kubejs"};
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

    // 3. Shader settings files: shaderpacks/*.txt (not the huge shaderpack ZIPs themselves)
    auto sp_dir = game_dir / "shaderpacks";
    if (std::filesystem::exists(sp_dir, ec) && std::filesystem::is_directory(sp_dir, ec)) {
        for (const auto& entry : std::filesystem::directory_iterator(sp_dir, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            std::string fn = entry.path().filename().string();
            std::string fn_low = ToLower(fn);
            if (fn_low.size() > 4 && fn_low.substr(fn_low.size() - 4) == ".txt") {
                add_if_regular(entry.path(), "shaderpacks/" + fn);
            }
        }
    }

    std::sort(rels.begin(), rels.end(), [](const auto& a, const auto& b) {
        return a.generic_string() < b.generic_string();
    });
    return rels;
}

// Captures live mod & config manifest (optionally storing blobs & JARs if store_root is non-empty)
SnapshotManifestData CaptureLiveState(const std::filesystem::path& game_dir,
                                      const std::filesystem::path& store_root,
                                      bool backup_jars,
                                      int& out_jar_backups) {
    out_jar_backups = 0;
    SnapshotManifestData data;
    std::error_code ec;

    const auto indexed = debug::CrashAnalyzer::IndexInstanceMods(game_dir);
    const auto tracked = mods::ModPlatform::LoadContentManifest(game_dir);
    std::unordered_map<std::string, const mods::InstalledContentMeta*> tracked_by_base;
    for (const auto& tm : tracked) {
        if (ToLower(tm.category) == "mods") {
            tracked_by_base[ToLower(StripDisabled(tm.file_name))] = &tm;
        }
    }

    const auto mods_dir = game_dir / "mods";
    const auto jars_dir = store_root.empty() ? std::filesystem::path{} : (store_root / "jars");
    const auto blobs_dir = store_root.empty() ? std::filesystem::path{} : (store_root / "blobs");
    if (!store_root.empty()) {
        std::filesystem::create_directories(blobs_dir, ec);
        if (backup_jars) std::filesystem::create_directories(jars_dir, ec);
    }

    for (const auto& im : indexed) {
        SnapshotModEntry e;
        e.file_name = im.file_name;
        e.base_name = StripDisabled(im.file_name);
        e.enabled = im.enabled;
        e.mod_id = im.mod_id;
        e.display_name = im.display_name;
        e.version = im.version;

        const std::string base_low = ToLower(e.base_name);
        if (auto it = tracked_by_base.find(base_low); it != tracked_by_base.end()) {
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

        const auto jar_path = mods_dir / im.file_name;
        if (e.sha1.empty() || (!store_root.empty() && backup_jars)) {
            if (auto h = crypto::Sha1FileHex(jar_path)) {
                e.sha1 = *h;
            }
        }

        if (!store_root.empty() && backup_jars && !e.sha1.empty()) {
            auto dst_jar = jars_dir / (e.sha1 + ".jar");
            if (!std::filesystem::exists(dst_jar, ec)) {
                std::filesystem::copy_file(jar_path, dst_jar, std::filesystem::copy_options::overwrite_existing, ec);
            }
            if (std::filesystem::exists(dst_jar, ec)) {
                e.jar_backed_up = true;
                ++out_jar_backups;
            }
        }

        data.mods.push_back(std::move(e));
    }

    std::sort(data.mods.begin(), data.mods.end(), [](const auto& a, const auto& b) {
        return ToLower(a.display_name) < ToLower(b.display_name);
    });

    const auto rel_paths = EnumerateTrackedConfigRelPaths(game_dir);
    for (const auto& rel : rel_paths) {
        std::string rel_s = rel.generic_string();
        auto abs_p = game_dir / rel;
        std::string bytes;
        if (!ReadFileBytes(abs_p, bytes)) continue;
        std::string h = crypto::Sha1Hex(bytes);

        if (!store_root.empty()) {
            auto blob_p = blobs_dir / h;
            if (!std::filesystem::exists(blob_p, ec)) {
                WriteTextAtomic(blob_p, bytes);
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
    if (!m.platform.empty() && !m.project_id.empty()) {
        return "pid:" + ToLower(m.platform) + ":" + m.project_id;
    }
    if (!m.mod_id.empty()) {
        return "mid:" + ToLower(m.mod_id);
    }
    if (!m.slug.empty()) {
        return "slug:" + ToLower(m.slug);
    }
    return "file:" + ToLower(m.base_name);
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

// Emits paired side-by-side rows for a hunk of removed/added lines
void FlushChangeHunk(const std::vector<std::pair<int, std::string>>& removed,
                     const std::vector<std::pair<int, std::string>>& added,
                     std::vector<SideBySideDiffRow>& rows) {
    const size_t n = std::max(removed.size(), added.size());
    for (size_t i = 0; i < n; ++i) {
        SideBySideDiffRow r;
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
}

void ComputeLcsSideBySide(const std::vector<std::string>& a,
                          const std::vector<std::string>& b,
                          SideBySideFileDiff& out) {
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

    // Emit leading context (up to all lines; if file is huge, still keep reasonable cap)
    auto emit_same = [&](size_t a_idx, size_t b_idx) {
        SideBySideDiffRow r;
        r.left_line = static_cast<int>(a_idx + 1);
        r.left_text = a[a_idx];
        r.left_kind = "same";
        r.right_line = static_cast<int>(b_idx + 1);
        r.right_text = b[b_idx];
        r.right_kind = "same";
        out.rows.push_back(std::move(r));
    };

    for (size_t i = 0; i < prefix; ++i) emit_same(i, i);

    // 2. If middle window is small enough for exact DP LCS (<= 2200x2200), compute exact LCS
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
        FlushChangeHunk(rem, add, out.rows);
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
        while (i < n || j < m) {
            if (i < n && j < m && a[prefix + i] == b[prefix + j]) {
                if (!rem.empty() || !add.empty()) {
                    FlushChangeHunk(rem, add, out.rows);
                    rem.clear();
                    add.clear();
                }
                emit_same(prefix + i, prefix + j);
                ++i;
                ++j;
            } else if (i < n && (j == m || dp[(i + 1) * cols + j] >= dp[i * cols + (j + 1)])) {
                rem.emplace_back(static_cast<int>(prefix + i + 1), a[prefix + i]);
                ++out.lines_removed;
                ++i;
            } else {
                add.emplace_back(static_cast<int>(prefix + j + 1), b[prefix + j]);
                ++out.lines_added;
                ++j;
            }
        }
        if (!rem.empty() || !add.empty()) {
            FlushChangeHunk(rem, add, out.rows);
        }
    } else {
        // Large file fallback: compare changed middle window line-by-line (capped at 800 rows)
        out.truncated = true;
        const size_t cap = std::min<size_t>(std::max(n, m), 800);
        std::vector<std::pair<int, std::string>> rem, add;
        for (size_t k = 0; k < cap; ++k) {
            if (k < n && k < m && a[prefix + k] == b[prefix + k]) {
                if (!rem.empty() || !add.empty()) {
                    FlushChangeHunk(rem, add, out.rows);
                    rem.clear();
                    add.clear();
                }
                emit_same(prefix + k, prefix + k);
            } else {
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
            FlushChangeHunk(rem, add, out.rows);
        }
    }

    for (size_t s = 0; s < suffix; ++s) {
        emit_same(a.size() - suffix + s, b.size() - suffix + s);
    }
}

} // namespace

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
    uint64_t total = 0;
    for (auto it = std::filesystem::recursive_directory_iterator(
             root, std::filesystem::directory_options::skip_permission_denied, ec);
         !ec && it != std::filesystem::recursive_directory_iterator();
         it.increment(ec)) {
        if (it->is_regular_file(ec)) {
            uint64_t sz = it->file_size(ec);
            if (!ec) total += sz;
        }
    }
    return total;
}

bool SnapshotManager::CreateSnapshot(const std::filesystem::path& game_dir,
                                     const std::string& mc_version,
                                     const std::string& loader,
                                     const std::string& label,
                                     const std::string& trigger,
                                     bool is_auto,
                                     bool backup_jars,
                                     int max_auto_snapshots,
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

    int jar_backups = 0;
    SnapshotManifestData manifest = CaptureLiveState(game_dir, root, backup_jars, jar_backups);

    SnapshotMeta meta;
    meta.id = MakeSnapshotId();
    meta.parent_id = idx.head_id; // Strict Git commit parent: builds on top of active HEAD
    meta.label = Trim(label).empty() ? ("Snapshot " + NowIsoLocal()) : Trim(label);
    meta.trigger = trigger.empty() ? (is_auto ? "auto_update" : "manual") : trigger;
    meta.is_auto = is_auto;
    meta.is_head = true;
    meta.created_at = NowIsoLocal();
    meta.mc_version = mc_version;
    meta.loader = loader;
    meta.mod_count = static_cast<int>(manifest.mods.size());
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
    bool pruned = false;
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
                    std::filesystem::remove_all(root / m.id, ec);
                    pruned = true;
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
    if (pruned) {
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

    for (const auto& m : metas) {
        SnapshotManifestData data;
        if (!LoadManifest(root, m.id, data)) continue;
        for (const auto& f : data.files) {
            if (!f.sha1.empty()) live_blobs.insert(f.sha1);
        }
        for (const auto& mod : data.mods) {
            if (mod.jar_backed_up && !mod.sha1.empty()) live_jars.insert(mod.sha1 + ".jar");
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
}

bool SnapshotManager::ComputeDiff(const std::filesystem::path& game_dir,
                                  const std::string& base_snapshot_id,
                                  const std::string& target_snapshot_id,
                                  SnapshotDiffResult& out_diff,
                                  std::string& out_error) {
    out_diff = SnapshotDiffResult{};
    const auto root = SnapshotsRoot(game_dir);
    const auto metas = ListSnapshots(game_dir);

    auto find_label = [&](const std::string& sid) -> std::string {
        for (const auto& m : metas) {
            if (m.id == sid) return m.label;
        }
        return sid;
    };

    SnapshotManifestData base_data;
    if (base_snapshot_id == "__EMPTY__") {
        out_diff.base_label = "Initial State";
    } else {
        if (!LoadManifest(root, base_snapshot_id, base_data)) {
            out_error = "Could not load base snapshot manifest.";
            return false;
        }
        out_diff.base_label = find_label(base_snapshot_id);
    }

    SnapshotManifestData target_data;
    if (target_snapshot_id.empty()) {
        int dummy = 0;
        target_data = CaptureLiveState(game_dir, {}, false, dummy);
        out_diff.target_label = "Working Tree (Uncommitted)";
    } else {
        if (!LoadManifest(root, target_snapshot_id, target_data)) {
            out_error = "Could not load target snapshot manifest.";
            return false;
        }
        out_diff.target_label = find_label(target_snapshot_id);
    }

    out_diff.base_snapshot_id = base_snapshot_id;
    out_diff.target_snapshot_id = target_snapshot_id;

    // 1. Diff Mods
    std::map<std::string, const SnapshotModEntry*> base_mods, target_mods;
    for (const auto& m : base_data.mods) base_mods[ModIdentityKey(m)] = &m;
    for (const auto& m : target_data.mods) target_mods[ModIdentityKey(m)] = &m;

    for (const auto& [k, bm] : base_mods) {
        auto it = target_mods.find(k);
        if (it == target_mods.end()) {
            ModDiffItem d;
            d.status = "removed";
            d.mod_id = bm->mod_id;
            d.display_name = bm->display_name.empty() ? bm->base_name : bm->display_name;
            d.old_version = bm->version.empty() ? bm->base_name : bm->version;
            d.old_file = bm->file_name;
            d.old_enabled = bm->enabled;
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
                d.status = "updated";
                d.mod_id = tm->mod_id.empty() ? bm->mod_id : tm->mod_id;
                d.display_name = !tm->display_name.empty() ? tm->display_name : bm->display_name;
                d.old_version = bm->version.empty() ? bm->base_name : bm->version;
                d.new_version = tm->version.empty() ? tm->base_name : tm->version;
                d.old_file = bm->file_name;
                d.new_file = tm->file_name;
                d.old_enabled = bm->enabled;
                d.new_enabled = tm->enabled;
                out_diff.mod_diffs.push_back(std::move(d));
                ++out_diff.mods_updated;
            } else if (tog_changed) {
                ModDiffItem d;
                d.status = "toggled";
                d.mod_id = tm->mod_id.empty() ? bm->mod_id : tm->mod_id;
                d.display_name = !tm->display_name.empty() ? tm->display_name : bm->display_name;
                d.old_version = bm->version.empty() ? bm->base_name : bm->version;
                d.new_version = tm->version.empty() ? tm->base_name : tm->version;
                d.old_file = bm->file_name;
                d.new_file = tm->file_name;
                d.old_enabled = bm->enabled;
                d.new_enabled = tm->enabled;
                out_diff.mod_diffs.push_back(std::move(d));
                ++out_diff.mods_toggled;
            }
        }
    }
    for (const auto& [k, tm] : target_mods) {
        if (base_mods.find(k) == base_mods.end()) {
            ModDiffItem d;
            d.status = "added";
            d.mod_id = tm->mod_id;
            d.display_name = tm->display_name.empty() ? tm->base_name : tm->display_name;
            d.new_version = tm->version.empty() ? tm->base_name : tm->version;
            d.new_file = tm->file_name;
            d.new_enabled = tm->enabled;
            out_diff.mod_diffs.push_back(std::move(d));
            ++out_diff.mods_added;
        }
    }

    auto mod_order = [](const std::string& st) {
        if (st == "updated") return 0;
        if (st == "removed") return 1;
        if (st == "added") return 2;
        return 3;
    };
    std::sort(out_diff.mod_diffs.begin(), out_diff.mod_diffs.end(), [&](const auto& a, const auto& b) {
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
            return ComputeDiff(game_dir, base_id, snapshot_id, out_diff, out_error);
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
    ComputeLcsSideBySide(old_lines, new_lines, out_diff);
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

bool SnapshotManager::RollbackSnapshot(const std::filesystem::path& game_dir,
                                       const std::string& mc_version,
                                       const std::string& loader,
                                       const std::string& snapshot_id,
                                       bool restore_mods,
                                       bool restore_configs,
                                       bool create_safety_snapshot,
                                       bool backup_jars,
                                       int max_auto_snapshots,
                                       SnapshotRollbackResult& out_result,
                                       std::string& out_error) {
    out_result = SnapshotRollbackResult{};
    const auto root = SnapshotsRoot(game_dir);

    auto metas = ListSnapshots(game_dir);
    std::string target_label = snapshot_id;
    bool found = false;
    for (const auto& m : metas) {
        if (m.id == snapshot_id) {
            target_label = m.label;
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

    // 1. Take automatic safety snapshot ONLY if working tree has uncommitted changes relative to HEAD
    if (create_safety_snapshot) {
        std::string head_id = GetHeadSnapshotId(game_dir);
        bool dirty = head_id.empty();
        if (!head_id.empty()) {
            SnapshotDiffResult head_diff;
            std::string derr;
            if (ComputeDiff(game_dir, head_id, "", head_diff, derr)) {
                dirty = !head_diff.mod_diffs.empty() || !head_diff.file_diffs.empty();
            } else {
                dirty = true;
            }
        }
        if (dirty) {
            SnapshotMeta safety_meta;
            std::string safety_err;
            if (CreateSnapshot(game_dir, mc_version, loader,
                               "Safety backup before rollback to '" + target_label + "'",
                               "auto_rollback", true, backup_jars, max_auto_snapshots,
                               safety_meta, safety_err)) {
                out_result.safety_snapshot_id = safety_meta.id;
            }
        }
    }

    std::error_code ec;

    // 2. Restore configs / scripts / options.txt / shader settings
    if (restore_configs) {
        std::unordered_set<std::string> snap_rels;
        for (const auto& f : snap.files) {
            snap_rels.insert(f.rel_path);
            std::string bytes;
            if (!ReadFileBytes(root / "blobs" / f.sha1, bytes)) continue;
            if (WriteTextAtomic(game_dir / f.rel_path, bytes)) {
                ++out_result.files_restored;
            }
        }

        // Remove tracked config/script files that were added after this snapshot
        auto current_rels = EnumerateTrackedConfigRelPaths(game_dir);
        for (const auto& rel : current_rels) {
            std::string rel_s = rel.generic_string();
            if (!snap_rels.count(rel_s)) {
                std::filesystem::remove(game_dir / rel, ec);
                if (!ec) ++out_result.files_removed;
            }
        }
    }

    // 3. Restore mods/ and blaze-content.json
    if (restore_mods) {
        const auto mods_dir = game_dir / "mods";
        std::filesystem::create_directories(mods_dir, ec);

        // Index current mod JARs by SHA-1 so we can reuse unchanged/renamed files even without JAR backup
        std::unordered_map<std::string, std::filesystem::path> cur_jars_by_sha;
        std::vector<std::filesystem::path> cur_jar_files;
        for (const auto& entry : std::filesystem::directory_iterator(mods_dir, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            std::string fn_low = ToLower(entry.path().filename().string());
            bool is_mod = (fn_low.size() > 4 && fn_low.substr(fn_low.size() - 4) == ".jar") ||
                          (fn_low.size() > 13 && fn_low.substr(fn_low.size() - 13) == ".jar.disabled");
            if (!is_mod) continue;
            cur_jar_files.push_back(entry.path());
            if (auto h = crypto::Sha1FileHex(entry.path())) {
                cur_jars_by_sha[*h] = entry.path();
            }
        }

        // Stage restored mods in a temporary staging folder inside snapshots/ so renames never collide
        const auto stage_dir = root / ("_stage_" + snapshot_id);
        std::filesystem::remove_all(stage_dir, ec);
        std::filesystem::create_directories(stage_dir, ec);

        std::vector<mods::InstalledContentMeta> restored_mod_meta;
        std::unordered_set<std::string> desired_filenames_low;

        for (const auto& sm : snap.mods) {
            std::filesystem::path src_jar;
            auto cached_jar = root / "jars" / (sm.sha1 + ".jar");
            if (!sm.sha1.empty() && std::filesystem::exists(cached_jar, ec)) {
                src_jar = cached_jar;
            } else if (!sm.sha1.empty() && cur_jars_by_sha.count(sm.sha1)) {
                src_jar = cur_jars_by_sha[sm.sha1];
            } else if (std::filesystem::exists(mods_dir / sm.file_name, ec)) {
                src_jar = mods_dir / sm.file_name;
            } else if (std::filesystem::exists(mods_dir / sm.base_name, ec)) {
                src_jar = mods_dir / sm.base_name;
            } else if (std::filesystem::exists(mods_dir / (sm.base_name + ".disabled"), ec)) {
                src_jar = mods_dir / (sm.base_name + ".disabled");
            }

            if (src_jar.empty()) {
                ++out_result.mods_missing_jar;
                continue;
            }

            ec.clear();
            std::filesystem::copy_file(src_jar, stage_dir / sm.file_name,
                                       std::filesystem::copy_options::overwrite_existing, ec);
            if (!ec) {
                desired_filenames_low.insert(ToLower(sm.file_name));
                ++out_result.mods_restored;

                if (!sm.project_id.empty() || sm.pinned || !sm.sha1.empty()) {
                    mods::InstalledContentMeta m;
                    m.category = "mods";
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
                    m.installed_loader = ToLower(loader);
                    m.pinned = sm.pinned;
                    restored_mod_meta.push_back(std::move(m));
                }
            }
        }

        // Remove all current mod JARs and move staged JARs into mods/
        for (const auto& p : cur_jar_files) {
            std::filesystem::remove(p, ec);
            if (!desired_filenames_low.count(ToLower(p.filename().string()))) {
                ++out_result.mods_removed;
            }
        }
        for (const auto& entry : std::filesystem::directory_iterator(stage_dir, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            auto dst_p = mods_dir / entry.path().filename();
            ec.clear();
            std::filesystem::rename(entry.path(), dst_p, ec);
            if (ec) {
                ec.clear();
                std::filesystem::copy_file(entry.path(), dst_p,
                                           std::filesystem::copy_options::overwrite_existing, ec);
            }
        }
        std::filesystem::remove_all(stage_dir, ec);

        // Update blaze-content.json keeping non-mod categories intact
        auto existing_manifest = mods::ModPlatform::LoadContentManifest(game_dir);
        existing_manifest.erase(
            std::remove_if(existing_manifest.begin(), existing_manifest.end(), [](const mods::InstalledContentMeta& m) {
                return ToLower(m.category) == "mods";
            }),
            existing_manifest.end());
        for (auto& m : restored_mod_meta) existing_manifest.push_back(std::move(m));
        mods::ModPlatform::SaveContentManifest(game_dir, existing_manifest);
    }

    // Move HEAD pointer to the restored snapshot when doing a full rollback (strict Git checkout model)
    if (restore_mods && restore_configs) {
        auto idx = LoadIndexData(root);
        idx.head_id = snapshot_id;
        SaveIndexData(root, idx);
    }

    return true;
}

} // namespace blaze::instances
