#pragma once

#include "instances/instance_manager.h"

#include <cstdint>
#include <filesystem>
#include <string>
#include <vector>

namespace blaze::instances {

struct ContentItem {
    std::string file_name;     // Actual filename on disk (e.g. "sodium-fabric.jar" or "sodium-fabric.jar.disabled")
    std::string display_name;  // Clean display label without ".disabled"
    uint64_t size_bytes = 0;
    bool enabled = true;
};

class InstanceContent {
public:
    // category: "mods", "resourcepacks", or "shaderpacks"
    static std::vector<ContentItem> ListItems(const std::filesystem::path& game_dir,
                                              const std::string& category);

    // Enable or disable by toggling ".disabled" extension
    static bool ToggleItem(const std::filesystem::path& game_dir,
                           const std::string& category,
                           const std::string& file_name,
                           std::string& out_error);

    static bool DeleteItem(const std::filesystem::path& game_dir,
                           const std::string& category,
                           const std::string& file_name,
                           std::string& out_error);

    static bool ImportLocalFile(const std::filesystem::path& game_dir,
                                const std::string& category,
                                const std::filesystem::path& source_file,
                                std::string& out_error);

    // Export an instance (blaze-instance.json + mods/config/resourcepacks/shaderpacks and optional saves/) to a portable .zip
    static bool ExportInstanceZip(const Instance& instance,
                                  const std::filesystem::path& game_dir,
                                  const std::filesystem::path& destination_zip,
                                  bool include_saves,
                                  std::string& out_error);
};

} // namespace blaze::instances
