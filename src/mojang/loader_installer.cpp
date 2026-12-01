#include "mojang/loader_installer.h"
#include "core/crypto.h"
#include "core/http_client.h"
#include "core/paths.h"
#include "core/process.h"

#include <miniz.h>
#include <nlohmann/json.hpp>

#include <algorithm>
#include <cctype>
#include <fstream>
#include <map>
#include <set>
#include <sstream>
#include <unordered_map>

namespace blaze::mojang {

namespace {

using json = nlohmann::json;

std::string Lower(std::string s) {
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

std::string CurrentOsName() {
#ifdef _WIN32
    return "windows";
#elif defined(__APPLE__)
    return "osx";
#else
    return "linux";
#endif
}

std::string CurrentArchName() {
#if defined(__x86_64__) || defined(_M_X64)
    return "x64";
#elif defined(__aarch64__) || defined(_M_ARM64)
    return "arm64";
#else
    return "x86";
#endif
}

bool RulesAllow(const json& rules) {
    if (!rules.is_array() || rules.empty()) return true;
    bool allowed = false;
    const std::string os = CurrentOsName();
    const std::string arch = CurrentArchName();

    for (const auto& rule : rules) {
        if (!rule.is_object()) continue;
        bool matches = true;
        if (rule.contains("os") && rule["os"].is_object()) {
            const auto& r_os = rule["os"];
            if (r_os.contains("name") && r_os["name"].is_string() && r_os["name"].get<std::string>() != os) {
                matches = false;
            }
            if (r_os.contains("arch") && r_os["arch"].is_string()) {
                std::string req_arch = r_os["arch"].get<std::string>();
                if (req_arch == "x86" && arch != "x86") matches = false;
                if ((req_arch == "x86_64" || req_arch == "x64") && arch != "x64") matches = false;
                if (req_arch == "arm64" && arch != "arm64") matches = false;
            }
        }
        if (rule.contains("features") && rule["features"].is_object()) {
            matches = false;
        }
        if (matches) {
            allowed = (rule.value("action", "allow") == "allow");
        }
    }
    return allowed;
}

// Parses Maven coordinates: group:artifact:version[:classifier][@ext]
std::string MavenToPath(const std::string& raw_coords) {
    std::string coords = Trim(raw_coords);
    if (coords.empty()) return {};

    std::string ext = "jar";
    size_t at_pos = coords.find('@');
    if (at_pos != std::string::npos) {
        ext = coords.substr(at_pos + 1);
        coords = coords.substr(0, at_pos);
        if (ext.empty()) ext = "jar";
    }

    std::vector<std::string> parts;
    std::stringstream ss(coords);
    std::string seg;
    while (std::getline(ss, seg, ':')) parts.push_back(seg);
    if (parts.size() < 3) return {};

    std::string group = parts[0];
    for (char& c : group) {
        if (c == '.') c = '/';
    }
    std::string artifact = parts[1];
    std::string version = parts[2];
    std::string file = artifact + "-" + version;
    if (parts.size() >= 4 && !parts[3].empty()) {
        file += "-" + parts[3];
    }
    file += "." + ext;
    return group + "/" + artifact + "/" + version + "/" + file;
}

// Builds a dedup key "<group>/<artifact>|<classifier>" from a relative libraries/ path
// so Forge/NeoForge library overrides cleanly supersede duplicate versions from vanilla (preventing JPMS module clashes).
std::string LibraryDedupKey(const std::filesystem::path& abs_path) {
    std::error_code ec;
    auto rel_p = std::filesystem::relative(abs_path, paths::LibrariesDir(), ec);
    std::string rel = ec ? abs_path.generic_string() : rel_p.generic_string();
    std::replace(rel.begin(), rel.end(), '\\', '/');

    std::vector<std::string> segs;
    std::stringstream ss(rel);
    std::string s;
    while (std::getline(ss, s, '/')) {
        if (!s.empty()) segs.push_back(s);
    }
    if (segs.size() < 4) return Lower(rel);

    const std::string& fname = segs[segs.size() - 1];
    const std::string& ver = segs[segs.size() - 2];
    const std::string& art = segs[segs.size() - 3];

    std::string ga;
    for (size_t i = 0; i + 2 < segs.size(); ++i) {
        if (i > 0) ga.push_back('/');
        ga += segs[i];
    }

    size_t dot = fname.rfind('.');
    std::string stem = (dot != std::string::npos) ? fname.substr(0, dot) : fname;
    std::string prefix = art + "-" + ver;
    if (stem.rfind(prefix, 0) == 0) {
        std::string classifier = stem.substr(prefix.size());
        return Lower(ga + "|" + classifier);
    }
    return Lower(rel);
}

std::string MetaBaseUrl(const std::string& loader_lower) {
    if (loader_lower == "quilt") return "https://meta.quiltmc.org/v3";
    return "https://meta.fabricmc.net/v2";
}

std::string DefaultMavenBase(const std::string& loader_lower) {
    if (loader_lower == "quilt") return "https://maven.quiltmc.org/repository/release/";
    if (loader_lower == "neoforge") return "https://maven.neoforged.net/releases/";
    if (loader_lower == "forge") return "https://maven.minecraftforge.net/";
    return "https://maven.fabricmc.net/";
}

void AppendProfileArgs(const json& arr, std::vector<std::string>& out) {
    if (!arr.is_array()) return;
    for (const auto& item : arr) {
        if (item.is_string()) {
            out.push_back(item.get<std::string>());
        } else if (item.is_object()) {
            if (item.contains("rules") && !RulesAllow(item["rules"])) continue;
            if (!item.contains("value")) continue;
            const auto& val = item["value"];
            if (val.is_string()) {
                out.push_back(val.get<std::string>());
            } else if (val.is_array()) {
                for (const auto& s : val) {
                    if (s.is_string()) out.push_back(s.get<std::string>());
                }
            }
        }
    }
}

struct ParsedSemVer {
    std::vector<int> nums;
    bool is_prerelease = false;
    std::string raw;
};

ParsedSemVer ParseVersionKey(const std::string& v) {
    ParsedSemVer p;
    p.raw = v;
    std::string core = v;
    size_t dash = core.find('-');
    if (dash != std::string::npos) {
        std::string tail = Lower(core.substr(dash + 1));
        if (tail.find("beta") != std::string::npos || tail.find("alpha") != std::string::npos ||
            tail.find("rc") != std::string::npos || tail.find("snapshot") != std::string::npos) {
            p.is_prerelease = true;
        }
        core = core.substr(0, dash);
    }
    std::stringstream ss(core);
    std::string tok;
    while (std::getline(ss, tok, '.')) {
        try {
            p.nums.push_back(std::stoi(tok));
        } catch (...) {
            p.nums.push_back(0);
        }
    }
    return p;
}

bool VersionNewerFirst(const std::string& a, const std::string& b) {
    const auto pa = ParseVersionKey(a);
    const auto pb = ParseVersionKey(b);
    const size_t n = std::max(pa.nums.size(), pb.nums.size());
    for (size_t i = 0; i < n; ++i) {
        int va = (i < pa.nums.size()) ? pa.nums[i] : 0;
        int vb = (i < pb.nums.size()) ? pb.nums[i] : 0;
        if (va != vb) return va > vb;
    }
    if (pa.is_prerelease != pb.is_prerelease) return !pa.is_prerelease;
    return a > b;
}

std::string NeoForgePrefixForMc(const std::string& mc_version) {
    if (mc_version == "1.20.1") return "1.20.1-";
    if (mc_version.rfind("1.", 0) == 0) {
        std::string rest = mc_version.substr(2);
        size_t dot = rest.find('.');
        if (dot == std::string::npos) {
            return rest + ".0.";
        }
        std::string minor = rest.substr(0, dot);
        std::string patch = rest.substr(dot + 1);
        // Strip any trailing pre-release suffix on patch
        size_t dash = patch.find('-');
        if (dash != std::string::npos) patch = patch.substr(0, dash);
        return minor + "." + patch + ".";
    }
    // Year-based MC versioning (26.1, 26.1.1, etc.)
    return mc_version + ".";
}

std::string NormalizeForgeFullVersion(const std::string& mc_version, const std::string& loader_ver) {
    std::string prefix = mc_version + "-";
    if (loader_ver.rfind(prefix, 0) == 0) return loader_ver;
    return prefix + loader_ver;
}

std::string NormalizeNeoForgeCoordVersion(const std::string& mc_version, const std::string& loader_ver) {
    if (mc_version == "1.20.1") {
        std::string prefix = "1.20.1-";
        if (loader_ver.rfind(prefix, 0) == 0) return loader_ver;
        return prefix + loader_ver;
    }
    return loader_ver;
}

std::string ForgeNeoInstallerUrl(const std::string& loader_lower,
                                 const std::string& mc_version,
                                 const std::string& loader_ver) {
    if (loader_lower == "neoforge") {
        std::string coord_ver = NormalizeNeoForgeCoordVersion(mc_version, loader_ver);
        if (mc_version == "1.20.1") {
            return "https://maven.neoforged.net/releases/net/neoforged/forge/" + coord_ver +
                   "/forge-" + coord_ver + "-installer.jar";
        }
        return "https://maven.neoforged.net/releases/net/neoforged/neoforge/" + coord_ver +
               "/neoforge-" + coord_ver + "-installer.jar";
    }
    std::string full_ver = NormalizeForgeFullVersion(mc_version, loader_ver);
    return "https://maven.minecraftforge.net/net/minecraftforge/forge/" + full_ver +
           "/forge-" + full_ver + "-installer.jar";
}

std::string LoaderProfileId(const std::string& loader_lower,
                            const std::string& mc_version,
                            const std::string& loader_ver) {
    std::string clean_ver = loader_ver;
    std::string mc_pref = mc_version + "-";
    if (clean_ver.rfind(mc_pref, 0) == 0) {
        clean_ver = clean_ver.substr(mc_pref.size());
    }
    return mc_version + "-" + loader_lower + "-" + clean_ver;
}

bool ReadZipEntry(mz_zip_archive& zip, const std::string& name, std::string& out_data) {
    std::string entry = name;
    while (!entry.empty() && entry.front() == '/') entry.erase(entry.begin());
    int idx = mz_zip_reader_locate_file(&zip, entry.c_str(), nullptr, 0);
    if (idx < 0) return false;
    size_t sz = 0;
    void* ptr = mz_zip_reader_extract_to_heap(&zip, static_cast<mz_uint>(idx), &sz, 0);
    if (!ptr) return false;
    out_data.assign(static_cast<const char*>(ptr), sz);
    mz_free(ptr);
    return true;
}

void ExtractInstallerMavenDir(mz_zip_archive& zip) {
    std::error_code ec;
    const auto libs_root = paths::LibrariesDir();
    std::filesystem::create_directories(libs_root, ec);

    mz_uint count = mz_zip_reader_get_num_files(&zip);
    for (mz_uint i = 0; i < count; ++i) {
        mz_zip_archive_file_stat st{};
        if (!mz_zip_reader_file_stat(&zip, i, &st)) continue;
        std::string fn(st.m_filename);
        std::replace(fn.begin(), fn.end(), '\\', '/');
        if (fn.rfind("maven/", 0) != 0) continue;
        if (mz_zip_reader_is_file_a_directory(&zip, i)) continue;

        std::string rel = fn.substr(6);
        if (rel.empty() || rel.find("..") != std::string::npos) continue;
        auto dst = libs_root / rel;
        if (std::filesystem::exists(dst, ec) && std::filesystem::file_size(dst, ec) > 0) continue;

        std::filesystem::create_directories(dst.parent_path(), ec);
        mz_zip_reader_extract_to_file(&zip, i, dst.string().c_str(), 0);
    }
}

bool ParseLibraryEntry(const json& lib,
                       const std::string& default_maven,
                       DownloadItem& out_item) {
    if (lib.contains("rules") && !RulesAllow(lib["rules"])) return false;

    std::string name = lib.value("name", "");
    std::string rel;
    std::string url;
    std::string sha1;
    uint64_t size = 0;

    bool has_artifact_obj = false;
    if (lib.contains("downloads") && lib["downloads"].is_object() &&
        lib["downloads"].contains("artifact") && lib["downloads"]["artifact"].is_object()) {
        has_artifact_obj = true;
        const auto& art = lib["downloads"]["artifact"];
        rel = art.value("path", "");
        url = art.value("url", "");
        sha1 = art.value("sha1", "");
        size = art.value("size", static_cast<uint64_t>(0));
    }

    if (rel.empty() && !name.empty()) {
        rel = MavenToPath(name);
    }
    if (rel.empty()) return false;

    // Only synthesize a Maven URL if there was no explicit empty artifact URL
    // (Forge/NeoForge marks processor-generated or installer-bundled jars with artifact.url == "").
    if (url.empty() && !has_artifact_obj) {
        std::string base = lib.value("url", "");
        if (base.empty()) base = default_maven;
        if (!base.empty() && base.back() != '/') base.push_back('/');
        url = base + rel;
        if (sha1.empty()) sha1 = lib.value("sha1", "");
        if (size == 0) size = lib.value("size", static_cast<uint64_t>(0));
    }

    out_item.url = std::move(url);
    out_item.sha1 = std::move(sha1);
    out_item.size = size;
    out_item.path = paths::LibrariesDir() / rel;
    return true;
}

void MergeLibrariesWithPrecedence(std::vector<DownloadItem>& loader_libs,
                                  std::vector<DownloadItem>& in_out_vanilla_libs) {
    if (loader_libs.empty()) return;

    std::set<std::string> loader_keys;
    std::vector<DownloadItem> merged;
    merged.reserve(loader_libs.size() + in_out_vanilla_libs.size());

    for (auto& lib : loader_libs) {
        std::string key = LibraryDedupKey(lib.path);
        if (loader_keys.insert(key).second) {
            merged.push_back(std::move(lib));
        }
    }
    for (auto& vlib : in_out_vanilla_libs) {
        std::string key = LibraryDedupKey(vlib.path);
        if (loader_keys.count(key) == 0) {
            merged.push_back(std::move(vlib));
        }
    }
    in_out_vanilla_libs = std::move(merged);
}

std::string ReadJarMainClass(const std::filesystem::path& jar_path) {
    mz_zip_archive z{};
    if (!mz_zip_reader_init_file(&z, jar_path.string().c_str(), 0)) return {};
    std::string mf;
    bool ok = ReadZipEntry(z, "META-INF/MANIFEST.MF", mf);
    mz_zip_reader_end(&z);
    if (!ok) return {};

    // Unfold RFC822-style manifest continuation lines ("\r\n " or "\n ")
    std::string unfolded;
    unfolded.reserve(mf.size());
    for (size_t i = 0; i < mf.size(); ++i) {
        if (mf[i] == '\r') continue;
        if (mf[i] == '\n' && i + 1 < mf.size() && mf[i + 1] == ' ') {
            ++i;
            continue;
        }
        unfolded.push_back(mf[i]);
    }

    std::istringstream iss(unfolded);
    std::string line;
    while (std::getline(iss, line)) {
        if (line.rfind("Main-Class:", 0) == 0) {
            return Trim(line.substr(11));
        }
    }
    return {};
}

std::string StripSingleQuotes(std::string s) {
    if (s.size() >= 2 && s.front() == '\'' && s.back() == '\'') {
        return s.substr(1, s.size() - 2);
    }
    return s;
}

std::string ResolveProcessorToken(const std::string& raw,
                                  const std::map<std::string, std::string>& data_vars) {
    std::string s = raw;
    // Substitute {VAR} tokens
    size_t pos = 0;
    while ((pos = s.find('{', pos)) != std::string::npos) {
        size_t end = s.find('}', pos + 1);
        if (end == std::string::npos) break;
        std::string key = s.substr(pos + 1, end - pos - 1);
        auto it = data_vars.find(key);
        if (it != data_vars.end()) {
            s.replace(pos, end - pos + 1, it->second);
            pos += it->second.size();
        } else {
            pos = end + 1;
        }
    }

    // Resolve [group:artifact:version(:classifier)(@ext)] -> local libraries/ path
    if (s.size() >= 2 && s.front() == '[' && s.back() == ']') {
        std::string rel = MavenToPath(s.substr(1, s.size() - 2));
        if (!rel.empty()) {
            return (paths::LibrariesDir() / rel).string();
        }
    }
    return StripSingleQuotes(s);
}

bool DownloadLibraryWithMirrors(const DownloadItem& item,
                                const std::string& loader_lower,
                                const std::atomic<bool>& cancel_flag,
                                std::string& out_error) {
    std::error_code ec;
    if (std::filesystem::exists(item.path, ec) && std::filesystem::file_size(item.path, ec) > 0) {
        if (item.sha1.empty()) return true;
        auto h = crypto::Sha1FileHex(item.path);
        if (h && Lower(*h) == Lower(item.sha1)) return true;
    }

    std::vector<std::string> candidate_urls;
    if (!item.url.empty()) candidate_urls.push_back(item.url);

    auto rel_p = std::filesystem::relative(item.path, paths::LibrariesDir(), ec);
    if (!ec) {
        std::string rel = rel_p.generic_string();
        if (loader_lower == "neoforge") {
            candidate_urls.push_back("https://maven.neoforged.net/releases/" + rel);
        }
        candidate_urls.push_back("https://maven.minecraftforge.net/" + rel);
        candidate_urls.push_back("https://libraries.minecraft.net/" + rel);
        candidate_urls.push_back("https://repo1.maven.org/maven2/" + rel);
    }

    std::string last_err;
    for (const auto& url : candidate_urls) {
        if (cancel_flag.load()) {
            out_error = "Download cancelled.";
            return false;
        }
        if (http::Client::DownloadFile(url, item.path, last_err, nullptr, &cancel_flag)) {
            if (item.sha1.empty()) return true;
            auto h = crypto::Sha1FileHex(item.path);
            if (h && Lower(*h) == Lower(item.sha1)) return true;
            last_err = "SHA-1 mismatch for " + item.path.filename().string();
        }
    }
    out_error = last_err.empty() ? ("Could not download library " + item.path.filename().string()) : last_err;
    return false;
}

} // namespace

bool LoaderInstaller::FetchLoaderVersions(const std::string& loader,
                                          const std::string& mc_version,
                                          std::vector<std::string>& out_versions,
                                          std::string& out_error) {
    out_versions.clear();
    std::string l = Lower(loader);
    if (l.empty() || l == "vanilla") {
        return true;
    }

    if (l == "forge") {
        auto resp = http::Client::Get("https://maven.minecraftforge.net/net/minecraftforge/forge/maven-metadata.xml");
        if (!resp.Ok()) {
            out_error = resp.error.empty()
                            ? ("Could not fetch Forge versions (HTTP " + std::to_string(resp.status_code) + ")")
                            : resp.error;
            return false;
        }

        const std::string prefix = mc_version + "-";
        const std::string open_tag = "<version>";
        const std::string close_tag = "</version>";
        size_t pos = 0;
        while ((pos = resp.body.find(open_tag, pos)) != std::string::npos) {
            pos += open_tag.size();
            size_t end = resp.body.find(close_tag, pos);
            if (end == std::string::npos) break;
            std::string full = Trim(resp.body.substr(pos, end - pos));
            pos = end + close_tag.size();
            if (full.rfind(prefix, 0) == 0) {
                std::string short_ver = full.substr(prefix.size());
                if (!short_ver.empty()) out_versions.push_back(std::move(short_ver));
            }
        }

        if (out_versions.empty()) {
            out_error = "Forge does not list any builds for Minecraft " + mc_version + ".";
            return false;
        }
        std::sort(out_versions.begin(), out_versions.end(), VersionNewerFirst);
        out_versions.erase(std::unique(out_versions.begin(), out_versions.end()), out_versions.end());
        return true;
    }

    if (l == "neoforge") {
        const bool is_legacy_1201 = (mc_version == "1.20.1");
        const std::string url = is_legacy_1201
                                    ? "https://maven.neoforged.net/api/maven/versions/releases/net/neoforged/forge"
                                    : "https://maven.neoforged.net/api/maven/versions/releases/net/neoforged/neoforge";
        auto resp = http::Client::Get(url);
        if (!resp.Ok()) {
            out_error = resp.error.empty()
                            ? ("Could not fetch NeoForge versions (HTTP " + std::to_string(resp.status_code) + ")")
                            : resp.error;
            return false;
        }

        const std::string prefix = NeoForgePrefixForMc(mc_version);
        try {
            auto j = json::parse(resp.body);
            if (j.contains("versions") && j["versions"].is_array()) {
                for (const auto& entry : j["versions"]) {
                    if (!entry.is_string()) continue;
                    std::string v = entry.get<std::string>();
                    if (v.rfind(prefix, 0) == 0) {
                        if (is_legacy_1201) {
                            v = v.substr(prefix.size());
                        }
                        if (!v.empty()) out_versions.push_back(std::move(v));
                    }
                }
            }
        } catch (const std::exception& e) {
            out_error = std::string("Invalid NeoForge version metadata JSON: ") + e.what();
            return false;
        }

        if (out_versions.empty()) {
            out_error = "NeoForge does not list any builds for Minecraft " + mc_version + ".";
            return false;
        }
        std::sort(out_versions.begin(), out_versions.end(), VersionNewerFirst);
        out_versions.erase(std::unique(out_versions.begin(), out_versions.end()), out_versions.end());
        return true;
    }

    if (l != "fabric" && l != "quilt") {
        out_error = "Unsupported mod loader: " + loader;
        return false;
    }

    std::string url = MetaBaseUrl(l) + "/versions/loader/" + http::Client::UrlEncode(mc_version);
    auto resp = http::Client::Get(url);
    if (!resp.Ok()) {
        out_error = resp.error.empty()
                        ? ("Could not fetch " + loader + " versions for Minecraft " + mc_version +
                           " (HTTP " + std::to_string(resp.status_code) + ")")
                        : resp.error;
        return false;
    }

    try {
        auto arr = json::parse(resp.body);
        if (!arr.is_array()) {
            out_error = "Unexpected loader metadata response.";
            return false;
        }
        for (const auto& entry : arr) {
            if (entry.contains("loader") && entry["loader"].is_object()) {
                std::string ver = entry["loader"].value("version", "");
                if (!ver.empty()) out_versions.push_back(ver);
            }
        }
        if (out_versions.empty()) {
            out_error = loader + " does not list any loader builds for Minecraft " + mc_version + " yet.";
            return false;
        }
        return true;
    } catch (const std::exception& e) {
        out_error = std::string("Invalid loader metadata JSON: ") + e.what();
        return false;
    }
}

bool LoaderInstaller::ApplyLoaderProfile(const std::string& loader,
                                         const std::string& mc_version,
                                         const std::string& requested_loader_version,
                                         VersionDetails& in_out_details,
                                         std::string& out_resolved_loader_version,
                                         std::string& out_error) {
    std::string l = Lower(loader);
    if (l.empty() || l == "vanilla") {
        out_resolved_loader_version.clear();
        return true;
    }

    if (l != "fabric" && l != "quilt" && l != "forge" && l != "neoforge") {
        out_error = "Automatic loader installation supports Vanilla, Fabric, Quilt, Forge, and NeoForge.";
        return false;
    }

    std::string loader_ver = Trim(requested_loader_version);
    if (loader_ver.empty() || Lower(loader_ver) == "latest") {
        std::vector<std::string> available;
        if (!FetchLoaderVersions(loader, mc_version, available, out_error) || available.empty()) {
            return false;
        }
        loader_ver = available.front();
    }
    // Normalize if user/modpack saved "1.20.1-47.4.0" for Forge/1.20.1-NeoForge
    if ((l == "forge" || (l == "neoforge" && mc_version == "1.20.1")) &&
        loader_ver.rfind(mc_version + "-", 0) == 0) {
        loader_ver = loader_ver.substr(mc_version.size() + 1);
    }
    out_resolved_loader_version = loader_ver;

    const std::string profile_id = LoaderProfileId(l, mc_version, loader_ver);
    const auto profile_dir = paths::VersionsDir() / profile_id;
    std::error_code ec;
    std::filesystem::create_directories(profile_dir, ec);

    // =========================================================================
    // FORGE & NEOFORGE PROFILE RESOLUTION (from official installer.jar)
    // =========================================================================
    if (l == "forge" || l == "neoforge") {
        const auto installer_jar = profile_dir / "installer.jar";
        const auto version_json_path = profile_dir / "version.json";
        const auto install_profile_path = profile_dir / "install_profile.json";
        const auto extracted_stamp = profile_dir / ".installer_extracted";

        std::string version_json_str;
        std::string install_profile_str;
        bool has_version_json = false;
        bool has_install_profile = false;

        // Fast path: if version.json / install_profile.json were already extracted from installer.jar,
        // skip reopening & re-extracting installer.jar on every launch!
        if (std::filesystem::exists(extracted_stamp, ec) &&
            (std::filesystem::exists(version_json_path, ec) || std::filesystem::exists(install_profile_path, ec))) {
            if (std::ifstream vifs(version_json_path, std::ios::binary); vifs) {
                version_json_str.assign(std::istreambuf_iterator<char>(vifs), std::istreambuf_iterator<char>());
                has_version_json = !version_json_str.empty();
            }
            if (std::ifstream iifs(install_profile_path, std::ios::binary); iifs) {
                install_profile_str.assign(std::istreambuf_iterator<char>(iifs), std::istreambuf_iterator<char>());
                has_install_profile = !install_profile_str.empty();
            }
        }

        mz_zip_archive zip{};
        bool zip_open = false;
        if (!has_version_json && !has_install_profile) {
            if (!std::filesystem::exists(installer_jar, ec) || std::filesystem::file_size(installer_jar, ec) == 0) {
                std::string inst_url = ForgeNeoInstallerUrl(l, mc_version, loader_ver);
                if (!http::Client::DownloadFile(inst_url, installer_jar, out_error)) {
                    out_error = "Failed to download " + loader + " " + loader_ver + " installer: " + out_error;
                    return false;
                }
            }

            if (!mz_zip_reader_init_file(&zip, installer_jar.string().c_str(), 0)) {
                std::filesystem::remove(installer_jar, ec);
                out_error = "Downloaded " + loader + " installer archive is invalid or corrupt.";
                return false;
            }
            zip_open = true;

            // Extract embedded maven/ jars (e.g. forge universal/launcher jars bundled inside the installer)
            ExtractInstallerMavenDir(zip);

            has_version_json = ReadZipEntry(zip, "version.json", version_json_str);
            has_install_profile = ReadZipEntry(zip, "install_profile.json", install_profile_str);

            if (has_version_json) {
                std::ofstream ofs(version_json_path, std::ios::binary | std::ios::trunc);
                if (ofs) ofs << version_json_str;
            }
            if (has_install_profile) {
                std::ofstream ofs(install_profile_path, std::ios::binary | std::ios::trunc);
                if (ofs) ofs << install_profile_str;
            }
        }

        if (!has_version_json && !has_install_profile) {
            if (zip_open) mz_zip_reader_end(&zip);
            out_error = loader + " installer is missing both version.json and install_profile.json.";
            return false;
        }

        try {
            json pj;
            bool has_processors = false;
            if (has_install_profile) {
                auto ipj = json::parse(install_profile_str);
                if (ipj.contains("processors") && ipj["processors"].is_array() && !ipj["processors"].empty()) {
                    has_processors = true;
                }
                if (has_version_json) {
                    pj = json::parse(version_json_str);
                } else if (ipj.contains("versionInfo") && ipj["versionInfo"].is_object()) {
                    // Legacy Forge (MC 1.7.10 - 1.12.2) embeds versionInfo + universal jar inside installer.jar
                    pj = ipj["versionInfo"];
                    if (zip_open && ipj.contains("install") && ipj["install"].is_object()) {
                        std::string file_path = ipj["install"].value("filePath", "");
                        std::string target_coord = ipj["install"].value("path", "");
                        std::string rel = MavenToPath(target_coord);
                        if (!file_path.empty() && !rel.empty()) {
                            std::string jar_bytes;
                            if (ReadZipEntry(zip, file_path, jar_bytes)) {
                                auto dst = paths::LibrariesDir() / rel;
                                std::filesystem::create_directories(dst.parent_path(), ec);
                                std::ofstream jofs(dst, std::ios::binary | std::ios::trunc);
                                if (jofs) jofs.write(jar_bytes.data(), static_cast<std::streamsize>(jar_bytes.size()));
                            }
                        }
                    }
                } else {
                    if (zip_open) mz_zip_reader_end(&zip);
                    out_error = "Unsupported " + loader + " installer format (no version profile found).";
                    return false;
                }
            } else {
                pj = json::parse(version_json_str);
            }
            if (zip_open) {
                mz_zip_reader_end(&zip);
                std::ofstream sofs(extracted_stamp, std::ios::trunc);
                if (sofs) sofs << "ok\n";
            }

            std::string main_cls = pj.value("mainClass", "");
            if (!main_cls.empty()) {
                in_out_details.main_class = main_cls;
            }
            if (has_processors) {
                // Modern Forge (1.13+) and NeoForge load their processor-patched client JAR from libraries/
                in_out_details.exclude_client_jar_from_cp = true;
            }

            std::vector<DownloadItem> loader_libs;
            if (pj.contains("libraries") && pj["libraries"].is_array()) {
                for (const auto& lib : pj["libraries"]) {
                    if (!lib.is_object()) continue;
                    // Legacy Forge versionInfo marks server-only jars with "clientreq": false
                    if (lib.contains("clientreq") && lib["clientreq"].is_boolean() && !lib["clientreq"].get<bool>()) {
                        continue;
                    }
                    DownloadItem item;
                    if (ParseLibraryEntry(lib, DefaultMavenBase(l), item)) {
                        loader_libs.push_back(std::move(item));
                    }
                }
            }
            MergeLibrariesWithPrecedence(loader_libs, in_out_details.libraries);

            if (pj.contains("arguments") && pj["arguments"].is_object()) {
                const auto& args = pj["arguments"];
                if (args.contains("jvm")) AppendProfileArgs(args["jvm"], in_out_details.jvm_args);
                if (args.contains("game")) AppendProfileArgs(args["game"], in_out_details.game_args);
            } else if (pj.contains("minecraftArguments") && pj["minecraftArguments"].is_string()) {
                // Legacy Forge replaces minecraftArguments with its tweaker arguments
                in_out_details.game_args.clear();
                std::stringstream ss(pj["minecraftArguments"].get<std::string>());
                std::string tok;
                while (ss >> tok) in_out_details.game_args.push_back(tok);
            }

            return true;
        } catch (const std::exception& e) {
            if (zip_open) mz_zip_reader_end(&zip);
            out_error = std::string("Failed to parse ") + loader + " profile JSON: " + e.what();
            return false;
        }
    }

    // =========================================================================
    // FABRIC & QUILT PROFILE RESOLUTION
    // =========================================================================
    auto profile_json_path = profile_dir / (profile_id + ".json");
    if (!std::filesystem::exists(profile_json_path, ec)) {
        std::string url = MetaBaseUrl(l) + "/versions/loader/" +
                          http::Client::UrlEncode(mc_version) + "/" +
                          http::Client::UrlEncode(loader_ver) + "/profile/json";
        if (!http::Client::DownloadFile(url, profile_json_path, out_error)) {
            return false;
        }
    }

    std::ifstream ifs(profile_json_path);
    if (!ifs) {
        out_error = "Could not open cached loader profile JSON: " + profile_json_path.string();
        return false;
    }

    try {
        json pj;
        ifs >> pj;

        std::string main_cls = pj.value("mainClass", "");
        if (!main_cls.empty()) {
            in_out_details.main_class = main_cls;
        }

        std::vector<DownloadItem> loader_libs;
        if (pj.contains("libraries") && pj["libraries"].is_array()) {
            for (const auto& lib : pj["libraries"]) {
                if (!lib.is_object()) continue;
                DownloadItem item;
                if (ParseLibraryEntry(lib, DefaultMavenBase(l), item)) {
                    loader_libs.push_back(std::move(item));
                }
            }
        }
        MergeLibrariesWithPrecedence(loader_libs, in_out_details.libraries);

        if (pj.contains("arguments") && pj["arguments"].is_object()) {
            const auto& args = pj["arguments"];
            if (args.contains("jvm")) AppendProfileArgs(args["jvm"], in_out_details.jvm_args);
            if (args.contains("game")) AppendProfileArgs(args["game"], in_out_details.game_args);
        }

        return true;
    } catch (const std::exception& e) {
        out_error = std::string("Failed to parse ") + loader + " profile JSON: " + e.what();
        return false;
    }
}

bool LoaderInstaller::RunPostDownloadProcessors(const std::string& loader,
                                                const std::string& mc_version,
                                                const std::string& resolved_loader_version,
                                                const VersionDetails& details,
                                                const std::filesystem::path& java_exe,
                                                LoaderProgressCallback on_progress,
                                                LoaderLogCallback on_log,
                                                const std::atomic<bool>& cancel_flag,
                                                std::string& out_error) {
    const std::string l = Lower(loader);
    if (l != "forge" && l != "neoforge") return true;

    const std::string profile_id = LoaderProfileId(l, mc_version, resolved_loader_version);
    const auto profile_dir = paths::VersionsDir() / profile_id;
    const auto installer_jar = profile_dir / "installer.jar";
    const auto install_profile_path = profile_dir / "install_profile.json";
    const auto stamp_path = profile_dir / ".blaze_processors_ok";

    std::error_code ec;
    if (!std::filesystem::exists(install_profile_path, ec)) {
        return true; // No install_profile.json -> no processors needed
    }

    json ipj;
    try {
        std::ifstream ifs(install_profile_path);
        if (!ifs) return true;
        ifs >> ipj;
    } catch (const std::exception& e) {
        out_error = std::string("Failed to read install_profile.json: ") + e.what();
        return false;
    }

    if (!ipj.contains("processors") || !ipj["processors"].is_array() || ipj["processors"].empty()) {
        return true;
    }

    // Collect client-applicable processors
    std::vector<json> client_procs;
    for (const auto& p : ipj["processors"]) {
        if (!p.is_object()) continue;
        bool applies_client = true;
        if (p.contains("sides") && p["sides"].is_array() && !p["sides"].empty()) {
            applies_client = false;
            for (const auto& s : p["sides"]) {
                if (s.is_string() && Lower(s.get<std::string>()) == "client") {
                    applies_client = true;
                    break;
                }
            }
        }
        if (applies_client) client_procs.push_back(p);
    }
    if (client_procs.empty()) return true;

    // Build data variable table (extracting any /data/... files from installer.jar)
    const auto data_dir = profile_dir / "installer_data";
    std::filesystem::create_directories(data_dir, ec);

    std::map<std::string, std::string> data_vars = {
        {"SIDE", "client"},
        {"MINECRAFT_JAR", details.client_jar.path.string()},
        {"ROOT", paths::DataDir().string()},
        {"LIBRARY_DIR", paths::LibrariesDir().string()},
        {"INSTALLER", installer_jar.string()}
    };

    mz_zip_archive zip{};
    bool zip_open = mz_zip_reader_init_file(&zip, installer_jar.string().c_str(), 0);
    if (zip_open) {
        ExtractInstallerMavenDir(zip);
    }

    if (ipj.contains("data") && ipj["data"].is_object()) {
        for (auto it = ipj["data"].begin(); it != ipj["data"].end(); ++it) {
            if (!it.value().is_object() || !it.value().contains("client") || !it.value()["client"].is_string()) {
                continue;
            }
            std::string raw = it.value()["client"].get<std::string>();
            if (raw.size() >= 2 && raw.front() == '[' && raw.back() == ']') {
                std::string rel = MavenToPath(raw.substr(1, raw.size() - 2));
                if (!rel.empty()) {
                    data_vars[it.key()] = (paths::LibrariesDir() / rel).string();
                }
            } else if (raw.size() >= 2 && raw.front() == '\'' && raw.back() == '\'') {
                data_vars[it.key()] = raw.substr(1, raw.size() - 2);
            } else if (!raw.empty() && raw.front() == '/') {
                std::string rel = raw.substr(1);
                auto dst = data_dir / rel;
                if (!std::filesystem::exists(dst, ec) && zip_open) {
                    std::string bytes;
                    if (ReadZipEntry(zip, rel, bytes)) {
                        std::filesystem::create_directories(dst.parent_path(), ec);
                        std::ofstream ofs(dst, std::ios::binary | std::ios::trunc);
                        if (ofs) ofs.write(bytes.data(), static_cast<std::streamsize>(bytes.size()));
                    }
                }
                data_vars[it.key()] = dst.string();
            } else {
                data_vars[it.key()] = raw;
            }
        }
    }
    if (zip_open) mz_zip_reader_end(&zip);

    // Helper to check if a processor's declared outputs are already valid on disk
    auto are_outputs_valid = [&](const json& proc) -> bool {
        if (!proc.contains("outputs") || !proc["outputs"].is_object() || proc["outputs"].empty()) {
            return false;
        }
        for (auto it = proc["outputs"].begin(); it != proc["outputs"].end(); ++it) {
            std::string out_path_str = ResolveProcessorToken(it.key(), data_vars);
            std::string expected_sha = it.value().is_string()
                                           ? Lower(ResolveProcessorToken(it.value().get<std::string>(), data_vars))
                                           : std::string();
            std::filesystem::path p(out_path_str);
            if (!std::filesystem::exists(p, ec) || std::filesystem::file_size(p, ec) == 0) {
                return false;
            }
            if (!expected_sha.empty()) {
                auto actual = crypto::Sha1FileHex(p);
                if (!actual || Lower(*actual) != expected_sha) {
                    return false;
                }
            }
        }
        return true;
    };

    // Fast path: if stamp exists and all processors with declared outputs are valid, skip!
    bool all_cached = std::filesystem::exists(stamp_path, ec);
    if (all_cached) {
        for (const auto& proc : client_procs) {
            if (proc.contains("outputs") && proc["outputs"].is_object() && !proc["outputs"].empty()) {
                if (!are_outputs_valid(proc)) {
                    all_cached = false;
                    break;
                }
            }
        }
    }
    if (all_cached) {
        return true;
    }

    // 1. Download all processor tool libraries declared in install_profile.json
    if (ipj.contains("libraries") && ipj["libraries"].is_array()) {
        std::vector<DownloadItem> proc_libs;
        for (const auto& lib : ipj["libraries"]) {
            if (!lib.is_object()) continue;
            DownloadItem item;
            if (ParseLibraryEntry(lib, DefaultMavenBase(l), item)) {
                proc_libs.push_back(std::move(item));
            }
        }

        const int total_libs = static_cast<int>(proc_libs.size());
        for (int i = 0; i < total_libs; ++i) {
            if (cancel_flag.load()) {
                out_error = "Installation cancelled.";
                return false;
            }
            if (on_progress) {
                int pct = total_libs > 0 ? (i * 35 / total_libs) : 35;
                on_progress("Downloading " + loader + " installer tools (" + std::to_string(i + 1) + "/" +
                                std::to_string(total_libs) + ")...",
                            pct);
            }
            if (!DownloadLibraryWithMirrors(proc_libs[i], l, cancel_flag, out_error)) {
                return false;
            }
        }
    }

    // 2. Execute each client processor sequentially with Java
#ifdef _WIN32
    const std::string cp_sep = ";";
#else
    const std::string cp_sep = ":";
#endif
    const int total_procs = static_cast<int>(client_procs.size());
    for (int idx = 0; idx < total_procs; ++idx) {
        if (cancel_flag.load()) {
            out_error = "Installation cancelled.";
            return false;
        }
        const auto& proc = client_procs[idx];
        if (are_outputs_valid(proc)) {
            continue;
        }

        std::string jar_coord = proc.value("jar", "");
        std::string jar_rel = MavenToPath(jar_coord);
        if (jar_rel.empty()) continue;
        std::filesystem::path proc_jar = paths::LibrariesDir() / jar_rel;
        if (!std::filesystem::exists(proc_jar, ec)) {
            DownloadItem fallback_item;
            fallback_item.path = proc_jar;
            if (!DownloadLibraryWithMirrors(fallback_item, l, cancel_flag, out_error)) {
                out_error = "Missing " + loader + " processor JAR (" + jar_coord + "): " + out_error;
                return false;
            }
        }

        std::string main_class = ReadJarMainClass(proc_jar);
        if (main_class.empty()) {
            out_error = "Could not read Main-Class from " + loader + " processor JAR: " + proc_jar.filename().string();
            return false;
        }

        std::string cp = proc_jar.string();
        if (proc.contains("classpath") && proc["classpath"].is_array()) {
            for (const auto& cp_entry : proc["classpath"]) {
                if (!cp_entry.is_string()) continue;
                std::string cp_rel = MavenToPath(cp_entry.get<std::string>());
                if (cp_rel.empty()) continue;
                std::filesystem::path cp_jar = paths::LibrariesDir() / cp_rel;
                if (!std::filesystem::exists(cp_jar, ec)) {
                    DownloadItem fi;
                    fi.path = cp_jar;
                    DownloadLibraryWithMirrors(fi, l, cancel_flag, out_error);
                }
                cp += cp_sep + cp_jar.string();
            }
        }

        std::vector<std::string> java_args = {"-cp", cp, main_class};
        if (proc.contains("args") && proc["args"].is_array()) {
            for (const auto& arg : proc["args"]) {
                if (!arg.is_string()) continue;
                java_args.push_back(ResolveProcessorToken(arg.get<std::string>(), data_vars));
            }
        }

        const std::string stage = "Patching " + loader + " (" + std::to_string(idx + 1) + "/" +
                                  std::to_string(total_procs) + "): " + proc_jar.filename().string();
        if (on_progress) {
            int pct = 35 + ((idx * 60) / std::max(1, total_procs));
            on_progress(stage, pct);
        }
        if (on_log) on_log("[LOADER] " + stage);

        int exit_code = 0;
        std::string run_err;
        if (!proc::RunProcessSync(
                java_exe,
                java_args,
                profile_dir,
                [&](const std::string& line) {
                    if (on_log) on_log("[LOADER] " + line);
                },
                cancel_flag,
                exit_code,
                run_err)) {
            out_error = "Failed to execute " + loader + " processor " + proc_jar.filename().string() + ": " + run_err;
            return false;
        }
        if (exit_code != 0) {
            out_error = loader + " processor " + proc_jar.filename().string() +
                        " failed with exit code " + std::to_string(exit_code) + ". Check Console logs for details.";
            return false;
        }

        // Verify expected outputs if declared
        if (proc.contains("outputs") && proc["outputs"].is_object() && !proc["outputs"].empty() && !are_outputs_valid(proc)) {
            out_error = loader + " processor " + proc_jar.filename().string() +
                        " completed, but its generated output failed SHA-1 verification.";
            return false;
        }
    }

    // Write completion stamp
    {
        std::ofstream ofs(stamp_path, std::ios::trunc);
        if (ofs) ofs << profile_id << "\n";
    }
    if (on_progress) {
        on_progress(loader + " patches verified!", 100);
    }
    return true;
}

} // namespace blaze::mojang
