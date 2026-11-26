#pragma once

#include "mojang/version_manifest.h"

#include <atomic>
#include <functional>
#include <string>

namespace blaze::mojang {

struct DownloadProgress {
    std::string stage;
    int completed_files = 0;
    int total_files = 0;
    float percent = 0.0f;
};

using DownloadProgressCallback = std::function<void(const DownloadProgress& progress)>;

class GameDownloader {
public:
    // Verifies & downloads client JAR, libraries, natives, asset index, and all asset objects,
    // then extracts native DLLs into versions/<id>/natives.
    static bool PrepareVersion(const VersionDetails& details,
                               DownloadProgressCallback on_progress,
                               const std::atomic<bool>& cancel_flag,
                               std::string& out_error);

    // Download Mojang's official managed Java runtime (e.g. java-runtime-epsilon for Java 25)
    // into %APPDATA%/BlazeLauncher/runtime/<component> if no compatible local Java was found.
    static bool DownloadManagedJava(const std::string& component,
                                    DownloadProgressCallback on_progress,
                                    const std::atomic<bool>& cancel_flag,
                                    std::filesystem::path& out_java_exe,
                                    std::string& out_error);
};

} // namespace blaze::mojang
