#pragma once

#include <filesystem>
#include <string>
#include <vector>

namespace blaze::zip {

// Extract a ZIP/JAR archive to dest_dir, skipping any entries matching exclude_prefixes
bool ExtractArchive(const std::filesystem::path& archive_path,
                    const std::filesystem::path& dest_dir,
                    const std::vector<std::string>& exclude_prefixes,
                    std::string& out_error);

} // namespace blaze::zip
