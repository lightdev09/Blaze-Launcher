#include "mojang/version_manifest.h"
#include "core/crypto.h"
#include "core/http_client.h"
#include "core/paths.h"

#include <nlohmann/json.hpp>

#include <fstream>
#include <sstream>

namespace blaze::mojang {

namespace {

using json = nlohmann::json;

constexpr const char* kManifestUrl = "https://piston-meta.mojang.com/mc/game/version_manifest_v2.json";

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
        bool matches = true;
        if (rule.contains("os") && rule["os"].is_object()) {
            const auto& r_os = rule["os"];
            if (r_os.contains("name") && r_os["name"].get<std::string>() != os) {
                matches = false;
            }
            if (r_os.contains("arch")) {
                std::string req_arch = r_os["arch"].get<std::string>();
                if (req_arch == "x86" && arch != "x86") matches = false;
                if ((req_arch == "x86_64" || req_arch == "x64") && arch != "x64") matches = false;
                if (req_arch == "arm64" && arch != "arm64") matches = false;
            }
        }
        // Skip optional feature-gated args (demo mode, custom resolution, quickPlay)
        if (rule.contains("features") && rule["features"].is_object()) {
            matches = false;
        }
        if (matches) {
            allowed = (rule.value("action", "allow") == "allow");
        }
    }
    return allowed;
}

void ParseArgumentArray(const json& arr, std::vector<std::string>& out) {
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

std::string MavenNameToRelativePath(const std::string& name) {
    // group:artifact:version[:classifier]
    std::vector<std::string> parts;
    std::stringstream ss(name);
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
    file += ".jar";
    return group + "/" + artifact + "/" + version + "/" + file;
}

bool ParseVersionJson(const json& j, VersionDetails& out, std::string& out_error) {
    try {
        out = VersionDetails{};
        out.id = j.at("id").get<std::string>();
        out.type = j.value("type", "release");
        out.main_class = j.at("mainClass").get<std::string>();

        if (j.contains("javaVersion") && j["javaVersion"].is_object()) {
            out.java_major_version = j["javaVersion"].value("majorVersion", 21);
            out.java_component = j["javaVersion"].value("component", "");
        } else {
            out.java_major_version = 8;
            out.java_component = "jre-legacy";
        }
        if (out.java_component.empty()) {
            if (out.java_major_version >= 25) out.java_component = "java-runtime-epsilon";
            else if (out.java_major_version >= 21) out.java_component = "java-runtime-delta";
            else if (out.java_major_version >= 17) out.java_component = "java-runtime-gamma";
            else out.java_component = "jre-legacy";
        }

        // Client JAR
        const auto& client_dl = j.at("downloads").at("client");
        out.client_jar.url = client_dl.at("url").get<std::string>();
        out.client_jar.sha1 = client_dl.value("sha1", "");
        out.client_jar.size = client_dl.value("size", static_cast<uint64_t>(0));
        out.client_jar.path = paths::VersionsDir() / out.id / (out.id + ".jar");

        // Asset index
        if (j.contains("assetIndex") && j["assetIndex"].is_object()) {
            const auto& ai = j["assetIndex"];
            out.asset_index_id = ai.at("id").get<std::string>();
            out.asset_index_file.url = ai.at("url").get<std::string>();
            out.asset_index_file.sha1 = ai.value("sha1", "");
            out.asset_index_file.size = ai.value("size", static_cast<uint64_t>(0));
            out.asset_index_file.path = paths::AssetsDir() / "indexes" / (out.asset_index_id + ".json");
        }

        // Libraries & Natives
        const std::string os_key = CurrentOsName();
        if (j.contains("libraries") && j["libraries"].is_array()) {
            for (const auto& lib : j["libraries"]) {
                if (lib.contains("rules") && !RulesAllow(lib["rules"])) continue;

                if (lib.contains("downloads") && lib["downloads"].is_object()) {
                    const auto& dls = lib["downloads"];

                    if (dls.contains("artifact") && dls["artifact"].is_object()) {
                        const auto& art = dls["artifact"];
                        std::string rel = art.value("path", "");
                        if (rel.empty() && lib.contains("name")) {
                            rel = MavenNameToRelativePath(lib["name"].get<std::string>());
                        }
                        if (!rel.empty() && art.contains("url")) {
                            DownloadItem item;
                            item.url = art.at("url").get<std::string>();
                            item.sha1 = art.value("sha1", "");
                            item.size = art.value("size", static_cast<uint64_t>(0));
                            item.path = paths::LibrariesDir() / rel;
                            out.libraries.push_back(std::move(item));
                        }
                    }

                    // Legacy classifier natives (pre-1.19 versions)
                    if (lib.contains("natives") && lib["natives"].is_object() && lib["natives"].contains(os_key) &&
                        dls.contains("classifiers") && dls["classifiers"].is_object()) {
                        std::string classifier = lib["natives"][os_key].get<std::string>();
                        // Replace ${arch} with 64 or 32
                        size_t pos = classifier.find("${arch}");
                        if (pos != std::string::npos) {
                            classifier.replace(pos, 7, CurrentArchName() == "x86" ? "32" : "64");
                        }
                        if (dls["classifiers"].contains(classifier)) {
                            const auto& nat = dls["classifiers"][classifier];
                            NativeLibrary nl;
                            nl.file.url = nat.at("url").get<std::string>();
                            nl.file.sha1 = nat.value("sha1", "");
                            nl.file.size = nat.value("size", static_cast<uint64_t>(0));
                            nl.file.path = paths::LibrariesDir() / nat.at("path").get<std::string>();
                            if (lib.contains("extract") && lib["extract"].contains("exclude")) {
                                for (const auto& ex : lib["extract"]["exclude"]) {
                                    if (ex.is_string()) nl.exclude_prefixes.push_back(ex.get<std::string>());
                                }
                            } else {
                                nl.exclude_prefixes.push_back("META-INF/");
                            }
                            out.natives.push_back(std::move(nl));
                        }
                    }
                }
            }
        }

        // Launch arguments (modern vs legacy)
        if (j.contains("arguments") && j["arguments"].is_object()) {
            const auto& args = j["arguments"];
            if (args.contains("jvm")) ParseArgumentArray(args["jvm"], out.jvm_args);
            if (args.contains("game")) ParseArgumentArray(args["game"], out.game_args);
        } else if (j.contains("minecraftArguments") && j["minecraftArguments"].is_string()) {
            // Legacy versions (e.g. 1.8.9, 1.12.2)
            out.jvm_args = {
                "-Djava.library.path=${natives_directory}",
                "-cp",
                "${classpath}"
            };
            std::stringstream ss(j["minecraftArguments"].get<std::string>());
            std::string tok;
            while (ss >> tok) {
                out.game_args.push_back(tok);
            }
        }

        return true;
    } catch (const std::exception& e) {
        out_error = std::string("Failed to parse Mojang version JSON: ") + e.what();
        return false;
    }
}

} // namespace

const VersionSummary* VersionManifest::Find(const std::string& id) const {
    for (const auto& v : versions) {
        if (v.id == id) return &v;
    }
    return nullptr;
}

bool ManifestService::FetchManifest(VersionManifest& out_manifest, std::string& out_error, bool force_online) {
    paths::EnsureBaseDirs();
    auto cache_path = paths::VersionsDir() / "version_manifest_v2.json";

    std::string raw_json;
    if (force_online) {
        auto resp = http::Client::Get(kManifestUrl);
        if (resp.Ok()) {
            raw_json = resp.body;
            std::ofstream ofs(cache_path, std::ios::trunc);
            if (ofs) ofs << raw_json;
        } else if (std::filesystem::exists(cache_path)) {
            std::ifstream ifs(cache_path);
            raw_json.assign(std::istreambuf_iterator<char>(ifs), std::istreambuf_iterator<char>());
        } else {
            out_error = resp.error.empty()
                            ? ("Failed to fetch Mojang version manifest (HTTP " + std::to_string(resp.status_code) + ")")
                            : resp.error;
            return false;
        }
    } else if (std::filesystem::exists(cache_path)) {
        std::ifstream ifs(cache_path);
        raw_json.assign(std::istreambuf_iterator<char>(ifs), std::istreambuf_iterator<char>());
    } else {
        return FetchManifest(out_manifest, out_error, true);
    }

    try {
        auto j = json::parse(raw_json);
        out_manifest = VersionManifest{};
        if (j.contains("latest")) {
            out_manifest.latest_release = j["latest"].value("release", "");
            out_manifest.latest_snapshot = j["latest"].value("snapshot", "");
        }
        if (j.contains("versions") && j["versions"].is_array()) {
            out_manifest.versions.reserve(j["versions"].size());
            for (const auto& v : j["versions"]) {
                VersionSummary s;
                s.id = v.value("id", "");
                s.type = v.value("type", "");
                s.url = v.value("url", "");
                s.release_time = v.value("releaseTime", "");
                s.sha1 = v.value("sha1", "");
                if (!s.id.empty() && !s.url.empty()) {
                    out_manifest.versions.push_back(std::move(s));
                }
            }
        }
        return !out_manifest.versions.empty();
    } catch (const std::exception& e) {
        out_error = std::string("Failed to parse Mojang version manifest: ") + e.what();
        return false;
    }
}

bool ManifestService::FetchVersionDetails(const VersionSummary& summary, VersionDetails& out_details, std::string& out_error) {
    paths::EnsureBaseDirs();
    auto version_dir = paths::VersionsDir() / summary.id;
    std::error_code ec;
    std::filesystem::create_directories(version_dir, ec);
    auto json_path = version_dir / (summary.id + ".json");

    bool cache_valid = false;
    if (std::filesystem::exists(json_path, ec)) {
        if (summary.sha1.empty()) {
            cache_valid = true;
        } else {
            auto h = crypto::Sha1FileHex(json_path);
            cache_valid = (h && *h == summary.sha1);
        }
    }

    if (!cache_valid) {
        if (!http::Client::DownloadFile(summary.url, json_path, out_error, nullptr, nullptr, {}, summary.sha1)) {
            if (!std::filesystem::exists(json_path, ec)) {
                return false;
            }
        }
    }

    return LoadCachedVersionDetails(summary.id, out_details, out_error);
}

bool ManifestService::LoadCachedVersionDetails(const std::string& version_id, VersionDetails& out_details, std::string& out_error) {
    auto json_path = paths::VersionsDir() / version_id / (version_id + ".json");
    std::ifstream ifs(json_path);
    if (!ifs) {
        out_error = "Version JSON not found locally: " + json_path.string();
        return false;
    }
    try {
        json j;
        ifs >> j;
        return ParseVersionJson(j, out_details, out_error);
    } catch (const std::exception& e) {
        out_error = std::string("Invalid version JSON: ") + e.what();
        return false;
    }
}

} // namespace blaze::mojang
