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

// Create a ZIP archive from all files inside src_dir (optionally nested under root_prefix,
// skipping filenames matching exclude_filenames such as "session.lock").
bool CreateArchiveFromDirectory(const std::filesystem::path& src_dir,
                                const std::filesystem::path& dest_zip,
                                const std::string& root_prefix,
                                const std::vector<std::string>& exclude_filenames,
                                std::string& out_error);

// List normalized forward-slash entry names inside a ZIP archive.
bool ListArchiveEntries(const std::filesystem::path& archive_path,
                        std::vector<std::string>& out_entries,
                        std::string& out_error);

// Read a single entry from a ZIP/JAR archive into memory (returns false if archive or entry missing).
bool ReadArchiveEntry(const std::filesystem::path& archive_path,
                      const std::string& entry_name,
                      std::string& out_data);

} // namespace blaze::zip
