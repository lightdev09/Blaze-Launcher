#pragma once

#include <cstdint>
#include <filesystem>
#include <string>
#include <vector>

namespace blaze::mojang {

struct VersionSummary {
    std::string id;
    std::string type;          // "release", "snapshot", "old_beta", "old_alpha"
    std::string url;
    std::string release_time;
    std::string sha1;
};

struct VersionManifest {
    std::string latest_release;
    std::string latest_snapshot;
    std::vector<VersionSummary> versions;

    const VersionSummary* Find(const std::string& id) const;
};

struct DownloadItem {
    std::string url;
    std::string sha1;
    uint64_t size = 0;
    std::filesystem::path path;
};

struct NativeLibrary {
    DownloadItem file;
    std::vector<std::string> exclude_prefixes;
};

struct VersionDetails {
    std::string id;
    std::string type;
    std::string main_class;
    int java_major_version = 21;
    std::string java_component = "java-runtime-delta";

    DownloadItem client_jar;
    std::vector<DownloadItem> libraries;
    std::vector<NativeLibrary> natives;

    std::string asset_index_id;
    DownloadItem asset_index_file;

    // Evaluated argument lists ready for ${placeholder} substitution
    std::vector<std::string> jvm_args;
    std::vector<std::string> game_args;

    // Modern Forge (1.13+) and NeoForge load a processor-patched client JAR from libraries/
    // rather than placing the unpatched vanilla versions/<id>/<id>.jar directly on -cp.
    bool exclude_client_jar_from_cp = false;
};

class ManifestService {
public:
    static bool FetchManifest(VersionManifest& out_manifest, std::string& out_error, bool force_online = true);
    static bool FetchVersionDetails(const VersionSummary& summary, VersionDetails& out_details, std::string& out_error);
    static bool LoadCachedVersionDetails(const std::string& version_id, VersionDetails& out_details, std::string& out_error);
};

} // namespace blaze::mojang
