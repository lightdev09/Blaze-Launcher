#pragma once

#include "mojang/version_manifest.h"

#include <string>
#include <vector>

namespace blaze::mojang {

class LoaderInstaller {
public:
    // Fetch supported loader versions for a given Minecraft version ("Fabric" or "Quilt")
    static bool FetchLoaderVersions(const std::string& loader,
                                    const std::string& mc_version,
                                    std::vector<std::string>& out_versions,
                                    std::string& out_error);

    // Fetches (or loads cached) Fabric/Quilt profile JSON and merges mainClass, Maven libraries,
    // and JVM/game arguments onto the base vanilla VersionDetails.
    static bool ApplyLoaderProfile(const std::string& loader,
                                   const std::string& mc_version,
                                   const std::string& requested_loader_version,
                                   VersionDetails& in_out_details,
                                   std::string& out_resolved_loader_version,
                                   std::string& out_error);
};

} // namespace blaze::mojang
