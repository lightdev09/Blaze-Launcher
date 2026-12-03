#include "instances/instance_content.h"

#include <miniz.h>
#include <nlohmann/json.hpp>

#include <algorithm>
#include <cctype>

namespace blaze::instances {

namespace {

using json = nlohmann::json;

bool EndsWithIgnoreCase(const std::string& str, const std::string& suffix) {
    if (str.size() < suffix.size()) return false;
    for (size_t i = 0; i < suffix.size(); ++i) {
        char a = static_cast<char>(std::tolower(static_cast<unsigned char>(str[str.size() - suffix.size() + i])));
        char b = static_cast<char>(std::tolower(static_cast<unsigned char>(suffix[i])));
        if (a != b) return false;
    }
    return true;
}

std::filesystem::path ResolveCategoryDir(const std::filesystem::path& game_dir, const std::string& category) {
    if (category == "resourcepacks") return game_dir / "resourcepacks";
    if (category == "shaderpacks") return game_dir / "shaderpacks";
    if (category == "plugins") return game_dir / "plugins";
    return game_dir / "mods";
}

bool AddDirToZipRecursive(mz_zip_archive& zip,
                          const std::filesystem::path& src_dir,
                          const std::string& zip_prefix,
                          std::string& out_error) {
    std::error_code ec;
    if (!std::filesystem::exists(src_dir, ec)) return true;

    for (const auto& entry : std::filesystem::recursive_directory_iterator(src_dir, ec)) {
        if (!entry.is_regular_file(ec)) continue;
        auto rel = std::filesystem::relative(entry.path(), src_dir, ec);
        if (ec) continue;
        std::string archive_name = zip_prefix + "/" + rel.generic_string();
        if (!mz_zip_writer_add_file(
                &zip,
                archive_name.c_str(),
                entry.path().string().c_str(),
                nullptr,
                0,
                MZ_DEFAULT_COMPRESSION)) {
            out_error = "Failed adding file to export archive: " + rel.generic_string();
            return false;
        }
    }
    return true;
}

} // namespace

std::vector<ContentItem> InstanceContent::ListItems(const std::filesystem::path& game_dir,
                                                    const std::string& category) {
    std::vector<ContentItem> out;
    auto folder = ResolveCategoryDir(game_dir, category);
    std::error_code ec;
    if (!std::filesystem::exists(folder, ec)) return out;

    for (const auto& entry : std::filesystem::directory_iterator(folder, ec)) {
        std::string fname = entry.path().filename().string();
        if (fname.empty() || fname.front() == '.') continue;

        const bool is_disabled = EndsWithIgnoreCase(fname, ".disabled");
        if (category == "mods" || category == "plugins") {
            if (!EndsWithIgnoreCase(fname, ".jar") && !EndsWithIgnoreCase(fname, ".jar.disabled")) {
                continue;
            }
        }

        ContentItem item;
        item.file_name = fname;
        item.enabled = !is_disabled;
        item.display_name = is_disabled ? fname.substr(0, fname.size() - 9) : fname;
        if (entry.is_regular_file(ec)) {
            item.size_bytes = entry.file_size(ec);
        }
        out.push_back(std::move(item));
    }

    std::sort(out.begin(), out.end(), [](const ContentItem& a, const ContentItem& b) {
        return a.display_name < b.display_name;
    });
    return out;
}

bool InstanceContent::ToggleItem(const std::filesystem::path& game_dir,
                                 const std::string& category,
                                 const std::string& file_name,
                                 std::string& out_error) {
    if (file_name.empty() || file_name.find("..") != std::string::npos ||
        file_name.find('/') != std::string::npos || file_name.find('\\') != std::string::npos) {
        out_error = "Invalid item filename.";
        return false;
    }

    auto folder = ResolveCategoryDir(game_dir, category);
    auto src = folder / file_name;
    std::error_code ec;
    if (!std::filesystem::exists(src, ec)) {
        out_error = "File does not exist: " + file_name;
        return false;
    }

    std::string new_name = EndsWithIgnoreCase(file_name, ".disabled")
                               ? file_name.substr(0, file_name.size() - 9)
                               : (file_name + ".disabled");
    auto dst = folder / new_name;
    std::filesystem::rename(src, dst, ec);
    if (ec) {
        out_error = "Could not toggle file (is Minecraft currently using it?): " + ec.message();
        return false;
    }
    return true;
}

bool InstanceContent::DeleteItem(const std::filesystem::path& game_dir,
                                 const std::string& category,
                                 const std::string& file_name,
                                 std::string& out_error) {
    if (file_name.empty() || file_name.find("..") != std::string::npos ||
        file_name.find('/') != std::string::npos || file_name.find('\\') != std::string::npos) {
        out_error = "Invalid item filename.";
        return false;
    }

    auto folder = ResolveCategoryDir(game_dir, category);
    auto target = folder / file_name;
    std::error_code ec;
    std::filesystem::remove_all(target, ec);
    if (ec) {
        out_error = "Failed to delete '" + file_name + "': " + ec.message();
        return false;
    }
    return true;
}

bool InstanceContent::ImportLocalFile(const std::filesystem::path& game_dir,
                                      const std::string& category,
                                      const std::filesystem::path& source_file,
                                      std::string& out_error) {
    std::error_code ec;
    if (!std::filesystem::exists(source_file, ec)) {
        out_error = "Selected file does not exist.";
        return false;
    }

    auto folder = ResolveCategoryDir(game_dir, category);
    std::filesystem::create_directories(folder, ec);
    auto dst = folder / source_file.filename();
    if (!std::filesystem::exists(dst, ec) || !std::filesystem::equivalent(source_file, dst, ec)) {
        std::filesystem::remove(dst, ec);
        ec.clear();
        std::filesystem::copy_file(source_file, dst, std::filesystem::copy_options::overwrite_existing, ec);
    }
    if (ec) {
        out_error = "Failed to copy file into instance: " + ec.message();
        return false;
    }
    return true;
}

bool InstanceContent::ExportInstanceZip(const Instance& instance,
                                        const std::filesystem::path& game_dir,
                                        const std::filesystem::path& destination_zip,
                                        bool include_saves,
                                        std::string& out_error) {
    std::error_code ec;
    std::filesystem::create_directories(destination_zip.parent_path(), ec);
    std::filesystem::remove(destination_zip, ec);

    mz_zip_archive zip{};
    const std::string zip_str = destination_zip.string();
    if (!mz_zip_writer_init_file(&zip, zip_str.c_str(), 0)) {
        out_error = "Could not create export archive at: " + zip_str;
        return false;
    }

    json meta = {
        {"format", "blaze-instance-v1"},
        {"name", instance.name},
        {"mc_version", instance.mc_version},
        {"loader", instance.loader},
        {"loader_version", instance.loader_version},
        {"ram_mb", instance.ram_mb},
        {"extra_jvm_args", instance.extra_jvm_args}
    };
    std::string meta_str = meta.dump(2);
    if (!mz_zip_writer_add_mem(&zip, "blaze-instance.json", meta_str.data(), meta_str.size(), MZ_DEFAULT_COMPRESSION)) {
        mz_zip_writer_end(&zip);
        out_error = "Failed to write blaze-instance.json metadata.";
        return false;
    }

    std::vector<std::string> dirs_to_pack = {"mods", "config", "resourcepacks", "shaderpacks"};
    if (include_saves) dirs_to_pack.push_back("saves");

    for (const auto& sub : dirs_to_pack) {
        if (!AddDirToZipRecursive(zip, game_dir / sub, "minecraft/" + sub, out_error)) {
            mz_zip_writer_end(&zip);
            return false;
        }
    }

    for (const char* single_file : {"options.txt", "servers.dat"}) {
        auto fpath = game_dir / single_file;
        if (std::filesystem::exists(fpath, ec) && std::filesystem::is_regular_file(fpath, ec)) {
            std::string entry = std::string("minecraft/") + single_file;
            mz_zip_writer_add_file(&zip, entry.c_str(), fpath.string().c_str(), nullptr, 0, MZ_DEFAULT_COMPRESSION);
        }
    }

    if (!mz_zip_writer_finalize_archive(&zip)) {
        mz_zip_writer_end(&zip);
        out_error = "Failed to finalize exported instance archive.";
        return false;
    }

    mz_zip_writer_end(&zip);
    return true;
}

} // namespace blaze::instances
