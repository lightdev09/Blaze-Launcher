#pragma once

#include "mojang/version_manifest.h"

#include <atomic>
#include <filesystem>
#include <functional>
#include <string>
#include <vector>

namespace blaze::mojang {

using LoaderProgressCallback = std::function<void(const std::string& stage, int percent)>;
using LoaderLogCallback = std::function<void(const std::string& line)>;

class LoaderInstaller {
public:
    // Fetch supported loader versions for a given Minecraft version
    // ("Fabric", "Quilt", "Forge", or "NeoForge"), sorted newest-first.
    static bool FetchLoaderVersions(const std::string& loader,
                                    const std::string& mc_version,
                                    std::vector<std::string>& out_versions,
                                    std::string& out_error);

    // Fetches (or loads cached) Fabric/Quilt/Forge/NeoForge profile JSON and merges mainClass,
    // Maven libraries, and JVM/game arguments onto the base vanilla VersionDetails.
    static bool ApplyLoaderProfile(const std::string& loader,
                                   const std::string& mc_version,
                                   const std::string& requested_loader_version,
                                   VersionDetails& in_out_details,
                                   std::string& out_resolved_loader_version,
                                   std::string& out_error);

    // Runs Forge/NeoForge install_profile.json client processors (using the resolved Java runtime
    // and downloaded vanilla client JAR). No-op for Vanilla/Fabric/Quilt or when outputs are already valid.
    static bool RunPostDownloadProcessors(const std::string& loader,
                                          const std::string& mc_version,
                                          const std::string& resolved_loader_version,
                                          const VersionDetails& details,
                                          const std::filesystem::path& java_exe,
                                          LoaderProgressCallback on_progress,
                                          LoaderLogCallback on_log,
                                          const std::atomic<bool>& cancel_flag,
                                          std::string& out_error);
};

} // namespace blaze::mojang
