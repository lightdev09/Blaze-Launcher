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

bool CreateArchiveFromDirectory(const std::filesystem::path& src_dir,
                                const std::filesystem::path& dest_zip,
                                const std::string& root_prefix,
                                const std::vector<std::string>& exclude_filenames,
                                std::string& out_error) {
    std::error_code ec;
    if (!std::filesystem::exists(src_dir, ec) || !std::filesystem::is_directory(src_dir, ec)) {
        out_error = "Source directory does not exist: " + src_dir.string();
        return false;
    }

    if (!dest_zip.parent_path().empty()) {
        std::filesystem::create_directories(dest_zip.parent_path(), ec);
    }
    std::filesystem::remove(dest_zip, ec);

    mz_zip_archive zip{};
    const std::string zip_str = dest_zip.string();
    if (!mz_zip_writer_init_file(&zip, zip_str.c_str(), 0)) {
        out_error = "Failed to create archive: " + zip_str;
        return false;
    }

    std::string prefix = root_prefix;
    std::replace(prefix.begin(), prefix.end(), '\\', '/');
    while (!prefix.empty() && prefix.front() == '/') prefix.erase(prefix.begin());
    while (!prefix.empty() && prefix.back() == '/') prefix.pop_back();

    for (const auto& entry : std::filesystem::recursive_directory_iterator(
             src_dir, std::filesystem::directory_options::skip_permission_denied, ec)) {
        if (!entry.is_regular_file(ec)) continue;
        std::string fname = entry.path().filename().string();
        bool skip = false;
        for (const auto& ex : exclude_filenames) {
            if (!ex.empty() && fname == ex) {
                skip = true;
                break;
            }
        }
        if (skip) continue;

        auto rel = std::filesystem::relative(entry.path(), src_dir, ec);
        if (ec || rel.empty()) continue;
        std::string archive_name = prefix.empty() ? rel.generic_string() : (prefix + "/" + rel.generic_string());
        if (!mz_zip_writer_add_file(&zip,
                                    archive_name.c_str(),
                                    entry.path().string().c_str(),
                                    nullptr,
                                    0,
                                    MZ_DEFAULT_COMPRESSION)) {
            mz_zip_writer_end(&zip);
            std::filesystem::remove(dest_zip, ec);
            out_error = "Failed adding file to archive: " + rel.generic_string();
            return false;
        }
    }

    if (!mz_zip_writer_finalize_archive(&zip)) {
        mz_zip_writer_end(&zip);
        std::filesystem::remove(dest_zip, ec);
        out_error = "Failed to finalize archive: " + zip_str;
        return false;
    }

    mz_zip_writer_end(&zip);
    return true;
}

bool ListArchiveEntries(const std::filesystem::path& archive_path,
                        std::vector<std::string>& out_entries,
                        std::string& out_error) {
    out_entries.clear();
    mz_zip_archive zip{};
    const std::string archive_str = archive_path.string();
    if (!mz_zip_reader_init_file(&zip, archive_str.c_str(), 0)) {
        out_error = "Failed to open archive: " + archive_str;
        return false;
    }
    mz_uint count = mz_zip_reader_get_num_files(&zip);
    out_entries.reserve(count);
    for (mz_uint i = 0; i < count; ++i) {
        mz_zip_archive_file_stat st{};
        if (!mz_zip_reader_file_stat(&zip, i, &st)) continue;
        std::string name(st.m_filename);
        std::replace(name.begin(), name.end(), '\\', '/');
        out_entries.push_back(std::move(name));
    }
    mz_zip_reader_end(&zip);
    return true;
}

bool ReadArchiveEntry(const std::filesystem::path& archive_path,
                      const std::string& entry_name,
                      std::string& out_data) {
    out_data.clear();
    mz_zip_archive zip{};
    const std::string archive_str = archive_path.string();
    if (!mz_zip_reader_init_file(&zip, archive_str.c_str(), 0)) {
        return false;
    }

    std::string norm = entry_name;
    std::replace(norm.begin(), norm.end(), '\\', '/');
    while (!norm.empty() && norm.front() == '/') norm.erase(norm.begin());

    int idx = mz_zip_reader_locate_file(&zip, norm.c_str(), nullptr, 0);
    if (idx < 0) {
        mz_zip_reader_end(&zip);
        return false;
    }

    size_t sz = 0;
    void* ptr = mz_zip_reader_extract_to_heap(&zip, static_cast<mz_uint>(idx), &sz, 0);
    if (!ptr) {
        mz_zip_reader_end(&zip);
        return false;
    }

    out_data.assign(static_cast<const char*>(ptr), sz);
    mz_free(ptr);
    mz_zip_reader_end(&zip);
    return true;
}

} // namespace blaze::zip
