#include "core/zip_util.h"

#include <miniz.h>

#include <algorithm>

namespace blaze::zip {

bool ExtractArchive(const std::filesystem::path& archive_path,
                    const std::filesystem::path& dest_dir,
                    const std::vector<std::string>& exclude_prefixes,
                    std::string& out_error) {
    mz_zip_archive zip{};
    const std::string archive_str = archive_path.string();
    if (!mz_zip_reader_init_file(&zip, archive_str.c_str(), 0)) {
        out_error = "Failed to open archive: " + archive_str;
        return false;
    }

    std::error_code ec;
    std::filesystem::create_directories(dest_dir, ec);
    const auto canonical_dest = std::filesystem::weakly_canonical(dest_dir, ec);

    mz_uint num_files = mz_zip_reader_get_num_files(&zip);
    for (mz_uint i = 0; i < num_files; ++i) {
        mz_zip_archive_file_stat stat{};
        if (!mz_zip_reader_file_stat(&zip, i, &stat)) continue;

        std::string entry_name(stat.m_filename);
        std::replace(entry_name.begin(), entry_name.end(), '\\', '/');

        bool excluded = false;
        for (const auto& prefix : exclude_prefixes) {
            if (!prefix.empty() && entry_name.rfind(prefix, 0) == 0) {
                excluded = true;
                break;
            }
        }
        if (excluded || entry_name.empty()) continue;

        // Guard against zip-slip path traversal
        if (entry_name.find("..") != std::string::npos || entry_name.front() == '/') continue;

        auto target_path = std::filesystem::weakly_canonical(dest_dir / entry_name, ec);
        if (target_path.string().rfind(canonical_dest.string(), 0) != 0) continue;

        if (mz_zip_reader_is_file_a_directory(&zip, i)) {
            std::filesystem::create_directories(target_path, ec);
            continue;
        }

        std::filesystem::create_directories(target_path.parent_path(), ec);
        if (!mz_zip_reader_extract_to_file(&zip, i, target_path.string().c_str(), 0)) {
            mz_zip_reader_end(&zip);
            out_error = "Failed to extract entry '" + entry_name + "' from " + archive_str;
            return false;
        }
    }

    mz_zip_reader_end(&zip);
    return true;
}

} // namespace blaze::zip
